// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Model: ObservableObject {
    enum Phase { case setup, building, done(URL), failed(String) }

    @Published var phase = Phase.setup
    @Published var game: GameFolder? { didSet { missing = game?.missingNote } }
    @Published private(set) var missing: String?
    @Published var update: GameFolder?
    @Published var problem: String?
    @Published var buttons = true
    @Published var font = true
    @Published var destination = Model.savedDestination { didSet { UserDefaults.standard.set(destination.path, forKey: "destination") } }
    @Published var hasTools = Tools.hasCommandLineTools
    @Published var hasLibraries = Tools.hasLibraries
    @Published var step = Build.Step.copy
    @Published var progress = 0.0
    @Published var detail = ""
    @Published var log: [String] = []
    @Published var warnings: [String] = []
    @Published var cancelling = false
    @Published var dropping = false
    private var awake: NSObjectProtocol?
    private var build: Build?

    private static var savedDestination: URL {
        let u = URL(fileURLWithPath: UserDefaults.standard.string(forKey: "destination") ?? "/Applications")
        return (try? u.checkResourceIsReachable()) == true ? u : URL(fileURLWithPath: "/Applications")
    }

    var version: String { game.map { Build.version($0, update) } ?? "" }
    var isTested: Bool { game?.titleID == GameFolder.testedID && version == GameFolder.latestVersion }
    var canUpdate: Bool { game != nil && version < GameFolder.latestVersion }
    var canBuild: Bool { game != nil && hasTools && hasLibraries }
    var isBuilding: Bool { if case .building = phase { return true } else { return false } }

    init() {
        let folder = destination
        DispatchQueue.global(qos: .utility).async { Build.removeLeftovers(in: folder) }
    }

    func checkTools() {
        hasTools = Tools.hasCommandLineTools
        hasLibraries = Tools.hasLibraries
    }

    func choose(_ url: URL) {
        problem = nil
        do {
            let f = try GameFolder(url)
            if f.isUpdateOnly {
                guard game != nil else { throw ModError("This is only an update. Choose the game's folder first, then this one.") }
                try use(update: f)
            } else {
                game = f
                update = nil
            }
        } catch { problem = error.localizedDescription }
    }

    func pickUpdate() {
        guard let u = pick("Choose the folder of the game's update") else { return }
        problem = nil
        do { try use(update: GameFolder(u)) } catch { problem = error.localizedDescription }
    }

    private func use(update f: GameFolder) throws {
        guard let g = game else { return }
        guard f.titleID == g.titleID else { throw ModError("The update is for \(f.titleID), but the game is \(g.titleID).") }
        guard f.version > g.version else { throw ModError("This folder is version \(f.shortVersion), which is not newer than the game.") }
        update = f
    }

    func pickGame() { if let u = pick("Choose the folder of your game copy") { choose(u) } }
    func pickDestination() { if let u = pick("Choose where to save the app", create: true) { destination = u } }

    private func pick(_ message: String, create: Bool = false) -> URL? {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = create
        p.message = message
        p.prompt = "Choose"
        return p.runModal() == .OK ? p.url : nil
    }

    func start() {
        guard let game, canBuild else { return }
        var o = BuildOptions(game: game, update: update, destination: destination, buttons: buttons, font: font)
        let build = Build(o)
        if FileManager.default.fileExists(atPath: build.app.path) {
            let a = NSAlert()
            a.messageText = "“\(build.app.lastPathComponent)” is already there. Replace it?"
            a.informativeText = "The old app moves to the Trash when the new one is ready. Your saved games stay."
            a.addButton(withTitle: "Replace")
            a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            o.replace = true
        }
        run(Build(o))
    }

    private func run(_ b: Build) {
        build = b
        log = []
        warnings = []
        progress = 0
        detail = ""
        cancelling = false
        phase = .building
        b.onProgress = { step, total, detail in Task { @MainActor in self.step = step; self.progress = max(self.progress, total); self.detail = detail } }
        b.onLog = { line in Task { @MainActor in self.log.append(line); if self.log.count > 2000 { self.log.removeFirst(500) } } }
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Building the game")
        Thread.detachNewThread {
            let result = Result { try b.run() }
            Task { @MainActor in
                if let a = self.awake { ProcessInfo.processInfo.endActivity(a) }
                self.warnings = b.warnings
                self.build = nil
                switch result {
                case .success(let app): self.phase = .done(app)
                case .failure(let e): self.phase = e is Build.Cancelled ? .setup : .failed(e.localizedDescription)
                }
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
    }

    func cancel() {
        cancelling = true
        build?.cancel()
    }

    func copyLog() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString((warnings + log).joined(separator: "\n"), forType: .string)
    }
}

