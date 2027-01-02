// SPDX-License-Identifier: GPL-2.0-or-later
//
// Xbox prompts made from the game's own button pictures: the PlayStation symbol is wiped off
// with the wear around it, and a letter goes on top.
import AppKit

enum XboxButtons {
    static let a = [92.0, 190, 92], b = [226.0, 48, 66], x = [74.0, 132, 214], y = [222.0, 178, 58]

    static func draw(gameplay original: (String) throws -> Picture, menu: [UInt8]) throws -> (pictures: [(String, Picture)], menu: [UInt8]) {
        _ = try dinFont(12)
        var g = Gameplay()
        for (colour, cover, letter, tint) in [("x-button-color", "x-button-trans", "A", a), ("circle-button-color", "circle-button-trans", "B", b),
                                              ("square-button-color", "button02-square-trans", "X", x), ("triangle-button-color", "button-triangle-trans", "Y", y)] {
            try g.make(original, colour + ".tga", cover + ".tga", letter, 57, tint, .round(34))
        }
        for (key, letters) in [("l1", "LB"), ("r1", "RB")] { try g.make(original, "button02-\(key)-color.tga", "button02-\(key)-trans.tga", letters, 32, nil, .box(5, bottom: 5)) }
        for (key, letters) in [("l2", "LT"), ("r2", "RT")] { try g.make(original, "button02-\(key)-color.tga", "button02-\(key)-trans.tga", letters, 33, nil, .box(5, bottom: 16), dy: -4) }
        try g.make(original, "button-l3-color.tga", "button-l3-trans.tga", "LS", 46, nil, .round(36))
        return (g.out + PCButtons.xboxShake(), try Menu.draw(menu))
    }

    private struct Gameplay {
        enum Face { case round(Double), box(Int, bottom: Int) }

        var random = SeededRandom(7)
        var out: [(String, Picture)] = []
        private static let side = 128

        /// Letters centred on a point, with sub-pixel placement; 0...1.
        private func mask(_ s: String, _ size: Double, _ cx: Double, _ cy: Double) throws -> [Double] {
            let font = try dinFont(size), n = Self.side
            var pen = 0.0, placed: [(x: Double, glyph: Glyph)] = []
            for u in s.unicodeScalars {
                guard let g = drawGlyph(font, u.value) else { throw ModError("DIN Alternate has no \(u)") }
                placed.append((pen + Double(g.x), g))
                pen += g.advance
            }
            let left = placed.map(\.x).min()!, right = placed.map { $0.x + Double($0.glyph.width) }.max()!
            let top = placed.map(\.glyph.y).min()!, bottom = placed.map { $0.glyph.y + $0.glyph.height }.max()!
            let fx = cx - (left + right) / 2, fy = cy - Double(top + bottom) / 2
            var m = [Double](repeating: 0, count: n * n)
            for (px, g) in placed {
                for yy in 0..<g.height {
                    for xx in 0..<g.width where g.ink[yy * g.width + xx] > 0 {
                        let v = Double(g.ink[yy * g.width + xx]) / 255, x = px + Double(xx) + fx, y = Double(g.y + yy) + fy
                        let i = Int(x.rounded(.down)), j = Int(y.rounded(.down)), u = x - Double(i), q = y - Double(j)
                        for (a, b, k) in [(0, 0, (1 - u) * (1 - q)), (1, 0, u * (1 - q)), (0, 1, (1 - u) * q), (1, 1, u * q)] where (0..<n).contains(i + a) && (0..<n).contains(j + b) {
                            m[(j + b) * n + i + a] = min(1, m[(j + b) * n + i + a] + v * k)
                        }
                    }
                }
            }
            return m
        }

