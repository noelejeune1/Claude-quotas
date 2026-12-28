import Foundation

// MARK: - Quota du compte (tous les appareils)
//
// Le connecteur ne voit que les réponses reçues sur ce Mac. Pour suivre aussi ce qui est consommé
// ailleurs (autre ordinateur Mac ou Windows, claude.ai, téléphone), on demande à Claude Code, déjà
// installé, sa commande « /usage » : c'est lui qui contacte Anthropic avec sa propre connexion.
// L'app ne lit aucun identifiant, et cette commande ne consomme pas de quota.
//
// Hors ligne, « /usage » ressort sans le dire les derniers chiffres gardés par Claude Code. Pour ne pas les
// présenter comme neufs, l'app lit aussi l'heure à laquelle il les a reçus (ce seul nombre, dans .claude.json).

enum AccountUsage {
    enum Failure: Error, Equatable {
        case notFound        // Claude Code introuvable
        case unsupported     // réponse inattendue : version trop ancienne ou clé d'API
        case failed          // hors ligne, délai dépassé…
    }

    /// `--safe-mode` et `--no-session-persistence` : ni extensions, ni hooks, ni trace dans l'historique.
    static let arguments = ["-p", "/usage", "--output-format", "json", "--safe-mode",
                            "--no-session-persistence", "--strict-mcp-config", "--no-chrome"]

