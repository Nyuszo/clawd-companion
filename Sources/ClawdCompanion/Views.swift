import SwiftUI
import ClawdCore

final class BubbleState: ObservableObject {
    @Published var title = ""
    @Published var detail: String?
    @Published var age: String?
    @Published var important = false
    @Published var expanded = false
    @Published var pointsDown = true
    var onTap: (() -> Void)?

    /// Returns true when something that affects layout changed.
    func update(title: String, detail: String?, age: String?, important: Bool) -> Bool {
        var changed = false
        if self.title != title { self.title = title; changed = true }
        if self.detail != detail { self.detail = detail; changed = true }
        if self.age != age { self.age = age; changed = true }
        if self.important != important { self.important = important; changed = true }
        return changed
    }
}

private struct Tail: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath() }
    }
}

struct BubbleView: View {
    @ObservedObject var state: BubbleState

    var body: some View {
        VStack(spacing: 0) {
            if !state.pointsDown { tail.rotationEffect(.degrees(180)) }
            content
            if state.pointsDown { tail }
        }
        .padding(3)
        .contentShape(Rectangle())
        .onTapGesture { state.onTap?() }
    }

    private var tail: some View {
        Tail().fill(UI.card)
            .overlay(Tail().stroke(UI.contour, lineWidth: 2))
            .frame(width: 16, height: 8)
            .mask(Rectangle().padding(.top, 1).padding([.horizontal, .bottom], -3))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if state.important { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(UI.warning) }
                else { Circle().fill(UI.accent).frame(width: 7, height: 7) }
                Text(verbatim: state.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            }
            if let d = state.detail {
                Text(verbatim: d).font(.system(size: 12)).foregroundStyle(UI.muted).lineLimit(state.expanded ? 6 : 2).truncationMode(.middle)
            }
            if let a = state.age { Text(verbatim: a).font(.system(size: 10)).foregroundStyle(.tertiary) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minWidth: 150, maxWidth: state.expanded ? 320 : 290, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(UI.text)
        .modifier(Floating(radius: 13))
        .accessibilityElement(children: .combine)
    }
}

struct QuickBar: View {
    let prefs: Preferences
    var activity: () -> Void
    var settings: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            button("plus.bubble", prefs.t("Neuer Chat in Claude", "New chat in Claude", "Új csevegés Claude-ban")) { AppModel.newChat() }
            button("list.bullet.rectangle", prefs.t("Activity Center", "Activity Center", "Tevékenységközpont"), activity)
            button("arrow.up.forward.app", prefs.t("Claude öffnen", "Open Claude", "Claude megnyitása")) { AppModel.openClaude() }
            Menu {
                Button(prefs.t("Neue Code-Sitzung", "New Code session", "Új Code munkamenet")) { AppModel.newCodeSession() }
                Toggle(prefs.t("Ruhemodus", "Quiet mode", "Csendes mód"), isOn: Binding(get: { prefs.quiet }, set: { prefs.quiet = $0 }))
                Toggle(prefs.t("Mini-Modus", "Mini mode", "Mini mód"), isOn: Binding(get: { prefs.miniMode }, set: { prefs.miniMode = $0 }))
                Button(prefs.t("Einstellungen …", "Settings …", "Beállítások …"), action: settings)
            } label: {
                Image(systemName: "ellipsis").frame(width: 26, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 30)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .foregroundStyle(UI.text)
        .modifier(Floating(radius: 18))
        .padding(2)
        .fixedSize()
    }

