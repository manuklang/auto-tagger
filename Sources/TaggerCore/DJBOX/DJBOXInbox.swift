import Foundation

/// Messages to DJBOX Native: files to take into its collection, or files whose tags were just written.
/// Each message is one JSON file in DJBOX's `inbox` folder, where it waits until DJBOX runs.
public enum DJBOXInbox {
    public enum Action: String, Codable, Sendable { case add, update }

    /// Posted system-wide after a message was written, so that a running DJBOX reads it at once.
    public static let notification = Notification.Name("app.djbox.native.inbox")

    /// DJBOX Native's data folder.
    public static var defaultRoot: URL {
        URL.applicationSupportDirectory.appending(path: "DJBOX Native", directoryHint: .isDirectory)
    }

    struct Message: Codable, Equatable {
        struct Item: Codable, Equatable {
            var path: String
            var title, artist, album, genre: String?
        }

        var version = 1
        var action: Action
        var tracks: [Item]
    }

    /// Writes one message about these files, in path order.
    public static func write(_ action: Action, _ tags: [URL: TrackTags], root: URL = defaultRoot, now: Date = .now) throws {
        let items = tags.sorted { $0.key.path < $1.key.path }.map { url, tags in
            Message.Item(path: url.path, title: tags.title, artist: tags.artist, album: tags.album, genre: tags.genre)
        }
        let folder = root.appending(path: "inbox", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The name starts with the time in milliseconds: DJBOX reads the messages in name order.
        let name = "\(Int(now.timeIntervalSince1970 * 1000))-\(UUID().uuidString).json"
        try JSONEncoder().encode(Message(action: action, tracks: items)).write(to: folder.appending(path: name), options: .atomic)
    }
}
