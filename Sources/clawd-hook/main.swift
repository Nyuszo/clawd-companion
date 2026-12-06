import Foundation
import ClawdCore

// Observer only: never prints on "observe", never returns a decision, always exits 0.
let args = Array(CommandLine.arguments.dropFirst())

func observe() {
    var data = Data()
    let input = FileHandle.standardInput
    while let chunk = try? input.read(upToCount: 1 << 20), !chunk.isEmpty {
        // Keep draining so Claude Code never sees a broken pipe, but stop buffering past the limit.
        if data.count <= HookNormalizer.maxInputBytes { data.append(chunk) }
    }
    guard let event = HookNormalizer.normalize(data), let wire = event.encoded() else { return }
    IPCClient.send(wire)
}

func config(_ action: String, settings: String?) -> Int32 {
    var cfg = HookConfig()
    if let s = settings { cfg.settingsPath = s }
    do {
        switch action {
        case "preview":
            print("Datei: \(cfg.settingsPath)\nDiese Einträge werden angehängt (bestehende bleiben unverändert):\n\(cfg.preview())")
        case "status":
            let e = cfg.installedEvents()
            print(e.isEmpty ? "Nicht installiert" : "Installiert für \(e.count)/\(HookConfig.events.count) Ereignisse: \(e.joined(separator: ", "))")
        case "install":
            let b = try cfg.install()
            print("Hooks installiert in \(cfg.settingsPath)" + (b.map { "\nSicherung: \($0)" } ?? " (keine Änderung nötig)"))
        case "uninstall":
            let b = try cfg.uninstall()
            print(b.map { "Eigene Hooks entfernt. Sicherung: \($0)" } ?? "Keine eigenen Hooks vorhanden.")
        default:
            print("usage: clawd-hook config preview|status|install|uninstall [settings.json]")
            return 64
        }
        return 0
    } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        return 1
    }
}

/// Diagnostic: prints exactly what would reach the companion (use while the app is closed or with CLAWD_HOME).
func listen(_ seconds: Double) -> Int32 {
    setvbuf(stdout, nil, _IOLBF, 0)
    let server = IPCServer { event in
        if let d = event.encoded() { print(String(decoding: d, as: UTF8.self)) }
    }
    guard server.start() else {
        print("Socket belegt – bitte die App beenden oder CLAWD_HOME setzen.")
        return 1
    }
    Thread.sleep(forTimeInterval: seconds)
    server.stop()
    return 0
}

switch args.first {
case "listen":
    exit(listen(args.count > 1 ? Double(args[1]) ?? 60 : 60))
case "observe":
    observe()
    exit(0)
case "config":
    exit(config(args.count > 1 ? args[1] : "", settings: args.count > 2 ? args[2] : nil))
default:
    print("usage: clawd-hook observe | listen [seconds] | config preview|status|install|uninstall")
    exit(64)
}
