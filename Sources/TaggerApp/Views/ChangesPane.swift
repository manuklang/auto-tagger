import SwiftUI
import TaggerCore

/// Review pane. One selected track: a "player" card with its cover and the main actions, then every proposed
/// field as "old → new" with a tick and an editable value. Several tracks: a summary and the cover tools.
struct ChangesPane: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(title: Pane.review.title)
            let ids = library.selection
            if ids.count == 1, let id = ids.first, let row = library.row(id) {
                TrackReview(row: row)
                    .id(id) // text fields and scroll position start fresh for every track
                    .task(id: id) { await library.loadOriginal(id) }
            } else if ids.count > 1 {
                MultiSelection(ids: ids)
            } else {
                NothingSelected()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct NothingSelected: View {
    var body: some View {
        VStack(spacing: 14) {
            LogoMark(color: .white.opacity(0.5))
                .frame(width: 72, height: 72)
            Text("Kein Track ausgewählt")
                .font(.rubik(16, .medium))
            Text("Wähle rechts einen Track aus, um seine Änderungen zu prüfen.")
                .foregroundStyle(Theme.mist)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TrackReview: View {
    @Environment(LibraryModel.self) private var library
    let row: FileRow

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                PlayerCard(row: row)
                Group {
                    if let p = row.pending {
                        let fields = textFields(p)
                        if !row.hasPending {
                            hint("Kein Feld ist zum Speichern angehakt.")
                        }
                        ForEach(fields, id: \.self) { field in
                            PaneCard {
                                FieldRow(field: field,
                                         oldValue: p.original[text: field],
                                         newValue: p.values[text: field],
                                         isIncluded: p.fields.contains(field),
                                         setIncluded: { on in
                                             library.editPending(row.id) { on ? $0.include(field) : $0.exclude(field) }
                                         },
                                         setText: { text in library.editText(row.id, field, text) })
                            }
                        }
                    } else {
                        hint("Keine offenen Änderungen.")
                    }
                    CoverCard(row: row)
                }
                .disabled(library.isBusy)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).foregroundStyle(Theme.mist).padding(.vertical, 4)
    }

    private func textFields(_ p: PendingChange) -> [TagField] {
        TagField.allCases.filter { $0 != .cover && (row.reviewFields.contains($0) || p.fields.contains($0)) }
    }
}

/// Large cover, title and artist as they will be after saving, the transport row (discard, previous, play,
/// next, undo), waveform with cue points, and the main action: save or tag this track.
private struct PlayerCard: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    let row: FileRow

    var body: some View {
        VStack(spacing: 14) {
            CoverImage(source: row.coverSource, size: 190, cornerRadius: 10)
                .shadow(color: Theme.accent.opacity(0.9), radius: 28)
                .padding(.top, 8)
                .accessibilityLabel("Cover")
            VStack(spacing: 4) {
                Text(row.displayTitle).font(.rubik(18, .medium))
                Text(row.displayArtist).foregroundStyle(Theme.mist)
            }
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
            transport
            WaveformPanel(url: row.id)
            mainAction
            if !facts.isEmpty {
                Text(facts)
                    .font(.rubik(12, .medium).monospacedDigit())
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(.white.opacity(0.1), in: .capsule)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background {
            LinearGradient(colors: [Theme.night, Theme.accent.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .background(Theme.night)
        }
        .clipShape(.rect(cornerRadius: 26))
    }

    private var transport: some View {
        let previous = library.neighbor(of: row.id, offset: -1)
        let next = library.neighbor(of: row.id, offset: 1)
        return HStack(spacing: 14) {
            Button("Änderungen verwerfen", systemImage: "xmark") { library.discard(rows: [row.id]) }
                .buttonStyle(CircleButtonStyle())
                .disabled(library.isBusy || row.pending == nil)
                .help("Änderungen an diesem Track verwerfen")
            Button("Vorheriger Track", systemImage: "backward.end.fill") {
                if let previous { show(previous) }
            }
            .buttonStyle(CircleButtonStyle())
            .disabled(previous == nil)
            .help("Vorheriger Track")
            playButton
            Button("Nächster Track", systemImage: "forward.end.fill") {
                if let next { show(next) }
            }
            .buttonStyle(CircleButtonStyle())
            .disabled(next == nil)
            .help("Nächster Track")
            Button("Letztes Speichern rückgängig machen", systemImage: "arrow.uturn.backward") { library.undo() }
                .buttonStyle(CircleButtonStyle())
                .disabled(library.isBusy || !library.canUndo)
                .help("Letztes Speichern rückgängig machen")
        }
    }

    /// Selects the track; if this one is playing, the new one plays on.
    private func show(_ id: URL) {
        if player.isPlaying(row.id) { player.play(id) }
        library.selection = [id]
    }

    private var playButton: some View {
        let isPlaying = player.isPlaying(row.id)
        return Button(isPlaying ? "Anhalten" : "Abspielen", systemImage: isPlaying ? "pause.fill" : "play.fill") {
            player.toggle(row.id)
        }
        .buttonStyle(CircleButtonStyle(diameter: 52, prominent: true))
        .help(isPlaying ? "Anhalten (Leertaste in der Liste)" : "Abspielen (Leertaste in der Liste)")
    }

    @ViewBuilder
    private var mainAction: some View {
        if row.hasPending {
            Button("Track speichern", systemImage: "square.and.arrow.down") {
                library.selection = [row.id]
                library.save(onlySelection: true)
            }
            .buttonStyle(PillButtonStyle())
            .disabled(library.isBusy)
            .help("Diesen Track speichern")
        } else {
            Button("Track taggen", systemImage: "sparkles") {
                library.selection = [row.id]
                library.start(settings: settings)
            }
            .buttonStyle(PillButtonStyle())
            .disabled(!library.canTag(settings))
            .help("Vorschläge für diesen Track holen")
        }
    }

    private var facts: String {
        [row.effective(.bpm).map { "\($0) BPM" }, row.effective(.key), row.effective(.genre)]
            .compactMap(\.self).joined(separator: " · ")
    }
}

/// Old and new cover with the cover tools.
private struct CoverCard: View {
    @Environment(LibraryModel.self) private var library
    let row: FileRow

    var body: some View {
        PaneCard(title: "Cover") {
            if let p = row.pending, p.fields.contains(.cover) || row.reviewFields.contains(.cover) {
                HStack(spacing: 12) {
                    labelled("Alt", p.original.cover, missing: "kein Cover")
                    Image(systemName: "arrow.right")
                        .foregroundStyle(Theme.mist)
                        .accessibilityHidden(true)
                    labelled("Neu", p.values.cover, missing: "wird entfernt")
                }
                Toggle("Cover übernehmen", isOn: Binding {
                    p.fields.contains(.cover)
                } set: { on in
                    library.editPending(row.id) { on ? $0.include(.cover) : $0.exclude(.cover) }
                })
                .toggleStyle(.checkbox)
            }
            CoverMenuItems(targets: [row.id])
                .buttonStyle(.plain)
        }
    }

    private func labelled(_ caption: String, _ data: Data?, missing: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            CoverImage(source: .data(data), size: 72, cornerRadius: 12)
            Text(data == nil ? "\(caption): \(missing)" : caption)
                .font(.rubik(11))
                .foregroundStyle(Theme.mist)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MultiSelection: View {
    @Environment(LibraryModel.self) private var library
    let ids: Set<URL>

    var body: some View {
        let pending = library.selectedPendingCount
        ScrollView {
            VStack(spacing: 12) {
                VStack(spacing: 8) {
                    Text("\(ids.count) Tracks ausgewählt")
                        .font(.rubik(18, .medium))
                    Text(pending == 0 ? "Keine offenen Änderungen" : "\(pending) mit offenen Änderungen")
                        .foregroundStyle(Theme.mist)
                    if pending > 0 {
                        Button("Auswahl speichern (\(pending))", systemImage: "square.and.arrow.down") {
                            library.save(onlySelection: true)
                        }
                        .buttonStyle(PillButtonStyle(prominent: true))
                        .disabled(library.isBusy)
                        .padding(.top, 6)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .background { BrandGradient() }
                .clipShape(.rect(cornerRadius: 26))
                PaneCard(title: "Cover für alle ausgewählten Tracks") {
                    CoverMenuItems(targets: ids)
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }
}
