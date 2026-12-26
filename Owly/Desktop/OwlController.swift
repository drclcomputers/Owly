// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import QuartzCore
import UniformTypeIdentifiers

@MainActor final class OwlController {
	let engine: OwlEngine
	var onMenu: (NSEvent, NSView) -> Void = { _, _ in }
	var onChat: () -> Void = {}
	var onDrop: ([URL]) -> Void = { _ in }

	private let prefs = Prefs.shared
	private let panel: GhostPanel
	private let view: OwlView
	private let clock = FrameClock()
	private let sparks = SparkPanel()
	private lazy var cagePanel = CagePanel(owner: self)
	let sounds = SoundPlayer()
	private var snores = 0
	private var pressedCage = false
	let bubble = BubblePanel()

	private var images: [Pose: CGImage] = [:]
	private var bitmap = Bitmap(width: OwlArt.width, height: OwlArt.height)
	private var shown: Pose?
	private var last: TimeInterval = 0
	private var scanAt = 0.0
	private var scanning = false
	private var press: CGPoint?
	private var grabbed = false
	private var stroke: (x: CGFloat, dir: CGFloat, turns: Int, since: TimeInterval) = (0, 0, 0, 0)
	private var chatterAt = 25.0
	private var saidLately: [String] = []
	#if DEBUG
	private var heard = "", lastCause = ""
	#endif
	private var talkUntil = 0.0

	private var scale: CGFloat { CGFloat(prefs.scale) }
	private var bodySize: CGSize { CGSize(width: CGFloat(OwlArt.bodyWidth) * scale, height: CGFloat(OwlArt.bodyHeight) * scale) }
	private var below: CGFloat { 14 * scale }
	private var windowSize: CGSize { CGSize(width: 64 * scale, height: 62 * scale) }

	init() {
		let s = CGFloat(Prefs.shared.scale)
		let size = CGSize(width: 64 * s, height: 62 * s)
		engine = OwlEngine(size: CGSize(width: CGFloat(OwlArt.bodyWidth) * s, height: CGFloat(OwlArt.bodyHeight) * s))
		panel = GhostPanel(size: size)
		view = OwlView(frame: CGRect(origin: .zero, size: size))
		view.owner = self
		view.registerForDraggedTypes([.fileURL])
		view.picture.anchorPoint = CGPoint(x: 0.5, y: CGFloat(OwlArt.bodyHeight) / 2 / CGFloat(OwlArt.height))
		panel.contentView = view
		panel.ignoresMouseEvents = true
		clock.onFrame = { [weak self] t in self?.update(t) }
	}

	var isVisible: Bool { panel.isVisible && !departing }
	private var departing = false
	private var whenGone: () -> Void = {}

	func show() {
		guard !isVisible else { return }
		let turningBack = departing
		departing = false; whenGone = {}
		engine.world = WorldScanner.scan(owl: bodySize)
		let s = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
		engine.arrive(near: CGPoint(x: s.midX, y: s.midY))
		if turningBack { return }
		last = 0
		draw()
		panel.orderFrontRegardless()
		clock.start(on: NSScreen.main)
	}

