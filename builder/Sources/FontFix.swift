// SPDX-License-Identifier: GPL-2.0-or-later
//
// With Greek, Russian, Czech or Turkish the game takes all its text from a second font sheet. That sheet is
// labelled DIN like the normal one, but holds Arial, so English text changes its look and width too.
// This builds the second sheet again: letters of the normal sheet where it has them, the others in DIN Alternate.
import Foundation

struct BitmapFont {
    struct Char { let x, y, width, height, xOffset, yOffset, advance, channel: Int }
    var chars: [Int: Char] = [:]
    var kernings: [[Int]] = []

    init(_ data: [UInt8]) throws {
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let numbers = line.split(separator: " ").dropFirst().compactMap { part -> (Substring, Int)? in
                guard let eq = part.firstIndex(of: "="), let v = Int(part[part.index(after: eq)...]) else { return nil }
                return (part[..<eq], v)
            }
            if line.hasPrefix("char ") {
                let v = Dictionary(numbers.map { (String($0.0), $0.1) }, uniquingKeysWith: { $1 })
                guard let id = v["id"], let x = v["x"], let y = v["y"], let w = v["width"], let h = v["height"], let xo = v["xoffset"],
                      let yo = v["yoffset"], let a = v["xadvance"], let c = [1: 0, 2: 1, 4: 2, 8: 3][v["chnl"] ?? 0]
                else { throw ModError("a game font has an unknown layout") }
                chars[id] = Char(x: x, y: y, width: w, height: h, xOffset: xo, yOffset: yo, advance: a, channel: c)
            } else if line.hasPrefix("kerning "), numbers.count == 3 {
                kernings.append(numbers.map(\.1))
            }
        }
        guard !chars.isEmpty else { throw ModError("a game font has an unknown layout") }
    }
}

/// An uncompressed 32-bit TGA, top row first.
struct Sheet {
    var data: [UInt8]
    let width, height: Int

    init(_ data: [UInt8], _ name: String) throws {
        guard data.count > 18, data[0] == 0, data[2] == 2, data[16] == 32, data.count >= 18 + data.le16(12) * data.le16(14) * 4 else {
            throw ModError("\(name) has an unknown format")
        }
        self.data = data
        width = data.le16(12)
        height = data.le16(14)
    }

    func at(_ x: Int, _ y: Int) -> Int { 18 + (y * width + x) * 4 }

    func cell(_ c: BitmapFont.Char) throws -> [[UInt8]] {
        guard c.x >= 0, c.y >= 0, c.x + c.width <= width, c.y + c.height <= height else { throw ModError("a game font has a letter outside of its sheet") }
        return (0..<c.height).map { y in (0..<c.width).map { data[at(c.x + $0, c.y + y) + c.channel] } }
    }
}

enum FontFix {
    /// Letters of the second sheet that look like one of the normal sheet.
    private static let twins: [Int: Int] = {
        var t = Dictionary(uniqueKeysWithValues: zip("ΑΒΕΖΗΙΚΜΝΟΡΤΥΧο".unicodeScalars, "ABEZHIKMNOPTYXo".unicodeScalars).map { (Int($0.value), Int($1.value)) })
        t[903] = 183
        t[8210] = 8211
        return t
    }()

    /// Whether the second font already has the normal English letters, as in an app made earlier.
    static func isFixed(main: [UInt8], second: [UInt8]) throws -> Bool {
        let normal = try BitmapFont(main), other = try BitmapFont(second)
        func measures(_ f: BitmapFont, _ id: Int) -> [Int]? { f.chars[id].map { [$0.width, $0.height, $0.xOffset, $0.yOffset, $0.advance] } }
        return (Array(65...90) + Array(97...122)).allSatisfy { measures(normal, $0) != nil && measures(normal, $0) == measures(other, $0) }
    }

