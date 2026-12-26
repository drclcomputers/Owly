import Foundation

// The owl is drawn from small ASCII layers (body, wings, eyes, feet, item) that are
// composited per pose. To redesign him, edit the grids below: one character = one pixel.
//
//   .  transparent     K  outline        B  feathers       D  dark feathers
//   H  highlight       L  face / belly   S  belly speckle  W  eye white
//   E  iris            P  pupil          O  beak / feet    Q  beak shade
//   R  blush           M  mouth          1-4 item colours

public enum OwlTheme: String, CaseIterable, Sendable {
    case barn = "Barn", snowy = "Snowy", midnight = "Midnight", mint = "Mint"

    /// Maps a grid character to 0xRRGGBB.
    func color(_ c: UInt8) -> UInt32? {
        switch Character(UnicodeScalar(c)) {
        case ".": return nil
        case "K": return [0x3B2321, 0x3D4663, 0x15122E, 0x17403D][index]
        case "B": return [0xA9683C, 0xE9EEF7, 0x5A4FA3, 0x4FB79A][index]
        case "D": return [0x7C4630, 0xB4C0DA, 0x3E357C, 0x2F8877][index]
        case "H": return [0xCB8A54, 0xFFFFFF, 0x7F74CC, 0x82D8BD][index]
        case "L": return [0xF7E2BC, 0xFFFFFF, 0xD9D2F7, 0xF4F7DF][index]
        case "S": return [0xD9A56F, 0xC5D0E6, 0xA69BE0, 0xB4D9B8][index]
        case "W": return 0xFFFFFF
        case "E": return [0xF5A623, 0x4FA7E8, 0xFFD34D, 0xFF9F5A][index]
        case "P": return 0x1C1420
        case "O": return 0xF28C28
        case "Q": return 0xC4641A
        case "R": return 0xF29A8E
        case "M": return 0x8E2F3C
        case "1": return 0xFFFFFF
        case "2": return 0xE5484D
        case "3": return 0x8B5E34
        case "4": return 0x5FB34A
        case "5": return 0xB9C4D6
        case "Y": return 0xF2C14E      // brass
        case "y": return 0xB9812B
        default: return nil
        }
    }
    private var index: Int { OwlTheme.allCases.firstIndex(of: self)! }
}

public enum Eyes: Hashable, Sendable {
    case open(dx: Int, dy: Int)
    case wide, closed, happy, squint, dizzy(Int)
}

public enum Wing: Hashable, Sendable { case folded, up, out, down, hip }

public enum Item: String, CaseIterable, Hashable, Sendable { case letter, twig, leaf, mouse, file }

/// Everything needed to draw one frame.
public struct Pose: Hashable, Sendable {
    public var eyes: Eyes = .open(dx: 0, dy: 0)
    public var left: Wing = .folded
    public var right: Wing = .folded
    public var footL = 0          // how many pixels the foot is lifted
    public var footR = 0
    public var bodyDrop = 0       // body lowered onto the feet (sitting, bobbing)
    public var headDrop = 0
    public var headShift = 0
    public var headBack = false   // back of the head (owls can do that)
    public var bodyBack = false
    public var beakOpen = false
    public var blush = false
    public var item: Item? = nil
    public init() {}
}

public struct Bitmap: Sendable {
    public let width: Int, height: Int
    public private(set) var px: [UInt8]
    static let clear = UInt8(ascii: ".")

    public init(width: Int, height: Int) {
        self.width = width; self.height = height
        px = Array(repeating: Bitmap.clear, count: width * height)
    }

    public init(rows: [String]) {
        self.init(width: rows.map(\.count).max() ?? 0, height: rows.count)
        for (y, r) in rows.enumerated() { for (x, c) in r.utf8.enumerated() { px[y * width + x] = c } }
    }