private let leaf = Color(red: 0.42, green: 0.70, blue: 0.35)

struct BuilderApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        Window("MacTLOU Builder", id: "main") { ContentView(model: delegate.model) }
            .windowResizability(.contentSize)
            .windowStyle(.hiddenTitleBar)
    }

    @MainActor final class Delegate: NSObject, NSApplicationDelegate {
        let model = Model()
        func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
        func applicationDidBecomeActive(_: Notification) { if !model.isBuilding { model.checkTools() } }

        /// Folders dropped on the app's icon.
        func application(_: NSApplication, open urls: [URL]) { if case .setup = model.phase { urls.forEach(model.choose) } }

        func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
            guard model.isBuilding else { return .terminateNow }
            let a = NSAlert()
            a.messageText = "Stop building?"
            a.informativeText = "The unfinished app is removed. Your game files are not touched."
            a.addButton(withTitle: "Keep Building")
            a.addButton(withTitle: "Stop")
            guard a.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            model.cancel()
            Task { @MainActor in
                while model.isBuilding { try? await Task.sleep(nanoseconds: 100_000_000) }
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    (Text("Mac").fontWeight(.regular).foregroundColor(.secondary) + Text("TLOU").fontWeight(.bold)).font(.system(size: 26))
                    Text("Turns your copy of the game into a Mac app").foregroundStyle(.secondary)
                }
                Spacer()
            }
            switch model.phase {
            case .setup: SetupView(model: model)
            case .building: BuildingView(model: model)
            case .done(let app): DoneView(model: model, app: app)
            case .failed(let why): FailedView(model: model, why: why)
            }
        }
        .padding(.horizontal, 30)
        .padding(.top, 14)
        .padding(.bottom, 28)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .tint(leaf)
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct GameCard: View {
    let game: GameFolder
    let version: String
    var body: some View {
        HStack(spacing: 14) {
            if let i = NSImage(contentsOf: game.icon) { Image(nsImage: i).resizable().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12)) }
            VStack(alignment: .leading, spacing: 3) {
                Text(game.title).font(.headline)
                Text("\(game.titleID) · version \(version)").foregroundStyle(.secondary)
            }
        }
    }
}

