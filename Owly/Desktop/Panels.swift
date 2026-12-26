import AppKit
import SpriteKit

/// A see-through, borderless panel that floats above windows and the Dock on every Space.
class GhostPanel: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Let Owly wander wherever he likes, including partly off-screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

extension Bitmap {
    func cgImage(_ theme: OwlTheme) -> CGImage? {
        guard let p = CGDataProvider(data: Data(rgba(theme)) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    @MainActor func texture(_ theme: OwlTheme) -> SKTexture? {
        guard let i = cgImage(theme) else { return nil }
        let t = SKTexture(cgImage: i)
        t.filteringMode = .nearest       // keep the pixels crisp
        return t
    }
}

/// Feathers, hearts and so on. They live in their own click-through panel so they stay put when Owly moves off.
@MainActor final class SparkPanel {
    private let panel = GhostPanel(size: CGSize(width: 520, height: 420))
    private let view = SKView(frame: CGRect(x: 0, y: 0, width: 520, height: 420))
    private let scene = SKScene(size: CGSize(width: 520, height: 420))
    private var textures: [Spark: SKTexture] = [:]
    private var theme = OwlTheme.barn
    private var hideAt = Date.distantPast

    init() {
        panel.ignoresMouseEvents = true
        view.allowsTransparency = true
        scene.backgroundColor = .clear
        view.presentScene(scene)
        panel.contentView = view
        view.isPaused = true
    }

    func emit(_ s: Spark, count: Int, at p: CGPoint, theme: OwlTheme, scale: CGFloat) {
        if theme != self.theme { textures = [:]; self.theme = theme }
        guard let tex = textures[s] ?? s.bitmap.texture(theme) else { return }
        textures[s] = tex
        let f = panel.frame
        if !panel.isVisible || hypot(p.x - f.midX, p.y - f.midY) > 110 {
            let o = CGPoint(x: (p.x - f.width / 2).rounded(), y: (p.y - f.height / 2).rounded())
            for n in scene.children { n.position.x += f.minX - o.x; n.position.y += f.minY - o.y }
            panel.setFrameOrigin(o)
        }
        for _ in 0..<count {
            let n = SKSpriteNode(texture: tex)
            n.setScale(scale)
            n.position = CGPoint(x: p.x - panel.frame.minX + .random(in: -12...12), y: p.y - panel.frame.minY + .random(in: -8...8))
            scene.addChild(n)
            n.run(.sequence([motion(s), .removeFromParent()]))
        }
        hideAt = Date().addingTimeInterval(2.6)
        view.isPaused = false
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func motion(_ s: Spark) -> SKAction {
        switch s {
        case .feather:
            let out = SKAction.moveBy(x: .random(in: -150...150), y: .random(in: 10...120), duration: 0.35)
            out.timingMode = .easeOut
            let fall = SKAction.group([.moveBy(x: .random(in: -30...30), y: -110, duration: 1.5), .rotate(byAngle: .random(in: -4...4), duration: 1.5),
                                       .sequence([.wait(forDuration: 0.9), .fadeOut(withDuration: 0.6)])])
            return .sequence([out, fall])
        case .star:
            let a = CGFloat.random(in: 0.3...2.8)
            return .group([.moveBy(x: cos(a) * 60, y: sin(a) * 45, duration: 0.7), .rotate(byAngle: 2, duration: 0.7), .fadeOut(withDuration: 0.7)])
        case .puff:
            return .group([.moveBy(x: .random(in: -35...35), y: .random(in: 0...10), duration: 0.45), .fadeOut(withDuration: 0.45)])
        default:
            let side = CGFloat.random(in: 12...34) * (Bool.random() ? 1 : -1)
            return .group([.moveBy(x: side, y: 75, duration: 1.5), .sequence([.wait(forDuration: 0.8), .fadeOut(withDuration: 0.7)])])
        }
    }

    func tidy() {
        if panel.isVisible && Date() > hideAt { view.isPaused = true; scene.removeAllChildren(); panel.orderOut(nil) }
    }
}
