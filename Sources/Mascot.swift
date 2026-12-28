import SwiftUI
import AppKit

// MARK: - La fleur (mascotte) et l'animation de remise à zéro des quotas
//
// La fleur est dessinée en vectoriel d'après le contour mesuré sur le dessin d'origine (docs/fleur.svg a
// les mêmes valeurs) : repère de -120 à 120, un pétale mesure environ 100 unités. Tout est calculé à partir du temps
// écoulé, ce qui permet de rendre n'importe quelle image de l'animation (captures, GIF du README).

enum Flower {
    static let orange = Color(red: 1.0, green: 0.435, blue: 0.239)      // #FF6F3D
    /// Contour du dessin d'origine : rayon (de 0 à 100) tous les degrés, en partant de la droite et en
    /// tournant dans le sens horaire. Mesuré directement sur l'image, donc fidèle à la silhouette.
    static let radii: [Double] = [
        45.6, 47.8, 50.3, 52.8, 55.2, 57.4, 59.6, 61.7, 63.8, 65.9, 67.8, 69.7, 71.5, 73.6, 75.5, 77.4, 79.2, 80.9, 82.5, 84.0, 85.3, 86.4, 87.5, 88.3, 89.1, 89.6, 90.1, 90.3, 90.2, 89.9,
        89.4, 88.6, 87.6, 86.4, 84.9, 83.1, 81.1, 78.9, 76.4, 73.7, 71.1, 69.7, 70.4, 73.1, 76.9, 80.5, 83.5, 86.0, 88.2, 90.0, 91.5, 92.7, 93.6, 94.4, 95.0, 95.5, 95.9, 96.0, 95.9, 95.6,
        95.1, 94.3, 93.3, 91.8, 90.1, 88.1, 85.8, 83.0, 79.9, 76.6, 73.2, 69.7, 66.3, 62.8, 59.7, 57.4, 56.4, 56.9, 58.3, 60.3, 62.2, 64.0, 65.8, 67.6, 69.2, 71.0, 72.6, 74.1, 75.5, 76.7,
        77.8, 78.6, 79.4, 80.0, 80.5, 80.7, 80.7, 80.5, 80.0, 79.3, 78.3, 77.0, 75.4, 73.5, 71.4, 69.3, 67.0, 64.6, 62.0, 59.4, 56.6, 54.4, 53.0, 53.3, 54.9, 57.0, 59.3, 61.5, 63.7, 65.7,
        67.6, 69.3, 71.0, 72.7, 74.4, 76.0, 77.6, 79.2, 80.7, 82.0, 83.2, 84.3, 85.4, 86.4, 87.2, 88.0, 88.6, 89.1, 89.4, 89.7, 89.8, 89.7, 89.4, 88.9, 88.3, 87.5, 86.4, 85.2, 83.8, 82.1,
        80.3, 78.2, 75.9, 73.3, 70.6, 67.6, 65.1, 63.5, 63.8, 65.2, 67.2, 69.1, 70.9, 72.5, 74.1, 75.6, 77.0, 78.2, 79.4, 80.5, 81.4, 82.3, 83.1, 83.9, 84.4, 84.9, 85.2, 85.4, 85.6, 85.7,
        85.7, 85.7, 85.5, 85.3, 85.0, 84.6, 84.1, 83.5, 82.8, 82.0, 81.0, 79.9, 78.7, 77.5, 76.2, 74.8, 73.4, 71.9, 70.3, 68.6, 66.8, 64.8, 62.8, 60.7, 58.6, 56.5, 54.2, 51.8, 49.8, 48.8,
        49.1, 50.2, 51.5, 52.7, 54.0, 55.3, 56.7, 58.1, 59.8, 61.4, 63.2, 64.8, 66.4, 68.1, 69.8, 71.6, 73.3, 75.0, 76.7, 78.6, 80.5, 82.4, 84.2, 86.1, 87.9, 89.7, 91.4, 93.2, 94.8, 96.2,
        97.4, 98.3, 99.1, 99.5, 99.8, 99.7, 99.3, 98.5, 97.3, 95.7, 93.6, 91.2, 88.3, 85.0, 81.3, 77.4, 73.1, 68.6, 64.1, 59.8, 55.6, 51.8, 49.5, 48.8, 50.2, 53.0, 56.8, 60.9, 65.0, 68.7,
        72.1, 75.2, 78.3, 81.3, 84.0, 86.3, 88.3, 89.9, 91.2, 92.0, 92.5, 92.6, 92.3, 91.7, 90.7, 89.4, 87.7, 85.7, 83.7, 81.5, 79.3, 77.0, 74.7, 72.3, 69.9, 67.6, 65.3, 63.1, 60.7, 58.3,
        55.9, 53.7, 51.5, 49.4, 48.1, 48.3, 50.7, 54.4, 58.6, 62.5, 66.1, 69.5, 72.7, 75.6, 78.3, 80.6, 82.8, 84.7, 86.3, 87.7, 88.8, 89.8, 90.6, 91.2, 91.5, 91.7, 91.8, 91.7, 91.3, 90.8,
        90.1, 89.3, 88.3, 87.1, 85.7, 84.1, 82.4, 80.6, 78.7, 76.7, 74.7, 72.7, 70.6, 68.5, 66.6, 64.8, 63.0, 61.1, 59.3, 57.5, 55.8, 54.1, 52.4, 50.8, 49.1, 47.7, 46.4, 45.2, 44.3, 44.4]
    static let core: Double = 44                  // en dessous, le centre ne bouge pas quand les pétales s'ouvrent
    static let eyes: [CGPoint] = [CGPoint(x: -19.2, y: 1.5), CGPoint(x: 19.0, y: -4.6)]
    static let eyeRX: Double = 10.2, eyeRY: Double = 11.2, pupilR: Double = 6.4, lookReach: Double = 7.4

