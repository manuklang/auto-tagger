import Foundation
import Observation
import SwiftUI
import TaggerCore

/// The file list and everything that happens to it: tagging runs produce pending changes, which only
/// `save` writes (through the one shared `TagWriter`); `undo` takes the last save back.
@Observable @MainActor
final class LibraryModel {
    enum RunKind { case tag, cover }

    var rows: [FileRow] = []
    var selection: Set<URL> = []
    /// Filters the list. Rows that are filtered out leave the selection, so no action touches a hidden row
    /// through it.
    var searchText = "" {
        didSet {
            guard searchText != oldValue, !selection.isEmpty else { return }
            selection.formIntersection(visibleRows.map(\.id))
        }
    }
    var isRunning = false { didSet { openWaiting() } }
    var isSaving = false { didSet { openWaiting() } }
    var isAdding = false { didSet { openWaiting() } }
    var canUndo = false
    /// What the current (or last) engine run does: tag all selected fields, or fetch covers only.
    var runKind: RunKind = .tag
    /// Files in the current (or last) run; 0 when nothing ran yet.
    var runTotal = 0
    var counts: (done: Int, found: Int, notFound: Int, failed: Int) = (0, 0, 0, 0)
    /// Whether the hero shows the run or save summary (while running or saving, and afterwards until the next action).
    var showsProgress = false
    /// Result of the last save or undo, shown in the progress area instead of the run summary.
    var writeSummary: WriteSummary?
    /// Message for the "image can't be used" alert of the cover tools.
    var coverError: String?
    /// Message for the "DJBOX" alert.
    var djboxError: String?
    /// Last error per platform from the most recent run ("blocked" = bot protection).
    var platformErrors: [PlatformID: String] = [:]

    @ObservationIgnored let writer = TagWriter()
    @ObservationIgnored var runTask: Task<Void, Never>?
    @ObservationIgnored var index: [URL: Int] = [:]
    /// Status of each run target before the run started (restored for rows a cancelled run never reached).
    @ObservationIgnored var statusBeforeRun: [URL: RowStatus] = [:]
    /// The pending changes of the last save that reached the disk, given back to the rows on undo.
    @ObservationIgnored var lastSaved: [URL: SavedPending] = [:]
    /// Files another app handed over while the list was busy.
    @ObservationIgnored private var waitingFiles: [URL] = []
    /// Bumped on every row mutation; lets the quit confirmation notice changes made after it was given.
    @ObservationIgnored private(set) var revision = 0

    /// Rows with at least one pending field.
    var pendingCount: Int { rows.reduce(0) { $0 + ($1.hasPending ? 1 : 0) } }
    var selectedPendingCount: Int { rows.reduce(0) { $0 + ($1.hasPending && selection.contains($1.id) ? 1 : 0) } }
    /// Taggen, Speichern, Rückgängig and the cover tools are disabled while this is true.
    var isBusy: Bool { isRunning || isSaving || isAdding }