	func hide(then: @escaping () -> Void = {}) {
		guard panel.isVisible else { then(); return }
		whenGone = then
		guard !departing else { return }
		quip(Lines.leaving, chance: 0.8)
		departing = true
		engine.leave()
		DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
			guard let self, self.departing else { return }
			self.finishHiding()
		}
	}

	private func finishHiding() {
		departing = false
		clock.stop(); panel.orderOut(nil); sparks.hide(); bubble.hide(); cagePanel.hide(); sounds.stop()
		let then = whenGone
		whenGone = {}
		then()
	}

	var chatAnchor: CGRect {
		guard !engine.isCaged, let d = engine.destination else { return anchor }
		return CGRect(x: d.x - bodySize.width / 2, y: d.y, width: bodySize.width, height: bodySize.height)
	}

	func appearanceChanged() {
		images = [:]; shown = nil
		engine.size = bodySize
		panel.setContentSize(windowSize)
	}

	func say(_ text: String, for seconds: Double = 4) {
		guard panel.isVisible else { return }
		bubble.show(text, for: seconds, at: anchor, upsideDown: isUpsideDown)
		talkUntil = last + min(1.8, Double(text.count) * 0.05)
	}

	var anchor: CGRect {
		if engine.isCaged, let c = engine.cage { return c.rect }
		return CGRect(x: engine.pos.x - bodySize.width / 2, y: engine.pos.y, width: bodySize.width, height: bodySize.height)
	}

	private let dockGuide = DockGuide()

	func dockAdjusted() {
		WorldScanner.refreshDock()
		dockGuide.show()
	}

	private var isUpsideDown: Bool { if case .hanging = engine.state { true } else { false } }

	// MARK: Every frame

	private func update(_ now: TimeInterval) {
		#if DEBUG
		let cause = lastCause, rate = clock.rate, report = clock.takeReport()
		let gap = last == 0 ? 0 : now - last, expected = 1 / Double(rate), start = CACurrentMediaTime()
		frame(now)
		let own = CACurrentMediaTime() - start
		if gap > expected * 2.5 || own > expected {
			print(String(format: "Owly: %.0f ms between frames (expected %.0f). Own work %.1f ms, app waiting for %.0f ms, backup used %d times, while %@%@",
						 gap * 1000, expected * 1000, own * 1000, report.idle * 1000, report.rescues, String("\(engine.state)".prefix(24)), cause.isEmpty ? "" : ", right after " + cause))
		}
		lastCause = heard + (rate == clock.rate ? "" : " [rate \(rate) to \(clock.rate)]")
		#else
		frame(now)
		#endif
	}

	private func frame(_ now: TimeInterval) {
		let dt = last == 0 ? 0 : now - last
		last = now
		if now >= scanAt && !scanning {
			scanning = true
			scanAt = now + 0.1
			clock.follow(panel.screen)
			let size = bodySize
			Task { [weak self] in
				let world = await WorldScanner.scanInBackground(owl: size)
				self?.scanning = false
				self?.engine.world = world
			}
		}
		let mouse = NSEvent.mouseLocation
		engine.cursor = mouse
		engine.talking = now < talkUntil
		engine.tick(min(dt, 0.1))
		handleEvents()
		draw()
		if departing {
			if engine.isAway { finishHiding(); return }
			if !engine.isLeaving, press == nil, engine.state != .tumbling { engine.leave() }
		}

		let overOwl = !engine.isCaged && hit(mouse)
		let overCage = !overOwl && engine.cage.map { cagePanel.contains(mouse, $0) } ?? false
		let over = overOwl || (engine.isCaged && overCage)
		panel.ignoresMouseEvents = !(overOwl || (press != nil && !pressedCage))
		if engine.cage != nil { cagePanel.panel.ignoresMouseEvents = !(overCage || (press != nil && pressedCage)) }
		if over && press == nil && NSEvent.pressedMouseButtons == 0 { feelStroke(mouse.x, now) } else { stroke.turns = 0 }

		bubble.follow(anchor, upsideDown: isUpsideDown)
		sparks.tidy()
		chatter(now)
		if let fastest = panel.screen?.maximumFramesPerSecond { clock.setRate(max(60, fastest)) }
		if let c = engine.cage { cagePanel.draw(c, occupied: engine.isCaged) } else { cagePanel.hide() }
	}

	private func draw() {
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		defer { CATransaction.commit() }
		let pose = engine.pose
		if pose != shown {
			shown = pose
			bitmap = OwlArt.render(pose)
			if images.count > 400 { images = [:] }
			let image = images[pose] ?? bitmap.cgImage(prefs.theme)
			images[pose] = image
			view.picture.contents = image
		}
		let st = engine.stretch
		view.picture.bounds = CGRect(x: 0, y: 0, width: CGFloat(OwlArt.width) * scale * (2 - st), height: CGFloat(OwlArt.height) * scale * st)
		view.picture.position = CGPoint(x: windowSize.width / 2, y: below + bodySize.height / 2 * st)
		view.picture.transform = CATransform3DMakeRotation(engine.rotation, 0, 0, 1)

		let k = panel.backingScaleFactor
		panel.setFrameOrigin(CGPoint(x: ((engine.pos.x - windowSize.width / 2) * k).rounded() / k, y: ((engine.pos.y + engine.hop - below) * k).rounded() / k))
	}

	private func hit(_ point: CGPoint) -> Bool {
		let p = unrotate(point, about: CGPoint(x: engine.pos.x, y: engine.pos.y + engine.hop + bodySize.height / 2), by: engine.rotation)
		let x = Int(((p.x - engine.pos.x) / scale + CGFloat(OwlArt.width) / 2).rounded(.down))
		let y = OwlArt.height - 1 - Int(((p.y - engine.pos.y - engine.hop) / scale).rounded(.down))
		for dy in -1...1 { for dx in -1...1 where bitmap.isOpaque(x + dx, y + dy) { return true } }
		return false
	}

	private func handleEvents() {
		let events = engine.events
		#if DEBUG
		heard = events.map { String("\($0)".prefix(20)) }.joined(separator: ", ")
		#endif
		engine.events.removeAll()
		let c = CGPoint(x: engine.pos.x, y: engine.pos.y + bodySize.height / 2), head = CGPoint(x: c.x, y: engine.pos.y + bodySize.height)
		func spark(_ s: Spark, _ n: Int, _ p: CGPoint) { sparks.emit(s, count: n, at: p, theme: prefs.theme, scale: max(2, scale - 1)) }
		for e in events {
			switch e {
			case .feathers(let n): spark(.feather, n, c)
			case .hearts: spark(.heart, 3, head)
			case .note: spark(.note, 1, head); sounds.play(.note(.random(in: 0..<6)), volume: 0.35)
			case .zzz:
				spark(.zed, 1, head)
				snores += 1
				if snores % 3 == 1 { sounds.play(.snore, volume: 0.25) }
			case .stars: spark(.star, 2, head)
			case .dust:
				spark(.puff, 4, engine.pos)
				if engine.state == .flying { sounds.play(.flap, volume: 0.35) }
			case .caged: sounds.play(.clang); quip(Lines.caged, chance: 0.9)
			case .freed: sounds.play(.creak); quip(Lines.freed, chance: 0.9)
			case .rattled: sounds.play(.rattle)
			case .refused: sounds.play(.rattle); quip(Lines.refused, chance: 1)
			case .hung: sounds.play(.pop, volume: 0.35); quip(Lines.hung, chance: 0.4)
			case .punched(let n):
				sounds.play(.ouch)
				quip(n >= 5 ? Lines.furious : n >= 3 ? Lines.angry : Lines.ouch, chance: n < 3 ? 0.6 : 1)
			case .petted: sounds.play(.coo); quip(Lines.petted, chance: 0.5)
			case .grabbed: sounds.play(.squeak, volume: 0.35); quip(Lines.grabbed, chance: 0.4)
			case .landedHard: sounds.play(.thud)
			case .delivered(let i): sounds.play(.tada); quip([Lines.gifts[i] ?? "For you!"], chance: 1)
			case .wokeUp: sounds.play(.hoot, volume: 0.35); quip(Lines.woke, chance: 0.5)
			}
		}
	}

	private func quip(_ lines: [String], chance: Double) {
		guard prefs.chatty, !engine.listening, Double.random(in: 0...1) < chance else { return }
		let fresh = lines.filter { !saidLately.contains($0) }
		guard let l = (fresh.isEmpty ? lines : fresh).randomElement() else { return }
		saidLately = (saidLately + [l]).suffix(60)
		say(l, for: max(2.6, 1.6 + Double(l.count) * 0.055))
	}

	private func chatter(_ now: TimeInterval) {
		if chatterAt < now - 1000 { chatterAt = now + 30 }
		guard now > chatterAt else { return }
		guard engine.isCalm, !engine.isAsleep, !engine.listening else { chatterAt = now + 5; return }
		chatterAt = now + .random(in: 120...300)
		quip(Bool.random() ? Lines.questions : Lines.idle + Lines.timely(Date()), chance: 1)
	}

	private func feelStroke(_ x: CGFloat, _ now: TimeInterval) {
		let d = x - stroke.x
		guard abs(d) > 5 else { return }
		let dir: CGFloat = d > 0 ? 1 : -1
		if now - stroke.since > 1.5 { stroke.turns = 0; stroke.since = now }
		if dir != stroke.dir { stroke.turns += 1 }
		stroke.x = x; stroke.dir = dir
		if stroke.turns >= 4 { stroke.turns = 0; engine.pet() }
	}

	// MARK: Mouse
	
	func mouseDown(_ event: NSEvent, in view: NSView, cage: Bool) {
		if event.modifierFlags.contains(.control) { onMenu(event, view); return }
		press = NSEvent.mouseLocation; grabbed = false; pressedCage = cage
	}
	func accept(_ drop: NSDraggingInfo) -> Bool {
		let found = drop.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
		if !found.isEmpty { onDrop(found) }
		return !found.isEmpty
	}
	func mouseDragged() {
		guard let from = press else { return }
		let p = NSEvent.mouseLocation
		if !grabbed && hypot(p.x - from.x, p.y - from.y) > 5 {
			grabbed = true
			if pressedCage { engine.grabCage(at: from); sounds.play(.rattle, volume: 0.3) } else { engine.grab(at: from) }
		}
		if grabbed { if pressedCage { engine.dragCage(to: p) } else { engine.drag(to: p) } }
	}
	func mouseUp(option: Bool, clicks: Int) {
		defer { press = nil; grabbed = false }
		guard let p = press else { return }
		if grabbed { if pressedCage { engine.releaseCage() } else { engine.release() } }
		else if option { onChat() }
		else if pressedCage && engine.isCaged && clicks == 2 { engine.letOut() }
		else if pressedCage { engine.rattleCage(from: p) }
		else { engine.punch(from: p) }
	}
}

