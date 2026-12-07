import AppKit
import SwiftUI
import ServiceManagement
import ClawdCore

enum AppearanceMode: String, CaseIterable { case system, light, dark }

/// The few settings the app has.
@MainActor
final class Preferences: ObservableObject {
    private let store: UserDefaults
    private var loading = true

    @Published var size: Double { didSet { save("size", size) } }
    @Published var theme: Theme { didSet { save("theme", theme.rawValue) } }
    @Published var outline: Bool { didSet { save("outline", outline) } }
    @Published var appearance: AppearanceMode { didSet { save("appearance", appearance.rawValue) } }
    @Published var showBubble: Bool { didSet { save("showBubble", showBubble) } }
    @Published var showTargets: Bool { didSet { save("showTargets", showTargets) } }
    @Published var alwaysOnTop: Bool { didSet { save("alwaysOnTop", alwaysOnTop) } }
    @Published var discord: Bool { didSet { save("discord", discord) } }
    @Published var discordAppID: String { didSet { save("discordAppID", discordAppID) } }

    init(store: UserDefaults = .standard) {
        self.store = store
        size = store.object(forKey: "size") as? Double ?? 100
        theme = store.string(forKey: "theme").flatMap(Theme.init(rawValue:)) ?? .terracotta
        outline = store.object(forKey: "outline") as? Bool ?? true
        appearance = store.string(forKey: "appearance").flatMap(AppearanceMode.init(rawValue:)) ?? .dark
        showBubble = store.object(forKey: "showBubble") as? Bool ?? true
        showTargets = store.object(forKey: "showTargets") as? Bool ?? true
        alwaysOnTop = store.object(forKey: "alwaysOnTop") as? Bool ?? true
        discord = store.object(forKey: "discord") as? Bool ?? false
        discordAppID = store.string(forKey: "discordAppID") ?? ""
        loading = false
    }

    var changed: (() -> Void)?
    private func save(_ key: String, _ value: Any) {
        guard !loading else { return }
        store.set(value, forKey: key)
        changed?()
    }

    var narrator: Narrator { Narrator(showTargets: showTargets) }
    /// Follows the macOS accessibility setting.
    var motionReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSLog("Clawd: login item change failed: \(error.localizedDescription)") }
            objectWillChange.send()
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let prefs: Preferences
    @Published private(set) var store = SessionStore()
    private(set) var server: IPCServer?
    private(set) var demo = false
    let startedAt = ProcessInfo.processInfo.systemUptime
    private var lastActivity = ProcessInfo.processInfo.systemUptime

    init(prefs: Preferences) { self.prefs = prefs }

    var now: Double { ProcessInfo.processInfo.systemUptime }

    func startListening() -> Bool {
        let server = IPCServer { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ingest(event) } }
        }
        guard server.start() else { return false }
        self.server = server
        return true
    }

    func markDemo() { demo = true }

    func ingest(_ event: ActivityEvent) {
        guard store.apply(event, now: now) else { return }
        lastActivity = now
    }

    struct Focus {
        var session: SessionState?
        var status: SessionStatus?
        var scene: PetScene
        var narration: Narration?
    }

    func focus() -> Focus {
        let f = store.focus(now: now)
        let scene = PetScene.from(status: f?.1, session: f?.0, codeAsSheet: false, idleFor: now - lastActivity, sleepAfter: 300)
        var narration = f.map { prefs.narrator.narrate($0.1, session: $0.0) }
        if demo, narration != nil { narration!.title = "DEMO · " + narration!.title }
        return Focus(session: f?.0, status: f?.1, scene: scene, narration: narration)
    }

    func wake() { lastActivity = now }
    func markSeen() { store.markSeen() }
    func clearHistory() { store.clearHistory() }

    func sessionName(_ s: SessionState) -> String { s.projectAlias ?? "Session " + String(s.id.prefix(6)) }

    // MARK: Supported launch paths (documented claude:// links)
    static func openClaude() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
