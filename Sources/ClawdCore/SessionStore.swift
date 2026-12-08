import Foundation

public struct ToolCall: Equatable {
    public var key: String
    public var tool: String
    public var classification: ActivityEvent.Classification
    public var target: String?
    public var redacted: Bool
    public var confidence: ActivityEvent.Confidence
    public var requestedAt: Double   // monotonic
    public var timestamp: Double     // wall clock of the event
}

public struct SessionState: Equatable {
    public var id: String
    public var source: ActivityEvent.Source = .hook
    public var projectAlias: String?
    public var model: String?
    public var effort: String?
    public var activeCalls: [ToolCall] = []
    public var finishedCalls: [String] = []
    public var permission: ToolCall?
    public var agents: Set<String> = []
    public var tasks: [String: (title: String?, done: Bool)] = [:]
    public var turnActive = false
    /// When the running turn began, on the same clock as `lastSeen`.
    public var turnStartedAt: Double?
    public var compactingSince: Double?
    public var askedAt: Double?
    public var lastResult: ToolCall?
    public var lastResultFailed = false
    public var lastResultDenied = false
    public var errorAt: Double?
    public var errorCategory: String?
    public var replyAt: Double?
    public var replyUnseen = false
    public var turnBoundary: Double = 0     // wall clock of last prompt / stop
    public var resultTimes: [String: Double] = [:]
    public var lastSeen: Double = 0         // monotonic
    public var lastWall: Double = 0
    public var endedAt: Double?             // wall clock
    public var timeline: [ActivityEvent] = []

    public var tasksDone: Int { tasks.values.filter { $0.done }.count }
    public var openTaskTitle: String? { tasks.sorted { $0.key < $1.key }.first { !$0.value.done }?.value.title }

    public static func == (a: SessionState, b: SessionState) -> Bool {
        a.id == b.id && a.timeline == b.timeline && a.activeCalls == b.activeCalls && a.permission == b.permission
    }
}

public enum SessionStatus: Equatable {
    case permission(ToolCall)
    case failed(ToolCall?)
    case working(ToolCall)
    case thinking
    case compacting
    case replyReady
    case asking
    case stale(ToolCall?)
    case idle
    case ended

    /// Higher wins when choosing which session the pet follows.
    public var priority: Int {
        switch self {
        case .permission: return 7
        case .failed: return 6
        case .working, .compacting: return 5
        case .thinking: return 4
        case .replyReady, .asking: return 3
        case .stale: return 2
        case .idle: return 1
        case .ended: return 0
        }
    }
}

public struct SessionStore {
    public private(set) var sessions: [String: SessionState] = [:]
    public var pinnedSessionID: String?
    public var staleAfter: Double = 120
    public var errorShownFor: Double = 8
    public var replyShownFor: Double = 6
    private var seen: [String] = []
    private var seenSet: Set<String> = []

    public init() {}

