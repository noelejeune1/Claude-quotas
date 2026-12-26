import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Fenêtre flottante + app

final class FloatingPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 30, height: 56),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Accepte le clic même quand l'app n'est pas active (panneau non activant).
final class FirstMouseHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Lancement automatique à l'ouverture de session (LaunchAgent, sans dépendre d'une autorisation système).
enum Autostart {
    static let label = "io.github.claudequota"
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static var isOn: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func set(_ on: Bool) {
        if on {
            guard let exe = Bundle.main.executablePath else { return }
            let dict: [String: Any] = [
                "Label": label,
                "ProgramArguments": [exe],
                "RunAtLoad": true,
                "ProcessType": "Interactive",
                "LimitLoadToSessionType": "Aqua"
            ]
            try? FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            (dict as NSDictionary).write(to: plistURL, atomically: true)
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store.shared
    var panel: FloatingPanel!
    var settingsWindow: NSWindow?
    var statusItem: NSStatusItem!
    var flowerIcon: FlowerStatusIcon?
    var bag = Set<AnyCancellable>()
    var timer: Timer?
    var guardTimer: Timer?
    var shrinkWork: DispatchWorkItem?
    var clickMonitor: Any?
    var watcher: LogWatcher?
    var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Une seule instance (le lancement automatique + un double-clic ne doivent pas créer deux barres)
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil)
            return
        }

        NSApp.setActivationPolicy(.accessory)   // pas d'icône dans le Dock : l'app vit en arrière-plan
        store.openSettings = { [weak self] in self?.showSettings() }

        // Lancement automatique : activé par défaut au premier lancement, réglable ensuite
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        if !UserDefaults.standard.bool(forKey: "autostartInitialized") {
            UserDefaults.standard.set(true, forKey: "autostartInitialized")
            Autostart.set(true)
        } else if Autostart.isOn {
            Autostart.set(true)   // rafraîchit le chemin si l'app a bougé
        }
        store.launchAtLogin = Autostart.isOn

        panel = FloatingPanel()
        let host = FirstMouseHost(rootView: RootView(store: store))
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        applyFrame(store.panelSize)
        panel.orderFrontRegardless()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        Task { @MainActor in
            guard let button = self.statusItem.button else { return }
            self.flowerIcon = FlowerStatusIcon(button: button)
            self.flowerIcon?.play()
        }
        buildMenu()
        // changement de langue : le menu est reconstruit
        store.$settings.map { $0.language }.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.buildMenu() } }
            .store(in: &bag)

        store.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.layoutPanel() } }
            .store(in: &bag)
        store.$settings.dropFirst()
            .debounce(for: .seconds(0.5), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.store.refresh() }
            .store(in: &bag)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.applyFrame(self.store.panelSize)
        }

        // Clic ailleurs : referme le panneau détaillé
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.store.detailOpen else { return }
            if !self.panel.frame.contains(NSEvent.mouseLocation) { self.store.detailOpen = false }
        }

        // Filet de sécurité : si la souris est sortie sans que l'événement de sortie arrive, on referme
        guardTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let m = self.store.mode
            guard m == .rings || (m == .card && self.store.pinnedID == nil) else { return }
            if !self.panel.frame.contains(NSEvent.mouseLocation) { self.store.setBar(false) }
        }

        layoutPanel()
        store.refresh()
        store.refreshAccount()
        // Mise à jour en direct : dès que Claude Code écrit dans ses logs. Le minuteur sert de filet de sécurité
        // (et démarre la surveillance si le dossier de logs n'existait pas encore).
        watcher = LogWatcher { [weak self] in self?.store.scheduleRefresh() }
        watcher?.start()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.watcher?.start()
            self?.store.refresh()
            self?.store.refreshAccount()
        }

        // Vérification des mises à jour : seulement si l'utilisateur l'a activée (au lancement, puis toutes les 6 h)
        if store.settings.autoCheckUpdates { store.updater.check() }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            guard let self = self, self.store.settings.autoCheckUpdates else { return }
            self.store.updater.check()
        }
    }

    func buildMenu() {
        let menu = NSMenu()
        let d = NSMenuItem(title: L("Afficher les quotas", "Show quotas"), action: #selector(showDetailAction), keyEquivalent: "")
        let s = NSMenuItem(title: L("Réglages…", "Settings…"), action: #selector(showSettingsAction), keyEquivalent: ",")
        let r = NSMenuItem(title: L("Actualiser", "Refresh"), action: #selector(refreshAction), keyEquivalent: "r")
        let u = NSMenuItem(title: L("Rechercher une mise à jour…", "Check for updates…"), action: #selector(updateAction), keyEquivalent: "")
        d.target = self; s.target = self; r.target = self; u.target = self
        menu.addItem(d)
        menu.addItem(s)
        menu.addItem(r)
        menu.addItem(u)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("Quitter", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    // Double-clic sur l'app alors qu'elle tourne déjà : ouvre les réglages
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applyFrame(_ size: CGSize) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        let x = store.settings.edge == .right ? vf.maxX - size.width : vf.minX
        let y = vf.midY - size.height / 2
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    /// La fenêtre grandit tout de suite (le contenu s'anime dedans) et ne rétrécit qu'après
    /// l'animation de sortie, pour ne pas couper le contenu ni bloquer les clics derrière.
    func layoutPanel() {
        let target = store.panelSize
        let cur = panel.frame.size
        shrinkWork?.cancel()
        let grows = target.width > cur.width + 0.5 || target.height > cur.height + 0.5
        let same = abs(target.width - cur.width) < 0.5 && abs(target.height - cur.height) < 0.5
        let edgeChanged: Bool = {
            guard let screen = NSScreen.main ?? NSScreen.screens.first else { return false }
            let vf = screen.visibleFrame
            let want = store.settings.edge == .right ? vf.maxX - cur.width : vf.minX
            return abs(panel.frame.minX - want) > 0.5
        }()
        if same { if edgeChanged { applyFrame(cur) }; return }
        if grows {
            applyFrame(CGSize(width: max(cur.width, target.width), height: max(cur.height, target.height)))
        }
        let after = panel.frame.size
        if abs(after.width - target.width) > 0.5 || abs(after.height - target.height) > 0.5 {
            let w = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.applyFrame(self.store.panelSize)
            }
            shrinkWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: w)
        }
    }

    @objc func showSettingsAction() { showSettings() }
    @objc func refreshAction() { store.forceRefresh() }
    @objc func updateAction() {
        store.tab = 2
        showSettings()
        store.updater.check()
    }
    @objc func showDetailAction() { store.openDetail() }

    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 660),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Claude Quota"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(store: store, close: { [weak w] in w?.orderOut(nil) }))
            w.center()
            settingsWindow = w
        }
        store.detailOpen = false
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
