import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import ClawdCore

/// Scripted, clearly labelled demo (only with --demo). Never mixed with the real socket.
@MainActor
final class DemoPlayer: NSObject {
    private let model: AppModel
    private var step = 0
    init(model: AppModel) { self.model = model }

    static func event(_ kind: ActivityEvent.Kind, _ tool: String? = nil, _ c: ActivityEvent.Classification? = nil,
                      _ target: String? = nil, session: String = "demo-session", id: String? = nil) -> ActivityEvent {
        var e = ActivityEvent(sessionID: session, source: .demo, kind: kind)
        e.tool = tool; e.classification = c; e.targetSafe = target; e.toolUseID = id; e.projectAlias = "DemoProject"
        return e
    }

    private lazy var script: [(Double, ActivityEvent)] = [
        (2, Self.event(.promptSubmitted)),
        (3, Self.event(.toolRequested, "Read", .read, "Manual.md", id: "1")),
        (14, Self.event(.toolReturned, "Read", .read, "Manual.md", id: "1")),
        (4, Self.event(.toolRequested, "Grep", .search, id: "2")),
        (6, Self.event(.toolReturned, "Grep", .search, id: "2")),
        (3, Self.event(.toolRequested, "Edit", .write, "SettingsView.swift", id: "3")),
        (8, Self.event(.toolReturned, "Edit", .write, "SettingsView.swift", id: "3")),
        (1, Self.event(.toolRequested, "Bash", .test, id: "4")),
        (6, Self.event(.permissionRequired, "Bash", .test)),
        (6, Self.event(.toolFailed, "Bash", .test, id: "4")),
        (5, Self.event(.toolRequested, "WebFetch", .browser, "example.com", id: "5")),
        (6, Self.event(.toolReturned, "WebFetch", .browser, "example.com", id: "5")),
        (3, Self.event(.replyReady)),
    ]

    func start() { next() }

    @objc private func next() {
        if step > 0 {
            var e = script[(step - 1) % script.count].1
            let round = (step - 1) / script.count
            e.eventID = UUID().uuidString
            e.timestamp = Date().timeIntervalSince1970
            e.toolUseID = e.toolUseID.map { "\(round)-\($0)" }
            model.ingest(e)
        }
        let wait = script[step % script.count].0
        step += 1
        perform(#selector(next), with: nil, afterDelay: wait)
    }
}

/// Renders production frames and the real SwiftUI panels to files, for review and documentation.
@MainActor
enum Snapshot {
    static func run(into dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        contactSheet(dir)
        readingSequence(dir)
        sequence(dir + "/typing.gif", scene: .write)
        icon(dir)
        panels(dir)
        print("Snapshots written to \(dir)")
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .none
        return c
    }

