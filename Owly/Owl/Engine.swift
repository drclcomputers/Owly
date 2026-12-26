import Foundation

public enum Trick: String, CaseIterable, Sendable {
    case dance, wave, spin = "head spin", jump, flap, sing, preen, sleep, sit, look, fetch, fly, climb, walk, hang
    public var title: String {
        switch self {
        case .spin: "Spin head"
        case .fly: "Fly around"
        case .climb: "Climb something"
        case .walk: "Go for a walk"
        case .fetch: "Fetch something"
        case .hang: "Hang upside down"
        case .look: "Look around"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }
}

public enum Mode: String, CaseIterable, Sendable {
    case auto = "Do his own thing", stay = "Stay put", walk = "Keep walking", fly = "Keep flying",
         climb = "Keep climbing", dance = "Keep dancing", sleep = "Sleep"
}

public enum OwlEvent: Equatable, Sendable {
    case feathers(Int), hearts, note, zzz, stars, dust
    case caged, freed, rattled, refused, hung
    case punched(streak: Int), petted, landedHard, delivered(Item), wokeUp, grabbed
}

public final class OwlEngine {
    // MARK: State the app reads
    public private(set) var pos = CGPoint.zero        // between his feet
    public private(set) var vel = CGVector.zero
    public private(set) var rotation: CGFloat = 0     // radians, counter-clockwise
    public private(set) var stretch: CGFloat = 1      // vertical squash and stretch
    public private(set) var item: Item?
    public private(set) var state: State = .standing
    public var events: [OwlEvent] = []

    public var world = World() { didSet { rideAlong(from: oldValue) } }
    public var mode: Mode = .auto { didSet { if mode != oldValue { wake(); plan.removeAll(); letGo(); finishAct() } } }
    public var size: CGSize { didSet { cage?.scale = size.width / CGFloat(OwlArt.bodyWidth) } }   // body size in points
    public private(set) var cage: Cage?
    public private(set) var isCaged = false
    /// Chat is open: stay close and pay attention.
    public var listening = false { didSet { if listening && !oldValue { wake(); plan.removeAll(); item = nil; finishAct() } } }
    /// The AI is working.
    public var thinking = false
    public var talking = false
    public var cursor = CGPoint.zero

    public enum State: Equatable, Sendable {
        case standing, walking(to: CGFloat), flying, climbing(Wall), falling, dragged, tumbling, dizzy, acting(Trick), hanging(Int)
    }
    enum Step { case walk(CGFloat), fly(CGPoint), climb(Wall), act(Trick, Double), take(Item), show, drop, wait(Double), hang(Int, Double) }

    var plan: [Step] = []
    private var t = 0.0                // time in the current state
    private var actLength = 0.0
    private var clock = 0.0
    private var restUntil = 1.5
    private var ledge: Ledge?
    private var flight: (from: CGPoint, to: CGPoint, lift: CGFloat, time: Double)?
    private var streak = 0, lastPunch = -10.0
    private var emitAt = 0.0
    private var dragOffset = CGVector.zero, dragTarget = CGPoint.zero
    private var dizzyFor = 0.0
    private var happyUntil = 0.0
    private var ouchUntil = 0.0
    private var hangX: CGFloat = 0, hangY: CGFloat = 0, swing: CGFloat = 0, spin: CGFloat = 0, hangFor = 0.0
    private var rng: any RandomNumberGenerator

    public init(size: CGSize, rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.size = size; self.rng = rng
    }

    public func place(at p: CGPoint) { pos = p; vel = .zero; ledge = nil; if !isCaged { enter(.falling) } }

    public var isAirborne: Bool {
        switch state { case .flying, .falling, .tumbling, .dragged: true; default: false }
    }
    public var isAsleep: Bool { if case .acting(.sleep) = state { true } else { false } }
    /// True when nothing much moves, so the app can lower the frame rate.
    public var isCalm: Bool {
        if cage?.isMoving == true { return false }
        switch state { case .standing, .acting(.sleep), .acting(.sit): return true; default: return false }
    }

    // MARK: Things people do to him

