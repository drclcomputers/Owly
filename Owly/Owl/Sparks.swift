// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

public enum Spark: Hashable, Sendable {
    case feather, heart, note, star, zed, puff
    public var bitmap: Bitmap {
        switch self {
        case .feather: Bitmap(rows: ["....KK", "..KKBK", ".KBHBK", "KBHBK.", "KHBK..", "HKK..."])
        case .heart: Bitmap(rows: [".22.22.", "2122222", "2222222", ".22222.", "..222..", "...2..."])
        case .note: Bitmap(rows: ["..KKKK", "..K..K", "..K..K", ".KK.KK", "KKKKKK", ".K..K."])
        case .star: Bitmap(rows: ["...O...", "..OOO..", "OOO1OOO", ".OOOOO.", ".OO.OO.", ".O...O."])
        case .zed: Bitmap(rows: ["KKKKK", "K11K.", ".K1K.", ".K11K", "KKKKK"])
        case .puff: Bitmap(rows: [".55.", "5115", "5115", ".55."])
        }
    }
}
