// SPDX-License-Identifier: GPL-2.0-or-later
//
// The user's copy of the game: what it is, and whether it can be built.
import Foundation

struct GameFolder: Equatable {
    /// The release MacTLOU is tested with. The others are built the same way.
    static let testedID = "CUSA00556", latestVersion = "01.11"

    let url: URL
    let title, titleID, version: String

    init(_ url: URL) throws {
        // A folder around the game's folder is fine too.
        var root = url
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.appendingPathComponent("sce_sys/param.sfo").path) {
            let inside = ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []).filter { fm.fileExists(atPath: $0.appendingPathComponent("sce_sys/param.sfo").path) }
            guard inside.count == 1 else { throw ModError("This isn't a game folder. Choose the folder that has eboot.bin and sce_sys in it.") }
            root = inside[0]
        }
        let values = try Self.parameters([UInt8](Data(contentsOf: root.appendingPathComponent("sce_sys/param.sfo"))))
        self.url = root
        title = values["TITLE"] ?? ""
        titleID = values["TITLE_ID"] ?? ""
        version = values["APP_VER"] ?? values["VERSION"] ?? ""
        // Some releases have a translated title next to the English one; the level is only in this game.
        let named = values.contains { $0.key.hasPrefix("TITLE") && $0.value.lowercased().contains("last of us") && $0.value.lowercased().contains("remastered") }
        guard named || fm.fileExists(atPath: root.appendingPathComponent("build/ps4/main/world-tommys-dam.psarc").path) else {
            throw ModError("This is \(title.isEmpty ? "another game" : title). MacTLOU is only for The Last of Us Remastered.")
        }
    }

    /// An update's folder has only the files that changed.
    var isUpdateOnly: Bool { !FileManager.default.fileExists(atPath: url.appendingPathComponent("data.psarc").path) }
    var shortVersion: String { version.hasPrefix("0") ? String(version.dropFirst()) : version }
    var icon: URL { url.appendingPathComponent("sce_sys/icon0.png") }

    /// The app's file name: the game's name without marks that are awkward in a path.
    var appName: String {
        let name = title.filter { !"™®©/:".contains($0) }.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "The Last of Us Remastered" : name
    }

    /// The story's archives, which every complete copy has. The game starts without most of them, and then stops
    /// at a level or shows it blurred.
    static let storyFiles = ["bin", "core", "sp-common"] + ["bills", "home", "hunter-city", "lab", "lakeside", "mall", "military-city", "outskirts", "suburbs",
                                                            "tommys-dam", "university", "wild"].flatMap { ["world-\($0)", "world-\($0)-textures"] }

    /// Names of the story's archives that this copy lacks, or has as empty files.
    var missingFiles: [String] {
        Self.storyFiles.map { $0 + ".psarc" }.filter {
            let size = (try? FileManager.default.attributesOfItem(atPath: url.appendingPathComponent("build/ps4/main/" + $0).path))?[.size] as? Int
            return (size ?? 0) == 0
        }
    }

    /// What to tell about them; nil for a complete copy.
    var missingNote: String? {
        let names = missingFiles
        guard !names.isEmpty else { return nil }
        let some = names.prefix(5).joined(separator: ", ") + (names.count > 5 ? " and \(names.count - 5) more" : "")
        return "This copy is incomplete, so some levels will look blurred or won't load. Missing from build/ps4/main: \(some)."
    }

    /// Strings of a param.sfo.
    static func parameters(_ d: [UInt8]) throws -> [String: String] {
        guard d.count >= 20, d[0..<4].elementsEqual([0, 0x50, 0x53, 0x46]) else { throw ModError("The game's param.sfo is damaged.") }
        let keys = d.le32(8), data = d.le32(12), count = d.le32(16)
        guard count < 1000, 20 + count * 16 <= d.count else { throw ModError("The game's param.sfo is damaged.") }
        var out: [String: String] = [:]
        for i in 0..<count {
            let o = 20 + i * 16, key = keys + d.le16(o), format = d.le16(o + 2), length = d.le32(o + 4), value = data + d.le32(o + 12)
            guard key < d.count, value + length <= d.count else { throw ModError("The game's param.sfo is damaged.") }
            guard format == 0x0204 else { continue }
            let name = String(decoding: d[key...].prefix { $0 != 0 }, as: UTF8.self)
            out[name] = String(decoding: d[value..<value + length].prefix { $0 != 0 }, as: UTF8.self)
        }
        return out
    }
}

/// What the compiler needs besides macOS.
enum Tools {
    static let homebrewCommand = "brew install freetype ffmpeg"

    static var hasCommandLineTools: Bool {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        p.arguments = ["-p"]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        let path = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        p.waitUntilExit()
        let fm = FileManager.default
        return p.terminationStatus == 0 && ["/usr/bin/clang", "/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang"].contains { fm.isExecutableFile(atPath: path + $0) }
    }

    static var hasHomebrew: Bool { FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/brew") }

    static var hasLibraries: Bool {
        ["freetype/include/freetype2/ft2build.h", "ffmpeg/include/libavcodec/avcodec.h"].allSatisfy { FileManager.default.fileExists(atPath: "/opt/homebrew/opt/" + $0) }
    }

    static func installCommandLineTools() {
        _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/xcode-select"), arguments: ["--install"])
    }
}
