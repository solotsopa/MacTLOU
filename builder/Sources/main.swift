// SPDX-License-Identifier: GPL-2.0-or-later
//
// MacTLOU Builder: a window, or with --cli the same build in Terminal.
import Foundation

let usage = """
MacTLOU Builder, in Terminal:
  "MacTLOU Builder" --cli --game <folder> [--update <folder>] --to <folder> [--no-buttons] [--no-font] [--replace]
"""

func runInTerminal(_ arguments: [String]) -> Int32 {
    var values: [String: String] = [:], flags: Set<String> = [], i = 0
    while i < arguments.count {
        let a = arguments[i]
        switch a {
        case "--game", "--update", "--to":
            guard i + 1 < arguments.count else { print(usage); return 2 }
            values[a] = arguments[i + 1]
            i += 1
        case "--no-buttons", "--no-font", "--replace": flags.insert(a)
        default: print(usage); return 2
        }
        i += 1
    }
    guard let game = values["--game"], let to = values["--to"] else { print(usage); return 2 }
    do {
        let folder = try GameFolder(URL(fileURLWithPath: game))
        let build = Build(BuildOptions(game: folder, update: try values["--update"].map { try GameFolder(URL(fileURLWithPath: $0)) }, destination: URL(fileURLWithPath: to),
                                       buttons: !flags.contains("--no-buttons"), font: !flags.contains("--no-font"), replace: flags.contains("--replace")))
        print("\(folder.title), \(folder.titleID), version \(folder.version)")
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        interrupt.setEventHandler { build.cancel() }
        interrupt.resume()
        var last = ""
        build.onProgress = { step, total, detail in
            let s = "\(step.rawValue) \(Int(total * 100))%"
            if s != last { print(s, detail); last = s }
        }
        build.onLog = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
        let app = try build.run()
        build.warnings.forEach { print("Note:", $0) }
        print("Done:", app.path)
        return 0
    } catch is Build.Cancelled {
        print("Cancelled.")
        return 130
    } catch {
        print("Error:", error.localizedDescription)
        return 1
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--cli" { exit(runInTerminal(Array(arguments.dropFirst()))) }
BuilderApp.main()