        mutating func make(_ original: (String) throws -> Picture, _ colourName: String, _ coverName: String, _ s: String, _ size: Double, _ tint: [Double]?, _ face: Face, dy: Double = 0) throws {
            let n = Self.side, c = try original(colourName).flipped, cover = try original(coverName).flipped
            guard c.width == n, c.height == n, cover.width == n, cover.height == n else { throw ModError("the picture \(colourName) has an unknown size") }
            func t(_ x: Int, _ y: Int) -> Int { cover[x, y].x }
            let all = (0..<n * n).map { (x: $0 % n, y: $0 / n) }, solid = all.filter { t($0.x, $0.y) > 110 }
            guard !solid.isEmpty else { throw ModError("the picture \(coverName) is empty") }
            let x0 = solid.map(\.x).min()!, x1 = solid.map(\.x).max()!, y0 = solid.map(\.y).min()!, y1 = solid.map(\.y).max()!
            let cx = Double(x0 + x1 + 1) / 2, cy = Double(y0 + y1 + 1) / 2
            func inside(_ x: Int, _ y: Int) -> Bool {
                switch face {
                case .round(let r): return hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - cy) < r
                case .box(let m, let bottom): return x0 + m <= x && x <= x1 - m && y0 + m <= y && y <= y1 - bottom
                }
            }
            let area = all.filter { inside($0.x, $0.y) }
            var symbol = Set<Int>()
            for p in area where t(p.x, p.y) > 212 || c[p.x, p.y].max() > 60 { for j in -3...3 { for i in -3...3 { symbol.insert((p.y + j) * n + p.x + i) } } }
            let good = area.filter { !symbol.contains($0.y * n + $0.x) }
            guard good.count >= 18 else { throw ModError("the picture \(coverName) looks different from the known release") }

