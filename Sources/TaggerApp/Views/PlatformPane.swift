import SwiftUI
import TaggerCore

/// Platform list: enable with the switch, drag to change the priority.
struct PlatformPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryModel.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneHeader(title: Pane.platforms.title)
            Text("Reihenfolge = Priorität. Die erste Plattform mit einem sicheren Treffer gewinnt. Zum Ändern ziehen.")
                .foregroundStyle(Theme.mist)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
            List {
                ForEach(settings.platformOrder, id: \.self) { id in
                    PlatformRow(id: id, error: library.platformErrors[id])
                        .listRowSeparator(.hidden)
                }
                .onMove { from, to in settings.platformOrder.move(fromOffsets: from, toOffset: to) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 10)
            .disabled(library.isBusy)
        }
    }
}

private struct PlatformRow: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openSettings) private var openSettings
    let id: PlatformID
    let error: String?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.white.opacity(0.4))
                .accessibilityHidden(true)
            Text(id.displayName)
                .font(.rubik(14, .medium))
            Spacer(minLength: 4)
            if settings.isMissingCredentials(id) {
                Button {
                    openSettings()
                } label: {
                    Label("Schlüssel fehlt", systemImage: "key.fill")
                        .font(.rubik(11))
                }
                .buttonStyle(.borderless)
                .help("Zugangsdaten in den Einstellungen eintragen")
            }
            if let error {
                if error.contains("blocked") {
                    Text("blockiert")
                        .font(.rubik(11, .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.3), in: .capsule)
                        .help("Die Seite blockiert automatische Abfragen (Cloudflare). Wird übersprungen.")
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help(error)
                        .accessibilityLabel("Fehler: \(error)")
                }
            }
            Toggle(id.displayName, isOn: isEnabled)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Theme.raised, in: .rect(cornerRadius: 14))
    }

    private var isEnabled: Binding<Bool> {
        Binding {
            settings.enabled.contains(id)
        } set: { on in
            if on { settings.enabled.insert(id) } else { settings.enabled.remove(id) }
        }
    }
}
