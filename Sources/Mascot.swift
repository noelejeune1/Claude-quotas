import SwiftUI
import AppKit

// MARK: - La fleur (mascotte) et l'animation de remise à zéro des quotas
//
// La fleur est dessinée en vectoriel, avec exactement les mêmes valeurs que docs/fleur.svg :
// repère de -120 à 120, un pétale mesure environ 100 unités. Tout est calculé à partir du temps
// écoulé, ce qui permet de rendre n'importe quelle image de l'animation (captures, GIF du README).

enum Flower {
    static let orange = Color(red: 1.0, green: 0.435, blue: 0.239)      // #FF6F3D
    /// (angle depuis le haut dans le sens horaire, longueur, demi-largeur)
    static let petals: [(angle: Double, length: Double, half: Double)] = [
        (-26, 100, 22), (13, 98, 22), (60, 100, 25), (113, 98, 24), (145, 99, 23),
        (175, 86, 21), (205, 89, 22), (238, 90, 23), (272, 90, 23)]
    static let base: Double = 8        // les pétales partent de là
    static let body: Double = 40       // disque central
    static let eyes: [CGPoint] = [CGPoint(x: -21, y: 1), CGPoint(x: 21, y: -7)]
    static let eyeR: Double = 11, pupilR: Double = 7

    /// Un pétale le long de l'axe x : étroit à la base, rond au bout (même tracé que le SVG).
    static func petal(_ length: Double, _ half: Double) -> Path {
        let l = length - base
        var p = Path()
        p.move(to: CGPoint(x: base, y: 0))
        p.addCurve(to: CGPoint(x: length, y: 0), control1: CGPoint(x: base + 0.35 * l, y: -1.1 * half),
                   control2: CGPoint(x: length, y: -0.95 * half))
        p.addCurve(to: CGPoint(x: base, y: 0), control1: CGPoint(x: length, y: 0.95 * half),
                   control2: CGPoint(x: base + 0.35 * l, y: 1.1 * half))
        p.closeSubpath()
        return p
    }
}

/// Ce que fait la fleur à un instant donné.
struct FlowerPose {
    var time: Double = 0                     // fait onduler les pétales
    var bloom: Double = 1                    // 0 : pétales repliés, 1 : ouverts
    var blink: Double = 0                    // 0 : yeux ouverts, 1 : fermés
    var happy: Double = 0                    // yeux en « ^ ^ »
    var look = CGVector(dx: 0.49, dy: -0.49) // direction du regard (le dessin d'origine regarde en haut à droite)
    var smile: Double = 0                    // 0 : petit sourire, 1 : bouche ouverte
}

struct FlowerView: View {
    var pose = FlowerPose()
    var size: CGFloat = 100

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / 240
            ctx.translateBy(x: sz.width / 2, y: sz.height / 2)
            ctx.scaleBy(x: k, y: k)
            let p = pose

            var shape = Path()
            for (i, pt) in Flower.petals.enumerated() {
                let phase = Double(i) * 1.7
                let sway = sin(p.time * 5.2 + phase) * 4                          // chaque pétale ondule à son rythme
                let stretch = 1 + 0.045 * sin(p.time * 3.1 + phase * 1.3)
                let length = Flower.base + (pt.length - Flower.base) * (0.3 + 0.7 * p.bloom) * stretch
                let half = pt.half * (0.55 + 0.45 * p.bloom)
                let a = (pt.angle + sway - 90) * .pi / 180
                shape.addPath(Flower.petal(length, half), transform: CGAffineTransform(rotationAngle: a))
            }
            let b = Flower.body
            shape.addEllipse(in: CGRect(x: -b, y: -b, width: 2 * b, height: 2 * b))
            ctx.fill(shape, with: .color(Flower.orange))

