// SPDX-License-Identifier: GPL-2.0-or-later
//
// Letters drawn with DIN Alternate, which comes with macOS and matches the game's own lettering.
import AppKit
import CoreText

struct Glyph {
    let advance: Double
    /// The corner of the ink from the pen position on the baseline, y down.
    let x, y, width, height: Int
    let ink: [UInt8]
}

let dinName = "DINAlternate-Bold"

func dinFont(_ size: Double) throws -> CTFont {
    let f = CTFontCreateWithName(dinName as CFString, size, nil)
    guard CTFontCopyPostScriptName(f) as String == dinName else { throw ModError("the macOS font DIN Alternate is missing") }
    return f
}

/// Draws one letter 8 times larger and averages it down; nil when the font has no such letter.
func drawGlyph(_ font: CTFont, _ scalar: UInt32) -> Glyph? {
    let scale = 8, box = 96, originX = 32, baseline = 60, side = box * scale
    guard let u = UnicodeScalar(scalar) else { return nil }
    var text = Array(String(u).utf16), glyphs = [CGGlyph](repeating: 0, count: text.count)
    guard CTFontGetGlyphsForCharacters(font, &text, &glyphs, text.count) else { return nil }
    var advance = CGSize.zero
    CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advance, 1)
    let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    if let p = CTFontCreatePathForGlyph(font, glyphs[0], nil) {
        c.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        c.translateBy(x: CGFloat(originX), y: CGFloat(box - baseline))
        c.setFillColor(gray: 1, alpha: 1)
        c.addPath(p)
        c.fillPath()
    }
    let raw = c.data!.bindMemory(to: UInt8.self, capacity: side * side)
    var small = [Int](repeating: 0, count: box * box)
    for y in 0..<side { for x in 0..<side { small[y / scale * box + x / scale] += Int(raw[y * side + x]) } }
    var x0 = box, x1 = -1, y0 = box, y1 = -1
    for y in 0..<box {
        for x in 0..<box {
            small[y * box + x] /= scale * scale
            if small[y * box + x] > 7 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) }
        }
    }
    if x1 < 0 { return Glyph(advance: Double(advance.width), x: 0, y: 0, width: 0, height: 0, ink: []) }
    var ink: [UInt8] = []
    for y in y0...y1 { for x in x0...x1 { ink.append(UInt8(small[y * box + x])) } }
    return Glyph(advance: Double(advance.width), x: x0 - originX, y: y0 - baseline, width: x1 - x0 + 1, height: y1 - y0 + 1, ink: ink)
}
