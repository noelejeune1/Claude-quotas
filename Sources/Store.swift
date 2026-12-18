import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Store

final class Store: ObservableObject {
    static let shared = Store()

    @Published var settings: Settings { didSet { save() } }
    @Published var usage: [String: Usage] = [:]
    @Published var sessions: [SessionInfo] = []
    @Published var detailTab = 0
    @Published var lastUpdate = ""
    @Published var real = RealData()          // vraies limites lues dans ~/.claude/claude-quota
    private let scanner = LogScanner()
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
    var lastCardID: String? = nil
    private var hideWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    @Published var status: String = ""
    @Published var tab: Int = 0
    @Published var launchAtLogin: Bool = false
    var openSettings: () -> Void = {}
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

    init(persist: Bool = true) {
        self.persist = persist
        if let d = UserDefaults.standard.data(forKey: "settings"),
           let s = try? JSONDecoder().decode(Settings.self, from: d) {
            settings = s
        } else {
            settings = Settings()
        }
        // Le vert est réservé au quota global : on migre l'ancienne couleur de Haiku
        for i in settings.models.indices where settings.models[i].id == "haiku" && settings.models[i].colorHex.uppercased() == "#4FE3C1" {
            settings.models[i].colorHex = "#6CB6FF"
        }
        Publishers.CombineLatest4($barHover, $hoveredID, $pinnedID, $detailOpen)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncOpen() }
            .store(in: &cancellables)
    }

    func save() {
        guard persist else { return }
        if let d = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(d, forKey: "settings")
        }
    }

    func cost(_ m: ModelCfg, _ u: Usage) -> Double { entryCost(m, u) }

    static let order = ["opus", "sonnet"]

    /// Modèles dans l'ordre d'affichage : Opus, Sonnet, puis les autres.
    var rows: [Row] {
        let demo: [String: Double] = ["opus": 0.21, "sonnet": 0.73, "haiku": 0.35]
        let sorted = settings.models.sorted {
            (Store.order.firstIndex(of: $0.id) ?? 99) < (Store.order.firstIndex(of: $1.id) ?? 99)
        }
        return sorted.map { m -> Row in
            var pct = 0.0, spent = 0.0, tokens = 0
            let useTok = settings.limitBasis == .tokens && m.budgetTokens > 0
            let limitTok = m.budgetTokens * 1_000_000
            switch settings.source {
            case .demo, .manual:
                pct = settings.source == .demo ? (demo[m.id] ?? 0.4) : m.manualPercent / 100
                spent = pct * m.budget
                tokens = useTok ? Int(pct * limitTok)
                                : Int(spent / max(0.0001, (m.inRate + m.outRate) / 2) * 1_000_000)
            case .live, .real:       // en mode réel, ces lignes servent au détail des tokens par modèle
                let u = usage[m.id] ?? Usage()
                spent = cost(m, u)
                tokens = u.total
                pct = useTok ? Double(tokens) / limitTok : (m.budget > 0 ? spent / m.budget : 0)
            }
            let left = max(0, m.budget - spent)
            return Row(cfg: m, pct: pct, spent: spent, left: left, tokens: tokens,
                       spentText: useTok ? tokStr(tokens) : eur(spent),
                       leftText: useTok ? tokStr(max(0, Int(limitTok) - tokens)) : eur(left))
        }
    }

    /// Quota global : tous les modèles additionnés (anneau vert).
    var globalRow: Row {
        let r = rows
        let tokMode = settings.limitBasis == .tokens && r.contains { $0.cfg.budgetTokens > 0 }
        let tokens = r.reduce(0) { $0 + $1.tokens }
        let spent = r.reduce(0) { $0 + $1.spent }
        if tokMode {
            let part = r.filter { $0.cfg.budgetTokens > 0 }
            let limit = part.reduce(0) { $0 + $1.cfg.budgetTokens } * 1_000_000
            let used = part.reduce(0) { $0 + $1.tokens }
            let cfg = ModelCfg(id: "global", name: "Quota global", match: "", budget: 0, inRate: 0, outRate: 0,
                               manualPercent: 0, colorHex: "#4FE3C1", budgetTokens: limit / 1_000_000)
            return Row(cfg: cfg, pct: limit > 0 ? Double(used) / limit : 0, spent: spent, left: 0, tokens: tokens,
                       spentText: tokStr(used), leftText: tokStr(max(0, Int(limit) - used)))
        }
        let budget = r.reduce(0) { $0 + $1.cfg.budget }
        let cfg = ModelCfg(id: "global", name: "Quota global", match: "", budget: budget, inRate: 0, outRate: 0,
                           manualPercent: 0, colorHex: "#4FE3C1")
        return Row(cfg: cfg, pct: budget > 0 ? spent / budget : 0, spent: spent, left: max(0, budget - spent),
                   tokens: tokens, spentText: eur(spent), leftText: eur(max(0, budget - spent)))
    }

    var isReal: Bool { settings.source == .real }

    /// Les trois limites réelles : fenêtre 5 h, fenêtre 7 jours, contexte de la dernière session.
    var realRows: [Row] {
        func row(_ id: String, _ name: String, _ color: String, _ pct: Double?, _ tokens: Int, _ note: String) -> Row {
            let cfg = ModelCfg(id: id, name: name, match: "", budget: 0, inRate: 0, outRate: 0,
                               manualPercent: 0, colorHex: color)
            var r = Row(cfg: cfg, pct: (pct ?? 0) / 100, spent: 0, left: 0, tokens: tokens,
                        spentText: pct.map { String(format: "%.0f%%", $0) } ?? "–",
                        leftText: pct.map { String(format: "%.0f%%", max(0, 100 - $0)) } ?? "–")
            r.note = note
            r.unknown = pct == nil
            return r
        }
        func note(_ w: LimitWindow?) -> String {
            guard let w = w else { return "" }
            return w.didReset ? "remise à zéro" : (w.resetsAt == nil ? "" : "↻ " + untilStr(w.resetsAt))
        }
        let c = real.latestContext
        return [row("r5h", "Session 5 h", "#B58CFF", real.fiveHour?.percent, 0, note(real.fiveHour)),
                row("r7d", "Semaine 7 j", "#F26B6B", real.sevenDay?.percent, 0, note(real.sevenDay)),
                row("rctx", "Contexte", "#4FE3C1", c?.percent, c?.tokens ?? 0, c.map { tokStr($0.tokens) } ?? "")]
    }

    /// Les trois anneaux : en mode réel 5 h, 7 j, contexte ; sinon Opus, Sonnet, global.
    var ringRows: [Row] {
        if isReal { return realRows }
        let r = rows
        return Store.order.compactMap { id in r.first { $0.id == id } } + [globalRow]
    }

    var effectiveRingMode: RingMode { isReal ? .percent : settings.ringMode }

    var dotColor: Color {
        // En mode réel, la limite la plus proche d'être atteinte donne la couleur.
        let p = isReal ? realRows.prefix(2).map { $0.pct }.max() ?? 0 : globalRow.pct
        return p >= 1 ? Color(hex: "#F26B6B") : (p >= 0.8 ? Color(hex: "#FFB547") : Color(hex: "#4FE3C1"))
    }

    // MARK: États de la barre : point → anneaux → bulle → détail

    enum BarMode { case dot, rings, card, detail }

    var mode: BarMode {
        if detailOpen { return .detail }
        if hoveredID != nil || pinnedID != nil { return .card }
        return barHover ? .rings : .dot
    }

    var spentLabel: String { isReal ? "Utilisé" : (settings.limitBasis == .tokens ? "Consommé" : "Dépensé") }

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

    var rowH: CGFloat { effectiveRingMode == .euroPercent ? 82 : 70 }

    /// Bulle affichée : l'anneau survolé, sinon l'anneau épinglé (pas dans le panneau détaillé).
    var cardID: String? { detailOpen ? nil : (hoveredID ?? pinnedID) }

    /// Taille de la fenêtre pour l'état courant (le contenu s'anime dedans).
    var panelSize: CGSize {
        let n = CGFloat(ringRows.count)
        let pillH = n * rowH + n * 10 + 34 + 24
        let pillW = ringColumn + 24 + 6
        switch mode {
        case .dot: return CGSize(width: 30, height: 56)
        case .rings: return CGSize(width: pillW + 6, height: pillH + 24)
        case .card: return CGSize(width: cardOverlap + cardWidth + 24, height: pillH + 24)
        case .detail: return CGSize(width: pillW + 10 + 392, height: max(pillH, detailHeight) + 24)
        }
    }

    /// Survol de la barre (avec un délai à la sortie pour éviter les clignotements).
    func setBar(_ inside: Bool) {
        if inside {
            barWork?.cancel(); barWork = nil
            if !barHover { barOpenedAt = Date(); barHover = true }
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
            if hoveredID != nil || pinnedID != nil { hoveredID = id; return }
            let settle = max(0.35, barOpenedAt.timeIntervalSinceNow + 0.9)
            let w = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.rowWork = nil
                self.hoveredID = id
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

    var sessionsShown: [SessionInfo] { settings.source == .demo ? Store.demoSessions() : sessions }

    static func demoSessions() -> [SessionInfo] {
        let now = Date()
        func mk(_ id: String, _ project: String, _ from: TimeInterval, _ to: TimeInterval, _ tok: Int, _ cost: Double,
                _ models: [String], _ n: Int) -> SessionInfo {
            var s = SessionInfo(id: id, project: project, start: now - from, end: now - to)
            s.tokens = tok; s.cost = cost; s.models = models; s.messages = n
            return s
        }
        return [mk("d1", "mon-site", 5400, 60, 1_240_000, 3.41, ["opus"], 48),
                mk("d2", "api-backend", 9000, 6000, 860_000, 1.92, ["sonnet"], 31),
                mk("d3", "scripts", 14000, 12500, 190_000, 0.21, ["haiku", "sonnet"], 12)]
    }

    /// Relit les logs (hors du thread principal). Les demandes qui arrivent pendant une lecture sont regroupées.
    func refresh() {
        if refreshing { pendingRefresh = true; return }
        refreshing = true
        let periodStart = settings.period.start
        let cfgs = settings.models
        queue.async { [scanner] in
            let r = scanner.scan(periodStart: periodStart, cfgs: cfgs)
            let limits = LimitsReader.read()
            DispatchQueue.main.async {
                self.real = limits
                self.usage = r.usage
                self.sessions = r.sessions
                let f = DateFormatter()
                f.dateFormat = "HH:mm:ss"
                self.lastUpdate = f.string(from: Date())
                self.status = r.files == 0
                    ? "Aucun log Claude Code trouvé dans ~/.claude/projects"
                    : "\(r.messages) messages lus · \(self.lastUpdate)"
                self.refreshing = false
                if self.pendingRefresh { self.pendingRefresh = false; self.refresh() }
            }
        }
    }

    /// Appelé à chaque écriture dans les logs : on attend un instant pour regrouper les rafales.
    func scheduleRefresh() {
        refreshWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
}
