import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Lecture des logs Claude Code (cache, sessions, surveillance en direct)

struct LogEntry {
    let ts: Date
    let model: String
    let usage: Usage
    let session: String
    let project: String
    let key: String
}

/// Un compactage de conversation, tel que noté par Claude Code dans le log.
struct CompactEvent {
    let ts: Date
    let session: String
    let dropped: Int
    let key: String
}

struct SessionInfo: Identifiable {
    let id: String
    var project: String
    var start: Date
    var end: Date
    var tokens = 0
    var cost = 0.0
    var models: [String] = []     // ids de modèles, du plus utilisé au moins utilisé
    var messages = 0
    var compactions = 0
    var droppedTokens = 0         // tokens retirés du contexte par les compactages
    var isLive: Bool { end.timeIntervalSinceNow > -300 }
}

struct ScanResult {
    var usage: [String: Usage] = [:]
    var sessions: [SessionInfo] = []
    var messages = 0
    var files = 0
}

func entryCost(_ m: ModelCfg, _ u: Usage) -> Double {
    (Double(u.input) * m.inRate + Double(u.output) * m.outRate
     + Double(u.cacheW) * m.inRate * 1.25 + Double(u.cacheR) * m.inRate * 0.1) / 1_000_000
}

/// Lit ~/.claude/projects/**/*.jsonl. Chaque fichier n'est relu que s'il a changé (cache par date + taille).
final class LogScanner {
    static var roots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".claude/projects"),
                home.appendingPathComponent(".config/claude/projects")]
    }

    private struct Cached { let mtime: Date; let size: Int; let entries: [LogEntry]; let compacts: [CompactEvent] }
    private var cache: [String: Cached] = [:]
    private static let usageNeedle = Data("\"usage\"".utf8)
    private static let compactNeedle = Data("compact_boundary".utf8)

    func scan(periodStart: Date, cfgs: [ModelCfg]) -> ScanResult {
        let dayStart = Calendar.current.startOfDay(for: Date())
        let cut = min(periodStart, dayStart)          // les sessions du jour doivent toujours être lues
        let fm = FileManager.default
        var seen = Set<String>()
        var latest: [String: LogEntry] = [:]
        var files = 0
        var compacts: [String: CompactEvent] = [:]

        for root in Self.roots {
            guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: []) else { continue }
            for case let url as URL in en where url.pathExtension == "jsonl" {
                let rv = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                guard let m = rv?.contentModificationDate, m >= cut else { continue }
                let size = rv?.fileSize ?? 0
                let parsed: Cached
                if let c = cache[url.path], c.mtime == m, c.size == size {
                    parsed = c
                } else {
                    let p = parse(url)
                    parsed = Cached(mtime: m, size: size, entries: p.entries, compacts: p.compacts)
                    cache[url.path] = parsed
                }
                let entries = parsed.entries
                for c in parsed.compacts where c.ts >= dayStart { compacts[c.key] = c }
                seen.insert(url.path)
                files += 1
                for e in entries where e.ts >= cut { latest[e.key] = e }   // dernière version = tokens finaux
            }
        }
        cache = cache.filter { seen.contains($0.key) }

        var res = ScanResult()
        res.files = files
        var sess: [String: SessionInfo] = [:]
        var modelTokens: [String: [String: Int]] = [:]
        for e in latest.values {
            guard let cfg = cfgs.first(where: { !$0.match.isEmpty && e.model.contains($0.match.lowercased()) }) else { continue }
            if e.ts >= periodStart {
                res.usage[cfg.id, default: Usage()].add(e.usage)
                res.messages += 1
            }
            if e.ts >= dayStart {
                var s = sess[e.session] ?? SessionInfo(id: e.session, project: e.project, start: e.ts, end: e.ts)
                s.start = min(s.start, e.ts)
                s.end = max(s.end, e.ts)
                s.tokens += e.usage.total
                s.cost += entryCost(cfg, e.usage)
                s.messages += 1
                sess[e.session] = s
                modelTokens[e.session, default: [:]][cfg.id, default: 0] += e.usage.total
            }
        }
        for c in compacts.values where sess[c.session] != nil {
            sess[c.session]!.compactions += 1
            sess[c.session]!.droppedTokens += c.dropped
        }
        res.sessions = sess.values.map { s -> SessionInfo in
            var s = s
            s.models = (modelTokens[s.id] ?? [:]).sorted { $0.value > $1.value }.map { $0.key }
            return s
        }.sorted { $0.end > $1.end }
        return res
    }

    private func parse(_ url: URL) -> (entries: [LogEntry], compacts: [CompactEvent]) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return ([], []) }
        var compacts: [CompactEvent] = []
        let folder = url.deletingLastPathComponent().lastPathComponent
        let fileSession = url.deletingPathExtension().lastPathComponent
        var out: [LogEntry] = []
        for line in data.split(separator: 10, omittingEmptySubsequences: true) {
            if line.firstRange(of: Self.compactNeedle) != nil,
               let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
               o["subtype"] as? String == "compact_boundary",
               let ts = o["timestamp"] as? String, let date = Store.iso.date(from: ts) ?? Store.iso2.date(from: ts) {
                let meta = o["compactMetadata"] as? [String: Any]
                let pre = meta?["preTokens"] as? Int ?? 0, post = meta?["postTokens"] as? Int ?? 0
                compacts.append(CompactEvent(ts: date, session: (o["sessionId"] as? String) ?? fileSession,
                                             dropped: post > 0 ? max(0, pre - post) : 0,
                                             key: (o["uuid"] as? String) ?? ts))
                continue
            }
            if line.firstRange(of: Self.usageNeedle) == nil { continue }   // ignore vite les lignes sans tokens
            guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let msg = obj["message"] as? [String: Any],
                  let u = msg["usage"] as? [String: Any],
                  let model = (msg["model"] as? String)?.lowercased(),
                  let ts = obj["timestamp"] as? String,
                  let date = Store.iso.date(from: ts) ?? Store.iso2.date(from: ts)
            else { continue }
            var us = Usage()
            us.input = (u["input_tokens"] as? Int) ?? 0
            us.output = (u["output_tokens"] as? Int) ?? 0
            us.cacheW = (u["cache_creation_input_tokens"] as? Int) ?? 0
            us.cacheR = (u["cache_read_input_tokens"] as? Int) ?? 0
            let session = (obj["sessionId"] as? String) ?? fileSession
            let project = (obj["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? folder
            let key = (msg["id"] as? String ?? UUID().uuidString) + "|" + (obj["requestId"] as? String ?? "")
            out.append(LogEntry(ts: date, model: model, usage: us, session: session, project: project, key: key))
        }
        return (out, compacts)
    }
}

/// Surveille les dossiers de logs (FSEvents) : l'app se met à jour dès que Claude Code écrit.
final class LogWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void
    var isRunning: Bool { stream != nil }

    init(onChange: @escaping () -> Void) { self.onChange = onChange }

    func fire() { onChange() }

    func start() {
        guard stream == nil else { return }
        let paths = (LogScanner.roots + [LimitsReader.dir]).map { $0.path }.filter { FileManager.default.fileExists(atPath: $0) }
        guard !paths.isEmpty else { return }
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info = info else { return }
            Unmanaged<LogWatcher>.fromOpaque(info).takeUnretainedValue().fire()
        }
        guard let s = FSEventStreamCreate(kCFAllocatorDefault, callback, &ctx, paths as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents)) else { return }
        FSEventStreamSetDispatchQueue(s, DispatchQueue.main)
        FSEventStreamStart(s)
        stream = s
    }
}
