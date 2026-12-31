import AppKit
import TaggerCore

/// Connection to DJBOX Native: sends tracks there and reports files whose tags were saved.
@MainActor
enum DJBOXLink {
    private static let bundleID = "app.djbox.native"
    /// First version that reads the messages.
    static let minimumVersion = "1.2"

    /// Files that were just saved or taken back. Without DJBOX on this Mac nothing is written.
    static func tagsChanged(_ tags: [URL: TrackTags]) {
        guard !tags.isEmpty, newestApp() != nil else { return }
        try? post(.update, tags) // DJBOX shows older tags then; the files themselves are saved
    }

    /// Adds the files to DJBOX's collection and brings DJBOX to the front. Returns a message if that fails.
    static func send(_ files: [URL]) async -> String? {
        guard let app = newestApp() else {
            return "Dafür brauchst du DJBOX Native \(minimumVersion) oder neuer im Programme-Ordner."
        }
        let tags = await Task.detached(priority: .userInitiated) {
            files.reduce(into: [URL: TrackTags]()) { result, file in
                guard FileManager.default.fileExists(atPath: file.path) else { return }
                result[file] = (try? AudioFile(url: file).readTags()) ?? TrackTags()
            }
        }.value
        guard !tags.isEmpty else { return "Die Dateien wurden nicht gefunden." }
        do {
            try post(.add, tags)
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private static func post(_ action: DJBOXInbox.Action, _ tags: [URL: TrackTags]) throws {
        try DJBOXInbox.write(action, tags)
        DistributedNotificationCenter.default().postNotificationName(DJBOXInbox.notification, object: nil,
                                                                    userInfo: nil, deliverImmediately: true)
    }

    /// The newest installed copy (an older one may be kept as a backup), if it is new enough.
    private static func newestApp() -> URL? {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID)
            .map { ($0, Bundle(url: $0)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0") }
            .filter { $0.1.compare(minimumVersion, options: .numeric) != .orderedAscending }
            .max { $0.1.compare($1.1, options: .numeric) == .orderedAscending }?.0
    }
}