    /// `from` is where the blow landed. Hits on his left send him right and vice versa.
    public func punch(from p: CGPoint) {
        wake()
        streak = clock - lastPunch < 3 ? streak + 1 : 1
        lastPunch = clock
        var dir: CGFloat = pos.x - p.x
        dir = abs(dir) < 3 ? (Bool.random(using: &rng) ? 1 : -1) : (dir > 0 ? 1 : -1)
        if isCaged {
            cage?.shake(dir * 3)
            ouchUntil = clock + 0.5
            events += [.feathers(2), .rattled, .punched(streak: streak)]
            if streak >= 3 { dizzyFor = 2; plan.removeAll(); enter(.dizzy) } else { finishAct() }
            return
        }
        if case .hanging = state, streak < 4 {       // he holds on, up to a point
            spin += dir * 7; ouchUntil = clock + 0.5
            events += [.feathers(3), .punched(streak: streak)]
            return
        }
        let power = min(1.8, 1 + 0.2 * CGFloat(streak - 1))
        vel = CGVector(dx: dir * .random(in: 380...560, using: &rng) * power, dy: .random(in: 480...640, using: &rng) * power)
        plan.removeAll(); item = nil; ledge = nil
        events += [.feathers(4 + streak * 2), .punched(streak: streak)]
        enter(.tumbling)
    }

    public func pet() {
        guard !isAirborne else { return }
        happyUntil = clock + 1.6
        events += [.hearts, .petted]
    }

    public func grab(at p: CGPoint) {
        guard !isCaged else { return }
        wake()
        plan.removeAll(); ledge = nil
        dragOffset = CGVector(dx: pos.x - p.x, dy: pos.y - p.y); dragTarget = p; vel = .zero
        events.append(.grabbed)
        enter(.dragged)
    }
    public func drag(to p: CGPoint) { dragTarget = p }
    public func release() {
        guard state == .dragged else { return }
        let speed = hypot(vel.dx, vel.dy)
        // Let go over the cage: in he goes. Let go with his head against an edge: he grabs it with his feet.
        if speed < 700, let c = cage, c.rect.contains(CGPoint(x: pos.x, y: pos.y + size.height / 2)) { lockUp(); return }
        if speed < 500, let h = hook(near: CGPoint(x: pos.x, y: pos.y + size.height)) { startHanging(h, x: pos.x, for: .infinity); return }
        if speed > 700 {
            let k = min(1, 1800 / speed); vel.dx *= k; vel.dy *= k
            enter(.tumbling)
        } else { vel = CGVector(dx: vel.dx * 0.4, dy: min(vel.dy, 0) * 0.4); enter(.falling) }
    }

    /// Returns false if he can't do it where he is (some tricks don't fit in a cage).
    @discardableResult public func perform(_ trick: Trick) -> Bool {
        if isCaged && !Self.cageTricks.contains(trick) { events.append(.refused); cage?.shake(1); return false }
        if trick == .hang, case .hanging = state { return true }
        wake()
        plan.removeAll(); letGo(); finishAct()
        plan = steps(for: trick, asked: true)
        return true
    }

    /// Fly over and land as near to a point as possible.
    public func come(to p: CGPoint) {
        if isCaged { events.append(.refused); cage?.shake(1); return }
        wake(); plan.removeAll(); letGo(); finishAct()
        if let l = landing(near: p) { plan = [.fly(CGPoint(x: clampX(p.x, l), y: l.y))] }
    }

    public func hold(_ i: Item?) { item = i }

    // MARK: The cage

    static let cageTricks: Set<Trick> = [.dance, .wave, .spin, .jump, .flap, .sing, .preen, .sleep, .sit, .look]

    /// Drops an empty cage in next to him.
    public func fetchCage() {
        guard cage == nil else { return }
        let s = world.screen(near: pos), x = pos.x + (pos.x > s.midX ? -1 : 1) * size.width * 2.2
        cage = Cage(base: CGPoint(x: x, y: min(pos.y + size.height, s.maxY - size.height * 2)), scale: size.width / CGFloat(OwlArt.bodyWidth))
    }