private struct SetupView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 14) {
            if !model.hasTools {
                Card { HStack {
                    Label("Apple's command line tools are missing", systemImage: "wrench.and.screwdriver")
                    Spacer()
                    Button("Install…") { Tools.installCommandLineTools() }
                } }
            }
            if !model.hasLibraries {
                Card { VStack(alignment: .leading, spacing: 8) {
                    Label("Two libraries are missing: FreeType and FFmpeg", systemImage: "shippingbox")
                    if !Tools.hasHomebrew { Text("Get [Homebrew](https://brew.sh) first, then run this in Terminal:").foregroundStyle(.secondary) } else { Text("Run this in Terminal, then come back:").foregroundStyle(.secondary) }
                    HStack {
                        Text(Tools.homebrewCommand).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Tools.homebrewCommand, forType: .string) }
                    }
                } }
            }
            dropArea
            if let p = model.problem { Label(p, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
            Card { VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $model.buttons) { option("Xbox and PC button pictures", "Pick them in the game's settings with ⌘ ,") }
                Toggle(isOn: $model.font) { option("Fix the lettering in Greek, Russian, Czech and Turkish", "English words no longer get the wrong letters") }
            } }
            HStack {
                Text("Save in").foregroundStyle(.secondary)
                Text(FileManager.default.displayName(atPath: model.destination.path)).fontWeight(.medium)
                Button("Change…") { model.pickDestination() }
                Spacer()
                Button { model.start() } label: { Text("Build").fontWeight(.semibold).frame(width: 90) }
                    .controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.canBuild)
            }
        }
    }

    private func option(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(title); Text(text).font(.callout).foregroundStyle(.secondary) }.padding(.leading, 4)
    }

    private var dropArea: some View {
        VStack(spacing: 10) {
            if let g = model.game {
                HStack {
                    GameCard(game: g, version: model.update?.shortVersion ?? g.shortVersion)
                    Spacer()
                    Button("Change…") { model.pickGame() }
                }
                if let m = model.missing {
                    Label(m, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                if !model.isTested {
                    HStack {
                        Label(model.canUpdate ? "Untested, but should work. 1.11 loads faster." : "Untested, but should work.", systemImage: "info.circle").foregroundStyle(.secondary)
                        Spacer()
                        if model.canUpdate { Button("Add update…") { model.pickUpdate() } }
                    }
                }
            } else {
                Image(systemName: "folder.badge.plus").font(.system(size: 30)).foregroundStyle(leaf)
                Text("Drop your game folder here").font(.headline)
                Text("The Last of Us Remastered, decrypted").foregroundStyle(.secondary)
                Button("Choose…") { model.pickGame() }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: model.game == nil ? 160 : 0)
        .background(RoundedRectangle(cornerRadius: 12).fill(model.dropping ? AnyShapeStyle(leaf.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(0.5))))
        .overlay { if model.game == nil { RoundedRectangle(cornerRadius: 12).strokeBorder(leaf.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) } }
        .onDrop(of: [.fileURL], isTargeted: $model.dropping) { items in
            guard let i = items.first else { return false }
            _ = i.loadObject(ofClass: URL.self) { u, _ in if let u { Task { @MainActor in model.choose(u) } } }
            return true
        }
    }
}

private struct BuildingView: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let g = model.game { Card { GameCard(game: g, version: model.update?.shortVersion ?? g.shortVersion) } }
            HStack { Text(model.step.rawValue).font(.headline); Spacer(); Text("\(Int(model.progress * 100)) %").monospacedDigit().foregroundStyle(.secondary) }
            ProgressView(value: model.progress)
            HStack {
                Text(model.detail).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                Button(model.cancelling ? "Stopping…" : "Cancel") { model.cancel() }.disabled(model.cancelling)
            }
        }
    }
}

private struct Notes: View {
    let warnings: [String]
    var body: some View {
        ForEach(warnings, id: \.self) { Label($0, systemImage: "info.circle").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

private struct DoneView: View {
    @ObservedObject var model: Model
    let app: URL
    var body: some View {
        VStack(spacing: 16) {
            Card { VStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 128, height: 128)
                Text(model.game?.title ?? app.deletingPathExtension().lastPathComponent).font(.title2).fontWeight(.semibold)
                Label("Ready to play", systemImage: "checkmark.circle.fill").foregroundStyle(leaf)
            }.frame(maxWidth: .infinity) }
            Notes(warnings: ["The first start takes a few minutes: macOS checks the whole app once."] + model.warnings)
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app]) }
                Spacer()
                Button { NSWorkspace.shared.openApplication(at: app, configuration: .init()) } label: { Text("Play").fontWeight(.semibold).frame(width: 90) }
                    .controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct FailedView: View {
    @ObservedObject var model: Model
    let why: String
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card { Label(why, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true) }
            if !model.log.isEmpty {
                ScrollView { Text(model.log.suffix(200).joined(separator: "\n")).font(.system(size: 10, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 150)
            }
            HStack {
                Button("Copy Log") { model.copyLog() }.disabled(model.log.isEmpty)
                Spacer()
                Button("Back") { model.phase = .setup }.keyboardShortcut(.defaultAction)
            }
        }
    }
}
