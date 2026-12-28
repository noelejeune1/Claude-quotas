import SwiftUI
import ImageIO
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Captures de contrôle (ClaudeQuota --snapshot <dossier>) : rend la barre et les réglages en PNG,
// avec des données d'exemple (rien n'est lu sur la machine).

@MainActor func runSnapshots(dir: String) {
    _ = NSApplication.shared
    let fixture = URL(fileURLWithPath: dir).appendingPathComponent("donnees-exemple")
    writeLimitsFixture(fixture)
    let s = Store(persist: false, defaults: UserDefaults(suiteName: "cq.snapshot")!, limitsDir: fixture, logRoots: [],
                  historyFile: fixture.appendingPathComponent("historique.json"))
    s.settings.language = CommandLine.arguments.contains("--en") ? .en : .fr
    func shot(_ name: String) {
        let size = s.panelSize
        let v = ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.20, blue: 0.22), Color(red: 0.28, green: 0.48, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RootView(store: s)
        }
        .frame(width: size.width, height: size.height)
        let r = ImageRenderer(content: v)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
        }
    }
    /// La fenêtre des réglages contient de vrais contrôles AppKit : on la dessine hors écran.
    func settingsShot(_ name: String) {
        let host = NSHostingView(rootView: SettingsView(store: s, close: {}))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 660), styleMask: [.titled], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = .windowBackgroundColor
        w.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
        }
    }

    // États sans mesure
    s.detailOpen = true
    shot("etat-chargement")
    s.realLoaded = true
    shot("etat-sans-donnees")
    settingsShot("reglages-sans-donnees")
    s.real.error = "Le fichier limits.json du connecteur est illisible ou abîmé. Il sera réécrit à la prochaine réponse de Claude Code."
    shot("etat-erreur")
    settingsShot("reglages-erreur")
    s.detailOpen = false

    // Avec des mesures
    s.real = LimitsReader.read(from: fixture)
    let now = Date()
    s.usage = ["opus": Usage(input: 900_000, output: 340_000), "sonnet": Usage(input: 700_000, output: 160_000),
               "haiku": Usage(input: 150_000, output: 40_000)]
    s.sessions = [("d1", "mon-site", 5400.0, 60.0, 1_240_000, "opus"), ("d2", "api-backend", 9000, 6000, 860_000, "sonnet"),
                  ("d3", "scripts", 14000, 12500, 190_000, "haiku")].map { id, project, from, to, tokens, model in
        var x = SessionInfo(id: id, project: project, start: now - from, end: now - to)
        x.tokens = tokens; x.models = [model]
        return x
    }
    shot("point")
    s.barHover = true; shot("anneaux")
    s.hoveredID = "r7d"; shot("bulle")
    s.hoveredID = nil; s.detailOpen = true; shot("quotas")
    s.accountFailure = .failed; shot("quotas-perimes")
    s.detailOpen = false; s.hoveredID = "r7d"; shot("bulle-perimee")
    s.hoveredID = nil; s.detailOpen = true; s.accountFailure = nil
    s.detailTab = 1; shot("sessions")
    // Type écrit en toutes lettres : sinon le compilateur abandonne sur les Mac les plus lents.
    let samples: [(project: String, days: Double, tokens: Int, model: String)] = [
        ("mon-site", 12, 41_000_000, "opus"), ("mon-site", 3, 8_200_000, "sonnet"), ("api-backend", 5, 19_500_000, "sonnet"),
        ("scripts", 9, 2_300_000, "haiku"), ("portfolio", 15, 6_100_000, "fable")]
    s.history = samples.enumerated().map { i, x -> HistorySession in
        let start = now - x.days * 86400
        let usage = Usage(input: x.tokens / 20, output: x.tokens / 20, cacheW: x.tokens / 10, cacheR: x.tokens * 8 / 10)
        return HistorySession(id: "h\(i)", path: "/exemple/" + x.project, start: start, end: start + 3600, models: [x.model: usage])
    }
    s.detailTab = 2; shot("historique")
    s.historyProject = "/exemple/mon-site"; shot("historique-projet")
    settingsShot("reglages")
    s.tab = 1; settingsShot("reglages-barre")
    try? FileManager.default.removeItem(at: fixture)
    celebrationShots(dir: dir)
}

