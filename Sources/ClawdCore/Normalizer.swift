import Foundation

public enum Redactor {
    static let sensitive = [
        ".env", "secret", "credential", "password", "passwd", "passwort", "token", "apikey", "api_key", "api-key",
        "id_rsa", "id_ed25519", "id_ecdsa", ".pem", ".key", ".p12", ".pfx", ".keystore", ".jks", "keychain",
        ".netrc", ".npmrc", ".pypirc", "cookie", "private", "wallet", "seed", "auth.json", ".kdbx",
    ]

    /// Removes control and bidi-override characters and bounds the length.
    public static func clean(_ s: String, max: Int) -> String {
        let filtered = s.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value)
        }
        let out = String(String.UnicodeScalarView(filtered))
        return out.count > max ? String(out.prefix(max - 1)) + "…" : out
    }

    public static func isSensitive(_ name: String) -> Bool {
        let n = name.lowercased()
        return sensitive.contains { n.contains($0) }
    }

    /// Basename only; nil + redacted flag when the name itself looks sensitive.
    public static func safeBasename(_ path: String) -> (name: String?, redacted: Bool) {
        let base = (path as NSString).lastPathComponent
        if base.isEmpty || base == "/" { return (nil, false) }
        // A harmless file name inside a secrets folder is still withheld.
        let parent = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent.lowercased()
        if isSensitive(base) || [".ssh", ".aws", ".gnupg", "secrets", "credentials"].contains(parent) { return (nil, true) }
        return (clean(base, max: 80), false)
    }

    /// Host only: no scheme, user info, port, path, query or fragment.
    public static func safeDomain(_ url: String) -> String? {
        guard let c = URLComponents(string: url), let scheme = c.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = c.host, !host.isEmpty else { return nil }
        return clean(host, max: 80)
    }
}

public enum Classifier {
    /// Looks only at the program words of a shell command. The command itself is never stored.
    public static func classifyCommand(_ command: String) -> ActivityEvent.Classification {
        let segments = command.lowercased().prefix(4000)
            .components(separatedBy: CharacterSet(charactersIn: ";&|\n"))
        var result = ActivityEvent.Classification.terminal
        // A line often does several things; the most telling one wins.
        let order: [ActivityEvent.Classification] = [.terminal, .build, .delete, .install, .commit, .push]
        func found(_ c: ActivityEvent.Classification) {
            if order.firstIndex(of: c)! > order.firstIndex(of: result)! { result = c }
        }
        for segment in segments {
            var words = segment.split(separator: " ").map(String.init)
            while let f = words.first, f.contains("=") || ["env", "sudo", "time", "nice", "npx", "bunx"].contains(f) { words.removeFirst() }
            guard let first = words.first else { continue }
            let program = (first as NSString).lastPathComponent
            let args = Array(words.dropFirst().prefix(4)).filter { !$0.hasPrefix("-") }
            let testRunners = ["pytest", "jest", "vitest", "mocha", "rspec", "phpunit", "ctest", "playwright", "clawd-tests"]
            let drivers = ["npm", "pnpm", "yarn", "bun", "cargo", "go", "swift", "make", "gradle", "gradlew", "mvn", "dotnet", "python", "python3", "deno", "bundle", "mix", "rake"]
            let sub = drivers.contains(program) ? args : []
            if testRunners.contains(program) || sub.prefix(2).contains(where: { $0 == "test" || $0.hasPrefix("test:") || $0 == "pytest" || $0 == "unittest" }) {
                return .test
            }
            var rest = Array(words.dropFirst())
            // "git -C folder -c a=b commit": step over git's own options.
            while program == "git", let f = rest.first, f.hasPrefix("-") { rest.removeFirst(f == "-c" ? min(2, rest.count) : 1) }
            let verb = (program == "git" ? rest.first : rest.first { !$0.hasPrefix("-") }) ?? ""
            let installers: [String: [String]] = [
                "npm": ["install", "i", "ci", "add"], "pnpm": ["install", "i", "add"], "yarn": ["install", "add"], "bun": ["install", "i", "add"],
                "pip": ["install"], "pip3": ["install"], "brew": ["install", "upgrade"], "apt": ["install"], "apt-get": ["install"],
                "cargo": ["add", "install"], "go": ["get", "install"], "bundle": ["install"], "gem": ["install"],
                "poetry": ["add", "install"], "uv": ["add", "sync"], "winget": ["install"],
            ]
            if program == "git" && verb == "push" { found(.push) }
            if program == "git" && verb == "commit" { found(.commit) }
            if installers[program]?.contains(verb) == true || (program == "uv" && args.prefix(2) == ["pip", "install"]) { found(.install) }
            if ["rm", "rmdir", "del", "trash", "remove-item"].contains(program) || (program == "git" && verb == "rm") { found(.delete) }
            let builders = ["make", "xcodebuild", "swiftc", "tsc", "webpack", "gradle", "gradlew", "mvn", "cmake", "ninja"]
            if builders.contains(program) || sub.prefix(2).contains(where: { $0 == "build" || $0.hasPrefix("build:") }) {
                found(.build)
            }
        }
        return result
    }

