import Foundation

/// Hot cues set in DJBOX Native, read from its `library.json`. Never writes it.
public enum DJBOXLibrary {
    public static func cues(for url: URL, root: URL = DJBOXInbox.defaultRoot) -> [CuePoint] {
        guard let data = try? Data(contentsOf: root.appending(path: "library.json")) else { return [] }
        return cues(for: url, in: data)
    }

    static func cues(for url: URL, in data: Data) -> [CuePoint] {
        let library = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let tracks = library?["tracks"] as? [[String: Any]] ?? []
        let path = key(url.path)
        guard let track = tracks.first(where: { ($0["path"] as? String).map(key) == path }),
              let pads = track["hotCues"] as? [Any] else { return [] }
        return pads.enumerated().compactMap { index, pad -> CuePoint? in
            guard let pad = pad as? [String: Any], let start = pad["t"] as? Double, start.isFinite, start >= 0 else { return nil }
            return CuePoint(start: start, pad: index + 1, name: pad["name"] as? String ?? "",
                            color: (pad["color"] as? String).flatMap(color))
        }.sorted { $0.start < $1.start }
    }

    /// The same file can be spelled with composed or decomposed umlauts.
    private static func key(_ path: String) -> String { path.precomposedStringWithCanonicalMapping }

    /// "#rrggbb"
    private static func color(_ text: String) -> CuePoint.Color? {
        let hex = text.hasPrefix("#") ? text.dropFirst() : text[...]
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return .init(red: UInt8(value >> 16), green: UInt8(value >> 8 & 0xFF), blue: UInt8(value & 0xFF))
    }
}
