import Foundation
import ClawdCore

// Small self-contained test runner: Command Line Tools ship without XCTest.
var passed = 0, failed = 0
func check(_ ok: Bool, _ name: String, line: UInt = #line) {
    if ok { passed += 1; print("PASS \(name)") } else { failed += 1; print("FAIL \(name) (line \(line))") }
}
func payload(_ d: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: d) }
func hook(_ event: String, _ extra: [String: Any] = [:], at t: Double) -> ActivityEvent {
    var d: [String: Any] = ["hook_event_name": event, "session_id": "s1", "cwd": "/Users/x/work/DemoProject"]
    d.merge(extra) { _, b in b }
    return HookNormalizer.normalize(payload(d), now: t)!
}
func read(_ event: String, _ id: String, _ file: String = "/a/b/LauncherView.swift", at t: Double) -> ActivityEvent {
    hook(event, ["tool_name": "Read", "tool_use_id": id, "tool_input": ["file_path": file]], at: t)
}

// MARK: normalisation and redaction (S01, S02, E10)
do {
    let e = read("PreToolUse", "t1", at: 1)
    check(e.kind == .toolRequested && e.targetSafe == "LauncherView.swift" && e.classification == .read, "S01 file path reduced to basename")
    check(!String(decoding: e.encoded()!, as: UTF8.self).contains("/a/b"), "S01 full path never leaves the hook")
    let s = read("PreToolUse", "t2", "/p/.env.local", at: 1)
    check(s.targetSafe == nil && s.redacted == true, "S01 sensitive basename redacted")
    check(read("PreToolUse", "t3", "/Users/x/.ssh/config", at: 1).redacted == true, "S01 file inside secrets folder redacted")
    let w = hook("PreToolUse", ["tool_name": "WebFetch", "tool_input": ["url": "https://user:pw@example.com:8443/a?token=abc#f"]], at: 1)
    check(w.targetSafe == "example.com", "S01 URL reduced to host")
    let b = hook("PreToolUse", ["tool_name": "Bash", "tool_input": ["command": "curl -H 'Authorization: Bearer SECRET123' https://x"]], at: 1)
    check(!String(decoding: b.encoded()!, as: UTF8.self).contains("SECRET123"), "S01 command text never forwarded")
    let p = hook("UserPromptSubmit", ["prompt": "my private prompt"], at: 1)
    check(!String(decoding: p.encoded()!, as: UTF8.self).contains("private prompt"), "S01 prompt never forwarded")
    check(Classifier.classifyCommand("cd app && npm run test:unit") == .test, "classify npm test")
    check(Classifier.classifyCommand("CI=1 npx vitest run") == .test, "classify npx vitest")
    check(Classifier.classifyCommand("swift build -c release") == .build, "classify swift build")
    check(Classifier.classifyCommand("grep -r test src") == .terminal, "grep for 'test' is not a test run")
    check(Classifier.displayTool("mcp__1a59c906-04da-521d-bda7-7f71b9f9e01c__batch") == "MCP · batch", "opaque MCP server id hidden")
    check(HookNormalizer.normalize(payload(["hook_event_name": "BrandNewEvent", "session_id": "s"]), now: 1) == nil, "E10 unknown hook ignored")
    check(HookNormalizer.normalize(payload(["hook_event_name": "Stop"]), now: 1) == nil, "E10 missing session id ignored")
    check(HookNormalizer.normalize(Data("{oops".utf8), now: 1) == nil, "S02 malformed input rejected")
    check(ActivityEvent.decode(Data(repeating: 65, count: 5000)) == nil, "S02 oversize wire data rejected")
    check(ActivityEvent.decode(e.encoded()!) == e, "wire round trip")
}

