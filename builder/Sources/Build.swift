// SPDX-License-Identifier: GPL-2.0-or-later
//
// From a game folder to the finished app. The user's files are only read: the app gets its own copy,
// which takes almost no extra space when both are on the same APFS disk.
import Foundation

struct BuildOptions {
    var game: GameFolder
    var update: GameFolder?
    var destination: URL
    var buttons = true
    var font = true
    var replace = false
}

final class Build: @unchecked Sendable {
    enum Step: String, CaseIterable {
        case copy = "Copying the game", extras = "Making the extras", analyze = "Reading the game's code", compile = "Compiling for your Mac", finish = "Finishing the app"
        /// Where the step ends on the progress bar.
        var end: Double { [.copy: 0.08, .extras: 0.10, .analyze: 0.22, .compile: 0.92, .finish: 1][self]! }
        var start: Double { Self.allCases.last { $0.end < end }?.end ?? 0 }
    }

    struct Cancelled: Error {}

    let options: BuildOptions
    /// Called on the build's own thread.
    var onProgress: (Step, _ total: Double, _ detail: String) -> Void = { _, _, _ in }
    var onLog: (String) -> Void = { _ in }
    private(set) var warnings: [String] = []

    private let lock = NSLock()
    private var cancelled = false
    private var child: Process?

    init(_ options: BuildOptions) { self.options = options }

    var app: URL { options.destination.appendingPathComponent(options.game.appName + ".app") }

    func cancel() {
        lock.lock()
        cancelled = true
        child?.interrupt()
        lock.unlock()
    }

