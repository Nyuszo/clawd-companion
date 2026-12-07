import AppKit
import SwiftUI
import ServiceManagement
import ClawdCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var prefs: Preferences!
    private var model: AppModel!
    private var pet: PetController!
    private var statusItem: NSStatusItem!
    private var activityWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var demo: DemoPlayer?
    private var discord: DiscordStatus!
    private let demoMode = CommandLine.arguments.contains("--demo")

    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs = Preferences()
        model = AppModel(prefs: prefs)
        if demoMode {
            model.markDemo()
        } else if !model.startListening() {
            // Another instance already owns the socket.
            NSApp.terminate(nil)
            return
        } else {
            installSupportFiles()
        }
        discord = DiscordStatus(model: model)
        pet = PetController(model: model)
        pet.onOpenActivity = { [weak self] in self?.showActivity() }
        pet.onOpenSettings = { [weak self] in self?.showSettings() }
        pet.makeMenu = { [weak self] in self?.buildMenu() ?? NSMenu() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Clawd Companion")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        prefs.changed = { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply() } } }
        apply()
        pet.setVisible(true)
        if demoMode {
            demo = DemoPlayer(model: model)
            demo?.start()
        }
    }

    /// Keeps the hook program and uninstaller in a stable place, also after a plain drag-and-drop install.
    private func installSupportFiles() {
        guard let resources = Bundle.main.resourceURL, Bundle.main.bundleIdentifier != nil else { return }
        let fm = FileManager.default
        let support = Paths.supportDir
        try? Paths.ensurePrivateDirectory(support)
        try? Paths.ensurePrivateDirectory(support + "/bin")
        for (source, target) in [("clawd-hook", Paths.hookBinary), ("uninstall.sh", support + "/uninstall.sh")] {
            let from = resources.appendingPathComponent(source).path
            guard let data = fm.contents(atPath: from), fm.contents(atPath: target) != data else { continue }
            let tmp = target + ".new"
            if fm.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: 0o700]), rename(tmp, target) != 0 {
                try? fm.removeItem(atPath: tmp)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model?.server?.stop() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        pet.setVisible(true)
        showActivity()
        return false
    }

    private func apply() {
        switch prefs.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        pet.applyPreferences()
        // Demo data must never appear on Discord.
        if !demoMode { discord.apply() }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let built = buildMenu()
        for item in built.items { built.removeItem(item); menu.addItem(item) }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        add(pet.visible ? "Hide pet" : "Show pet", #selector(togglePet))
        add("Activity", #selector(showActivity))
        add("Open Claude", #selector(openClaude))
        add("Settings …", #selector(showSettings))
        menu.addItem(.separator())
        add("Quit Clawd Companion", #selector(quit))
        return menu
    }

    @objc private func togglePet() { pet.setVisible(!pet.visible) }
    @objc private func openClaude() { AppModel.openClaude() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func window(_ title: String, _ view: some View) -> NSWindow {
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.title = title
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        w.titlebarAppearsTransparent = true
        w.backgroundColor = UI.nsDynamic(0xEFE6DA, 0x1F1B18)
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }

    @objc func showActivity() {
        if activityWindow == nil {
            activityWindow = window("Activity", ActivityCenterView(model: model, prefs: prefs))
        }
        model.markSeen()
        NSApp.activate(ignoringOtherApps: true)
        activityWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            settingsWindow = window("Clawd Companion", SettingsView(prefs: prefs, discord: discord, resetPosition: { [weak self] in self?.pet.resetPosition() }))
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    if let i = arguments.firstIndex(of: "--sprites"), arguments.count > i + 1 {
        Snapshot.sprites(into: arguments[i + 1])
        exit(0)
    }
    if let i = arguments.firstIndex(of: "--animations"), arguments.count > i + 1 {
        _ = NSApplication.shared
        Snapshot.animations(into: arguments[i + 1])
        exit(0)
    }
    if let i = arguments.firstIndex(of: "--snapshot"), arguments.count > i + 1 {
        _ = NSApplication.shared
        Snapshot.run(into: arguments[i + 1])
        exit(0)
    }

    if arguments.contains("--unregister-login") {
        try? SMAppService.mainApp.unregister()
        exit(0)
    }

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // The delegate must outlive this scope.
    withExtendedLifetime(delegate) { app.run() }
}
