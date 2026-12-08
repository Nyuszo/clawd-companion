import Foundation

public struct Narration: Equatable {
    public var title: String
    public var detail: String?
    public var important: Bool
    public var isWork: Bool
}

/// Short deterministic labels. No model call, no raw content.
public struct Narrator {
    public var showTargets: Bool

    public init(showTargets: Bool = true) { self.showTargets = showTargets }

    public func target(_ c: ToolCall) -> String? {
        if c.redacted { return "protected file" }
        return showTargets ? c.target : nil
    }

    public func requested(_ c: ToolCall) -> String {
        switch c.classification {
        case .read: return "Reading"
        case .write: return "Writing"
        case .search: return "Searching"
        case .terminal: return "Running a command"
        case .test: return "Testing"
        case .build: return "Building"
        case .browser: return "Browsing"
        case .mcp: return "Using a tool"
        case .agent: return "Using agents"
        case .question: return "Waiting for you"
        case .commit: return "Committing"
        case .push: return "Pushing"
        case .install: return "Installing packages"
        case .delete: return "Deleting files"
        case .websearch: return "Searching the web"
        case .todo: return "Updating the task list"
        case .unknown: return "Working"
        }
    }

    private func line(_ c: ToolCall?) -> String? {
        guard let c = c else { return nil }
        if let tg = target(c) { return tg }
        return c.tool != "?" ? Classifier.displayTool(c.tool) : nil
    }

    public func narrate(_ status: SessionStatus, session: SessionState) -> Narration {
        func make(_ title: String, _ detail: String? = nil, important: Bool = false, work: Bool = true) -> Narration {
            Narration(title: title, detail: detail, important: important, isWork: work)
        }
        switch status {
        case .permission(let c):
            return make(c.classification == .question ? "Waiting for your answer" : "Needs your OK", line(c), important: true)
        case .failed(let c):
            return make(c == nil ? "API error" : "Tool failed", line(c), important: true)
        case .working(let c):
            var detail = line(c)
            let others = session.activeCalls.count - 1
            if others > 0 { detail = (detail.map { $0 + " " } ?? "") + "+\(others)" }
            return make(requested(c), detail)
        case .thinking: return make(session.lastResultDenied ? "Denied" : "Thinking")
        case .compacting: return make("Compacting context")
        case .asking: return make("Waiting for your answer", important: true, work: false)
        case .replyReady: return make("Done", important: true, work: false)
        case .stale: return make("No updates")
        case .idle: return make("Ready", work: false)
        case .ended: return make("Session ended", work: false)
        }
    }

    public func timelineText(_ e: ActivityEvent) -> String {
        let c = ToolCall(key: "", tool: e.tool ?? "?", classification: e.classification ?? .unknown, target: e.targetSafe,
                         redacted: e.redacted ?? false, confidence: e.confidence, requestedAt: 0, timestamp: e.timestamp)
        let what: String
        switch e.kind {
        case .sessionStart: what = "Session started"
        case .promptSubmitted: what = "Request sent"
        case .toolRequested: what = requested(c)
        case .permissionRequired: what = "Needs your OK"
        case .permissionDenied: what = "Denied"
        case .toolReturned: what = "Finished"
        case .toolFailed: what = e.errorCategory == "interrupted" ? "Interrupted" : "Tool failed"
        case .agentStarted: what = "Agent started"
        case .agentStopped: what = "Agent finished"
        case .taskCreated: what = "Task added"
        case .taskCompleted: what = "Task done"
        case .replyReady: what = "Done"
        case .replyFailed: what = "API error"
        case .sessionEnd: what = "Session ended"
        case .modelChanged: what = "Model changed"
        case .compactStarted: what = "Compacting context"
        case .compactFinished: what = "Context compacted"
        }
        var extra: [String] = []
        if let tg = target(c) { extra.append(tg) } else if let tool = e.tool { extra.append(Classifier.displayTool(tool)) }
        if let title = e.taskTitle, showTargets { extra.append(title) }
        return extra.isEmpty ? what : "\(what): \(extra.joined(separator: " · "))"
    }
}
