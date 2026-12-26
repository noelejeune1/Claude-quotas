import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Store

final class Store: ObservableObject {
    static let shared = Store()

    @Published var settings: Settings { didSet { AppLanguage.current = settings.language; save() } }
    @Published var usage: [String: Usage] = [:]
    @Published var sessions: [SessionInfo] = []
    @Published var detailTab = 0
    @Published var real = RealData()          // vraies limites lues dans ~/.claude/claude-quota
    @Published var realLoaded = false         // la première lecture est terminée
    @Published var history: [HistorySession]? = nil     // nil : pas encore lu
    @Published var historyProject: String? = nil        // projet ouvert dans l'onglet Historique
    private var historyDate = Date.distantPast
    private let historyFile: URL
    private let historyScanner: LogScanner
    private let scanner: LogScanner
    private let limitsDir: URL
    private let defaults: UserDefaults
    let updater = Updater()
    private var refreshing = false
    private var pendingRefresh = false
    private var refreshWork: DispatchWorkItem?
    @Published var hoveredID: String? = nil
    @Published var pinnedID: String? = nil
    @Published var barHover = false
    @Published var detailOpen = false
    @Published var barVisible = false      // la barre est à l'écran (reste un instant pendant qu'elle se referme)
    @Published var grown = false           // la « goutte » est déployée
    @Published var celebration: Celebration? = nil      // la fleur fête une remise à zéro
    private var pendingCelebration: (Celebration.Kind, Double)?
    var lastCardID: String? = nil
    private var hideWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    @Published var tab: Int = 0
    @Published var launchAtLogin: Bool = false
    var openSettings: () -> Void = {}
    /// Quota du compte entier (tous les appareils), demandé à Claude Code.
    private(set) var accountWindows: [String: LimitWindow] = [:]
    @Published var accountFailure: AccountUsage.Failure? = nil
    @Published var accountSuccess: Date? = nil        // dernière réponse du compte
    @Published var accountBusy = false
    private var accountAsked = Date.distantPast
    static var snapshotMode = false
    let persist: Bool
    private var barWork: DispatchWorkItem?
    private var rowWork: DispatchWorkItem?
    private var barOpenedAt = Date.distantPast

    private let queue = DispatchQueue(label: "claudequota.scan", qos: .utility)
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let iso2 = ISO8601DateFormatter()

