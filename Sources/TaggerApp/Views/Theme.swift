import SwiftUI

/// Colours, type and shared control styles. The look is fixed (dark indigo shell, white library card) and does
/// not follow the system appearance: each half sets its own colour scheme so native controls match.
enum Theme {
    static let accent = Color(red: 0.235, green: 0.227, blue: 0.745) // #3C3ABE
    static let magenta = Color(red: 0.76, green: 0.18, blue: 0.53)
    static let shell = Color(red: 0.153, green: 0.149, blue: 0.271)
    static let night = Color(red: 0.063, green: 0.063, blue: 0.196)
    static let card = Color(red: 0.988, green: 0.988, blue: 1) // #FCFCFF

    /// Text on the white card.
    static let ink = Color(red: 0.176, green: 0.180, blue: 0.216) // #2D2E37
    static let inkSecondary = Color(red: 0.40, green: 0.40, blue: 0.48)
    /// Secondary text on the dark shell.
    static let mist = Color.white.opacity(0.68)
    /// Raised surface and text-field background on the dark shell.
    static let raised = Color.white.opacity(0.07)

    static let green = Color(red: 0.06, green: 0.48, blue: 0.29)
    static let red = Color(red: 0.76, green: 0.13, blue: 0.20)
}

enum RubikWeight: String {
    case regular = "Rubik-Regular"
    case medium = "Rubik-Medium"
    case semibold = "Rubik-SemiBold"
}

extension Font {
    /// Rubik ships in the app bundle (`Resources/Fonts`, registered by Info.plist). Started without a bundle
    /// (`swift run`), SwiftUI falls back to the system font.
    static func rubik(_ size: CGFloat, _ weight: RubikWeight = .regular) -> Font {
        .custom(weight.rawValue, fixedSize: size)
    }
}

/// Window background behind the rail and the dark pane.
struct ShellBackground: View {
    var body: some View {
        Theme.shell
            .overlay {
                RadialGradient(colors: [Theme.magenta.opacity(0.42), .clear], center: UnitPoint(x: 0.02, y: 0.04),
                               startRadius: 0, endRadius: 420)
            }
            .overlay {
                RadialGradient(colors: [Theme.accent.opacity(0.45), .clear], center: UnitPoint(x: 0.25, y: 1),
                               startRadius: 0, endRadius: 520)
            }
    }
}

/// Indigo-to-magenta artwork with the logo, used by the hero and wherever a cover is missing.
struct BrandGradient: View {
    var body: some View {
        LinearGradient(colors: [Theme.accent, Theme.night], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                LinearGradient(colors: [.clear, Theme.magenta.opacity(0.55)], startPoint: .center,
                               endPoint: .bottomTrailing)
            }
    }
}

/// Capsule button. `prominent` is the one main action of its area.
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rubik(13, .medium))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(height: 34)
            .foregroundStyle(prominent ? Theme.accent : .white)
            .background(prominent ? Color.white : Color.white.opacity(0.16), in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

/// Round icon button on the dark shell.
struct CircleButtonStyle: ButtonStyle {
    var diameter: CGFloat = 32
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: diameter * 0.42, weight: .semibold))
            .frame(width: diameter, height: diameter)
            .foregroundStyle(prominent ? Theme.accent : .white)
            .background(prominent ? Color.white : Color.white.opacity(0.1), in: .circle)
            .contentShape(.circle)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
    }
}

/// Title row and scrolling content of a dark pane.
struct PaneHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            Text(title)
                .font(.rubik(20, .medium))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .frame(height: 32)
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 14)
    }
}

extension PaneHeader where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// Raised group on the dark shell.
struct PaneCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.rubik(14, .medium))
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.raised, in: .rect(cornerRadius: 18))
    }
}
