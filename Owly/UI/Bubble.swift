import AppKit
import SwiftUI

enum Ink {
	static let line = Color(red: 0.23, green: 0.14, blue: 0.13)
	static let paper = Color(red: 1.0, green: 0.97, blue: 0.90)
	static let shade = Color(red: 0.95, green: 0.88, blue: 0.75)
	static let accent = Color(red: 0.77, green: 0.39, blue: 0.10)
}

/// A rectangle with stair-stepped corners.
struct PixelRect: Shape {
	var step: CGFloat = 3
	func path(in r: CGRect) -> Path {
		var p = Path()
		p.addRect(CGRect(x: r.minX + 2 * step, y: r.minY, width: r.width - 4 * step, height: r.height))
		p.addRect(CGRect(x: r.minX + step, y: r.minY + step, width: r.width - 2 * step, height: r.height - 2 * step))
		p.addRect(CGRect(x: r.minX, y: r.minY + 2 * step, width: r.width, height: r.height - 4 * step))
		return p
	}
}

struct PixelBox: ViewModifier {
	var fill = Ink.paper
	func body(content: Content) -> some View {
		content.padding(3).background(ZStack { PixelRect().fill(Ink.line); PixelRect().fill(fill).padding(3) })
	}
}

/// Works out where a speech bubble goes. It's always right next to Owly: above his head,
/// below it when he's upside down, or right beside him when there's no room.
enum BubblePlacement {
	enum Side { case above, below, left, right }

	/// `size` is the visible box. Returns the box's origin and which side of him it's on.
	static func place(_ size: CGSize, owl: CGRect, screen f: CGRect, upsideDown: Bool, gap: CGFloat = 8) -> (origin: CGPoint, side: Side) {
		func inX(_ x: CGFloat) -> CGFloat { max(f.minX + 4, min(f.maxX - size.width - 4, x)) }
		func inY(_ y: CGFloat) -> CGFloat { max(f.minY + 4, min(f.maxY - size.height - 4, y)) }
		let x = inX(owl.midX - size.width / 2), over = owl.maxY + gap, under = owl.minY - gap - size.height
		if upsideDown && under >= f.minY { return (CGPoint(x: x, y: under), .below) }
		if !upsideDown && over + size.height <= f.maxY { return (CGPoint(x: x, y: over), .above) }
		let head = upsideDown ? owl.minY + owl.height * 0.25 : owl.maxY - owl.height * 0.25
		let left = owl.midX > f.midX
		return (CGPoint(x: inX(left ? owl.minX - gap - size.width : owl.maxX + gap), y: inY(head - size.height / 2)), left ? .left : .right)
	}
}

/// Draws the box, the words and a tail pointing at him. Plain AppKit, so its size is exactly what we measure.
private final class BubbleView: NSView {
	static let margin: CGFloat = 8           // room for the tail on every side
	var words = NSAttributedString(string: "")
	var side = BubblePlacement.Side.above
	var tail: CGFloat = 0                    // where along the edge the tail sits

	override func draw(_ dirtyRect: NSRect) {
		let box = bounds.insetBy(dx: Self.margin, dy: Self.margin)
		let line = NSColor(srgbRed: 0.23, green: 0.14, blue: 0.13, alpha: 1), paper = NSColor(srgbRed: 1, green: 0.97, blue: 0.9, alpha: 1)
		line.setFill()
		steps(box)
		switch side {
		case .above: bar(tail - 5, box.minY - 3, 10, 3); bar(tail - 2, box.minY - 6, 4, 3)
		case .below: bar(tail - 5, box.maxY, 10, 3); bar(tail - 2, box.maxY + 3, 4, 3)
		case .left: bar(box.maxX, tail - 5, 3, 10); bar(box.maxX + 3, tail - 2, 3, 4)
		case .right: bar(box.minX - 3, tail - 5, 3, 10); bar(box.minX - 6, tail - 2, 3, 4)
		}
		paper.setFill()
		steps(box.insetBy(dx: 3, dy: 3))
		words.draw(with: box.insetBy(dx: BubblePanel.padX, dy: BubblePanel.padY), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
	}
	private func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { NSBezierPath(rect: CGRect(x: x, y: y, width: w, height: h)).fill() }
	private func steps(_ r: CGRect, _ s: CGFloat = 3) {
		bar(r.minX + 2 * s, r.minY, r.width - 4 * s, r.height)
		bar(r.minX + s, r.minY + s, r.width - 2 * s, r.height - 2 * s)
		bar(r.minX, r.minY + 2 * s, r.width, r.height - 4 * s)
	}
}

@MainActor final class BubblePanel {
	static let padX: CGFloat = 15, padY: CGFloat = 10
	private let panel = GhostPanel(size: CGSize(width: 10, height: 10))
	private let view = BubbleView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
	private var until = Date.distantPast
	private var box = CGSize.zero

	init() {
		panel.ignoresMouseEvents = true
		panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)     // in front of the cage
		panel.contentView = view
	}

	func show(_ text: String, for seconds: Double, at owl: CGRect, upsideDown: Bool) {
		let style = NSMutableParagraphStyle()
		style.alignment = .center
		view.words = NSAttributedString(string: text, attributes: [
			.font: NSFont.systemFont(ofSize: 13, weight: .medium), .paragraphStyle: style,
			.foregroundColor: NSColor(srgbRed: 0.23, green: 0.14, blue: 0.13, alpha: 1)])
		let r = view.words.boundingRect(with: CGSize(width: 210, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
		box = CGSize(width: r.width.rounded(.up) + 1 + Self.padX * 2, height: r.height.rounded(.up) + Self.padY * 2)
		until = Date().addingTimeInterval(seconds)
		move(to: owl, upsideDown)            // in place before it's ever visible
		panel.orderFrontRegardless()
	}

	func hide() { panel.orderOut(nil) }

	func follow(_ owl: CGRect, upsideDown: Bool) {
		guard panel.isVisible else { return }
		if Date() > until { hide() } else { move(to: owl, upsideDown) }
	}

	private func move(to owl: CGRect, _ upsideDown: Bool) {
		func distance(_ r: CGRect) -> CGFloat { hypot(max(r.minX - owl.midX, 0, owl.midX - r.maxX), max(r.minY - owl.midY, 0, owl.midY - r.maxY)) }
		guard let f = NSScreen.screens.min(by: { distance($0.frame) < distance($1.frame) })?.visibleFrame else { return }
		let (o, side) = BubblePlacement.place(box, owl: owl, screen: f, upsideDown: upsideDown)
		let m = BubbleView.margin
		// The box may be pushed in from the screen edge, but the tail still points at him.
		let tail = side == .above || side == .below ? m + max(12, min(box.width - 12, owl.midX - o.x)) : m + max(12, min(box.height - 12, owl.midY - o.y))
		view.side = side
		view.tail = tail.rounded()
		view.needsDisplay = true
		panel.setFrame(CGRect(x: (o.x - m).rounded(), y: (o.y - m).rounded(), width: box.width + 2 * m, height: box.height + 2 * m), display: true)
	}
}
