// SPDX-License-Identifier: GPL-2.0-or-later
//
// Keyboard and mouse prompts in the game's two picture styles: worn grey print on dark keys.
// The flashlight's prompt for an Xbox controller is drawn the same way.
import AppKit

/// Three grey layers, top row first: the body of a key, its lines and letters, and a light fill.
private final class Drawing {
    let width, height: Int
    private let layers: [CGContext]

    init(_ width: Int, _ height: Int, _ draw: (Drawing) -> Void) {
        self.width = width
        self.height = height
        layers = (0..<3).map { _ in
            let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            c.setFillColor(gray: 0, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
            c.translateBy(x: 0, y: CGFloat(height))
            c.scaleBy(x: 1, y: -1)
            c.setFillColor(gray: 1, alpha: 1)
            c.setStrokeColor(gray: 1, alpha: 1)
            c.setLineJoin(.round)
            c.setLineCap(.round)
            return c
        }
        draw(self)
    }

    /// Body, line and fill at a pixel, 0...255.
    func callAsFunction(_ x: Int, _ y: Int) -> (body: Int, line: Int, fill: Int) {
        let v = layers.map { Int($0.data!.load(fromByteOffset: y * width + x, as: UInt8.self)) }
        return (v[0], v[1], v[2])
    }

    func shape(_ p: CGPath, _ lineWidth: CGFloat) {
        layers[0].addPath(p)
        layers[0].fillPath()
        line(p, lineWidth)
    }

    func line(_ p: CGPath, _ lineWidth: CGFloat) {
        layers[1].setLineWidth(lineWidth)
        layers[1].addPath(p)
        layers[1].strokePath()
    }

    func text(_ s: String, _ cx: CGFloat, _ cy: CGFloat, _ size: CGFloat) {
        let font = NSFont(name: dinName, size: size) ?? .boldSystemFont(ofSize: size), c = layers[1]
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white]))
        let b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        c.textPosition = CGPoint(x: cx - b.midX, y: cy + b.midY)
        CTLineDraw(l, c)
    }

    func key(_ s: String, _ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ size: CGFloat, _ lineWidth: CGFloat, _ radius: CGFloat) {
        shape(CGPath(roundedRect: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h), cornerWidth: radius, cornerHeight: radius, transform: nil), lineWidth)
        text(s, cx, cy, size)
    }

    enum Button { case none, left, right }

    func mouse(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ lineWidth: CGFloat, _ button: Button) {
        let q = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h), r = w * 0.46, split = q.minY + h * 0.42
        shape(CGPath(roundedRect: q, cornerWidth: r, cornerHeight: r, transform: nil), lineWidth)
        if button != .none {
            let g = lineWidth * 1.35, c = layers[2]
            c.saveGState()
            c.addPath(CGPath(roundedRect: q.insetBy(dx: g, dy: g), cornerWidth: max(1, r - g), cornerHeight: max(1, r - g), transform: nil))
            c.clip()
            c.fill(button == .left ? CGRect(x: q.minX, y: q.minY, width: w / 2 - g * 0.75, height: h * 0.42 - g * 0.75)
                : CGRect(x: cx + g * 0.75, y: q.minY, width: w / 2, height: h * 0.42 - g * 0.75))
            c.restoreGState()
        }
        let m = CGMutablePath()
        m.move(to: CGPoint(x: cx, y: q.minY))
        m.addLine(to: CGPoint(x: cx, y: split))
        m.move(to: CGPoint(x: q.minX, y: split))
        m.addLine(to: CGPoint(x: q.maxX, y: split))
        line(m, lineWidth * 0.8)
    }

    func arrow(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ n: CGFloat) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x + dx * n, y: y))
        p.addLine(to: CGPoint(x: x, y: y + dx * n))
        p.addLine(to: CGPoint(x: x, y: y - dx * n))
        p.closeSubpath()
        for c in layers[0...1] { c.addPath(p); c.fillPath() }
    }

    func wasd(_ cx: CGFloat, _ cy: CGFloat, _ k: CGFloat, _ gap: CGFloat, _ size: CGFloat, _ lineWidth: CGFloat, _ radius: CGFloat) {
        let s = k + gap
        for (t, x, y) in [("W", cx, cy - s / 2), ("A", cx - s, cy + s / 2), ("S", cx, cy + s / 2), ("D", cx + s, cy + s / 2)] { key(t, x, y, k, k, size, lineWidth, radius) }
    }
}

