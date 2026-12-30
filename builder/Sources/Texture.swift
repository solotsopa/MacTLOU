// SPDX-License-Identifier: GPL-2.0-or-later
//
// The button pictures inside the game's .pak files: finding them, decoding and encoding
// BC1 (colour) and BC4 (one channel) blocks in the PS4's 8x8 block tiling, with all their mip levels.
import Foundation

typealias RGB = SIMD3<Int>

struct Picture {
    let width, height: Int
    var pixels: [RGB]

    init(_ width: Int, _ height: Int, _ fill: RGB = .zero) {
        self.width = width
        self.height = height
        pixels = Array(repeating: fill, count: width * height)
    }

    subscript(x: Int, y: Int) -> RGB {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    /// The game stores pictures bottom row first.
    var flipped: Picture {
        var p = self
        for y in 0..<height { for x in 0..<width { p[x, height - 1 - y] = self[x, y] } }
        return p
    }

    var half: Picture {
        var p = Picture(max(1, width / 2), max(1, height / 2))
        for y in 0..<p.height {
            for x in 0..<p.width {
                let x1 = min(width - 1, 2 * x + 1), y1 = min(height - 1, 2 * y + 1)
                let s = self[min(width - 1, 2 * x), min(height - 1, 2 * y)] &+ self[x1, min(height - 1, 2 * y)]
                    &+ self[min(width - 1, 2 * x), y1] &+ self[x1, y1]
                p[x, y] = RGB(roundEven(Double(s.x) / 4), roundEven(Double(s.y) / 4), roundEven(Double(s.z) / 4))
            }
        }
        return p
    }
}

struct TextureRecord {
    static let bc1 = 71, bc4 = 80
    let offset, size, format, mips, width, height: Int

    var blockBytes: Int { 8 }

    /// Per mip level: offset, width and height in blocks, and the width in blocks with padding.
    var levels: [(offset: Int, columns: Int, rows: Int, pitch: Int)] {
        var o = 0
        return (0..<mips).map { m in
            let columns = (max(1, width >> m) + 3) / 4, rows = (max(1, height >> m) + 3) / 4
            let pitch = (columns + 7) / 8 * 8, l = (o, columns, rows, pitch)
            o += pitch * ((rows + 7) / 8 * 8) * blockBytes
            return l
        }
    }

    private static let order: [Int] = (0..<64).map { i in
        (0..<3).reduce(0) { $0 | ((i % 8) >> $1 & 1) << (2 * $1) | ((i / 8) >> $1 & 1) << (2 * $1 + 1) }
    }

    private func position(_ level: (offset: Int, columns: Int, rows: Int, pitch: Int), _ x: Int, _ y: Int) -> Int {
        level.offset + ((y / 8) * (level.pitch / 8) + x / 8) * 64 * blockBytes + Self.order[y % 8 * 8 + x % 8] * blockBytes
    }

    func check(_ name: String) throws {
        guard format == Self.bc1 || format == Self.bc4, (1...14).contains(mips), (1...4096).contains(width), (1...4096).contains(height),
              let last = levels.last, last.offset + last.pitch * ((last.rows + 7) / 8 * 8) * blockBytes == size
        else { throw ModError("the picture \(name) has an unknown format") }
    }

    /// The largest mip level, bottom row first like the data.
    func decode(_ data: ArraySlice<UInt8>) -> Picture {
        let level = levels[0], base = data.startIndex
        var p = Picture(width, height)
        for y in 0..<level.rows {
            for x in 0..<level.columns {
                let q = base + position(level, x, y), px = format == Self.bc1 ? decodeBC1(data[q..<q + 8]) : decodeBC4(data[q..<q + 8])
                for i in 0..<16 where x * 4 + i % 4 < width && y * 4 + i / 4 < height { p[x * 4 + i % 4, y * 4 + i / 4] = px[i] }
            }
        }
        return p
    }

