// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import SpriteKit

@MainActor final class CagePanel {
    let panel: GhostPanel
    private let view: OwlView
    private let scene: SKScene
    private let sprite = SKSpriteNode()
    private var textures: [Bool: SKTexture] = [:]
    private var side: CGFloat = 0

    init(owner: OwlController) {
        panel = GhostPanel(size: CGSize(width: 10, height: 10))
        view = OwlView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        scene = SKScene(size: CGSize(width: 10, height: 10))
        view.owner = owner
        view.isCage = true
        view.allowsTransparency = true
        view.registerForDraggedTypes([.fileURL])
        scene.backgroundColor = .clear
        scene.scaleMode = .resizeFill
        scene.addChild(sprite)
        view.presentScene(scene)
        panel.contentView = view
        panel.ignoresMouseEvents = true
    }

    func draw(_ cage: Cage, occupied: Bool, fps: Int) {
        let want = (hypot(cage.size.width, cage.size.height) + 8).rounded(.up)
        if want != side { side = want; panel.setContentSize(CGSize(width: want, height: want)) }
        let tex = textures[!occupied] ?? Cage.render(open: !occupied).texture(.barn)
        textures[!occupied] = tex
        sprite.texture = tex
        sprite.size = cage.size
        sprite.position = CGPoint(x: side / 2, y: side / 2)
        sprite.zRotation = cage.angle
        panel.setFrameOrigin(CGPoint(x: (cage.centre.x - side / 2).rounded(), y: (cage.centre.y - side / 2).rounded()))
        let level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + (occupied ? 1 : -1))
        if panel.level != level { panel.level = level }
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
        if !panel.isVisible { view.isPaused = false; panel.orderFrontRegardless() }
    }

    func hide() { if panel.isVisible { panel.orderOut(nil); view.isPaused = true } }

    func contains(_ p: CGPoint, _ cage: Cage) -> Bool {
        let q = unrotate(p, about: cage.centre, by: cage.angle)
        return outline.covers(Int(((q.x - cage.centre.x + cage.size.width / 2) / cage.scale).rounded(.down)),
                              Int(((cage.centre.y + cage.size.height / 2 - q.y) / cage.scale).rounded(.down)))
    }
    private let outline = Cage.render(open: false)
}

func unrotate(_ p: CGPoint, about c: CGPoint, by angle: CGFloat) -> CGPoint {
    let dx = p.x - c.x, dy = p.y - c.y, s = sin(-angle), k = cos(-angle)
    return CGPoint(x: c.x + dx * k - dy * s, y: c.y + dx * s + dy * k)
}
