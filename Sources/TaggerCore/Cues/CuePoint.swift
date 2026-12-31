import Foundation

/// A cue point or loop set in a DJ program. Auto-Tagger only shows them; it never writes them.
public struct CuePoint: Sendable, Equatable {
    public struct Color: Sendable, Equatable {
        public let red, green, blue: UInt8

        public init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red; self.green = green; self.blue = blue
        }
    }

    /// Seconds from the start of the track.
    public let start: TimeInterval
    /// End of the loop; `nil` for a plain cue.
    public let end: TimeInterval?
    /// Hot cue pad, counted from 1; `nil` for a memory cue or a loop without a pad.
    public let pad: Int?
    public let name: String
    public let color: Color?

    public init(start: TimeInterval, end: TimeInterval? = nil, pad: Int? = nil, name: String = "", color: Color? = nil) {
        self.start = start; self.end = end; self.pad = pad; self.name = name; self.color = color
    }
}
