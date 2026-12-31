import Foundation
import Testing
@testable import TaggerCore

@Suite struct CueTests {
    /// COLOR, CUE 1 "Drop ü" at 46.653 s, CUE 0 without a name at 0 s, LOOP "Break" 60-64 s, BPMLOCK.
    private static let markers = "AQFDT0xPUgAAAAAEAP///0NVRQAAAAAUAAEAALY9AMyIAAAARHJvcCDDvABDVUUAAAAADQAA\nAAAAAADJAMwAAABMT09QAAAAABoAAAAA6mAAAPoA/////wAnquEAAEJyZWFrAEJQTUxPQ0sA\nAAAAAQAA"
    private static let mixedInKey = #"{"algorithm": 14, "cues": [{"name": "B", "time": 46601.5}, {"name": "A", "time": 150.25}], "source": "mixedinkey"}"#

    private static let expected = [
        CuePoint(start: 0, pad: 1, color: .init(red: 0xC9, green: 0, blue: 0xCC)),
        CuePoint(start: 46.653, pad: 2, name: "Drop ü", color: .init(red: 0xCC, green: 0x88, blue: 0)),
        CuePoint(start: 60, end: 64, name: "Break"),
    ]

    private static func object(_ text: String, padding: Int = 0) -> Data {
        Data([1, 1]) + Data(text.utf8) + Data(count: padding)
    }

    @Test func readsSeratoCuesAndLoops() {
        #expect(EmbeddedCues.parseSerato(Self.object(Self.markers, padding: 40)) == Self.expected)
    }

    @Test func readsSeratoCuesWrappedForFLACAndMP4() {
        let inner = Data("application/octet-stream\0\0Serato Markers2\0".utf8) + Self.object(Self.markers)
        #expect(EmbeddedCues.parseSerato(inner.base64EncodedData()) == Self.expected)
    }

    @Test func brokenSeratoDataNeverCrashes() {
        let whole = [UInt8](Self.object(Self.markers))
        for length in 0..<whole.count {
            _ = EmbeddedCues.parseSerato(Data(whole.prefix(length)))
        }
        #expect(EmbeddedCues.parseSerato(Data("kein Marker".utf8)).isEmpty)
        // An entry that claims to be longer than the data.
        let lying = Data([1, 1]) + Data("CUE\0".utf8) + Data([0xFF, 0xFF, 0xFF, 0xFF, 0])
        #expect(EmbeddedCues.parseSerato(Data([1, 1]) + lying.base64EncodedData()).isEmpty)
    }

    @Test func readsMixedInKeyCuesInMilliseconds() {
        let cues = EmbeddedCues.parseMixedInKey(Data(Self.mixedInKey.utf8).base64EncodedData())
        #expect(cues == [CuePoint(start: 0.15025, pad: 1, name: "A"), CuePoint(start: 46.6015, pad: 2, name: "B")])
        #expect(EmbeddedCues.parseMixedInKey(Data("{}".utf8)).isEmpty)
    }

    @Test func readsObjectsFromMP3AndPrefersSerato() throws {
        let json = Data(Self.mixedInKey.utf8).base64EncodedData()
        let both = try Self.mp3(objects: [("CuePoints", json), ("Serato Markers2", Self.object(Self.markers))])
        let one = try Self.mp3(objects: [("CuePoints", json)])
        let none = try Self.mp3(objects: [])
        defer { [both, one, none].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(EmbeddedCues.read(both) == Self.expected)
        #expect(EmbeddedCues.read(one).map(\.name) == ["A", "B"])
        #expect(EmbeddedCues.read(none).isEmpty)
    }

    @Test func savingTagsKeepsTheCues() throws {
        let file = try Self.mp3(objects: [("Serato Markers2", Self.object(Self.markers))])
        defer { try? FileManager.default.removeItem(at: file) }
        try AudioFile(url: file).write(TrackTags(title: "Neu"), fields: [.title])
        #expect(try AudioFile(url: file).readTags().title == "Neu")
        #expect(EmbeddedCues.read(file) == Self.expected)
    }

    @Test func readsRekordboxExport() throws {
        let file = try Self.mp3(objects: [])
        defer { try? FileManager.default.removeItem(at: file) }
        let name = file.lastPathComponent
        func export(location: String, seconds: Int) throws -> RekordboxLibrary {
            try RekordboxLibrary(xml: Data("""
                <?xml version="1.0" encoding="UTF-8"?>
                <DJ_PLAYLISTS Version="1.0.0"><COLLECTION Entries="2">
                <TRACK TrackID="1" TotalTime="\(seconds)" Location="file://localhost\(location)">
                <TEMPO Inizio="0.025" Bpm="140.00"/>
                <POSITION_MARK Name="Outro" Type="4" Start="20.5" End="24.5" Num="-1"/>
                <POSITION_MARK Name="" Type="0" Start="5.596" Num="0" Red="255" Green="55" Blue="111"/>
                </TRACK>
                <TRACK TrackID="2" TotalTime="9" Location="file://localhost/ohne%20Cues.mp3"/>
                </COLLECTION><PLAYLISTS><NODE><TRACK Key="1"/></NODE></PLAYLISTS></DJ_PLAYLISTS>
                """.utf8))
        }
        let cues = [CuePoint(start: 5.596, pad: 1, color: .init(red: 255, green: 55, blue: 111)),
                    CuePoint(start: 20.5, end: 24.5, name: "Outro")]
        let same = try export(location: file.path, seconds: 999)
        #expect(same.trackCount == 1)
        #expect(same.cues(for: file) == cues)
        // Moved since the export: the name and the length (about one second) have to agree.
        #expect(try export(location: "/Volumes/Alt/\(name)", seconds: 1).cues(for: file) == cues)
        #expect(try export(location: "/Volumes/Alt/\(name)", seconds: 300).cues(for: file).isEmpty)
        #expect(throws: RekordboxLibrary.ReadError.self) { try RekordboxLibrary(xml: Data("<a/>".utf8)) }
    }

    @Test func waveformOfSilenceIsFlat() throws {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/silence", withExtension: "wav"))
        let waveform = try Waveform.read(url, buckets: 50)
        #expect(waveform.peaks == [Float](repeating: 0, count: 50))
        #expect(abs(waveform.duration - 1) < 0.01)
    }

    /// The silent MP3 fixture with an ID3v2.4 tag that holds these GEOB frames.
    private static func mp3(objects: [(String, Data)]) throws -> URL {
        func size(_ n: Int) -> Data { Data([21, 14, 7, 0].map { UInt8(n >> $0 & 0x7F) }) }
        var frames = Data()
        for (description, content) in objects {
            let body = Data([0]) + Data("application/octet-stream\0\0\(description)\0".utf8) + content
            frames += Data("GEOB".utf8) + size(body.count) + Data([0, 0]) + body
        }
        let source = try #require(Bundle.module.url(forResource: "Fixtures/silence", withExtension: "mp3"))
        let audio = try Data(contentsOf: source)
        let tag = objects.isEmpty ? Data() : Data("ID3".utf8) + Data([4, 0, 0]) + size(frames.count) + frames
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cue-\(UUID().uuidString).mp3")
        try (tag + audio).write(to: url)
        return url
    }
}
