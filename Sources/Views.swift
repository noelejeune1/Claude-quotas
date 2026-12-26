import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Détection du survol (fonctionne même quand l'app n'est pas active)

struct HoverArea: NSViewRepresentable {
    var onChange: (Bool) -> Void

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for t in trackingAreas { removeTrackingArea(t) }
            addTrackingArea(NSTrackingArea(rect: .zero,
                                           options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }
        override func mouseEntered(with event: NSEvent) { onChange?(true) }
        override func mouseExited(with event: NSEvent) { onChange?(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView {
        let v = TrackingView()
        v.onChange = onChange
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? TrackingView)?.onChange = onChange
    }
}

/// Zone de survol ; neutre quand on fait des captures (ImageRenderer ne sait pas dessiner l'AppKit).
struct HoverZone: View {
    var onChange: (Bool) -> Void
    var body: some View {
        if Store.snapshotMode { Color.clear } else { HoverArea(onChange: onChange) }
    }
}

// MARK: - Vues

let ink = Color(red: 0.045, green: 0.047, blue: 0.055)
let ringColumn: CGFloat = 62
let cardTextWidth: CGFloat = 156
let cardWidth: CGFloat = 208
let cardHeight: CGFloat = 84
let detailHeight: CGFloat = 450
let cardOverlap: CGFloat = 46   // retrait du bord de la bulle par rapport au bord de la barre

/// Logo Claude (ClaudeLogo.png dans Resources), teinté à la couleur voulue.
struct ClaudeMark: View {
    var color: Color
    var size: CGFloat

    static let image: NSImage? = {
        guard let u = Bundle.main.url(forResource: "ClaudeLogo", withExtension: "png"),
              let i = NSImage(contentsOf: u) else { return nil }
        i.isTemplate = true
        return i
    }()

    var body: some View {
        Group {
            if let img = ClaudeMark.image {
                Image(nsImage: img).renderingMode(.template).resizable().scaledToFit()
            } else {
                Image(systemName: "asterisk").resizable().scaledToFit()
            }
        }
        .foregroundColor(color)
        .frame(width: size, height: size)
    }
}

struct RingView: View {
    let row: Row

    var body: some View {
        let color = Color(hex: row.cfg.colorHex)
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.13), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: row.unknown ? 0 : CGFloat(min(max(row.pct, 0.012), 1)))
                    .stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.5), value: row.pct)
                ClaudeMark(color: color, size: 25)
            }
            .frame(width: 48, height: 48)
            Text(row.unknown ? "–" : String(format: "%.0f%%", row.pct * 100))
                .font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
        }
        .frame(width: ringColumn)
    }
}

/// Contenu de la bulle : nom, épingle, dépensé / restant. La forme noire est dessinée par BarView
/// (une seule forme qui glisse d'un anneau à l'autre, comme dans la vidéo de référence).
struct CardContent: View {
    @ObservedObject var store: Store
    let row: Row

    var body: some View {
        let pinned = store.pinnedID == row.id
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(row.cfg.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                if row.id != "rctx", store.staleReason() != nil {     // chiffres périmés : on donne leur heure
                    Text("⚠︎ " + (store.updatedAt.map { DetailView.hm.string(from: $0) } ?? ""))
                        .font(.system(size: 10)).foregroundColor(Color(hex: "#FFB547")).lineLimit(1).fixedSize()
                } else {
                    Text(row.note).font(.system(size: 10)).foregroundColor(.white.opacity(0.6)).lineLimit(1).fixedSize()
                }
                Button(action: { store.pinnedID = pinned ? nil : row.id }) {
                    Image(systemName: pinned ? "pin.fill" : "pin")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(pinned ? 0.95 : 0.55))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if row.unknown && !store.quotaState.short.isEmpty {
                Text(store.quotaState.short).font(.system(size: 13)).foregroundColor(.white.opacity(0.75))
            } else {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.usedText).font(.system(size: 20, weight: .semibold))
                        Text(L("Utilisé", "Used")).font(.caption).foregroundColor(.white.opacity(0.55))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.leftText).font(.system(size: 20, weight: .semibold))
                        Text(L("Restant", "Left")).font(.caption).foregroundColor(.white.opacity(0.55))
                    }
                }
            }
        }
        .foregroundColor(.white)
        .frame(width: cardTextWidth, alignment: .leading)
    }
}