    public static func classify(tool: String, input: [String: Any]) -> ActivityEvent.Classification {
        switch tool {
        case "Read", "NotebookRead": return .read
        case "Write", "Edit", "MultiEdit", "NotebookEdit": return .write
        case "Grep", "Glob", "LS", "ToolSearch": return .search
        case "Bash", "PowerShell", "Monitor":
            return classifyCommand(input["command"] as? String ?? "")
        case "WebSearch": return .websearch
        case "WebFetch": return .browser
        case "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet": return .todo
        case "Agent", "Task", "Workflow", "SendMessage": return .agent
        case "AskUserQuestion", "ExitPlanMode": return .question
        default:
            guard tool.hasPrefix("mcp__") else { return .unknown }
            if tool.hasSuffix("__update_plan") { return .todo }
            // These open a dialog and wait for the user; no permission hook fires for them.
            let asks = ["__request_access", "__request_full_control", "__request_directory", "__propose_branch"]
            return asks.contains { tool.hasSuffix($0) } ? .question : .mcp
        }
    }

    /// "mcp__server__tool" → "server · tool"; opaque server ids are hidden.
    public static func displayTool(_ tool: String) -> String {
        guard tool.hasPrefix("mcp__") else { return tool }
        let parts = tool.dropFirst(5).components(separatedBy: "__")
        guard parts.count >= 2 else { return "MCP" }
        let server = parts[0]
        let opaque = server.count >= 32 && server.filter({ $0 == "-" }).count >= 4
        return "\(opaque ? "MCP" : server) · \(parts.dropFirst().joined(separator: " "))"
    }
}

/// Looks at the end of a session log for one thing only: the model id of the latest main reply.
enum TranscriptModel {
    static let tail: UInt64 = 512 * 1024

    static func last(_ path: String) -> String? {
        guard path.hasSuffix(".jsonl"), let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd(), (try? file.seek(toOffset: size > tail ? size - tail : 0)) != nil,
              let data = try? file.readToEnd() else { return nil }
        for line in data.split(separator: 10).reversed() {
            guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  obj["type"] as? String == "assistant", obj["isSidechain"] as? Bool != true,
                  let model = (obj["message"] as? [String: Any])?["model"] as? String,
                  model.hasPrefix("claude-"), model.count <= 64,
                  model.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._[]".contains($0)) }) else { continue }
            return model
        }
        return nil
    }
}

public enum HookNormalizer {
    public static let maxInputBytes = 16 * 1024 * 1024