    /// Puts him inside, bringing the cage to him if need be.
    public func lockUp() {
        guard !isCaged else { return }
        wake()
        if cage == nil { cage = Cage(base: CGPoint(x: pos.x, y: pos.y), scale: size.width / CGFloat(OwlArt.bodyWidth)) }
        plan.removeAll(); flight = nil; ledge = nil; item = nil; vel = .zero
        isCaged = true
        enter(.standing); restUntil = clock + 1.5
        cage?.shake(2)
        events += [.caged]
        sitInCage()
    }

    public func letOut() {
        guard isCaged, let c = cage else { return }
        wake(); plan.removeAll(); isCaged = false; events.append(.freed)
        enter(.falling)
        let s = world.screen(near: c.centre), x = c.centre.x + (c.centre.x > s.midX ? -1 : 1) * size.width * 2.5
        if let l = landing(near: CGPoint(x: x, y: c.rect.minY)) { takeOff(to: CGPoint(x: clampX(x, l), y: l.y)) }
    }

    public func putCageAway() { letOut(); cage = nil }
    public func grabCage(at p: CGPoint) { wake(); cage?.grab(at: p) }
    public func dragCage(to p: CGPoint) { cage?.drag(to: p, on: world.screen(near: p)) }
    public func releaseCage() { cage?.release(in: world) }
    public func rattleCage(from p: CGPoint) {
        if isCaged { punch(from: p) } else { let left = p.x < (cage?.centre.x ?? 0); cage?.shake(left ? 3 : -3); events.append(.rattled) }
    }

    private func sitInCage() {
        guard let c = cage else { return }
        let up = CGFloat(Cage.floorPx) * c.scale + size.height / 2 - c.size.height / 2     // body centre, seen from the cage's centre
        pos = CGPoint(x: c.centre.x - sin(c.angle) * up, y: c.centre.y + cos(c.angle) * up - size.height / 2)
        rotation = c.angle
    }

    // MARK: Hanging by his feet

    private func hook(near p: CGPoint) -> Ledge? {
        world.hooks.filter { p.x >= $0.x0 && p.x <= $0.x1 && abs(p.y - $0.y) < size.height * 0.4 }.min { abs($0.y - p.y) < abs($1.y - p.y) }
    }

    private func startHanging(_ h: Ledge, x: CGFloat, for seconds: Double) {
        hangX = clampX(x, h); hangY = h.y; hangFor = seconds
        swing = 0.35 * (Bool.random(using: &rng) ? 1 : -1); spin = 0; vel = .zero; ledge = nil
        events.append(.hung)
        enter(.hanging(h.id))
        dangle()
    }

    /// `pos` stays the bottom of his body, so the feet are up at the edge.
    private func dangle() {
        rotation = .pi + swing
        pos = CGPoint(x: hangX + sin(swing) * size.height / 2, y: hangY - (1 + cos(swing)) * size.height / 2)
    }

    private func hang(_ id: Int, _ dt: Double) {
        guard world.hooks.contains(where: { $0.id == id && abs($0.y - hangY) < 4 && hangX >= $0.x0 - 4 && hangX <= $0.x1 + 4 }) else { letGo(); return }
        spin += (-30 * sin(swing) - 0.9 * spin) * CGFloat(dt)
        swing += spin * CGFloat(dt)
        if abs(swing) > 1.3 { swing = swing > 0 ? 1.3 : -1.3; spin *= -0.4 }
        dangle()
        if t > hangFor && !listening && !thinking { letGo() }
    }

    private func letGo() {
        if case .hanging = state { vel = .zero; ledge = nil; enter(.falling) }
    }

    // MARK: Frame update

    public func tick(_ dt: Double) {
        var left = min(dt, 0.25)
        while left > 0 { let h = min(left, 1.0 / 60); step(h); left -= h }
    }

