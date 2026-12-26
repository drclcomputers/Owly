import AppKit
import SpriteKit
import UniformTypeIdentifiers

/// Owns Owly's little window, feeds him the mouse and the desktop, and draws him.
@MainActor final class OwlController: NSObject, SKSceneDelegate {
    let engine: OwlEngine
    var onMenu: (NSEvent, NSView) -> Void = { _, _ in }
    var onChat: () -> Void = {}
    var onDrop: (URL) -> Void = { _ in }

    private let prefs = Prefs.shared
    private let panel: GhostPanel
    private let view: OwlView
    private let scene: SKScene
    private let sprite = SKSpriteNode()
    private let sparks = SparkPanel()
    let bubble = BubblePanel()

    private var textures: [Pose: SKTexture] = [:]
    private var bitmap = Bitmap(width: OwlArt.width, height: OwlArt.height)
    private var shown: Pose?
    private var last: TimeInterval = 0
    private var scanAt = 0.0
    private var press: CGPoint?
    private var grabbed = false
    private var stroke: (x: CGFloat, dir: CGFloat, turns: Int, since: TimeInterval) = (0, 0, 0, 0)
    private var chatterAt = 25.0
    private var talkUntil = 0.0

    private var scale: CGFloat { CGFloat(prefs.scale) }
    private var bodySize: CGSize { CGSize(width: CGFloat(OwlArt.bodyWidth) * scale, height: CGFloat(OwlArt.bodyHeight) * scale) }
    private var below: CGFloat { 14 * scale }            // room under his feet for tumbling
    private var windowSize: CGSize { CGSize(width: 64 * scale, height: 62 * scale) }

    override init() {
        let s = CGFloat(Prefs.shared.scale)
        let size = CGSize(width: 64 * s, height: 62 * s)
        engine = OwlEngine(size: CGSize(width: CGFloat(OwlArt.bodyWidth) * s, height: CGFloat(OwlArt.bodyHeight) * s))
        panel = GhostPanel(size: size)
        view = OwlView(frame: CGRect(origin: .zero, size: size))
        scene = SKScene(size: size)
        super.init()
        view.owner = self
        view.allowsTransparency = true
        view.registerForDraggedTypes([.fileURL])
        scene.backgroundColor = .clear
        scene.scaleMode = .resizeFill
        scene.delegate = self
        scene.addChild(sprite)
        // Pivot around the middle of his body so tumbling looks right.
        sprite.anchorPoint = CGPoint(x: 0.5, y: CGFloat(OwlArt.bodyHeight) / 2 / CGFloat(OwlArt.height))
        panel.contentView = view
        panel.ignoresMouseEvents = true
        view.presentScene(scene)
    }

    var isVisible: Bool { panel.isVisible }