/// A box blur of the given radius, twice; `rows` are of equal length.
private func blur(_ rows: [[Double]], _ radius: Int) -> [[Double]] {
    func pass(_ rows: [[Double]]) -> [[Double]] {
        rows.map { row in
            var sums = [0.0]
            for v in row { sums.append(sums.last! + v) }
            return row.indices.map { (sums[min(row.count, $0 + radius + 1)] - sums[max(0, $0 - radius)]) / Double(2 * radius + 1) }
        }
    }
    func turned(_ rows: [[Double]]) -> [[Double]] { rows[0].indices.map { x in rows.map { $0[x] } } }
    return (0..<2).reduce(rows) { m, _ in turned(pass(turned(pass(m)))) }
}

struct PCButtons {
    private var random = SeededRandom(11)
    private static let ink = [190.0, 186, 176]

    private struct Worn {
        let drawing: Drawing
        let grain, fine, broad: Noise
        let shadow: [[Double]]

        func callAsFunction(_ x: Int, _ y: Int) -> (body: Double, line: Double, fill: Double, wear: Double, broad: Double, fine: Double, shadow: Double) {
            let p = drawing(x, y), k = grain(x, y) * 0.6 + fine(x, y) * 0.4
            return (Double(p.body) / 255, Double(p.line) / 255, Double(p.fill) / 255, k > 0.72 ? 0.45 : k > 0.63 ? 0.8 : 1, broad(x, y), fine(x, y), shadow[y][x])
        }
    }

    private mutating func worn(_ d: Drawing, scale: Int, shadow: Int) -> Worn {
        func noise(_ cell: Int) -> Noise { Noise(cell: cell, columns: d.width / cell + 3, rows: d.height / cell + 3, &random) }
        let a = noise(max(2, 5 / scale)), b = noise(scale == 1 ? 2 : 1), c = noise(max(3, 11 / scale))
        let body = (0..<d.height).map { y in (0..<d.width).map { Double(d($0, y).body) / 255 } }
        return Worn(drawing: d, grain: a, fine: b, broad: c, shadow: blur(body, shadow))
    }

    /// The gameplay prompts by file name, and the menu sheet.
    static func draw(gameplay original: (String) throws -> Picture, menu: [UInt8]) throws -> (pictures: [(String, Picture)], menu: [UInt8]) {
        _ = try dinFont(12)
        var b = PCButtons()
        return try b.draw(original, menu)
    }

    /// A gameplay prompt: its colour and its cover.
    private mutating func print(_ d: Drawing, _ colour: String, _ cover: String) -> [(String, Picture)] {
        let at = worn(d, scale: 1, shadow: 3)
        var c = Picture(d.width, d.height), t = c
        for y in 0..<d.height {
            for x in 0..<d.width {
                let p = at(x, y), k = max(p.line, p.fill * 0.88) * p.wear, body = p.body * (188 + 34 * p.broad + 14 * p.fine)
                c[x, y] = RGB(roundEven(Self.ink[0] * k), roundEven(Self.ink[1] * k), roundEven(Self.ink[2] * k))
                let v = max(body, p.shadow * 95)
                t[x, y] = RGB(repeating: roundEven(min(255, v + (255 - v) * max(p.line, p.fill) * (0.55 + 0.45 * p.wear))))
            }
        }
        return [(colour + ".tga", c.flipped), (cover + ".tga", t.flipped)]
    }

    /// Shaking an Xbox controller, which has no motion sensors: View held with the right stick pressed in. The
    /// game shows the two pictures in turn.
    static func xboxShake() -> [(String, Picture)] {
        var b = PCButtons()
        return ["001", "002"].flatMap { n -> [(String, Picture)] in
            let d = Drawing(128, 64) { p in
                p.key("VIEW", 30, 32, 54, 36, 20, 2.6, 8)
                let plus = CGMutablePath()
                plus.move(to: CGPoint(x: 62, y: 32))
                plus.addLine(to: CGPoint(x: 72, y: 32))
                plus.move(to: CGPoint(x: 67, y: 27))
                plus.addLine(to: CGPoint(x: 67, y: 37))
                p.line(plus, 2.8)
                p.shape(CGPath(ellipseIn: CGRect(x: 76, y: 12, width: 40, height: 40), transform: nil), 2.6)
                p.text("RS", 96, 32, 21)
                if n == "002" {
                    for (radius, half) in [(CGFloat(24.5), CGFloat(0.5)), (29, 0.55)] {
                        let a = CGMutablePath()
                        for middle in [-CGFloat.pi / 4, .pi / 4] {
                            a.move(to: CGPoint(x: 96 + radius * cos(middle - half), y: 32 + radius * sin(middle - half)))
                            a.addArc(center: CGPoint(x: 96, y: 32), radius: radius, startAngle: middle - half, endAngle: middle + half, clockwise: false)
                        }
                        p.line(a, 2.2)
                    }
                }
            }
            return b.print(d, "controller-slap-\(n)-color", "controller-slap-\(n)-trans")
        }
    }

