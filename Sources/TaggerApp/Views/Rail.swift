import SwiftUI

/// The dark panes next to the library.
enum Pane: String, CaseIterable, Identifiable {
    case review, platforms, options

    var id: Self { self }

    var title: String {
        switch self {
        case .review: "Prüfen"
        case .platforms: "Plattformen"
        case .options: "Optionen"
        }
    }

    var symbol: String {
        switch self {
        case .review: "checklist"
        case .platforms: "square.stack.3d.up"
        case .options: "slider.horizontal.3"
        }
    }
}

/// Icon rail on the left edge: logo, the three panes (click the open one to hide it), file actions, settings.
struct Rail: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.openSettings) private var openSettings
    @Binding var pane: Pane?
    let addFiles: () -> Void
    let clearList: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            LogoMark()
                .frame(width: 42, height: 42)
                .shadow(color: Theme.magenta.opacity(0.8), radius: 14)
                .padding(.top, 48)
                .padding(.bottom, 26)

            ForEach(Pane.allCases) { item in
                RailButton(title: item.title, symbol: item.symbol, isActive: pane == item,
                           badge: item == .review ? library.pendingCount : 0) {
                    pane = pane == item ? nil : item
                }
                .help(pane == item ? "\(item.title) ausblenden" : "\(item.title) einblenden")
            }

            Rectangle()
                .fill(.white.opacity(0.14))
                .frame(width: 36, height: 1)
                .padding(.vertical, 8)

            RailButton(title: "Dateien hinzufügen", symbol: "plus", action: addFiles)
                .help("Dateien oder Ordner hinzufügen")
                .disabled(library.isBusy)
            RailButton(title: "Liste leeren", symbol: "trash", action: clearList)
                .help("Liste leeren (die Dateien bleiben unverändert)")
                .disabled(library.isBusy || library.rows.isEmpty)

            Spacer(minLength: 0)

            RailButton(title: "Einstellungen", symbol: "gearshape") { openSettings() }
                .help("Zugangsdaten für Discogs und Spotify")
                .padding(.bottom, 18)
        }
        .frame(width: 88)
        .frame(maxHeight: .infinity)
    }
}

private struct RailButton: View {
    let title: String
    let symbol: String
    var isActive = false
    var badge = 0
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: isActive ? .semibold : .regular))
                .frame(width: 44, height: 40)
                .foregroundStyle(isActive ? .white : Theme.mist)
                .background(isActive ? Color.white.opacity(0.14) : .clear, in: .rect(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)")
                            .font(.rubik(10, .semibold))
                            .padding(.horizontal, 5)
                            .frame(minWidth: 17, minHeight: 17)
                            .background(Theme.magenta, in: .capsule)
                            .offset(x: 5, y: -4)
                    }
                }
                .contentShape(.rect)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(badge > 0 ? "\(badge) offen" : "")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