    public func at(_ x: Int, _ y: Int) -> UInt8 {
        guard x >= 0, y >= 0, x < width, y < height else { return Bitmap.clear }
        return px[y * width + x]
    }
    /// Between the left and right edges of whatever is drawn on this row (so gaps between bars count).
    public func covers(_ x: Int, _ y: Int) -> Bool {
        guard x >= 0, x < width, y >= 0, y < height else { return false }
        return (0...x).contains { isOpaque($0, y) } && (x..<width).contains { isOpaque($0, y) }
    }
    public func isOpaque(_ x: Int, _ y: Int) -> Bool { at(x, y) != Bitmap.clear }

    mutating func set(_ x: Int, _ y: Int, _ c: UInt8) {
        guard x >= 0, y >= 0, x < width, y < height, c != Bitmap.clear else { return }
        px[y * width + x] = c
    }

    mutating func stamp(_ rows: [String], x: Int, y: Int, mirrored: Bool = false) {
        let w = rows.map(\.count).max() ?? 0
        for (j, r) in rows.enumerated() {
            for (i, c) in r.utf8.enumerated() { set(x + (mirrored ? w - 1 - i : i), y + j, c) }
        }
    }

    /// Premultiplied RGBA, top row first.
    public func rgba(_ theme: OwlTheme) -> [UInt8] {
        var table = [UInt32?](repeating: nil, count: 256)
        for i in 0..<256 { table[i] = theme.color(UInt8(i)) }
        var out = [UInt8](); out.reserveCapacity(px.count * 4)
        for c in px {
            if let v = table[Int(c)] {
                out += [UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255), 255]
            } else { out += [0, 0, 0, 0] }
        }
        return out
    }
}

public enum OwlArt {
    public static let width = 48, height = 40
    /// Feet touch the bottom edge of the canvas. The body is this big, in pixels:
    public static let bodyWidth = 24, bodyHeight = 27

    static let ox = 12, headY = 13, bodyY = 26   // where layers sit on the canvas

    // Left halves; the right half is mirrored.
    static let headFront = [
        "..KK........",
        ".KBBK.......",
        ".KBHBKKKKKKK",
        ".KBBHHBBBBBD",
        ".KBBBBBBBBBD",
        "KBBBLLLLLBBB",
        "KBBLLLLLLLBB",
        "KBLLLLLLLLLB",
        "KBLLLLLLLLLB",
        "KBLLLLLLLLLL",
        "KBLLLLLLLLLL",
        "KBBLLLLLLLLL",
        ".KBBLLLLLLLB",
        ".KBBBLLLLBBB",
    ]
    static let headBack = [
        "..KK........",
        ".KBBK.......",
        ".KBHBKKKKKKK",
        ".KBBHHBBBBBB",
        ".KBBBBBBBBBB",
        "KBBBBBBDBBBB",
        "KBBBBBBBBBBB",
        "KBBDBBBBBBDB",
        "KBBBBBBBBBBB",
        "KBBBBBDBBBBB",
        "KBBBBBBBBBBB",
        "KBBBDBBBBBDB",
        ".KBBBBBBBBBB",
        ".KBBBBBDBBBB",
    ]
    static let bodyFront = [
        ".KBBBBBBBBBB",
        "KBBBBBLLLLLL",
        "KBBBBLLLLLLL",
        "KBBBBLLSLLLS",
        "KBBBBLLLLLLL",
        "KBBBBLLLLSLL",
        "KBBBBLLLLLLL",
        ".KBBBBLSLLLS",
        ".KBBBBLLLLLL",
        "..KKBBBLLLLL",
        "....KKKKKKKK",
    ]
    static let bodyBack = [
        ".KBBBBBBBBBB",
        "KBBBBBBBBBBB",
        "KBBBBDBBBDBB",
        "KBBBBBBBBBBB",
        "KBBBBBBDBBBD",
        "KBBBBBBBBBBB",
        "KBBBBDBBBDBB",
        ".KBBBBBBBBBB",
        ".KBBBBBBDDDD",
        "..KKBBBBDDDD",
        "....KKKKDDDD",
    ]