            var newCover = cover, newColour = c
            for p in area {
                newColour[p.x, p.y] = .zero
                guard symbol.contains(p.y * n + p.x) else { continue }
                let near = good.enumerated().map { (d: ($1.x - p.x) * ($1.x - p.x) + ($1.y - p.y) * ($1.y - p.y), i: $0) }.sorted { ($0.d, $0.i) < ($1.d, $1.i) }.prefix(18).map { good[$0.i] }
                let q = near[random.below(near.count)], r = near[random.below(near.count)]
                newCover[p.x, p.y] = RGB(repeating: (t(q.x, q.y) + t(r.x, r.y)) / 2)
            }
            if let tint {
                for p in all where !inside(p.x, p.y) {
                    let v = Double(newColour[p.x, p.y].max()) / tint.max()!
                    newColour[p.x, p.y] = RGB(min(255, roundEven(tint[0] * v)), min(255, roundEven(tint[1] * v)), min(255, roundEven(tint[2] * v)))
                }
            }
            let ink = tint ?? [190, 186, 176], m = try mask(s, size, cx, cy + dy)
            let grain = Noise(cell: 5, columns: n / 5 + 2, rows: n / 5 + 2, &random), fine = Noise(cell: 2, columns: n / 2 + 2, rows: n / 2 + 2, &random)
            for p in all where m[p.y * n + p.x] > 0 {
                let v = m[p.y * n + p.x], w = grain(p.x, p.y) * 0.6 + fine(p.x, p.y) * 0.4, wear = w > 0.70 ? 0.45 : w > 0.62 ? 0.8 : 1
                let k = Double(newCover[p.x, p.y].x), o = newColour[p.x, p.y]
                newCover[p.x, p.y] = RGB(repeating: roundEven(k + (255 - k) * v * (0.55 + 0.45 * wear)))
                func mix(_ a: Int, _ b: Double) -> Int { roundEven(Double(a) + (b * wear - Double(a)) * v) }
                newColour[p.x, p.y] = RGB(mix(o.x, ink[0]), mix(o.y, ink[1]), mix(o.z, ink[2]))
            }
            out += [(colourName, newColour.flipped), (coverName, newCover.flipped)]
        }
    }

    // The menu sheet.
    private struct Menu {
        typealias Cell = (x: Int, y: Int, w: Int, h: Int)
        typealias Pixel = (r: Double, g: Double, b: Double, a: Double)
        static let W = MenuSheet.width, H = MenuSheet.height

        let source: MenuSheet
        var target: MenuSheet
        var state: UInt64 = 88_172_645_463_325_252

        static func draw(_ data: [UInt8]) throws -> [UInt8] {
            var m = Menu(source: try MenuSheet(data), target: try MenuSheet(data))
            try m.draw()
            return m.target.data
        }

        private mutating func number() -> Int {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Int(state >> 33)
        }

        private func px(_ s: MenuSheet, _ x: Int, _ y: Int) -> Pixel {
            let p = s[x, y]
            return (Double(p.rgb.x), Double(p.rgb.y), Double(p.rgb.z), Double(p.alpha))
        }

        private mutating func put(_ x: Int, _ y: Int, _ p: Pixel) {
            guard (0..<Self.W).contains(x), (0..<Self.H).contains(y) else { return }
            func c(_ v: Double) -> Int { Int(max(0, min(255, v.rounded()))) }
            target[x, y] = (RGB(c(p.r), c(p.g), c(p.b)), c(p.a))
        }

        private mutating func clear(_ c: Cell) { for y in c.y..<c.y + c.h { for x in c.x..<min(Self.W, c.x + c.w) { put(x, y, (0, 0, 0, 0)) } } }

        private func bounds(_ c: Cell) throws -> (cx: Double, cy: Double, x0: Int, y0: Int, x1: Int, y1: Int) {
            var x0 = 999, y0 = 999, x1 = -1, y1 = -1
            for y in c.y..<c.y + c.h { for x in c.x..<min(Self.W, c.x + c.w) where px(source, x, y).a > 200 { x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x); y1 = max(y1, y) } }
            guard x1 >= 0 else { throw ModError("symbol3_00.tga looks different from the known release") }
            return (Double(x0 + x1) / 2, Double(y0 + y1) / 2, x0, y0, x1, y1)
        }

        /// The centre of a round button: a circle fitted to its outer edge.
        private func centre(_ c: Cell) throws -> (Double, Double) {
            let b = try bounds(c)
            var x0 = b.cx, y0 = b.cy
            for _ in 0..<4 {
                var m = [[Double]](repeating: [0, 0, 0, 0], count: 3)
                for k in 0..<180 {
                    let t = Double(k) * Double.pi / 90
                    var r = 30.0
                    while r > 12 {
                        let x = Int((x0 + r * cos(t)).rounded()), y = Int((y0 + r * sin(t)).rounded())
                        if x >= c.x, x < min(Self.W, c.x + c.w), y >= c.y, y < c.y + c.h { let p = px(source, x, y); if p.a > 150, max(p.r, p.g, p.b) > 45 { break } }
                        r -= 0.25
                    }
                    if r <= 18 { continue }
                    let x = x0 + r * cos(t), y = y0 + r * sin(t), v = [x, y, 1.0], q = x * x + y * y
                    for i in 0..<3 { for j in 0..<3 { m[i][j] += v[i] * v[j] }; m[i][3] += v[i] * q }
                }
                for i in 0..<3 {
                    let d = m[i][i]
                    guard d != 0 else { throw ModError("symbol3_00.tga looks different from the known release") }
                    for j in 0..<4 { m[i][j] /= d }
                    for k in 0..<3 where k != i { let f = m[k][i]; for j in 0..<4 { m[k][j] -= f * m[i][j] } }
                }
                x0 = m[0][3] / 2
                y0 = m[1][3] / 2
            }
            return (x0, y0)
        }

        /// Pixels of the symbol take colour and alpha from clean ones close by.
        private mutating func wiped(_ c: Cell, _ inside: (Int, Int) -> Bool) -> [Int: Pixel] {
            var area: [(Int, Int)] = [], symbol = Set<Int>()
            for y in c.y..<c.y + c.h { for x in c.x..<min(Self.W, c.x + c.w) where inside(x, y) { area.append((x, y)) } }
            for (x, y) in area { let p = px(source, x, y); if max(p.r, p.g, p.b) > 66 { for j in -2...2 { for i in -2...2 { symbol.insert((y + j) * Self.W + x + i) } } } }
            let good = area.filter { !symbol.contains($0.1 * Self.W + $0.0) }
            var out: [Int: Pixel] = [:]
            for (x, y) in area where symbol.contains(y * Self.W + x) {
                let near = good.enumerated().map { (d: hypot(Double($1.0 - x), Double($1.1 - y)), i: $0) }.sorted { ($0.d, $0.i) < ($1.d, $1.i) }.prefix(14).map { good[$0.i] }
                if near.isEmpty { continue }
                var s: Pixel = (0, 0, 0, 0)
                for _ in 0..<2 { let q = near[number() % near.count], p = px(source, q.0, q.1); s = (s.r + p.r, s.g + p.g, s.b + p.b, s.a + p.a) }
                out[y * Self.W + x] = (s.r / 2, s.g / 2, s.b / 2, s.a / 2)
            }
            return out
        }

        private mutating func letters(_ s: String, _ cx: Double, _ cy: Double, _ size: Double, _ colour: [Double], glow: Double) {
            let W = Self.W, H = Self.H
            let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            c.translateBy(x: 0, y: CGFloat(H))
            c.scaleBy(x: 1, y: -1)
            let font = NSFont(name: dinName, size: CGFloat(size)) ?? .systemFont(ofSize: CGFloat(size), weight: .medium)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white])), ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            c.textPosition = CGPoint(x: CGFloat(cx) + 0.5 - ink.midX, y: CGFloat(cy) + 0.5 + ink.midY)
            CTLineDraw(line, c)
            let raw = c.data!.bindMemory(to: UInt8.self, capacity: W * H), reach = Int(size * Double(s.count) * 0.5) + 8
            func m(_ x: Int, _ y: Int) -> Double { x < 0 || y < 0 || x >= W || y >= H ? 0 : Double(raw[y * W + x]) / 255 }
            for y in Int(cy) - reach...Int(cy) + reach {
                for x in Int(cx) - reach...Int(cx) + reach where (0..<W).contains(x) && (0..<H).contains(y) {
                    var g = 0.0
                    if glow > 0 { for j in -3...3 { for i in -3...3 { g += m(x + i, y + j) } }; g = min(1, g / 49) * glow }
                    let v = number() % 100, wear = v < 7 ? 0.62 : v < 22 ? 0.84 : 1.0, a = max(m(x, y) * wear, g)
                    if a <= 0.01 { continue }
                    let p = px(target, x, y)
                    if p.a < 60 { continue }
                    put(x, y, (p.r + (colour[0] - p.r) * a, p.g + (colour[1] - p.g) * a, p.b + (colour[2] - p.b) * a, max(p.a, p.a + (255 - p.a) * m(x, y))))
                }
            }
        }

        /// A face button: the ring of `from` in the place of `to`, in its own colour unless it keeps the ring's.
        private mutating func face(_ s: String, from f: Cell, to c: Cell, _ colour: [Double], keep: Bool) throws {
            let b = try centre(f), e = try centre(c), dx = Int((e.0 - b.0).rounded()), dy = Int((e.1 - b.1).rounded()), radius = 18.5
            let clean = wiped(f) { x, y in hypot(Double(x) - b.0, Double(y) - b.1) < radius }
            clear(c)
            for y in f.y..<f.y + f.h {
                for x in f.x..<min(Self.W, f.x + f.w) {
                    var p = px(source, x, y)
                    if p.a == 0 { continue }
                    if hypot(Double(x) - b.0, Double(y) - b.1) < radius {
                        if let q = clean[y * Self.W + x] { p = q }
                    } else if !keep {
                        let v = max(p.r, p.g, p.b), lo = min(p.r, p.g, p.b)
                        if v > 0, (v - lo) / v > 0.25 {
                            let most = colour.max()!, base = lo * 0.5
                            p = (base + (v - base) * colour[0] / most, base + (v - base) * colour[1] / most, base + (v - base) * colour[2] / most, p.a)
                        }
                    }
                    let nx = x + dx, ny = y + dy
                    if nx >= c.x, nx < c.x + c.w, ny >= c.y, ny < c.y + c.h { put(nx, ny, p) }
                }
            }
            letters(s, b.0 + Double(dx), b.1 + Double(dy), 31, colour, glow: 0.35)
        }

        private static let grey = [158.0, 157, 153]

        private mutating func relabel(_ s: String, _ c: Cell, _ size: Double, round: Bool, margin: Int, top: Int = 0, bottom: Int = 0, dy: Double = 0) throws {
            var b = try bounds(c)
            if round { (b.cx, b.cy) = try centre(c) }
            let clean = wiped(c) { x, y in
                round ? hypot(Double(x) - b.cx, Double(y) - b.cy) < Double(margin) : x >= b.x0 + margin && x <= b.x1 - margin && y >= b.y0 + top && y <= b.y1 - bottom
            }
            if s != "VIEW" { for (k, q) in clean { put(k % Self.W, k / Self.W, q) } }
            letters(s, b.cx, b.cy + dy, size, Self.grey, glow: 0)
        }

        private mutating func draw() throws {
            let circle: Cell = (150, 75, 64, 64), square: Cell = (0, 150, 64, 64), triangle: Cell = (64, 150, 64, 64), cross: Cell = (128, 150, 64, 64)
            try face("B", from: circle, to: circle, XboxButtons.b, keep: true)
            try face("X", from: cross, to: square, XboxButtons.x, keep: true)
            try face("Y", from: cross, to: triangle, XboxButtons.y, keep: false)
            try face("A", from: triangle, to: cross, XboxButtons.a, keep: false)
            try relabel("LS", (148, 214, 58, 58), 25, round: true, margin: 19)
            try relabel("RS", (0, 272, 58, 58), 25, round: true, margin: 19)
            try relabel("RT", (170, 272, 56, 55), 22, round: false, margin: 5, top: 5, bottom: 10, dy: -2)
            try relabel("LT", (0, 330, 56, 55), 22, round: false, margin: 5, top: 5, bottom: 10, dy: -2)
            try relabel("RB", (0, 440, 55, 43), 18, round: false, margin: 4, top: 4, bottom: 4)
            try relabel("LB", (55, 440, 55, 43), 18, round: false, margin: 4, top: 4, bottom: 4)
            try relabel("VIEW", (56, 385, 84, 53), 20, round: false, margin: 6, top: 6, bottom: 6)
            try menuKey()
        }

        /// MENU: the shape of the R1 key, wider, over the small Options pill.
        private mutating func menuKey() throws {
            let c: Cell = (192, 139, 64, 64), f: Cell = (0, 440, 55, 43), b = try bounds(f), e = try bounds(c)
            let clean = wiped(f) { x, y in x >= b.x0 + 4 && x <= b.x1 - 4 && y >= b.y0 + 4 && y <= b.y1 - 4 }
            clear(c)
            let w = b.x1 - b.x0 + 1, h = b.y1 - b.y0 + 1, wide = 52, half = w / 2, left = Int(e.cx) - wide / 2, top = Int(e.cy) - h / 2
            guard w > 8, h > 8 else { throw ModError("symbol3_00.tga looks different from the known release") }
            for y in -2..<h + 2 {
                for x in -2..<wide + 2 {
                    let sx = x < half ? b.x0 + x : x >= wide - half ? b.x1 - (wide - 1 - x) : b.x0 + half
                    guard (0..<Self.W).contains(sx) else { continue }
                    var p = px(source, sx, b.y0 + y)
                    if p.a == 0 { continue }
                    if x >= 4, x < wide - 4, y >= 4, y < h - 4 { let k = b.x0 + 4 + (x * 7 + y * 3) % (w - 8); p = clean[(b.y0 + y) * Self.W + k] ?? px(source, k, b.y0 + y) }
                    if left + x >= c.x { put(left + x, top + y, p) }
                }
            }
            letters("MENU", Double(left) + Double(wide - 1) / 2, Double(top) + Double(h - 1) / 2, 16, Self.grey, glow: 0)
        }
    }
}
