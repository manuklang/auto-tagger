import AppKit
import CoreTransferable
import SwiftUI
import TaggerCore
import UniformTypeIdentifiers

/// The tracks. Multi-selection drives the review pane and the cover tools; an image dropped on a row becomes
/// the proposed cover of the selection (or of that row).
struct TrackList: View {
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player

    var body: some View {
        @Bindable var library = library
        let rows = library.visibleRows
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Deine Tracks")
                    .font(.rubik(19, .medium))
                    .accessibilityAddTraits(.isHeader)
                Text(library.selection.isEmpty ? "\(rows.count)" : "\(library.selection.count) von \(rows.count) ausgewählt")
                    .foregroundStyle(Theme.inkSecondary)
                    .monospacedDigit()
                Spacer()
                Button(library.selection.isEmpty ? "Alle auswählen" : "Auswahl aufheben") {
                    library.selection = library.selection.isEmpty ? Set(rows.map(\.id)) : []
                }
                .buttonStyle(.plain)
                .underline()
                .foregroundStyle(Theme.accent)
                .disabled(rows.isEmpty)
            }
            .padding(.horizontal, 26)

            if rows.isEmpty {
                Text("Kein Track passt zu „\(library.searchText)“.")
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List(selection: $library.selection) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            TrackRow(number: index + 1, row: row, isSelected: library.selection.contains(row.id))
                                .dropDestination(for: RowDrop.self) { items, _ -> Bool in drop(items, on: row.id) }
                                .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .contextMenu(forSelectionType: URL.self) { ids in
                        if !ids.isEmpty { TrackActions(ids: ids) }
                    }
                    .onKeyPress(.space) {
                        guard library.selection.count == 1, let id = library.selection.first else { return .ignored }
                        player.toggle(id)
                        return .handled
                    }
                    .onChange(of: library.selection) { _, selection in
                        if selection.count == 1, let id = selection.first { proxy.scrollTo(id) }
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    /// Audio files and folders are added to the list. An image becomes the cover of the whole selection
    /// when dropped on a selected row, otherwise of that row only.
    private func drop(_ items: [RowDrop], on id: URL) -> Bool {
        guard !library.isBusy else { return false }
        var addable: [URL] = []
        var image: RowDrop?
        for item in items {
            switch item {
            case let .file(url) where url.isFileURL:
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
                    if image == nil { image = item }
                } else {
                    addable.append(url)
                }
            case .file:
                break // web links are not files
            case .image:
                if image == nil { image = item }
            }
        }
        if !addable.isEmpty {
            library.add(addable)
            return true
        }
        guard let image else { return false }
        let targets = library.selection.contains(id) ? library.selection : [id]
        Task {
            let data: Data? = switch image {
            case let .image(data): data
            case let .file(url): await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
            }
            do {
                try library.setCover(imageData: data ?? Data(), for: targets)
            } catch {
                library.coverError = CoverMenuItems.notAnImageMessage
            }
        }
        return true
    }
}

/// Actions for the given rows, in the context menu and behind each row's "…" button.
private struct TrackActions: View {
    @Environment(LibraryModel.self) private var library
    let ids: Set<URL>

    var body: some View {
        let targets = library.rows.filter { ids.contains($0.id) }
        Button(ids.count == 1 ? "Speichern" : "Auswahl speichern") {
            library.selection = ids
            library.save(onlySelection: true)
        }
        .disabled(library.isBusy || !targets.contains { $0.hasPending })
        Button("Änderungen verwerfen") { library.discard(rows: ids) }
            .disabled(library.isBusy || !targets.contains { $0.pending != nil })
        Divider()
        Button(ids.count == 1 ? "An DJBOX senden" : "\(ids.count) Tracks an DJBOX senden") { library.sendToDJBOX(ids) }
            .disabled(library.isBusy)
        Divider()
        CoverMenuItems(targets: ids)
    }
}

private struct TrackRow: View {
    let number: Int
    let row: FileRow
    let isSelected: Bool
    @Environment(PlayerModel.self) private var player
    @ViewState private var isHovered = false