final class OwlView: NSView {
	weak var owner: OwlController?
	var isCage = false
	let picture = CALayer()

	override init(frame: NSRect) {
		super.init(frame: frame)
		layer = CALayer()
		wantsLayer = true
		picture.magnificationFilter = .nearest
		layer?.addSublayer(picture)
	}
	required init?(coder: NSCoder) { fatalError("not used") }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
	override func mouseDown(with event: NSEvent) { owner?.mouseDown(event, in: self, cage: isCage) }
	override func mouseDragged(with event: NSEvent) { owner?.mouseDragged() }
	override func mouseUp(with event: NSEvent) { owner?.mouseUp(option: event.modifierFlags.contains(.option), clicks: event.clickCount) }
	override func rightMouseDown(with event: NSEvent) { owner?.onMenu(event, self) }

	override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
	override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { owner?.accept(sender) ?? false }
}

enum Lines {
	static let ouch = ["Hoo!", "Ow!", "Hey!", "My feathers!", "Rude.", "What was that for?", "I felt that.", "Was it something I said?", "Watch the beak!"]
	static let angry = ["Okay, that's enough!", "I have talons, you know.", "Who hurt you?", "I'm telling the penguin.", "I'm writing this down.", "Do you do this to the Finder?", "Everything is spinning."]
	static let furious = ["HOOT!!", "I'm unionising.", "Is this helping? Do you feel better?", "I know where your files are.", "Fine. No more sticks for you.", "Clippy never had to put up with this."]
	static let petted = ["Hoo hoo ♥", "Little to the left…", "Best human.", "*happy hoot*", "You may continue.", "Right behind the ear tufts, yes.", "Don't tell the other owls.", "I'd purr, but I'm not built for it."]
	static let grabbed = ["Whoa!", "Put me down!", "Wheee!", "I can fly myself, thanks.", "Where are we going?", "Careful, I'm vintage.", "Is this a kidnapping?", "Higher!"]
	static let woke = ["I wasn't asleep!", "Hoo's there?", "Five more minutes…", "I was resting my eyes.", "What year is it?", "I dreamt I was a spreadsheet."]
	static let caged = ["I know my rights.", "Is this about the sticks?", "One star. Drafty.", "Fine. But I want a mirror.", "What did I do?", "I'd like to call my lawyer.", "It's brass? Fancy."]
	static let freed = ["Freedom!", "I was about to escape anyway.", "I'm keeping the key.", "The air smells different out here.", "We never speak of this again."]
	static let refused = ["Bit cramped in here for that.", "Open the door first?", "With these bars?", "I'd love to. Look around, though."]
	static let hung = ["All the blood's going to my beak.", "Bats do this for fun?", "You're upside down.", "Wheee!", "Is this good for my back?", "Everything looks better this way.", "I can see your crumbs from here."]
	static let leaving = ["Bye!", "I'll be around.", "Don't touch my sticks.", "Off to see a parliament about a thing.", "Call me if you need me.", "Hoo-dbye!"]
	static let gifts: [Item: String] = [.letter: "You've got mail! (It's blank.)", .twig: "I found a stick!", .leaf: "This leaf is for you.", .mouse: "I brought a spare mouse."]

