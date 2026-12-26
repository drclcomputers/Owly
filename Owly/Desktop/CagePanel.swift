// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import QuartzCore

@MainActor final class CagePanel {
	let panel: GhostPanel
	private let picture: CALayer
	private var images: [Bool: CGImage] = [:]
	private var side: CGFloat = 0
	private var shown: (cage: Cage, occupied: Bool)?

	init(owner: OwlController) {
		panel = GhostPanel(size: CGSize(width: 10, height: 10))
		let view = OwlView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
		view.owner = owner
		view.isCage = true
		picture = view.picture
		view.registerForDraggedTypes([.fileURL])
		panel.contentView = view
		panel.ignoresMouseEvents = true
	}

	func draw(_ cage: Cage, occupied: Bool) {
		if !panel.isVisible { shown = nil }
		if let s = shown, s.occupied == occupied, s.cage.centre == cage.centre, s.cage.angle == cage.angle, s.cage.scale == cage.scale { return }
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		let want = (hypot(cage.size.width, cage.size.height) + 8).rounded(.up)
		if want != side { side = want; panel.setContentSize(CGSize(width: want, height: want)) }
		if shown?.occupied != occupied {
			let image = images[occupied] ?? Cage.render(open: !occupied).cgImage(.barn)
			images[occupied] = image
			picture.contents = image
			panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + (occupied ? 1 : -1))
		}
		picture.bounds = CGRect(origin: .zero, size: cage.size)
		picture.position = CGPoint(x: side / 2, y: side / 2)
		picture.transform = CATransform3DMakeRotation(cage.angle, 0, 0, 1)
		CATransaction.commit()
		let k = panel.backingScaleFactor
		panel.setFrameOrigin(CGPoint(x: ((cage.centre.x - side / 2) * k).rounded() / k, y: ((cage.centre.y - side / 2) * k).rounded() / k))
		shown = (cage, occupied)
		if !panel.isVisible { panel.orderFrontRegardless() }
	}

	func hide() { if panel.isVisible { panel.orderOut(nil) } }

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
