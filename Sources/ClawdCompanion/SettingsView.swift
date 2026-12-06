import SwiftUI
import ClawdCore

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, animation, attention, activity, integration, notifications, privacy, advanced
    var id: String { rawValue }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    let model: AppModel
    var resetPosition: () -> Void
    @State var page = SettingsPage.general
    @State private var hookEvents: [String] = HookConfig().installedEvents()
    @State private var message = ""
    @State private var confirmInstall = false

    private func t(_ de: String, _ en: String, _ hu: String) -> String { prefs.t(de, en, hu) }

    private func name(_ p: SettingsPage) -> String {
        switch p {
        case .general: return t("Allgemein", "General", "Általános")
        case .appearance: return t("Aussehen", "Appearance", "Megjelenés")
        case .animation: return t("Animationen", "Animations", "Animációk")
        case .attention: return t("Aufmerksamkeit", "Attention", "Figyelem")
        case .activity: return t("Aktivität", "Activity", "Tevékenység")
        case .integration: return t("Integration", "Integration", "Integráció")
        case .notifications: return t("Ton & Hinweise", "Voice & notifications", "Hang és értesítések")
        case .privacy: return t("Datenschutz", "Privacy", "Adatvédelem")
        case .advanced: return t("Erweitert", "Advanced", "Haladó")
        }
    }

    private func symbol(_ p: SettingsPage) -> String {
        switch p {
        case .general: return "gearshape.fill"
        case .appearance: return "paintpalette.fill"
        case .animation: return "sparkles"
        case .attention: return "eye.fill"
        case .activity: return "text.bubble.fill"
        case .integration: return "link"
        case .notifications: return "bell.fill"
        case .privacy: return "lock.fill"
        case .advanced: return "wrench.and.screwdriver.fill"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                VStack(spacing: 4) {
                    PetPortrait(theme: prefs.theme, outline: prefs.outline).frame(width: 108, height: 89)
                    Text("Clawd Companion").font(.system(size: 13, weight: .bold, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)
                ForEach(SettingsPage.allCases) { p in
                    Button { page = p } label: {
                        HStack(spacing: 9) {
                            Image(systemName: symbol(p)).frame(width: 18)
                            Text(verbatim: name(p))
                            Spacer()
                        }
                        .font(.system(size: 13, weight: page == p ? .semibold : .regular))
                        .foregroundStyle(page == p ? Color.white : UI.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(page == p ? UI.accent : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                AppearancePicker(prefs: prefs).frame(maxWidth: .infinity)
            }
            .padding(12)
            .frame(width: 200)
            .background(UI.sidebar)
            UI.stroke.frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name(page))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
                Form { content }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
            }
            .background(UI.background)
        }
        .frame(width: 740, height: 540)
        .foregroundStyle(UI.text)
        .tint(UI.accent)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general:
            Picker(t("Sprache", "Language", "Nyelv"), selection: $prefs.language) {
                Text("Deutsch").tag(Language.de); Text("English").tag(Language.en); Text("Magyar").tag(Language.hu)
            }
            Toggle(t("Beim Anmelden starten", "Start at login", "Indítás bejelentkezéskor"), isOn: Binding(get: { prefs.launchAtLogin }, set: { prefs.launchAtLogin = $0 }))
            Toggle(t("Tastenkürzel ⌃⌥⌘C: Pet ein-/ausblenden", "Hotkey ⌃⌥⌘C: show/hide pet", "⌃⌥⌘C: pet megjelenítése/elrejtése"), isOn: $prefs.hotkey)
        case .appearance:
            Picker(t("Größe", "Size", "Méret"), selection: $prefs.size) {
                ForEach([50.0, 75, 100, 125, 150, 175, 200], id: \.self) { Text("\(Int($0)) %").tag($0) }
            }
            Slider(value: $prefs.opacity, in: 0.3...1) { Text(t("Deckkraft", "Opacity", "Átlátszatlanság")) }
            Picker(t("Farbe", "Theme", "Szín"), selection: $prefs.theme) {
                Text("Terracotta").tag(Theme.terracotta); Text(t("Moos", "Moss", "Moha")).tag(Theme.moss)
                Text(t("Schiefer", "Slate", "Pala")).tag(Theme.slate); Text(t("Pflaume", "Plum", "Szilva")).tag(Theme.plum)
            }
            Toggle(t("Schwarze Umrandung der Figur", "Black outline around the figure", "Fekete körvonal a figura körül"), isOn: $prefs.outline)
            Picker(t("Hell / Dunkel", "Light / dark", "Világos / sötét"), selection: $prefs.appearance) {
                Text("System").tag(AppearanceMode.system); Text(t("Hell", "Light", "Világos")).tag(AppearanceMode.light); Text(t("Dunkel", "Dark", "Sötét")).tag(AppearanceMode.dark)
            }
            Picker(t("Sprechblase", "Bubble position", "Buborék helye"), selection: $prefs.bubblePlacement) {
                Text(t("Automatisch", "Automatic", "Automatikus")).tag(BubblePlacement.auto); Text(t("Oben", "Above", "Fent")).tag(BubblePlacement.above); Text(t("Unten", "Below", "Lent")).tag(BubblePlacement.below)
            }
            Toggle(t("Immer im Vordergrund", "Always on top", "Mindig legfelül"), isOn: $prefs.alwaysOnTop)
            Toggle(t("Auch über Vollbild-Apps", "Show over full screen apps", "Teljes képernyős appok felett is"), isOn: $prefs.showOverFullscreen)
        case .animation:
            Toggle(t("Bewegung reduzieren (Systemeinstellung gilt zusätzlich)", "Reduce motion (system setting also applies)", "Mozgás csökkentése"), isOn: $prefs.reduceMotion)
            Slider(value: $prefs.speed, in: 0.5...1.5) { Text(t("Tempo", "Speed", "Tempó")) }
            Toggle(t("Arbeitsrequisiten (Buch, Laptop …)", "Work props (book, laptop …)", "Kellékek (könyv, laptop …)"), isOn: $prefs.props)
            Toggle(t("Code-Dateien als Blatt statt Buch", "Show code files as a sheet instead of the book", "Kódfájlok lapként"), isOn: $prefs.codeAsSheet)
            Toggle(t("Ruhiges Atmen im Leerlauf", "Idle breathing", "Nyugalmi légzés"), isOn: $prefs.idleMotion)
            Picker(t("Einschlafen nach", "Fall asleep after", "Elalvás"), selection: $prefs.sleepMinutes) {
                ForEach([1.0, 5, 15, 60], id: \.self) { Text("\(Int($0)) min").tag($0) }
            }
            Toggle(t("Mini-Modus am Bildschirmrand", "Mini mode at screen edge", "Mini mód a képernyő szélén"), isOn: $prefs.miniMode)
        case .attention:
            Toggle(t("Augen folgen dem Mauszeiger", "Eyes follow the cursor", "A szemek követik az egeret"), isOn: $prefs.cursorTracking)
            Slider(value: $prefs.proximity, in: 80...500) { Text(t("Nähe-Radius", "Proximity radius", "Közelségi sugár") + " \(Int(prefs.proximity)) pt") }
            Slider(value: $prefs.hoverDelayMS, in: 100...600) { Text(t("Hover-Verzögerung", "Hover delay", "Hover késleltetés") + " \(Int(prefs.hoverDelayMS)) ms") }
        case .activity:
            Picker(t("Sprechblasen", "Speech bubbles", "Szövegbuborékok"), selection: $prefs.bubbleMode) {
                Text(t("Immer", "Always", "Mindig")).tag(BubbleMode.always)
                Text(t("Bei Arbeit", "While working", "Munka közben")).tag(BubbleMode.work)
                Text(t("Nur bei Hover", "On hover", "Csak hoverre")).tag(BubbleMode.hover)
                Text(t("Nur Wichtiges", "Important only", "Csak fontos")).tag(BubbleMode.important)
                Text(t("Aus", "Off", "Ki")).tag(BubbleMode.off)
            }
            Toggle(t("Dateinamen, Domains und Aufgabentitel anzeigen", "Show file names, domains and task titles", "Fájlnevek, domainek, feladatcímek"), isOn: $prefs.showTargets)
            Toggle(t("Projektnamen (Ordnername) anzeigen", "Show project (folder) names", "Projektnevek megjelenítése"), isOn: $prefs.showProjects)
            Picker(t("Als veraltet markieren nach", "Mark as stale after", "Elavultnak jelölés"), selection: $prefs.staleSeconds) {
                ForEach([60.0, 120, 300, 900], id: \.self) { Text("\(Int($0 / 60)) min").tag($0) }
            }
        case .integration:
            Section("Claude Code Hooks") {
                Text(hookEvents.isEmpty ? t("Nicht aktiviert – das Pet empfängt keine Ereignisse.", "Not enabled – the pet receives no events.", "Nincs bekapcsolva – a pet nem kap eseményeket.")
                     : t("Aktiv für ", "Active for ", "Aktív: ") + "\(hookEvents.count)/\(HookConfig.events.count)")
                Text(verbatim: Paths.claudeSettings).font(.caption).textSelection(.enabled)
                DisclosureGroup(t("Vorschau der Änderung", "Preview of the change", "Változás előnézete")) {
                    ScrollView { Text(verbatim: HookConfig().preview()).font(.system(size: 10, design: .monospaced)).textSelection(.enabled) }.frame(height: 180)
                }
                HStack {
                    Button(t("Aktivieren …", "Enable …", "Bekapcsolás …")) { confirmInstall = true }
                    Button(t("Eigene Hooks entfernen", "Remove own hooks", "Saját hookok eltávolítása")) { change(install: false) }.disabled(hookEvents.isEmpty)
                }
                if !message.isEmpty { Text(verbatim: message).font(.caption).textSelection(.enabled) }
            }
            .confirmationDialog(t("Beobachter-Hooks in deine Claude-Code-Einstellungen eintragen?", "Add observer hooks to your Claude Code settings?", "Felveszed a megfigyelő hookokat?"), isPresented: $confirmInstall) {
                Button(t("Eintragen (mit Sicherung)", "Add (with backup)", "Hozzáadás (mentéssel)")) { change(install: true) }
            } message: {
                Text(t("Bestehende Hooks, MCP-Server und Berechtigungen bleiben unverändert.", "Existing hooks, MCP servers and permissions stay unchanged.", "A meglévő beállítások nem változnak."))
            }
            Section(t("Was angebunden ist", "What is connected", "Mi van összekötve")) {
                capability("Claude Code (Terminal, Desktop-Code-Tab, IDE)", t("Hooks, wenn aktiviert", "hooks, when enabled", "hookok, ha aktív"))
                capability(t("Normaler Chat", "Standard chat", "Normál csevegés"), t("nicht unterstützt – nur Öffnen per claude://", "not supported – open via claude:// only", "nem támogatott"))
                capability(t("Cloud-Sitzungen", "Cloud sessions", "Felhő munkamenetek"), t("nicht unterstützt (laufen nicht auf diesem Mac)", "not supported (not on this Mac)", "nem támogatott"))
                capability("Computer Use / Voice / Usage", t("nicht verfügbar", "not available", "nem elérhető"))
            }
        case .notifications:
            Toggle(t("Ansagen (macOS-Stimme)", "Spoken announcements", "Hangos bemondás"), isOn: $prefs.speech)
            Toggle(t("Hinweiston", "Sound", "Hangjelzés"), isOn: $prefs.sound)
            Toggle(t("Ruhemodus (keine Töne, nur wichtige Blasen)", "Quiet mode", "Csendes mód"), isOn: $prefs.quiet)
            Section(t("Kategorien", "Categories", "Kategóriák")) {
                Toggle(t("Genehmigung erforderlich", "Permission required", "Engedély szükséges"), isOn: $prefs.notifyPermission)
                Toggle(t("Fehler", "Errors", "Hibák"), isOn: $prefs.notifyError)
                Toggle(t("Antwort fertig", "Reply ready", "Kész a válasz"), isOn: $prefs.notifyReply)
            }
        case .privacy:
            Text(t("Übertragen werden nur: Ereignisart, Sitzungs- und Aufruf-ID, Werkzeugname, Dateiname ohne Pfad, Web-Domain, Ordnername des Projekts und Aufgabentitel. Keine Prompts, Befehle, Dateiinhalte oder Antworten. Alles bleibt auf diesem Mac; die App öffnet keine Netzwerkverbindung. Der Verlauf liegt nur im Arbeitsspeicher.",
                   "Only event type, session and call ids, tool name, file name without path, web domain, project folder name and task titles are passed on. No prompts, commands, file contents or replies. Everything stays on this Mac; the app opens no network connection. History is kept in memory only.",
                   "Csak eseménytípus, azonosítók, eszköznév, fájlnév, domain, mappanév és feladatcím kerül átadásra. Minden ezen a Macen marad."))
            Text(t("Benötigte macOS-Rechte: keine (keine Bildschirmaufnahme, keine Bedienungshilfen, kein Mikrofon).", "Required macOS permissions: none.", "Szükséges macOS-engedély: nincs."))
            Button(t("Verlauf löschen", "Clear history", "Előzmények törlése")) { model.clearHistory() }
        case .advanced:
            Section(t("Diagnose", "Diagnostics", "Diagnosztika")) {
                Text(verbatim: diagnostics()).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                Button(t("Diagnose kopieren", "Copy diagnostics", "Diagnosztika másolása")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(diagnostics(), forType: .string)
                }
            }
            Button(t("Position zurücksetzen", "Reset position", "Pozíció visszaállítása"), action: resetPosition)
            Button(t("Einstellungen zurücksetzen", "Reset settings", "Beállítások visszaállítása")) { prefs.reset(); resetPosition() }
            Section(t("Deinstallieren (im Terminal)", "Uninstall (in Terminal)", "Eltávolítás (Terminálban)")) {
                Text(verbatim: "\"$HOME/Library/Application Support/ClawdCompanion/uninstall.sh\"").font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            }
        }
    }

    private func capability(_ what: String, _ state: String) -> some View {
        LabeledContent(what) { Text(verbatim: state).foregroundStyle(.secondary) }
    }

    private func change(install: Bool) {
        do {
            if install {
                guard FileManager.default.isExecutableFile(atPath: Paths.hookBinary) else {
                    message = t("Hook-Programm fehlt – bitte neu installieren.", "Hook binary missing – please reinstall.", "Hiányzik a hook program.")
                    return
                }
                let backup = try HookConfig().install()
                message = t("Aktiviert.", "Enabled.", "Bekapcsolva.") + (backup.map { " Backup: \($0)" } ?? "")
            } else {
                try HookConfig().uninstall()
                message = t("Entfernt.", "Removed.", "Eltávolítva.")
            }
        } catch {
            message = "\(error)"
        }
        hookEvents = HookConfig().installedEvents()
    }

    private func diagnostics() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let last = model.lastEventWall.map { ISO8601DateFormatter().string(from: $0) } ?? "–"
        return """
        Version: \(version)
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Socket: \(model.server == nil ? "off" : "listening")
        Events accepted/rejected: \(model.server?.accepted ?? 0)/\(model.server?.rejected ?? 0)
        Last event: \(last)
        Sessions in memory: \(model.store.sessions.count)
        Hooks: \(hookEvents.count)/\(HookConfig.events.count)
        """
    }
}
