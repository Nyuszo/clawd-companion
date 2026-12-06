import SwiftUI
import ClawdCore

/// Warm palette for light and dark mode.
enum UI {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: nsDynamic(light, dark))
    }
    static func nsDynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }
    static let nsBackground = nsDynamic(0xF7F1E9, 0x171412)
    static let background = Color(nsColor: nsBackground)
    static let sidebar = dynamic(0xEFE6DA, 0x1F1B18)
    static let card = dynamic(0xFFFFFF, 0x262120)
    static let cardRaised = dynamic(0xF3ECE2, 0x302A27)
    static let stroke = dynamic(0xE0D3C2, 0x3A332F)
    /// Contour of floating panels: near black in both modes so they stand out on any wallpaper.
    static let contour = dynamic(0x1A1311, 0x000000)
    static let rim = dynamic(0xFFFFFF, 0x4A403A)
    static let text = dynamic(0x2A211D, 0xF4ECE2)
    static let muted = dynamic(0x7D6C61, 0xB3A398)
    static let accent = dynamic(0xC4603F, 0xE38A68)
    static let warning = dynamic(0xB57A12, 0xF2C266)
    static let danger = dynamic(0xC0453A, 0xF0887A)
    static let success = dynamic(0x3F7D4E, 0x9CCF98)
}

/// Floating panel: card colour, black contour and a thin inner rim.
struct Floating: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(UI.card, in: shape)
            .overlay(shape.inset(by: 2).strokeBorder(UI.rim.opacity(0.55), lineWidth: 1))
            .overlay(shape.strokeBorder(UI.contour, lineWidth: 2))
    }
}

struct Card<Content: View>: View {
    var accent: Color?
    @ViewBuilder var content: Content
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UI.card, in: shape)
            .overlay(alignment: .leading) { if let a = accent { a.frame(width: 4) } }
            .clipShape(shape)
            .overlay(shape.strokeBorder(UI.stroke))
    }
}

struct Pill: View {
    var text: String
    var icon: String
    var color: Color
    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: icon) }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// The real figure, used as avatar in the windows.
struct PetPortrait: View {
    var theme: Theme
    var outline: Bool
    var scene: PetScene = .idle
    var body: some View {
        if let image = render() {
            Image(decorative: image, scale: 1).interpolation(.none).resizable().aspectRatio(97.0 / 80.0, contentMode: .fit)
        }
    }
    private func render() -> CGImage? {
        var pose = Pose()
        if scene == .sleep { pose.lid = 1; pose.bodyDY = 4 }
        return PetRenderer(theme: theme, outline: outline).render(pose)?.image
    }
}

/// Light / dark / system switch.
struct AppearancePicker: View {
    @ObservedObject var prefs: Preferences
    var body: some View {
        HStack(spacing: 2) {
            option(.light, "sun.max.fill", prefs.t("Hell", "Light", "Világos"))
            option(.dark, "moon.fill", prefs.t("Dunkel", "Dark", "Sötét"))
            option(.system, "circle.lefthalf.filled", "System")
        }
        .padding(3)
        .background(UI.cardRaised, in: Capsule())
    }
    private func option(_ mode: AppearanceMode, _ icon: String, _ label: String) -> some View {
        Button { prefs.appearance = mode } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 30, height: 22)
                .foregroundStyle(prefs.appearance == mode ? Color.white : UI.muted)
                .background(prefs.appearance == mode ? UI.accent : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(prefs.appearance == mode ? .isSelected : [])
    }
}