/// Chargement, erreur (avec « Réessayer ») ou absence de données : la même vue dans le détail et les réglages.
struct QuotaStateView: View {
    let state: QuotaState
    var retry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if state == .loading {
                if Store.snapshotMode { Image(systemName: "hourglass") } else { ProgressView().controlSize(.small) }
            } else {
                Image(systemName: state.canRetry ? "exclamationmark.triangle.fill" : "tray")
                    .font(.system(size: 18))
                    .foregroundColor(state.canRetry ? Color(hex: "#FFB547") : .secondary)
            }
            Text(state.title).font(.system(size: 13, weight: .semibold))
            if !state.message.isEmpty {
                Text(state.message).font(.caption).foregroundColor(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if state.canRetry { Button(L("Réessayer", "Retry"), action: retry) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }
}

/// Panneau détaillé (clic) : onglet Quotas (limites réelles, tokens par modèle) et onglet Sessions du jour.
struct DetailView: View {
    @ObservedObject var store: Store

    static let hm: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    /// Heure de la dernière mesure, alerte si les chiffres sont périmés, et actualisation forcée.
    var freshness: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if let why = store.staleReason() {
                    Label(why, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundColor(Color(hex: "#FFB547")).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(store.accountBusy ? L("Actualisation…", "Refreshing…") : store.updatedText)
                    .font(.caption).foregroundColor(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
            iconButton("arrow.clockwise", size: 11) { store.forceRefresh() }
                .help(L("Actualiser maintenant", "Refresh now"))
        }
    }

    func markRow(_ r: Row, bold: Bool = false) -> some View {
        HStack(spacing: 7) {
            ClaudeMark(color: Color(hex: r.cfg.colorHex), size: 15)
            Text(r.cfg.name).fontWeight(bold ? .semibold : .regular)
        }
    }

    func iconButton(_ symbol: String, size: CGFloat = 12, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .foregroundColor(.white.opacity(0.8))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.10)))
                .contentShape(Circle())
        }.buttonStyle(.plain)
    }

    func chip(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(on ? 0.20 : 0.07)))
                .foregroundColor(.white.opacity(on ? 1 : 0.65))
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                chip("Quotas", on: store.detailTab == 0) { store.detailTab = 0 }
                chip(L("Sessions du jour", "Today's sessions"), on: store.detailTab == 1) { store.detailTab = 1 }
                chip(L("Historique", "History"), on: store.detailTab == 2) { store.showHistory() }
                Spacer()
                iconButton("gearshape.fill") { store.openSettings() }
                iconButton("xmark", size: 10) { store.detailOpen = false }
            }
            Group {
                if store.detailTab == 0 { quotasTab } else if store.detailTab == 1 { sessionsTab } else { historyTab }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundColor(.white)
        .padding(18)
        .frame(width: 390, height: detailHeight)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(ink))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(rim, lineWidth: 1.4))
    }

    var periodChips: some View {
        HStack(spacing: 6) {
            ForEach(Period.allCases) { p in
                chip(p.label, on: store.settings.period == p) { store.settings.period = p }
            }
        }
    }

    /// Les limites du compte (en %), puis les tokens réellement consommés par modèle (logs).
    var quotasTab: some View {
        let limits = store.ringRows
        let models = store.modelRows.filter { $0.tokens > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(store.real.runningTurns.prefix(2), id: \.sessionId) { t in turnLine(t) }
            if store.quotaState == .ready {
                Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 8) {
                    GridRow {
                        Text(L("Limite", "Limit")).gridColumnAlignment(.leading)
                        Text(L("Utilisé", "Used")); Text(L("Restant", "Left")); Text(L("Remise à zéro", "Resets"))
                    }
                    .font(.caption).foregroundColor(.white.opacity(0.5))
                    ForEach(limits) { r in
                        GridRow {
                            markRow(r)
                            Text(r.usedText); Text(r.leftText)
                            Text(r.id == "rctx" ? (r.note.isEmpty ? "–" : r.note + " tok")
                                                : (r.note.isEmpty ? "–" : r.note.replacingOccurrences(of: "↻ ", with: L("dans ", "in "))))
                                .foregroundColor(.white.opacity(0.65))
                        }
                    }
                }
                .font(.system(size: 13))
                Divider().overlay(Color.white.opacity(0.15))
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Aujourd'hui", "Today")).font(.caption).foregroundColor(.white.opacity(0.5))
                        Text(store.real.todayOfWeek.map { String(format: L("+%.0f%% de la semaine", "+%.0f%% of the week"), $0) } ?? "–")
                            .font(.system(size: 13, weight: .semibold))
                        Text(tokStr(store.sessions.reduce(0) { $0 + $1.tokens }) + " tok")
                            .font(.caption).foregroundColor(.white.opacity(0.65))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(L("Cette semaine (7 j)", "This week (7 d)")).font(.caption).foregroundColor(.white.opacity(0.5))
                        Text(limits[1].unknown ? "–" : L("\(limits[1].usedText) utilisés", "\(limits[1].usedText) used")).font(.system(size: 13, weight: .semibold))
                        Text(limits[1].note.replacingOccurrences(of: "↻ ", with: L("remise à zéro dans ", "resets in ")))
                            .font(.caption).foregroundColor(.white.opacity(0.65))
                    }
                }
                Divider().overlay(Color.white.opacity(0.15))
            } else {
                QuotaStateView(state: store.quotaState, retry: store.retry)
                Divider().overlay(Color.white.opacity(0.15))
            }
            Text(L("Tokens consommés par modèle", "Tokens used by model")).font(.caption).foregroundColor(.white.opacity(0.5))
            periodChips
            if models.isEmpty {
                Text(L("Aucun sur cette période.", "None over this period.")).font(.system(size: 12)).foregroundColor(.white.opacity(0.55))
            }
            ForEach(models) { r in
                HStack {
                    markRow(r)
                    Spacer()
                    Text(tokStr(r.tokens) + " tok")
                }
                .font(.system(size: 13))
            }
            if models.count > 0 {
                HStack {
                    Text("Total").fontWeight(.semibold)
                    Spacer()
                    Text(tokStr(models.reduce(0) { $0 + $1.tokens }) + " tok").fontWeight(.semibold)
                }
                .font(.system(size: 13))
            }
            Spacer(minLength: 0)
            freshness
        }
    }

    /// Temps du tour d'une session, rafraîchi chaque seconde.
    func turnLine(_ t: TurnInfo, named: Bool = true) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 6) {
                Circle().fill(Color(hex: t.running ? "#FFB547" : "#4FE3C1")).frame(width: 6, height: 6)
                Text((named ? t.project + " · " : "") + turnStr(t, usual: store.real.usualTurn, now: ctx.date))
                    .font(.system(size: 11)).lineLimit(1)
            }
        }
    }

    func duration(_ s: SessionInfo) -> String {
        let m = max(1, Int(s.end.timeIntervalSince(s.start) / 60))
        return m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60))" : "\(m) min"
    }

    /// « Contexte 45 % · 2 compactages (−337k) »
    func sessionExtra(_ s: SessionInfo) -> String {
        var parts: [String] = []
        if let p = store.real.contexts[s.id]?.percent {
            parts.append(String(format: L("Contexte %.0f%%", "Context %.0f%%"), p))
        }
        if s.compactions > 0 {
            var t = "\(s.compactions) \(L("compactage", "compaction"))\(plural(s.compactions))"
            if s.droppedTokens > 0 { t += " (−\(tokStr(s.droppedTokens)))" }
            parts.append(t)
        }
        return parts.joined(separator: " · ")
    }

    func sessionRow(_ s: SessionInfo) -> some View {
        let main = ModelCfg.all.first { $0.id == s.models.first }
        let names = s.models.compactMap { id in ModelCfg.all.first { $0.id == id }?.name.replacingOccurrences(of: "Claude ", with: "") }
        return HStack(alignment: .center, spacing: 10) {
            ClaudeMark(color: Color(hex: main?.colorHex ?? "#FFFFFF"), size: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(s.project).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if s.isLive {
                        Circle().fill(Color(hex: "#4FE3C1")).frame(width: 6, height: 6)
                        Text(L("en cours", "running")).font(.system(size: 10)).foregroundColor(Color(hex: "#4FE3C1"))
                    }
                }
                Text("\(DetailView.hm.string(from: s.start)) – \(DetailView.hm.string(from: s.end)) · \(duration(s)) · \(names.joined(separator: " + "))")
                    .font(.caption).foregroundColor(.white.opacity(0.5)).lineLimit(1)
                if let t = store.real.turns[s.id] { turnLine(t, named: false) }
                let extra = sessionExtra(s)
                if !extra.isEmpty {
                    Text(extra).font(.caption).foregroundColor(.white.opacity(0.5)).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text(tokStr(s.tokens) + " tok").font(.system(size: 13, weight: .semibold))
        }
    }

    static var day: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: L("fr_FR", "en_US_POSIX"))
        f.dateFormat = L("dd/MM/yy", "MMM d, yyyy")
        return f
    }

    /// Total, détail entrée / sortie / cache, puis par modèle.
    func totals(_ title: String, _ subtitle: String, _ sessions: [HistorySession]) -> some View {
        let u = sessions.reduce(into: Usage()) { $0.add($1.usage) }
        var byModel: [String: Int] = [:]
        for s in sessions { for (id, x) in s.models { byModel[id, default: 0] += x.total } }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(tokStr(u.total) + " tok").font(.system(size: 20, weight: .semibold))
            }
            Text(subtitle).font(.caption).foregroundColor(.white.opacity(0.5))
            Text(L("Entrée \(tokStr(u.input)) · Sortie \(tokStr(u.output)) · Cache écrit \(tokStr(u.cacheW)) · relu \(tokStr(u.cacheR))",
                   "Input \(tokStr(u.input)) · Output \(tokStr(u.output)) · Cache write \(tokStr(u.cacheW)) · read \(tokStr(u.cacheR))"))
                .font(.system(size: 11)).foregroundColor(.white.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.8)
            ForEach(ModelCfg.all.filter { byModel[$0.id] != nil }) { m in
                HStack {
                    markRow(Row(cfg: m))
                    Spacer()
                    Text(tokStr(byModel[m.id] ?? 0) + " tok")
                }
                .font(.system(size: 12))
            }
        }
    }

    @ViewBuilder func scrolling<C: View>(_ content: C) -> some View {
        if Store.snapshotMode {
            content.frame(maxHeight: .infinity, alignment: .top).clipped()
        } else {
            ScrollView(.vertical, showsIndicators: false) { content }
        }
    }

    @ViewBuilder var historyTab: some View {
        if let all = store.history, !all.isEmpty {
            let projects = History.projects(all)
            let since = DetailView.day.string(from: all.map { $0.start }.min() ?? Date())
            VStack(alignment: .leading, spacing: 10) {
                if let p = projects.first(where: { $0.id == store.historyProject }) {
                    Button(action: { store.historyProject = nil }) {
                        Label(L("Tous les projets", "All projects"), systemImage: "chevron.left").font(.system(size: 11, weight: .medium))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundColor(.white.opacity(0.7))
                    totals(p.name, "\(p.sessions.count) session\(p.sessions.count > 1 ? "s" : "")", p.sessions)
                    Divider().overlay(Color.white.opacity(0.15))
                    scrolling(VStack(spacing: 8) { ForEach(p.sessions) { historyRow($0) } })
                } else {
                    totals(L("Tous les projets", "All projects"),
                           "\(all.count) session\(plural(all.count)) · \(projects.count) \(L("projet", "project"))\(plural(projects.count)) · \(L("depuis le", "since")) \(since)", all)
                    Divider().overlay(Color.white.opacity(0.15))
                    scrolling(VStack(spacing: 8) { ForEach(projects) { projectRow($0) } })
                }
            }
        } else {
            VStack(spacing: 8) {
                Spacer()
                if store.history == nil && !Store.snapshotMode { ProgressView().controlSize(.small) }
                Text(store.history == nil ? L("Lecture de l'historique…", "Reading history…") : L("Aucune session Claude Code enregistrée.", "No Claude Code session recorded."))
                    .font(.system(size: 13)).foregroundColor(.white.opacity(0.55))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
    }

    func projectRow(_ p: ProjectTotal) -> some View {
        Button(action: { store.historyProject = p.id }) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text("\(p.sessions.count) session\(plural(p.sessions.count)) · \(L("dernière le", "last on")) \(DetailView.day.string(from: p.sessions[0].end))")
                        .font(.caption).foregroundColor(.white.opacity(0.5))
                }
                Spacer(minLength: 6)
                Text(tokStr(p.usage.total) + " tok").font(.system(size: 13))
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundColor(.white.opacity(0.4))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func historyRow(_ s: HistorySession) -> some View {
        let names = ModelCfg.all.filter { s.models[$0.id] != nil }.map { $0.name.replacingOccurrences(of: "Claude ", with: "") }
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(DetailView.day.string(from: s.start)) \(L("à", "at")) \(DetailView.hm.string(from: s.start))").font(.system(size: 12, weight: .semibold))
                Text(names.joined(separator: " + ")).font(.caption).foregroundColor(.white.opacity(0.5))
            }
            Spacer()
            Text(tokStr(s.usage.total) + " tok").font(.system(size: 12))
        }
    }

    var sessionsTab: some View {
        let list = store.sessions
        let waiting = store.real.runningTurns.filter { t in !list.contains { $0.id == t.sessionId } }
        let tokens = list.reduce(0) { $0 + $1.tokens }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(waiting, id: \.sessionId) { t in turnLine(t) }   // session tout juste lancée
            if list.isEmpty {
                Spacer()
                Text(L("Aucune session Claude Code aujourd'hui.", "No Claude Code session today."))
                    .font(.system(size: 13)).foregroundColor(.white.opacity(0.55))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                let rowsView = VStack(alignment: .leading, spacing: 14) {
                    ForEach(list) { s in sessionRow(s) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if Store.snapshotMode {
                    rowsView.frame(maxHeight: .infinity, alignment: .top)   // ImageRenderer ne dessine pas les ScrollView
                } else {
                    ScrollView(.vertical, showsIndicators: false) { rowsView }
                }
                Divider().overlay(Color.white.opacity(0.15))
                HStack {
                    Text(L("\(list.count) session\(plural(list.count)) aujourd'hui", "\(list.count) session\(plural(list.count)) today")).font(.caption)
                    Spacer()
                    Text("\(tokStr(tokens)) tok").font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.white.opacity(0.75))
            }
        }
    }
}

/// Le point au repos : collé au bord de l'écran, coloré selon le quota global.
struct DotView: View {
    @ObservedObject var store: Store

    var body: some View {
        let right = store.settings.edge == .right
        ZStack(alignment: right ? .trailing : .leading) {
            Color.black.opacity(0.01)
            RoundedRectangle(cornerRadius: 13.6, style: .continuous).fill(rim)
                .frame(width: 29.2, height: 47.2)
                .padding(right ? .trailing : .leading, -13.6)
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ink)
                .frame(width: 26, height: 44)
                .padding(right ? .trailing : .leading, -12)
            Circle().fill(store.dotColor)
                .frame(width: 8, height: 8)
                .padding(right ? .trailing : .leading, 3)
        }
        .frame(width: 30, height: 56)
        .background(HoverZone { store.setBar($0) })
        .contentShape(Rectangle())
        .onTapGesture { store.toggleDetail() }
    }
}

