// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import QuartzCore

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
	
	override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

extension Bitmap {
	func cgImage(_ theme: OwlTheme) -> CGImage? {
		guard let p = CGDataProvider(data: Data(rgba(theme)) as CFData) else { return nil }
		return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
					   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
					   provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
	}
}

@MainActor final class SparkPanel {
	private let panel = GhostPanel(size: CGSize(width: 520, height: 420))
	private let canvas = CALayer()
	private var images: [Spark: CGImage] = [:]
	private var theme = OwlTheme.barn
	private var live: [(layer: CALayer, until: Date)] = []

	init() {
		let view = NSView(frame: CGRect(x: 0, y: 0, width: 520, height: 420))
		view.layer = canvas
		view.wantsLayer = true
		panel.contentView = view
		panel.ignoresMouseEvents = true
	}

	func emit(_ s: Spark, count: Int, at p: CGPoint, theme: OwlTheme, scale: CGFloat) {
		if theme != self.theme { images = [:]; self.theme = theme }
		let bitmap = s.bitmap
		guard let image = images[s] ?? bitmap.cgImage(theme) else { return }
		images[s] = image

		CATransaction.begin()
		CATransaction.setDisableActions(true)
		let f = panel.frame
		if live.isEmpty || hypot(p.x - f.midX, p.y - f.midY) > 110 {
			let o = CGPoint(x: (p.x - f.width / 2).rounded(), y: (p.y - f.height / 2).rounded())
			for l in live { l.layer.position.x += f.minX - o.x; l.layer.position.y += f.minY - o.y }
			panel.setFrameOrigin(o)
		}
		for _ in 0..<count {
			let l = CALayer(), m = motion(s)
			l.contents = image
			l.magnificationFilter = .nearest
			l.bounds = CGRect(x: 0, y: 0, width: CGFloat(bitmap.width) * scale, height: CGFloat(bitmap.height) * scale)
			l.position = CGPoint(x: p.x - panel.frame.minX + .random(in: -12...12), y: p.y - panel.frame.minY + .random(in: -8...8))
			l.opacity = 0
			l.add(m, forKey: nil)
			canvas.addSublayer(l)
			live.append((l, Date().addingTimeInterval(m.duration + 0.1)))
		}
		CATransaction.commit()
		if !panel.isVisible { panel.orderFrontRegardless() }
	}

	private func motion(_ s: Spark) -> CAAnimation {
		switch s {
		case .feather:
			let a = CGPoint(x: .random(in: -150...150), y: .random(in: 10...120))
			return play([a, CGPoint(x: a.x + .random(in: -30...30), y: a.y - 110)], firstLeg: 0.19, spin: .random(in: -4...4), fadeAt: 0.68, lasting: 1.85)
		case .star:
			let a = CGFloat.random(in: 0.3...2.8)
			return play([CGPoint(x: cos(a) * 60, y: sin(a) * 45)], spin: 2, fadeAt: 0, lasting: 0.7)
		case .puff:
			return play([CGPoint(x: .random(in: -35...35), y: .random(in: 0...10))], fadeAt: 0, lasting: 0.45)
		default:
			return play([CGPoint(x: .random(in: 12...34) * (Bool.random() ? 1 : -1), y: 75)], fadeAt: 0.53, lasting: 1.5)
		}
	}

	private func play(_ stops: [CGPoint], firstLeg: Double = 1, spin: CGFloat = 0, fadeAt: Double, lasting: Double) -> CAAnimation {
		let move = CAKeyframeAnimation(keyPath: "position")
		move.isAdditive = true
		move.values = ([.zero] + stops).map { NSValue(point: $0) }
		move.keyTimes = stops.count == 1 ? [0, 1] : [0, NSNumber(value: firstLeg), 1]
		move.timingFunctions = [CAMediaTimingFunction(name: stops.count == 1 ? .linear : .easeOut), CAMediaTimingFunction(name: .linear)].prefix(stops.count).map { $0 }
		let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
		turn.values = [0, 0, spin]
		turn.keyTimes = [0, NSNumber(value: stops.count == 1 ? 0 : firstLeg), 1]
		let fade = CAKeyframeAnimation(keyPath: "opacity")
		fade.values = [1, 1, 0]
		fade.keyTimes = [0, NSNumber(value: fadeAt), 1]
		let all = CAAnimationGroup()
		all.animations = [move, turn, fade]
		all.duration = lasting
		return all
	}

	func tidy() {
		guard !live.isEmpty else { return }
		let now = Date()
		live.removeAll { l in
			guard l.until < now else { return false }
			l.layer.removeFromSuperlayer()
			return true
		}
	}

	func hide() {
		for l in live { l.layer.removeFromSuperlayer() }
		live = []
		panel.orderOut(nil)
	}
}