    static func executable(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let h = home.path
        return ["\(h)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                "\(h)/.claude/local/claude", "\(h)/.npm-global/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) } ?? desktopExecutable(home: home)
    }

    /// Claude Code fourni par l'app Claude (Mac sans Claude Code installé dans le Terminal) :
    /// claude-code/<version>/<empreinte>/claude.app, ou sans le dossier d'empreinte. La version la plus récente l'emporte.
    static func desktopExecutable(home: URL) -> String? {
        let fm = FileManager.default
        let base = home.appendingPathComponent("Library/Application Support/Claude/claude-code").path
        func list(_ dir: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() }
        let versions = list(base).filter { $0.first?.isNumber == true }
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for v in versions {
            let dir = "\(base)/\(v)"
            for d in [dir] + list(dir).map({ "\(dir)/\($0)" }) {
                let exe = "\(d)/claude.app/Contents/MacOS/claude"
                if fm.isExecutableFile(atPath: exe) { return exe }
            }
        }
        return nil
    }

    /// Lance la commande (bloquant : à appeler hors du thread principal).
    static func fetch(timeout: TimeInterval = 30) -> Result<[String: LimitWindow], Failure> {
        guard let claude = executable() else { return .failure(.notFound) }
        let fm = FileManager.default
        let dir = LimitsReader.dir
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: claude)
        p.arguments = arguments
        p.currentDirectoryURL = dir
        let current = ProcessInfo.processInfo.environment
        var env: [String: String] = [
            "HOME": fm.homeDirectoryForCurrentUser.path,
            "USER": NSUserName(),
            "PATH": "\((claude as NSString).deletingLastPathComponent):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        for key in ["CLAUDE_CONFIG_DIR", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY"] { env[key] = current[key] }
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return .failure(.failed) }
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        kill.cancel()
        let config = (current["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) } ?? fm.homeDirectoryForCurrentUser)
            .appendingPathComponent(".claude.json")
        return decode(data).map { dated($0, config: try? Data(contentsOf: config)) }
    }

    /// Date les chiffres du moment où Claude Code les a reçus d'Anthropic, pas de celui où on les lui demande.
    static func dated(_ windows: [String: LimitWindow], config: Data?, now: Date = Date()) -> [String: LimitWindow] {
        guard let d = config, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let ms = (o["cachedUsageUtilization"] as? [String: Any])?["fetchedAtMs"] as? Double,
              ms / 1000 <= now.timeIntervalSince1970 else { return windows }     // inconnu : l'heure de la demande
        return windows.mapValues { var w = $0; w.measuredAt = Date(timeIntervalSince1970: ms / 1000); return w }
    }

    static func decode(_ data: Data, now: Date = Date()) -> Result<[String: LimitWindow], Failure> {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .failure(.failed) }
        // Sans ce marqueur, « /usage » n'a pas été traitée comme une commande : on n'insiste pas.
        guard o["local_command"] as? String == "usage" else { return .failure(.unsupported) }
        guard o["is_error"] as? Bool != true, let text = o["result"] as? String else { return .failure(.failed) }
        let windows = parse(text, now: now)
        return windows.isEmpty ? .failure(.failed) : .success(windows)
    }

    /// Lignes « Current session: 34% used · … · resets Dec 22 at 6pm (Europe/Paris) ».
    static func parse(_ text: String, now: Date = Date()) -> [String: LimitWindow] {
        var out: [String: LimitWindow] = [:]
        for line in text.split(separator: "\n").map(String.init) {
            let key: String
            if line.hasPrefix("Current session:") { key = "five_hour" }
            else if line.hasPrefix("Current week (all models):") { key = "seven_day" }
            else { continue }
            guard let r = line.range(of: #"[0-9]+(\.[0-9]+)?% used"#, options: .regularExpression),
                  let percent = Double(line[r].dropLast("% used".count)) else { continue }
            var reset: Date? = nil
            if let at = line.range(of: "resets ") { reset = date(String(line[at.upperBound...]), now: now) }
            out[key] = LimitWindow(percent: percent, resetsAt: reset, measuredAt: now)
        }
        return out
    }

    /// « Dec 22 at 6pm (Europe/Paris) », « Jan 1, 2027 at 6pm (…) » ou « 5:59pm (…) » : année et jour facultatifs.
    static func date(_ raw: String, now: Date) -> Date? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        var zone = TimeZone.current
        if let open = s.lastIndex(of: "("), let close = s.lastIndex(of: ")"), open < close {
            zone = TimeZone(identifier: String(s[s.index(after: open)..<close])) ?? zone
            s = String(s[..<open]).trimmingCharacters(in: .whitespaces)
        }
        s = s.replacingOccurrences(of: "am", with: "AM").replacingOccurrences(of: "pm", with: "PM")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        for format in ["MMM d, yyyy 'at' h:mma", "MMM d, yyyy 'at' ha", "MMM d 'at' h:mma", "MMM d 'at' ha", "h:mma", "ha"] {
            f.dateFormat = format
            guard let parsed = f.date(from: s) else { continue }
            let hasDay = format.hasPrefix("MMM")
            if format.contains("yyyy") { return parsed }     // année écrite : la date est complète
            var c = cal.dateComponents(hasDay ? [.month, .day, .hour, .minute] : [.hour, .minute], from: parsed)
            let today = cal.dateComponents([.year, .month, .day], from: now)
            c.year = today.year
            if !hasDay { c.month = today.month; c.day = today.day }
            guard let d = cal.date(from: c) else { return nil }
            if d > now.addingTimeInterval(-86400) && hasDay { return d }
            if d > now && !hasDay { return d }
            return cal.date(byAdding: hasDay ? .year : .day, value: 1, to: d)
        }
        return nil
    }

    /// Au-delà, la réponse du compte est trop ancienne pour départager un ancien connecteur.
    static let trust: TimeInterval = 600

    /// Réunit la mesure locale (connecteur) et celle du compte : la plus récente l'emporte, qu'elle monte
    /// ou qu'elle baisse (une réinitialisation peut arriver avant la date prévue).
    static func merge(local: LimitWindow?, account: LimitWindow?, now: Date = Date()) -> LimitWindow? {
        guard var a = account else { return local }
        if let r = a.resetsAt, r <= now { a = LimitWindow(percent: 0, resetsAt: nil, measuredAt: a.measuredAt, didReset: true) }
        guard let l = local else { return a }
        if a.measuredAt >= l.measuredAt || (!l.confirmed && now.timeIntervalSince(a.measuredAt) <= trust) { return a }
        return l
    }

    static func apply(_ account: [String: LimitWindow], to data: RealData, now: Date = Date()) -> RealData {
        var out = data
        out.fiveHour = merge(local: data.fiveHour, account: account["five_hour"], now: now)
        out.sevenDay = merge(local: data.sevenDay, account: account["seven_day"], now: now)
        if !account.isEmpty { out.error = nil }
        return out
    }
}