/// L'animation de remise à zéro : quelques images fixes + un GIF de toute l'animation (docs/).
@MainActor func celebrationShots(dir: String) {
    let c = Celebration(kind: .fiveHour, previous: 87, start: Date())
    let size = Celebration.size
    func frame(_ t: Double, scale: CGFloat) -> CGImage? {
        let v = ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.20, blue: 0.22), Color(red: 0.28, green: 0.48, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            CelebrationView(c: c, right: true, fixedTime: t)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: v)
        r.scale = scale
        return r.cgImage
    }
    for t in [0.3, 0.9, 1.5, 2.1, 2.45, 3.2, 4.9] {
        if let img = frame(t, scale: 2) {
            let rep = NSBitmapImageRep(cgImage: img)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir + String(format: "/reset-%.2f.png", t)))
        }
    }
    let fps = 25.0
    let n = Int(Celebration.duration * fps) + 8
    let url = URL(fileURLWithPath: dir + "/remise-a-zero.gif") as CFURL
    guard let dest = CGImageDestinationCreateWithURL(url, "com.compuserve.gif" as CFString, n, nil) else { return }
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
    for i in 0..<n {
        if let img = frame(Double(i) / fps, scale: 1.5) { CGImageDestinationAddImage(dest, img, props) }
    }
    CGImageDestinationFinalize(dest)
}

/// ClaudeQuota --scan : affiche ce que l'app lit dans les logs (pour vérifier sans interface).
func runScan() {
    let t0 = Date()
    let real = LimitsReader.read()
    for (n, w) in [("5 h", real.fiveHour), ("7 j", real.sevenDay)] {
        print("limite \(n) : " + (w.map { "\($0.percent) % · remise à zéro dans \(untilStr($0.resetsAt))" } ?? "pas de mesure"))
    }
    if let e = real.error { print("erreur : \(e)") }
    if let c = real.latestContext { print("contexte : \(c.percent ?? 0) % (\(c.tokens) tok sur \(c.window))") }
    let sc = LogScanner()
    let r = sc.scan(periodStart: Period.today.start, cfgs: ModelCfg.all)
    let t1 = Date()
    _ = sc.scan(periodStart: Period.today.start, cfgs: ModelCfg.all)
    let t2 = Date()
    print("fichiers lus : \(r.files) · messages (aujourd'hui) : \(r.messages)")
    print(String(format: "1er passage %.2f s · 2e passage (cache) %.2f s", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1)))
    let h0 = Date()
    let all = sc.history()
    print(String(format: "historique : %d sessions, %@ tok, %d projets (%.2f s)", all.count,
                 tokStr(all.reduce(0) { $0 + $1.usage.total }), History.projects(all).count, Date().timeIntervalSince(h0)))
    for c in ModelCfg.all { print("\(c.name): \((r.usage[c.id] ?? Usage()).total) tokens") }
    let f = DateFormatter(); f.dateFormat = "HH:mm"
    for x in r.sessions { print("session \(x.project) \(f.string(from: x.start))–\(f.string(from: x.end)) \(x.tokens) tok \(x.models) \(x.isLive ? "EN COURS" : "") compactages: \(x.compactions) (-\(x.droppedTokens))") }
}

/// ClaudeQuota --watch : écoute les logs 8 secondes et affiche chaque événement reçu.
func runWatch() {
    var n = 0
    let w = LogWatcher { n += 1; print("événement #\(n) à \(Date())") }
    w.start()
    print(w.isRunning ? "surveillance démarrée sur \(LogScanner.roots.map { $0.path })" : "aucun dossier de logs à surveiller")
    RunLoop.main.run(until: Date().addingTimeInterval(8))
    print("\(n) événement(s) en 8 s")
}