    /// La silhouette à un instant donné : chaque pétale ondule et s'étire un peu, `bloom` les ferme ou les ouvre.
    static func outline(time: Double, bloom: Double, sway amount: Double = 1) -> Path {
        var path = Path()
        let n = radii.count
        let open = 0.3 + 0.7 * bloom
        for k in 0..<n {
            let deg = Double(k) * 360 / Double(n)
            let r = radii[k]
            let tip = min(max((r - core) / (100 - core), 0), 1)              // 0 au creux, 1 au bout du pétale
            let sway = amount * (0.05 * sin(time * 4.6 + deg * 0.07) + 0.03 * sin(time * 3.1 + deg * 0.12 + 1)) * tip
            let stretch = 1 + amount * 0.035 * sin(time * 3.1 + deg * 0.05)
            let rr = core + (r - core) * open * stretch
            let a = deg * .pi / 180 + sway
            let pt = CGPoint(x: cos(a) * rr, y: sin(a) * rr)
            if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}

/// Ce que fait la fleur à un instant donné.
struct FlowerPose {
    var time: Double = 0                     // fait onduler les pétales
    var bloom: Double = 1                    // 0 : pétales repliés, 1 : ouverts
    var blink: Double = 0                    // 0 : yeux ouverts, 1 : fermés
    var happy: Double = 0                    // yeux en « ^ ^ »
    var look = CGVector(dx: 0.42, dy: -0.91) // direction du regard (le dessin d'origine regarde en haut à droite)
    var sway: Double = 1                     // ampleur de l'ondulation (0 : le dessin exact)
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

            ctx.fill(Flower.outline(time: p.time, bloom: p.bloom, sway: p.sway), with: .color(Flower.orange))

            let ink = Color(white: 0.07)
            let open = max(0, 1 - p.blink) * (1 - p.happy)
            for e in Flower.eyes {
                let rx = Flower.eyeRX, ry = Flower.eyeRY
                if open > 0.03 {
                    let eye = Path(ellipseIn: CGRect(x: e.x - rx, y: e.y - ry * open, width: 2 * rx, height: 2 * ry * open))
                    ctx.fill(eye, with: .color(.white))
                    var c = ctx
                    c.clip(to: eye)
                    let pr = Flower.pupilR
                    let px = e.x + p.look.dx * Flower.lookReach, py = e.y + p.look.dy * Flower.lookReach
                    c.fill(Path(ellipseIn: CGRect(x: px - pr, y: py - pr, width: 2 * pr, height: 2 * pr)), with: .color(ink))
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
            mouth.move(to: CGPoint(x: -3.2 - 3 * s, y: 3.6))
            mouth.addQuadCurve(to: CGPoint(x: 5.5 + 3 * s, y: 3.5), control: CGPoint(x: 1.2, y: 10 + 9 * s))
            if s > 0.05 {
                var open = mouth
                open.addQuadCurve(to: CGPoint(x: -3.2 - 3 * s, y: 3.6), control: CGPoint(x: 1.2, y: 3.6 + 2 * s))
                open.closeSubpath()
                ctx.fill(open, with: .color(Color(red: 0.35, green: 0.05, blue: 0.05).opacity(s)))
            }
            ctx.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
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

    var title: String { kind == .fiveHour ? L("Session 5 h rechargée !", "5 h session recharged!") : L("Semaine rechargée !", "Week recharged!") }
    var subtitle: String {
        let p = String(format: "%.0f", min(max(previous, 0), 100))
        return L("100 % disponible · avant : \(p) % utilisés", "100% available · before: \(p)% used")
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
        let half = CGFloat(cardW) / 2
        let cardX: CGFloat = right ? W - half + 7 : half - 7            // déborde de l'écran comme le point
        let cx = right ? W - 114.0 : 114.0                              // centre du contenu

        // 2. La fleur arrive en roulant depuis le bord, et repart de la même façon.
        let inP = phase(t, 0.3, 0.75), outP = phase(t, end - 0.95, 0.6)
        let arrive = easeOutBack(inP) * (1 - easeIn(outP))
        let travel = (1 - arrive) * 80 * side
        let appear = easeOut(phase(t, 0.3, 0.3))                       // elle n'apparaît qu'une fois la forme noire ouverte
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
        let look = CGVector(dx: mix(0.42, cos(tipAngle), follow), dy: mix(-0.91, sin(tipAngle), follow))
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
                .scaleEffect(max(0.05, mix(0.15, 1, arrive)) * appear)
                .position(x: cx + travel, y: fy + jumpY)
                .frame(width: W, height: H)
                .mask(RoundedRectangle(cornerRadius: 30, style: .continuous)      // jamais en dehors de la forme noire
                    .frame(width: cardW, height: cardH).position(x: cardX, y: H / 2))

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
