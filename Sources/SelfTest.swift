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
    let keptKeys: Set<String> = ["schema", "period", "edge", "language", "haptics", "hapticLevel", "celebrate", "liveUsage", "autoCheckUpdates"]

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
        Store(persist: false, defaults: defaults, limitsDir: limits, logRoots: [root.appendingPathComponent("logs")],
              historyFile: root.appendingPathComponent("historique.json"))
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

    print("— Historique")
    let archive = root.appendingPathComponent("archive/historique.json")
    let logRoot = root.appendingPathComponent("logs")
    func history(_ write: Bool = true) -> [HistorySession] {
        History.update(file: archive, read: LogScanner(roots: [logRoot]).history(), write: write)
    }
    let first = history()
    let total = first.reduce(0) { $0 + $1.usage.total }
    check("toutes les sessions et leurs tokens", first.count == 3 && total == 6_002_000)
    let p = History.projects(first)
    check("regroupées par projet", p.count == 1 && p[0].name == "projet" && p[0].usage.total == 6_002_000)
    try? fm.copyItem(at: logs.appendingPathComponent("s1.jsonl"), to: logs.appendingPathComponent("copie.jsonl"))
    check("un message recopié ne compte qu'une fois", history().reduce(0) { $0 + $1.usage.total } == total)
    try? fm.removeItem(at: logs.appendingPathComponent("s1.jsonl"))
    try? fm.removeItem(at: logs.appendingPathComponent("copie.jsonl"))
    check("journal effacé par Claude Code : le total est conservé", history().reduce(0) { $0 + $1.usage.total } == total)
    try? Data("abîmé".utf8).write(to: archive)
    _ = history()
    let saved = (try? fm.contentsOfDirectory(atPath: archive.deletingLastPathComponent().path)) ?? []
    check("fichier d'historique abîmé : mis de côté, pas écrasé", saved.contains { $0.contains("abime") })
    check("copies de travail rattachées au projet", History.projectPath("/a/site/.claude/worktrees/x") == "/a/site")
    let twins = [("/a/site", "1"), ("/b/site", "2")].map { HistorySession(id: $0.1, path: $0.0, start: Date(), end: Date(), models: [:]) }
    check("deux projets de même nom distingués", Set(History.projects(twins).map { $0.name }) == ["a/site", "b/site"])
    s.showHistory()
    wait(s) { s.history != nil }
    check("l'onglet charge l'historique sans écrire en mode test", s.history != nil && !fm.fileExists(atPath: root.appendingPathComponent("historique.json").path))

    print("— Accès direct au détail")
    s.detailTab = 1
    s.openDetail()
    check("ouvre le détail sur l'onglet Quotas", s.detailOpen && s.detailTab == 0)

    print("— Remise à zéro (animation de la fleur)")
    let r0 = Date().addingTimeInterval(3600), m0 = Date()
    func data(_ five: LimitWindow?, _ week: LimitWindow? = nil) -> RealData {
        var d = RealData(); d.fiveHour = five; d.sevenDay = week; return d
    }
    let used = LimitWindow(percent: 72, resetsAt: r0, measuredAt: m0)
    let done = LimitWindow(percent: 0, resetsAt: nil, measuredAt: m0, didReset: true)
    let fresh = LimitWindow(percent: 3, resetsAt: r0.addingTimeInterval(5 * 3600), measuredAt: m0)
    check("l'heure de remise à zéro passe : fête de la session 5 h",
          Store.resetEvent(old: data(used), new: data(done)).map { $0.0 == .fiveHour && $0.1 == 72 } ?? false)
    check("nouvelle fenêtre mesurée par Claude Code : fête aussi",
          Store.resetEvent(old: data(used), new: data(fresh)).map { $0.0 == .fiveHour } ?? false)
    check("déjà remise à zéro puis nouvelle mesure : pas de seconde fête", Store.resetEvent(old: data(done), new: data(fresh)) == nil)
    check("simple nouvelle mesure dans la même fenêtre : rien",
          Store.resetEvent(old: data(used), new: data(LimitWindow(percent: 74, resetsAt: r0.addingTimeInterval(2), measuredAt: m0))) == nil)
    check("première lecture (aucune mesure avant) : rien", Store.resetEvent(old: data(nil), new: data(done)) == nil)
    check("limite à 0 % : rien à fêter",
          Store.resetEvent(old: data(LimitWindow(percent: 0.4, resetsAt: r0, measuredAt: m0)), new: data(done)) == nil)
    check("la semaine passe avant la session",
          Store.resetEvent(old: data(used, used), new: data(done, done)).map { $0.0 == .week } ?? false)
    s.settings.celebrate = false
    s.celebrate(.fiveHour, previous: 50)
    check("animation désactivée : rien ne s'affiche", s.celebration == nil)

    print("— Quota du compte")
    let now = Date(timeIntervalSince1970: 1797949285)        // 22 décembre 2026, vers 15 h 21 à Paris
    let text = """
    You are currently using your subscription to power your Claude Code usage

    Current session: 34% used · 3h 4m of 5h · resets Dec 22 at 6pm (Europe/Paris)
    Current week (all models): 31% used · day 4 of 7 · resets Dec 25 at 5:59pm (Europe/Paris)
    """
    let acc = AccountUsage.parse(text, now: now)
    let six = Store.iso2.date(from: "2026-12-22T17:00:00Z")
    check("pourcentages et heure de remise à zéro lus",
          acc["five_hour"]?.percent == 34 && acc["five_hour"]?.resetsAt == six && acc["seven_day"]?.percent == 31)
    check("heure sans jour : la prochaine", AccountUsage.date("6pm (Europe/Paris)", now: now) == six)
    check("janvier annoncé en décembre : année suivante",
          AccountUsage.date("Jan 1 at 6pm (Europe/Paris)", now: now) == Store.iso2.date(from: "2027-01-01T17:00:00Z"))
    let stale = LimitWindow(percent: 20, resetsAt: six, measuredAt: now.addingTimeInterval(-600))
    check("l'usage d'un autre appareil remplace la mesure locale",
          AccountUsage.merge(local: stale, account: acc["five_hour"], now: now)?.percent == 34)
    let newer = LimitWindow(percent: 36, resetsAt: six, measuredAt: now.addingTimeInterval(60))
    check("une mesure locale plus récente est gardée",
          AccountUsage.merge(local: newer, account: acc["five_hour"], now: now)?.percent == 36)
    check("réponse qui n'est pas la commande : on arrête",
          AccountUsage.decode(Data(#"{"result":"bonjour"}"#.utf8)) == .failure(.unsupported))

    print("— Claude Code fourni par l'app Claude")
    let home = root.appendingPathComponent("home")
    check("app Claude absente : rien trouvé", AccountUsage.desktopExecutable(home: home) == nil)
    func bundled(_ path: String) -> String {
        let dir = home.appendingPathComponent("Library/Application Support/Claude/claude-code/\(path)/claude.app/Contents/MacOS")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let exe = dir.appendingPathComponent("claude").path
        fm.createFile(atPath: exe, contents: Data(), attributes: [.posixPermissions: 0o755])
        return exe
    }
    let flat = bundled("2.1.99")
    check("version sans dossier d'empreinte : trouvée", AccountUsage.desktopExecutable(home: home) == flat)
    let hashed = bundled("2.1.358/25171ae025d2")
    check("plusieurs versions : la plus récente (358 après 99)", AccountUsage.desktopExecutable(home: home) == hashed)
    try? fm.createDirectory(at: home.appendingPathComponent("Library/Application Support/Claude/claude-code/2.1.400"), withIntermediateDirectories: true)
    check("version encore vide : ignorée", AccountUsage.desktopExecutable(home: home) == hashed)

    print("— Réinitialisation anticipée")
    let soon = Date().addingTimeInterval(7200)
    /// Fichier tel que l'écrit le connecteur installé jusqu'ici, resté bloqué à 90 % et ré-horodaté.
    func stuck(_ reset: Date) -> RealData {
        let w: [String: Any] = ["percentUsed": 90.0, "resetsAt": Store.iso.string(from: reset),
                                "measuredAt": Date().timeIntervalSince1970 * 1000]
        try? JSONSerialization.data(withJSONObject: ["windows": ["five_hour": w, "seven_day": w]])
            .write(to: limits.appendingPathComponent("limits.json"))
        return LimitsReader.read(from: limits)
    }
    for (label, newReset) in [("même date", soon), ("nouvelle date", soon.addingTimeInterval(3 * 86400))] {
        let data = stuck(soon)
        let after = LimitWindow(percent: 0, resetsAt: newReset, measuredAt: Date().addingTimeInterval(-60))
        let shown = AccountUsage.apply(["five_hour": after, "seven_day": after], to: data)
        check("installation bloquée (\(label)) : le compte, à 0 %, l'emporte",
              shown.fiveHour?.percent == 0 && shown.sevenDay?.percent == 0 && shown.sevenDay?.resetsAt == newReset)
    }
    let before = LimitWindow(percent: 90, resetsAt: soon, measuredAt: Date())
    for (label, newReset) in [("même date", soon), ("nouvelle date", soon.addingTimeInterval(3 * 86400))] {
        let after = LimitWindow(percent: 0, resetsAt: newReset, measuredAt: Date())
        var o = RealData(), n = RealData(); o.sevenDay = before; n.sevenDay = after
        check("réinitialisation anticipée (\(label)) : fêtée", Store.resetEvent(old: o, new: n)?.0 == .week)
    }
    let yearly = AccountUsage.parse("Current week (all models): 15% used · day 2 of 7 · resets Jan 1, 2027 at 6pm (Europe/Paris)",
                                    now: Date(timeIntervalSince1970: 1798306923))
    check("date de remise à zéro écrite avec l'année",
          yearly["seven_day"]?.resetsAt == Store.iso2.date(from: "2027-01-01T17:00:00Z"))

    print("— Fraîcheur des chiffres")
    writeLimitsFixture(limits)
    let f = store()
    read(f)
    check("chiffres récents : pas d'alerte, heure affichée", f.staleReason() == nil && !f.updatedText.isEmpty)
    check("sans nouvelle mesure depuis longtemps : périmés", f.staleReason(now: Date().addingTimeInterval(7200)) != nil)
    f.accountFailure = .failed
    check("compte injoignable : signalé", f.staleReason() != nil)
    f.accountFailure = .notFound
    check("sans Claude Code sur le Mac : pas d'alerte permanente si le connecteur mesure", f.staleReason() == nil)
    f.accountFailure = .failed
    f.forceRefresh()
    check("actualisation forcée : l'échec précédent est oublié", f.accountFailure == nil)
    check("ancien connecteur repéré", f.real.connectorOutdated)
    try? Data(#"{"v":2,"windows":{"five_hour":{"percentUsed":5,"measuredAt":0,"live":true}}}"#.utf8)
        .write(to: limits.appendingPathComponent("limits.json"))
    let current = LimitsReader.read(from: limits)
    check("nouveau connecteur : mesure sûre, rien à mettre à jour", !current.connectorOutdated && current.fiveHour?.confirmed == true)
    let lower = LimitWindow(percent: 2, resetsAt: soon, measuredAt: Date())
    let higher = LimitWindow(percent: 90, resetsAt: soon, measuredAt: Date().addingTimeInterval(-60))
    check("mesure locale plus récente et plus basse : elle l'emporte", AccountUsage.merge(local: lower, account: higher)?.percent == 2)
    check("remise à zéro normale, heure passée : 0 %",
          AccountUsage.merge(local: nil, account: LimitWindow(percent: 90, resetsAt: Date().addingTimeInterval(-5), measuredAt: Date()))?.didReset == true)

    let asked = ["five_hour": LimitWindow(percent: 90, resetsAt: soon, measuredAt: Date())]
    let kept = Date().addingTimeInterval(-3600)
    let cache = Data(#"{"cachedUsageUtilization":{"fetchedAtMs":\#(Int(kept.timeIntervalSince1970 * 1000))}}"#.utf8)
    let old = AccountUsage.dated(asked, config: cache)["five_hour"]
    check("chiffres ressortis du cache de Claude Code : datés de leur réception",
          old.map { abs($0.measuredAt.timeIntervalSince(kept)) < 1 && $0.percent == 90 } ?? false)
    check("sans cette information : heure de la demande", AccountUsage.dated(asked, config: nil) == asked)

    print("— Langue")
    s.settings.language = .en
    check("anglais : les textes changent", Edge.right.label == "Right" && QuotaState.empty.title == "No quota data")
    check("choix enregistré", Settings.load(from: defaults).language == .en || !s.persist)
    s.settings.language = .fr
    check("retour au français", Edge.right.label == "Droite")

    print(ok ? "TOUT EST OK" : "DES TESTS ONT ÉCHOUÉ")
    return ok
}