    private func button(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 30, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

enum ActivityFilter: String, CaseIterable { case all, active, attention }

struct ActivityCenterView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prefs: Preferences
    @State private var filter = ActivityFilter.all
    @State var expanded: Set<String> = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: 10) {
                    filterBar
                    let sessions = filtered()
                    if sessions.isEmpty {
                        empty
                    } else {
                        ScrollView {
                            VStack(spacing: 10) { ForEach(sessions, id: \.id) { row($0) } }
                        }
                    }
                }
                .padding(16)
                Text(prefs.t("Kontonutzung: nicht verfügbar  ·  Computer-Use-Ziel: unbekannt  ·  Verlauf nur im Arbeitsspeicher",
                             "Account usage: not available  ·  Computer use target: unknown  ·  History in memory only",
                             "Fiókhasználat: nem elérhető  ·  Computer Use cél: ismeretlen  ·  Előzmények csak a memóriában"))
                    .font(.caption2).foregroundStyle(UI.muted)
                    .padding(.bottom, 10)
            }
        }
        .frame(minWidth: 600, minHeight: 420)
        .background(UI.background)
        .foregroundStyle(UI.text)
        .tint(UI.accent)
    }

    private var hero: some View {
        let all = model.store.sessions.values.map { model.store.status(of: $0, now: model.now) }
        let working = all.filter { if case .working = $0 { return true }; return $0 == .thinking }.count
        let waiting = all.filter { if case .permission = $0 { return true }; return false }.count
        return HStack(spacing: 14) {
            PetPortrait(theme: prefs.theme, outline: prefs.outline, scene: model.store.sessions.isEmpty ? .sleep : .idle)
                .frame(width: 84, height: 70)
            VStack(alignment: .leading, spacing: 6) {
                Text("Activity Center").font(.system(size: 20, weight: .bold, design: .rounded))
                HStack(spacing: 8) {
                    Pill(text: "\(model.store.sessions.count) " + prefs.t("Sitzungen", "sessions", "munkamenet"), icon: "square.stack", color: UI.muted)
                    Pill(text: "\(working) " + prefs.t("aktiv", "active", "aktív"), icon: "bolt.fill", color: working > 0 ? UI.accent : UI.muted)
                    if waiting > 0 { Pill(text: "\(waiting) " + prefs.t("wartet auf dich", "waiting for you", "rád vár"), icon: "hand.raised.fill", color: UI.warning) }
                }
            }
            Spacer()
            AppearancePicker(prefs: prefs)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(UI.sidebar)
        .overlay(alignment: .bottom) { UI.stroke.frame(height: 1) }
    }

    private var filterBar: some View {
        HStack {
            Picker("", selection: $filter) {
                Text(prefs.t("Alle", "All", "Mind")).tag(ActivityFilter.all)
                Text(prefs.t("Aktiv", "Active", "Aktív")).tag(ActivityFilter.active)
                Text(prefs.t("Braucht dich", "Needs you", "Rád vár")).tag(ActivityFilter.attention)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 280)
            Spacer()
            Toggle(prefs.t("Projektnamen", "Project names", "Projektnevek"), isOn: $prefs.showProjects).toggleStyle(.checkbox)
            Button(prefs.t("Claude öffnen", "Open Claude", "Claude megnyitása")) { AppModel.openClaude() }
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            PetPortrait(theme: prefs.theme, outline: prefs.outline, scene: .sleep).frame(width: 130, height: 108)
            Text(prefs.t("Noch keine Ereignisse empfangen.", "No events received yet.", "Még nem érkezett esemény.")).font(.headline)
            Text(prefs.t("Aktivität erscheint, sobald die Hooks aktiv sind und Claude Code arbeitet.", "Activity appears once hooks are active and Claude Code is working.", "A tevékenység akkor jelenik meg, ha a hookok aktívak és a Claude Code dolgozik."))
                .font(.caption).foregroundStyle(UI.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func filtered() -> [SessionState] {
        model.store.sessions.values.filter { s in
            switch model.store.status(of: s, now: model.now) {
            case .permission, .failed: return true
            case .working, .thinking: return filter != .attention
            case .replyReady: return filter == .all || s.replyUnseen
            default: return filter == .all
            }
        }
        .sorted { $0.lastSeen > $1.lastSeen }
    }

    private func row(_ s: SessionState) -> some View {
        let status = model.store.status(of: s, now: model.now)
        let n = prefs.narrator.narrate(status, session: s, showProject: false)
        let open = expanded.contains(s.id)
        let pinned = model.store.pinnedSessionID == s.id
        var facts: [String] = [s.source == .demo ? "DEMO" : "Claude Code Hook", prefs.narrator.age(model.now - s.lastSeen)]
        if case .working(let c) = status { facts.append(prefs.t("läuft seit ", "pending for ", "fut ") + "\(Int(model.now - c.requestedAt)) s") }
        if !s.agents.isEmpty { facts.append(prefs.t("Teilagenten: ", "Subagents: ", "Alügynökök: ") + "\(s.agents.count)") }
        if !s.tasks.isEmpty { facts.append(prefs.t("Teilaufgaben ", "Tasks ", "Részfeladatok ") + "\(s.tasksDone)/\(s.tasks.count)") }
        if let t = s.openTaskTitle, prefs.showTargets { facts.append(t) }

        return Card(accent: color(status)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Button {
                        if open { expanded.remove(s.id) } else { expanded.insert(s.id) }
                    } label: { Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 14) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(prefs.t("Verlauf", "Timeline", "Idővonal"))
                    Text(verbatim: model.sessionName(s)).font(.system(size: 14, weight: .semibold, design: .rounded))
                    Spacer()
                    Pill(text: n.title, icon: icon(status), color: color(status))
                    Button { model.pin(pinned ? nil : s.id) } label: { Image(systemName: pinned ? "pin.fill" : "pin").foregroundStyle(pinned ? UI.accent : UI.muted) }
                        .buttonStyle(.plain)
                        .help(prefs.t("Pet folgt dieser Sitzung", "Pet follows this session", "A pet ezt a munkamenetet követi"))
                }
                if let d = n.detail { Text(verbatim: d).font(.callout) }
                Text(verbatim: facts.joined(separator: "  ·  ")).font(.caption).foregroundStyle(UI.muted)
                if open {
                    UI.stroke.frame(height: 1)
                    ForEach(Array(s.timeline.suffix(25).reversed().enumerated()), id: \.offset) { _, e in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Date(timeIntervalSince1970: e.timestamp), format: .dateTime.hour().minute().second())
                                .monospacedDigit().foregroundStyle(UI.muted)
                            Text(verbatim: prefs.narrator.timelineText(e)).lineLimit(1).truncationMode(.middle)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    private func icon(_ s: SessionStatus) -> String {
        switch s {
        case .permission: return "hand.raised.fill"
        case .failed: return "xmark.octagon.fill"
        case .working: return "gearshape.fill"
        case .thinking: return "ellipsis.circle"
        case .replyReady: return "checkmark.circle.fill"
        case .stale: return "questionmark.circle"
        case .idle: return "circle"
        case .ended: return "stop.circle"
        }
    }

    private func color(_ s: SessionStatus) -> Color {
        switch s {
        case .permission: return UI.warning
        case .failed: return UI.danger
        case .replyReady: return UI.success
        case .working, .thinking: return UI.accent
        default: return UI.muted
        }
    }
}
