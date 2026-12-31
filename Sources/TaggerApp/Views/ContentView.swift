import SwiftUI
import TaggerCore
import UniformTypeIdentifiers

/// The window: icon rail and one dark pane on the indigo shell, the library on a white card beside them.
struct ContentView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var pane: Pane? = .review
    @ViewState private var showsImporter = false
    @ViewState private var showsBackupWarning = false
    @ViewState private var confirmsClear = false
    @ViewState private var importError: String?

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                Rail(pane: $pane, addFiles: { showsImporter = true }, clearList: clearList)
                if let pane {
                    paneContent(pane)
                        .frame(width: 330)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .foregroundStyle(.white)
            .tint(Color(red: 0.55, green: 0.53, blue: 1))
            .environment(\.colorScheme, .dark)

            LibraryCard(addFiles: { showsImporter = true })
                .background(Theme.card)
                .clipShape(.rect(cornerRadius: 22))
                .shadow(color: .black.opacity(0.25), radius: 18, x: -4)
                .padding(8)
                .environment(\.colorScheme, .light)
        }
        .font(.rubik(13))
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: pane)
        .background { ShellBackground() }
        .ignoresSafeArea()
        .navigationTitle("Auto-Tagger")
        .dropDestination(for: URL.self) { urls, _ in
            guard !library.isBusy else { return false }
            library.add(urls)
            return true
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.audio, .folder],
                      allowsMultipleSelection: true) { result in
            switch result {
            case let .success(urls): library.add(urls)
            case let .failure(error): importError = error.localizedDescription
            }
        }
        .alert("Dateien konnten nicht hinzugefügt werden", isPresented: binding(for: $importError)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .alert("Bild kann nicht verwendet werden", isPresented: coverErrorShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.coverError ?? "")
        }
        .alert("DJBOX konnte die Tracks nicht übernehmen", isPresented: djboxErrorShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.djboxError ?? "")
        }
        .alert("Ungespeicherte Änderungen", isPresented: $confirmsClear) {
            Button("Abbrechen", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button("Verwerfen und leeren", role: .destructive) { library.clear() }
        } message: {
            Text(LibraryModel.unsavedMessage(files: library.pendingCount, losing: "Beim Leeren der Liste"))
        }
        .sheet(isPresented: $showsBackupWarning) {
            BackupWarning()
        }
        .onChange(of: library.rows.isEmpty) { _, isEmpty in
            if isEmpty { player.stop() } // the list was cleared
        }
        .onAppear {
            if !settings.hasSeenBackupWarning { showsBackupWarning = true }
        }
    }

    @ViewBuilder
    private func paneContent(_ pane: Pane) -> some View {
        switch pane {
        case .review: ChangesPane()
        case .platforms: PlatformPane()
        case .options: OptionsPane()
        }
    }

    private func clearList() {
        if library.pendingCount > 0 { confirmsClear = true } else { library.clear() }
    }

    private func binding(for message: Binding<String?>) -> Binding<Bool> {
        Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }
    }

    private var djboxErrorShown: Binding<Bool> {
        Binding { library.djboxError != nil } set: { if !$0 { library.djboxError = nil } }
    }

    private var coverErrorShown: Binding<Bool> {
        Binding { library.coverError != nil } set: { if !$0 { library.coverError = nil } }
    }
}

/// White card: title and search, the hero, and the track list (or the drop area while it is empty).
private struct LibraryCard: View {
    @Environment(LibraryModel.self) private var library
    let addFiles: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Bibliothek")
                    .font(.rubik(30, .medium))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !library.rows.isEmpty { SearchField() }
            }
            .frame(height: 38)
            .padding(.horizontal, 26)

            HeroCard(addFiles: addFiles)
                .padding(.horizontal, 26)

            if library.rows.isEmpty {
                DropHint(action: addFiles)
                    .padding(.horizontal, 26)
                    .padding(.bottom, 26)
            } else {
                TrackList()
            }
        }
        .padding(.top, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
    }
}

private struct SearchField: View {
    @Environment(LibraryModel.self) private var library
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var library = library
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.inkSecondary)
                .accessibilityHidden(true)
            TextField("Liste durchsuchen", text: $library.searchText)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onExitCommand { library.searchText = "" }
            if !library.searchText.isEmpty {
                Button("Suche löschen", systemImage: "xmark.circle.fill") { library.searchText = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 230, height: 34)
        .background(.white, in: .rect(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(isFocused ? Theme.accent : Theme.ink.opacity(0.12), lineWidth: isFocused ? 1.5 : 1)
        }
        .shadow(color: Theme.accent.opacity(0.08), radius: 8, y: 3)
    }
}

/// Empty library: a large target for the first files.
private struct DropHint: View {
    @Environment(LibraryModel.self) private var library
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.accent)
                Text("Dateien oder Ordner hierher ziehen")
                    .font(.rubik(17, .medium))
                Text("oder klicken, um sie auszuwählen")
                    .foregroundStyle(Theme.inkSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.accent.opacity(0.04), in: .rect(cornerRadius: 24))
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
            }
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .disabled(library.isBusy)
    }
}