    /// The rows that match the search, in list order.
    var visibleRows: [FileRow] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return rows }
        return rows.filter { row in
            [row.fileName, row.displayTitle, row.displayArtist].contains { $0.localizedStandardContains(query) }
        }
    }

    /// The row `offset` places from the selected one in the visible list, if there is one.
    func neighbor(of id: URL, offset: Int) -> URL? {
        let visible = visibleRows
        guard let i = visible.firstIndex(where: { $0.id == id }), visible.indices.contains(i + offset) else { return nil }
        return visible[i + offset].id
    }

    func row(_ id: URL) -> FileRow? { index[id].map { rows[$0] } }

    func mutateRow(_ id: URL, _ body: (inout FileRow) -> Void) {
        guard let i = index[id] else { return }
        revision &+= 1
        body(&rows[i])
    }

    // MARK: - Files

    /// Files another app (DJBOX, Finder) opens here: they are added and selected, once the list is free.
    func open(_ urls: [URL]) {
        waitingFiles += urls
        openWaiting()
    }

    private func openWaiting() {
        guard !waitingFiles.isEmpty, !isBusy else { return }
        Task {
            guard !isBusy else { return } // the end of that work calls again
            let files = waitingFiles
            waitingFiles = []
            add(files, select: true)
        }
    }

    /// Hands the files of these rows to DJBOX Native, as they are on disk.
    func sendToDJBOX(_ ids: Set<URL>) {
        let files = rows.map(\.id).filter(ids.contains)
        Task { djboxError = await DJBOXLink.send(files) }
    }

    /// Adds audio files from files and folders (recursive). Tags are read off the main thread.
    func add(_ urls: [URL], select: Bool = false) {
        guard !isBusy, !urls.isEmpty else { return }
        isAdding = true
        searchText = "" // new rows must not stay hidden behind an old search
        hideProgress()
        let known = Set(index.keys)
        Task {
            let (files, newRows) = await Task.detached(priority: .userInitiated) { () -> ([URL], [FileRow]) in
                let accessed = urls.filter { $0.startAccessingSecurityScopedResource() }
                defer { accessed.forEach { $0.stopAccessingSecurityScopedResource() } }
                let files = FileScanner.audioFiles(in: urls)
                return (files, files.filter { !known.contains($0) }.map(FileRow.init(url:)))
            }.value
            for row in newRows where index[row.id] == nil {
                index[row.id] = rows.count
                rows.append(row)
            }
            if select, !files.isEmpty { selection = Set(files) }
            isAdding = false
        }
    }

    /// Removes every row; pending changes are dropped (the UI asks first). The undo of the last save stays.
    func clear() {
        guard !isBusy else { return }
        rows = []
        index = [:]
        selection = []
        searchText = ""
        runTotal = 0
        counts = (0, 0, 0, 0)
        platformErrors = [:]
        hideProgress()
    }

    /// Drops the pending changes of these rows.
    func discard(rows ids: Set<URL>) {
        guard !isBusy else { return }
        for id in ids {
            mutateRow(id) { $0.dropPending() }
        }
    }

    /// Edits one row's pending change (review pane) and keeps the status in step.
    func editPending(_ id: URL, _ body: (inout PendingChange) -> Void) {
        guard !isBusy else { return }
        mutateRow(id) { row in
            guard var p = row.pending else { return }
            body(&p)
            row.pending = p
            row.refreshStatusFromPending()
        }
    }

    /// A text value typed in the review pane: the field counts as the user's own from now on.
    func editText(_ id: URL, _ field: TagField, _ text: String) {
        guard !isBusy else { return }
        mutateRow(id) { row in
            guard var p = row.pending else { return }
            // The TextField setter also fires without a change (commit, focus) and sends "" for nil.
            guard !VerifyRules.equal(field, written: text, readBack: p.values[text: field]) else { return }
            p.setText(field, text)
            row.pending = p
            row.userEdited.insert(field)
            row.refreshStatusFromPending()
        }
    }

    func hideProgress() {
        writeSummary = nil
        withAnimation(.smooth) { showsProgress = false }
    }

    // MARK: - Helpers

    func clearNotes() {
        for i in rows.indices where rows[i].note != nil { rows[i].note = nil }
    }

    func scheduleNoteClearing() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, !self.isRunning else { return }
            self.clearNotes()
        }
    }

    /// Text fields as read and the front cover, read off the main actor; `nil` if the file can't be read.
    nonisolated static func readFromDisk(_ url: URL) async -> TrackTags? {
        await Task.detached(priority: .userInitiated) { try? TagWriter.readFromDisk(url) }.value
    }

    /// Cover download for the engine: plain request, 20 s timeout, generic User-Agent.
    nonisolated static let loadCover: @Sendable (URL) async throws -> Data = { url in
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("AutoTagger/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