    private func step(_ dt: Double) {
        clock += dt; t += dt
        cage?.step(dt, world)
        stretch += (1 - stretch) * CGFloat(min(1, dt * 14))
        switch state {
        case .standing: stand(dt)
        case .walking(let x): walk(to: x, dt)
        case .flying: fly()
        case .climbing(let w): climb(w, dt)
        case .falling: fall(dt)
        case .tumbling: tumble(dt)
        case .dragged: dragStep(dt)
        case .dizzy:
            emit(every: 0.5, .stars)
            if t > dizzyFor { enter(.standing); restUntil = clock + 1 }
        case .acting(let a): act(a)
        case .hanging(let id): hang(id, dt)
        }
        if isCaged { sitInCage(); return }
        switch state {
        case .dragged, .hanging: break
        default:
            let s = world.screen(near: pos)
            // Fetching takes him past the edge of the screen; everything else stays on it.
            let slack: CGFloat = state == .flying ? size.width * 2 : -size.width / 2
            if pos.x < s.minX - slack { pos.x = s.minX - slack; vel.dx = abs(vel.dx) * 0.6 }
            if pos.x > s.maxX + slack { pos.x = s.maxX + slack; vel.dx = -abs(vel.dx) * 0.6 }
            if pos.y < s.minY { pos.y = s.minY }
            if pos.y > s.maxY - size.height { pos.y = s.maxY - size.height; vel.dy = min(0, vel.dy) }
        }
    }

    private func enter(_ s: State) {
        state = s; t = 0; emitAt = 0
        if s != .tumbling { rotation = 0 }
    }

    private func wake() {
        if isAsleep { events.append(.wokeUp) }
    }

    private func finishAct() {
        if case .acting = state { enter(.standing) }
        if case .walking = state { enter(.standing) }
        restUntil = clock
        // Heading for a mid-air or off-screen waypoint of a plan that was just dropped? Land somewhere sensible.
        if state == .flying, let f = flight, ground(at: f.to) == nil, let l = landing(near: pos) {
            item = nil
            takeOff(to: CGPoint(x: clampX(pos.x, l), y: l.y))
        }
    }

    private func stand(_ dt: Double) {
        guard supported() else { return }
        if listening || thinking { return }
        if !plan.isEmpty { run(plan.removeFirst()); return }
        guard clock >= restUntil else { return }
        plan = nextIdea()
        if plan.isEmpty { restUntil = clock + 1 }
    }

    private func run(_ s: Step) {
        switch s {
        case .walk(let x): enter(.walking(to: x))
        case .fly(let p): takeOff(to: p)
        case .climb(let w): enter(.climbing(w)); ledge = nil
        case .act(let a, let d): actLength = d; enter(.acting(a))
        case .take(let i): item = i
        case .show: actLength = 2.2; enter(.acting(.wave)); if let item { events.append(.delivered(item)) }
        case .drop: item = nil
        case .wait(let d): restUntil = clock + d
        case .hang(let id, let d):
            let p = CGPoint(x: pos.x, y: pos.y + size.height)
            if let h = hook(near: p), h.id == id { startHanging(h, x: pos.x, for: d) } else { enter(.falling) }
        }
    }

    // MARK: Moving

    private func walk(to x: CGFloat, _ dt: Double) {
        guard supported() else { return }
        if thinking { enter(.standing); return }
        let d = x - pos.x, v: CGFloat = size.width * 0.95 * CGFloat(dt)
        if abs(d) <= v { pos.x = x; enter(.standing); restUntil = clock + .random(in: 0.2...0.8, using: &rng) }
        else { pos.x += d > 0 ? v : -v }
    }

    private func takeOff(to p: CGPoint) {
        let d = hypot(p.x - pos.x, p.y - pos.y)
        guard d > 4 else {
            if state == .flying { flight = nil; pos = p; settle() }
            return
        }
        flight = (pos, p, min(160, 30 + d * 0.18), max(0.5, Double(d / 430)))
        ledge = nil; stretch = 1.2
        events.append(.dust)
        enter(.flying)
    }

    private func fly() {
        guard let f = flight else { enter(.falling); return }
        let u = min(1, t / f.time), e = CGFloat(u * u * (3 - 2 * u)), old = pos
        pos.x = f.from.x + (f.to.x - f.from.x) * e
        pos.y = f.from.y + (f.to.y - f.from.y) * e + f.lift * 4 * e * (1 - e) + CGFloat(sin(t * 20)) * 1.5 * CGFloat(1 - u)
        vel = CGVector(dx: (pos.x - old.x) * 60, dy: (pos.y - old.y) * 60)
        rotation = max(-0.3, min(0.3, -vel.dx / 1800))
        if u >= 1 {
            flight = nil; vel = .zero
            pos = f.to
            // Mid-air waypoints (fetching, reaching a wall) carry straight on.
            if ground(at: pos) == nil, let next = plan.first {
                switch next {
                case .fly, .climb, .take, .hang:
                    while case .take(let i)? = plan.first { item = i; plan.removeFirst() }
                    if !plan.isEmpty { run(plan.removeFirst()); return }
                default: break
                }
            }
            settle()
        }
    }

