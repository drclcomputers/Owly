// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import Foundation

public struct ScreenInfo: Sendable, Equatable {
	public var frame: CGRect, visible: CGRect
	public init(frame: CGRect, visible: CGRect) { self.frame = frame; self.visible = visible }
}

public struct WindowInfo: Sendable, Equatable {
	public var id: Int, frame: CGRect
	public init(id: Int, frame: CGRect) { self.id = id; self.frame = frame }
}

public struct Ledge: Sendable, Equatable {
	public enum Kind: Sendable { case floor, dock, window, menuBar }
	public var id: Int, kind: Kind, y: CGFloat, x0: CGFloat, x1: CGFloat
	public var width: CGFloat { x1 - x0 }
	public var mid: CGFloat { (x0 + x1) / 2 }
}

public struct Wall: Sendable, Equatable {
	public var id: Int, x: CGFloat, y0: CGFloat, y1: CGFloat
	public var onLeft: Bool
}

public struct World: Sendable, Equatable {
	public static let dockID = -1
	public var screens: [CGRect] = []
	public var ledges: [Ledge] = []
	public var walls: [Wall] = []
	public var hooks: [Ledge] = []
	public var frames: [Int: CGRect] = [:]
	public init() {}

	public init(windows: [WindowInfo], screens infos: [ScreenInfo], dock: CGRect?, owl: CGSize) {
		screens = infos.map(\.frame)
		for (i, s) in infos.enumerated() {
			if s.frame.maxY - s.visible.maxY > 10 {
				hooks.append(Ledge(id: -200 - i, kind: .menuBar, y: s.visible.maxY, x0: s.frame.minX, x1: s.frame.maxX))
			}
			
			let gap = dock.map { $0.width > 40 && $0.width >= $0.height && s.frame.contains(CGPoint(x: $0.midX, y: $0.midY)) ? [($0.minX, $0.maxX)] : [] } ?? []
			for (a, b) in World.subtract(gap, from: (s.frame.minX, s.frame.maxX)) {
				ledges.append(Ledge(id: -100 - i, kind: .floor, y: s.frame.minY, x0: a, x1: b))
			}
		}
		if let d = dock, d.width > 40 {
			frames[World.dockID] = d
			ledges.append(Ledge(id: World.dockID, kind: .dock, y: d.maxY, x0: d.minX, x1: d.maxX))
			
			let middle = infos.first { $0.frame.contains(CGPoint(x: d.midX, y: d.midY)) }?.frame.midX ?? d.midX
			let bottom = d.width >= d.height
			if bottom || d.midX > middle { walls.append(Wall(id: World.dockID, x: d.minX, y0: d.minY, y1: d.maxY, onLeft: true)) }
			if bottom || d.midX < middle { walls.append(Wall(id: World.dockID, x: d.maxX, y0: d.minY, y1: d.maxY, onLeft: false)) }
		}
		for (i, w) in windows.enumerated() {
			frames[w.id] = w.frame
			guard let screen = infos.first(where: { $0.frame.contains(CGPoint(x: w.frame.midX, y: w.frame.maxY - 1)) })
			else { continue }
			let front = windows[..<i].map(\.frame)

			let over = front.filter { $0.minY <= w.frame.maxY - 2 && $0.maxY > w.frame.maxY + 2 }.map { ($0.minX, $0.maxX) }
			for (a, b) in World.subtract(over, from: (max(w.frame.minX, screen.frame.minX), min(w.frame.maxX, screen.frame.maxX))) where b - a >= owl.width {
				hooks.append(Ledge(id: w.id, kind: .window, y: w.frame.maxY, x0: a, x1: b))
			}

			if w.frame.maxY + owl.height <= screen.frame.maxY {
				let covers = front.filter { $0.minY <= w.frame.maxY && $0.maxY > w.frame.maxY + 2 }.map { ($0.minX, $0.maxX) }
				let lo = max(w.frame.minX, screen.frame.minX), hi = min(w.frame.maxX, screen.frame.maxX)
				for (a, b) in World.subtract(covers, from: (lo, hi)) where b - a >= owl.width {
					ledges.append(Ledge(id: w.id, kind: .window, y: w.frame.maxY, x0: a, x1: b))
				}
				for (x, left) in [(w.frame.minX, true), (w.frame.maxX, false)] {
					let probe = left ? x - owl.width / 2 : x + owl.width / 2
					guard screen.frame.minX + owl.width / 2 < probe, probe < screen.frame.maxX - owl.width / 2 else { continue }
					let covers = front.filter { $0.minX < x + 1 && $0.maxX > x - 1 }.map { ($0.minY, $0.maxY) }

					let bottom = max(w.frame.minY, screen.frame.minY)
					if let run = World.subtract(covers, from: (bottom, w.frame.maxY)).last, run.1 == w.frame.maxY, run.1 - run.0 > owl.height {
						walls.append(Wall(id: w.id, x: x, y0: run.0, y1: run.1, onLeft: left))
					}
				}
			}
		}
	}

	static func subtract(_ holes: [(CGFloat, CGFloat)], from span: (CGFloat, CGFloat)) -> [(CGFloat, CGFloat)] {
		var out: [(CGFloat, CGFloat)] = [], x = span.0
		for h in holes.sorted(by: { $0.0 < $1.0 }) {
			if h.0 > x { out.append((x, min(h.0, span.1))) }
			x = max(x, h.1)
			if x >= span.1 { return out.filter { $0.1 > $0.0 } }
		}
		out.append((x, span.1))
		return out.filter { $0.1 > $0.0 }
	}

	public func screen(near p: CGPoint) -> CGRect {
		func d(_ r: CGRect) -> CGFloat {
			hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
		}
		return screens.min { d($0) < d($1) } ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
	}
}
