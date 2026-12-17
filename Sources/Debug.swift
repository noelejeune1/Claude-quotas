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
}

/// ClaudeQuota --scan : affiche ce que l'app lit dans les logs (pour vérifier sans interface).
func runScan() {
    let cfgs = Settings.defaultModels
    let t0 = Date()
    let sc = LogScanner()
    let r = sc.scan(periodStart: Period.today.start, cfgs: cfgs)
    let t1 = Date()
    _ = sc.scan(periodStart: Period.today.start, cfgs: cfgs)
    let t2 = Date()
    print("fichiers lus : \(r.files) · messages (aujourd'hui) : \(r.messages)")
    print(String(format: "1er passage %.2f s · 2e passage (cache) %.2f s", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1)))
    for c in cfgs { let u = r.usage[c.id] ?? Usage(); print("\(c.name): \(u.total) tokens · \(eur(entryCost(c, u)))") }
    let f = DateFormatter(); f.dateFormat = "HH:mm"
    for x in r.sessions { print("session \(x.project) \(f.string(from: x.start))–\(f.string(from: x.end)) \(x.tokens) tok \(eur(x.cost)) \(x.models) \(x.isLive ? "EN COURS" : "")") }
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