	static let questions = [
		// Looking after you
		"Have you had some water?", "When did you last stand up?", "How's your posture right now?", "Have you eaten something today?",
		"Is it time for a stretch?", "When did you last look out of a window?", "Are your shoulders up by your ears again?", "Could you use a five-minute break?",
		// Work
		"What are you working on?", "What's the one thing you want done today?", "Is that tab still useful?", "How many tabs are open? Be honest.",
		"Did you save that?", "When was your last backup?", "Is your Desktop tidy? I live here, you know.", "Want me to set a timer?",
		"Need a second pair of eyes? Mine are huge.", "Are you procrastinating? I won't tell.", "Is it done, or is it \u{201C}done\u{201D}?", "Should that meeting have been an email?",
		// Getting to know you
		"How are you doing? Really.", "What made you smile today?", "What are you listening to?", "Tea or coffee?", "Learned anything new today?",
		"What would you do with a free afternoon?", "Early bird or night owl? I have a favourite.", "Is there someone you've been meaning to call?",
		// Owl matters
		"Do you think the Dock likes me?", "Does this wallpaper make my beak look big?", "If I fall off a window, does it make a sound?", "Would you still like me without the sticks?",
		"Have you seen a mouse? Not that kind.", "Who's a good owl?", "What does the Escape key escape from?", "Where do closed windows go?", "Do you think Clippy is happy?",
	]

