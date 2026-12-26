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
    var confirmed = true         // faux : ancien connecteur, qui pouvait ré-horodater un chiffre périmé
}

struct ContextInfo: Equatable {
    var percent: Double?
    var tokens: Int
    var window: Int
    var updatedAt: Date
}

/// Dernier tour d'une session : en cours depuis `since`, ou terminé après `duration`.
struct TurnInfo: Equatable {
    var sessionId: String
    var project: String
    var running: Bool
    var since: Date            // début du tour si en cours, fin sinon
    var duration: TimeInterval?
}

struct RealData: Equatable {
    var turns: [String: TurnInfo] = [:]
    var weekByDay: [String: Double] = [:]        // points de % de la limite 7 j consommés chaque jour
    var usualTurn: TimeInterval? = nil           // durée médiane des derniers tours

    var runningTurns: [TurnInfo] { turns.values.filter { $0.running }.sorted { $0.since < $1.since } }
    var todayOfWeek: Double? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return weekByDay[f.string(from: Date())]
    }
    var fiveHour: LimitWindow? = nil
    var sevenDay: LimitWindow? = nil
    var contexts: [String: ContextInfo] = [:]     // par identifiant de session
    var error: String? = nil                      // fichier des limites présent mais illisible
    var connectorOutdated = false                 // connecteur d'avant la 1.2 : reste bloqué après une réinitialisation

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

        let limitsFile = dir.appendingPathComponent("limits.json")
        let unreadable = L("Le fichier \(limitsFile.lastPathComponent) du connecteur est illisible ou abîmé. Il sera réécrit à la prochaine réponse de Claude Code.",
                           "The connector file \(limitsFile.lastPathComponent) is unreadable or damaged. It will be rewritten at Claude Code's next reply.")
        let file = json(limitsFile)
        let windows = file?["windows"] as? [String: Any]
        if windows?.isEmpty == false { out.connectorOutdated = (file?["v"] as? Int ?? 1) < 2 }
        if windows == nil && fm.fileExists(atPath: limitsFile.path) { out.error = unreadable }
        if let windows = windows {
            func window(_ key: String) -> LimitWindow? {
                guard let w = windows[key] as? [String: Any], let p = w["percentUsed"] as? Double,
                      let m = date(ms: w["measuredAt"]) else { return nil }
                let reset = (w["resetsAt"] as? String).flatMap { Store.iso.date(from: $0) ?? Store.iso2.date(from: $0) }
                let live = w["live"] as? Bool == true
                if let r = reset, r <= now { return LimitWindow(percent: 0, resetsAt: nil, measuredAt: m, didReset: true, confirmed: live) }
                return LimitWindow(percent: p, resetsAt: reset, measuredAt: m, confirmed: live)
            }
            out.fiveHour = window("five_hour")
            out.sevenDay = window("seven_day")
            if out.fiveHour == nil && out.sevenDay == nil && (windows["five_hour"] != nil || windows["seven_day"] != nil) {
                out.error = unreadable
            }
        }

        let sessions = dir.appendingPathComponent("sessions")
        for url in (try? fm.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
            guard let o = json(url), let id = o["sessionId"] as? String, let t = o["tokens"] as? Int,
                  let w = o["window"] as? Int, let u = date(ms: o["updatedAt"]) else { continue }
            if now.timeIntervalSince(u) > 7 * 86400 { try? fm.removeItem(at: url); continue }   // ménage
            out.contexts[id] = ContextInfo(percent: o["percent"] as? Double, tokens: t, window: w, updatedAt: u)
        }
        out.weekByDay = (json(dir.appendingPathComponent("history.json"))?["days"] as? [String: Double]) ?? [:]
        if let d = try? Data(contentsOf: dir.appendingPathComponent("durations.json")),
           let list = (try? JSONSerialization.jsonObject(with: d)) as? [Double], !list.isEmpty {
            out.usualTurn = list.sorted()[list.count / 2] / 1000
        }
        let turns = dir.appendingPathComponent("turns")
        for url in (try? fm.contentsOfDirectory(at: turns, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
            guard let o = json(url), let id = o["sessionId"] as? String, let state = o["state"] as? String,
                  let u = date(ms: o["updatedAt"]) else { continue }
            // un tour « en cours » depuis plus de 6 h : la session a été fermée sans le terminer
            if now.timeIntervalSince(u) > (state == "running" ? 6 * 3600 : 86400) { try? fm.removeItem(at: url); continue }
            out.turns[id] = TurnInfo(sessionId: id, project: o["project"] as? String ?? "session",
                                     running: state == "running", since: u,
                                     duration: (o["durationMs"] as? Double).map { $0 / 1000 })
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
    return "\(min / 1440) \(L("j", "d")) \((min % 1440) / 60) h"
}

/// « 45 s », « 3 min 20 », « 1 h 05 »
func spanStr(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    if s < 60 { return "\(s) s" }
    if s < 3600 { return "\(s / 60) min \(String(format: "%02d", s % 60))" }
    return "\(s / 3600) h \(String(format: "%02d", s % 3600 / 60))"
}

/// Le temps d'un tour : écoulé, puis reste probable d'après la durée habituelle (une estimation, pas une promesse).
func turnStr(_ t: TurnInfo, usual: TimeInterval?, now: Date) -> String {
    if !t.running { return t.duration.map { L("Prêt, fait en \(spanStr($0))", "Ready, done in \(spanStr($0))") } ?? L("Prêt", "Ready") }
    let elapsed = now.timeIntervalSince(t.since)
    var out = L("En cours depuis \(spanStr(elapsed))", "Running for \(spanStr(elapsed))")
    if let u = usual {
        out += elapsed < u ? L(" · encore ≈ \(spanStr(u - elapsed))", " · ≈ \(spanStr(u - elapsed)) left") : L(" · plus long que d'habitude", " · longer than usual")
    }
    return out
}
