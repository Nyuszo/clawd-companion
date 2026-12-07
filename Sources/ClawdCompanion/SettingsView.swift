import SwiftUI
import ClawdCore

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var discord: DiscordStatus
    var resetPosition: () -> Void
    @State private var hookEvents: [String] = HookConfig().installedEvents()
    @State private var message = ""
    @State private var confirmInstall = false

    var body: some View {
        Form {
            Section {
                PetPortrait(theme: prefs.theme, outline: prefs.outline).frame(height: 90).frame(maxWidth: .infinity)
                LabeledContent("Appearance") { AppearancePicker(prefs: prefs) }
                Picker("Size", selection: $prefs.size) {
                    ForEach([50.0, 75, 100, 125, 150], id: \.self) { Text("\(Int($0)) %").tag($0) }
                }
                Picker("Color", selection: $prefs.theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Toggle("Black outline", isOn: $prefs.outline)
                Toggle("Speech bubble", isOn: $prefs.showBubble)
                Toggle("Show file names", isOn: $prefs.showTargets)
                Toggle("Always on top", isOn: $prefs.alwaysOnTop)
                Toggle("Start at login", isOn: Binding(get: { prefs.launchAtLogin }, set: { prefs.launchAtLogin = $0 }))
                Button("Reset position", action: resetPosition)
            }
            Section("Claude Code") {
                LabeledContent(hookEvents.isEmpty ? "Not connected" : "Connected") {
                    if hookEvents.isEmpty { Button("Connect …") { confirmInstall = true } }
                    else { Button("Disconnect") { change(install: false) } }
                }
                DisclosureGroup("Show what is added to settings.json") {
                    ScrollView { Text(verbatim: HookConfig().preview()).font(.system(size: 10, design: .monospaced)).textSelection(.enabled) }.frame(height: 160)
                }
                if !message.isEmpty { Text(verbatim: message).font(.caption).textSelection(.enabled) }
            }
            Section("Discord") {
                Toggle("Show activity on Discord", isOn: $prefs.discord)
                if prefs.discord {
                    TextField("Application ID", text: Binding(get: { prefs.discordAppID },
                                                             set: { prefs.discordAppID = String($0.filter(\.isNumber).prefix(22)) }))
                    Text(verbatim: discord.message).font(.caption).textSelection(.enabled)
                    Text("Others can see the kind of work, model and effort. No file or project names.").font(.caption).foregroundStyle(UI.muted)
                    Link("Create an Application ID", destination: URL(string: "https://discord.com/developers/applications")!)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(width: 420, height: 660)
        .background(UI.background)
        .foregroundStyle(UI.text)
        .tint(UI.accent)
        .confirmationDialog("Add the hooks to your Claude Code settings?", isPresented: $confirmInstall) {
            Button("Add (a backup is made)") { change(install: true) }
        } message: {
            Text("Your other hooks, MCP servers and permissions stay unchanged.")
        }
    }

    private func change(install: Bool) {
        do {
            if install {
                guard FileManager.default.isExecutableFile(atPath: Paths.hookBinary) else {
                    message = "Hook program missing. Please reinstall."
                    return
                }
                try HookConfig().install()
            } else {
                try HookConfig().uninstall()
            }
            message = ""
        } catch {
            message = "\(error)"
        }
        hookEvents = HookConfig().installedEvents()
    }
}