extension View {
    /// Les éléments de la barre poussent l'un après l'autre à l'ouverture ; à la fermeture ils
    /// s'effacent tout de suite et ensemble, avant que la forme noire ait fini de se refermer
    /// (sinon on les voit traîner deux images après elle).
    func ringPop(_ grown: Bool, index: Int, right: Bool) -> some View {
        self
            .scaleEffect(grown ? 1 : 0.2, anchor: right ? .trailing : .leading)
            .opacity(grown ? 1 : 0)
            .animation(grown ? .spring(response: 0.55, dampingFraction: 0.74).delay(0.10 + 0.09 * Double(index))
                             : .easeIn(duration: 0.16), value: grown)
    }
}

/// Un anneau de la barre : il « pousse » l'un après l'autre quand la barre s'ouvre.
struct RingRow: View {
    @ObservedObject var store: Store
    let row: Row
    let index: Int
    let right: Bool

    var body: some View {
        RingView(row: row)
            .frame(height: store.rowH)
            .contentShape(Rectangle())
            .onTapGesture { store.openDetail() }
            .ringPop(store.isGrown, index: index, right: right)
            .background(HoverZone { store.setRow(row.id, $0) })
    }
}

let rim = Color(white: 0.30)   // fin liseré autour de la forme

/// Fond « liquide » : barre + bulle fondues en une seule forme (flou + seuil d'alpha), avec liseré.
/// Les trois valeurs s'animent : `grow` (point → barre), `cardY` (position de la bulle) et `cardOpen`.
struct GooBackground: View, Animatable {
    var grow: CGFloat
    var cardY: CGFloat
    var cardOpen: CGFloat
    let right: Bool
    let pillH: CGFloat