    var body: some View {
        let isProminent = isSelected
        HStack(spacing: 14) {
            Text(number < 10 ? "0\(number)" : "\(number)")
                .font(.rubik(13, .medium).monospacedDigit())
                .foregroundStyle(isProminent ? .white : Theme.inkSecondary)
                .frame(minWidth: 26, alignment: .trailing)
                .accessibilityHidden(true)
            cover
            VStack(alignment: .leading, spacing: 3) {
                Text(row.displayTitle)
                    .font(.rubik(14, .medium))
                    .foregroundStyle(isProminent ? .white : Theme.ink)
                Text("\(row.displayArtist) · \(row.fileName)")
                    .font(.rubik(12))
                    .foregroundStyle(isProminent ? .white : Theme.inkSecondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .help(row.fileName)
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusCell(row: row, isProminent: isProminent)
            Menu {
                TrackActions(ids: [row.id])
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(isProminent ? .white : Theme.ink)
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Aktionen für \(row.displayTitle)")
        }
        .padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(isSelected ? Theme.accent : .clear)
                .padding(.horizontal, -8)
        }
        .background { NativeHighlightOff() }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
    }

    /// The cover is also the play button; the symbol shows while the pointer is over the row or it plays.
    private var cover: some View {
        let isPlaying = player.isPlaying(row.id)
        return Button { player.toggle(row.id) } label: {
            CoverImage(source: row.coverSource, size: 44, cornerRadius: 12)
                .overlay {
                    if isPlaying || isHovered {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.black.opacity(0.45), in: .rect(cornerRadius: 12))
                    }
                }
        }
        .buttonStyle(.plain)
        .help(isPlaying ? "Anhalten" : "Abspielen")
        .accessibilityLabel(isPlaying ? "\(row.displayTitle) anhalten" : "\(row.displayTitle) abspielen")
    }
}

/// Switches off the selection highlight of the table behind the `List`; selection itself keeps working.
private struct NativeHighlightOff: NSViewRepresentable {
    func makeNSView(context: Context) -> FinderView { FinderView() }
    func updateNSView(_ view: FinderView, context: Context) { view.apply() }

    final class FinderView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            var ancestor = superview
            while let view = ancestor {
                if let table = view as? NSTableView {
                    if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
                    return
                }
                ancestor = view.superview
            }
        }
    }
}

/// Something dropped on a table row: image data from another app, or a file (audio, folder or image).
enum RowDrop: Transferable {
    case image(Data)
    case file(URL)

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { RowDrop.image($0) }
        ProxyRepresentation { (url: URL) in RowDrop.file(url) }
    }
}

private struct StatusCell: View {
    let row: FileRow
    let isProminent: Bool

    var body: some View {
        let look = self.look
        HStack(spacing: 8) {
            if let note = row.note {
                Text(note)
                    .foregroundStyle(isProminent ? .white : Theme.inkSecondary)
                    .help(note)
            }
            if row.status == .running { ProgressView().controlSize(.small) }
            Text(look.text)
                .foregroundStyle(isProminent ? .white : look.color)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background((isProminent ? Color.white : look.color).opacity(isProminent ? 0.2 : 0.1), in: .capsule)
                .help(look.help)
        }
        .font(.rubik(12, .medium))
        .lineLimit(1)
    }

    private var look: (text: String, color: Color, help: String) {
        switch row.status {
        case .waiting:
            ("wartet", Theme.inkSecondary, "Noch nicht getaggt")
        case .stopped:
            (withPending("gestoppt"), Theme.inkSecondary, "Der Lauf wurde angehalten")
        case .running:
            ("läuft", Theme.accent, "Die Plattformen werden abgefragt")
        case let .proposed(platform, changes):
            (Self.changes(changes), Theme.accent, "Vorschlag von \(platform.displayName)")
        case let .edited(changes):
            (Self.changes(changes), Theme.accent, "Mit den Cover-Werkzeugen geändert")
        case let .noChanges(platform):
            ("keine Änderung", Theme.inkSecondary,
             "Treffer bei \(platform.displayName); die Datei hat schon diese Werte")
        case .notFound:
            (withPending("nicht gefunden"), Theme.inkSecondary, "Keine Plattform hat einen sicheren Treffer")
        case .saved:
            ("gespeichert ✓", Theme.green, "Geschrieben und in der Datei nachgeprüft")
        case let .verifyFailed(fields):
            ("Prüfung fehlgeschlagen", Theme.red, "Diese Felder stehen nach dem Schreiben anders in der Datei: "
                + fields.map(\.germanName).joined(separator: ", "))
        case let .failed(message):
            (withPending("Fehler: \(message)"), Theme.red, message)
        }
    }

    /// A re-tag that found nothing (or was stopped) leaves an earlier pending change in place: say so.
    private func withPending(_ text: String) -> String {
        row.hasPending ? text + " · Änderung offen" : text
    }

    private static func changes(_ count: Int) -> String {
        count == 1 ? "1 Änderung" : "\(count) Änderungen"
    }
}
