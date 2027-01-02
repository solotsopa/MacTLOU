// SPDX-License-Identifier: GPL-2.0-or-later
//
// The game's program (eboot.bin), recognized by its code: other releases of the game can have the same one.
import Foundation

struct Program {
    private struct Part { let address, length, position: Int }

    private let data: Data
    private let parts: [Part]

    /// Reads a decrypted eboot.bin, a plain ELF or one in Sony's container (fake signed). Nil for anything else.
    init?(_ url: URL) {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count > 0x1000 else { return nil }
        func bytes(_ o: Int, _ n: Int) -> [UInt8]? { o >= 0 && n >= 0 && o <= d.count - n ? [UInt8](d[d.startIndex + o..<d.startIndex + o + n]) : nil }
        var elf = 0, stored: [Int: Int] = [:] // program header: position of its data in the container
        guard let head = bytes(0, 32) else { return nil }
        let inContainer = head[0..<4].elementsEqual([0x4f, 0x15, 0x3d, 0x1d])
        if inContainer {
            let count = head.le16(0x18)
            for i in 0..<count {
                guard let e = bytes(32 + i * 32, 32) else { return nil }
                if e.le32(0) & 0x800 != 0 { stored[e.le32(0) >> 20 & 0xfff] = e.le64(8) }
            }
            elf = 32 + count * 32
        }
        guard let h = bytes(elf, 64), h[0..<5].elementsEqual([0x7f, 0x45, 0x4c, 0x46, 2]) else { return nil }
        let table = h.le64(0x20), size = h.le16(0x36), count = h.le16(0x38)
        guard size == 56, table >= 0, table < 1 << 20 else { return nil }
        var parts: [Part] = []
        for i in 0..<count {
            guard let p = bytes(elf + table + i * size, size) else { return nil }
            guard p.le32(0) == 1, let position = inContainer ? stored[i] : p.le64(8) else { continue }
            parts.append(Part(address: p.le64(0x10), length: p.le64(0x20), position: position))
        }
        data = d
        self.parts = parts
    }

    /// Whether a part of the program in Sony's container is still encrypted: nobody but a PS4 can read it then.
    static func isEncrypted(_ url: URL) -> Bool {
        guard let f = try? FileHandle(forReadingFrom: url), let d = try? f.read(upToCount: 32 + 64 * 32) else { return false }
        let b = [UInt8](d)
        guard b.count >= 32, b[0..<4].elementsEqual([0x4f, 0x15, 0x3d, 0x1d]) else { return false }
        return (0..<b.le16(0x18)).contains { 64 + $0 * 32 <= b.count && b.le32(32 + $0 * 32) & 2 != 0 }
    }

    func has(_ code: [UInt8], at address: Int) -> Bool {
        parts.contains { p in
            let o = address - p.address, from = p.position + o
            guard o >= 0, o <= p.length - code.count, from >= 0, from <= data.count - code.count else { return false }
            return data[data.startIndex + from..<data.startIndex + from + code.count].elementsEqual(code)
        }
    }

    /// The two places of the wait limit in version 1.11: `original` reads 2.0, `changed` reads 20.0 (see docs/patches).
    static let waitLimit: [(address: Int, original: [UInt8], changed: [UInt8])] = [
        (0xb3d887, code(0xb3d887, [0xc5, 0xf8, 0x2e, 0x05], 0), code(0xb3d887, [0xc5, 0xf8, 0x2e, 0x05], 0x11025a8)),
        (0xb3d92f, code(0xb3d92f, [0xc5, 0xfb, 0x10, 0x05], 0), code(0xb3d92f, [0xc5, 0xfb, 0x10, 0x05], 0x10d16d8)),
    ]

    /// An instruction that reads from `target`, relative to its own end; target 0 gives the opcode only.
    private static func code(_ at: Int, _ opcode: [UInt8], _ target: Int) -> [UInt8] {
        target == 0 ? opcode : opcode + withUnsafeBytes(of: Int32(target - at - 8).littleEndian) { [UInt8]($0) }
    }

    /// Whether this is the program of version 1.11, which the wait limit and the mouse camera are made for.
    var is111: Bool {
        let twenty = withUnsafeBytes(of: Float(20).bitPattern.littleEndian) { [UInt8]($0) }, twentyLong = withUnsafeBytes(of: Double(20).bitPattern.littleEndian) { [UInt8]($0) }
        return Self.waitLimit.allSatisfy { has($0.original, at: $0.address) } && has(twenty, at: 0x11025a8) && has(twentyLong, at: 0x10d16d8)
            // the camera's input function
            && has([0x55, 0x48, 0x89, 0xe5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x53, 0x48, 0x81, 0xec, 0x08, 0x01, 0x00, 0x00, 0x49, 0x89, 0xfd, 0x49], at: 0x297440)
    }

    static let patchName = "GPU wait limit 20 s"

    /// The wait limit as a patch file for ps4-recomp.
    static func patchFile(titleID: String, version: String) -> String {
        let lines = waitLimit.map { l in
            "<Line Type=\"bytes\" Address=\"0x\(String(l.address + 0x400000, radix: 16))\" Value=\"\(l.changed.map { String(format: "%02X", $0) }.joined())\"/>"
        }
        return """
        <?xml version="1.0" encoding="utf-8"?>
        <Patch>
          <TitleID><ID>\(titleID)</ID></TitleID>
          <Metadata Name="\(patchName)" AppVer="\(version)" AppElf="eboot.bin"><PatchList>\(lines.joined())</PatchList></Metadata>
        </Patch>
        """
    }
}