    private static func png(_ image: CGImage, _ path: String) {
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func pose(_ scene: PetScene, after: Double, hover: Bool = false, drag: Bool = false, agents: Int = 0) -> Pose {
        var d = Director(seed: 3)
        var input = DirectorInput()
        input.scene = scene; input.hovering = hover; input.dragging = drag; input.agents = agents
        if hover { input.gazeX = 3.5; input.gazeY = -2 }
        var p = Pose()
        var t = 0.0
        while t <= after { p = d.update(input, at: t); t += 1.0 / 30 }
        return p
    }

    private static func reaction(after: Double = 0.7, _ change: (inout DirectorInput) -> Void) -> Pose {
        var d = Director(seed: 3)
        var input = DirectorInput()
        change(&input)
        var p = Pose()
        var t = 0.0
        while t <= after { p = d.update(input, at: t); t += 1.0 / 30 }
        return p
    }

    private static func woken(_ after: Double) -> Pose {
        var d = Director(seed: 3)
        var input = DirectorInput()
        input.scene = .sleep
        var t = 0.0
        while t < 1 { _ = d.update(input, at: t); t += 1.0 / 30 }
        input.scene = .idle
        var p = Pose()
        while t <= 1 + after { p = d.update(input, at: t); t += 1.0 / 30 }
        return p
    }

    private static func contactSheet(_ dir: String) {
        let items: [(String, Pose)] = [
            ("Idle", pose(.idle, after: 0.1)), ("Hover", pose(.idle, after: 0.8, hover: true)), ("Drag", pose(.idle, after: 0.5, drag: true)),
            ("Pick up book", pose(.read, after: 0.2)), ("Open cover", pose(.read, after: 0.55)), ("Reading", pose(.read, after: 1.4)),
            ("Page turn", turnPose(0.3)), ("Turning, middle", turnPose(0.62)), ("Code sheet", pose(.readCode, after: 1)),
            ("Compare", pose(.compare, after: 1.3)), ("Writing", pose(.write, after: 2.2)), ("Search", pose(.search, after: 1.4)),
            ("Browser", pose(.browser, after: 1.5)), ("Terminal", pose(.terminal, after: 1.5)), ("Test", pose(.test, after: 1.7)),
            ("Build", pose(.build, after: 2.1)), ("MCP", pose(.mcp, after: 1.5)), ("Agents", pose(.agents, after: 1, agents: 5)),
            ("Thinking", pose(.thinking, after: 1)), ("Permission", pose(.permission, after: 1)), ("Error", pose(.error, after: 0.5)),
            ("Done", pose(.done, after: 0.35)), ("Sleep", pose(.sleep, after: 1.5)), ("Offline", pose(.offline, after: 1)),
            ("Compact, loose", pose(.compacting, after: 0.5)), ("Compact, press", pose(.compacting, after: 1.0)), ("Compact, block", pose(.compacting, after: 1.4)),
            ("Commit", pose(.commit, after: 1.5)), ("Push", pose(.push, after: 1.6)), ("Install", pose(.install, after: 1.9)),
            ("Delete", pose(.delete, after: 1.0)), ("Web search", pose(.websearch, after: 1.2)), ("Task list", pose(.todo, after: 2.6)),
            ("Petted", reaction { $0.petting = true }), ("Greeting", reaction { $0.greeting = true }), ("Annoyed", reaction { $0.annoyed = true }),
            ("Falling", reaction(after: 0.05) { $0.fall = 0.12 }), ("Rubbing eyes", woken(0.4)), ("Yawning", woken(1.6)),
            ("Coffee", reaction(after: 1.2) { $0.tired = true; $0.scene = .write }), ("Sweating", reaction(after: 9) { $0.tired = true; $0.scene = .write }),
            ("Juggling", pose(.idle, after: 59.4)), ("Newspaper", pose(.idle, after: 94)), ("Ball", pose(.idle, after: 127.2)),
            ("Permission, 2nd", pose(.permission, after: 2.0)), ("Idle spark", pose(.idle, after: 25.2)),
        ]
        let cols = 6, cw = 400, ch = 372
        let rows = (items.count + cols - 1) / cols
        let ctx = context(cols * cw, rows * ch)
        ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.11, blue: 0.10, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: cols * cw, height: rows * ch))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (i, item) in items.enumerated() {
            let x = (i % cols) * cw, y = rows * ch - (i / cols + 1) * ch
            if let f = PetRenderer().render(item.1) { ctx.draw(f.image, in: CGRect(x: x + 6, y: y + 40, width: 388, height: 320)) }
            (item.0 as NSString).draw(at: NSPoint(x: x + 14, y: y + 10), withAttributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.white])
        }
        png(ctx.makeImage()!, dir + "/scenes.png")
    }

    static let spriteIntro = 12, spriteLoop = 48, spriteFPS = 12.0

    /// Frame strips for the Windows and Linux builds: transition from idle, then a loop.
    static func sprites(into dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        func strip(_ name: String, _ poses: [Pose]) {
            let ctx = context(194, 160 * poses.count)
            for (i, p) in poses.enumerated() {
                if let f = PetRenderer().render(p) {
                    ctx.draw(f.image, in: CGRect(x: 0, y: 160 * (poses.count - 1 - i), width: 194, height: 160))
                }
            }
            png(ctx.makeImage()!, dir + "/" + name + ".png")
        }
        let scenes: [PetScene] = [.idle, .sleep, .thinking, .read, .readCode, .write, .search, .browser, .terminal,
                                  .test, .build, .mcp, .agents, .permission, .error, .done,
                                  .commit, .push, .install, .delete, .websearch, .todo]
        for scene in scenes {
            var d = Director(seed: 3)
            var input = DirectorInput()
            var t = 0.0
            while t < 0.5 { _ = d.update(input, at: t); t += 1 / spriteFPS }
            input.scene = scene
            if scene == .agents { input.agents = 3 }
            var poses: [Pose] = []
            for _ in 0..<(spriteIntro + spriteLoop) { poses.append(d.update(input, at: t)); t += 1 / spriteFPS }
            strip(scene.rawValue, poses)
        }
        // Carried by the mouse (looped) and the short landing afterwards.
        var d = Director(seed: 3)
        var input = DirectorInput()
        var t = 0.0
        input.dragging = true
        var carried: [Pose] = []
        for _ in 0..<24 { carried.append(d.update(input, at: t)); t += 1 / spriteFPS }
        strip("drag", carried)
        input.dizzy = true
        input.dragging = false
        var spun = Director(seed: 5)
        var spinning: [Pose] = []
        for i in 0..<16 { spinning.append(spun.update(input, at: Double(i) / spriteFPS)) }
        strip("dizzy", spinning)
        input.dizzy = false
        input.dragging = false
        var landing: [Pose] = []
        for _ in 0..<4 { landing.append(d.update(input, at: t)); t += 1 / spriteFPS }
        strip("land", landing)
        // Reactions to the mouse, waking up, the coffee break and the pastimes.
        func record(_ name: String, _ frames: Int, from: Double = 1, before: PetScene = .idle, _ change: @escaping (inout DirectorInput, Double) -> Void) {
            var d = Director(seed: 3)
            var input = DirectorInput()
            input.scene = before
            var t = from - 1
            while t < from { _ = d.update(input, at: t); t += 1 / spriteFPS }
            var poses: [Pose] = []
            for i in 0..<frames {
                change(&input, Double(i) / spriteFPS)
                poses.append(d.update(input, at: from + Double(i) / spriteFPS))
            }
            strip(name, poses)
        }
        record("pet", 24) { i, _ in i.petting = true }
        record("greet", 14) { i, _ in i.greeting = true }
        record("annoyed", 24) { i, _ in i.annoyed = true }
        record("fall", 17) { i, e in i.fall = e }
        record("wake", 26, before: .sleep) { i, _ in i.scene = .idle }
        record("coffee", 72, before: .write) { i, _ in i.scene = .write; i.tired = true }
        record("spark", 72, from: 24) { _, _ in }
        record("juggle", 72, from: 58) { _, _ in }
        record("news", 72, from: 92) { _, _ in }
        record("ball", 72, from: 126) { _, _ in }

        // Eye tracking: 3 × 3 gaze directions, row major.
        var gaze: [Pose] = []
        for y in [-2.0, 0, 2] {
            for x in [-3.5, 0, 3.5] {
                var d = Director(seed: 3)
                var input = DirectorInput()
                input.gazeX = x; input.gazeY = y; input.cursorNear = true
                var p = Pose()
                var t = 0.0
                while t < 1.2 { p = d.update(input, at: t); t += 1.0 / 30 }
                gaze.append(p)
            }
        }
        strip("gaze", gaze)
        print("Sprites written to \(dir)")
    }

    private static func turnPose(_ at: Double) -> Pose {
        var p = pose(.read, after: 1.4)
        p.pageTurn = at; p.readLine = -1; p.eyeX = (4 * cos(.pi * at)).rounded(); p.eyeY = 2
        return p
    }

    /// Records the native choreography: open, scan, turn, scan, close.
    private static func readingSequence(_ dir: String) {
        var d = Director(seed: 5)
        var input = DirectorInput()
        var frames: [CGImage] = []
        var t = 0.0
        let step = 1.0 / 15
        while t < 11 {
            input.scene = t < 0.5 ? .idle : t < 9.8 ? .read : .done
            let p = d.update(input, at: t)
            if let f = PetRenderer().render(p) {
                let ctx = context(388, 320)
                ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.14, blue: 0.13, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: 388, height: 320))
                ctx.draw(f.image, in: CGRect(x: 0, y: 0, width: 388, height: 320))
                frames.append(ctx.makeImage()!)
            }
            t += step
        }
        let url = URL(fileURLWithPath: dir + "/reading_sequence.gif") as CFURL
        guard let gif = CGImageDestinationCreateWithURL(url, UTType.gif.identifier as CFString, frames.count, nil) else { return }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for f in frames {
            CGImageDestinationAddImage(gif, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: step]] as CFDictionary)
        }
        CGImageDestinationFinalize(gif)
    }

    private static func sequence(_ path: String, scene: PetScene) {
        var d = Director(seed: 5)
        var input = DirectorInput()
        var frames: [CGImage] = []
        var t = 0.0
        let step = 1.0 / 25
        while t < 5 {
            input.scene = t < 0.6 ? .idle : scene
            if let f = PetRenderer().render(d.update(input, at: t)) {
                let ctx = context(388, 320)
                ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.14, blue: 0.13, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: 388, height: 320))
                ctx.draw(f.image, in: CGRect(x: 0, y: 0, width: 388, height: 320))
                frames.append(ctx.makeImage()!)
            }
            t += step
        }
        guard let gif = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { return }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for f in frames {
            CGImageDestinationAddImage(gif, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: step]] as CFDictionary)
        }
        CGImageDestinationFinalize(gif)
    }

    /// The animated pictures of the README, recorded from the real choreography.
    static func animations(into dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        record(dir + "/demo.gif", [(.idle, 1), (.thinking, 2.2), (.read, 3), (.search, 2.4), (.write, 3), (.terminal, 2.2),
                                   (.compacting, 4), (.permission, 3.2), (.done, 2.4), (.idle, 0.8)])
        for (name, scene) in [("reading", PetScene.read), ("writing", .write), ("searching", .search), ("terminal", .terminal),
                              ("building", .build), ("thinking", .thinking), ("agents", .agents), ("waiting", .permission),
                              ("compacting", .compacting), ("done", .done),
                              ("committing", .commit), ("pushing", .push), ("installing", .install), ("deleting", .delete),
                              ("websearch", .websearch), ("tasks", .todo)] {
            record(dir + "/" + name + ".gif", [(.idle, 0.5), (scene, scene == .done ? 2.6 : 4)], agents: scene == .agents ? 3 : 0)
        }
        // The two idle moments only happen at certain times, so the clock starts just before them.
        record(dir + "/playing.gif", [(.idle, 4.6)], from: 23.6)
        record(dir + "/juggling.gif", [(.idle, 4.6)], from: 57.8)
        record(dir + "/newspaper.gif", [(.idle, 4.6)], from: 91.8)
        record(dir + "/sleeping.gif", [(.sleep, 4)])
    }

    private static func record(_ path: String, _ steps: [(PetScene, Double)], from start: Double = 0, agents: Int = 0) {
        var d = Director(seed: 5)
        var input = DirectorInput()
        var frames: [CGImage] = []
        let step = 1.0 / 20
        var t = start
        for (scene, duration) in steps {
            input.scene = scene
            input.agents = scene == .agents ? agents : 0
            let end = t + duration
            while t < end - step / 2 {
                if let f = PetRenderer().render(d.update(input, at: t)) {
                    let ctx = context(388, 320)
                    ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.14, blue: 0.13, alpha: 1))
                    ctx.fill(CGRect(x: 0, y: 0, width: 388, height: 320))
                    ctx.draw(f.image, in: CGRect(x: 0, y: 0, width: 388, height: 320))
                    frames.append(ctx.makeImage()!)
                }
                t += step
            }
        }
        guard let gif = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { return }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for f in frames {
            CGImageDestinationAddImage(gif, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: step]] as CFDictionary)
        }
        CGImageDestinationFinalize(gif)
    }

    private static func icon(_ dir: String) {
        guard let f = PetRenderer().render(Pose()) else { return }
        let ctx = context(1024, 1024)
        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
        ctx.addPath(tile)
        ctx.setFillColor(CGColor(srgbRed: 0.17, green: 0.14, blue: 0.13, alpha: 1))
        ctx.fillPath()
        // Figure occupies source x 18…79, y 13…58: centre that region in the tile.
        let k = 11.5
        ctx.draw(f.image, in: CGRect(x: 512 - 48.5 * k, y: 512 - (80 - 35.5) * k, width: 97 * k, height: 80 * k))
        png(ctx.makeImage()!, dir + "/icon.png")
    }

    private static func host<V: View>(_ view: V, _ path: String, dark: Bool, size: NSSize? = nil) {
        let hosting = NSHostingView(rootView: view.background(UI.background))
        let s = size ?? hosting.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: s), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        hosting.frame = NSRect(origin: .zero, size: s)
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        hosting.layoutSubtreeIfNeeded()
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        window.orderOut(nil)
    }

    private static func panels(_ dir: String) {
        let prefs = Preferences(store: UserDefaults(suiteName: "clawd-snapshot-\(getpid())")!)
        let model = AppModel(prefs: prefs)
        model.markDemo()
        for e in [DemoPlayer.event(.promptSubmitted), DemoPlayer.event(.toolRequested, "Read", .read, "LauncherView.swift", id: "a")] { model.ingest(e) }
        var other = DemoPlayer.event(.toolRequested, "Bash", .terminal, session: "second-session", id: "b")
        other.projectAlias = "SecondProject"
        model.ingest(other)
        var ask = DemoPlayer.event(.permissionRequired, "Bash", .terminal, session: "second-session")
        ask.projectAlias = "SecondProject"
        model.ingest(ask)

        let bubble = BubbleState()
        _ = bubble.update(title: "Reading", detail: "LauncherView.swift", important: false)
        host(BubbleView(state: bubble), dir + "/ui-bubble.png", dark: true)
        host(QuickBar(activity: {}, settings: {}), dir + "/ui-quickbar.png", dark: true)
        host(ActivityCenterView(model: model, prefs: prefs, expanded: ["second-session"]), dir + "/ui-activity.png", dark: true, size: NSSize(width: 480, height: 360))
        host(SettingsView(prefs: prefs, discord: DiscordStatus(model: model), resetPosition: {}), dir + "/ui-settings.png", dark: true, size: NSSize(width: 420, height: 600))
        UserDefaults.standard.removePersistentDomain(forName: "clawd-snapshot-\(getpid())")
    }
}
