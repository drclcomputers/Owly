// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import ApplicationServices

@MainActor enum WorldScanner {
	private static let me = Int(ProcessInfo.processInfo.processIdentifier)
	private static var dockCache: (at: Date, frame: CGRect?) = (.distantPast, nil)

	private(set) static var dockIsExact = false
	static func refreshDock() { dockCache.at = .distantPast }
	
	static var dockFrame: CGRect? { dock(top: NSScreen.screens.first?.frame.maxY ?? 0) }

	static func scan(owl: CGSize) -> World {
		let top = NSScreen.screens.first?.frame.maxY ?? 0
		return build(windows(top: top, me: me), owl: owl, dockMayRefresh: true)
	}

	static func scanInBackground(owl: CGSize, dockMayRefresh: Bool) async -> World {
		let top = NSScreen.screens.first?.frame.maxY ?? 0, me = me
		let found = await Task.detached(priority: .userInitiated) { windows(top: top, me: me) }.value
		return build(found, owl: owl, dockMayRefresh: dockMayRefresh)
	}

	nonisolated private static func windows(top: CGFloat, me: Int) -> [WindowInfo] {
		let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
		return list.compactMap { w -> WindowInfo? in
			guard w[kCGWindowLayer as String] as? Int == 0,
				  let pid = w[kCGWindowOwnerPID as String] as? Int, pid != me,
				  let id = w[kCGWindowNumber as String] as? Int,
				  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
				  let dict = w[kCGWindowBounds as String] as? [String: Any],
				  let r = CGRect(dictionaryRepresentation: dict as CFDictionary),
				  r.width >= 150, r.height >= 100 else { return nil }
			return WindowInfo(id: id, frame: CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height))
		}
	}

	private static func build(_ windows: [WindowInfo], owl: CGSize, dockMayRefresh: Bool) -> World {
		let screens = NSScreen.screens.map { ScreenInfo(frame: $0.frame, visible: $0.visibleFrame) }
		let top = NSScreen.screens.first?.frame.maxY ?? 0
		if dockMayRefresh && Date().timeIntervalSince(dockCache.at) > 2 { dockCache = (Date(), dock(top: top)) }
		return World(windows: windows, screens: screens, dock: dockCache.frame, owl: owl)
	}

	private static func dock(top: CGFloat) -> CGRect? {
		for s in NSScreen.screens {
			let f = s.frame, v = s.visibleFrame
			let below = v.minY - f.minY, left = v.minX - f.minX, right = f.maxX - v.maxX
			guard max(below, left, right) > 12 else { continue }
			let atBottom = below > 12, depth = atBottom ? below : max(left, right)

			let exact = exactDock(top: top)
			dockIsExact = exact != nil
			if let exact, f.intersects(exact) {
				return atBottom ? CGRect(x: exact.minX, y: f.minY, width: exact.width, height: exact.maxY - f.minY) : exact
			}
			let thick = max(10, depth - 4 + CGFloat(Prefs.shared.dockLift))
			let long = min((atBottom ? f.width : v.height) * 0.97, max(120, estimatedLength(depth: depth) + CGFloat(Prefs.shared.dockTrim)))
			if atBottom { return CGRect(x: f.midX - long / 2, y: f.minY, width: long, height: thick) }
			return CGRect(x: left > right ? f.minX : f.maxX - thick, y: v.midY - long / 2, width: thick, height: long)
		}
		return nil
	}

	/// Without Accessibility permission the Dock's length has to be worked out from what should be in it:
	/// pinned apps, other open apps, recent apps, folders, Finder and the Trash.
	private static func estimatedLength(depth: CGFloat) -> CGFloat {
		let d = UserDefaults(suiteName: "com.apple.dock")
		func apps(_ key: String) -> Set<String> {
			Set((d?.array(forKey: key) as? [[String: Any]] ?? []).compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String })
		}
		let pinned = d?.array(forKey: "persistent-apps")?.count ?? 0
		let others = d?.array(forKey: "persistent-others")?.count ?? 1
		var extra = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
		if d?.object(forKey: "show-recents") as? Bool ?? true { extra.formUnion(apps("recent-apps")) }
		extra.subtract(apps("persistent-apps"))
		extra.remove("com.apple.finder")
		return CGFloat(pinned + others + extra.count + 2) * max(24, depth - 14) + 40
	}

	/// With Accessibility permission the Dock tells exactly
	private static func exactDock(top: CGFloat) -> CGRect? {
		guard AXIsProcessTrusted(),
			  let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
		else { return nil }
		var kids: CFTypeRef?
		guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXChildrenAttribute as CFString, &kids) == .success,
			  let list = (kids as? [AXUIElement])?.first else { return nil }
		var p: CFTypeRef?, s: CFTypeRef?
		guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &p) == .success,
			  AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &s) == .success, let p, let s else { return nil }
		var origin = CGPoint.zero, size = CGSize.zero
		guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size), size.width > 40 else { return nil }
		return CGRect(x: origin.x, y: top - origin.y - size.height, width: size.width, height: size.height)
	}
}

/// A see-through outline over the Dock
@MainActor final class DockGuide {
	private final class Outline: NSView {
		override func draw(_ dirtyRect: NSRect) {
			let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 16, yRadius: 16)
			NSColor.systemOrange.withAlphaComponent(0.3).setFill()
			p.fill()
			NSColor.systemOrange.setStroke()
			p.lineWidth = 3
			p.stroke()
		}
	}
	private let panel = GhostPanel(size: CGSize(width: 10, height: 10))
	private var hideTask: Task<Void, Never>?

	init() {
		panel.ignoresMouseEvents = true
		panel.contentView = Outline(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
	}

	func show() {
		guard let f = WorldScanner.dockFrame else { panel.orderOut(nil); return }
		panel.setFrame(f, display: true)
		panel.contentView?.needsDisplay = true
		panel.orderFrontRegardless()
		hideTask?.cancel()
		hideTask = Task { [weak self] in
			try? await Task.sleep(nanoseconds: 4_000_000_000)
			if !Task.isCancelled { self?.panel.orderOut(nil) }
		}
	}
}