    static let bleed: CGFloat = 40
    static let margin: CGFloat = 20
    static var width: CGFloat { cardOverlap + cardWidth + 10 + bleed }

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(grow, AnimatablePair(cardY, cardOpen)) }
        set { grow = newValue.first; cardY = newValue.second.first; cardOpen = newValue.second.second }
    }

    var body: some View {
        Canvas { ctx, size in
            var base = ctx
            if !right { base.translateBy(x: size.width, y: 0); base.scaleBy(x: -1, y: 1) }
            let edge = size.width - GooBackground.bleed          // bord de l'écran
            let m = GooBackground.margin
            let g = max(0, grow)
            let gw = pow(g, 0.55)                               // la largeur prend de l'avance : une goutte qui s'étire
            let w = 14 + (ringColumn + 24 - 14) * gw
            let h = 44 + (pillH - 44) * g
            let r = 12 + 18 * min(g, 1)
            let pill = CGRect(x: edge - w, y: m + (pillH - h) / 2, width: w + GooBackground.bleed, height: h)
            let co = max(0, cardOpen)
            let cw = cardWidth * co
            let ch = cardHeight * (0.5 + 0.5 * min(co, 1.15))
            let card = CGRect(x: edge - cardOverlap - cw, y: m + cardY - ch / 2, width: cw, height: ch)

            func pass(_ o: CGFloat, _ color: Color) {
                var c = base
                c.addFilter(.alphaThreshold(min: 0.5, color: color))
                c.addFilter(.blur(radius: 8))
                c.drawLayer { l in
                    l.fill(Path(roundedRect: pill.insetBy(dx: -o, dy: -o), cornerRadius: r + o, style: .continuous), with: .color(.black))
                    if cw > 2 {
                        l.fill(Path(roundedRect: card.insetBy(dx: -o, dy: -o),
                                    cornerRadius: min(24, ch / 2, cw / 2) + o, style: .continuous), with: .color(.black))
                    }
                }
            }
            pass(1.6, rim)
            pass(0, ink)
        }
        .frame(width: GooBackground.width, height: pillH + 2 * GooBackground.margin)
        .allowsHitTesting(false)
    }
}

