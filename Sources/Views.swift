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
    let mode: RingMode

    var body: some View {
        let color = Color(hex: row.cfg.colorHex)
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.13), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(row.pct, 0.012), 1)))
                    .stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.5), value: row.pct)
                ClaudeMark(color: color, size: 25)
            }
            .frame(width: 48, height: 48)
            label
        }
        .frame(width: ringColumn)
    }

    @ViewBuilder var label: some View {
        switch mode {
        case .percent:
            Text(row.unknown ? "–" : pctStr(row.pct)).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
        case .euroPercent:
            VStack(spacing: 0) {
                Text(eur(row.spent)).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                Text(pctStr(row.pct)).font(.system(size: 10)).foregroundColor(.white.opacity(0.6))
            }
        case .tokens:
            Text(tokStr(row.tokens)).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
        }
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
                Text(row.note).font(.system(size: 10)).foregroundColor(.white.opacity(0.6)).lineLimit(1).fixedSize()
                Button(action: { store.pinnedID = pinned ? nil : row.id }) {
                    Image(systemName: pinned ? "pin.fill" : "pin")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(pinned ? 0.95 : 0.55))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.spentText).font(.system(size: 20, weight: .semibold))
                    Text(store.spentLabel).font(.caption).foregroundColor(.white.opacity(0.55))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.leftText).font(.system(size: 20, weight: .semibold))
                    Text("Restant").font(.caption).foregroundColor(.white.opacity(0.55))
                }
            }
        }
        .foregroundColor(.white)
        .frame(width: cardTextWidth, alignment: .leading)
    }
}

/// Panneau détaillé (clic) : onglet Quotas (tableau par modèle + total) et onglet Sessions du jour.
struct DetailView: View {
    @ObservedObject var store: Store

    static let hm: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    var footnote: String {
        switch store.settings.source {
        case .real:
            guard let m = store.real.measuredAt else { return "Connecteur non installé : voir Réglages › Barre." }
            let age = Int(-m.timeIntervalSinceNow / 60)
            return "Mesuré par Claude Code " + (age < 1 ? "à l'instant." : "il y a \(untilStr(Date(), now: m)).")
        case .demo: return "Valeurs de démonstration."
        case .manual: return "Pourcentages saisis à la main dans les réglages."
        case .live: return store.status.isEmpty ? "Estimation d'après tes logs Claude Code." : "En direct · " + store.status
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
                chip("Sessions du jour", on: store.detailTab == 1) { store.detailTab = 1 }
                Spacer()
                iconButton("gearshape.fill") { store.openSettings() }
                iconButton("xmark", size: 10) { store.detailOpen = false }
            }
            Group {
                if store.detailTab == 0 { quotasTab } else { sessionsTab }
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

    /// Mode réel : les limites du compte (en %), puis les tokens réellement consommés par modèle (logs).
    var realTab: some View {
        let limits = store.realRows
        let models = store.rows.filter { $0.tokens > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(store.real.runningTurns.prefix(2), id: \.sessionId) { t in turnLine(t) }
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("Limite").gridColumnAlignment(.leading)
                    Text("Utilisé"); Text("Restant"); Text("Remise à zéro")
                }
                .font(.caption).foregroundColor(.white.opacity(0.5))
                ForEach(limits) { r in
                    GridRow {
                        markRow(r)
                        Text(r.spentText); Text(r.leftText)
                        Text(r.id == "rctx" ? (r.note.isEmpty ? "–" : r.note + " tok")
                                            : (r.note.isEmpty ? "–" : r.note.replacingOccurrences(of: "↻ ", with: "dans ")))
                            .foregroundColor(.white.opacity(0.65))
                    }
                }
            }
            .font(.system(size: 13))
            Divider().overlay(Color.white.opacity(0.15))
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Aujourd'hui").font(.caption).foregroundColor(.white.opacity(0.5))
                    Text(store.real.todayOfWeek.map { String(format: "+%.0f%% de la semaine", $0) } ?? "–")
                        .font(.system(size: 13, weight: .semibold))
                    Text(tokStr(store.sessions.reduce(0) { $0 + $1.tokens }) + " tok")
                        .font(.caption).foregroundColor(.white.opacity(0.65))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Cette semaine (7 j)").font(.caption).foregroundColor(.white.opacity(0.5))
                    Text(limits[1].unknown ? "–" : "\(limits[1].spentText) utilisés").font(.system(size: 13, weight: .semibold))
                    Text(limits[1].note.replacingOccurrences(of: "↻ ", with: "remise à zéro dans "))
                        .font(.caption).foregroundColor(.white.opacity(0.65))
                }
            }
            Divider().overlay(Color.white.opacity(0.15))
            Text("Tokens consommés par modèle").font(.caption).foregroundColor(.white.opacity(0.5))
            periodChips
            if models.isEmpty {
                Text("Aucun sur cette période.").font(.system(size: 12)).foregroundColor(.white.opacity(0.55))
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
            Text(footnote).font(.caption).foregroundColor(.white.opacity(0.45))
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

    @ViewBuilder var quotasTab: some View {
        if store.isReal { realTab } else { estimateTab }
    }

    var estimateTab: some View {
        let rows = store.rows
        let total = store.globalRow
        return VStack(alignment: .leading, spacing: 14) {
            if store.settings.source == .live {
                periodChips
            }
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 9) {
                GridRow {
                    Text("Modèle").gridColumnAlignment(.leading)
                    Text("Utilisé"); Text(store.spentLabel); Text("Restant")
                }
                .font(.caption).foregroundColor(.white.opacity(0.5))
                ForEach(rows) { r in
                    GridRow {
                        markRow(r)
                        Text(pctStr(r.pct)); Text(r.spentText); Text(r.leftText)
                    }
                }
                Divider().overlay(Color.white.opacity(0.15)).gridCellColumns(4)
                GridRow {
                    markRow(total, bold: true)
                    Text(pctStr(total.pct)); Text(total.spentText); Text(total.leftText)
                }
                .fontWeight(.semibold)
            }
            .font(.system(size: 13))
            Spacer(minLength: 0)
            Text(footnote).font(.caption).foregroundColor(.white.opacity(0.45))
        }
    }

