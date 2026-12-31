import SwiftUI
import TaggerCore

/// Field selection and matching options (dark pane).
struct OptionsPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryModel.self) private var library

    private static let groups: [(String, [TagField])] = [
        ("Basis", [.title, .artist, .album, .albumArtist, .remixer, .trackNumber]),
        ("DJ", [.genre, .style, .bpm, .key]),
        ("Release", [.label, .releaseDate, .catalogNumber, .isrc, .publisher, .url]),
        ("Cover", [.cover]),
    ]

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 0) {
            PaneHeader(title: Pane.options.title)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(Self.groups, id: \.0) { title, fields in
                        PaneCard(title: title) {
                            // The right column is wider: "Erscheinungsdatum" has to fit on one line.
                            LazyVGrid(columns: [GridItem(.fixed(120), spacing: 6, alignment: .leading),
                                                GridItem(.flexible(), alignment: .leading)],
                                      alignment: .leading, spacing: 9) {
                                ForEach(fields, id: \.self) { field in
                                    Toggle(field.germanName, isOn: fieldBinding(field))
                                        .toggleStyle(.checkbox)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.9)
                                }
                            }
                        }
                    }
                    PaneCard(title: "Abgleich") {
                        switchRow("Nur leere Felder füllen", isOn: $settings.options.onlyFillEmpty)
                        HStack {
                            Text("Strenge")
                            Spacer()
                            Text(settings.options.threshold.formatted(.percent.precision(.fractionLength(0))))
                                .monospacedDigit()
                                .foregroundStyle(Theme.mist)
                        }
                        Slider(value: $settings.options.threshold, in: 0.75...1.0, step: 0.01) {
                            Text("Strenge")
                        } minimumValueLabel: {
                            Text("locker").font(.rubik(11))
                        } maximumValueLabel: {
                            Text("streng").font(.rubik(11))
                        }
                        .labelsHidden()
                        switchRow("Längenabgleich", isOn: durationEnabled)
                        if let tolerance = settings.options.durationTolerance {
                            Stepper(value: toleranceBinding, in: 5...30, step: 1) {
                                Text("Toleranz: \(Int(tolerance)) s").monospacedDigit()
                            }
                        }
                    }
                    PaneCard(title: "Key-Format") {
                        Picker("Key-Format", selection: $settings.options.keyFormat) {
                            Text("Wie geliefert").tag(KeyFormat.original)
                            Text("Camelot (8A)").tag(KeyFormat.camelot)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .disabled(library.isBusy)
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }

    private func fieldBinding(_ field: TagField) -> Binding<Bool> {
        Binding {
            settings.options.fields.contains(field)
        } set: { on in
            if on { settings.options.fields.insert(field) } else { settings.options.fields.remove(field) }
        }
    }

    private var durationEnabled: Binding<Bool> {
        Binding {
            settings.options.durationTolerance != nil
        } set: { on in
            settings.options.durationTolerance = on ? 10 : nil
        }
    }

    private var toleranceBinding: Binding<Double> {
        Binding {
            settings.options.durationTolerance ?? 10
        } set: { settings.options.durationTolerance = $0 }
    }
}

extension TagField {
    var germanName: String {
        switch self {
        case .title: "Titel"
        case .artist: "Artist"
        case .album: "Album"
        case .albumArtist: "Album-Artist"
        case .remixer: "Remixer"
        case .label: "Label"
        case .genre: "Genre"
        case .style: "Style / Subgenre"
        case .bpm: "BPM"
        case .key: "Key"
        case .releaseDate: "Erscheinungsdatum"
        case .catalogNumber: "Katalognummer"
        case .isrc: "ISRC"
        case .trackNumber: "Tracknummer"
        case .publisher: "Verlag"
        case .url: "Link zur Quelle"
        case .cover: "Cover"
        }
    }
}