/// Les anneaux (survol du point) + bulle d'un modèle + panneau détaillé (clic).
struct BarView: View {
    @ObservedObject var store: Store

    func cardTop(_ idx: Int) -> CGFloat { 12 + CGFloat(idx) * (store.rowH + 10) + store.rowH / 2 }

    /// Texte de la bulle : il se fond dans la forme liquide et suit l'anneau survolé.
    func cardLayer(_ right: Bool) -> some View {
        let rows = store.ringRows
        return Group {
            if let id = store.cardID, let idx = rows.firstIndex(where: { $0.id == id }) {
                let row = rows[idx]
                CardContent(store: store, row: row)
                    .id(row.id)
                    .padding(right ? .leading : .trailing, 18)
                    .frame(width: cardWidth, height: cardHeight, alignment: right ? .leading : .trailing)
                    .background(HoverZone { store.setRow(row.id, $0) })
                    .contentShape(Rectangle())
                    .onTapGesture { store.openDetail() }
                    .offset(x: right ? -cardOverlap : cardOverlap, y: cardTop(idx) - cardHeight / 2)
                    .animation(.spring(response: 0.55, dampingFraction: 0.62), value: idx)
                    // le texte arrive après la forme, mais s'efface avant qu'elle se referme
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.22)),
                                            removal: .opacity.animation(.easeIn(duration: 0.1))))
            }
        }
    }

    func pill(_ right: Bool) -> some View {
        let rows = store.ringRows
        let idx = rows.firstIndex(where: { $0.id == (store.cardID ?? store.lastCardID) }) ?? 0
        let wantCard = store.cardID != nil
        return VStack(alignment: right ? .trailing : .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                RingRow(store: store, row: row, index: i, right: right)
            }
            GearButton(store: store, index: rows.count, right: right)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .background(Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { store.toggleDetail() })
        .background(alignment: right ? .topTrailing : .topLeading) {
            GooBackground(grow: store.isGrown ? 1 : 0, cardY: cardTop(idx), cardOpen: wantCard ? 1 : 0,
                          right: right, pillH: store.pillH)
                .animation(.spring(response: 0.75, dampingFraction: 0.72), value: store.isGrown)
                .animation(.spring(response: 0.55, dampingFraction: 0.62), value: idx)
                .animation(.spring(response: 0.6, dampingFraction: 0.78), value: wantCard)
                .offset(x: right ? GooBackground.bleed : -GooBackground.bleed, y: -GooBackground.margin)
        }
        .overlay(alignment: right ? .trailing : .leading) {
            Circle().fill(store.dotColor).frame(width: 8, height: 8)      // le point s'efface quand l'eau arrive
                .padding(right ? .trailing : .leading, 3)
                .opacity(store.isGrown ? 0 : 1)
                .animation(.easeOut(duration: 0.2), value: store.isGrown)
                .allowsHitTesting(false)
        }
        .background(HoverZone { store.setBar($0) })
        .overlay(alignment: right ? .topTrailing : .topLeading) { cardLayer(right) }   // le texte seul, la forme est dans le fond liquide
    }

    var body: some View {
        let right = store.settings.edge == .right
        HStack(alignment: .center, spacing: 10) {
            if right && store.detailOpen {
                DetailView(store: store).id(store.settings.language).transition(.scale(scale: 0.9, anchor: .trailing).combined(with: .opacity))
            }
            pill(right)
            if !right && store.detailOpen {
                DetailView(store: store).id(store.settings.language).transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: store.detailOpen)
    }
}

struct GearButton: View {
    @ObservedObject var store: Store
    let index: Int
    let right: Bool

    var body: some View {
        Button(action: { store.openSettings() }) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.85))
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.white.opacity(0.10)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: ringColumn)
        .ringPop(store.isGrown, index: index, right: right)
    }
}

struct RootView: View {
    @ObservedObject var store: Store

    var body: some View {
        let right = store.settings.edge == .right
        ZStack(alignment: right ? .trailing : .leading) {
            if store.barShown { BarView(store: store) } else { DotView(store: store) }
            if let c = store.celebration, !store.barShown {
                CelebrationView(c: c, right: right)
                    .contentShape(Rectangle())
                    .onTapGesture { store.celebration = nil }     // un clic la congédie
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: right ? .trailing : .leading)
        .environment(\.colorScheme, .dark)
    }
}