    // Left wings; x is relative to the body's left edge, y to the body's top.
    static let wings: [Wing: (x: Int, y: Int, rows: [String])] = [
        .folded: (-1, 1, [
            "..KK..",
            ".KDDK.",
            "KDDDDK",
            "KDDDDK",
            "KDHDDK",
            "KDDDDK",
            "KDDDK.",
            ".KDDK.",
            "..KK..",
        ]),
        .hip: (-4, 1, [
            "....KK..",
            "..KKDDK.",
            ".KDDDDDK",
            "KDDHKDDK",
            "KDDK.KDK",
            "KDDDKDDK",
            ".KKDDDK.",
            "...KKK..",
        ]),
        .out: (-11, -1, [
            ".KKK...KKKKK...",
            "KDDDKKKDDDDDKK.",
            "KDHDDDDDDDDDDDK",
            "KDDHHHDDDDDDDDK",
            ".KDDDDDDDDDDDDK",
            ".KDDKDDDDDDDDK.",
            "..KK.KDDKDDDK..",
            "......KK.KKK...",
        ]),
        .up: (-10, -11, [
            "..KK..........",
            ".KDDK.........",
            ".KDHDK.KK.....",
            "KDDHDDKDDK....",
            "KDDDHDDDDDK...",
            ".KDDHDDDDDK...",
            ".KDDDHDDDDDK..",
            "..KDDHDDDDDK..",
            "..KKDDHDDDDDK.",
            "...KDDDDDDDDK.",
            "....KDDDDDDDDK",
            ".....KKDDDDDDK",
            ".......KDDDDK.",
            "........KKKK..",
        ]),
        .down: (-9, 1, [
            ".......KKKK.",
            ".....KKDDDDK",
            "...KKDDDDDDK",
            "..KDDDHDDDDK",
            ".KDDDHDDDDDK",
            "KDDDHDDDDDK.",
            "KDDHDDDDDK..",
            "KDDDDDDKK...",
            ".KDDKDDK....",
            "..KK.KK.....",
        ]),
    ]

    static let foot = [".OO.", "OOOO", "O.OO"]

    static let items: [Item: [String]] = [
        .letter: ["KKKKKKKKK", "K1K111K1K", "K11K2K11K", "K1112111K", "K1111111K", "KKKKKKKKK"],
        .twig: ["........44.", "......4344.", "33333333333", "...3.......", "..44......."],
        .leaf: ["...444...", ".4444444.", "344444444", ".4444444.", "...444..."],
        .mouse: [".KK..KKKK..", "K2KKK5555K.", ".KK55555P5K", "...K555555K", "....KKKKKK."],
        .file: ["KKKKKK.", "K111KKK", "K1K1111", "K11111K", "K1KK11K", "K11111K", "K1KKK1K", "KKKKKKK"],
    ]

    public static func render(_ p: Pose) -> Bitmap {
        var b = Bitmap(width: width, height: height)
        let by = bodyY + p.bodyDrop, hy = headY + p.bodyDrop + p.headDrop, hx = ox + p.headShift

        // Wings held out sit behind the body; folded ones are drawn on top.
        func wing(_ w: Wing, right: Bool) {
            guard let g = wings[w] else { return }
            let gw = g.rows[0].count
            let x = right ? ox + bodyWidth - g.x - gw : ox + g.x
            b.stamp(g.rows, x: x, y: by + g.y, mirrored: right)
        }
        let behind: Set<Wing> = [.out, .up, .down]
        if behind.contains(p.left) { wing(p.left, right: false) }
        if behind.contains(p.right) { wing(p.right, right: true) }

        b.stamp(foot, x: ox + 6, y: height - 3 - p.footL)
        b.stamp(foot, x: ox + 14, y: height - 3 - p.footR, mirrored: true)

        let body = p.bodyBack ? bodyBack : bodyFront
        b.stamp(body, x: ox, y: by); b.stamp(body, x: ox + 12, y: by, mirrored: true)
        if !behind.contains(p.left) { wing(p.left, right: false) }
        if !behind.contains(p.right) { wing(p.right, right: true) }

        let head = p.headBack ? headBack : headFront
        b.stamp(head, x: hx, y: hy); b.stamp(head, x: hx + 12, y: hy, mirrored: true)
        if !p.headBack { face(&b, p, hx, hy) }
        return b
    }