    private func climb(_ w: Wall, _ dt: Double) {
        guard let now = world.walls.first(where: { $0.id == w.id && $0.onLeft == w.onLeft }) else { enter(.falling); return }
        pos.x += (now.x + (now.onLeft ? -1 : 1) * size.width * 0.42 - pos.x) * CGFloat(min(1, dt * 14))
        // Climb in little heaves rather than at constant speed.
        pos.y += size.height * CGFloat(dt) * 0.8 * CGFloat(1 + sin(t * 9))
        if pos.y < now.y0 { pos.y = now.y0 }
        if pos.y >= now.y1 {
            pos.y = now.y1
            pos.x = now.x + (now.onLeft ? 1 : -1) * size.width * 0.5
            settle()
        }
    }

    private func fall(_ dt: Double) {
        // He has wings, so a fall is really a flappy glide.
        vel.dy = max(-size.height * 3.4, vel.dy - 1100 * CGFloat(dt))
        vel.dx *= CGFloat(1 - dt * 1.5)
        move(dt)
    }

    private func tumble(_ dt: Double) {
        vel.dy -= 1500 * CGFloat(dt)
        rotation -= vel.dx / 45 * CGFloat(dt)
        move(dt)
    }

    /// Moves by velocity and lands on any ledge crossed on the way down.
    private func move(_ dt: Double) {
        let y0 = pos.y
        pos.x += vel.dx * CGFloat(dt); pos.y += vel.dy * CGFloat(dt)
        guard vel.dy <= 0 else { return }
        let hit = world.ledges.filter { y0 >= $0.y - 1 && pos.y <= $0.y && pos.x >= $0.x0 - 4 && pos.x <= $0.x1 + 4 }.max { $0.y < $1.y }
        guard let l = hit ?? floorBelowScreen() else { return }
        pos.y = l.y; ledge = l
        let hard = state == .tumbling
        if hard && vel.dy < -650 {        // bounce
            vel.dy *= -0.35; vel.dx *= 0.55; stretch = 0.75
            events += [.landedHard, .dust]
            return
        }
        stretch = hard ? 0.65 : 0.8
        vel = .zero
        if hard {
            events += [.landedHard, .stars]
            dizzyFor = min(4.5, 1.1 + Double(max(0, streak - 1)) * 0.6)
            enter(.dizzy)
        } else { enter(.standing); restUntil = clock + 0.8 }
    }

    private func floorBelowScreen() -> Ledge? {
        let s = world.screen(near: pos)
        guard pos.y <= s.minY else { return nil }
        // Dropped inside the Dock? He pops up on top of it.
        if let d = world.ledges.first(where: { $0.kind == .dock && pos.x >= $0.x0 && pos.x <= $0.x1 && s.contains(CGPoint(x: $0.mid, y: $0.y)) }) { return d }
        return world.ledges.first { $0.kind == .floor && $0.y == s.minY && pos.x >= $0.x0 - 6 && pos.x <= $0.x1 + 6 }
    }

    private func dragStep(_ dt: Double) {
        let to = CGPoint(x: dragTarget.x + dragOffset.dx, y: dragTarget.y + dragOffset.dy)
        let v = CGVector(dx: (to.x - pos.x) / CGFloat(dt), dy: (to.y - pos.y) / CGFloat(dt))
        vel.dx += (v.dx - vel.dx) * 0.25; vel.dy += (v.dy - vel.dy) * 0.25   // smoothed, used for throwing
        pos = to
        rotation += (max(-0.7, min(0.7, -vel.dx / 1400)) - rotation) * 0.2
    }

    // MARK: Standing on things

