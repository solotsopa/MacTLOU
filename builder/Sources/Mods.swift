// SPDX-License-Identifier: GPL-2.0-or-later
//
// Changes to a copy of the game's files: the font of Greek, Russian, Czech and Turkish, and copies of
// three archives with Xbox and PC button pictures, which the game's settings window offers.
import Foundation

enum Mods {
    private static let buttons = "art/general/hud/buttons/", common = "build/ps4/main/common.psarc"

    /// Puts the corrected second font into data.psarc under `root`, all of it or nothing.
    static func fixFont(in root: URL) throws {
        let fm = FileManager.default, target = root.appendingPathComponent("data.psarc"), copy = root.appendingPathComponent("data.psarc.new")
        try? fm.removeItem(at: copy)
        defer { try? fm.removeItem(at: copy) }
        try fm.copyItem(at: target, to: copy)
        let a = try Archive(copy, writable: true), font = try a.entry("fonts/russian.fnt"), sheet = try a.entry("fonts/russian_00.tga")
        if try FontFix.isFixed(main: a.read(a.entry("fonts/main.fnt")), second: a.read(font)) { return }
        let new = try FontFix.build(main: a.read(a.entry("fonts/main.fnt")), mainSheet: a.read(a.entry("fonts/main_0.tga")), second: a.read(font), secondSheet: a.read(sheet))
        try a.write(font, [(0, new.font)])
        try a.write(sheet, [(0, new.sheet)])
        guard try a.read(font) == new.font, try a.read(sheet) == new.sheet else { throw ModError("data.psarc was not written correctly") }
        _ = try fm.replaceItemAt(target, withItemAt: copy)
    }

    /// Makes `root`/button-icons/xbox and /pc. The copies share their unchanged data with the originals on APFS.
    static func addButtons(in root: URL, progress: (String) -> Void = { _ in }) throws {
        let fm = FileManager.default
        let updated = fm.fileExists(atPath: root.appendingPathComponent("patch.psarc").path) ? "patch.psarc" : nil
        let folder = root.appendingPathComponent("button-icons"), work = root.appendingPathComponent("button-icons.new")
        try? fm.removeItem(at: work)
        defer { try? fm.removeItem(at: work) }
        let data = try Archive(root.appendingPathComponent("data.psarc")), sources = try pictureSources(root)
        func original(_ name: String) throws -> Picture {
            guard let (s, r) = sources.lazy.compactMap({ s in s.records[buttons + name].map { (s, $0) } }).first else { throw ModError("the game has no picture \(name)") }
            try r.check(name)
            return r.decode(try s.archive.read(s.entry, s.base + r.offset, r.size)[...])
        }
        let menu = try data.read(data.entry("fonts/symbol3_00.tga"))
        for (set, title) in [("xbox", "Xbox"), ("pc", "PC")] {
            progress("Drawing the \(title) buttons")
            let new = set == "xbox" ? try XboxButtons.draw(gameplay: original, menu: menu) : try PCButtons.draw(gameplay: original, menu: menu)
            let to = work.appendingPathComponent(set)
            for f in ["data.psarc", updated, common].compactMap({ $0 }) {
                let target = to.appendingPathComponent(f)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: root.appendingPathComponent(f), to: target)
            }
            let d = try Archive(to.appendingPathComponent("data.psarc"), writable: true)
            try d.write(d.entry("fonts/symbol3_00.tga"), [(0, new.menu)])
            for s in try pictureSources(to, writable: true) {
                try replace(new.pictures, in: s.archive, s.entry, records: s.records, base: s.base, needAll: s.isComplete)
            }
        }
        try? fm.removeItem(at: folder)
        try fm.moveItem(at: work, to: folder)
    }

    private struct PictureSource {
        let archive: Archive, entry: Archive.Entry, records: [String: TextureRecord], base: Int
        /// The heads-up display has every button, the pictures gameplay shares with other things only most of them.
        let isComplete: Bool
    }

    /// The files with button pictures under `root`, the best pictures first: the display of an update, if it
    /// has one, else the game's own; and the shared pictures, where gameplay takes most prompts from.
    private static func pictureSources(_ root: URL, writable: Bool = false) throws -> [PictureSource] {
        let update = root.appendingPathComponent("patch.psarc"), c = try Archive(root.appendingPathComponent(common), writable: writable)
        var display: [PictureSource] = []
        func add(_ a: Archive, _ path: String) throws {
            guard let e = try? a.entry(path) else { return }
            let all = try a.read(e), base = try pakBase(all), records = textureRecords(all)
            guard records.allSatisfy({ !$0.key.hasPrefix(buttons) || base + $0.value.offset + $0.value.size <= all.count }) else { throw ModError("\(a.name) is cut short") }
            display.append(PictureSource(archive: a, entry: e, records: records, base: base, isComplete: true))
        }
        if FileManager.default.fileExists(atPath: update.path) {
            let p = try Archive(update, writable: writable)
            for pak in ["hud.pak", "hud-tstrm.pak"] { try add(p, "build/ps4/main/pak32/" + pak) }
        }
        let hasNewDisplay = !display.isEmpty
        if !hasNewDisplay { for pak in ["hud.pak", "hud-tstrm.pak"] { try add(c, "pak32/" + pak) } }
        guard !display.isEmpty else { throw ModError("the game's button pictures were not found") }
        // The head up to `base` describes the pictures.
        let e = try c.entry("texturedict1/common-tstrm.pak"), base = e.length - (try c.read(e, 0, 0x24)).le32(0x20)
        guard base > 0, base < 1 << 26 else { throw ModError("common-tstrm.pak has an unknown layout") }
        let shared = PictureSource(archive: c, entry: e, records: textureRecords(try c.read(e, 0, base)), base: base, isComplete: false)
        return hasNewDisplay ? display + [shared] : [shared] + display
    }

    private static func pakBase(_ d: [UInt8]) throws -> Int {
        guard d.count > 80 else { throw ModError("a .pak file is cut short") }
        return d.le32(17 * 4) + d.le32(18 * 4)
    }

    private static func replace(_ pictures: [(String, Picture)], in a: Archive, _ e: Archive.Entry, records: [String: TextureRecord], base: Int, needAll: Bool) throws {
        var changes: [(at: Int, bytes: [UInt8])] = []
        for (name, picture) in pictures {
            guard let r = records[buttons + name] else {
                if needAll { throw ModError("the game has no picture \(name)") }
                continue
            }
            try r.check(name)
            changes.append((base + r.offset, try r.encode(picture, over: a.read(e, base + r.offset, r.size))))
        }
        guard !changes.isEmpty else { throw ModError("\(a.name) has no button pictures") }
        try a.write(e, changes)
        for c in changes { guard try a.read(e, c.at, c.bytes.count) == c.bytes else { throw ModError("\(a.name) was not written correctly") } }
    }
}
