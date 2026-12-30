// SPDX-License-Identifier: GPL-2.0-or-later
//
// Tests of the builder's file handling, with archives and pictures made here (no game files).
// Run: scripts/test-builder.sh
import CryptoKit
import Foundation

var failures = 0
func expect(_ ok: Bool, _ what: String) {
    print(ok ? "ok    " : "FAILED", what)
    if !ok { failures += 1 }
}

func fails(_ body: () throws -> Void) -> Bool { do { try body(); return false } catch { return true } }

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mactlou-tests-\(ProcessInfo.processInfo.processIdentifier)")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }

func be(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).reversed().map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }

/// An archive with 64 KB blocks; the blocks of `packed` files are compressed.
func makeArchive(_ name: String, _ files: [(path: String, data: [UInt8], packed: Bool)]) throws -> URL {
    let size = 1 << 16
    var sizes: [Int] = [], toc: [UInt8] = [], body: [UInt8] = [], entries: [(Int, Int, Int)] = []
    for f in files {
        entries.append((sizes.count, f.data.count, body.count))
        for start in stride(from: 0, to: f.data.count, by: size) {
            let block = Array(f.data[start..<min(f.data.count, start + size)])
            let stored = f.packed ? [0x78, 0xda] + [UInt8](try (Data(block) as NSData).compressed(using: .zlib) as Data) : block
            sizes.append(stored.count == size ? 0 : stored.count)
            body += stored
        }
    }
    let length = 32 + files.count * 30 + sizes.count * 2
    for (f, e) in zip(files, entries) { toc += Array(Insecure.MD5.hash(data: Data(f.path.utf8))) + be(e.0, 4) + be(e.1, 5) + be(length + e.2, 5) }
    toc += sizes.flatMap { be($0, 2) }
    let url = folder.appendingPathComponent(name)
    try Data(Array("PSAR".utf8) + be(0x10004, 4) + Array("zlib".utf8) + be(length, 4) + be(30, 4) + be(files.count, 4) + be(size, 4) + be(0, 4) + toc + body).write(to: url)
    return url
}

// Archives
let long = (0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ $0 >> 8) }, text = Array(String(repeating: "the same words again. ", count: 9000).utf8)
let url = try makeArchive("a.psarc", [("raw", long, false), ("packed", text, true), ("after", [1, 2, 3], false)])
do {
    let a = try Archive(url, writable: true)
    expect(try a.read(a.entry("raw")) == long, "a stored file is read")
    expect(try a.read(a.entry("packed")) == text, "a compressed file is read")
    expect(try a.read(a.entry("packed"), 65_530, 20) == Array(text[65_530..<65_550]), "a part across two blocks is read")
    expect(fails { _ = try a.entry("missing") }, "a missing file is an error")
    let new = [UInt8](repeating: 200, count: 100)
    try a.write(a.entry("raw"), [(65_500, new)])
    var want = long
    want.replaceSubrange(65_500..<65_600, with: new)
    expect(try a.read(a.entry("raw")) == want, "bytes across two blocks are replaced, and only those")
    expect(try a.read(a.entry("packed")) == text && a.read(a.entry("after")) == [1, 2, 3], "the other files stay")
    let before = try Data(contentsOf: url)
    expect(fails { try a.write(a.entry("packed"), [(0, new)]) }, "a compressed file is not written")
    expect(fails { try a.write(a.entry("raw"), [(0, new), (199_950, new)]) }, "a write past the end is refused")
    expect(try Data(contentsOf: url) == before, "a refused write changes nothing")
    try Data(before.prefix(before.count - 100_000)).write(to: folder.appendingPathComponent("short.psarc"))
    expect(fails { let s = try Archive(folder.appendingPathComponent("short.psarc")); _ = try s.read(s.entry("packed")) }, "a cut archive is an error")
    try Data(long).write(to: folder.appendingPathComponent("other"))
    expect(fails { _ = try Archive(folder.appendingPathComponent("other")) }, "another file is not an archive")
}