    init(persist: Bool = true, defaults: UserDefaults = .standard,
         limitsDir: URL = LimitsReader.dir, logRoots: [URL] = LogScanner.roots, historyFile: URL = History.file) {
        self.historyFile = historyFile
        historyScanner = LogScanner(roots: logRoots)
        self.persist = persist
        self.defaults = defaults
        self.limitsDir = limitsDir
        scanner = LogScanner(roots: logRoots)
        settings = Settings.load(from: defaults, migrate: persist)
        AppLanguage.current = settings.language
        Publishers.CombineLatest4($barHover, $hoveredID, $pinnedID, $detailOpen)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.syncOpen()
                // la barre s'ouvre : la fête s'arrête ; elle se referme : une fête en attente peut commencer
                if self.wantOpen { self.celebration = nil }
                else if let (k, p) = self.pendingCelebration {
                    self.pendingCelebration = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.celebrate(k, previous: p) }
                }
            }
            .store(in: &cancellables)
    }

    func save() {
        if persist { settings.save(to: defaults) }
    }

    var quotaState: QuotaState { QuotaState(real, loaded: realLoaded) }

    /// Tokens consommés par modèle sur la période choisie, d'après les logs.
    var modelRows: [Row] {
        ModelCfg.all.map { Row(cfg: $0, tokens: usage[$0.id]?.total ?? 0) }
    }

    /// Les trois anneaux, uniquement d'après les mesures de Claude Code : 5 h, 7 jours, contexte.
    var ringRows: [Row] {
        func row(_ id: String, _ name: String, _ color: String, _ pct: Double?, _ tokens: Int, _ note: String) -> Row {
            Row(cfg: ModelCfg(id: id, name: name, colorHex: color), pct: (pct ?? 0) / 100, tokens: tokens,
                usedText: pct.map { String(format: "%.0f%%", $0) } ?? "–",
                leftText: pct.map { String(format: "%.0f%%", max(0, 100 - $0)) } ?? "–",
                note: note, unknown: pct == nil)
        }
        func note(_ w: LimitWindow?) -> String {
            guard let w = w else { return "" }
            return w.didReset ? L("remise à zéro", "reset") : (w.resetsAt == nil ? "" : "↻ " + untilStr(w.resetsAt))
        }
        let c = real.latestContext
        return [row("r5h", L("Session 5 h", "5 h session"), "#B58CFF", real.fiveHour?.percent, 0, note(real.fiveHour)),
                row("r7d", L("Semaine 7 j", "7 d week"), "#F26B6B", real.sevenDay?.percent, 0, note(real.sevenDay)),
                row("rctx", L("Contexte", "Context"), "#4FE3C1", c?.percent, c?.tokens ?? 0, c.map { tokStr($0.tokens) } ?? "")]
    }

    /// La limite la plus proche d'être atteinte donne la couleur ; gris tant qu'il n'y a pas de mesure.
    var dotColor: Color {
        switch quotaState {
        case .loading, .empty: return Color(white: 0.55)
        case .failed: return Color(hex: "#FFB547")
        case .ready:
            if staleReason() != nil { return Color(white: 0.55) }     // chiffres périmés : pas de vert rassurant
            let p = ringRows.prefix(2).map { $0.pct }.max() ?? 0
            return p >= 1 ? Color(hex: "#F26B6B") : (p >= 0.8 ? Color(hex: "#FFB547") : Color(hex: "#4FE3C1"))
        }
    }

    // MARK: États de la barre : point → anneaux → bulle → détail

    enum BarMode { case dot, rings, card, detail }

    var mode: BarMode {
        if detailOpen { return .detail }
        if hoveredID != nil || pinnedID != nil { return .card }
        return barHover ? .rings : .dot
    }

    var wantOpen: Bool { barHover || hoveredID != nil || pinnedID != nil || detailOpen }
    var barShown: Bool { Store.snapshotMode ? wantOpen : barVisible }
    var isGrown: Bool { Store.snapshotMode ? wantOpen : grown }

    var pillH: CGFloat {
        let n = CGFloat(ringRows.count)
        return n * rowH + n * 10 + 34 + 24
    }

    /// Ouvre / referme la barre : la forme se déploie, et ne disparaît qu'une fois refermée.
    func syncOpen() {
        if let c = cardID { lastCardID = c }
        if wantOpen {
            hideWork?.cancel(); hideWork = nil
            if !barVisible { barVisible = true }
            if !grown { DispatchQueue.main.async { [weak self] in self?.grown = true } }
        } else if grown || barVisible {
            grown = false
            if hideWork == nil {
                let w = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    self.hideWork = nil
                    if !self.wantOpen { self.barVisible = false }
                }
                hideWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: w)
            }
        }
    }

    let rowH: CGFloat = 70

    /// Bulle affichée : l'anneau survolé, sinon l'anneau épinglé (pas dans le panneau détaillé).
    var cardID: String? { detailOpen ? nil : (hoveredID ?? pinnedID) }

    /// Taille de la fenêtre pour l'état courant (le contenu s'anime dedans).
    var panelSize: CGSize {
        let n = CGFloat(ringRows.count)
        let pillH = n * rowH + n * 10 + 34 + 24
        let pillW = ringColumn + 24 + 6
        switch mode {
        case .dot where celebration != nil: return Celebration.size
        case .dot: return CGSize(width: 30, height: 56)
        case .rings: return CGSize(width: pillW + 6, height: pillH + 24)
        case .card: return CGSize(width: cardOverlap + cardWidth + 24, height: pillH + 24)
        case .detail: return CGSize(width: pillW + 10 + 392, height: max(pillH, detailHeight) + 24)
        }
    }

    /// Survol de la barre (avec un délai à la sortie pour éviter les clignotements).
    /// Petite vibration du trackpad (Force Touch), comme Boring Notch. Sans effet ailleurs.
    /// macOS ne règle pas la force de la vibration : on la fait varier en enchaînant plusieurs impulsions.
    /// `boost` baisse ou monte le niveau choisi (les anneaux vibrent un cran plus doucement que la barre).
    func tick(boost: Int = 0) {
        guard settings.haptics, !Store.snapshotMode else { return }
        Store.pulse(level: settings.hapticLevel + boost)
    }

    static func pulse(level: Int) {
        let l = min(max(level, 1), 5)
        typealias P = NSHapticFeedbackManager.FeedbackPattern
        let seq: [[(Double, P)]] = [
            [(0, .alignment)],
            [(0, .levelChange)],
            [(0, .levelChange), (0.05, .alignment)],
            [(0, .levelChange), (0.05, .levelChange), (0.10, .alignment)],
            [(0, .generic), (0.04, .levelChange), (0.08, .levelChange), (0.12, .generic), (0.16, .levelChange)]]
        let performer = NSHapticFeedbackManager.defaultPerformer
        for (delay, pattern) in seq[l - 1] {
            if delay == 0 { performer.perform(pattern, performanceTime: .now) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { performer.perform(pattern, performanceTime: .now) } }
        }
    }

    func setBar(_ inside: Bool) {
        if inside {
            barWork?.cancel(); barWork = nil
            if !barHover { barOpenedAt = Date(); barHover = true; tick(); refreshAccount(minAge: 30) }
        } else if barWork == nil && barHover {
            let w = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.barWork = nil
                self.barHover = false
                self.hoveredID = nil
            }
            barWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
        }
    }

    /// Survol d'un anneau. Quand aucune bulle n'est ouverte, on attend que la barre ait fini de
    /// s'ouvrir et que la souris se soit posée (0,35 s) : plus de bulle qui jaillit d'un coup.
    /// Quand une bulle est déjà ouverte, elle glisse tout de suite vers l'anneau survolé.
    func setRow(_ id: String, _ inside: Bool) {
        rowWork?.cancel(); rowWork = nil
        if inside {
            setBar(true)
            if hoveredID == id { return }
            if hoveredID != nil || pinnedID != nil { hoveredID = id; tick(boost: -1); return }
            let settle = max(0.35, barOpenedAt.timeIntervalSinceNow + 0.9)
            let w = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.rowWork = nil
                self.hoveredID = id
                self.tick(boost: -1)
            }
            rowWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + settle, execute: w)
        } else if hoveredID == id {
            let w = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.rowWork = nil
                if self.hoveredID == id { self.hoveredID = nil }
            }
            rowWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: w)
        }
    }

    func toggleDetail() { detailOpen.toggle() }

    // MARK: Remise à zéro des limites

    /// Une limite vient-elle d'être remise à zéro ? (la semaine passe avant la session de 5 h)
    /// Renvoie le type et le pourcentage utilisé juste avant.
    static func resetEvent(old: RealData, new: RealData) -> (Celebration.Kind, Double)? {
        func didReset(_ o: LimitWindow?, _ n: LimitWindow?) -> Double? {
            guard let o = o, let n = n, !o.didReset, o.percent >= 1 else { return nil }
            if n.didReset { return o.percent }                       // l'heure de remise à zéro est passée
            // nouvelle fenêtre mesurée par Claude Code : échéance repoussée et consommation repartie plus bas
            if let ro = o.resetsAt, let rn = n.resetsAt, rn.timeIntervalSince(ro) > 600, n.percent < o.percent {
                return o.percent
            }
            // réinitialisation anticipée : chute nette, quelle que soit la date annoncée
            if n.percent < o.percent / 2 && o.percent - n.percent >= 5 { return o.percent }
            return nil
        }
        if let p = didReset(old.sevenDay, new.sevenDay) { return (.week, p) }
        if let p = didReset(old.fiveHour, new.fiveHour) { return (.fiveHour, p) }
        return nil
    }

    /// Lance l'animation de la fleur. Si la barre est ouverte, elle attend qu'elle se referme.
    /// `force` : bouton « Voir l'animation » des réglages (même si l'animation est désactivée).
    func celebrate(_ kind: Celebration.Kind, previous: Double, force: Bool = false) {
        guard force || settings.celebrate, !Store.snapshotMode else { return }
        if wantOpen { pendingCelebration = (kind, previous); return }
        let c = Celebration(kind: kind, previous: previous, start: Date())
        celebration = c
        let haptic = NSHapticFeedbackManager.defaultPerformer
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.02) { [weak self] in    // le saut de joie
            guard let self = self, self.celebration?.id == c.id, self.settings.haptics else { return }
            haptic.perform(.levelChange, performanceTime: .now)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Celebration.duration) { [weak self] in
            if self?.celebration?.id == c.id { self?.celebration = nil }
        }
    }

    /// Accès direct au détail des quotas (anneau, bulle, menu, réglages).
    func openDetail() {
        detailTab = 0
        detailOpen = true
    }

    /// Bouton « Réessayer » après une erreur de lecture.
    func retry() {
        realLoaded = false
        accountFailure = nil
        refreshAccount(minAge: 0)
        refresh()
    }

    /// Demande le quota du compte, au plus une fois par `minAge` secondes.
    func refreshAccount(minAge: TimeInterval = 110) {
        guard settings.liveUsage, persist, !Store.snapshotMode, !accountBusy, accountFailure != .unsupported,
              Date().timeIntervalSince(accountAsked) >= minAge else { return }
        accountBusy = true
        accountAsked = Date()
        DispatchQueue.global(qos: .utility).async {
            let result = AccountUsage.fetch()
            DispatchQueue.main.async {
                self.accountBusy = false
                switch result {
                case .success(let w): self.accountWindows = w; self.accountFailure = nil; self.accountSuccess = w.values.map { $0.measuredAt }.max()
                case .failure(let f): self.accountFailure = f
                }
                self.refresh()
            }
        }
    }

    /// Actualisation demandée à la main : redemande le quota au compte sans attendre, même après un échec.
    func forceRefresh() {
        accountFailure = nil
        refreshAccount(minAge: 0)
        refresh()
    }

    // MARK: Fraîcheur des chiffres

    /// Heure de la mesure la plus récente affichée.
    var updatedAt: Date? { real.measuredAt }

    /// Pourquoi les chiffres affichés ne sont peut-être plus bons ; nil s'ils sont à jour.
    func staleReason(now: Date = Date()) -> String? {
        guard quotaState == .ready, let m = updatedAt else { return nil }
        // Claude Code absent ou incapable de répondre : on juge sur l'âge des mesures du connecteur.
        let live = settings.liveUsage && accountFailure != .notFound && accountFailure != .unsupported
        if live && accountFailure != nil {
            return L("Actualisation impossible : chiffres peut-être périmés.", "Refresh failed: figures may be out of date.")
        }
        let limit: TimeInterval = live ? AccountUsage.trust : 3600
        if now.timeIntervalSince(m) > limit {
            return L("Aucune mesure récente : chiffres peut-être périmés.", "No recent reading: figures may be out of date.")
        }
        return nil
    }

    /// « Mis à jour à 18:42 » (avec le jour si ce n'est pas aujourd'hui).
    var updatedText: String {
        guard quotaState == .ready, let m = updatedAt else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: L("fr_FR", "en_US_POSIX"))
        f.dateFormat = Calendar.current.isDateInToday(m) ? "HH:mm" : L("dd/MM 'à' HH:mm", "MMM d 'at' HH:mm")
        let t = f.string(from: m)
        return Calendar.current.isDateInToday(m) ? L("Mis à jour à \(t)", "Updated at \(t)") : L("Mis à jour le \(t)", "Updated on \(t)")
    }

    /// Relit les logs (hors du thread principal). Les demandes qui arrivent pendant une lecture sont regroupées.
    func refresh() {
        if refreshing { pendingRefresh = true; return }
        refreshing = true
        let periodStart = settings.period.start
        // L'historique complet : quand son onglet est à l'écran, sinon une fois par heure.
        let wantHistory = (detailOpen && detailTab == 2) || Date().timeIntervalSince(historyDate) > 3600
        if wantHistory { historyDate = Date() }
        let persist = self.persist
        queue.async { [scanner, limitsDir, historyScanner, historyFile] in
            let r = scanner.scan(periodStart: periodStart, cfgs: ModelCfg.all)
            let limits = LimitsReader.read(from: limitsDir)
            DispatchQueue.main.async {
                let old = self.real, wasLoaded = self.realLoaded
                let merged = AccountUsage.apply(self.settings.liveUsage ? self.accountWindows : [:], to: limits)
                self.real = merged
                self.realLoaded = true
                if wasLoaded, let (k, p) = Store.resetEvent(old: old, new: merged) { self.celebrate(k, previous: p) }
                self.usage = r.usage
                self.sessions = r.sessions
                self.refreshing = false
                if self.pendingRefresh { self.pendingRefresh = false; self.refresh() }
            }
            if wantHistory {
                let all = History.update(file: historyFile, read: historyScanner.history(), write: persist)
                DispatchQueue.main.async { self.history = all }
            }
        }
    }

    func showHistory() {
        detailTab = 2
        historyProject = nil
        refresh()
    }

    /// Appelé à chaque écriture dans les logs : on attend un instant pour regrouper les rafales.
    func scheduleRefresh() {
        refreshWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
}