    /// True if the last line of a reply is a question, ignoring Markdown and brackets after the mark.
    static func endsInQuestion(_ reply: String) -> Bool {
        let tail = String(reply.suffix(300)).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "*_`\"'“”)]")))
        return tail.hasSuffix("?") || tail.hasSuffix("？")
    }

    /// Maps a documented Claude Code hook payload to the reduced record. Unknown events yield nil.
    public static func normalize(_ data: Data, now: Double = Date().timeIntervalSince1970) -> ActivityEvent? {
        guard data.count <= maxInputBytes,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let name = obj["hook_event_name"] as? String,
              let session = obj["session_id"] as? String, !session.isEmpty, session.count <= 128 else { return nil }

        let kinds: [String: ActivityEvent.Kind] = [
            "SessionStart": .sessionStart, "SessionEnd": .sessionEnd, "UserPromptSubmit": .promptSubmitted,
            "PreToolUse": .toolRequested, "PermissionRequest": .permissionRequired, "PermissionDenied": .permissionDenied,
            "PostToolUse": .toolReturned, "PostToolUseFailure": .toolFailed, "SubagentStart": .agentStarted,
            "SubagentStop": .agentStopped, "TaskCreated": .taskCreated, "TaskCompleted": .taskCompleted,
            "Stop": .replyReady, "StopFailure": .replyFailed, "PostModelSwitch": .modelChanged,
            "PreCompact": .compactStarted, "PostCompact": .compactFinished, "Notification": .permissionRequired,
        ]
        guard let kind = kinds[name] else { return nil }
        // Only notifications that mean "a dialog is waiting"; their text is never forwarded.
        if name == "Notification" && !["permission_prompt", "elicitation_dialog"].contains(obj["notification_type"] as? String ?? "") { return nil }
        var e = ActivityEvent(sessionID: session, timestamp: now, kind: kind)
        // A submitted prompt only suggests that processing follows.
        if kind == .promptSubmitted { e.confidence = .inferred }

        func str(_ key: String, _ max: Int = 128) -> String? {
            (obj[key] as? String).flatMap { $0.isEmpty ? nil : Redactor.clean($0, max: max) }
        }
        if let cwd = obj["cwd"] as? String {
            e.projectAlias = Redactor.safeBasename(cwd).name
        }
        e.agentID = str("agent_id")
        // Model: only sent at session start and on a model switch. Effort: sent with tool events and Stop.
        e.model = str(kind == .modelChanged ? "to_model" : "model", 64)
        if let level = (obj["effort"] as? [String: Any])?["level"] as? String, ActivityEvent.efforts.contains(level) { e.effort = level }
        // Sessions that were already open never report their model, but their log names it on every reply.
        // Not right after a prompt: the log still holds the previous model then.
        let afterReply: [ActivityEvent.Kind] = [.toolRequested, .permissionRequired, .toolReturned, .toolFailed, .replyReady, .compactStarted]
        if e.model == nil, e.agentID == nil, afterReply.contains(kind), let path = obj["transcript_path"] as? String {
            e.model = TranscriptModel.last(path)
        }
        e.toolUseID = str("tool_use_id")
        e.taskID = str("task_id")
        if kind == .taskCreated || kind == .taskCompleted, let subject = str("task_subject", 80) {
            e.taskTitle = Redactor.isSensitive(subject) || subject.contains("/") ? nil : subject
        }
        if let d = obj["duration_ms"] as? NSNumber, d.intValue >= 0 { e.durationMS = d.intValue }

        if let tool = obj["tool_name"] as? String, !tool.isEmpty {
            e.tool = Redactor.clean(tool, max: 80)
            let input = obj["tool_input"] as? [String: Any] ?? [:]
            let c = Classifier.classify(tool: tool, input: input)
            e.classification = c
            if [.test, .build, .commit, .push, .install, .delete].contains(c) { e.confidence = .inferred }
            if let path = (input["file_path"] ?? input["notebook_path"]) as? String, c == .read || c == .write {
                let safe = Redactor.safeBasename(path)
                e.targetSafe = safe.name
                if safe.redacted { e.redacted = true }
            } else if tool == "WebFetch", let url = input["url"] as? String {
                e.targetSafe = Redactor.safeDomain(url)
            }
        }
        if kind == .toolFailed {
            e.errorCategory = (obj["is_interrupt"] as? Bool == true) ? "interrupted" : "tool_error"
        }
        if kind == .replyReady, e.agentID == nil, let reply = obj["last_assistant_message"] as? String, endsInQuestion(reply) { e.asks = true }
        if kind == .replyFailed { e.errorCategory = str("error_type", 40) ?? "api_error" }
        return e
    }
}