    private mutating func draw(_ original: (String) throws -> Picture, _ menu: [UInt8]) throws -> ([(String, Picture)], [UInt8]) {
        var out: [(String, Picture)] = []
        func key(_ s: String, _ w: CGFloat = 74, _ h: CGFloat = 74, _ size: CGFloat = 50, _ radius: CGFloat = 13) -> Drawing {
            Drawing(128, 128) { $0.key(s, 64, 64, w, h, size, 3.2, radius) }
        }
        let shake = Drawing(128, 64) { p in
            p.key("G", 64, 34, 44, 44, 30, 2.6, 8)
            for d in [CGFloat(-1), 1] {
                for i in 0..<2 {
                    let x = 64 + d * (30 + CGFloat(i) * 8), a = CGMutablePath()
                    a.move(to: CGPoint(x: x, y: 24 - CGFloat(i) * 4))
                    a.addQuadCurve(to: CGPoint(x: x, y: 44 + CGFloat(i) * 4), control: CGPoint(x: x + d * 6, y: 34))
                    p.line(a, 2.6)
                }
            }
        }
        for (d, colour, cover) in [
            (key("SPACE", 114, 54, 33, 12), "x-button-color", "x-button-trans"),
            (key("C"), "circle-button-color", "circle-button-trans"),
            (key("F"), "square-button-color", "button02-square-trans"),
            (key("E"), "triangle-button-color", "button-triangle-trans"),
            (key("SHIFT", 114, 54, 33, 12), "button02-l1-color", "button02-l1-trans"),
            (key("TAB", 96, 58, 37, 12), "button02-r1-color", "button02-r1-trans"),
            (Drawing(128, 128) { $0.mouse(64, 64, 60, 86, 3.2, .right) }, "button02-l2-color", "button02-l2-trans"),
            (Drawing(128, 128) { $0.mouse(64, 64, 60, 86, 3.2, .left) }, "button02-r2-color", "button02-r2-trans"),
            (key("V"), "button-l3-color", "button-l3-trans"),
            (Drawing(128, 128) { $0.wasd(64, 64, 36, 5, 25, 2.6, 7) }, "l3-button-color", "l3-button-trans"),
            (Drawing(128, 64) { $0.key("G", 64, 30, 44, 44, 30, 2.6, 8) }, "controller-slap-001-color", "controller-slap-001-trans"),
            (shake, "controller-slap-002-color", "controller-slap-002-trans"),
        ] {
            out += print(d, colour, cover)
        }

        // The D-pad keeps the game's picture and gets the number keys: left 1, right 2, up 3, down 4.
        let name = "icons-dpad-color.tga"
        var pad = try original(name).flipped
        guard pad.width == 512, pad.height == 256 else { throw ModError("the picture \(name) has an unknown size") }
        numbers(Drawing(512, 256) { p in
            for i in 0..<7 {
                let x = CGFloat(i % 4 * 128) + 65, y = CGFloat(i / 4 * 128) + 63.5
                for (s, a, b) in [("1", x - 36, y), ("3", x, y - 34), ("4", x, y + 34), ("2", x + 36, y)] { p.text(s, a, b, 24) }
            }
        }, scale: 1, get: { pad[$0, $1] }, set: { pad[$0, $1] = $2 })
        out.append((name, pad.flipped))
        return (out, try drawMenu(menu))
    }

    /// Numbers over a D-pad, dark on its lit arms; the arms' own marks around them fade.
    private mutating func numbers(_ d: Drawing, scale: Int, get: (Int, Int) -> RGB, set: (Int, Int, RGB) -> Void) {
        let cell = max(2, 5 / scale), a = Noise(cell: cell, columns: d.width / cell + 3, rows: d.height / cell + 3, &random)
        let lit = blur((0..<d.height).map { y in (0..<d.width).map { Double(get($0, y).max()) } }, 6 / scale)
        let near = blur((0..<d.height).map { y in (0..<d.width).map { Double(d($0, y).line) / 255 } }, max(1, 3 / scale))
        func mix(_ p: RGB, _ to: [Double], _ f: Double) -> RGB { RGB(roundEven(Double(p.x) + (to[0] - Double(p.x)) * f), roundEven(Double(p.y) + (to[1] - Double(p.y)) * f), roundEven(Double(p.z) + (to[2] - Double(p.z)) * f)) }
        for y in 0..<d.height {
            for x in 0..<d.width {
                let l = Double(d(x, y).line) / 255, bright = lit[y][x] > 75
                if bright, near[y][x] > 0 { set(x, y, mix(get(x, y), [176, 172, 163], min(1, near[y][x] * 3))) }
                if l > 0 { set(x, y, mix(get(x, y), bright ? [16, 16, 18] : Self.ink, l * (bright ? 1 : a(x, y) > 0.72 ? 0.7 : 1))) }
            }
        }
    }

