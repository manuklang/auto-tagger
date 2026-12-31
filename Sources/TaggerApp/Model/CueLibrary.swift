import Foundation
import Observation
import TaggerCore

/// Cue points for the player: from the chosen rekordbox export if it knows the track, else from the file, else
/// the hot cues set in DJBOX Native.
@Observable @MainActor
final class CueLibrary {
    enum State: Equatable { case none, loading, ready(tracks: Int), failed }

    private static let pathKey = "rekordboxXML"

    private(set) var state = State.none
    /// The chosen export; remembered between launches.
    private(set) var exportPath: String?
    @ObservationIgnored private var rekordbox: RekordboxLibrary?
    @ObservationIgnored private var loading: Task<Void, Never>?

    init() {
        if let path = UserDefaults.standard.string(forKey: Self.pathKey) { load(path) }
    }

    func choose(_ url: URL) {
        UserDefaults.standard.set(url.path, forKey: Self.pathKey)
        load(url.path)
    }

    func removeExport() {
        loading?.cancel()
        UserDefaults.standard.removeObject(forKey: Self.pathKey)
        exportPath = nil
        rekordbox = nil
        state = .none
    }

    /// Without waiting for an export that is still loading: views ask again when `state` changes.
    func cues(for url: URL) async -> [CuePoint] {
        let rekordbox = rekordbox
        return await Task.detached(priority: .userInitiated) {
            let own = rekordbox?.cues(for: url) ?? []
            if !own.isEmpty { return own }
            let embedded = EmbeddedCues.read(url)
            return embedded.isEmpty ? DJBOXLibrary.cues(for: url) : embedded
        }.value
    }

    private func load(_ path: String) {
        loading?.cancel()
        exportPath = path
        rekordbox = nil
        state = .loading
        loading = Task {
            let library = await Task.detached(priority: .utility) {
                try? RekordboxLibrary(xml: URL(fileURLWithPath: path))
            }.value
            guard !Task.isCancelled else { return }
            rekordbox = library
            state = library.map { .ready(tracks: $0.trackCount) } ?? .failed
        }
    }
}