    private func ground(at p: CGPoint) -> Ledge? {
        world.ledges.first { abs($0.y - p.y) < 3 && p.x >= $0.x0 - 6 && p.x <= $0.x1 + 6 }
    }

    private func settle() {
        if let l = ground(at: pos) {
            ledge = l; pos.y = l.y; stretch = 0.8; vel = .zero
            enter(.standing); restUntil = clock + .random(in: 0.4...1.2, using: &rng)
        } else { ledge = nil; vel = .zero; enter(.falling) }
    }

    /// Still something underfoot? If not, start falling.
    @discardableResult private func supported() -> Bool {
        if isCaged { return true }
        if let l = ground(at: pos) { ledge = l; return true }
        ledge = nil; plan.removeAll(); vel = .zero
        enter(.falling)
        return false
    }

    /// When the window (or Dock) he's on moves, he moves with it.
    private func rideAlong(from old: World) {
        cage?.ride(from: old, to: world)
        if case .hanging(let id) = state {
            guard let a = old.frames[id], let b = world.frames[id] else { return }
            hangX += b.minX - a.minX; hangY += b.maxY - a.maxY
            swing -= (b.minX - a.minX) / size.height * 0.7      // his body lags behind his feet
            return
        }
        if case .climbing(let w) = state, let a = old.frames[w.id], let b = world.frames[w.id] { pos.y += b.minY - a.minY; return }
        guard !isAirborne, let l = ledge, l.kind != .floor, let a = old.frames[l.id], let b = world.frames[l.id] else { return }
        let dx = b.minX - a.minX, dy = b.maxY - a.maxY
        guard dx != 0 || dy != 0 else { return }
        pos.x += dx; pos.y += dy
        if case .walking(let x) = state { state = .walking(to: x + dx) }
    }

    private func clampX(_ x: CGFloat, _ l: Ledge) -> CGFloat {
        let m = min(size.width / 2, l.width / 2)
        return max(l.x0 + m, min(l.x1 - m, x))
    }

    private func landing(near p: CGPoint) -> Ledge? {
        let s = world.screen(near: p)
        return world.ledges.filter { s.contains(CGPoint(x: clampX(p.x, $0), y: $0.y)) }.min {
            hypot(clampX(p.x, $0) - p.x, $0.y - p.y) < hypot(clampX(p.x, $1) - p.x, $1.y - p.y)
        }
    }

    // MARK: Acting

    private func act(_ a: Trick) {
        guard supported() else { return }
        switch a {
        case .dance: emit(every: 0.55, .note)
        case .sing: emit(every: 0.45, .note)
        case .sleep: emit(every: 1.6, .zzz)
        default: break
        }
        if (a != .sleep && a != .sit && thinking) || t > actLength {
            if a == .sleep { events.append(.wokeUp) }
            enter(.standing); restUntil = clock + .random(in: 0.5...2, using: &rng)
        }
    }

    private func emit(every dt: Double, _ e: OwlEvent) {
        if t >= emitAt { events.append(e); emitAt = t + dt }
    }

    // MARK: Ideas

    private func nextIdea() -> [Step] {
        if isCaged {
            switch mode {
            case .dance: return [.act(.dance, 6)]
            case .sleep: return [.act(.sleep, 3600)]
            default: return steps(for: [.look, .look, .sit, .sit, .sit, .preen, .sing, .flap, .spin, .sleep].randomElement(using: &rng)!)
            }
        }
        switch mode {
        case .stay: return [.act(.sit, 6), .act([.look, .sit, .preen].randomElement(using: &rng)!, 3)]
        case .dance: return [.act(.dance, 6)]
        case .sleep: return [.act(.sleep, 3600)]
        case .walk: return steps(for: .walk)
        case .fly: return steps(for: .fly)
        case .climb: return steps(for: .climb)
        case .auto: break
        }
        let bag: [(Trick, Int)] = [(.walk, 22), (.look, 14), (.sit, 14), (.fly, 14), (.climb, 14), (.preen, 6), (.dance, 6),
                                   (.jump, 5), (.spin, 4), (.fetch, 5), (.sleep, 4), (.sing, 3), (.flap, 3), (.hang, 7)]
        var n = Int.random(in: 0..<bag.reduce(0) { $0 + $1.1 }, using: &rng)
        for (k, w) in bag { if n < w { return steps(for: k) }; n -= w }
        return []
    }

