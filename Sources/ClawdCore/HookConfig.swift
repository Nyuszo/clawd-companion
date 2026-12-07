import Foundation
import CryptoKit

/// Adds and removes only the companion's own observer hooks in a Claude Code settings file.
public struct HookConfig {
    public static let events = [
        "SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PermissionDenied",
        "PostToolUse", "PostToolUseFailure", "SubagentStart", "SubagentStop", "TaskCreated", "TaskCompleted",
        "Stop", "StopFailure", "PostModelSwitch", "PreCompact", "PostCompact", "Notification",
    ]
    /// Marks an entry as ours. Matched as a path suffix so a moved home directory is still recognised.
    public static let marker = "ClawdCompanion/bin/clawd-hook"

    public var settingsPath: String
    public var hookPath: String
    public var backupDir: String

    public init(settingsPath: String = Paths.claudeSettings, hookPath: String = Paths.hookBinary, backupDir: String = Paths.backups) {
        self.settingsPath = settingsPath
        self.hookPath = hookPath
        self.backupDir = backupDir
    }

    public enum Failure: Error, CustomStringConvertible {
        case unreadable(String), invalidJSON, unexpectedStructure, conflict
        public var description: String {
            switch self {
            case .unreadable(let p): return "Cannot read or write \(p)"
            case .invalidJSON: return "Settings file is not valid JSON; nothing was changed"
            case .unexpectedStructure: return "Settings file has an unexpected structure; nothing was changed"
            case .conflict: return "Settings file changed while editing; nothing was changed, please retry"
            }
        }
    }

    func handler(for event: String) -> JSON {
        var pairs = [JSON.Pair("type", .str("command")), JSON.Pair("command", .str(hookPath)),
                     JSON.Pair("args", .array([.str("observe")]))]
        // SessionEnd runs synchronously so it is not killed during teardown; all others never block Claude.
        if event != "SessionEnd" { pairs.append(JSON.Pair("async", .literal("true"))) }
        pairs.append(JSON.Pair("timeout", .literal("2")))
        return .object(pairs)
    }

    func isOurs(_ handler: JSON) -> Bool {
        guard let command = handler["command"]?.stringValue else { return false }
        return command == hookPath || command.hasSuffix(Self.marker)
    }

    /// Returns the tree without our handlers. Containers are only dropped if removing ours emptied them.
    func removing(from root: JSON) throws -> JSON {
        var root = root
        guard let hooks = root["hooks"] else { return root }
        guard let events = hooks.pairs else { throw Failure.unexpectedStructure }
        var newEvents: [JSON.Pair] = []
        var changed = false
        for var event in events {
            guard let groups = event.value.arrayValue else { newEvents.append(event); continue }
            var newGroups: [JSON] = []
            var removedHere = false
            for var group in groups {
                guard let handlers = group["hooks"]?.arrayValue, handlers.contains(where: isOurs) else {
                    newGroups.append(group); continue
                }
                removedHere = true
                let rest = handlers.filter { !isOurs($0) }
                if !rest.isEmpty { group["hooks"] = .array(rest); newGroups.append(group) }
            }
            changed = changed || removedHere
            if removedHere && newGroups.isEmpty { continue }
            event.value = .array(newGroups)
            newEvents.append(event)
        }
        if changed && newEvents.isEmpty { root["hooks"] = nil } else { root["hooks"] = .object(newEvents) }
        return root
    }

    func adding(to original: JSON) throws -> JSON {
        var root = try removing(from: original)
        guard root.pairs != nil else { throw Failure.unexpectedStructure }
        var hooks = root["hooks"] ?? .object([])
        guard hooks.pairs != nil else { throw Failure.unexpectedStructure }
        for event in Self.events {
            var groups: [JSON] = []
            if let existing = hooks[event] {
                guard let a = existing.arrayValue else { throw Failure.unexpectedStructure }
                groups = a
            }
            groups.append(.object([JSON.Pair("hooks", .array([handler(for: event)]))]))
            hooks[event] = .array(groups)
        }
        root["hooks"] = hooks
        return root
    }

    private var resolvedPath: String { (settingsPath as NSString).resolvingSymlinksInPath }

    private func load() throws -> (data: Data?, root: JSON) {
        let path = resolvedPath
        if !FileManager.default.fileExists(atPath: path) { return (nil, .object([])) }
        guard let data = FileManager.default.contents(atPath: path) else { throw Failure.unreadable(path) }
        if data.isEmpty { return (data, .object([])) }
        guard let root = try? JSON.parse(data) else { throw Failure.invalidJSON }
        guard root.pairs != nil else { throw Failure.unexpectedStructure }
        return (data, root)
    }

    public func installedEvents() -> [String] {
        guard let (_, root) = try? load(), let hooks = root["hooks"]?.pairs else { return [] }
        return hooks.filter { pair in
            (pair.value.arrayValue ?? []).contains { ($0["hooks"]?.arrayValue ?? []).contains(where: isOurs) }
        }.map { $0.key }
    }

    /// Human readable description of exactly what would be appended.
    public func preview() -> String {
        let fragment = JSON.object([JSON.Pair("hooks", .object(Self.events.map {
            JSON.Pair($0, .array([.object([JSON.Pair("hooks", .array([handler(for: $0)]))])]))
        }))])
        return fragment.serialized()
    }

    public static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Atomic, backed-up, conflict-checked rewrite. Returns the backup path (nil if nothing existed or changed).
    @discardableResult
    private func rewrite(_ transform: (JSON) throws -> JSON, beforeReplace: (() -> Void)? = nil) throws -> String? {
        let path = resolvedPath
        let (original, root) = try load()
        let next = try transform(root)
        if next == root { return nil }
        let output = Data((next.serialized() + "\n").utf8)
        _ = try JSONSerialization.jsonObject(with: output)

        let fm = FileManager.default
        var backup: String?
        var mode = 0o600
        if let original = original {
            mode = (try? fm.attributesOfItem(atPath: path)[.posixPermissions] as? Int) ?? 0o600
            try Paths.ensurePrivateDirectory(backupDir)
            let stamp = Int(Date().timeIntervalSince1970 * 1000)
            let b = "\(backupDir)/settings-\(stamp)-\(Self.hash(original).prefix(8)).json"
            guard fm.createFile(atPath: b, contents: original, attributes: [.posixPermissions: 0o600]) else { throw Failure.unreadable(b) }
            backup = b
        } else {
            try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        }
        let tmp = path + ".clawd-tmp"
        guard fm.createFile(atPath: tmp, contents: output, attributes: [.posixPermissions: mode]) else { throw Failure.unreadable(tmp) }
        beforeReplace?()
        guard fm.contents(atPath: path) == original else {
            try? fm.removeItem(atPath: tmp)
            throw Failure.conflict
        }
        guard rename(tmp, path) == 0 else { try? fm.removeItem(atPath: tmp); throw Failure.unreadable(path) }
        return backup
    }

    @discardableResult
    public func install() throws -> String? { try rewrite { try adding(to: $0) } }

    @discardableResult
    public func uninstall() throws -> String? { try rewrite { try removing(from: $0) } }

    /// Test hook for the concurrent modification check.
    public func installSimulatingConcurrentEdit(_ edit: @escaping () -> Void) throws {
        _ = try rewrite({ try adding(to: $0) }, beforeReplace: edit)
    }
}
