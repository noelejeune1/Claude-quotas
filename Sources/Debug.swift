import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Captures de contrôle (ClaudeQuota --snapshot <dossier>) : rend la barre dans chaque état en PNG

@MainActor func runSnapshots(dir: String) {
    _ = NSApplication.shared
    let s = Store(persist: false)
    s.settings.source = .demo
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
    shot("1-point")
    s.barHover = true; shot("2-anneaux")
    s.hoveredID = "sonnet"; shot("3-bulle")
    s.pinnedID = nil; s.hoveredID = nil; s.detailOpen = true; shot("4-detail")
    s.detailTab = 1; shot("5-sessions")
    s.detailTab = 0; s.settings.limitBasis = .tokens; shot("6-tokens")

    // Mode réel, avec les mesures présentes sur cette machine
    s.settings.source = .real
    s.real = LimitsReader.read()
    s.refresh()
    RunLoop.main.run(until: Date().addingTimeInterval(3))
    // tour et historique d'exemple, pour voir la mise en page
    s.real.turns = ["x": TurnInfo(sessionId: "x", project: "mon-site", running: true, since: Date().addingTimeInterval(-95), duration: nil)]
    s.real.usualTurn = 180
    s.real.weekByDay = ["\({ let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }())": 12]
    shot("7-reel")
    s.detailTab = 1; shot("8-reel-sessions")
    s.detailTab = 0; s.detailOpen = false; s.barHover = true; s.hoveredID = "r7d"; shot("9-reel-bulle")
}

/// ClaudeQuota --scan : affiche ce que l'app lit dans les logs (pour vérifier sans interface).
func runScan() {
    let cfgs = Settings.defaultModels
    let t0 = Date()
    let real = LimitsReader.read()
    for (n, w) in [("5 h", real.fiveHour), ("7 j", real.sevenDay)] {
        print("limite \(n) : " + (w.map { "\($0.percent) % · remise à zéro dans \(untilStr($0.resetsAt))" } ?? "pas de mesure"))
    }
    if let c = real.latestContext { print("contexte : \(c.percent ?? 0) % (\(c.tokens) tok sur \(c.window))") }
    let sc = LogScanner()
    let r = sc.scan(periodStart: Period.today.start, cfgs: cfgs)
    let t1 = Date()
    _ = sc.scan(periodStart: Period.today.start, cfgs: cfgs)
    let t2 = Date()
    print("fichiers lus : \(r.files) · messages (aujourd'hui) : \(r.messages)")
    print(String(format: "1er passage %.2f s · 2e passage (cache) %.2f s", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1)))
    for c in cfgs { let u = r.usage[c.id] ?? Usage(); print("\(c.name): \(u.total) tokens · \(eur(entryCost(c, u)))") }
    let f = DateFormatter(); f.dateFormat = "HH:mm"
    for x in r.sessions { print("session \(x.project) \(f.string(from: x.start))–\(f.string(from: x.end)) \(x.tokens) tok \(eur(x.cost)) \(x.models) \(x.isLive ? "EN COURS" : "") compactages: \(x.compactions) (-\(x.droppedTokens))") }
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
