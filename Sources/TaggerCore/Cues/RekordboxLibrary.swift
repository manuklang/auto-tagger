import Foundation

/// The cue points of a rekordbox collection, read from its XML export (rekordbox's own database is encrypted).
/// Only tracks with cues are kept.
public struct RekordboxLibrary: Sendable {
    struct Track: Sendable {
        let path: String
        let seconds: Double?
        let cues: [CuePoint]
    }

    public enum ReadError: Error { case notAnExport }

    /// By lower-case, precomposed file name.
    private let tracks: [String: [Track]]

    public var trackCount: Int { tracks.values.reduce(0) { $0 + $1.count } }

    /// Reads a file of any size without loading it as a document; call it off the main actor.
    public init(xml url: URL) throws {
        guard let stream = InputStream(url: url) else { throw ReadError.notAnExport }
        try self.init(parser: XMLParser(stream: stream))
    }

    init(xml data: Data) throws {
        try self.init(parser: XMLParser(data: data))
    }

    private init(parser: XMLParser) throws {
        let reader = Reader()
        parser.delegate = reader
        guard parser.parse(), reader.isExport else { throw ReadError.notAnExport }
        tracks = Dictionary(grouping: reader.tracks) { Self.key(($0.path as NSString).lastPathComponent) }
    }

    /// The cues of this file, by position. Matched by path; a file that was moved since the export matches by
    /// name if its length agrees within two seconds.
    public func cues(for url: URL) -> [CuePoint] {
        guard let candidates = tracks[Self.key(url.lastPathComponent)] else { return [] }
        let path = Self.key(url.path)
        if let exact = candidates.first(where: { Self.key($0.path) == path }) { return exact.cues }
        guard let duration = try? AudioFile(url: url).duration() else { return [] }
        return candidates.first { track in
            track.seconds.map { abs($0 - duration) <= 2 } ?? false
        }?.cues ?? []
    }

    private static func key(_ text: String) -> String { text.precomposedStringWithCanonicalMapping.lowercased() }

    private final class Reader: NSObject, XMLParserDelegate {
        var tracks: [Track] = []
        var isExport = false
        private var path: String?
        private var seconds: Double?
        private var cues: [CuePoint] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            switch name {
            case "DJ_PLAYLISTS":
                isExport = true
            case "TRACK":
                // Playlists list tracks again, as <TRACK Key="…"/> without a location.
                path = attributes["Location"].flatMap(Self.path)
                seconds = attributes["TotalTime"].flatMap(Double.init)
                cues = []
            case "POSITION_MARK":
                guard let start = attributes["Start"].flatMap(Double.init) else { return }
                let number = attributes["Num"].flatMap(Int.init) ?? -1
                cues.append(CuePoint(start: start, end: attributes["End"].flatMap(Double.init),
                                     pad: number >= 0 ? number + 1 : nil, name: attributes["Name"] ?? "",
                                     color: Self.color(attributes)))
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard name == "TRACK" else { return }
            if let path, !cues.isEmpty {
                tracks.append(Track(path: path, seconds: seconds, cues: cues.sorted { $0.start < $1.start }))
            }
            path = nil
            cues = []
        }

        /// "file://localhost/Volumes/A%20B/x.mp3" -> "/Volumes/A B/x.mp3"
        private static func path(_ location: String) -> String? {
            let prefix = "file://localhost"
            guard location.hasPrefix(prefix) else { return nil }
            let raw = String(location.dropFirst(prefix.count))
            return raw.removingPercentEncoding ?? raw
        }

        private static func color(_ attributes: [String: String]) -> CuePoint.Color? {
            guard let red = attributes["Red"].flatMap(UInt8.init), let green = attributes["Green"].flatMap(UInt8.init),
                  let blue = attributes["Blue"].flatMap(UInt8.init) else { return nil }
            return .init(red: red, green: green, blue: blue)
        }
    }
}