    /// `old` with every mip level drawn again from `picture`; padding stays as it was.
    func encode(_ picture: Picture, over old: [UInt8]) throws -> [UInt8] {
        var p = picture, out = old
        while p.width > width { p = p.half }
        guard p.width == width, p.height == height else { throw ModError("a button picture has another shape than in the known release") }
        for level in levels {
            for y in 0..<level.rows {
                for x in 0..<level.columns {
                    let px = (0..<16).map { p[min(p.width - 1, x * 4 + $0 % 4), min(p.height - 1, y * 4 + $0 / 4)] }
                    let q = position(level, x, y)
                    out.replaceSubrange(q..<q + 8, with: format == Self.bc1 ? encodeBC1(px) : encodeBC4(px.map(\.x)))
                }
            }
            p = p.half
        }
        return out
    }
}

private func rgb565(_ c: Int) -> RGB { RGB((c >> 11) * 255 / 31, (c >> 5 & 63) * 255 / 63, (c & 31) * 255 / 31) }

private func decodeBC1(_ s: ArraySlice<UInt8>) -> [RGB] {
    let b = Array(s), c0 = b.le16(0), c1 = b.le16(2), v = b.le32(4), a = rgb565(c0), z = rgb565(c1)
    let p = c0 > c1 ? [a, z, (a &* 2 &+ z) / 3, (a &+ z &* 2) / 3] : [a, z, (a &+ z) / 2, RGB.zero]
    return (0..<16).map { p[v >> (2 * $0) & 3] }
}

private func decodeBC4(_ s: ArraySlice<UInt8>) -> [RGB] {
    let b = Array(s), a = Int(b[0]), z = Int(b[1]), v = b.le32(2) | b.le16(6) << 32
    let p = a > z ? [a, z] + (1...6).map { ((7 - $0) * a + $0 * z) / 7 } : [a, z] + (1...4).map { ((5 - $0) * a + $0 * z) / 5 } + [0, 255]
    return (0..<16).map { RGB(repeating: p[v >> (3 * $0) & 7]) }
}

func encodeBC4(_ v: [Int]) -> [UInt8] {
    let a = v.max()!, z = v.min()!
    if a == z { return [UInt8(a), UInt8(z), 0, 0, 0, 0, 0, 0] }
    let p = [a, z] + (1...6).map { ((7 - $0) * a + $0 * z) / 7 }
    var q = 0
    for (i, x) in v.enumerated() { q |= (0..<8).min { abs(p[$0] - x) < abs(p[$1] - x) }! << (3 * i) }
    return [UInt8(a), UInt8(z)] + (0..<6).map { UInt8(truncatingIfNeeded: q >> (8 * $0)) }
}

func encodeBC1(_ v: [RGB]) -> [UInt8] {
    func distance(_ a: RGB, _ b: RGB) -> Int { let d = a &- b; return (d &* d).wrappedSum() }
    func pack(_ c: [Double]) -> Int {
        min(31, roundEven(c[0] * 31 / 255)) << 11 | min(63, roundEven(c[1] * 63 / 255)) << 5 | min(31, roundEven(c[2] * 31 / 255))
    }
    func bytes(_ c0: Int, _ c1: Int, _ q: Int) -> [UInt8] {
        [c0, c0 >> 8, c1, c1 >> 8, q, q >> 8, q >> 16, q >> 24].map { UInt8(truncatingIfNeeded: $0) }
    }
    var lo = v[0], hi = v[0]
    for c in v where c.wrappedSum() < lo.wrappedSum() { lo = c }
    for c in v where distance(c, lo) > distance(hi, lo) { hi = c }
    var best: (error: Int, data: [UInt8])?
    for s in [0, 0.08] {
        let a = (0..<3).map { Double(hi[$0]) + Double(lo[$0] - hi[$0]) * s }, b = (0..<3).map { Double(lo[$0]) + Double(hi[$0] - lo[$0]) * s }
        let c0 = max(pack(a), pack(b)), c1 = min(pack(a), pack(b))
        if c0 == c1 { best = best ?? (0, bytes(c0, c1, 0)); continue }
        let p0 = rgb565(c0), p1 = rgb565(c1), p = [p0, p1, (p0 &* 2 &+ p1) / 3, (p0 &+ p1 &* 2) / 3]
        var q = 0, error = 0
        for (i, x) in v.enumerated() {
            let k = (0..<4).min { distance(p[$0], x) < distance(p[$1], x) }!
            q |= k << (2 * i)
            error += distance(p[k], x)
        }
        if best == nil || error < best!.error { best = (error, bytes(c0, c1, q)) }
    }
    return best!.data
}

/// Finds the texture records in the head of a .pak: a path, with the picture's description before it.
func textureRecords(_ d: [UInt8]) -> [String: TextureRecord] {
    let prefix = Data("z:/t1ps4/build/main/common/texture1/".utf8), data = Data(d)
    var found: [String: TextureRecord] = [:], from = 0
    while let r = data.range(of: prefix, in: from..<data.count) {
        from = r.upperBound
        guard r.lowerBound >= 0x38, let end = d[r.upperBound...].firstIndex(of: 0), end - r.upperBound < 512 else { continue }
        let path = String(decoding: d[r.upperBound..<end], as: UTF8.self)
        guard path.hasSuffix(".ndb"), let slash = path.lastIndex(of: "/") else { continue }
        let s = r.lowerBound
        found[String(path[..<slash])] = TextureRecord(offset: d.le64(s - 0x38), size: d.le32(s - 0x30), format: d.le32(s - 0x24),
                                                      mips: d.le32(s - 0x1c), width: d.le32(s - 0x18), height: d.le32(s - 0x14))
    }
    return found
}
