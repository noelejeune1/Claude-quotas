import SwiftUI
import AppKit

// MARK: - Tests (ClaudeQuota --selftest) : migration des préférences, données réelles uniquement, états.
// Tout se passe dans un dossier temporaire et des préférences jetables : rien de la machine n'est modifié.

/// Écrit des mesures d'exemple au format du connecteur.
func writeLimitsFixture(_ dir: URL, fiveHour: Double = 42, sevenDay: Double = 63, resetIn: TimeInterval = 7200) {
    let fm = FileManager.default
    try? fm.createDirectory(at: dir.appendingPathComponent("sessions"), withIntermediateDirectories: true)
    let now = Date().timeIntervalSince1970 * 1000
    let reset = Store.iso.string(from: Date().addingTimeInterval(resetIn))
    func write(_ name: String, _ o: Any) {
        try? JSONSerialization.data(withJSONObject: o).write(to: dir.appendingPathComponent(name))
    }
    write("limits.json", ["windows": ["five_hour": ["percentUsed": fiveHour, "resetsAt": reset, "measuredAt": now],
                                      "seven_day": ["percentUsed": sevenDay, "resetsAt": reset, "measuredAt": now]]])
    let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"; day.locale = Locale(identifier: "en_US_POSIX")
    write("history.json", ["days": [day.string(from: Date()): 12.0]])
    write("sessions/x.json", ["sessionId": "x", "updatedAt": now, "percent": 33.0, "tokens": 333_000, "window": 1_000_000])
}

