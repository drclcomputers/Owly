// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
	private let prefs = Prefs.shared
	private let tools = MacTools()
	private lazy var owl = OwlController()
	private lazy var chat = ChatModel(assistant: Assistant(tools: tools))
	private lazy var chatPanel = ChatPanel()
	private var statusItem: NSStatusItem?
	private var settingsWindow: NSWindow?
	private var hotKey: EventHotKeyRef?
	private var timers: [Timer] = []

	func applicationDidFinishLaunching(_ notification: Notification) {
		NSApp.mainMenu = editMenu()
		let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
		if let cg = OwlArt.menuGlyph.cgImage(.barn) {
			let image = NSImage(cgImage: cg, size: NSSize(width: 16, height: 14))
			image.isTemplate = true
			image.accessibilityDescription = "Owly"
			item.button?.image = image
		}
		let menu = NSMenu()
		menu.delegate = self
		item.menu = menu
		statusItem = item

		owl.onMenu = { [weak self] event, view in
			guard let self else { return }
			let m = NSMenu()
			self.fill(m)
			NSMenu.popUpContextMenu(m, with: event, for: view)
		}
		owl.onChat = { [weak self] in self?.openChat() }
		owl.onDrop = { [weak self] urls in
			self?.openChat()
			self?.chat.attach(urls)
		}
		chat.onFiles = { [weak self] any in self?.owl.engine.hold(any ? .file : nil) }
		chat.onPicked = { [weak self] in self?.openChat() }
		chatPanel.contentView = NSHostingView(rootView: ChatView(model: chat, close: { [weak self] in self?.closeChat() }, settings: { [weak self] in self?.openSettings() }))
		chatPanel.onEscape = { [weak self] in self?.closeChat() }
		chat.onWorking = { [weak self] on in
			guard let self else { return }
			self.owl.engine.thinking = on
			if !on { self.owl.engine.hold(nil) }
		}
		chat.onReply = { [weak self] text in
			guard let self else { return }
			self.owl.sounds.play(.hoot, volume: 0.35)
			guard !self.chatPanel.isVisible else { return }
			self.owl.say(text.count > 160 ? "Done! Open the chat to read it." : text, for: 8)
		}
		tools.trick = { [weak self] t in
			guard let self else { return false }
			self.owl.engine.listening = false
			return self.owl.engine.perform(t)
		}
		prefs.onDockTrim = { [weak self] in self?.owl.dockAdjusted() }
		tools.remind = { [weak self] date, message in
			let t = Timer(fire: date, interval: 0, repeats: false) { _ in
				MainActor.assumeIsolated {
					guard let self else { return }
					if !self.owl.isVisible { self.owl.show() }
					if self.prefs.sounds { NSSound(named: "Glass")?.play() }
					self.owl.engine.perform(.flap)
					self.owl.say("⏰ " + message, for: 20)
					self.timers.removeAll { !$0.isValid }
				}
			}
			RunLoop.main.add(t, forMode: .common)
			self?.timers.append(t)
		}
		registerHotKey()
		owl.show()
		DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
			self?.owl.say("Hoo! I'm Owly. Right-click me, or press ⌃⌥O to chat.", for: 6)
		}
	}

	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { owl.show(); return false }

	// MARK: Menus

	func menuNeedsUpdate(_ menu: NSMenu) { menu.removeAllItems(); fill(menu) }

	private func fill(_ m: NSMenu) {
		m.addItem(MenuAction("Chat with Owly…", detail: "⌃⌥O") { [weak self] in self?.openChat() })
		m.addItem(MenuAction("Come here") { [weak self] in
			guard let self else { return }
			if !self.owl.isVisible { self.owl.show() }
			self.owl.engine.come(to: NSEvent.mouseLocation)
		})
		m.addItem(.separator())
		let tricks = NSMenu()
		for t in Trick.allCases { tricks.addItem(MenuAction(t.title) { [weak self] in self?.closeChat(); self?.owl.engine.perform(t) }) }
		add(tricks, "Do a trick", to: m)
		let modes = NSMenu()
		for x in Mode.allCases { modes.addItem(MenuAction(x.rawValue, on: owl.engine.mode == x) { [weak self] in self?.owl.engine.mode = x }) }
		add(modes, "Behaviour", to: m)
		let e = owl.engine
		if e.isCaged {
			m.addItem(MenuAction("Let him out") { e.letOut() })
		} else {
			m.addItem(MenuAction("Put him in the cage") { [weak self] in
				guard let self else { return }
				if !self.owl.isVisible { self.owl.show() }
				e.lockUp()
			})
		}
		if e.cage == nil { m.addItem(MenuAction("Get out an empty cage") { e.fetchCage() }) }
		else { m.addItem(MenuAction("Put the cage away") { e.putCageAway() }) }
		m.addItem(.separator())
		let colours = NSMenu()
		for t in OwlTheme.allCases {
			let item = MenuAction(t.rawValue, on: prefs.theme == t) { [weak self] in self?.prefs.theme = t; self?.owl.appearanceChanged() }
			item.image = portrait(t)
			colours.addItem(item)
		}
		add(colours, "Feathers", to: m)
		let sizes = NSMenu()
		for (s, n) in [(2, "Small"), (3, "Medium"), (4, "Large")] { sizes.addItem(MenuAction(n, on: prefs.scale == s) { [weak self] in self?.prefs.scale = s; self?.owl.appearanceChanged() }) }
		add(sizes, "Size", to: m)
		m.addItem(MenuAction("Sounds", on: prefs.sounds) { [weak self] in
			guard let self else { return }
			self.prefs.sounds.toggle()
			if self.prefs.sounds { self.owl.sounds.play(.hoot) } else { self.owl.sounds.stop() }
		})
		m.addItem(MenuAction("Settings…") { [weak self] in self?.openSettings() })
		m.addItem(.separator())
		m.addItem(MenuAction(owl.isVisible ? "Hide Owly" : "Show Owly") { [weak self] in
			guard let self else { return }
			if self.owl.isVisible { self.closeChat(); self.owl.hide() } else { self.owl.show() }
		})
		m.addItem(MenuAction("Quit Owly") { [weak self] in
			guard let self else { NSApp.terminate(nil); return }
			self.closeChat()
			self.settingsWindow?.close()
			self.owl.hide { NSApp.terminate(nil) }
		})
	}

	private var portraits: [OwlTheme: NSImage] = [:]
	private func portrait(_ t: OwlTheme) -> NSImage? {
		if let p = portraits[t] { return p }
		guard let cg = OwlArt.render(Pose()).cgImage(t) else { return nil }
		let p = NSImage(cgImage: cg, size: NSSize(width: 36, height: 30))
		portraits[t] = p
		return p
	}

	private func add(_ sub: NSMenu, _ title: String, to m: NSMenu) {
		let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
		i.submenu = sub
		m.addItem(i)
	}

	private func editMenu() -> NSMenu {
		let edit = NSMenu(title: "Edit")
		edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
		edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
		edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
		edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
		edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
		edit.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
		let main = NSMenu()
		main.addItem(NSMenuItem())
		add(edit, "Edit", to: main)
		return main
	}

	// MARK: Windows

	func toggleChat() { chatPanel.isVisible ? closeChat() : openChat() }

	private func openChat() {
		if !owl.isVisible { owl.show() }
		owl.engine.listening = true
		owl.bubble.hide()
		if !chatPanel.isVisible { chatPanel.place(beside: owl.chatAnchor) }
		chatPanel.makeKeyAndOrderFront(nil)
		if !chat.files.isEmpty { owl.engine.hold(.file) }
	}

	private func closeChat() {
		chatPanel.orderOut(nil)
		owl.engine.listening = false
		if chat.step == nil { chat.files = [] }
	}

	private func openSettings() {
		chatPanel.orderOut(nil)
		owl.engine.listening = false
		if settingsWindow == nil {
			let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: SettingsModel())))
			w.title = "Owly Settings"
			w.styleMask = [.titled, .closable]
			w.isReleasedWhenClosed = false
			w.center()
			settingsWindow = w
		}
		NSApp.activate(ignoringOtherApps: true)
		settingsWindow?.makeKeyAndOrderFront(nil)
	}

	// MARK: Global shortcut
	
	private func registerHotKey() {
		var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
		InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
			MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.toggleChat() }
			return noErr
		}, 1, &spec, nil, nil)
		let id = EventHotKeyID(signature: OSType(0x4F574C59), id: 1)      // "OWLY"
		RegisterEventHotKey(UInt32(kVK_ANSI_O), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
	}
}

private final class MenuAction: NSMenuItem {
	private let run: () -> Void
	init(_ title: String, detail: String? = nil, on: Bool = false, run: @escaping () -> Void) {
		self.run = run
		super.init(title: detail.map { "\(title)   \($0)" } ?? title, action: #selector(fire), keyEquivalent: "")
		target = self
		state = on ? .on : .off
	}
	required init(coder: NSCoder) { fatalError("not used") }
	@objc private func fire() { run() }
}
