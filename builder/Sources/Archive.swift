// SPDX-License-Identifier: GPL-2.0-or-later
//
// The game's PSARC archives: reading an entry by name, and replacing bytes in place.
// An archive keeps its size and layout, so only blocks that are stored uncompressed can be changed.
import Compression
import CryptoKit
import Foundation

struct ModError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Array where Element == UInt8 {
    func le16(_ o: Int) -> Int { Int(self[o]) | Int(self[o + 1]) << 8 }
    func le32(_ o: Int) -> Int { le16(o) | le16(o + 2) << 16 }
    func le64(_ o: Int) -> Int { le32(o) | le32(o + 4) << 32 }
    func be(_ o: Int, _ n: Int) -> Int { self[o..<o + n].reduce(0) { $0 << 8 | Int($1) } }
}

final class Archive {
    struct Entry { let firstBlock, length, offset: Int }

    let name: String
    private let file: FileHandle
    private let blockSize: Int
    private let blockSizes: [Int]
    private var entries: [[UInt8]: Entry] = [:]

    init(_ url: URL, writable: Bool = false) throws {
        name = url.lastPathComponent
        file = writable ? try FileHandle(forUpdating: url) : try FileHandle(forReadingFrom: url)
        let head = [UInt8](try file.read(upToCount: 32) ?? Data())
        guard head.count == 32, head[0..<4].elementsEqual("PSAR".utf8), head[8..<12].elementsEqual("zlib".utf8) else {
            throw ModError("\(name) is not a game archive")
        }
        let tocLength = head.be(12, 4), entrySize = head.be(16, 4), count = head.be(20, 4)
        blockSize = head.be(24, 4)
        guard entrySize == 30, blockSize > 0, tocLength > 32, tocLength < 1 << 28 else { throw ModError("\(name) has an unknown layout") }
        let toc = [UInt8](try file.read(upToCount: tocLength - 32) ?? Data())
        guard toc.count == tocLength - 32, count * entrySize <= toc.count else { throw ModError("\(name) is cut short") }
        for i in 0..<count {
            let o = i * entrySize
            entries[Array(toc[o..<o + 16])] = Entry(firstBlock: toc.be(o + 16, 4), length: toc.be(o + 20, 5), offset: toc.be(o + 25, 5))
        }
        let width = blockSize <= 1 << 16 ? 2 : blockSize <= 1 << 24 ? 3 : 4
        blockSizes = stride(from: count * entrySize, through: toc.count - width, by: width).map { toc.be($0, width) }
    }

    deinit { try? file.close() }

    /// Entries are found by the MD5 of their path; the order of the archive's name list differs between archives.
    func entry(_ path: String) throws -> Entry {
        guard let e = entries[Array(Insecure.MD5.hash(data: Data(path.utf8)))] else { throw ModError("\(name) has no \(path)") }
        return e
    }

    func read(_ e: Entry) throws -> [UInt8] { try read(e, 0, e.length) }

    func read(_ e: Entry, _ from: Int, _ count: Int) throws -> [UInt8] {
        guard from >= 0, count >= 0, from + count <= e.length else { throw ModError("\(name): a read outside of a file") }
        var out: [UInt8] = []
        out.reserveCapacity(count)
        try blocks(e, from, count) { b in
            out += try b.plain(self.stored(b))[b.inside]
        }
        return out
    }

    /// Replaces bytes of an entry. Nothing is written unless every touched block is stored uncompressed.
    func write(_ e: Entry, _ changes: [(at: Int, bytes: [UInt8])]) throws {
        for dryRun in [true, false] {
            for c in changes {
                guard c.at >= 0, c.at + c.bytes.count <= e.length else { throw ModError("\(name): a write outside of a file") }
                var done = 0
                try blocks(e, c.at, c.bytes.count) { b in
                    if dryRun {
                        guard b.storedSize == b.plainSize else { throw ModError("\(self.name) is packed differently from the known release") }
                    } else {
                        try self.file.seek(toOffset: UInt64(b.position + b.inside.lowerBound))
                        try self.file.write(contentsOf: c.bytes[done..<done + b.inside.count])
                    }
                    done += b.inside.count
                }
            }
        }
    }

    private struct Block {
        let position, storedSize, plainSize: Int
        let inside: Range<Int>

        func plain(_ s: [UInt8]) throws -> [UInt8] {
            if s.count == plainSize { return s }
            // zlib: two bytes of header, then raw deflate
            var out = [UInt8](repeating: 0, count: plainSize)
            let n = s.withUnsafeBufferPointer { compression_decode_buffer(&out, plainSize, $0.baseAddress! + 2, s.count - 2, nil, COMPRESSION_ZLIB) }
            guard s.count > 2, n == plainSize else { throw ModError("a damaged block in a game archive") }
            return out
        }
    }

    private func stored(_ b: Block) throws -> [UInt8] {
        try file.seek(toOffset: UInt64(b.position))
        let d = [UInt8](try file.read(upToCount: b.storedSize) ?? Data())
        guard d.count == b.storedSize else { throw ModError("\(name) is cut short") }
        return d
    }

    private func blocks(_ e: Entry, _ from: Int, _ count: Int, _ body: (Block) throws -> Void) throws {
        guard count > 0 else { return }
        var position = e.offset
        for i in 0...(from + count - 1) / blockSize {
            guard e.firstBlock + i < blockSizes.count else { throw ModError("\(name) has a damaged index") }
            let start = i * blockSize, plain = min(blockSize, e.length - start)
            let size = blockSizes[e.firstBlock + i] == 0 ? plain : blockSizes[e.firstBlock + i]
            let lo = max(from, start), hi = min(from + count, start + plain)
            if lo < hi { try body(Block(position: position, storedSize: size, plainSize: plain, inside: lo - start..<hi - start)) }
            position += size
        }
    }
}