func runSelftest() -> Bool {
    var ok = true
    func check(_ name: String, _ cond: Bool) { print((cond ? "OK   " : "ÉCHEC"), name); if !cond { ok = false } }
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("cq-selftest-\(UUID().uuidString.prefix(8))")
    let limits = root.appendingPathComponent("limits")
    let logs = root.appendingPathComponent("logs/projet")
    let suite = "cq.selftest.\(UUID().uuidString.prefix(8))"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite); try? fm.removeItem(at: root) }
    try? fm.createDirectory(at: limits, withIntermediateDirectories: true)
    try? fm.createDirectory(at: logs, withIntermediateDirectories: true)

    func stored() -> [String: Any] {
        guard let d = defaults.data(forKey: Settings.key) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }
    /// Préférences telles qu'enregistrées par la version 1.0.3 et les précédentes.
    func writeLegacy(_ choice: String, schema: Int?) {
        var o: [String: Any] = [
            "source": choice, "ringMode": "euroPercent", "limitBasis": "tokens",
            "period": "h5", "edge": "left", "autoCheckUpdates": true,
            "models": [["id": "opus", "name": "Claude Opus", "match": "opus", "budget": 10, "inRate": 5,
                        "outRate": 25, "manualPercent": 99, "colorHex": "#B58CFF", "budgetTokens": 50]]
        ]
        o["schema"] = schema
        defaults.set(try! JSONSerialization.data(withJSONObject: o), forKey: Settings.key)
    }
    let keptKeys: Set<String> = ["schema", "period", "edge", "autoCheckUpdates"]

    print("— Migration des préférences")
    for choice in ["real", "live", "manual", "demo", "inconnue"] {
        for schema in [nil, 2] as [Int?] {
            writeLegacy(choice, schema: schema)
            let s = Settings.load(from: defaults)
            check("ancien choix « \(choice) » (format \(schema ?? 1)) : réglages utiles gardés, anciennes clés effacées",
                  s.edge == .left && s.period == .h5 && s.autoCheckUpdates && s.schema == Settings.currentSchema
                  && Set(stored().keys) == keptKeys)
            check("… et relecture identique", Settings.load(from: defaults) == s)
        }
    }
    writeLegacy("manual", schema: 2)
    _ = Settings.load(from: defaults, migrate: false)
    check("lecture sans migration : rien n'est réécrit", stored()["limitBasis"] != nil)
    defaults.set(Data("pas du json".utf8), forKey: Settings.key)
    check("préférences abîmées : valeurs par défaut, sans plantage", Settings.load(from: defaults) == Settings())
    defaults.removeObject(forKey: Settings.key)
    check("aucune préférence : valeurs par défaut", Settings.load(from: defaults) == Settings())

    // Des logs bien réels de tokens : ils ne doivent jamais se transformer en quota.
    let line: [String: Any] = [
        "timestamp": Store.iso.string(from: Date()), "sessionId": "s1", "cwd": "/tmp/projet", "requestId": "r1",
        "message": ["id": "m1", "model": "claude-opus-test", "usage": ["input_tokens": 5_000_000, "output_tokens": 1_000_000]]
    ]
    try? JSONSerialization.data(withJSONObject: line).write(to: logs.appendingPathComponent("s1.jsonl"))

    for (i, model) in ["claude-fable-test", "claude-nouveau-test", "<synthetic>"].enumerated() {
        let other: [String: Any] = [
            "timestamp": Store.iso.string(from: Date()), "sessionId": "s\(i + 2)", "cwd": "/tmp/projet", "requestId": "r\(i + 2)",
            "message": ["id": "m\(i + 2)", "model": model, "usage": ["input_tokens": model == "<synthetic>" ? 0 : 1_000]]
        ]
        try? JSONSerialization.data(withJSONObject: other).write(to: logs.appendingPathComponent("s\(i + 2).jsonl"))
    }

    func store() -> Store {
        Store(persist: false, defaults: defaults, limitsDir: limits, logRoots: [root.appendingPathComponent("logs")])
    }
    func wait(_ s: Store, _ done: () -> Bool) {
        let t0 = Date()
        while !done() && Date().timeIntervalSince(t0) < 10 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    func read(_ s: Store) { s.retry(); wait(s) { s.realLoaded } }
    func pcts(_ s: Store) -> [String] { s.ringRows.prefix(2).map { $0.usedText } }

    print("— Données réelles uniquement, et états")
    writeLegacy("manual", schema: 2)
    let s = store()
    check("avant la première lecture : chargement", s.quotaState == .loading && !s.quotaState.title.isEmpty && !s.quotaState.canRetry)

    read(s)
    check("logs lus (tokens par modèle)", s.modelRows.first { $0.id == "opus" }?.tokens == 6_000_000)
    check("Fable compté, modèle inconnu compté à part",
          s.modelRows.first { $0.id == "fable" }?.tokens == 1_000 && s.modelRows.first { $0.id == "other" }?.tokens == 1_000)
    check("leurs sessions apparaissent, pas les messages sans tokens", Set(s.sessions.map { $0.id }) == ["s1", "s2", "s3"])
    check("sans mesure : « sans données », malgré les logs et l'ancien % saisi à la main",
          s.quotaState == .empty && pcts(s) == ["–", "–"] && s.ringRows.prefix(2).allSatisfy { $0.unknown && $0.pct == 0 })
    check("sans données : message, pas de bouton Réessayer", !s.quotaState.message.isEmpty && !s.quotaState.canRetry)

    try? Data("{ pas du json".utf8).write(to: limits.appendingPathComponent("limits.json"))
    read(s)
    check("fichier abîmé : erreur avec Réessayer", s.quotaState.canRetry && !s.quotaState.message.isEmpty && pcts(s) == ["–", "–"])
    try? Data(#"{"windows":{"five_hour":{"percentUsed":"beaucoup"}}}"#.utf8).write(to: limits.appendingPathComponent("limits.json"))
    read(s)
    check("fenêtre au mauvais format : erreur", s.quotaState.canRetry)

    writeLimitsFixture(limits)
    s.retry()
    check("Réessayer repasse par le chargement", s.quotaState == .loading)
    wait(s) { s.realLoaded }
    check("puis affiche exactement les mesures réelles", s.quotaState == .ready && pcts(s) == ["42%", "63%"])

    writeLimitsFixture(limits, resetIn: -60)
    read(s)
    check("fenêtre terminée : remise à zéro", s.quotaState == .ready && pcts(s) == ["0%", "0%"])

    try? Data(#"{"windows":{}}"#.utf8).write(to: limits.appendingPathComponent("limits.json"))
    read(s)
    check("compte sans limites : sans données", s.quotaState == .empty)

    print("— Accès direct au détail")
    s.detailTab = 1
    s.openDetail()
    check("ouvre le détail sur l'onglet Quotas", s.detailOpen && s.detailTab == 0)

    print(ok ? "TOUT EST OK" : "DES TESTS ONT ÉCHOUÉ")
    return ok
}
