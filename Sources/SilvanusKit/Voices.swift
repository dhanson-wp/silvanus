import Foundation

/// Where a voice's name came from.
public enum NameSource: String, Codable, Sendable { case callApp, voice, onlyOther, you }

/// What was worked out about a voice's name: where it came from, and the guess to
/// show for review when there is no sure name.
public struct VoiceNaming: Codable, Equatable, Sendable {
    public var source: NameSource?
    public var suggestion: String?

    public init(source: NameSource? = nil, suggestion: String? = nil) {
        self.source = source; self.suggestion = suggestion
    }
}

/// One voice on the call side: how long it talks, its clearest stretch to play back
/// (`sample` is `[start, end]` in seconds), and how its name was found.
public struct VoiceInfo: Codable, Equatable, Sendable {
    public var talk: TimeInterval
    public var sample: [TimeInterval]
    public var naming: VoiceNaming

    public init(talk: TimeInterval, sample: [TimeInterval], naming: VoiceNaming = VoiceNaming()) {
        self.talk = talk; self.sample = sample; self.naming = naming
    }
}

/// The label a transcript line is shown under.
public enum VoiceNames {
    /// The mic side is `me`. A call voice with a name in `speakers` has that name; one
    /// without is "Speaker N" (`ordinal`). A call line with no voice is `them`.
    public static func label(for line: TranscriptLine, speakers: [String: String], me: String, them: String) -> String {
        if line.side == .me { return me }
        guard let key = line.speaker else { return them }
        if let name = speakers[key] { return name }
        return "Speaker \(ordinal(key) ?? 1)"
    }

    /// The number in a voice key: `"s3"` is 3. Nil when the key isn't an "s" and a number.
    public static func ordinal(_ key: String) -> Int? {
        guard key.first == "s" else { return nil }
        return Int(key.dropFirst())
    }
}