    private mutating func drawMenu(_ original: [UInt8]) throws -> [UInt8] {
        var s = try MenuSheet(original)
        numbers(Drawing(MenuSheet.width, MenuSheet.height) { p in
            for (x, y) in [(0, 0), (75, 0), (150, 0), (0, 75), (75, 75)] as [(CGFloat, CGFloat)] {
                let a = x + 37.7, b = y + 36.5
                for (t, i, j) in [("1", a - 19.3, b), ("3", a, b - 18.8), ("4", a, b + 19), ("2", a + 19, b)] { p.text(t, i, j, 15) }
            }
        }, scale: 2, get: { s[$0, $1].rgb }, set: { s[$0, $1] = ($2, s[$0, $1].alpha) })

        let at = worn(Drawing(MenuSheet.width, MenuSheet.height) { p in
            p.key("C", 182, 107, 44, 44, 33, 2, 8)
            p.key("F", 32, 182, 44, 44, 33, 2, 8)
            p.key("E", 96, 182, 44, 44, 33, 2, 8)
            p.key("SPACE", 159.5, 182, 58, 33, 18.8, 2.2, 7)
            p.key("ESC", 224, 171, 52, 36, 23, 2.2, 7)
            p.key("V", 177, 243, 44, 44, 33, 2, 8)
            p.key("T", 29, 301, 44, 44, 33, 2, 8)
            p.mouse(198, 299, 33, 46, 2.4, .left)
            p.mouse(28, 357, 33, 46, 2.4, .right)
            p.key("Q", 98, 411.5, 40, 40, 27, 2, 8)
            p.key("TAB", 27.5, 461.5, 48, 34, 18.5, 2.2, 7)
            p.key("SHIFT", 82.5, 461.5, 52, 34, 16, 2.2, 7)
            p.wasd(37, 243, 20.5, 3, 14.5, 1.6, 5)
            p.wasd(177, 409.5, 20.5, 3, 14.5, 1.6, 5)
            p.mouse(111, 243, 28, 40, 2.2, .none)
            p.arrow(86, 243, -1, 5)
            p.arrow(136, 243, 1, 5)
        }, scale: 2, shadow: 2)
        for (cx, cy, w, h) in [(150, 75, 64, 64), (0, 150, 64, 64), (64, 150, 64, 64), (128, 150, 64, 64), (192, 139, 64, 64), (148, 214, 58, 58), (0, 272, 58, 58), (170, 272, 56, 55),
                               (0, 330, 56, 55), (56, 385, 84, 53), (0, 440, 55, 43), (55, 440, 55, 43), (0, 214, 74, 58), (74, 214, 74, 58), (140, 383, 74, 53)] {
            for y in cy..<cy + h {
                for x in cx..<min(MenuSheet.width, cx + w) {
                    let p = at(x, y), k = max(p.line, p.fill * 0.9) * (0.55 + 0.45 * p.wear)
                    let c = zip([20.0, 20, 24], [222.0, 219, 209]).map { b, i -> Int in
                        let body = b + 10 * p.broad + 8 * p.fine * (b / 20)
                        return roundEven(body + (i - body) * k)
                    }
                    let a = max(p.body * (232 + 14 * p.broad), p.shadow * 110)
                    s[x, y] = (RGB(c[0], c[1], c[2]), roundEven(a + (255 - a) * max(p.line, p.fill)))
                }
            }
        }
        return s.data
    }
}

/// The menus' button sheet, symbol3_00.tga: 256 x 512 with alpha.
struct MenuSheet {
    static let width = 256, height = 512
    private(set) var data: [UInt8]

    init(_ data: [UInt8]) throws {
        let s = try Sheet(data, "symbol3_00.tga")
        guard s.width == Self.width, s.height == Self.height else { throw ModError("symbol3_00.tga has an unknown size") }
        self.data = data
    }

    subscript(x: Int, y: Int) -> (rgb: RGB, alpha: Int) {
        get {
            let i = 18 + (y * Self.width + x) * 4
            return (RGB(Int(data[i + 2]), Int(data[i + 1]), Int(data[i])), Int(data[i + 3]))
        }
        set {
            let i = 18 + (y * Self.width + x) * 4
            data.replaceSubrange(i..<i + 4, with: [newValue.rgb.z, newValue.rgb.y, newValue.rgb.x, newValue.alpha].map { UInt8($0) })
        }
    }
}
