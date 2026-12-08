import AppKit
import ClawdCore

/// Mirrors the current activity to Discord, only while the user has switched it on.
@MainActor
final class DiscordStatus: NSObject, ObservableObject {
    @Published private(set) var message = "Off"
    private let model: AppModel
    private let queue = DispatchQueue(label: "clawd.discord")
    private let client = DiscordClient()
    private var timer: Timer?
    private var sent: DiscordActivity?
    private var sentAt = 0.0
    private var startedAt: Int?
    private var label: String?
    private var busy = false

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    /// Starts or stops the clock according to the settings.
    func apply() {
        let prefs = model.prefs
        guard prefs.discord, DiscordClient.validAppID(prefs.discordAppID) else {
            let wasOn = timer != nil
            timer?.invalidate(); timer = nil
            sent = nil; startedAt = nil
            // Closing the connection also removes the presence.
            if wasOn { queue.async { [client] in client.close() } }
            message = prefs.discord ? "Enter your Discord Application ID" : "Off"
            return
        }
        if timer == nil {
            message = "Connects while Claude is open"
            let t = Timer(timeInterval: 3, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    /// The desktop app, or Claude Code running in a terminal.
    private static func claudeIsOpen() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").isEmpty { return true }
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var path = [CChar](repeating: 0, count: 4096)
        return pids.prefix(max(0, Int(count))).contains { pid in
            proc_pidpath(pid, &path, UInt32(path.count)) > 0 && ClaudeProgram.isCommandLine(String(cString: path))
        }
    }

    private func current() -> DiscordActivity? {
        let focus = model.store.focus(now: model.now)
        guard let details = DiscordActivity.details(status: focus?.1, claudeOpen: Self.claudeIsOpen(),
                                                    quietFor: focus.map { model.now - $0.0.lastSeen } ?? .infinity) else { return nil }
        if let session = focus?.0, let known = ModelName.label(model: session.model, effort: session.effort) { label = known }
        let start = startedAt ?? Int(Date().timeIntervalSince1970)
        startedAt = start
        return DiscordActivity(details: details, state: label ?? "Claude Code", start: start)
    }

    @objc private func tick() {
        let wanted = current()
        if wanted == nil { startedAt = nil }
        // Discord limits how often the presence may change.
        // An unchanged status is sent again now and then, so it returns after a Discord restart.
        guard !busy, model.now - sentAt >= (wanted != sent ? 5 : 30), wanted != sent || wanted != nil else { return }
        busy = true
        sentAt = model.now
        let appID = model.prefs.discordAppID
        queue.async { [client] in
            let result: Result<Void, Error> = Result { try client.set(wanted, appID: appID) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.finished(wanted, result) }
            }
        }
    }

    private func finished(_ activity: DiscordActivity?, _ result: Result<Void, Error>) {
        busy = false
        guard timer != nil else { return }
        switch result {
        case .success:
            sent = activity
            message = activity.map { "Showing: \($0.details) · \($0.state)" } ?? "Connected, nothing to show"
        case .failure(let error):
            sent = nil
            switch error as? DiscordClient.Failure {
            case .notRunning: message = "Discord is not running"
            case .rejected(let why): message = "Discord refused: \(why)"
            default: message = "Connection to Discord lost"
            }
        }
    }
}