    private func checkCancelled() throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw Cancelled() }
    }

    private func report(_ step: Step, _ part: Double, _ detail: String = "") {
        onProgress(step, step.start + (step.end - step.start) * min(1, max(0, part)), detail)
    }

    // MARK: Checks

    /// The version the app will have.
    static func version(_ game: GameFolder, _ update: GameFolder?) -> String { update?.version ?? game.version }

    private func check() throws {
        guard Tools.hasCommandLineTools else { throw ModError("Apple's command line tools are missing. Install them with: xcode-select --install") }
        guard Tools.hasLibraries else { throw ModError("Two libraries are missing. Install them with: \(Tools.homebrewCommand)") }
        if let u = options.update, u.titleID != options.game.titleID { throw ModError("The update is for \(u.titleID), but the game is \(options.game.titleID).") }
        if let u = options.update, u.version < options.game.version { throw ModError("The update is version \(u.shortVersion), older than the game's \(options.game.shortVersion).") }
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: options.destination.path) else { throw ModError("The app can't be saved in \(options.destination.path).") }
        if fm.fileExists(atPath: app.path), !options.replace { throw ModError("\(app.lastPathComponent) already exists in that folder.") }
        let to = options.destination.standardizedFileURL.path + "/"
        for f in [options.game, options.update].compactMap({ $0 }) where to.hasPrefix(f.url.standardizedFileURL.path + "/") {
            throw ModError("Choose a place outside of the game's folder for the app.")
        }
    }

    // MARK: Steps

    /// Returns the finished app.
    func run() throws -> URL {
        try check()
        let fm = FileManager.default, work = options.destination.appendingPathComponent(".MacTLOU-build-\(ProcessInfo.processInfo.processIdentifier)")
        try? fm.removeItem(at: work)
        defer { try? fm.removeItem(at: work) }
        let bundle = work.appendingPathComponent(app.lastPathComponent), contents = bundle.appendingPathComponent("Contents"), data = contents.appendingPathComponent("SharedSupport")
        try fm.createDirectory(at: data, withIntermediateDirectories: true)
        try copyGame(to: data)
        try addExtras(data)
        let built = try compile(data, into: work.appendingPathComponent("build"))

        report(.finish, 0, "Putting the app together")
        for f in ["MacOS", "Frameworks", "Resources", "Info.plist"] {
            try fm.moveItem(at: built.appendingPathComponent("Contents/" + f), to: contents.appendingPathComponent(f))
        }
        let image = "guest_image.bin"
        try? fm.removeItem(at: data.appendingPathComponent(image))
        try fm.moveItem(at: work.appendingPathComponent("build/" + image), to: data.appendingPathComponent(image))
        report(.finish, 0.1, "Signing the app, this takes a minute or two")
        try sign(bundle)
        try checkCancelled()
        if fm.fileExists(atPath: app.path) {
            guard options.replace else { throw ModError("\(app.lastPathComponent) already exists in that folder.") }
            try fm.trashItem(at: app, resultingItemURL: nil)
        }
        try fm.moveItem(at: bundle, to: app)
        report(.finish, 1)
        return app
    }

    private func files(_ root: URL) throws -> [(path: String, size: Int)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey], base = root.resolvingSymlinksInPath().path + "/"
        guard let e = FileManager.default.enumerator(at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) else { throw ModError("The game's folder can't be read.") }
        return try e.compactMap { item in
            guard let u = item as? URL else { return nil }
            let v = try u.resourceValues(forKeys: keys)
            guard v.isRegularFile == true, u.path.hasPrefix(base) else { return nil }
            return (String(u.path.dropFirst(base.count)), v.fileSize ?? 0)
        }
    }

    private func copyGame(to data: URL) throws {
        report(.copy, 0)
        let fm = FileManager.default, volume: Set<URLResourceKey> = [.volumeIdentifierKey, .volumeSupportsFileCloningKey, .volumeAvailableCapacityForImportantUsageKey]
        // The update's files go over the game's, except for the game's own button pictures of an app made earlier.
        var source: [String: (root: URL, size: Int)] = [:]
        for f in [options.game, options.update].compactMap({ $0 }) {
            for x in try files(f.url) where !x.path.hasPrefix("button-icons/") { source[x.path] = (f.url, x.size) }
        }
        let updated = Self.version(options.game, options.update) == GameFolder.latestVersion ? ["patch.psarc"] : []
        for f in ["eboot.bin", "data.psarc", "build/ps4/main/common.psarc"] + updated where source[f] == nil { throw ModError("\(f) is missing. The copy of the game or its update is not complete.") }

        let to = try options.destination.resourceValues(forKeys: volume)
        var needed = 4_000_000_000
        for f in source.values.reduce(into: [URL: Int](), { $0[$1.root, default: 0] += $1.size }) {
            let from = try f.key.resourceValues(forKeys: volume)
            let clones = to.volumeSupportsFileCloning == true && from.volumeIdentifier?.isEqual(to.volumeIdentifier) == true
            if !clones { needed += f.value }
        }
        if let free = to.volumeAvailableCapacityForImportantUsage, free < Int64(needed) {
            throw ModError("There isn't enough free space: the build needs \(ByteCountFormatter.string(fromByteCount: Int64(needed), countStyle: .file)), and \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) is free.")
        }

        let total = Double(max(1, source.values.reduce(0) { $0 + $1.size }))
        var done = 0.0
        for (path, f) in source.sorted(by: { $0.key < $1.key }) {
            try checkCancelled()
            report(.copy, done / total, path)
            let target = data.appendingPathComponent(path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: f.root.appendingPathComponent(path), to: target)
            try fm.setAttributes([.posixPermissions: 0o644, .immutable: false], ofItemAtPath: target.path)
            removexattr(target.path, "com.apple.quarantine", 0)
            done += Double(f.size)
        }
    }

    /// The extras are optional: a copy that differs from the known release still builds without them.
    private func addExtras(_ data: URL) throws {
        report(.extras, 0)
        // What the settings window shows at the first start: PS4 Pro's resolution is too much for most Macs.
        try Data("pro=0\nhud=0\n".utf8).write(to: data.appendingPathComponent("default-settings.cfg"))
        if options.font {
            do { try Mods.fixFont(in: data) } catch { warn("The lettering fix was left out: \(error.localizedDescription).") }
        }
        try checkCancelled()
        if options.buttons {
            do { try Mods.addButtons(in: data) { self.report(.extras, 0.5, $0) } } catch { warn("The Xbox and PC buttons were left out: \(error.localizedDescription).") }
        }
        try checkCancelled()
    }

    private func warn(_ s: String) {
        warnings.append(s)
        onLog("warning: " + s)
    }

    private func compile(_ data: URL, into out: URL) throws -> URL {
        report(.analyze, 0)
        var arguments = ["build", data.path, "-o", out.path, "--json"]
        if Program(data.appendingPathComponent("eboot.bin"))?.is111 == true {
            let patch = out.appendingPathExtension("xml")
            try Data(Program.patchFile(titleID: options.game.titleID, version: Self.version(options.game, options.update)).utf8).write(to: patch)
            arguments += ["--patches", patch.path, "--patch", Program.patchName]
        } else {
            warn("Three things are made for version 1.11 and left out here: the mouse camera (the mouse works as the right stick), the 16:10 picture, and the longer limit for slow frames.")
        }
        var failure = "", app: URL?
        let status = try start(Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ps4-recomp"), arguments) { line in
            guard let e = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let kind = e["event"] as? String else { return }
            let done = (e["done"] as? NSNumber)?.doubleValue ?? 0, total = max(1, (e["total"] as? NSNumber)?.doubleValue ?? 1)
            switch kind {
            case "progress" where e["stage"] as? String == "compile": self.report(.compile, done / total, "\(Int(done)) of \(Int(total)) files")
            case "progress": self.report(.analyze, (done - 1) / total)
            case "error": failure = e["message"] as? String ?? ""
            case "done": app = ((e["result"] as? [String: Any])?["app"] as? String).map { URL(fileURLWithPath: $0) }
            default: break
            }
        }
        try checkCancelled()
        guard status == 0, let app else { throw ModError(failure.isEmpty ? "The compiler stopped. The log has the details." : "The compiler stopped: \(failure)") }
        return app
    }

    private func sign(_ bundle: URL) throws {
        let status = try start(URL(fileURLWithPath: "/usr/bin/codesign"), ["--force", "--sign", "-", bundle.path]) { _ in }
        try checkCancelled()
        guard status == 0 else { throw ModError("The app could not be signed. The log has the details.") }
    }

    /// Runs a tool to its end: its output goes to `line`, its messages to the log.
    private func start(_ tool: URL, _ arguments: [String], line: @escaping (String) -> Void) throws -> Int32 {
        let p = Process(), out = Pipe(), messages = Pipe(), group = DispatchGroup()
        p.executableURL = tool
        p.arguments = arguments
        p.environment = ProcessInfo.processInfo.environment.merging(["PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = messages
        lock.lock()
        if cancelled { lock.unlock(); throw Cancelled() }
        do { try p.run() } catch { lock.unlock(); throw error }
        child = p
        lock.unlock()
        for (pipe, use) in [(out, line), (messages, onLog)] {
            group.enter()
            DispatchQueue.global().async {
                var rest = Data()
                while true {
                    let d = pipe.fileHandleForReading.availableData
                    if d.isEmpty { break }
                    rest.append(d)
                    while let n = rest.firstIndex(of: 10) {
                        use(String(decoding: rest[rest.startIndex..<n], as: UTF8.self))
                        rest = Data(rest[(n + 1)...])
                    }
                }
                if !rest.isEmpty { use(String(decoding: rest, as: UTF8.self)) }
                group.leave()
            }
        }
        p.waitUntilExit()
        group.wait()
        lock.lock()
        child = nil
        lock.unlock()
        return p.terminationStatus
    }
}