/// ClaudeQuota --check-update : interroge GitHub comme le fait le bouton et affiche le résultat.
func runCheckUpdate() {
    let u = Updater()
    u.check()
    let t0 = Date()
    while u.state == .idle || u.state == .checking, Date().timeIntervalSince(t0) < 20 {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    print("version installée : \(Updater.currentCommit.isEmpty ? "(inconnue)" : Updater.currentCommit)")
    print("résultat : \(u.state)")
}

/// ClaudeQuota --update-selftest <dossier> : teste l'analyse de la release et le remplacement de l'app
/// (sur une copie dans <dossier>, sans toucher à l'app installée).
func runUpdateSelftest(dir: String) {
    var ok = true
    func check(_ name: String, _ cond: Bool) { print((cond ? "OK   " : "ÉCHEC"), name); if !cond { ok = false } }

    // --- analyse de la réponse GitHub
    let sha = String(repeating: "ab", count: 32)
    let good = "https://github.com/\(Updater.repo)/releases/download/latest/ClaudeQuota-macOS.zip"
    func json(body: String, url: String, name: String = "ClaudeQuota-macOS.zip") -> Data {
        let o: [String: Any] = ["body": body, "assets": [["name": name, "browser_download_url": url]]]
        return try! JSONSerialization.data(withJSONObject: o)
    }
    let body = "commit: 0123456789abcdef0123456789abcdef01234567\nsha256: \(sha)\n\nVersion automatique."
    let r = Updater.parse(json(body: body, url: good))
    check("release valide lue", r?.commit == "0123456789abcdef0123456789abcdef01234567" && r?.sha256 == sha)
    check("URL d'un autre hôte refusée", Updater.parse(json(body: body, url: "https://evil.example.com/\(Updater.repo)/releases/download/latest/ClaudeQuota-macOS.zip")) == nil)
    check("URL d'un autre dépôt refusée", Updater.parse(json(body: body, url: "https://github.com/autre/depot/releases/download/latest/ClaudeQuota-macOS.zip")) == nil)
    check("URL http refusée", Updater.parse(json(body: body, url: good.replacingOccurrences(of: "https", with: "http"))) == nil)
    check("somme invalide refusée", Updater.parse(json(body: "commit: 0123456\nsha256: xyz", url: good)) == nil)
    check("asset absent refusé", Updater.parse(json(body: body, url: good, name: "autre.zip")) == nil)
    check("corps vide refusé", Updater.parse(json(body: "", url: good)) == nil)
    if let r = r {
        check("même commit → à jour", !Updater.isNewer(r, than: "0123456789abcdef0123456789abcdef01234567", builtFrom: 0))
        check("commit court identique → à jour", !Updater.isNewer(r, than: "0123456", builtFrom: 0))
        check("autre commit → mise à jour", Updater.isNewer(r, than: "fb6b233", builtFrom: 0))
        check("release plus ancienne que l'app → rien", !Updater.isNewer(r, than: "fb6b233", builtFrom: 1_800_000_000))
        check("version inconnue → mise à jour", Updater.isNewer(r, than: "", builtFrom: 0))
    }

    // --- remplacement de l'app : copie de l'app courante comme « nouvelle version », cible factice avec un marqueur
    let fm = FileManager.default
    let root = URL(fileURLWithPath: dir).appendingPathComponent("selftest-\(UUID().uuidString.prefix(6))")
    let extrait = root.appendingPathComponent("work/extrait")
    let target = root.appendingPathComponent("cible/Claude Quota.app")
    do {
        try fm.createDirectory(at: extrait, withIntermediateDirectories: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        try "ANCIENNE".write(to: target.appendingPathComponent("marqueur.txt"), atomically: true, encoding: .utf8)
        let newApp = extrait.appendingPathComponent("Claude Quota.app")
        try Updater.run("/usr/bin/ditto", [Bundle.main.bundleURL.path, newApp.path])
        try Updater.run("/usr/bin/codesign", ["--verify", "--deep", newApp.path])
        check("codesign valide sur la copie", true)
        try Updater.swap(newApp: newApp, target: target, relaunch: false, waitFor: 999_999)   // pid inexistant : pas d'attente
        Thread.sleep(forTimeInterval: 3)
        check("app remplacée (exécutable présent)", fm.fileExists(atPath: target.appendingPathComponent("Contents/MacOS/ClaudeQuota").path))
        check("ancien contenu retiré", !fm.fileExists(atPath: target.appendingPathComponent("marqueur.txt").path))
        check("sauvegarde .ancienne nettoyée", !fm.fileExists(atPath: target.path + ".ancienne"))
        check("dossier temporaire nettoyé", !fm.fileExists(atPath: root.appendingPathComponent("work").path))
    } catch {
        check("remplacement : \(error)", false)
    }
    try? fm.removeItem(at: root)
    print(ok ? "TOUT EST OK" : "DES TESTS ONT ÉCHOUÉ")
}