    private func steps(for trick: Trick, asked: Bool = false) -> [Step] {
        let l = ledge ?? ground(at: pos)
        let screen = world.screen(near: pos)
        switch trick {
        case .walk:
            guard let l, l.width > size.width * 1.5 else { return steps(for: .fly) }
            let reach = min(l.width, 420)
            let x = clampX(pos.x + .random(in: -reach...reach, using: &rng), l)
            return [.walk(x), .wait(.random(in: 0.4...2, using: &rng))]
        case .fly:
            // Prefer a different ledge; fall back to another spot on this one.
            let others = world.ledges.filter { $0 != l && $0.width >= size.width && screen.contains(CGPoint(x: $0.mid, y: $0.y)) }
            guard let to = others.randomElement(using: &rng) ?? l else { return [] }
            return [.fly(spot(on: to)), .wait(1)]
        case .climb:
            let near = world.walls.filter { screen.contains(CGPoint(x: $0.x, y: $0.y1 - 1)) }
            guard let w = near.randomElement(using: &rng) else { return steps(for: .fly) }
            let start = CGPoint(x: w.x + (w.onLeft ? -1 : 1) * size.width * 0.42, y: max(w.y0, w.y1 - 420))
            // The Dock is climbed from the floor, so he can stroll up to it.
            if w.id == World.dockID, l?.kind == .floor, (pos.x < w.x) == w.onLeft { return [.walk(start.x), .climb(w), .wait(1)] }
            return [.fly(start), .climb(w), .wait(1)]
        case .fetch:
            let side = Bool.random(using: &rng), home = pos
            let out = CGPoint(x: side ? screen.maxX + size.width * 1.8 : screen.minX - size.width * 1.8, y: screen.midY)
            let i: Item = [.letter, .twig, .leaf, .mouse].randomElement(using: &rng)!
            return [.fly(out), .take(i), .fly(home), .show, .wait(1), .drop]
        case .hang:
            // When asked, he stays until someone moves him. On a whim, he gets bored after a bit.
            let near = world.hooks.filter { $0.width >= size.width && screen.contains(CGPoint(x: $0.mid, y: $0.y - 1)) }
            guard let h = near.filter({ $0.kind == .window }).randomElement(using: &rng) ?? near.randomElement(using: &rng) else { return steps(for: .fly) }
            return [.fly(CGPoint(x: spot(on: h).x, y: h.y - size.height)), .hang(h.id, asked ? .infinity : .random(in: 8...16, using: &rng))]
        case .jump: return [.act(.jump, 1.5)]
        case .spin: return [.act(.spin, 2)]
        case .sleep: return [.act(.sleep, .random(in: 25...60, using: &rng))]
        case .sit: return [.act(.sit, .random(in: 5...12, using: &rng))]
        case .dance, .sing: return [.act(trick, 5)]
        case .wave, .flap: return [.act(trick, 2)]
        case .look, .preen: return [.act(trick, 3)]
        }
    }

    private func spot(on l: Ledge) -> CGPoint {
        CGPoint(x: clampX(.random(in: l.x0...l.x1, using: &rng), l), y: l.y)
    }

    // MARK: Drawing

    /// Extra height while hopping on the spot.
    public var hop: CGFloat {
        switch state {
        case .acting(.jump): size.height * 0.55 * CGFloat(abs(sin(t * .pi * 2)))
        case .acting(.dance): size.height * 0.08 * CGFloat(abs(sin(t * 8)))
        default: 0
        }
    }