    func duration(_ s: SessionInfo) -> String {
        let m = max(1, Int(s.end.timeIntervalSince(s.start) / 60))
        return m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60))" : "\(m) min"
    }

    /// « Contexte 45 % · 2 compactages (−337k) »
    func sessionExtra(_ s: SessionInfo) -> String {
        var parts: [String] = []
        if let p = store.real.contexts[s.id]?.percent, store.settings.source != .demo {
            parts.append(String(format: "Contexte %.0f%%", p))
        }
        if s.compactions > 0 {
            var t = "\(s.compactions) compactage\(s.compactions > 1 ? "s" : "")"
            if s.droppedTokens > 0 { t += " (−\(tokStr(s.droppedTokens)))" }
            parts.append(t)
        }
        return parts.joined(separator: " · ")
    }

    func sessionRow(_ s: SessionInfo) -> some View {
        let main = store.settings.models.first { $0.id == s.models.first }
        let names = s.models.compactMap { id in store.settings.models.first { $0.id == id }?.name.replacingOccurrences(of: "Claude ", with: "") }
        let tokensFirst = store.settings.limitBasis == .tokens
        return HStack(alignment: .center, spacing: 10) {
            ClaudeMark(color: Color(hex: main?.colorHex ?? "#FFFFFF"), size: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(s.project).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if s.isLive {
                        Circle().fill(Color(hex: "#4FE3C1")).frame(width: 6, height: 6)
                        Text("en cours").font(.system(size: 10)).foregroundColor(Color(hex: "#4FE3C1"))
                    }
                }
                Text("\(DetailView.hm.string(from: s.start)) – \(DetailView.hm.string(from: s.end)) · \(duration(s)) · \(names.joined(separator: " + "))")
                    .font(.caption).foregroundColor(.white.opacity(0.5)).lineLimit(1)
                if let t = store.real.turns[s.id], store.settings.source != .demo { turnLine(t, named: false) }
                let extra = sessionExtra(s)
                if !extra.isEmpty {
                    Text(extra).font(.caption).foregroundColor(.white.opacity(0.5)).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(tokensFirst ? tokStr(s.tokens) : eur(s.cost)).font(.system(size: 13, weight: .semibold))
                Text(tokensFirst ? eur(s.cost) : tokStr(s.tokens) + " tok").font(.caption).foregroundColor(.white.opacity(0.5))
            }
        }
    }

    var sessionsTab: some View {
        let list = store.sessionsShown
        let waiting = store.settings.source == .demo ? [] : store.real.runningTurns.filter { t in !list.contains { $0.id == t.sessionId } }
        let tokens = list.reduce(0) { $0 + $1.tokens }
        let cost = list.reduce(0.0) { $0 + $1.cost }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(waiting, id: \.sessionId) { t in turnLine(t) }   // session tout juste lancée
            if list.isEmpty {
                Spacer()
                Text("Aucune session Claude Code aujourd'hui.")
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
                    Text("\(list.count) session\(list.count > 1 ? "s" : "") aujourd'hui").font(.caption)
                    Spacer()
                    Text("\(tokStr(tokens)) tok · \(eur(cost))").font(.system(size: 12, weight: .semibold))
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

/// Un anneau de la barre : il « pousse » l'un après l'autre quand la barre s'ouvre.
struct RingRow: View {
    @ObservedObject var store: Store
    let row: Row
    let index: Int
    let right: Bool

    var body: some View {
        RingView(row: row, mode: store.effectiveRingMode)
            .frame(height: store.rowH)
            .scaleEffect(store.isGrown ? 1 : 0.2, anchor: right ? .trailing : .leading)
            .opacity(store.isGrown ? 1 : 0)
            .animation(.spring(response: 0.55, dampingFraction: 0.74).delay(0.10 + 0.09 * Double(index)), value: store.isGrown)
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
                    .offset(x: right ? -cardOverlap : cardOverlap, y: cardTop(idx) - cardHeight / 2)
                    .animation(.spring(response: 0.55, dampingFraction: 0.62), value: idx)
                    .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.22)))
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
                DetailView(store: store).transition(.scale(scale: 0.9, anchor: .trailing).combined(with: .opacity))
            }
            pill(right)
            if !right && store.detailOpen {
                DetailView(store: store).transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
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
        .scaleEffect(store.isGrown ? 1 : 0.2, anchor: right ? .trailing : .leading)
        .opacity(store.isGrown ? 1 : 0)
        .animation(.spring(response: 0.55, dampingFraction: 0.74).delay(0.10 + 0.09 * Double(index)), value: store.isGrown)
    }
}

struct RootView: View {
    @ObservedObject var store: Store

    var body: some View {
        let right = store.settings.edge == .right
        ZStack(alignment: right ? .trailing : .leading) {
            if store.barShown { BarView(store: store) } else { DotView(store: store) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: right ? .trailing : .leading)
        .environment(\.colorScheme, .dark)
    }
}