    private static func face(_ b: inout Bitmap, _ p: Pose, _ hx: Int, _ hy: Int) {
        let ey = hy + 5
        for (n, ex) in [hx + 3, hx + 14].enumerated() {   // each eye is 7x7
            switch p.eyes {
            case .open(let dx, let dy):
                eyeball(&b, ex, ey)
                let ix = ex + 2 + max(-1, min(1, dx)), iy = ey + 2 + max(-1, min(1, dy))
                b.stamp(["PPP", "PPP", "PPP"], x: ix, y: iy)
                b.set(ix, iy, UInt8(ascii: "W"))
            case .wide:
                eyeball(&b, ex, ey)
                b.stamp(["PP", "PP"], x: ex + 3 - n, y: ey + 2)
            case .closed:
                b.stamp(["K.....K", ".KKKKK."], x: ex, y: ey + 3)
            case .happy:
                b.stamp([".KKKKK.", "KK...KK"], x: ex, y: ey + 3)
            case .squint:
                b.stamp(["KK....", "..KKK.", "....KK", "..KKK.", "KK...."], x: ex, y: ey + 1, mirrored: n == 1)
            case .dizzy(let f):
                eyeball(&b, ex, ey, iris: false)
                let a = ["PPPP.", "P...P", "P.P.P", "P.PPP", "P...."]
                let c = ["....P", "PPP.P", "P.P.P", "P...P", ".PPPP"]
                b.stamp(f % 2 == 0 ? a : c, x: ex + 1, y: ey + 1)
            }
        }
        if p.blush {
            b.stamp(["RR"], x: hx + 2, y: hy + 12); b.stamp(["RR"], x: hx + 20, y: hy + 12)
        }
        if let it = p.item, let g = items[it] {
            b.stamp(g, x: hx + 12 - g[0].count / 2, y: hy + 12)
            b.stamp(["OOOO", ".QQ."], x: hx + 10, y: hy + 10)
        } else if p.beakOpen {
            b.stamp(["OOOO", "OMMO", "OMMO", ".QQ."], x: hx + 10, y: hy + 10)
        } else {
            b.stamp(["OOOO", "OOOQ", ".OQ."], x: hx + 10, y: hy + 10)
        }
    }

    private static func eyeball(_ b: inout Bitmap, _ x: Int, _ y: Int, iris: Bool = true) {
        b.stamp([".KKKKK.", "KWWWWWK", "KWWWWWK", "KWWWWWK", "KWWWWWK", "KWWWWWK", ".KKKKK."], x: x, y: y)
        if iris { b.stamp(["EEEEE", "EEEEE", "EEEEE", "EEEEE", ".EEE."], x: x + 1, y: y + 1) }
    }

    /// Head-only glyph for the menu bar (single colour, eyes knocked out).
    public static let menuGlyph = Bitmap(rows: [
        "KK............KK",
        "KKKK........KKKK",
        "KKKKKKKKKKKKKKKK",
        "KKKKKKKKKKKKKKKK",
        "KKK....KK....KKK",
        "KK......K.....KK",
        "KK..KK..K.KK..KK",
        "KK..KK..K.KK..KK",
        "KK......K.....KK",
        "KKK....KK....KKK",
        "KKKKKKK..KKKKKKK",
        "KKKKKKK..KKKKKKK",
        ".KKKKKKKKKKKKKK.",
        "..KKKKKKKKKKKK..",
    ])
}
