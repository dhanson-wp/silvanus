import Foundation

/// Everything the naming rule reads.
public struct NamingInput: Sendable {
    public var segments: [VoiceSegment]
    public var info: [String: VoiceInfo]
    public var embeddings: [String: [Float]]
    public var model: String
    public var samples: [CallAppSample]
    public var book: VoiceBook
    public var invitees: [String]
    public var myNames: [String]
    public var ownAddresses: Set<String>

    public init(segments: [VoiceSegment], info: [String: VoiceInfo], embeddings: [String: [Float]], model: String,
                samples: [CallAppSample], book: VoiceBook, invitees: [String], myNames: [String],
                ownAddresses: Set<String> = []) {
        self.segments = segments; self.info = info; self.embeddings = embeddings; self.model = model
        self.samples = samples; self.book = book; self.invitees = invitees; self.myNames = myNames
        self.ownAddresses = ownAddresses
    }
}

public struct NamingResult: Equatable, Sendable {
    /// Voice key to name, for `meeting.json` speakers.
    public var names: [String: String]
    /// The input's voices with `naming` filled.
    public var info: [String: VoiceInfo]
    /// Voice key to the name to teach the saved voices (only names the call app gave a substantial voice).
    public var teach: [String: String]

    public init(names: [String: String] = [:], info: [String: VoiceInfo] = [:], teach: [String: String] = [:]) {
        self.names = names; self.info = info; self.teach = teach
    }
}

/// Decides each call voice's name: the call app's vote, then a saved voice, then the one other person.
public enum SpeakerNaming {
    /// A voice with less talk than this is never a real voice in the call.
    public static let reviewMinTalk: TimeInterval = 5
    /// A voice with this much talk is substantial on its own.
    public static let substantialTalk: TimeInterval = 30
    /// Or when it holds this share of all the call's talk.
    public static let substantialShare = 0.05

    /// Whether voice `key` is a real person in the call, not a stray scrap: at least 5 s of
    /// talk, and either 30 s or 5 % of everything said.
    public static func isSubstantial(_ key: String, in info: [String: VoiceInfo]) -> Bool {
        guard let talk = info[key]?.talk, talk >= reviewMinTalk else { return false }
        let total = info.values.reduce(0) { $0 + $1.talk }
        return talk >= substantialTalk || talk >= substantialShare * total
    }

    public static func name(_ input: NamingInput) -> NamingResult {
        var result = NamingResult(info: input.info)
        let keys = input.info.keys.sorted { (VoiceNames.ordinal($0) ?? .max, $0) < (VoiceNames.ordinal($1) ?? .max, $1) }

        let realVoices = keys.filter { isSubstantial($0, in: input.info) }.count
        var onlyOther: String?
        if realVoices < 2 {
            if input.samples.contains(where: \.ok) {
                let joined = CallAppVote.othersJoined(input.samples, myNames: input.myNames)
                if joined.count == 1 { onlyOther = joined[0] }
            } else {
                onlyOther = SpeakerNames.onlyOther(input.invitees, me: input.myNames, ownAddresses: input.ownAddresses)
            }
        }

        for key in keys {
            guard var info = input.info[key] else { continue }
            let mine = input.segments.filter { $0.key == key }
            // Two real voices: someone else is there, so the roster of a two-person call says nothing
            // about who is talking. Only real speaking marks count.
            let tally = CallAppVote.tally(mine, samples: input.samples, myNames: input.myNames, roster: realVoices < 2)
            let match = input.embeddings[key].map { input.book.match($0, model: input.model) } ?? VoiceMatch()

            if let name = CallAppVote.winner(tally) {
                info.naming = VoiceNaming(source: .callApp)
                result.names[key] = name
                // A scrap's voiceprint is too thin to learn from.
                if isSubstantial(key, in: input.info) { result.teach[key] = name }
            } else if let name = match.name {
                info.naming = VoiceNaming(source: .voice)
                result.names[key] = name
            } else if let name = onlyOther {
                info.naming = VoiceNaming(source: .onlyOther)
                result.names[key] = name
            } else {
                info.naming = VoiceNaming(suggestion: match.suggestion)
            }
            result.info[key] = info
        }
        return result
    }
}