    func show() {
        engine.world = WorldScanner.scan(owl: bodySize)
        let s = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        engine.place(at: CGPoint(x: s.midX, y: s.maxY - bodySize.height * 1.5))
        last = 0
        view.isPaused = false
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil); view.isPaused = true; bubble.hide() }

    func appearanceChanged() {
        textures = [:]; shown = nil
        engine.size = bodySize
        panel.setContentSize(windowSize)
    }

    func say(_ text: String, for seconds: Double = 4) {
        guard isVisible else { return }
        bubble.show(text, for: seconds)
        talkUntil = last + min(1.8, Double(text.count) * 0.05)
    }

    /// Where the chat window should appear.
    var anchor: CGRect { CGRect(x: engine.pos.x - bodySize.width / 2, y: engine.pos.y, width: bodySize.width, height: bodySize.height) }

    // MARK: Every frame

    nonisolated func update(_ currentTime: TimeInterval, for scene: SKScene) {
        MainActor.assumeIsolated { frame(currentTime) }
    }

    private func frame(_ now: TimeInterval) {
        let dt = last == 0 ? 0 : now - last
        last = now
        if now >= scanAt {
            // Look more often while he is standing on something that might move.
            engine.world = WorldScanner.scan(owl: bodySize)
            scanAt = now + (engine.isAsleep ? 0.5 : 0.1)
        }
        let mouse = NSEvent.mouseLocation
        engine.cursor = mouse
        engine.talking = now < talkUntil
        engine.tick(dt)
        handleEvents()
        draw()

        let over = hit(mouse)
        panel.ignoresMouseEvents = !(over || press != nil)
        if over && press == nil && NSEvent.pressedMouseButtons == 0 { feelStroke(mouse.x, now) } else { stroke.turns = 0 }

        bubble.follow(anchor)
        sparks.tidy()
        chatter(now)
        let fps = engine.isAsleep ? 12 : engine.isCalm ? 30 : 60
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
    }

    private func draw() {
        let pose = engine.pose
        if pose != shown {
            shown = pose
            bitmap = OwlArt.render(pose)
            if textures.count > 400 { textures = [:] }
            let t = textures[pose] ?? bitmap.texture(prefs.theme)
            textures[pose] = t
            sprite.texture = t
        }
        let st = engine.stretch
        sprite.size = CGSize(width: CGFloat(OwlArt.width) * scale * (2 - st), height: CGFloat(OwlArt.height) * scale * st)
        sprite.position = CGPoint(x: windowSize.width / 2, y: below + bodySize.height / 2 * st)
        sprite.zRotation = engine.rotation
        panel.setFrameOrigin(CGPoint(x: (engine.pos.x - windowSize.width / 2).rounded(), y: (engine.pos.y + engine.hop - below).rounded()))
    }

    /// Is this screen point on one of his pixels (give or take a couple)?
    private func hit(_ p: CGPoint) -> Bool {
        let x = Int(((p.x - engine.pos.x) / scale + CGFloat(OwlArt.width) / 2).rounded(.down))
        let y = OwlArt.height - 1 - Int(((p.y - engine.pos.y - engine.hop) / scale).rounded(.down))
        for dy in -1...1 { for dx in -1...1 where bitmap.isOpaque(x + dx, y + dy) { return true } }
        return false
    }

    private func handleEvents() {
        let events = engine.events
        engine.events.removeAll()
        let c = CGPoint(x: engine.pos.x, y: engine.pos.y + bodySize.height / 2), head = CGPoint(x: c.x, y: engine.pos.y + bodySize.height)
        func spark(_ s: Spark, _ n: Int, _ p: CGPoint) { sparks.emit(s, count: n, at: p, theme: prefs.theme, scale: max(2, scale - 1)) }
        for e in events {
            switch e {
            case .feathers(let n): spark(.feather, n, c)
            case .hearts: spark(.heart, 3, head)
            case .note: spark(.note, 1, head)
            case .zzz: spark(.zed, 1, head)
            case .stars: spark(.star, 2, head)
            case .dust: spark(.puff, 4, engine.pos)
            case .punched(let n): quip(n >= 5 ? Lines.furious : n >= 3 ? Lines.angry : Lines.ouch, chance: n < 3 ? 0.6 : 1)
            case .petted: quip(Lines.petted, chance: 0.5)
            case .grabbed: quip(Lines.grabbed, chance: 0.4)
            case .landedHard: break
            case .delivered(let i): quip([Lines.gifts[i] ?? "For you!"], chance: 1)
            case .wokeUp: quip(Lines.woke, chance: 0.5)
            }
        }
    }

    private func quip(_ lines: [String], chance: Double) {
        guard prefs.chatty, !engine.listening, Double.random(in: 0...1) < chance, let l = lines.randomElement() else { return }
        say(l, for: 2.6)
    }

    private func chatter(_ now: TimeInterval) {
        if chatterAt < now - 1000 { chatterAt = now + 30 }      // first frame: clocks start at an arbitrary value
        guard now > chatterAt else { return }
        chatterAt = now + .random(in: 120...300)
        if engine.isCalm && !engine.isAsleep { quip(Lines.idle, chance: 1) }
    }

    /// Stroking back and forth without clicking counts as petting.
    private func feelStroke(_ x: CGFloat, _ now: TimeInterval) {
        let d = x - stroke.x
        guard abs(d) > 5 else { return }
        let dir: CGFloat = d > 0 ? 1 : -1
        if now - stroke.since > 1.5 { stroke.turns = 0; stroke.since = now }
        if dir != stroke.dir { stroke.turns += 1 }
        stroke.x = x; stroke.dir = dir
        if stroke.turns >= 4 { stroke.turns = 0; engine.pet() }
    }

    // MARK: Mouse, forwarded by the view

    func mouseDown() { press = NSEvent.mouseLocation; grabbed = false }
    func mouseDragged() {
        guard let from = press else { return }
        let p = NSEvent.mouseLocation
        if !grabbed && hypot(p.x - from.x, p.y - from.y) > 5 { grabbed = true; engine.grab(at: from) }
        if grabbed { engine.drag(to: p) }
    }
    func mouseUp(option: Bool) {
        defer { press = nil; grabbed = false }
        guard let p = press else { return }
        if grabbed { engine.release() } else if option { onChat() } else { engine.punch(from: p) }
    }
}

/// Receives clicks and dropped files.
final class OwlView: SKView {
    weak var owner: OwlController?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { owner?.onMenu(event, self) } else { owner?.mouseDown() }
    }
    override func mouseDragged(with event: NSEvent) { owner?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { owner?.mouseUp(option: event.modifierFlags.contains(.option)) }
    override func rightMouseDown(with event: NSEvent) { owner?.onMenu(event, self) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = NSURL(from: sender.draggingPasteboard) as URL?, url.isFileURL else { return false }
        owner?.onDrop(url)
        return true
    }
}

enum Lines {
    static let ouch = ["Hoo!", "Ow!", "Hey!", "My feathers!", "Rude."]
    static let angry = ["Okay, that's enough!", "I have talons, you know.", "Who hurt you?", "I'm telling the penguin."]
    static let furious = ["HOOT!!", "I'm unionising.", "Is this helping? Do you feel better?"]
    static let petted = ["Hoo hoo ♥", "Little to the left…", "Best human.", "*happy hoot*"]
    static let grabbed = ["Whoa!", "Put me down!", "Wheee!", "I can fly myself, thanks."]
    static let woke = ["I wasn't asleep!", "Hoo's there?", "Five more minutes…"]
    static let gifts: [Item: String] = [.letter: "You've got mail! (It's blank.)", .twig: "I found a stick!", .leaf: "This leaf is for you.", .mouse: "I brought a spare mouse."]
    static let idle = ["Right-click me if you need something.", "It looks like you're working. Bold.", "Nice window. Good grip.", "Drop a file on me, I'll carry it.",
                       "Press ⌃⌥O to chat.", "Have you had some water?", "I can turn my head all the way round. Can you?", "Save your work. Trust me.",
                       "The view from up here is great.", "Blink. You've been staring."]
}