    @discardableResult
    public mutating func apply(_ e: ActivityEvent, now: Double) -> Bool {
        guard !seenSet.contains(e.eventID) else { return false }
        seen.append(e.eventID)
        seenSet.insert(e.eventID)
        if seen.count > 2000 { seenSet.subtract(seen.prefix(500)); seen.removeFirst(500) }

        var s = sessions[e.sessionID] ?? SessionState(id: e.sessionID)
        // Tombstone: only a newer session_start (resume) may revive an ended session.
        if let end = s.endedAt {
            guard e.kind == .sessionStart, e.timestamp > end else { return false }
            s = SessionState(id: e.sessionID)
        }
        s.source = e.source
        s.projectAlias = e.projectAlias ?? s.projectAlias
        // A subagent may run on its own settings; show the main session's.
        if e.agentID == nil {
            s.model = e.model ?? s.model
            s.effort = e.effort ?? s.effort
        }
        s.lastSeen = now
        s.lastWall = max(s.lastWall, e.timestamp)
        s.timeline.append(e)
        if s.timeline.count > 100 { s.timeline.removeFirst(s.timeline.count - 100) }

        let key = e.toolUseID ?? "\(e.tool ?? "?")|\(e.targetSafe ?? "")"
        let call = ToolCall(key: key, tool: e.tool ?? "?", classification: e.classification ?? .unknown,
                            target: e.targetSafe, redacted: e.redacted ?? false, confidence: e.confidence,
                            requestedAt: now, timestamp: e.timestamp)
        // Events that belong to a turn which has already been closed must not reopen it.
        let late = e.timestamp < s.turnBoundary

        // Anything that shows Claude moving on ends a compaction whose PostCompact never arrived.
        if [.sessionStart, .promptSubmitted, .toolRequested, .replyReady, .replyFailed, .sessionEnd].contains(e.kind) { s.compactingSince = nil }

        if [.promptSubmitted, .toolRequested, .replyFailed, .sessionEnd].contains(e.kind) && !late { s.askedAt = nil }

        switch e.kind {
        case .sessionStart, .modelChanged:
            break
        case .compactStarted:
            if !late { s.compactingSince = now }
        case .compactFinished:
            s.compactingSince = nil
        case .sessionEnd:
            s.endedAt = e.timestamp
            s.activeCalls = []; s.permission = nil; s.agents = []; s.turnActive = false
        case .promptSubmitted:
            if !late {
                s.turnBoundary = e.timestamp
                s.activeCalls = []; s.permission = nil; s.turnActive = true
                s.errorAt = nil; s.replyAt = nil; s.replyUnseen = false
            }
        case .toolRequested:
            let alreadyDone = e.toolUseID.map { s.finishedCalls.contains($0) } ?? false
            if !late && !alreadyDone {
                s.turnActive = true; s.replyAt = nil; s.errorAt = nil
                s.activeCalls.removeAll { $0.key == key }
                if s.permission?.tool == "?" { s.permission = nil }
                s.activeCalls.append(call)
                if s.activeCalls.count > 32 { s.activeCalls.removeFirst() }
                if call.classification == .question { s.permission = call }
            }
        case .permissionRequired:
            // PermissionRequest carries no tool_use_id; drop it if that tool already returned later.
            if !late && (s.resultTimes[call.tool] ?? 0) < e.timestamp {
                var p = call
                if let asking = s.activeCalls.last(where: { $0.tool == p.tool }) {
                    p.key = asking.key
                    if p.target == nil { p.target = asking.target }
                }
                // The later notification names no tool, so it never replaces a more precise request.
                if p.tool != "?" || s.permission == nil { s.permission = p }
                s.turnActive = true
            }
        case .permissionDenied, .toolReturned, .toolFailed:
            let match = s.activeCalls.last { e.toolUseID != nil ? $0.key == key : $0.tool == call.tool }
            if let id = e.toolUseID {
                s.finishedCalls.append(id)
                if s.finishedCalls.count > 200 { s.finishedCalls.removeFirst(50) }
            }
            s.activeCalls.removeAll { $0.key == (match?.key ?? key) }
            s.resultTimes[call.tool] = max(s.resultTimes[call.tool] ?? 0, e.timestamp)
            if let p = s.permission, p.timestamp <= e.timestamp {
                // Only the asking call itself answers the request, unless no other call of that tool is left.
                let answered = p.tool == call.tool && (match?.key == p.key || !s.activeCalls.contains { $0.tool == p.tool })
                if p.tool == "?" || answered { s.permission = nil }
            }
            if !late {
                s.lastResult = match.map { m in var c = call; c.target = call.target ?? m.target; return c } ?? call
                s.lastResultFailed = e.kind == .toolFailed
                s.lastResultDenied = e.kind == .permissionDenied
                if e.kind == .toolFailed && e.errorCategory != "interrupted" {
                    s.errorAt = now; s.errorCategory = e.errorCategory
                }
            }
        case .agentStarted:
            s.agents.insert(e.agentID ?? e.eventID)
        case .agentStopped:
            if let id = e.agentID { s.agents.remove(id) }
        case .taskCreated, .taskCompleted:
            if let id = e.taskID {
                let done = e.kind == .taskCompleted || (s.tasks[id]?.done ?? false)
                s.tasks[id] = (e.taskTitle ?? s.tasks[id]?.title, done)
            }
        case .replyReady, .replyFailed:
            if !late {
                s.turnBoundary = e.timestamp
                s.activeCalls = []; s.permission = nil; s.turnActive = false
                if e.kind == .replyReady {
                    s.replyAt = now; s.replyUnseen = true; s.errorAt = nil
                    s.askedAt = e.asks == true ? now : nil
                } else {
                    s.errorAt = now; s.errorCategory = e.errorCategory
                    s.lastResult = nil; s.lastResultFailed = true
                }
            }
        }
        if !s.turnActive { s.turnStartedAt = nil }
        else if s.turnStartedAt == nil || (e.kind == .promptSubmitted && !late) { s.turnStartedAt = now }
        sessions[e.sessionID] = s
        prune(now: now)
        return true
    }

    public func status(of s: SessionState, now: Double) -> SessionStatus {
        if s.endedAt != nil { return .ended }
        let silent = now - s.lastSeen
        // A pending decision stays visible; it only turns stale after a long silence.
        if let p = s.permission { return silent > staleAfter * 15 ? .stale(p) : .permission(p) }
        if let t = s.errorAt, now - t < errorShownFor { return .failed(s.lastResult) }
        if let t = s.compactingSince, now - t < 600 { return .compacting }
        if let c = s.activeCalls.last { return silent > staleAfter ? .stale(c) : .working(c) }
        if s.turnActive { return silent > staleAfter ? .stale(s.lastResult) : .thinking }
        // An open question outlasts the short "done" cheer, but not for ever.
        if let t = s.askedAt, now - t < 1800 { return .asking }
        if let t = s.replyAt, now - t < replyShownFor { return .replyReady }
        return .idle
    }

    /// The session the pet follows: the pinned one, otherwise highest priority, then newest.
    public func focus(now: Double) -> (SessionState, SessionStatus)? {
        if let id = pinnedSessionID, let s = sessions[id], s.endedAt == nil { return (s, status(of: s, now: now)) }
        return sessions.values
            .filter { $0.endedAt == nil }
            .map { ($0, status(of: $0, now: now)) }
            .max { ($0.1.priority, $0.0.lastSeen) < ($1.1.priority, $1.0.lastSeen) }
    }

    public mutating func markSeen() {
        for k in sessions.keys { sessions[k]?.replyUnseen = false }
    }

    public mutating func clearHistory() {
        sessions = [:]; seen = []; seenSet = []; pinnedSessionID = nil
    }

    public mutating func prune(now: Double) {
        for (id, s) in sessions {
            let age = now - s.lastSeen
            if (s.endedAt != nil && age > 600) || age > 6 * 3600 { sessions[id] = nil }
        }
        while sessions.count > 40, let oldest = sessions.values.min(by: { $0.lastSeen < $1.lastSeen }) {
            sessions[oldest.id] = nil
        }
    }
}