// MARK: reducer (E03, E04, E05, E06, E07, E09)
do {
    var s = SessionStore()
    s.apply(read("PreToolUse", "a", at: 10), now: 1)
    s.apply(read("PreToolUse", "b", "/x/Other.swift", at: 11), now: 2)
    s.apply(read("PostToolUse", "a", at: 12), now: 3)
    check(s.sessions["s1"]!.activeCalls.map { $0.key } == ["b"], "E03 parallel calls resolve independently")

    let dup = read("PreToolUse", "c", at: 13)
    check(s.apply(dup, now: 4) && !s.apply(dup, now: 4), "E04 duplicate event ignored")

    var o = SessionStore()
    o.apply(read("PostToolUse", "late", at: 21), now: 1)
    o.apply(read("PreToolUse", "late", at: 20), now: 1.1)
    check(o.sessions["s1"]!.activeCalls.isEmpty, "E04 request arriving after its result stays finished")

    o.apply(hook("Stop", at: 30), now: 2)
    o.apply(read("PreToolUse", "old", at: 25), now: 2.1)
    check(o.status(of: o.sessions["s1"]!, now: 2.2) == .replyReady, "E04/E07 stale request cannot reopen a finished turn")
    check(Narrator().narrate(.replyReady, session: o.sessions["s1"]!).title == "Done", "E07 Stop means reply ready, not project done")

    o.apply(hook("SessionEnd", at: 40), now: 3)
    o.apply(read("PreToolUse", "zombie", at: 41), now: 3.1)
    check(o.status(of: o.sessions["s1"]!, now: 3.2) == .ended && o.focus(now: 3.2) == nil, "E04 ended session is not revived")

    var p = SessionStore()
    p.apply(hook("PreToolUse", ["tool_name": "Bash", "tool_use_id": "q", "tool_input": ["command": "rm x"]], at: 50), now: 1)
    p.apply(hook("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "rm x"]], at: 51), now: 2)
    if case .permission = p.status(of: p.sessions["s1"]!, now: 3) { check(true, "E05 permission shown") } else { check(false, "E05 permission shown") }
    p.apply(hook("PermissionDenied", ["tool_name": "Bash", "tool_use_id": "q", "tool_input": [:], "reason": "no"], at: 52), now: 3)
    check(p.sessions["s1"]!.permission == nil && p.sessions["s1"]!.activeCalls.isEmpty, "E05 denial resolves the pending call")

    var late = SessionStore()
    late.apply(hook("PostToolUse", ["tool_name": "Bash", "tool_use_id": "z", "tool_input": [:]], at: 62), now: 1)
    late.apply(hook("PermissionRequest", ["tool_name": "Bash", "tool_input": [:]], at: 61), now: 1.1)
    check(late.sessions["s1"]!.permission == nil, "E05 late permission request after result ignored")

    var f = SessionStore()
    f.apply(read("PreToolUse", "e", at: 70), now: 1)
    f.apply(hook("PostToolUseFailure", ["tool_name": "Read", "tool_use_id": "e", "tool_input": [:], "error": "boom secret"], at: 71), now: 2)
    if case .failed = f.status(of: f.sessions["s1"]!, now: 3) { check(true, "E06 tool failure shown as error") } else { check(false, "E06 tool failure shown as error") }
    check(f.status(of: f.sessions["s1"]!, now: 20) == .thinking, "E06 error does not stay forever")

    var st = SessionStore()
    st.apply(read("PreToolUse", "h", at: 80), now: 0)
    if case .stale = st.status(of: st.sessions["s1"]!, now: 500) { check(true, "E09 silent call becomes stale") } else { check(false, "E09 silent call becomes stale") }
    let n = Narrator().narrate(st.status(of: st.sessions["s1"]!, now: 1), session: st.sessions["s1"]!)
    check(n.title == "Reading" && n.detail == "LauncherView.swift", "narration names the requested read")
    st.apply(read("PostToolUse", "h", at: 81), now: 2)
    check(Narrator().narrate(.thinking, session: st.sessions["s1"]!).title == "Thinking", "narration stops claiming a read after its result")

    var ten = SessionStore()
    for i in 0..<10 {
        ten.apply(read("PreToolUse", "r\(i)", "/d/File\(i).md", at: Double(100 + i * 2)), now: Double(i))
        ten.apply(read("PostToolUse", "r\(i)", "/d/File\(i).md", at: Double(101 + i * 2)), now: Double(i) + 0.1)
    }
    check(ten.sessions["s1"]!.lastResult?.target == "File9.md", "A03 last target wins after 10 quick reads")
}

// MARK: choreography (A01, A02, A03, A04, A07)
func run(_ d: inout Director, _ input: DirectorInput, from: Double, to: Double, _ each: (Pose, Double) -> Void = { _, _ in }) -> Pose {
    var t = from
    var last = Pose()
    while t <= to { last = d.update(input, at: t); each(last, t); t += 1.0 / 30 }
    return last
}
do {
    var d = Director()
    var input = DirectorInput()
    input.scene = .idle
    _ = run(&d, input, from: 0, to: 1)
    input.scene = .read
    var openings: [Double] = [], xs: [Double] = [], ys: [Double] = []
    var lines = Set<Int>(), turned = false, blinked = false
    _ = run(&d, input, from: 1, to: 14) { p, t in
        if t < 2 { openings.append(p.presence) }
        if p.presence == 1 { xs.append(p.eyeX); ys.append(p.eyeY) }
        if p.readLine >= 0 && p.presence == 1 { lines.insert(p.readLine) }
        if p.pageTurn != nil { turned = true }
        if p.lid >= 1 { blinked = true }
    }
    check(openings == openings.sorted() && openings.first! < 0.1 && openings.last! == 1, "A01 book opens gradually")
    check(lines == [0, 1, 2, 3, 4, 5], "A01 eyes visit all six lines")
    check(xs.min()! <= -3.5 && xs.max()! >= 3.5 && ys.min()! >= 1 && ys.max()! <= 4, "A01 gaze stays inside the face")
    check(turned && d.pagesTurned >= 1, "A01 page is turned")
    check(blinked, "A01 blinks while reading")

    // Interrupt in the middle of a page turn.
    var t = 14.0
    while d.update(input, at: t).pageTurn == nil && t < 40 { t += 1.0 / 30 }
    input.scene = .permission
    var gone: Double?
    _ = run(&d, input, from: t, to: t + 1) { p, now in if gone == nil && p.prop == .none && p.pageTurn == nil { gone = now - t } }
    check(gone != nil && gone! <= 0.25, "A02 permission clears the book and page quickly (\(gone ?? -1)s)")

    var q = Director()
    var i2 = DirectorInput()
    i2.scene = .read
    _ = run(&q, i2, from: 0, to: 2)
    var minPresence = 1.0
    var now = 2.0
    for k in 0..<20 {
        i2.scene = k % 2 == 0 ? .thinking : .read
        _ = run(&q, i2, from: now, to: now + 0.3) { p, _ in minPresence = min(minPresence, p.presence) }
        now += 0.3
    }
    check(minPresence == 1, "A03 quick reads do not flap the book")

    i2.scene = .read; i2.hovering = true; i2.gazeX = 3; i2.gazeY = -3
    let up = run(&q, i2, from: now, to: now + 0.5)
    check(up.eyeY < 0 && up.prop == .book, "A04 hover lifts the gaze, book stays")
    i2.hovering = false
    let back = run(&q, i2, from: now + 0.5, to: now + 1.5)
    check(back.eyeY >= 1, "A04 gaze returns to the page")

    var r = Director()
    var i3 = DirectorInput()
    i3.reduceMotion = true; i3.scene = .read
    var poses: [Pose] = []
    _ = run(&r, i3, from: 0, to: 8) { p, _ in poses.append(p) }
    check(poses.allSatisfy { $0 == poses[0] } && poses[0].presence == 1, "A07 reduced motion shows one static key pose")

    var sc = Director()
    var i4 = DirectorInput()
    i4.scene = .write
    _ = run(&sc, i4, from: 0, to: 1)
    i4.scene = .terminal
    var lowest = 1.0
    let term = run(&sc, i4, from: 1, to: 2) { p, _ in lowest = min(lowest, p.presence) }
    check(lowest == 1 && term.screen == .terminal, "write → terminal keeps the laptop open")
}

// MARK: renderer symmetry and gaze (V3.1)
do {
    let frame = PetRenderer().render(Pose())!
    let w = PetRenderer.pixelWidth, h = PetRenderer.pixelHeight
    var asym = 0, solid = 0
    for y in 0..<h {
        for x in 0..<w / 2 {
            let a = frame.mask[y * w + x] > 128, b = frame.mask[y * w + (w - 1 - x)] > 128
            if a != b { asym += 1 }
            if a { solid += 1 }
        }
    }
    check(asym == 0 && solid > 1000, "V3.1 neutral silhouette is mirror symmetric (\(asym) differing pixels)")
    let data = frame.image.dataProvider!.data! as Data
    var colorAsym = 0
    for y in 0..<110 {
        for x in 0..<w / 2 {
            let i = y * frame.image.bytesPerRow + x * 4, j = y * frame.image.bytesPerRow + (w - 1 - x) * 4
            if data[i..<i + 4] != data[j..<j + 4] { colorAsym += 1 }
        }
    }
    check(colorAsym == 0, "V3.1 eyes and details are mirrored (\(colorAsym) differing pixels)")
    check(frame.isSolid(x: w / 2, y: 60) && !frame.isSolid(x: 4, y: 4), "A06 hit mask: body solid, corner click-through")

    var d = Director()
    var input = DirectorInput()
    let first = d.update(input, at: 0)
    input.scene = .write; _ = run(&d, input, from: 0, to: 2)
    input.scene = .idle; input.hovering = true; _ = run(&d, input, from: 2, to: 3)
    input.hovering = false; input.dragging = true; _ = run(&d, input, from: 3, to: 3.5)
    input.dragging = false; input.idleMotion = false
    var end = run(&d, input, from: 3.5, to: 6)
    end.lid = first.lid
    check(end == first, "V3.1 neutral pose restored after work, hover and drag")

    var sector: Int?
    check(Gaze.direction(dx: 4, dy: 3, previousSector: &sector) == (0, 0), "gaze dead zone")
    check(Gaze.direction(dx: 100, dy: 0, previousSector: &sector).x > 3, "gaze looks right")
    check(Gaze.direction(dx: 500, dy: 0, previousSector: &sector) == (0, 0), "gaze neutral when cursor is far")
}

// MARK: hook configuration (S03, S04)
do {
    let dir = NSTemporaryDirectory() + "clawd-test-\(UUID().uuidString)"
    try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let path = dir + "/settings.json"
    let original = """
    {
      "permissions": {
        "defaultMode": "default"
      },
      "mcpServers": {
        "demo": {
          "command": "node",
          "args": [
            "a/b.js"
          ]
        }
      },
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo \\"fremd\\" \\u00e4"
              }
            ]
          }
        ]
      },
      "zeta": 1.50,
      "alpha": true
    }

    """
    try! original.write(toFile: path, atomically: true, encoding: .utf8)
    chmod(path, 0o600)
    let cfg = HookConfig(settingsPath: path, hookPath: "/Users/x/Library/Application Support/ClawdCompanion/bin/clawd-hook", backupDir: dir + "/backups")
    let backup = try! cfg.install()
    let after = try! String(contentsOfFile: path, encoding: .utf8)
    check(backup != nil && (try? String(contentsOfFile: backup!, encoding: .utf8)) == original, "S03 backup equals original")
    check(cfg.installedEvents().count == HookConfig.events.count, "S03 all events installed")
    check(after.contains("echo \\\"fremd\\\" \\u00e4") && after.contains("\"zeta\": 1.50") && after.range(of: "\"permissions\"")!.lowerBound < after.range(of: "\"alpha\"")!.lowerBound, "S03 foreign entries byte-preserved and in order")
    let mode = try! FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as! Int
    check(mode == 0o600, "S03 file permissions preserved")
    check(try! cfg.install() == nil, "S03 repeated install is a no-op")

    // The user changes something after installation.
    let edited = after.replacingOccurrences(of: "\"alpha\": true", with: "\"alpha\": false,\n  \"added\": \"later\"")
    try! edited.write(toFile: path, atomically: true, encoding: .utf8)
    _ = try! cfg.uninstall()
    let removed = try! String(contentsOfFile: path, encoding: .utf8)
    check(cfg.installedEvents().isEmpty && removed.contains("\"added\": \"later\"") && removed.contains("fremd"), "S04 uninstall keeps later and foreign changes")
    check(removed == original.replacingOccurrences(of: "\"alpha\": true", with: "\"alpha\": false,\n  \"added\": \"later\""), "S04 result is exactly original plus later edit")
    check(try! cfg.uninstall() == nil, "S04 uninstall is idempotent")

    do {
        try cfg.installSimulatingConcurrentEdit { try! "{\"x\": 1}".write(toFile: path, atomically: true, encoding: .utf8) }
        check(false, "S03 concurrent edit aborts")
    } catch { check((try? String(contentsOfFile: path, encoding: .utf8)) == "{\"x\": 1}", "S03 concurrent edit aborts") }

    let custom = HookConfig(settingsPath: path, hookPath: "/tmp/elsewhere/bin/clawd-hook", backupDir: dir + "/backups")
    try! original.write(toFile: path, atomically: true, encoding: .utf8)
    _ = try! custom.install()
    _ = try! custom.uninstall()
    check((try? String(contentsOfFile: path, encoding: .utf8)) == original, "S04 custom hook location is still recognised and removed")

    try! "not json".write(toFile: path, atomically: true, encoding: .utf8)
    check((try? cfg.install()) == nil && (try? String(contentsOfFile: path, encoding: .utf8)) == "not json", "S03 invalid file left untouched")
}

// MARK: IPC (E08)
do {
    let dir = "/tmp/clawd-ipc-\(getpid())"
    let sock = dir + "/s.sock"
    check(!IPCClient.send(Data("x".utf8), to: sock), "E08 no companion: send fails fast without error")
    var got: [ActivityEvent] = []
    let lock = NSLock()
    let server = IPCServer(path: sock) { e in lock.lock(); got.append(e); lock.unlock() }
    check(server.start(), "socket server starts")
    let mode = try! FileManager.default.attributesOfItem(atPath: sock)[.posixPermissions] as! Int
    check(mode == 0o600, "socket is user-only")
    IPCClient.send(read("PreToolUse", "ipc", at: 1).encoded()!, to: sock)
    IPCClient.send(Data("garbage".utf8), to: sock)
    Thread.sleep(forTimeInterval: 0.5)
    check(got.count == 1 && got[0].toolUseID == "ipc" && server.rejected == 1, "event delivered, garbage rejected")
    check(!IPCServer(path: sock) { _ in }.start(), "second instance cannot take over the socket")
    server.stop()
    try? FileManager.default.removeItem(atPath: dir)
}

// Discord status
do {
    check(ModelName.pretty("claude-sonnet-5-5") == "Sonnet 5.5" && ModelName.pretty("claude-haiku-5-5-20261001[1m]") == "Haiku 5.5"
          && ModelName.pretty("us.anthropic.claude-opus-5-5-v1:0") == "Opus 5.5" && ModelName.pretty("other") == "other", "D01 model names")
    let start = HookNormalizer.normalize(Data(#"{"hook_event_name":"SessionStart","session_id":"d","model":"claude-sonnet-5-5"}"#.utf8))!
    let tool = HookNormalizer.normalize(Data(#"{"hook_event_name":"PreToolUse","session_id":"d","tool_name":"Edit","tool_use_id":"1","effort":{"level":"medium"},"tool_input":{"file_path":"/x/SecretPlan.md"}}"#.utf8))!
    let sub = HookNormalizer.normalize(Data(#"{"hook_event_name":"PreToolUse","session_id":"d","tool_name":"Read","tool_use_id":"2","agent_id":"a","effort":{"level":"max"}}"#.utf8))!
    var st = SessionStore()
    for e in [start, tool, sub] { st.apply(e, now: 1) }
    let session = st.sessions["d"]!
    check(ModelName.label(model: session.model, effort: session.effort) == "Sonnet 5.5-medium", "D02 label from hooks, subagent ignored")
    let switched = HookNormalizer.normalize(Data(#"{"hook_event_name":"PostModelSwitch","session_id":"d","from_model":"claude-sonnet-5-5","to_model":"claude-opus-5-5"}"#.utf8))!
    st.apply(switched, now: 2)
    check(st.sessions["d"]!.model == "claude-opus-5-5", "D03 model switch followed")
    let activity = DiscordActivity(details: DiscordActivity.text(for: st.status(of: session, now: 1))!, state: "Sonnet 5.5-medium", start: 1)
    let wire = String(decoding: DiscordClient.frame(1, activity.json), as: UTF8.self)
    check(!wire.contains("SecretPlan") && !wire.contains("/x/") && wire.contains("Sonnet 5.5-medium"), "D04 no file names reach Discord")
    check(DiscordClient.validAppID("123456789012345678") && !DiscordClient.validAppID("abc"), "D05 application id check")

    // A stand-in Discord socket checks handshake and SET_ACTIVITY framing.
    let dir = "/tmp/cd-\(getpid())"
    try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: dir) }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array((dir + "/discord-ipc-0").utf8)) }
    let server = socket(AF_UNIX, SOCK_STREAM, 0)
    _ = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    listen(server, 1)
    var received: [String] = []
    let done = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        let c = accept(server, nil, nil)
        for reply in [["cmd": "DISPATCH", "evt": "READY"], ["cmd": "SET_ACTIVITY"]] {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let n = read(c, &buffer, buffer.count)
            if n > 8 { received.append(String(decoding: buffer[8..<n], as: UTF8.self)) }
            let out = DiscordClient.frame(1, reply)
            _ = out.withUnsafeBytes { write(c, $0.baseAddress, out.count) }
        }
        close(c)
        done.signal()
    }
    let client = DiscordClient(directory: dir)
    let ok = (try? client.set(activity, appID: "123456789012345678")) != nil
    _ = done.wait(timeout: .now() + 3)
    close(server)
    check(ok && received.count == 2 && received[0].contains("123456789012345678") && received[1].contains("SET_ACTIVITY"), "D06 handshake and activity sent")
    check((try? DiscordClient(directory: dir + "/none").set(nil, appID: "123456789012345678")) == nil, "D07 Discord not running is an error, not a crash")
}

// Model from the session log, permission display, compaction
do {
    let log = NSTemporaryDirectory() + "clawd-log-\(getpid()).jsonl"
    defer { try? FileManager.default.removeItem(atPath: log) }
    let lines = [#"{"type":"user","message":{"content":"SECRETPROMPT claude-fake-1"}}"#,
                 #"{"type":"assistant","isSidechain":false,"message":{"model":"claude-sonnet-5-5","content":"SECRETREPLY"}}"#,
                 #"{"type":"assistant","isSidechain":true,"message":{"model":"claude-haiku-5-5"}}"#,
                 #"{"type":"assistant","isSidechain":false,"message":{"model":"<synthetic>"}}"#]
    try! (lines.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8)
    let e = hook("PreToolUse", ["tool_name": "Read", "tool_use_id": "m1", "transcript_path": log], at: 1)
    check(e.model == "claude-sonnet-5-5", "M01 model of the main session read from its log")
    let wire = String(decoding: e.encoded()!, as: UTF8.self)
    check(!wire.contains("SECRET") && !wire.contains("jsonl"), "M02 nothing else from the log leaves the hook")
    check(hook("PreToolUse", ["tool_name": "Read", "agent_id": "a", "transcript_path": log], at: 1).model == nil, "M03 subagent events do not read the log")
    check(hook("UserPromptSubmit", ["transcript_path": log], at: 1).model == nil, "M04 no stale model right after a prompt")
    check(hook("Stop", ["transcript_path": log + ".missing.jsonl"], at: 1).model == nil, "M05 missing log is harmless")

    func bash(_ event: String, _ id: String?, _ t: Double) -> ActivityEvent {
        var d: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "ls"]]
        if let id = id { d["tool_use_id"] = id }
        return hook(event, d, at: t)
    }
    func waiting(_ s: SessionStore) -> Bool { if case .permission = s.status(of: s.sessions["s1"]!, now: 5) { return true }; return false }
    var p = SessionStore()
    p.apply(bash("PreToolUse", "quick", 1), now: 1)
    p.apply(bash("PreToolUse", "asks", 2), now: 2)
    p.apply(bash("PermissionRequest", nil, 3), now: 3)
    p.apply(bash("PostToolUse", "quick", 4), now: 4)
    check(waiting(p), "P01 a parallel call of the same tool does not hide the request")
    p.apply(bash("PostToolUse", "asks", 5), now: 5)
    check(!waiting(p), "P02 request cleared when its own call returns")

    check(HookNormalizer.normalize(payload(["hook_event_name": "Notification", "session_id": "s1", "notification_type": "idle_prompt"]), now: 1) == nil,
          "P03 other notifications ignored")
    let n = hook("Notification", ["notification_type": "permission_prompt", "message": "SECRETMESSAGE"], at: 2)
    check(n.kind == .permissionRequired && !String(decoding: n.encoded()!, as: UTF8.self).contains("SECRET"), "P04 permission notification, text dropped")
    var q = SessionStore()
    q.apply(hook("UserPromptSubmit", at: 1), now: 1)
    q.apply(n, now: 2)
    check(waiting(q), "P05 notification alone shows the request")
    q.apply(bash("PostToolUse", "x", 3), now: 3)
    check(!waiting(q), "P06 and is cleared by the next result")

    var a = SessionStore()
    a.apply(hook("PreToolUse", ["tool_name": "mcp__computer-use__request_access", "tool_use_id": "g"], at: 1), now: 1)
    check(waiting(a), "P07 access dialogs count as waiting for you")

    var c = SessionStore()
    c.apply(hook("UserPromptSubmit", at: 1), now: 1)
    c.apply(hook("PreCompact", ["trigger": "auto", "custom_instructions": "SECRET"], at: 2), now: 2)
    check(c.status(of: c.sessions["s1"]!, now: 3) == .compacting, "C01 compaction shown")
    check(PetScene.from(status: .compacting, session: c.sessions["s1"], codeAsSheet: false, idleFor: 0, sleepAfter: 300) == .compacting, "C02 own scene")
    check(DiscordActivity.text(for: .compacting) == "Compacting context", "C03 Discord text")
    c.apply(hook("PostCompact", ["trigger": "auto", "compact_summary": "SECRET"], at: 4), now: 4)
    check(c.status(of: c.sessions["s1"]!, now: 5) == .thinking, "C04 ends with PostCompact")
    check(HookConfig.events.contains("PreCompact") && HookConfig.events.contains("PostCompact") && HookConfig.events.contains("Notification"),
          "C05 new events are registered")
}

// A reply that ends in a question leaves the buttons up
do {
    func stop(_ text: String, _ t: Double) -> ActivityEvent { hook("Stop", ["last_assistant_message": text], at: t) }
    check(stop("Fertig.\n\nSoll ich **veröffentlichen?**\n", 1).asks == true, "Q01 closing question detected")
    check(stop("Why? Because.\nDone.", 1).asks == nil, "Q02 a question earlier in the reply does not count")
    check(!String(decoding: stop("SECRETTEXT?", 1).encoded()!, as: UTF8.self).contains("SECRET"), "Q03 only yes or no leaves the hook")
    var s = SessionStore()
    s.apply(hook("UserPromptSubmit", at: 1), now: 1)
    s.apply(stop("Publish now?", 2), now: 2)
    func status(_ now: Double) -> SessionStatus { s.status(of: s.sessions["s1"]!, now: now) }
    check(status(100) == .asking, "Q04 stays visible until answered")
    check(PetScene.from(status: .asking, session: s.sessions["s1"], codeAsSheet: false, idleFor: 100, sleepAfter: 50) == .permission, "Q05 pet holds up the buttons")
    check(DiscordActivity.text(for: .asking) == "Waiting for an answer", "Q06 Discord text")
    check(status(2000) == .idle, "Q07 given up after half an hour")
    s.apply(hook("UserPromptSubmit", at: 3), now: 3)
    check(status(4) == .thinking, "Q08 cleared by the answer")
}

do {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800), size = CGSize(width: 194, height: 160)
    func at(_ y: CGFloat, effect: Bool = false, prop: Bool = false) -> CGFloat {
        Placement.clamp(CGPoint(x: 300, y: y), window: size, scale: 2, area: screen, effectAbove: effect, propShown: prop).y
    }
    check(at(-999) + 160 - 57 * 2 == 0, "W01 feet reach the bottom edge")
    check(at(9999) + 160 - 12 * 2 == 800, "W02 head reaches the top edge")
    check(at(-999, prop: true) + 160 - 72 * 2 == 0, "W03 held things stay visible")
    check(at(9999, effect: true) + 160 - 2 * 2 == 800, "W04 dots stay visible")
}

do {
    func carried(_ distance: CGFloat, over seconds: Double) -> Dizziness {
        var d = Dizziness()
        d.pickUp()
        for i in 0...30 { d.carried(to: CGPoint(x: distance * CGFloat(i) / 30, y: 0), at: 1 + seconds * Double(i) / 30) }
        return d
    }
    check(!carried(600, over: 0.8).active(at: 2), "Y01 gentle moving is fine")
    check(carried(1500, over: 0.3).active(at: 2), "Y02 flinging makes dizzy")
    check(!carried(1500, over: 0.3).active(at: 6), "Y03 it passes")
    var input = DirectorInput()
    input.scene = .write
    input.dizzy = true
    var director = Director()
    let pose = run(&director, input, from: 0, to: 1)
    check(pose.eyes == .dizzy && pose.stars != nil && pose.prop == .none, "Y04 spinning eyes and stars")
}
do {
    func shown(_ s: SessionStatus?, _ open: Bool, _ quiet: Double) -> String? { DiscordActivity.details(status: s, claudeOpen: open, quietFor: quiet) }
    check(shown(.stale(nil), true, 200) == "Waiting for a reply", "Z01 a long silence keeps the status")
    check(shown(nil, true, .infinity) == "Claude is open", "Z02 open without a session")
    check(shown(.idle, true, 4000) == "Waiting for the next task", "Z03 stays while open")
    check(shown(.idle, false, 4000) == nil && shown(nil, false, .infinity) == nil, "Z04 gone when Claude is closed")
    check(ClaudeProgram.isCommandLine("/usr/local/bin/claude") && ClaudeProgram.isCommandLine("/x/share/claude/versions/2.1.0"), "Z05 terminal version")
    check(!ClaudeProgram.isCommandLine("/Applications/X.app/Contents/MacOS/ClawdCompanion"), "Z06 not the pet itself")
}

do {
    func c(_ s: String) -> ActivityEvent.Classification { Classifier.classifyCommand(s) }
    check(c("git commit -m x") == .commit && c("git -C /a/b commit") == .commit, "N01 commit")
    check(c("git add . && git commit -m x && git push") == .push, "N02 push wins")
    check(c("npm install") == .install && c("pip install requests") == .install && c("brew upgrade") == .install, "N03 install")
    check(c("rm -rf build") == .delete && c("git rm a.txt") == .delete, "N04 delete")
    check(c("npm test && git push") == .test, "N05 tests still win")
    check(c("git log --oneline") == .terminal && c("echo git push") == .terminal, "N06 talking about it is not doing it")
    check(Classifier.classify(tool: "WebSearch", input: [:]) == .websearch && Classifier.classify(tool: "TodoWrite", input: [:]) == .todo
          && Classifier.classify(tool: "mcp__x__update_plan", input: [:]) == .todo, "N07 web search and task list")
}
do {
    var stroke = Petting()
    for (i, x) in [0.0, 30, 0, 30, 0, 30].enumerated() { stroke.pointer(x: x, over: true, at: 1 + Double(i) * 0.2) }
    check(stroke.active(at: 2.1) && !stroke.active(at: 5), "R01 petting is noticed and passes")
    var pass = Petting()
    for i in 0..<10 { pass.pointer(x: Double(i) * 15, over: true, at: 1 + Double(i) * 0.1) }
    check(!pass.active(at: 2), "R02 passing over is not petting")
    var mood = ClickMood()
    mood.click(at: 1)
    check(mood.greeting(at: 1.5) && !mood.annoyed(at: 1.5), "R03 one click greets")
    for i in 0..<4 { mood.click(at: 1.2 + Double(i) * 0.2) }
    check(mood.annoyed(at: 2) && !mood.greeting(at: 2) && !mood.annoyed(at: 9), "R04 many clicks annoy for a while")
    func after(_ input: DirectorInput, _ seconds: Double, from first: DirectorInput = DirectorInput()) -> Pose {
        var d = Director(seed: 3)
        _ = run(&d, first, from: 0, to: 1)
        return run(&d, input, from: 1.04, to: 1 + seconds)
    }
    var input = DirectorInput()
    input.petting = true
    check(after(input, 0.5).hearts != nil, "R05 hearts")
    input = DirectorInput(); input.annoyed = true
    check(after(input, 0.5).angry, "R06 annoyed")
    input = DirectorInput(); input.fall = 0.1
    check(after(input, 0.2).bodyDY < -5, "R07 falls from above")
    var asleep = DirectorInput(); asleep.scene = .sleep
    check(after(DirectorInput(), 0.5, from: asleep).rub != nil && after(DirectorInput(), 1.5, from: asleep).yawn, "R08 rubs eyes, then yawns")
    input = DirectorInput(); input.scene = .write; input.tired = true
    let pause = after(input, 2)
    check(pause.prop == .coffee && pause.sweat != nil, "R09 coffee break during long work")
    check(after(input, 12).prop == .laptop && after(input, 12).sweat != nil, "R10 back to work, still sweating")
    var plays: [IdlePlay] = []
    var d = Director(seed: 3)
    _ = run(&d, DirectorInput(), from: 0, to: 140) { p, _ in if let k = p.play, plays.last != k { plays.append(k) } }
    check(plays == [.juggle, .news, .ball], "R11 pastimes take turns")
    for scene in [PetScene.commit, .push, .install, .delete, .websearch, .todo] {
        var work = DirectorInput(); work.scene = scene
        check(after(work, 1.5).prop == scene.prop && scene.prop != .none, "R12 \(scene) has its own prop")
    }
    var s = SessionStore()
    s.apply(hook("UserPromptSubmit", at: 1), now: 1)
    s.apply(read("PreToolUse", "a", at: 2), now: 700)
    check(s.sessions["s1"]?.turnStartedAt == 1, "R13 the turn's start is kept")
}

print("\n\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