    static func build(main: [UInt8], mainSheet: [UInt8], second: [UInt8], secondSheet: [UInt8]) throws -> (font: [UInt8], sheet: [UInt8]) {
        let normal = try BitmapFont(main), old = try BitmapFont(second)
        let normalSheet = try Sheet(mainSheet, "main_0.tga"), oldSheet = try Sheet(secondSheet, "russian_00.tga"), din = try dinFont(32)
        let ids = Set(old.chars.keys).union(normal.chars.keys).sorted()

        var cells: [Int: (ink: [[UInt8]], x: Int, y: Int, advance: Int)] = [:]
        for id in ids {
            if let c = normal.chars[id] ?? twins[id].flatMap({ normal.chars[$0] }) {
                cells[id] = (try normalSheet.cell(c), c.xOffset, c.yOffset, c.advance)
            } else if let g = UInt32(exactly: id).flatMap({ drawGlyph(din, $0) }) {
                guard g.width > 0 else { cells[id] = (Array(repeating: Array(repeating: 0, count: 8), count: 8), 0, 20, roundEven(g.advance)); continue }
                let pad = 4
                var ink = Array(repeating: [UInt8](repeating: 0, count: g.width + 2 * pad), count: g.height + 2 * pad)
                for y in 0..<g.height { for x in 0..<g.width { ink[y + pad][x + pad] = g.ink[y * g.width + x] } }
                cells[id] = (ink, g.x - pad, 30 + g.y - pad, roundEven(g.advance))
            } else if let c = old.chars[id] { // not in DIN Alternate: the old picture stays
                cells[id] = (try oldSheet.cell(c), c.xOffset, c.yOffset - 1, c.advance)
            }
        }

        // Pack the letters, tallest first, into the four channels of the sheet.
        var sheet = oldSheet, place: [Int: (channel: Int, x: Int, y: Int)] = [:], channel = 0, x = 0, y = 0, row = 0
        for i in 18..<18 + sheet.width * sheet.height * 4 { sheet.data[i] = 0 }
        let order = cells.keys.sorted { a, b in
            let p = cells[a]!.ink, q = cells[b]!.ink
            return (-p.count, -p[0].count, a) < (-q.count, -q[0].count, b)
        }
        for id in order {
            let ink = cells[id]!.ink, h = ink.count, w = ink[0].count
            if x + w > sheet.width { x = 0; y += row; row = 0 }
            if y + h > sheet.height { channel += 1; x = 0; y = 0; row = 0 }
            guard channel < 4 else { throw ModError("the letters do not fit into the game's font sheet") }
            if row == 0 { row = h }
            for j in 0..<h { for i in 0..<w { sheet.data[sheet.at(x + i, y + j) + channel] = ink[j][i] } }
            place[id] = (channel, x, y)
            x += w
        }

        // Kerning: the normal font's own pairs, then the same pairs for Greek letters of the same shape.
        let own = normal.kernings.filter { cells[$0[0]] != nil && cells[$0[1]] != nil }
        var seen = Set(own.map { [$0[0], $0[1]] }), alike: [Int: [Int]] = [:], extra: [[Int]] = []
        func scalars(_ s: String) -> [Int] { s.unicodeScalars.map { Int($0.value) } }
        for (a, b) in twins.sorted(by: { twinOrder($0.key) < twinOrder($1.key) }) { alike[b, default: []].append(a) }
        for (letter, more) in [("A", "ΛΔ"), ("o", "αςσφωόώ"), ("T", "Γ"), ("v", "ν")] { alike[scalars(letter)[0], default: []] += scalars(more) }
        for k in normal.kernings {
            for a in (alike[k[0]] ?? []) + (k[0] < 65 ? [k[0]] : []) {
                for b in (alike[k[1]] ?? []) + (k[1] < 65 ? [k[1]] : []) where seen.insert([a, b]).inserted { extra.append([a, b, k[2]]) }
            }
        }
        let latin = own.filter { $0[0] < 128 && $0[1] < 128 }, others = own.filter { !($0[0] < 128 && $0[1] < 128) }
        let pairs = latin + extra + others

        var lines = ["info face=\"DIN Mittelschrift LT W1G\" size=38 bold=0 italic=0 charset=\"\" unicode=1 stretchH=100 smooth=1 aa=1 padding=4,4,4,4 spacing=0,0 outline=0",
                     "common lineHeight=38 base=30 scaleW=\(sheet.width) scaleH=\(sheet.height) pages=1 packed=1 alphaChnl=0 redChnl=0 greenChnl=0 blueChnl=0",
                     "page id=0 file=\"russian_00.tga\"", "chars count=\(ids.count)"]
        for id in ids {
            guard let c = cells[id], let p = place[id] else { throw ModError("a game font has a letter without a picture") }
            lines.append("char id=\(id) x=\(p.x) y=\(p.y) width=\(c.ink[0].count) height=\(c.ink.count) xoffset=\(c.x) yoffset=\(c.y) xadvance=\(c.advance) page=0 chnl=\(1 << p.channel)")
        }
        // The file keeps its length: as many pairs as fit, then spaces.
        func text(_ n: Int) -> [UInt8] {
            let k = pairs.prefix(n).sorted { ($0[0], $0[1], $0[2]) < ($1[0], $1[1], $1[2]) }.map { "kerning first=\($0[0]) second=\($0[1]) amount=\($0[2])" }
            return Array(((lines + ["kernings count=\(n)"] + k).joined(separator: "\r\n") + "\r\n").utf8)
        }
        var n = min(779, pairs.count), out = text(n)
        while out.count > second.count {
            guard n > 0 else { throw ModError("the new font table does not fit into the game's file") }
            n -= 1
            out = text(n)
        }
        let missing = second.count - out.count
        out += missing >= 2 ? [UInt8](repeating: 32, count: missing - 2) + [13, 10] : [UInt8](repeating: 32, count: missing)
        return (out, sheet.data)
    }

    /// The order of the pairs decides which ones are dropped when the table is full.
    private static func twinOrder(_ id: Int) -> Int {
        Array("ΑΒΕΖΗΙΚΜΝΟΡΤΥΧο".unicodeScalars).firstIndex { Int($0.value) == id } ?? 100 + id
    }
}
