import SwiftUI
import Foundation

// MARK: - Vraies limites (écrites par le connecteur `quota-bridge`, voir mod/)
//
// Claude Code reçoit de l'API le pourcentage utilisé de chaque fenêtre (5 h, 7 j) et connaît le remplissage
// du contexte. Le connecteur les écrit dans ~/.claude/claude-quota/ ; l'app ne fait que les lire.

struct LimitWindow: Equatable {
    var percent: Double          // 0…100, tel que donné par Claude Code
    var resetsAt: Date?
    var measuredAt: Date
    var didReset = false         // la fenêtre mesurée est terminée : la consommation est repartie de zéro
}

struct ContextInfo: Equatable {
    var percent: Double?
    var tokens: Int
    var window: Int
    var updatedAt: Date
}

struct RealData: Equatable {
    var fiveHour: LimitWindow? = nil
    var sevenDay: LimitWindow? = nil
    var contexts: [String: ContextInfo] = [:]     // par identifiant de session

    var isConnected: Bool { fiveHour != nil || sevenDay != nil || !contexts.isEmpty }
    /// Contexte de la session mesurée le plus récemment.
    var latestContext: ContextInfo? { contexts.values.max { $0.updatedAt < $1.updatedAt } }
    var measuredAt: Date? { [fiveHour?.measuredAt, sevenDay?.measuredAt].compactMap { $0 }.max() }
}

enum LimitsReader {
    static var dir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claude-quota")
    }

    static func read(from dir: URL = LimitsReader.dir, now: Date = Date()) -> RealData {
        var out = RealData()
        let fm = FileManager.default
        func json(_ url: URL) -> [String: Any]? {
            guard let d = try? Data(contentsOf: url) else { return nil }
            return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        }
        func date(ms: Any?) -> Date? { (ms as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }

        if let windows = json(dir.appendingPathComponent("limits.json"))?["windows"] as? [String: Any] {
            func window(_ key: String) -> LimitWindow? {
                guard let w = windows[key] as? [String: Any], let p = w["percentUsed"] as? Double,
                      let m = date(ms: w["measuredAt"]) else { return nil }
                let reset = (w["resetsAt"] as? String).flatMap { Store.iso.date(from: $0) ?? Store.iso2.date(from: $0) }
                if let r = reset, r <= now { return LimitWindow(percent: 0, resetsAt: nil, measuredAt: m, didReset: true) }
                return LimitWindow(percent: p, resetsAt: reset, measuredAt: m)
            }
            out.fiveHour = window("five_hour")
            out.sevenDay = window("seven_day")
        }

        let sessions = dir.appendingPathComponent("sessions")
        for url in (try? fm.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
            guard let o = json(url), let id = o["sessionId"] as? String, let t = o["tokens"] as? Int,
                  let w = o["window"] as? Int, let u = date(ms: o["updatedAt"]) else { continue }
            if now.timeIntervalSince(u) > 7 * 86400 { try? fm.removeItem(at: url); continue }   // ménage
            out.contexts[id] = ContextInfo(percent: o["percent"] as? Double, tokens: t, window: w, updatedAt: u)
        }
        return out
    }
}

/// « 2 h 10 », « 3 j 4 h », « 12 min » : temps restant avant la remise à zéro.
func untilStr(_ date: Date?, now: Date = Date()) -> String {
    guard let d = date else { return "" }
    let min = max(1, Int(d.timeIntervalSince(now) / 60))
    if min < 60 { return "\(min) min" }
    if min < 24 * 60 { return "\(min / 60) h \(String(format: "%02d", min % 60))" }
    return "\(min / 1440) j \((min % 1440) / 60) h"
}