// Pictures
for (format, name) in [(TextureRecord.bc1, "colour"), (TextureRecord.bc4, "one channel")] {
    var p = Picture(128, 64)
    for y in 0..<64 { for x in 0..<128 { p[x, y] = format == TextureRecord.bc1 ? RGB(x * 2, x * 2, x * 2) : RGB(repeating: (x + y) * 255 / 190) } }
    let probe = TextureRecord(offset: 0, size: 0, format: format, mips: 8, width: 128, height: 64), last = probe.levels.last!
    let r = TextureRecord(offset: 0, size: last.offset + 64 * 8, format: format, mips: 8, width: 128, height: 64)
    try r.check(name)
    let old = [UInt8](repeating: 0xAA, count: r.size), new = try r.encode(p, over: old), back = r.decode(new[...])
    let worst = zip(back.pixels, p.pixels).map { max(abs($0.x - $1.x), abs($0.y - $1.y), abs($0.z - $1.z)) }.max()!
    expect(worst <= 8, "a \(name) picture survives encoding (largest difference \(worst))")
    expect(fails { try TextureRecord(offset: 0, size: r.size - 8, format: format, mips: 8, width: 128, height: 64).check(name) }, "a \(name) picture of the wrong size is refused")
}

// The random numbers have to be the same everywhere: the first values of a Mersenne Twister seeded with 11.
var random = SeededRandom(11)
expect(abs(random.unit() - 0.4523795535098186) < 1e-15 && abs(random.unit() - 0.559772386080496) < 1e-15, "the random numbers are the known ones")

// param.sfo
func sfo(_ v: [(String, String)]) -> [UInt8] {
    func le(_ x: Int, _ n: Int) -> [UInt8] { be(x, n).reversed() }
    var index: [UInt8] = [], keys: [UInt8] = [], data: [UInt8] = []
    for (k, s) in v { index += le(keys.count, 2) + le(0x0204, 2) + le(s.utf8.count + 1, 4) + le(s.utf8.count + 1, 4) + le(data.count, 4); keys += Array(k.utf8) + [0]; data += Array(s.utf8) + [0] }
    return [0, 0x50, 0x53, 0x46, 1, 1, 0, 0] + le(20 + index.count, 4) + le(20 + index.count + keys.count, 4) + le(v.count, 4) + index + keys + data
}
func gameFolder(_ name: String, _ title: String, _ id: String, _ version: String) throws -> URL {
    let u = folder.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: u.appendingPathComponent("sce_sys"), withIntermediateDirectories: true)
    try Data(sfo([("APP_VER", version), ("TITLE", title), ("TITLE_ID", id)])).write(to: u.appendingPathComponent("sce_sys/param.sfo"))
    return u
}
let game = try GameFolder(gameFolder("outer/game", "The Last of Us™ Remastered", "CUSA00556", "01.11"))
expect(game.titleID == "CUSA00556" && game.isWantedVersion && game.shortVersion == "1.11", "a game folder is recognized")
expect(game.appName == "The Last of Us Remastered", "the app gets the game's name")
expect(try GameFolder(folder.appendingPathComponent("outer")).titleID == "CUSA00556", "a folder around the game works")
expect(fails { _ = try GameFolder(gameFolder("part2", "The Last of Us™ Part II", "CUSA07820", "01.00")) }, "another game is refused")
expect(fails { _ = try GameFolder.parameters(Array(sfo([("TITLE", "x")]).prefix(40))) }, "a damaged param.sfo is an error")

// The checks before a build
let out = folder.appendingPathComponent("out")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let old = try GameFolder(gameFolder("old", "The Last of Us™ Remastered", "CUSA00556", "01.00")), other = try GameFolder(gameFolder("other-update", "The Last of Us™ Remastered", "CUSA00552", "01.11"))
for (what, o) in [("version 1.00 without the update", BuildOptions(game: old, destination: out)), ("an update of another release", BuildOptions(game: old, update: other, destination: out)),
                  ("an incomplete game", BuildOptions(game: game, destination: out)), ("a place inside of the game's folder", BuildOptions(game: game, destination: game.url))] {
    expect(fails { _ = try Build(o).run() }, "\(what) is refused")
}
expect(try FileManager.default.contentsOfDirectory(atPath: out.path).isEmpty, "a refused build leaves nothing behind")

print(failures == 0 ? "All tests passed." : "\(failures) tests FAILED.")
try? FileManager.default.removeItem(at: folder)
exit(failures == 0 ? 0 : 1)
