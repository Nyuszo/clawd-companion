import AppKit
import SwiftUI
import AVFoundation
import ServiceManagement
import ClawdCore

enum BubbleMode: String, CaseIterable { case always, work, hover, important, off }
enum BubblePlacement: String, CaseIterable { case auto, above, below }
enum AppearanceMode: String, CaseIterable { case system, light, dark }

/// User preferences. Every property here changes behaviour somewhere in the app.
@MainActor
final class Preferences: ObservableObject {
    private let store: UserDefaults
    private var loading = true

    @Published var language: Language { didSet { save("language", language.rawValue) } }
    @Published var size: Double { didSet { save("size", size) } }
    @Published var opacity: Double { didSet { save("opacity", opacity) } }
    @Published var theme: Theme { didSet { save("theme", theme.rawValue) } }
    @Published var outline: Bool { didSet { save("outline", outline) } }
    @Published var appearance: AppearanceMode { didSet { save("appearance", appearance.rawValue) } }
    @Published var alwaysOnTop: Bool { didSet { save("alwaysOnTop", alwaysOnTop) } }
    @Published var showOverFullscreen: Bool { didSet { save("showOverFullscreen", showOverFullscreen) } }
    @Published var reduceMotion: Bool { didSet { save("reduceMotion", reduceMotion) } }
    @Published var speed: Double { didSet { save("speed", speed) } }
    @Published var props: Bool { didSet { save("props", props) } }
    @Published var idleMotion: Bool { didSet { save("idleMotion", idleMotion) } }
    @Published var codeAsSheet: Bool { didSet { save("codeAsSheet", codeAsSheet) } }
    @Published var sleepMinutes: Double { didSet { save("sleepMinutes", sleepMinutes) } }
    @Published var miniMode: Bool { didSet { save("miniMode", miniMode) } }
    @Published var cursorTracking: Bool { didSet { save("cursorTracking", cursorTracking) } }
    @Published var proximity: Double { didSet { save("proximity", proximity) } }
    @Published var hoverDelayMS: Double { didSet { save("hoverDelayMS", hoverDelayMS) } }
    @Published var bubbleMode: BubbleMode { didSet { save("bubbleMode", bubbleMode.rawValue) } }
    @Published var bubblePlacement: BubblePlacement { didSet { save("bubblePlacement", bubblePlacement.rawValue) } }
    @Published var showTargets: Bool { didSet { save("showTargets", showTargets) } }
    @Published var showProjects: Bool { didSet { save("showProjects", showProjects) } }
    @Published var staleSeconds: Double { didSet { save("staleSeconds", staleSeconds) } }
    @Published var speech: Bool { didSet { save("speech", speech) } }
    @Published var sound: Bool { didSet { save("sound", sound) } }
    @Published var quiet: Bool { didSet { save("quiet", quiet) } }
    @Published var notifyPermission: Bool { didSet { save("notifyPermission", notifyPermission) } }
    @Published var notifyError: Bool { didSet { save("notifyError", notifyError) } }
    @Published var notifyReply: Bool { didSet { save("notifyReply", notifyReply) } }
    @Published var hotkey: Bool { didSet { save("hotkey", hotkey) } }

    init(store: UserDefaults = .standard) {
        self.store = store
        func b(_ k: String, _ d: Bool) -> Bool { store.object(forKey: k) as? Bool ?? d }
        func n(_ k: String, _ d: Double) -> Double { store.object(forKey: k) as? Double ?? d }
        func e<T: RawRepresentable>(_ k: String, _ d: T) -> T where T.RawValue == String {
            store.string(forKey: k).flatMap(T.init(rawValue:)) ?? d
        }
        let preferred = Locale.preferredLanguages.first ?? "de"
        language = e("language", preferred.hasPrefix("hu") ? Language.hu : preferred.hasPrefix("en") ? .en : .de)
        size = n("size", 100); opacity = n("opacity", 1); theme = e("theme", Theme.terracotta)
        appearance = e("appearance", AppearanceMode.dark)
        outline = b("outline", true)
        alwaysOnTop = b("alwaysOnTop", true); showOverFullscreen = b("showOverFullscreen", false)
        reduceMotion = b("reduceMotion", false); speed = n("speed", 1); props = b("props", true)
        idleMotion = b("idleMotion", true); codeAsSheet = b("codeAsSheet", false); sleepMinutes = n("sleepMinutes", 5)
        miniMode = b("miniMode", false); cursorTracking = b("cursorTracking", true); proximity = n("proximity", 200)
        hoverDelayMS = n("hoverDelayMS", 130); bubbleMode = e("bubbleMode", BubbleMode.work)
        bubblePlacement = e("bubblePlacement", BubblePlacement.auto)
        showTargets = b("showTargets", true); showProjects = b("showProjects", false); staleSeconds = n("staleSeconds", 120)
        speech = b("speech", false); sound = b("sound", false); quiet = b("quiet", false)
        notifyPermission = b("notifyPermission", true); notifyError = b("notifyError", true); notifyReply = b("notifyReply", true)
        hotkey = b("hotkey", true)
        loading = false
    }

