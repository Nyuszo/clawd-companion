import AppKit
import SwiftUI
import Carbon.HIToolbox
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
    private var hotKeyRef: EventHotKeyRef?
    private var demo: DemoPlayer?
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
        installHotKeyHandler()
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
        registerHotKey(prefs.hotkey)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let built = buildMenu()
        for item in built.items { built.removeItem(item); menu.addItem(item) }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, state: Bool = false) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = state ? .on : .off
            menu.addItem(item)
        }
        if let n = model.focus().narration {
            menu.addItem(NSMenuItem(title: n.title, action: nil, keyEquivalent: ""))
            menu.addItem(.separator())
        }
        add(pet.visible ? prefs.t("Pet ausblenden", "Hide pet", "Pet elrejtése") : prefs.t("Pet einblenden", "Show pet", "Pet megjelenítése"), #selector(togglePet))
        add(prefs.t("Activity Center", "Activity Center", "Tevékenységközpont"), #selector(showActivity))
        add(prefs.t("Neuer Chat in Claude", "New chat in Claude", "Új csevegés Claude-ban"), #selector(newChat))
        add(prefs.t("Neue Code-Sitzung", "New Code session", "Új Code munkamenet"), #selector(newCode))
        add(prefs.t("Claude öffnen", "Open Claude", "Claude megnyitása"), #selector(openClaude))
        menu.addItem(.separator())
        add(prefs.t("Dunkelmodus", "Dark mode", "Sötét mód"), #selector(toggleDark), state: prefs.appearance == .dark)
        add(prefs.t("Ruhemodus", "Quiet mode", "Csendes mód"), #selector(toggleQuiet), state: prefs.quiet)
        add(prefs.t("Mini-Modus", "Mini mode", "Mini mód"), #selector(toggleMini), state: prefs.miniMode)
        add(prefs.t("Position zurücksetzen", "Reset position", "Pozíció visszaállítása"), #selector(resetPosition))
        add(prefs.t("Einstellungen …", "Settings …", "Beállítások …"), #selector(showSettings))
        menu.addItem(.separator())
        add(prefs.t("Clawd Companion beenden", "Quit Clawd Companion", "Kilépés"), #selector(quit))
        return menu
    }

    @objc private func togglePet() { pet.setVisible(!pet.visible) }
    @objc private func newChat() { AppModel.newChat() }
    @objc private func newCode() { AppModel.newCodeSession() }
    @objc private func openClaude() { AppModel.openClaude() }
    @objc private func toggleDark() { prefs.appearance = prefs.appearance == .dark ? .light : .dark }
    @objc private func toggleQuiet() { prefs.quiet.toggle() }
    @objc private func toggleMini() { prefs.miniMode.toggle() }
    @objc private func resetPosition() { pet.resetPosition() }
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
            activityWindow = window("Activity Center", ActivityCenterView(model: model, prefs: prefs))
        }
        model.markSeen()
        NSApp.activate(ignoringOtherApps: true)
        activityWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            settingsWindow = window("Clawd Companion", SettingsView(prefs: prefs, model: model, resetPosition: { [weak self] in self?.pet.resetPosition() }))
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Global hotkey (Carbon; needs no accessibility permission)

    private func installHotKeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, user in
            let delegate = Unmanaged<AppDelegate>.fromOpaque(user!).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { delegate.togglePet() } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    private func registerHotKey(_ on: Bool) {
        if on, hotKeyRef == nil {
            RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey | cmdKey),
                                EventHotKeyID(signature: 0x434C5744, id: 1), GetApplicationEventTarget(), 0, &hotKeyRef)
        } else if !on, let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}

MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    if let i = arguments.firstIndex(of: "--sprites"), arguments.count > i + 1 {
        Snapshot.sprites(into: arguments[i + 1])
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
