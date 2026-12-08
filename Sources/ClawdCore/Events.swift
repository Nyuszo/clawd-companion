import Foundation

/// Reduced, allow-listed activity record. Nothing else crosses the IPC boundary.
public struct ActivityEvent: Codable, Equatable {
    public enum Kind: String, Codable {
        case sessionStart = "session_start"
        case promptSubmitted = "prompt_submitted"
        case toolRequested = "tool_requested"
        case permissionRequired = "permission_required"
        case permissionDenied = "permission_denied"
        case toolReturned = "tool_returned"
        case toolFailed = "tool_failed"
        case agentStarted = "agent_started"
        case agentStopped = "agent_stopped"
        case taskCreated = "task_created"
        case taskCompleted = "task_completed"
        case replyReady = "reply_ready"
        case replyFailed = "reply_failed"
        case sessionEnd = "session_end"
        case modelChanged = "model_changed"
        case compactStarted = "compact_started"
        case compactFinished = "compact_finished"
    }
    public enum Source: String, Codable {
        case hook = "claude_code_hook"
        case demo
    }
    public enum Confidence: String, Codable { case confirmed, inferred, unknown }
    public enum Classification: String, Codable, CaseIterable {
        case read, write, search, terminal, test, build, browser, mcp, agent, question, unknown
        case commit, push, install, delete, websearch, todo
    }

    public var version = 1
    public var eventID: String
    public var sessionID: String
    public var timestamp: Double
    public var source: Source
    public var kind: Kind
    public var confidence: Confidence
    public var projectAlias: String?
    public var tool: String?
    public var toolUseID: String?
    public var targetSafe: String?
    public var agentID: String?
    public var taskID: String?
    public var taskTitle: String?
    public var durationMS: Int?
    public var classification: Classification?
    public var errorCategory: String?
    /// True when the target was withheld because it looked sensitive.
    public var redacted: Bool?
    public var model: String?
    public var effort: String?
    /// The reply ended in a question. The reply itself is never forwarded.
    public var asks: Bool?

    public init(eventID: String = UUID().uuidString, sessionID: String, timestamp: Double = Date().timeIntervalSince1970,
                source: Source = .hook, kind: Kind, confidence: Confidence = .confirmed) {
        self.eventID = eventID
        self.sessionID = sessionID
        self.timestamp = timestamp
        self.source = source
        self.kind = kind
        self.confidence = confidence
    }

    public static let maxWireBytes = 4096
    public static let efforts = ["low", "medium", "high", "xhigh", "max"]

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// Strict decode for data arriving over the socket: size, version and field lengths are checked.
    public static func decode(_ data: Data) -> ActivityEvent? {
        guard data.count <= maxWireBytes,
              var e = try? JSONDecoder().decode(ActivityEvent.self, from: data),
              e.version == 1, !e.sessionID.isEmpty, e.sessionID.count <= 128, e.eventID.count <= 128,
              e.timestamp.isFinite, e.timestamp > 0 else { return nil }
        e.projectAlias = e.projectAlias.map { Redactor.clean($0, max: 80) }
        e.tool = e.tool.map { Redactor.clean($0, max: 80) }
        e.targetSafe = e.targetSafe.map { Redactor.clean($0, max: 160) }
        e.taskTitle = e.taskTitle.map { Redactor.clean($0, max: 80) }
        e.errorCategory = e.errorCategory.map { Redactor.clean($0, max: 80) }
        e.model = e.model.map { Redactor.clean($0, max: 64) }
        e.effort = e.effort.flatMap { efforts.contains($0) ? $0 : nil }
        return e
    }
}