    public var pose: Pose {
        var p = Pose()
        p.item = item
        let beat = Int(t * 4), flap: Wing = [.up, .out, .down, .out][Int(t * 14) % 4]
        switch state {
        case .standing, .hanging:
            idleEyes(&p)
            if case .hanging = state {
                if case .open(let dx, let dy) = p.eyes { p.eyes = .open(dx: -dx, dy: -dy) }     // he's upside down
                if abs(spin) > 2.5 { p.left = .out; p.right = .out }
            }
            if clock < ouchUntil { p.eyes = .squint; p.beakOpen = true } else if thinking {
                p.eyes = .open(dx: beat / 3 % 2 == 0 ? 1 : -1, dy: -1); p.right = .hip
            } else if clock < happyUntil { p.eyes = .happy; p.blush = true; p.headDrop = beat % 2 }
            if talking { p.beakOpen = Int(clock * 7) % 2 == 0 }
        case .walking(let x):
            let f = Int(t * 7) % 4
            p.footL = f == 0 ? 2 : 0; p.footR = f == 2 ? 2 : 0
            p.headDrop = f % 2
            p.eyes = .open(dx: x > pos.x ? 1 : -1, dy: 0)
        case .flying:
            p.left = flap; p.right = flap; p.footL = 1; p.footR = 1
            p.eyes = .open(dx: vel.dx > 0 ? 1 : -1, dy: 0)
        case .falling:
            p.left = flap; p.right = flap; p.eyes = .open(dx: 0, dy: 1)
        case .climbing:
            let f = Int(t * 3) % 2
            p.headBack = true; p.bodyBack = true; p.item = nil
            p.left = f == 0 ? .up : .out; p.right = f == 0 ? .out : .up
            p.footL = f == 0 ? 2 : 0; p.footR = f == 0 ? 0 : 2
        case .dragged:
            p.eyes = .wide; p.beakOpen = beat % 4 < 2; p.left = beat % 2 == 0 ? .up : .out; p.right = p.left
            p.footL = beat % 2; p.footR = 1 - beat % 2
        case .tumbling:
            p.eyes = .squint; p.left = .out; p.right = .up; p.beakOpen = true
        case .dizzy:
            p.eyes = .dizzy(beat); p.bodyDrop = 2; p.headShift = [0, 1, 0, -1][beat % 4]
        case .acting(let a):
            switch a {
            case .dance:
                let f = Int(t * 5) % 4
                p.left = [.up, .hip, .up, .hip][f]; p.right = [.hip, .up, .hip, .up][f]
                p.headShift = f % 2 == 0 ? -1 : 1; p.footL = f % 2 == 0 ? 2 : 0; p.footR = f % 2 == 0 ? 0 : 2
                p.eyes = .happy; p.blush = true
            case .wave:
                p.right = beat % 2 == 0 ? .up : .out; p.eyes = .happy; p.blush = true
            case .spin:
                // front, side-eye, back, side-eye: reads as a full turn
                let f = Int(t * 6) % 4
                p.headBack = f == 2; p.headShift = [0, 1, 0, -1][f]
                p.eyes = .open(dx: [0, 1, 0, -1][f], dy: 0)
            case .jump:
                let up = abs(sin(t * .pi * 2)) > 0.35
                p.left = up ? .up : .folded; p.right = p.left; p.eyes = .happy
            case .flap: p.left = flap; p.right = flap; p.eyes = .happy
            case .sing: p.beakOpen = beat % 2 == 0; p.eyes = .closed; p.headShift = beat % 4 < 2 ? -1 : 1
            case .preen:
                p.left = .out; p.headShift = -2; p.headDrop = 1 + beat % 2; p.eyes = .closed
            case .sleep:
                p.eyes = .closed; p.bodyDrop = 2; p.headDrop = t.truncatingRemainder(dividingBy: 3) < 1.5 ? 1 : 0
            case .look:
                let f = Int(t * 1.4) % 4
                p.headShift = [-1, -1, 1, 1][f]; p.eyes = .open(dx: p.headShift, dy: f == 1 ? -1 : 0)
            default:
                idleEyes(&p); p.bodyDrop = 2
            }
        }
        return p
    }

    /// Watches the cursor and blinks.
    private func idleEyes(_ p: inout Pose) {
        let c = clock.truncatingRemainder(dividingBy: 3.7)
        if c < 0.13 { p.eyes = .closed; return }
        let dx = cursor.x - pos.x, dy = cursor.y - (pos.y + size.height * 0.7)
        p.eyes = .open(dx: abs(dx) < 40 ? 0 : (dx > 0 ? 1 : -1), dy: abs(dy) < 60 ? 0 : (dy > 0 ? -1 : 1))
    }
}
