import SwiftUI
import ClawdCore

final class BubbleState: ObservableObject {
    @Published var title = ""
    @Published var detail: String?
    @Published var important = false
    @Published var pointsDown = true

    /// Returns true when something that affects layout changed.
    func update(title: String, detail: String?, important: Bool) -> Bool {
        var changed = false
        if self.title != title { self.title = title; changed = true }
        if self.detail != detail { self.detail = detail; changed = true }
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
        .padding(.horizontal, 3)
        .padding(.vertical, 1)
    }

    private var tail: some View {
        Tail().fill(UI.card)
            .overlay(Tail().stroke(UI.contour, lineWidth: 2))
            .frame(width: 14, height: 7)
            .mask(Rectangle().padding(.top, 1).padding([.horizontal, .bottom], -3))
    }

    private var content: some View {
        VStack(alignment: .center, spacing: 1) {
            HStack(spacing: 5) {
                if state.important { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(UI.warning) }
                Text(verbatim: state.title).font(.system(size: 12, weight: .semibold))
            }
            if let d = state.detail {
                Text(verbatim: d).font(.system(size: 11)).foregroundStyle(UI.muted).truncationMode(.middle)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: 240)
        .fixedSize()
        .foregroundStyle(UI.text)
        .modifier(Floating(radius: 10))
        .accessibilityElement(children: .combine)
    }
}

struct QuickBar: View {
    var activity: () -> Void
    var settings: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            button("list.bullet.rectangle", "Activity", activity)
            button("arrow.up.forward.app", "Open Claude") { AppModel.openClaude() }
            button("gearshape", "Settings", settings)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .foregroundStyle(UI.text)
        .modifier(Floating(radius: 16))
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

struct ActivityCenterView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prefs: Preferences
    @State var expanded: Set<String> = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let sessions = model.store.sessions.values.sorted { $0.lastSeen > $1.lastSeen }
            Group {
                if sessions.isEmpty {
                    VStack(spacing: 10) {
                        PetPortrait(theme: prefs.theme, outline: prefs.outline, scene: .sleep).frame(width: 130, height: 108)
                        Text("No activity yet").font(.headline)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 10) { ForEach(sessions, id: \.id) { row($0) } }.padding(14)
                    }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 320)
        .background(UI.background)
        .foregroundStyle(UI.text)
        .tint(UI.accent)
    }

    private func row(_ s: SessionState) -> some View {
        let status = model.store.status(of: s, now: model.now)
        let n = prefs.narrator.narrate(status, session: s)
        let open = expanded.contains(s.id)
        return Card(accent: color(status)) {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    if open { expanded.remove(s.id) } else { expanded.insert(s.id) }
                } label: {
                    HStack {
                        Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 14)
                        Text(verbatim: model.sessionName(s)).font(.system(size: 14, weight: .semibold, design: .rounded))
                        Spacer()
                        Pill(text: n.title, icon: icon(status), color: color(status))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let d = n.detail { Text(verbatim: d).font(.callout).foregroundStyle(UI.muted) }
                if open {
                    UI.stroke.frame(height: 1)
                    ForEach(Array(s.timeline.suffix(20).reversed().enumerated()), id: \.offset) { _, e in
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
        case .asking: return "questionmark.bubble.fill"
        case .compacting: return "arrow.down.right.and.arrow.up.left"
        case .replyReady: return "checkmark.circle.fill"
        case .stale: return "questionmark.circle"
        case .idle: return "circle"
        case .ended: return "stop.circle"
        }
    }

    private func color(_ s: SessionStatus) -> Color {
        switch s {
        case .permission, .asking: return UI.warning
        case .failed: return UI.danger
        case .replyReady: return UI.success
        case .working, .thinking, .compacting: return UI.accent
        default: return UI.muted
        }
    }
}
