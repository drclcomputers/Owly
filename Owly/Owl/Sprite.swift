// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import Foundation

// The owl is drawn from small ASCII layers (body, wings, eyes, feet, item) that are
// composited per pose. To redesign him, edit the grids below: one character = one pixel.
//
//   .  transparent     K  outline        B  feathers       D  dark feathers
//   H  highlight       L  face / belly   S  belly speckle  W  eye white
//   E  iris            P  pupil          O  beak / feet    Q  beak shade
//   R  blush           M  mouth          1-4 item colours

public enum OwlTheme: String, CaseIterable, Sendable {
	case cardinal = "Cardinal", barn = "Barn", canary = "Canary", forest = "Forest",
		 bluebird = "Bluebird", indigo = "Indigo", midnight = "Midnight", snowy = "Snowy", mint = "Mint",
		 pink = "Pink", gray = "Gray", dark = "Dark"

	private var palette: (outline: UInt32, feathers: UInt32, dark: UInt32, light: UInt32, belly: UInt32, speckle: UInt32, iris: UInt32) {
		switch self {
		case .cardinal: (0x3A1220, 0xCB3740, 0x8E2233, 0xEE716A, 0xFBE0CF, 0xE3A493, 0xF7C948)
		case .barn:     (0x3B2321, 0xA9683C, 0x7C4630, 0xCB8A54, 0xF7E2BC, 0xD9A56F, 0xF5A623)
		case .canary:   (0x4A3512, 0xEDBE35, 0xB98717, 0xFFE07A, 0xFFF8DC, 0xE8CF8C, 0x4C9F70)
		case .forest:   (0x14301B, 0x4A9A48, 0x2C6A35, 0x85C46B, 0xEEF5D4, 0xB5CF94, 0xF5B82E)
		case .bluebird: (0x14284A, 0x3D8ADB, 0x2659A3, 0x82BCF4, 0xE3F0FC, 0xA6C6E8, 0xF7A93B)
		case .indigo:   (0x10113A, 0x343CA6, 0x222872, 0x656FD6, 0xD6DAF7, 0x989FDD, 0xFFCB45)
		case .midnight: (0x15122E, 0x5A4FA3, 0x3E357C, 0x7F74CC, 0xD9D2F7, 0xA69BE0, 0xFFD34D)
		case .snowy:    (0x3D4663, 0xE9EEF7, 0xB4C0DA, 0xFFFFFF, 0xFFFFFF, 0xC5D0E6, 0x4FA7E8)
		case .mint:     (0x17403D, 0x4FB79A, 0x2F8877, 0x82D8BD, 0xF4F7DF, 0xB4D9B8, 0xFF9F5A)
		case .pink:     (0x4A1D3A, 0xF283B2, 0xCB5489, 0xFFB5D3, 0xFFF0F5, 0xF5C3D8, 0x7A5CD6)
		case .gray:     (0x2A2D33, 0x8A9099, 0x636973, 0xB4BAC3, 0xECEEF1, 0xC3C8CF, 0xF5B82E)
		case .dark:     (0x0B0C10, 0x2D303B, 0x1B1D25, 0x565C6E, 0x6B7185, 0x4B5061, 0x5CE1E6)
		}
	}

	func color(_ c: UInt8) -> UInt32? {
		switch Character(UnicodeScalar(c)) {
		case ".": return nil
		case "K": return palette.outline
		case "B": return palette.feathers
		case "D": return palette.dark
		case "H": return palette.light
		case "L": return palette.belly
		case "S": return palette.speckle
		case "E": return palette.iris
		case "W": return 0xFFFFFF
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
		case "Y": return 0xF2C14E
		case "y": return 0xB9812B
		default: return nil
		}
	}
}

public enum Eyes: Hashable, Sendable {
	case open(dx: Int, dy: Int)
	case wide, closed, happy, squint, dizzy(Int)
}

public enum Wing: Hashable, Sendable { case folded, up, out, down, hip }

public enum Item: String, CaseIterable, Hashable, Sendable { case letter, twig, leaf, mouse, file }

public struct Pose: Hashable, Sendable {
	public var eyes: Eyes = .open(dx: 0, dy: 0)
	public var left: Wing = .folded
	public var right: Wing = .folded
	public var footL = 0          // how many pixels the foot is lifted
	public var footR = 0
	public var bodyDrop = 0       // body lowered onto the feet
	public var headDrop = 0
	public var headShift = 0
	public var headBack = false   // back of the head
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
	public static let bodyWidth = 24, bodyHeight = 27

	static let ox = 12, headY = 13, bodyY = 26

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
		for (n, ex) in [hx + 3, hx + 14].enumerated() {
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
