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
            let builders = ["make", "xcodebuild", "swiftc", "tsc", "webpack", "gradle", "gradlew", "mvn", "cmake", "ninja"]
            if builders.contains(program) || sub.prefix(2).contains(where: { $0 == "build" || $0.hasPrefix("build:") }) {
                result = .build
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
        case "WebSearch", "WebFetch": return .browser
        case "Agent", "Task", "Workflow", "SendMessage": return .agent
        case "AskUserQuestion", "ExitPlanMode": return .question
        default:
            return tool.hasPrefix("mcp__") ? .mcp : .unknown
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

public enum HookNormalizer {
    public static let maxInputBytes = 16 * 1024 * 1024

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
        ]
        guard let kind = kinds[name] else { return nil }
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
            if c == .test || c == .build { e.confidence = .inferred }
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
        if kind == .replyFailed { e.errorCategory = str("error_type", 40) ?? "api_error" }
        return e
    }
}
