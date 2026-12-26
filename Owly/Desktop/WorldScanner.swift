import AppKit
import ApplicationServices

/// Works out where windows and the Dock are. Only positions are read: no titles, no contents,
/// so macOS doesn't need to ask for Screen Recording permission.
@MainActor enum WorldScanner {
	private static let me = Int(ProcessInfo.processInfo.processIdentifier)
	private static var dockCache: (at: Date, frame: CGRect?) = (.distantPast, nil)

	/// True once the Dock has actually told us where it is.
	private(set) static var dockIsExact = false
	static func refreshDock() { dockCache.at = .distantPast }
	/// Where he currently thinks the Dock is. nil if it's hidden or on the side.
	static var dockFrame: CGRect? { dock(top: NSScreen.screens.first?.frame.maxY ?? 0) }

	static func scan(owl: CGSize) -> World {
		let screens = NSScreen.screens.map { ScreenInfo(frame: $0.frame, visible: $0.visibleFrame) }
		// The primary screen comes first and defines the flip between top-left and bottom-left coordinates.
		let top = NSScreen.screens.first?.frame.maxY ?? 0
		let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
		let windows = list.compactMap { w -> WindowInfo? in
			guard w[kCGWindowLayer as String] as? Int == 0,
				  let pid = w[kCGWindowOwnerPID as String] as? Int, pid != me,
				  let id = w[kCGWindowNumber as String] as? Int,
				  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
				  let dict = w[kCGWindowBounds as String] as? [String: Any],
				  let r = CGRect(dictionaryRepresentation: dict as CFDictionary),
				  r.width >= 150, r.height >= 100 else { return nil }
			return WindowInfo(id: id, frame: CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height))
		}
		if Date().timeIntervalSince(dockCache.at) > 2 { dockCache = (Date(), dock(top: top)) }
		return World(windows: windows, screens: screens, dock: dockCache.frame, owl: owl)
	}

	private static func dock(top: CGFloat) -> CGRect? {
		// A Dock at the bottom reserves space there; if nothing is reserved it's hidden or on the side.
		guard let s = NSScreen.screens.first(where: { $0.visibleFrame.minY - $0.frame.minY > 12 }) else { return nil }
		let height = s.visibleFrame.minY - s.frame.minY
		let exact = exactDock(top: top)
		dockIsExact = exact != nil
		if let exact, s.frame.intersects(exact) {
			return CGRect(x: exact.minX, y: s.frame.minY, width: exact.width, height: exact.maxY - s.frame.minY)
		}
		let w = min(s.frame.width * 0.97, max(120, estimatedWidth(height: height) + CGFloat(Prefs.shared.dockTrim)))
		return CGRect(x: s.frame.midX - w / 2, y: s.frame.minY, width: w, height: max(10, height - 4 + CGFloat(Prefs.shared.dockLift)))
	}

	/// Without Accessibility permission the Dock's width has to be guessed from its settings.
	private static func estimatedWidth(height: CGFloat) -> CGFloat {
		let d = UserDefaults(suiteName: "com.apple.dock")
		let apps = d?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
		let pinned = Set(apps.compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String })
		let others = d?.array(forKey: "persistent-others")?.count ?? 1
		let running = NSWorkspace.shared.runningApplications.filter {
			$0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" && !pinned.contains($0.bundleIdentifier ?? "")
		}.count
		let tiles = CGFloat(apps.count + others + running + 2)     // plus Finder and Trash
		return tiles * max(24, height - 14) + 40
	}

	/// With Accessibility permission the Dock tells us exactly.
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

/// A see-through outline over the Dock, shown while its size is being adjusted in Settings.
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

	/// Shows the current guess, then disappears a few seconds after the last change.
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
