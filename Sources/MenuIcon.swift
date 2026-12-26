import SwiftUI
import AppKit

// MARK: - La fleur dans la barre des menus
//
// Au repos, c'est le dessin d'origine, immobile. Toutes les 10 secondes elle s'anime un court instant
// (pétales, regard, clin d'œil). Les images sont calculées une seule fois : presque aucune énergie au repos.

@MainActor enum FlowerFrames {
    static let fps = 20.0, duration = 1.8

    /// L'image à l'instant `p` de l'animation (0 et 1 : au repos).
    static func view(_ p: Double, size: CGFloat) -> some View {
        let envelope = sin(.pi * min(max(p, 0), 1))              // part de zéro et y revient
        let angle = -.pi * 0.36 + 2 * .pi * min(max((p - 0.15) / 0.6, 0), 1)   // les yeux font un tour
        let blink = max(0, 1 - abs(p - 0.85) / 0.07)
        let pose = FlowerPose(time: p * duration * 1.6, blink: blink,
                              look: CGVector(dx: cos(angle), dy: sin(angle)), sway: envelope * 2)
        return FlowerView(pose: pose, size: size)
            .rotationEffect(.degrees(16 * sin(2 * .pi * p) * envelope))
    }

    static func image(_ p: Double, points: CGFloat = 22) -> NSImage? {
        let r = ImageRenderer(content: view(p, size: points))
        r.scale = 2
        guard let cg = r.cgImage else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: points, height: points))
    }
}

@MainActor final class FlowerStatusIcon {
    private weak var button: NSStatusBarButton?
    private var frames: [NSImage] = []
    private var idle: Timer?
    private var playing: Timer?
    private var index = 0

    init?(button: NSStatusBarButton) {
        let count = Int(FlowerFrames.fps * FlowerFrames.duration)
        frames = (0...count).compactMap { FlowerFrames.image(Double($0) / Double(count)) }
        guard frames.count == count + 1 else { return nil }
        self.button = button
        button.image = frames[0]
        idle = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.play() }
        }
    }

    func play() {
        // « Réduire les animations » (réglage de macOS) : la fleur reste immobile.
        guard playing == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        index = 0
        playing = Timer.scheduledTimer(withTimeInterval: 1 / FlowerFrames.fps, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.step() }
        }
    }

    private func step() {
        guard playing != nil else { return }
        index += 1
        if index >= frames.count {
            playing?.invalidate(); playing = nil
            button?.image = frames[0]
        } else {
            button?.image = frames[index]
        }
    }
}
