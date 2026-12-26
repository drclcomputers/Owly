// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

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
	public private(set) var pos = CGPoint.zero
	public private(set) var vel = CGVector.zero
	public private(set) var rotation: CGFloat = 0
	public private(set) var stretch: CGFloat = 1
	public private(set) var item: Item?
	public private(set) var state: State = .standing
	public var events: [OwlEvent] = []

	public var world = World() { didSet { rideAlong(from: oldValue) } }
	public var mode: Mode = .auto { didSet { if mode != oldValue { wake(); plan.removeAll(); letGo(); finishAct() } } }
	public var size: CGSize { didSet { cage?.scale = size.width / CGFloat(OwlArt.bodyWidth) } }
	public private(set) var cage: Cage?
	public private(set) var isCaged = false
	
	public var listening = false { didSet { if listening && !oldValue { wake(); plan.removeAll(); item = nil; finishAct() } } }
	
	public var thinking = false
	public var talking = false
	public var cursor = CGPoint.zero

	public enum State: Equatable, Sendable {
		case standing, walking(to: CGFloat), flying, climbing(Wall), falling, dragged, tumbling, dizzy, acting(Trick), hanging(Int)
	}
	enum Step { case walk(CGFloat), fly(CGPoint), climb(Wall), act(Trick, Double), take(Item), show, drop, wait(Double), hang(Int, Double) }

	var plan: [Step] = []
	private var t = 0.0
	private var actLength = 0.0
	private var clock = 0.0
	private var restUntil = 1.5
	private var ledge: Ledge?
	private struct Flight {
		var from: CGPoint, c1: CGPoint, c2: CGPoint, to: CGPoint, time: Double, window: Int?
		var exit = false, free = false		// leaving for good; allowed off the screen
		func at(_ u: Double) -> CGPoint {
			let e = CGFloat(u), k = 1 - e
			let a = k * k * k, b = 3 * k * k * e, c = 3 * k * e * e, d = e * e * e
			return CGPoint(x: a * from.x + b * c1.x + c * c2.x + d * to.x, y: a * from.y + b * c1.y + c * c2.y + d * to.y)
		}
	}
	private var flight: Flight?
	private var wingbeat = 0.0, effort = 1.0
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

	// MARK: Coming and going

	public private(set) var isAway = false
	public var isLeaving: Bool { state == .flying && flight?.exit == true }
	public var destination: CGPoint? { state == .flying ? flight?.to : nil }

	public func leave() {
		guard !isAway, !isLeaving else { return }
		wake()
		if isCaged { isCaged = false; events.append(.freed) }
		plan.removeAll(); item = nil; flight = nil
		takeOff(to: outside(world.screen(near: pos), from: pos), exit: true)
	}

	public func arrive(near p: CGPoint) {
		if !isAway, isLeaving { flight?.exit = false }
		else { pos = outside(world.screen(near: p), from: p) }
		isAway = false; isCaged = false; plan.removeAll(); vel = .zero; restUntil = clock
		guard let l = landing(near: p) else { enter(.falling); return }
		takeOff(to: CGPoint(x: clampX(p.x, l), y: l.y))
		flight?.free = true
	}

	private func outside(_ s: CGRect, from p: CGPoint) -> CGPoint {
		let gap = size.width * 1.4, y = max(s.minY + size.height, min(s.maxY - size.height * 1.5, p.y + size.height * 1.5))
		let left = CGPoint(x: s.minX - gap, y: y), right = CGPoint(x: s.maxX + gap, y: y), up = CGPoint(x: p.x, y: s.maxY + size.height)
		let sides = p.x < s.midX ? [left, right] : [right, left]
		return (sides + [up]).first { outOfSight($0) } ?? up
	}

	private func outOfSight(_ p: CGPoint) -> Bool {
		let him = CGRect(x: p.x - size.width, y: p.y - size.height * 0.2, width: size.width * 2, height: size.height * 1.4)
		return !world.screens.contains { $0.intersects(him) }
	}

	public var isAirborne: Bool {
		switch state { case .flying, .falling, .tumbling, .dragged: true; default: false }
	}
	public var isAsleep: Bool { if case .acting(.sleep) = state { true } else { false } }

	public var isCalm: Bool {
		if cage?.isMoving == true { return false }
		switch state { case .standing, .acting(.sleep), .acting(.sit): return true; default: return false }
	}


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
		if case .hanging = state, streak < 4 {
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
		
		if speed < 700, let c = cage, c.rect.contains(CGPoint(x: pos.x, y: pos.y + size.height / 2)) { lockUp(); return }
		if speed < 500, let h = hook(near: CGPoint(x: pos.x, y: pos.y + size.height)) { startHanging(h, x: pos.x, for: .infinity); return }
		if speed > 700 {
			let k = min(1, 1800 / speed); vel.dx *= k; vel.dy *= k
			enter(.tumbling)
		} else { vel = CGVector(dx: vel.dx * 0.4, dy: min(vel.dy, 0) * 0.4); enter(.falling) }
	}

	@discardableResult public func perform(_ trick: Trick) -> Bool {
		if isCaged && !Self.cageTricks.contains(trick) { events.append(.refused); cage?.shake(1); return false }
		if trick == .hang, case .hanging = state { return true }
		wake()
		plan.removeAll(); letGo(); finishAct()
		plan = steps(for: trick, asked: true)
		return true
	}

	public func come(to p: CGPoint) {
		if isCaged { events.append(.refused); cage?.shake(1); return }
		wake(); plan.removeAll(); letGo(); finishAct()
		if let l = landing(near: p) { plan = [.fly(CGPoint(x: clampX(p.x, l), y: l.y))] }
	}

	public func hold(_ i: Item?) { item = i }

	// MARK: The cage

	static let cageTricks: Set<Trick> = [.dance, .wave, .spin, .jump, .flap, .sing, .preen, .sleep, .sit, .look]

	public func fetchCage() {
		guard cage == nil else { return }
		let s = world.screen(near: pos), x = pos.x + (pos.x > s.midX ? -1 : 1) * size.width * 2.2
		cage = Cage(base: CGPoint(x: x, y: min(pos.y + size.height, s.maxY - size.height * 2)), scale: size.width / CGFloat(OwlArt.bodyWidth))
	}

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
		let total = min(dt, 0.25)
		guard total > 0, !isAway else { return }
		if state == .dragged { dragStep(total) }
		// Steps must be equal, or his tilt flickers.
		let n = max(1, Int((total * 60).rounded(.up)))
		for _ in 0..<n where !isAway { step(total / Double(n)) }
	}

	private func step(_ dt: Double) {
		clock += dt; t += dt
		cage?.step(dt, world)
		stretch += (1 - stretch) * CGFloat(min(1, dt * 14))
		switch state {
		case .standing: stand(dt)
		case .walking(let x): walk(to: x, dt)
		case .flying: fly(dt)
		case .climbing(let w): climb(w, dt)
		case .falling: fall(dt)
		case .tumbling: tumble(dt)
		case .dragged: break
		case .dizzy:
			emit(every: 0.5, .stars)
			if t > dizzyFor { enter(.standing); restUntil = clock + 1 }
		case .acting(let a): act(a)
		case .hanging(let id): hang(id, dt)
		}
		if isCaged { sitInCage(); return }
		if isAway || (state == .flying && flight?.free == true) { return }
		switch state {
		case .dragged, .hanging: break
		default:
			let s = world.screen(near: pos)
			
			let slack: CGFloat = state == .flying ? size.width * 2 : -size.width / 2
			if pos.x < s.minX - slack { pos.x = s.minX - slack; vel.dx = abs(vel.dx) * 0.6 }
			if pos.x > s.maxX + slack { pos.x = s.maxX + slack; vel.dx = -abs(vel.dx) * 0.6 }
			if pos.y < s.minY { pos.y = s.minY }
			if pos.y > s.maxY - size.height { pos.y = s.maxY - size.height; vel.dy = min(0, vel.dy) }
		}
	}

	private func enter(_ s: State) {
		state = s; t = 0; emitAt = 0
		if s != .tumbling && s != .flying { rotation = 0 }
	}

	private func wake() {
		if isAsleep { events.append(.wokeUp) }
	}

	private func finishAct() {
		if case .acting = state { enter(.standing) }
		if case .walking = state { enter(.standing) }
		restUntil = clock
		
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

	private func takeOff(to p: CGPoint, exit: Bool = false) {
		let d = hypot(p.x - pos.x, p.y - pos.y)
		guard d > 4 else {
			if state == .flying { flight = nil; pos = p; settle() }
			return
		}
		let s = world.screen(near: pos), dx = p.x - pos.x, dy = p.y - pos.y
		let lift = min(130, 24 + d * 0.16), top = max(s.maxY - size.height, pos.y, p.y)
		
		let c1 = CGPoint(x: pos.x + dx * 0.18, y: min(top, pos.y + lift + max(0, dy) * 0.55))
		let c2 = CGPoint(x: p.x - dx * 0.28, y: min(top, p.y + lift * 0.75 + max(0, -dy) * 0.3))
		let length = (hypot(c1.x - pos.x, c1.y - pos.y) + hypot(c2.x - c1.x, c2.y - c1.y) + hypot(p.x - c2.x, p.y - c2.y) + d) / 2
		flight = Flight(from: pos, c1: c1, c2: c2, to: p, time: max(exit ? 1 : 0.6, Double(length / (exit ? 640 : 470))), window: ground(at: p)?.id, exit: exit, free: exit)
		ledge = nil; stretch = 1.2; wingbeat = 0; effort = 1
		events.append(.dust)
		enter(.flying)
	}

	private func pace(_ u: Double) -> Double {
		let a = 0.22, b = 0.38, top = 1 / (1 - (a + b) / 2)
		if u < a { return top * u * u / (2 * a) }
		if u < 1 - b { return top * (u - a / 2) }
		return 1 - top * (1 - u) * (1 - u) / (2 * b)
	}

	private func fly(_ dt: Double) {
		guard let f = flight else { enter(.falling); return }
		let u = min(1, t / f.time), p = f.at(pace(u)), before = f.at(pace(max(0, u - dt / f.time)))
		vel = CGVector(dx: (p.x - before.x) / CGFloat(dt), dy: (p.y - before.y) / CGFloat(dt))

		let climbing = max(-1, min(1, Double(vel.dy / 260))), landing = u > 0.8 ? (u - 0.8) / 0.2 : 0
		let want = max(landing, min(1, 0.55 + climbing * 0.8))
		effort += (max(0, want) - effort) * (1 - exp(-dt * 8))
		wingbeat += dt * (2.6 + 2.6 * effort)

		let bob = -cos(2 * .pi * (wingbeat - 0.125)) * effort * sin(.pi * u)
		pos = CGPoint(x: p.x, y: p.y + size.height * 0.04 * CGFloat(bob))

		let way: CGFloat = f.to.x > f.from.x ? 1 : -1
		let speedy = max(-1, min(1, vel.dx / 620))
		let lean = -speedy * 0.3 + (abs(f.to.x - f.from.x) > size.width ? way * 0.16 * CGFloat(sin(.pi * landing)) : 0)
		rotation += (lean * CGFloat(1 - landing * landing) - rotation) * CGFloat(1 - exp(-dt * 11))
		if f.exit && (u >= 1 || outOfSight(pos)) {
			flight = nil; vel = .zero; isAway = true
			return
		}
		if u >= 1 {
			flight = nil; vel = .zero
			pos = f.to
			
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
		pos.y += size.height * CGFloat(dt) * 0.8 * CGFloat(1 + sin(t * 9))
		if pos.y < now.y0 { pos.y = now.y0 }
		if pos.y >= now.y1 {
			pos.y = now.y1
			takeOff(to: CGPoint(x: now.x + (now.onLeft ? 1 : -1) * size.width * 0.5, y: now.y1))
		}
	}

	private func fall(_ dt: Double) {
		vel.dy = max(-size.height * 3.4, vel.dy - 1100 * CGFloat(dt))
		vel.dx *= CGFloat(1 - dt * 1.5)
		move(dt)
	}

	private func tumble(_ dt: Double) {
		vel.dy -= 1500 * CGFloat(dt)
		rotation -= vel.dx / 45 * CGFloat(dt)
		move(dt)
	}

	private func move(_ dt: Double) {
		let y0 = pos.y
		pos.x += vel.dx * CGFloat(dt); pos.y += vel.dy * CGFloat(dt)
		guard vel.dy <= 0 else { return }
		let hit = world.ledges.filter { y0 >= $0.y - 1 && pos.y <= $0.y && pos.x >= $0.x0 - 4 && pos.x <= $0.x1 + 4 }.max { $0.y < $1.y }
		guard let l = hit ?? floorBelowScreen() else { return }
		pos.y = l.y; ledge = l
		let hard = state == .tumbling
		if hard && vel.dy < -650 {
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
		
		if let b = world.frames[World.dockID], b.width >= b.height, let d = world.ledges.first(where: { $0.kind == .dock && pos.x >= $0.x0 && pos.x <= $0.x1 && s.contains(CGPoint(x: $0.mid, y: $0.y)) }) { return d }
		return world.ledges.first { $0.kind == .floor && $0.y == s.minY && pos.x >= $0.x0 - 6 && pos.x <= $0.x1 + 6 }
	}

	private func dragStep(_ dt: Double) {
		let to = CGPoint(x: dragTarget.x + dragOffset.dx, y: dragTarget.y + dragOffset.dy)
		let v = CGVector(dx: (to.x - pos.x) / CGFloat(dt), dy: (to.y - pos.y) / CGFloat(dt))
		let k = CGFloat(1 - exp(-dt * 17))
		vel.dx += (v.dx - vel.dx) * k; vel.dy += (v.dy - vel.dy) * k
		pos = to
		rotation += (max(-0.7, min(0.7, -vel.dx / 1400)) - rotation) * CGFloat(1 - exp(-dt * 13))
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

	@discardableResult private func supported() -> Bool {
		if isCaged { return true }
		if let l = ground(at: pos) { ledge = l; return true }
		ledge = nil; plan.removeAll(); vel = .zero
		enter(.falling)
		return false
	}

	private func rideAlong(from old: World) {
		cage?.ride(from: old, to: world)
		if case .hanging(let id) = state {
			guard let a = old.frames[id], let b = world.frames[id] else { return }
			hangX += b.minX - a.minX; hangY += b.maxY - a.maxY
			swing -= (b.minX - a.minX) / size.height * 0.7
			return
		}
		
		if state == .flying, let id = flight?.window, let a = old.frames[id], let b = world.frames[id] {
			let dx = b.minX - a.minX, dy = b.maxY - a.maxY
			flight?.to.x += dx; flight?.to.y += dy; flight?.c2.x += dx; flight?.c2.y += dy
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
			let others = world.ledges.filter { $0 != l && $0.width >= size.width && screen.contains(CGPoint(x: $0.mid, y: $0.y)) }
			guard let to = others.randomElement(using: &rng) ?? l else { return [] }
			return [.fly(spot(on: to)), .wait(1)]
		case .climb:
			let near = world.walls.filter { screen.contains(CGPoint(x: $0.x, y: $0.y1 - 1)) }
			guard let w = near.randomElement(using: &rng) else { return steps(for: .fly) }
			let start = CGPoint(x: w.x + (w.onLeft ? -1 : 1) * size.width * 0.42, y: max(w.y0, w.y1 - 420))
			
			if w.id == World.dockID, let f = l, f.kind == .floor, w.y0 <= f.y + 3, (pos.x < w.x) == w.onLeft { return [.walk(start.x), .climb(w), .wait(1)] }
			return [.fly(start), .climb(w), .wait(1)]
		case .fetch:
			let side = Bool.random(using: &rng), home = pos
			let out = CGPoint(x: side ? screen.maxX + size.width * 1.8 : screen.minX - size.width * 1.8, y: screen.midY)
			let i: Item = [.letter, .twig, .leaf, .mouse].randomElement(using: &rng)!
			return [.fly(out), .take(i), .fly(home), .show, .wait(1), .drop]
		case .hang:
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
				if case .open(let dx, let dy) = p.eyes { p.eyes = .open(dx: -dx, dy: -dy) }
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
			let wing: Wing = effort < 0.28 ? .out : [.up, .out, .down, .out][Int(wingbeat * 4) % 4]
			let tucked = flight.map { t < $0.time * 0.8 } ?? true
			p.left = wing; p.right = wing; p.footL = tucked ? 1 : 0; p.footR = p.footL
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

	private func idleEyes(_ p: inout Pose) {
		let c = clock.truncatingRemainder(dividingBy: 3.7)
		if c < 0.13 { p.eyes = .closed; return }
		let dx = cursor.x - pos.x, dy = cursor.y - (pos.y + size.height * 0.7)
		p.eyes = .open(dx: abs(dx) < 40 ? 0 : (dx > 0 ? 1 : -1), dy: abs(dy) < 60 ? 0 : (dy > 0 ? -1 : 1))
	}
}
