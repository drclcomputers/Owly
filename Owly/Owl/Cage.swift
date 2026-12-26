import Foundation

/// A small brass birdcage. It stands on ledges, or swings from a window's top edge if you hang it there.
public struct Cage: Sendable, Equatable {
    public static let pxWidth = 38, pxHeight = 48, floorPx = 4
    enum Support: Equatable, Sendable { case falling, held, ledge(Int), hook(Int) }

    public var scale: CGFloat
    public private(set) var angle: CGFloat = 0           // radians, counter-clockwise
    private(set) var support = Support.falling
    private var base: CGPoint                            // bottom centre, when standing or falling
    private var ring = CGPoint.zero                      // the ring on top, when hanging or carried
    private var spin: CGFloat = 0, drop: CGFloat = 0, rattle: CGFloat = 0, clock = 0.0
    private var grip = CGVector.zero

    init(base: CGPoint, scale: CGFloat) { self.base = base; self.scale = scale }

    public var size: CGSize { CGSize(width: CGFloat(Cage.pxWidth) * scale, height: CGFloat(Cage.pxHeight) * scale) }
    private var swings: Bool { switch support { case .held, .hook: true; default: false } }
    public var centre: CGPoint {
        let h = size.height / 2
        return swings ? CGPoint(x: ring.x + sin(angle) * h, y: ring.y - cos(angle) * h)
                      : CGPoint(x: base.x + sin(clock * 55) * rattle, y: base.y + h)
    }
    /// Its bounds, ignoring any tilt.
    public var rect: CGRect { CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height) }
    public var isMoving: Bool { support == .falling || support == .held || abs(angle) > 0.01 || abs(spin) > 0.05 || rattle > 0.2 }

    mutating func shake(_ f: CGFloat) { if swings { spin += f } else { rattle = min(6, rattle + abs(f)) } }

    mutating func grab(at p: CGPoint) {
        ring = CGPoint(x: centre.x - sin(angle) * size.height / 2, y: centre.y + cos(angle) * size.height / 2)
        grip = CGVector(dx: ring.x - p.x, dy: ring.y - p.y)
        support = .held
    }

    mutating func drag(to p: CGPoint, on screen: CGRect) {
        guard support == .held else { return }
        let x = max(screen.minX, min(screen.maxX, p.x + grip.dx)), y = max(screen.minY + size.height, min(screen.maxY, p.y + grip.dy))
        angle = max(-1, min(1, angle - (x - ring.x) / size.height * 0.5))
        ring = CGPoint(x: x, y: y)
    }

    mutating func release(in w: World) {
        guard support == .held else { return }
        let near = w.hooks.filter { ring.x >= $0.x0 && ring.x <= $0.x1 && abs($0.y - ring.y) < 30 }.min { abs($0.y - ring.y) < abs($1.y - ring.y) }
        if let h = near { ring.y = h.y; support = .hook(h.id) } else { fall() }
    }

    private mutating func fall() {
        let c = centre
        base = CGPoint(x: c.x, y: c.y - size.height / 2)
        support = .falling; angle = 0; spin = 0; drop = 0
    }

    mutating func step(_ dt: Double, _ w: World) {
        clock += dt
        let d = CGFloat(dt)
        rattle = max(0, rattle - rattle * 5 * d)
        switch support {
        case .held, .hook:
            if case .hook(let id) = support,
               !w.hooks.contains(where: { $0.id == id && abs($0.y - ring.y) < 4 && ring.x >= $0.x0 - 4 && ring.x <= $0.x1 + 4 }) { fall(); return }
            spin += (-28 * sin(angle) - 1.6 * spin) * d
            angle += spin * d
            if abs(angle) > 1.1 { angle = angle > 0 ? 1.1 : -1.1; spin *= -0.3 }
        case .ledge(let id):
            let ok = w.ledges.contains { $0.id == id && abs($0.y - base.y) < 3 && base.x >= $0.x0 - 6 && base.x <= $0.x1 + 6 }
            if !ok { fall() }
        case .falling:
            let s = w.screen(near: base), y0 = base.y
            base.x = max(s.minX + size.width / 2, min(s.maxX - size.width / 2, base.x))
            drop += 1500 * d
            base.y -= drop * d
            let under = w.ledges.filter { base.x >= $0.x0 && base.x <= $0.x1 }
            // The nearest ledge crossed on the way down, or failing that whatever is lowest on this screen.
            let hit = under.filter { y0 >= $0.y - 1 && base.y <= $0.y }.max { $0.y < $1.y }
                ?? (base.y <= s.minY ? under.filter { $0.y >= s.minY && $0.y <= s.maxY }.min { $0.y < $1.y } : nil)
            if let l = hit { base.y = l.y; support = .ledge(l.id); rattle = min(4, drop / 250); drop = 0 }
            else if base.y < s.minY { base.y = s.minY; drop = 0 }
        }
    }

    /// Goes along when the window it stands on or hangs from is moved.
    mutating func ride(from old: World, to new: World) {
        let id: Int
        switch support { case .ledge(let i), .hook(let i): id = i; default: return }
        guard let a = old.frames[id], let b = new.frames[id] else { return }
        let dx = b.minX - a.minX, dy = b.maxY - a.maxY
        if swings { ring.x += dx; ring.y += dy; angle = max(-1, min(1, angle - dx / size.height * 0.5)) } else { base.x += dx; base.y += dy }
    }

    // MARK: Drawing

    public static func render(open: Bool) -> Bitmap {
        var b = Bitmap(width: pxWidth, height: pxHeight)
        let w = pxWidth, h = pxHeight, Y = UInt8(ascii: "Y"), y = UInt8(ascii: "y"), K = UInt8(ascii: "K")
        // Ring
        b.stamp([".KKKK.", "KYYYYK", "KYKKYK", "KYYYYK", ".KKKK."], x: w / 2 - 3, y: 0)
        // Half-width of the cage at each row: a dome, then straight sides.
        func half(_ r: Int) -> Int { let k = Double(max(0, 17 - r)) / 13; return Int((17 * (1 - k * k).squareRoot()).rounded()) }
        for r in 5..<(h - 5) {
            let hw = max(3, half(r)), l = w / 2 - hw, e = w / 2 + hw - 1
            for x in [l, e] { b.set(x, r, K) }
            for x in [l + 1, e - 1] { b.set(x, r, Y) }
            // Bars fan out from the top and stay evenly spaced.
            for i in [1, 2] {
                let dx = Int((Double(hw) * Double(i) / 3).rounded())
                for x in [w / 2 - dx, w / 2 + dx - 1] where !(open && r > 20 && abs(x - w / 2) < 8) { b.set(x, r, i == 1 ? y : Y) }
            }
        }
        for x in 3..<(w - 3) where !open || abs(x * 2 + 1 - w) > 14 { b.set(x, 19, Y); b.set(x, 20, y) }
        if open {
            // The door, swung out to the side
            for r in 21..<(h - 5) { b.set(w / 2 + 7, r, Y); b.set(w / 2 + 10, r, y) }
            for x in (w / 2 + 7)...(w / 2 + 10) { b.set(x, 21, Y); b.set(x, 31, y) }
        }
        // Tray
        for r in (h - 5)..<h {
            for x in 0..<w where !((r == h - 5 || r == h - 1) && (x == 0 || x == w - 1)) {
                let edge = r == h - 5 || r == h - 1 || x == 0 || x == w - 1
                b.set(x, r, edge ? K : r == h - 4 ? Y : y)
            }
        }
        return b
    }
}