            let ink = Color(white: 0.07)
            let open = max(0, 1 - p.blink) * (1 - p.happy)
            for e in Flower.eyes {
                let r = Flower.eyeR
                if open > 0.03 {
                    let eye = Path(ellipseIn: CGRect(x: e.x - r, y: e.y - r * open, width: 2 * r, height: 2 * r * open))
                    ctx.fill(eye, with: .color(.white))
                    var c = ctx
                    c.clip(to: eye)
                    let pr = Flower.pupilR
                    let px = e.x + p.look.dx * 4.8, py = e.y + p.look.dy * 4.8
                    c.fill(Path(ellipseIn: CGRect(x: px - pr, y: py - pr, width: 2 * pr, height: 2 * pr)), with: .color(ink))
                    c.fill(Path(ellipseIn: CGRect(x: px - 3.6, y: py - 4.2, width: 2.6, height: 2.6)), with: .color(.white.opacity(0.9)))
                }
                if p.happy > 0.03 {            // yeux rieurs « ^ »
                    var arc = Path()
                    arc.move(to: CGPoint(x: e.x - 8, y: e.y + 3))
                    arc.addQuadCurve(to: CGPoint(x: e.x + 8, y: e.y + 3), control: CGPoint(x: e.x, y: e.y - 9))
                    ctx.stroke(arc, with: .color(ink.opacity(p.happy)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                } else if p.blink > 0.5 {       // clin d'œil : une paupière fermée
                    var lid = Path()
                    lid.move(to: CGPoint(x: e.x - 9, y: e.y))
                    lid.addQuadCurve(to: CGPoint(x: e.x + 9, y: e.y), control: CGPoint(x: e.x, y: e.y + 5))
                    ctx.stroke(lid, with: .color(ink), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                }
            }

            // bouche : petit sourire, qui s'ouvre quand la fleur est contente
            let s = min(max(p.smile, 0), 1)
            var mouth = Path()
            mouth.move(to: CGPoint(x: -3 - 3 * s, y: 7))
            mouth.addQuadCurve(to: CGPoint(x: 9 + 3 * s, y: 7), control: CGPoint(x: 3, y: 13 + 9 * s))
            if s > 0.05 {
                var open = mouth
                open.addQuadCurve(to: CGPoint(x: -3 - 3 * s, y: 7), control: CGPoint(x: 3, y: 7 + 2 * s))
                open.closeSubpath()
                ctx.fill(open, with: .color(Color(red: 0.35, green: 0.05, blue: 0.05).opacity(s)))
            }
            ctx.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

// MARK: - Fête de la remise à zéro

struct Celebration: Equatable {
    enum Kind: Equatable { case fiveHour, week }
    let id = UUID()
    let kind: Kind
    let previous: Double          // % utilisé juste avant la remise à zéro
    let start: Date

    static let duration: Double = 5.6
    static let size = CGSize(width: 250, height: 262)

    var title: String { kind == .fiveHour ? "Session 5 h rechargée !" : "Semaine rechargée !" }
    var subtitle: String {
        let p = String(format: "%.0f", min(max(previous, 0), 100))
        return "100 % disponible · avant : \(p) % utilisés"
    }
}

/// Petites fonctions d'animation (t de 0 à 1).
private func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
private func phase(_ t: Double, _ from: Double, _ length: Double) -> Double { clamp01((t - from) / length) }
private func easeInOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
private func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
private func easeIn(_ x: Double) -> Double { x * x * x }
private func easeOutBack(_ x: Double) -> Double {
    let c1 = 1.70158, c3 = c1 + 1
    return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
}
/// Bosse de 0 à 1 puis 0, centrée sur `at`.
private func bump(_ t: Double, at: Double, width: Double) -> Double {
    let x = abs(t - at) / width
    return x >= 1 ? 0 : (1 + cos(.pi * x)) / 2
}
private func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

/// La scène complète : la forme noire sort du point, la fleur arrive en roulant, regarde la jauge se
/// remplir, saute de joie dans une pluie de pétales, annonce la bonne nouvelle, puis repart dans le point.
struct CelebrationView: View {
    let c: Celebration
    let right: Bool
    var fixedTime: Double? = nil      // pour les captures : une image précise de l'animation

    var body: some View {
        if let t = fixedTime {
            scene(t)
        } else {
            TimelineView(.animation) { tl in scene(tl.date.timeIntervalSince(c.start)) }
        }
    }

    // Couleurs de la jauge : de la couleur de la limite atteinte au vert « tout est disponible ».
    static let from = (r: 0.95, g: 0.42, b: 0.42)
    static let to = (r: 0.31, g: 0.89, b: 0.76)

    func scene(_ t: Double) -> some View {
        let W = Celebration.size.width, H = Celebration.size.height
        let side: Double = right ? 1 : -1                     // +1 : l'écran est à droite
        let week = c.kind == .week
        let end = Celebration.duration

        // 1. La forme noire sort du point (même style que la barre) puis y retourne.
        let openP = easeOutBack(phase(t, 0, 0.55))
        let closeP = easeIn(phase(t, end - 0.55, 0.5))
        let grow = max(0, openP * (1 - closeP))
        let cardW = mix(26, 228, grow), cardH = mix(44, 236, grow)
        let cardX = right ? W - cardW / 2 + 7 : cardW / 2 - 7          // déborde de l'écran comme le point
        let cx = right ? W - 114.0 : 114.0                              // centre du contenu

        // 2. La fleur arrive en roulant depuis le bord, et repart de la même façon.
        let inP = phase(t, 0.2, 0.75), outP = phase(t, end - 0.95, 0.6)
        let arrive = easeOutBack(inP) * (1 - easeIn(outP))
        let travel = (1 - arrive) * 95 * side
        // en allant vers l'intérieur elle tourne dans un sens, en repartant vers le bord dans l'autre
        let roll = ((1 - easeOut(inP)) + easeIn(outP)) * 300 * side
        let spin = week ? easeInOut(phase(t, 2.05, 0.7)) * 360 : 0      // la semaine mérite un tour complet
        let sway = sin(t * 3.2) * 7 * phase(t, 2.8, 0.4) * (1 - outP)

        // 3. La jauge se remplit : de ce qui restait jusqu'à 100 %.
        let left0 = 1 - min(max(c.previous, 0), 100) / 100
        let fillP = easeInOut(phase(t, 0.85, 1.15))
        let fill = mix(left0, 1, fillP)
        let ringIn = phase(t, 0.55, 0.3) * (1 - phase(t, end - 1.1, 0.3))
        let col = Color(red: mix(Self.from.r, Self.to.r, fillP), green: mix(Self.from.g, Self.to.g, fillP),
                        blue: mix(Self.from.b, Self.to.b, fillP))
        let flash = bump(t, at: 2.12, width: 0.45)

        // 4. Le saut de joie : on s'écrase, on bondit, on retombe.
        let jumpT = t - 2.0
        let squash = jumpT > 0 && jumpT < 0.16 ? jumpT / 0.16 : (jumpT >= 0.16 && jumpT < 0.7 ? max(0, 1 - (jumpT - 0.16) / 0.1) : 0)
        let air = jumpT > 0.16 && jumpT < 0.7 ? sin(.pi * (jumpT - 0.16) / 0.54) : 0
        let land = bump(t, at: 2.75, width: 0.14)
        let sx = 1 + 0.14 * squash - 0.06 * air + 0.1 * land
        let sy = 1 - 0.2 * squash + 0.1 * air - 0.12 * land
        let jumpY = -26 * air

        // Regard : suit le bout de la jauge pendant qu'elle se remplit, sinon le dessin d'origine.
        let tipAngle = (-90 + 360 * fill) * .pi / 180
        let follow = phase(t, 0.8, 0.25) * (1 - phase(t, 1.95, 0.15))
        let look = CGVector(dx: mix(0.49, cos(tipAngle), follow), dy: mix(-0.49, sin(tipAngle), follow))
        let happy = phase(t, 2.02, 0.12) * (1 - phase(t, 3.25, 0.2))
        let blink = bump(t, at: 3.75, width: 0.09) + bump(t, at: end - 1.25, width: 0.08)
        let pose = FlowerPose(time: t, bloom: mix(0.25, 1, easeOutBack(phase(t, 0.35, 0.6))) * (1 - 0.6 * easeIn(outP)),
                              blink: min(1, blink), happy: happy, look: look,
                              smile: happy * 0.9 + 0.35 * bump(t, at: 1.4, width: 0.5))

        // 5. Le texte.
        let textP = easeOut(phase(t, 2.3, 0.4)) * (1 - phase(t, end - 1.3, 0.3))
        let fy = 98.0, ringR = 58.0

        return ZStack {
            // forme noire + liseré
            RoundedRectangle(cornerRadius: mix(12, 30, min(grow, 1)), style: .continuous)
                .fill(ink)
                .overlay(RoundedRectangle(cornerRadius: mix(12, 30, min(grow, 1)), style: .continuous)
                    .stroke(rim, lineWidth: 1.6))
                .frame(width: cardW, height: cardH)
                .position(x: cardX, y: H / 2)

            // jauge
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 6)
                Circle().trim(from: 0, to: fill)
                    .stroke(col, style: StrokeStyle(lineWidth: 6 + 4 * flash, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: col.opacity(0.9 * flash), radius: 10 * flash)
            }
            .frame(width: ringR * 2, height: ringR * 2)
            .scaleEffect(0.85 + 0.15 * ringIn + 0.05 * flash)
            .opacity(ringIn)
            .position(x: cx, y: fy)

            // pluie de pétales
            Confetti(t: t - 2.05, count: week ? 26 : 18, color: col)
                .position(x: cx, y: fy)
                .frame(width: W, height: H)
                .mask(RoundedRectangle(cornerRadius: 30, style: .continuous)      // les pétales restent dans la forme
                    .frame(width: cardW, height: cardH).position(x: cardX, y: H / 2))

            // la fleur
            FlowerView(pose: pose, size: 100)
                .scaleEffect(x: sx, y: sy, anchor: .bottom)
                .rotationEffect(.degrees(roll + spin + sway))
                .scaleEffect(max(0.05, mix(0.15, 1, arrive)))
                .position(x: cx + travel, y: fy + jumpY)

            // le message
            VStack(spacing: 4) {
                Text(c.title).font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                Text(c.subtitle).font(.system(size: 10.5)).foregroundColor(.white.opacity(0.65))
            }
            .lineLimit(1).fixedSize()
            .opacity(textP)
            .offset(y: 10 * (1 - textP))
            .position(x: cx, y: 199)
        }
        .frame(width: W, height: H)
    }
}

/// Petits pétales projetés en éventail, qui retombent en tournant.
struct Confetti: View {
    let t: Double
    let count: Int
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            guard t > 0, t < 1.6 else { return }
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            for i in 0..<count {
                // valeurs pseudo-aléatoires mais fixes pour chaque pétale
                let r1 = abs(sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
                let r2 = abs(sin(Double(i) * 78.233) * 12345.678).truncatingRemainder(dividingBy: 1)
                let a = (Double(i) / Double(count)) * 2 * .pi + r1 * 0.4
                let v = 95 + 70 * r2
                let d = v * t * (1 - t / 3.2)
                let x = cos(a) * d, y = sin(a) * d + 55 * t * t
                let life = 1 - t / 1.6
                var c = ctx
                c.opacity = life
                c.translateBy(x: x, y: y)
                c.rotate(by: .radians(a + t * (4 + 6 * r1)))
                let s = (0.55 + 0.5 * r2) * (0.6 + 0.4 * life)
                c.scaleBy(x: s, y: s)
                let petal = Path(ellipseIn: CGRect(x: -7, y: -3.2, width: 14, height: 6.4))
                c.fill(petal, with: .color(i % 3 == 0 ? color : Flower.orange))
            }
        }
        .frame(width: 260, height: 260)
        .allowsHitTesting(false)
    }
}