    var changed: (() -> Void)?
    private func save(_ key: String, _ value: Any) {
        guard !loading else { return }
        store.set(value, forKey: key)
        changed?()
    }

    func reset() {
        for key in ["language", "size", "opacity", "theme", "outline", "appearance", "alwaysOnTop", "showOverFullscreen", "reduceMotion", "speed", "props", "idleMotion", "codeAsSheet", "sleepMinutes", "miniMode", "cursorTracking", "proximity", "hoverDelayMS", "bubbleMode", "bubblePlacement", "showTargets", "showProjects", "staleSeconds", "speech", "sound", "quiet", "notifyPermission", "notifyError", "notifyReply", "hotkey", "position"] {
            store.removeObject(forKey: key)
        }
        let d = Preferences(store: store)
        language = d.language; size = d.size; opacity = d.opacity; theme = d.theme; outline = d.outline; appearance = d.appearance
        alwaysOnTop = d.alwaysOnTop; showOverFullscreen = d.showOverFullscreen; reduceMotion = d.reduceMotion; speed = d.speed
        props = d.props; idleMotion = d.idleMotion; codeAsSheet = d.codeAsSheet; sleepMinutes = d.sleepMinutes; miniMode = d.miniMode
        cursorTracking = d.cursorTracking; proximity = d.proximity; hoverDelayMS = d.hoverDelayMS; bubbleMode = d.bubbleMode
        bubblePlacement = d.bubblePlacement; showTargets = d.showTargets; showProjects = d.showProjects; staleSeconds = d.staleSeconds
        speech = d.speech; sound = d.sound; quiet = d.quiet; notifyPermission = d.notifyPermission; notifyError = d.notifyError
        notifyReply = d.notifyReply; hotkey = d.hotkey
    }

    func t(_ de: String, _ en: String, _ hu: String) -> String { language.pick(de, en, hu) }
    var narrator: Narrator { Narrator(language: language, showTargets: showTargets) }
    var motionReduced: Bool { reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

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
    private(set) var lastEventWall: Date?
    private(set) var demo = false
    let startedAt = ProcessInfo.processInfo.systemUptime
    private var lastActivity = ProcessInfo.processInfo.systemUptime
    private let speaker = AVSpeechSynthesizer()
    private var lastAnnouncement = -100.0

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
        store.staleAfter = prefs.staleSeconds
        guard store.apply(event, now: now) else { return }
        lastActivity = now
        lastEventWall = Date()
        announce(event)
    }

    private func announce(_ e: ActivityEvent) {
        guard !prefs.quiet, prefs.speech || prefs.sound, now - lastAnnouncement > 8 else { return }
        let text: String
        switch e.kind {
        case .permissionRequired where prefs.notifyPermission: text = prefs.t("Genehmigung erforderlich", "Permission required", "Engedély szükséges")
        case .toolFailed where prefs.notifyError && e.errorCategory != "interrupted": text = prefs.t("Werkzeugfehler", "Tool error", "Eszközhiba")
        case .replyFailed where prefs.notifyError: text = prefs.t("API-Fehler", "API error", "API-hiba")
        case .replyReady where prefs.notifyReply: text = prefs.t("Antwort fertig", "Reply ready", "Kész a válasz")
        default: return
        }
        lastAnnouncement = now
        if prefs.sound { NSSound(named: "Glass")?.play() }
        if prefs.speech {
            // Fixed phrases only; file names are never read aloud.
            let u = AVSpeechUtterance(string: text)
            u.voice = AVSpeechSynthesisVoice(language: prefs.t("de-DE", "en-US", "hu-HU"))
            speaker.speak(u)
        }
    }

    struct Focus {
        var session: SessionState?
        var status: SessionStatus?
        var scene: PetScene
        var narration: Narration?
    }

    func focus() -> Focus {
        store.staleAfter = prefs.staleSeconds
        let f = store.focus(now: now)
        let scene = PetScene.from(status: f?.1, session: f?.0, codeAsSheet: prefs.codeAsSheet,
                               idleFor: now - lastActivity, sleepAfter: prefs.sleepMinutes * 60)
        var narration = f.map { prefs.narrator.narrate($0.1, session: $0.0, showProject: prefs.showProjects) }
        if demo, narration != nil { narration!.title = "DEMO · " + narration!.title }
        return Focus(session: f?.0, status: f?.1, scene: scene, narration: narration)
    }

    func wake() { lastActivity = now }
    func pin(_ id: String?) { store.pinnedSessionID = id }
    func markSeen() { store.markSeen() }
    func clearHistory() { store.clearHistory() }
    var hasUnseenReply: Bool { store.sessions.values.contains { $0.replyUnseen } }

    func sessionName(_ s: SessionState) -> String {
        if prefs.showProjects, let p = s.projectAlias { return p }
        return prefs.t("Sitzung ", "Session ", "Munkamenet ") + String(s.id.prefix(6))
    }

    // MARK: Supported launch paths (documented claude:// links)
    static func openClaude() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
    static func newChat() { NSWorkspace.shared.open(URL(string: "claude://claude.ai/new")!) }
    static func newCodeSession() { NSWorkspace.shared.open(URL(string: "claude://code/new")!) }
}