	static let idle = [
		// What he can do
		"Right-click me if you need something.", "Drop a file on me, I'll carry it.", "Press ⌃⌥O to chat.", "Hold my head against a window's top edge and let go.",
		"I come in other colours. Right-click me, then Feathers.", "Ask me to find a file. I'm good at finding things.", "Type @ in the chat to hand me a file.", "Stroke me with the cursor. No reason.",
		"I can set timers. Tea has never been safer.",
		// Looking after you
		"Blink. You've been staring.", "Save your work. Trust me.", "Unclench your jaw.", "Take a slow breath. I'll wait.", "Look at something far away for a bit. Owl's advice.", "Small steps still count.",
		"You're doing better than you think.", "It's okay to stop for today.",
		// Owl facts
		"I can turn my head all the way round. Nearly.", "Real owls can't move their eyes. I got an upgrade.", "A group of owls is called a parliament. We get more done.", "Owls fly almost silently. I'm still practising.",
		"Some owls live underground. Imagine the rent.",
		// Life on the desktop
		"It looks like you're working. Bold.", "Nice window. Good grip.", "The view from up here is great.", "This is my favourite window. Don't close it.", "I counted your icons. I lost count.",
		"I'm not lazy, I'm on standby.", "Quiet today. Suspiciously quiet.", "I once fell off a spreadsheet. Row 400.", "Somewhere, a printer is lying to someone.", "I'd help, but I have wings, not hands.",
		"The cursor and I are not on speaking terms.", "Back in the 90s we had to walk to every window.", "My to-do list says \u{201C}hoot\u{201D}. Hoot. Done.",
	]

	static func timely(_ date: Date, _ calendar: Calendar = .current) -> [String] {
		let c = calendar.dateComponents([.hour, .weekday, .month, .day], from: date)
		var out: [String]
		switch c.hour ?? 12 {
		case 5..<11: out = ["Good morning! I should be in bed.", "Had breakfast yet?", "What's the plan for today?", "New day. Same owl."]
		case 11..<14: out = ["Is it lunchtime? It feels like lunchtime.", "Don't eat lunch at the keyboard. I see the crumbs."]
		case 14..<18: out = ["Afternoon slump? Try a short walk.", "The day's more than half done. How's it going?", "Snack o'clock?"]
		case 18..<22: out = ["Evening! My shift is just starting.", "Still working, or is this the fun part?", "What was the best bit of today?"]
		default: out = ["It's late. I'm meant to be up. Are you?", "One more minute, or one more hour?", "Whatever it is, it'll still be there tomorrow.", "Night owls unite. Then sleep."]
		}
		switch c.weekday {
		case 2: out += ["Monday. We'll get through it together."]
		case 6: out += ["It's Friday! Any plans?"]
		case 1, 7: out += ["It's the weekend. Is this work?", "Doing anything nice this weekend?"]
		default: break
		}
		switch (c.month ?? 0, c.day ?? 0) {
		case (1, 1): out += ["Happy New Year!", "Any resolutions? Mine is more sticks."]
		case (10, 31): out += ["Boo. I mean hoo.", "I'm the scariest thing on this desktop."]
		case (12, 20...26): out += ["Happy holidays!", "Did you get anything nice? I got a stick."]
		case (12, 31): out += ["Last day of the year. How was it?"]
		default: break
		}
		return out
	}
}
