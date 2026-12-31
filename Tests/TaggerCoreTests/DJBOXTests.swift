import Foundation
import Testing
@testable import TaggerCore

@Suite struct DJBOXTests {
    @Test func messagesUseTheFormatDJBOXReads() throws {
        let root = URL.temporaryDirectory.appending(path: "djbox-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let tags = [URL(filePath: "/x/b.mp3"): TrackTags(), URL(filePath: "/x/a.mp3"): TrackTags(title: "A", artist: "B", bpm: "124")]
        try DJBOXInbox.write(.add, tags, root: root, now: Date(timeIntervalSince1970: 1000))
        try DJBOXInbox.write(.update, [:], root: root, now: Date(timeIntervalSince1970: 1001))

        let inbox = root.appending(path: "inbox")
        let names = try FileManager.default.contentsOfDirectory(atPath: inbox.path).sorted()
        #expect(names.count == 2)
        #expect(names[0].hasPrefix("1000000-") && names[0].hasSuffix(".json"))
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: inbox.appending(path: names[0]))) as? NSDictionary
        #expect(json == ["version": 1, "action": "add",
                         "tracks": [["path": "/x/a.mp3", "title": "A", "artist": "B"], ["path": "/x/b.mp3"]]])
    }

    private static let library = Data("""
        {"version":1,"tracks":[{"id":"1","path":"/x/other.mp3","hotCues":[{"t":9,"color":"#ffffff"}]},
        {"id":"2","path":"/x/K\u{F6}ln.mp3","hotCues":[{"t":46.5,"color":"#ff3b5c","name":"Drop"},null,{"t":0,"color":"rot"},{"color":"#000000"}]}]}
        """.utf8)

    @Test func readsHotCuesWithPadsInTimeOrder() {
        #expect(DJBOXLibrary.cues(for: URL(filePath: "/x/Ko\u{308}ln.mp3"), in: Self.library) == [
            CuePoint(start: 0, pad: 3),
            CuePoint(start: 46.5, pad: 1, name: "Drop", color: .init(red: 0xFF, green: 0x3B, blue: 0x5C)),
        ])
    }

    @Test func unknownTrackOrBrokenLibraryHasNoCues() {
        #expect(DJBOXLibrary.cues(for: URL(filePath: "/x/neu.mp3"), in: Self.library).isEmpty)
        #expect(DJBOXLibrary.cues(for: URL(filePath: "/x/neu.mp3"), in: Data("{".utf8)).isEmpty)
        #expect(DJBOXLibrary.cues(for: URL(filePath: "/x/neu.mp3"), root: URL(filePath: "/nicht/da")).isEmpty)
    }
}
