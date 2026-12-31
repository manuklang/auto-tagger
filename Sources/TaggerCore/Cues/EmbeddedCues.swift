import Foundation

/// Cue points stored inside the music file by Serato or Mixed In Key.
public enum EmbeddedCues {
    private static let serato = AudioFile.EmbeddedData(object: "Serato Markers2", comment: "SERATO_MARKERS_V2",
                                                       mp4Item: "----:com.serato.dj:markersv2")
    private static let mixedInKey = AudioFile.EmbeddedData(object: "CuePoints", comment: "CUEPOINTS",
                                                           mp4Item: "----:com.mixedinkey.mixedinkey:cuepoints")

    /// Sorted by position; [] if there are none or the file can't be read. Mixed In Key writes the same cues
    /// in both formats, so only one is used: Serato's, because it also has colours and loops.
    public static func read(_ url: URL) -> [CuePoint] {
        guard let file = try? AudioFile(url: url) else { return [] }
        if let data = try? file.read(serato) {
            let cues = parseSerato(data)
            if !cues.isEmpty { return cues }
        }
        if let data = try? file.read(mixedInKey) { return parseMixedInKey(data) }
        return []
    }

    // MARK: - Serato

    /// "Serato Markers2": bytes 01 01, then base64 text. In FLAC and MP4 that whole object (with a MIME type
    /// and name in front) is base64-encoded once more.
    static func parseSerato(_ data: Data) -> [CuePoint] {
        var bytes = [UInt8](data)
        if !bytes.starts(with: [1, 1]) {
            guard let object = decodeBase64(bytes) else { return [] }
            let name = Array("Serato Markers2\0".utf8)
            guard let at = object.indices.first(where: { object[$0...].starts(with: name) }) else { return [] }
            bytes = Array(object[(at + name.count)...])
        }
        guard bytes.starts(with: [1, 1]), let entries = decodeBase64(Array(bytes.dropFirst(2))),
              entries.starts(with: [1, 1]) else { return [] }
        return parseSeratoEntries(entries).sorted { $0.start < $1.start }
    }

    /// Entries: name, NUL, length (UInt32 big endian), payload; an empty name ends the list.
    private static func parseSeratoEntries(_ bytes: [UInt8]) -> [CuePoint] {
        var cues: [CuePoint] = []
        var at = 2
        while at < bytes.count, let end = bytes[at...].firstIndex(of: 0), end > at, end + 5 <= bytes.count {
            let name = String(decoding: bytes[at..<end], as: UTF8.self)
            let length = Int(uint32(bytes, end + 1))
            let start = end + 5
            guard length <= bytes.count - start else { break }
            let payload = Array(bytes[start..<(start + length)])
            switch name {
            case "CUE" where length >= 12:
                cues.append(CuePoint(start: Double(uint32(payload, 2)) / 1000, pad: Int(payload[1]) + 1,
                                     name: text(payload, from: 12),
                                     color: .init(red: payload[7], green: payload[8], blue: payload[9])))
            case "LOOP" where length >= 20:
                cues.append(CuePoint(start: Double(uint32(payload, 2)) / 1000,
                                     end: Double(uint32(payload, 6)) / 1000, name: text(payload, from: 20)))
            default:
                break
            }
            at = start + length
        }
        return cues
    }

    // MARK: - Mixed In Key

    /// Base64 of `{"cues": [{"name": "…", "time": <milliseconds>}]}`.
    static func parseMixedInKey(_ data: Data) -> [CuePoint] {
        struct Document: Decodable {
            struct Cue: Decodable {
                let name: String?
                let time: Double
            }
            let cues: [Cue]
        }
        let bytes = [UInt8](data)
        let json = bytes.first == UInt8(ascii: "{") ? bytes : decodeBase64(bytes) ?? []
        guard let document = try? JSONDecoder().decode(Document.self, from: Data(json)) else { return [] }
        return document.cues.sorted { $0.time < $1.time }.enumerated().map { i, cue in
            CuePoint(start: cue.time / 1000, pad: i + 1, name: cue.name ?? "")
        }
    }

    // MARK: - Helpers

    private static func uint32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        bytes[at..<(at + 4)].reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func text(_ bytes: [UInt8], from start: Int) -> String {
        String(decoding: bytes[start...].prefix { $0 != 0 }, as: UTF8.self)
    }

    /// Ignores line breaks, stops at the first NUL and repairs the padding both programs leave out. Serato can
    /// even drop the last character, which leaves a single one in the final group.
    static func decodeBase64(_ bytes: [UInt8]) -> [UInt8]? {
        var clean = bytes.prefix { $0 != 0 }.filter { byte in
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "+"), UInt8(ascii: "/"): true
            default: false
            }
        }
        if clean.count % 4 == 1 { clean.append(UInt8(ascii: "A")) }
        while clean.count % 4 != 0 { clean.append(UInt8(ascii: "=")) }
        return Data(base64Encoded: Data(clean)).map { [UInt8]($0) }
    }
}
