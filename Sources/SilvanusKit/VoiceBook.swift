import Foundation

/// One saved voiceprint: an embedding from one meeting. Never audio.
public struct VoicePrint: Codable, Equatable, Sendable {
    public var meetingID: String
    public var embedding: [Float]
    public var model: String
    public var date: Date

    public init(meetingID: String, embedding: [Float], model: String, date: Date) {
        self.meetingID = meetingID
        self.embedding = embedding
        self.model = model
        self.date = date
    }
}

/// A person Silvanus can recognize, with up to `VoiceBook.maxPrints` voiceprints.
public struct SavedVoice: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var prints: [VoicePrint]
    public var meetings: Int { Set(prints.map(\.meetingID)).count }

    public init(id: String = UUID().uuidString, name: String, prints: [VoicePrint] = []) {
        self.id = id
        self.name = name
        self.prints = prints
    }
}

/// What a voice matched: a name when sure, a suggestion when close.
public struct VoiceMatch: Equatable, Sendable {
    public var name: String?
    public var suggestion: String?

    public init(name: String? = nil, suggestion: String? = nil) {
        self.name = name
        self.suggestion = suggestion
    }
}

/// When a new voice is a saved one, as cosine distance (docs/FIXLOG.md, 2026-11-19). The
/// threshold sits between how far one person drifts across meetings and how close two
/// different people come. On spoken test voices the same voice measured about 0.02 apart
/// across meetings and different voices 0.54 or more; on recorded calls one person measured
/// about 0.16 across calls and different people 0.55 or more. A saved voice names a new one
/// within `threshold` and by `margin` over the runner-up; up to `threshold + margin` it's
/// only a suggestion.
public enum VoiceSimilarity {
    public static let threshold: Float = 0.3
    public static let margin: Float = 0.1

    /// 1 minus cosine similarity. Empty, zero, or mismatched vectors are distance 1.
    public static func cosineDistance(_ a: [Float], _ b: [Float]) -> Float {
        guard !a.isEmpty, a.count == b.count else { return 1 }
        var dot: Float = 0, na: Float = 0, nb: Float = 0
        for i in a.indices {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        guard na > 0, nb > 0 else { return 1 }
        return 1 - dot / (na.squareRoot() * nb.squareRoot())
    }
}

/// Everyone Silvanus has been taught, library-wide (`voices.json`).
public struct VoiceBook: Codable, Equatable, Sendable {
    public var voices: [SavedVoice]
    public static let file = "voices.json"
    public static let maxPrints = 10

    public init(voices: [SavedVoice] = []) { self.voices = voices }

    public mutating func teach(name: String, embedding: [Float], meetingID: String, model: String, date: Date) {
        let print = VoicePrint(meetingID: meetingID, embedding: embedding, model: model, date: date)
        let i: Int
        if let found = voices.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            i = found
        } else {
            voices.append(SavedVoice(name: name))
            i = voices.count - 1
        }
        voices[i].prints.removeAll { $0.meetingID == meetingID }
        voices[i].prints.append(print)
        if voices[i].prints.count > Self.maxPrints {
            voices[i].prints = Array(voices[i].prints.sorted { $0.date < $1.date }.suffix(Self.maxPrints))
        }
    }

    public mutating func forget(meetingID: String, name: String) {
        guard let i = voices.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        voices[i].prints.removeAll { $0.meetingID == meetingID }
    }

    public mutating func delete(id: String) { voices.removeAll { $0.id == id } }
    public mutating func deleteAll() { voices = [] }

    public func match(_ embedding: [Float], model: String) -> VoiceMatch {
        let ranked: [(name: String, distance: Float)] = voices.compactMap { voice in
            let ds = voice.prints.filter { $0.model == model }
                .map { VoiceSimilarity.cosineDistance(embedding, $0.embedding) }
            guard let best = ds.min() else { return nil }
            return (voice.name, best)
        }.sorted { $0.distance < $1.distance }
        guard let best = ranked.first else { return VoiceMatch() }
        let clear = ranked.count < 2 || ranked[1].distance - best.distance >= VoiceSimilarity.margin
        if best.distance <= VoiceSimilarity.threshold, clear {
            return VoiceMatch(name: best.name)
        }
        if best.distance <= VoiceSimilarity.threshold + VoiceSimilarity.margin {
            return VoiceMatch(suggestion: best.name)
        }
        return VoiceMatch()
    }

    /// People with prints from a model other than `model`.
    public func stale(model: String) -> [SavedVoice] {
        voices.filter { $0.prints.contains { $0.model != model } }
    }

    public static func encoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    public static func decoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}

/// One voice found in a meeting (stored in `<meeting>/voices.json`).
public struct MeetingVoice: Codable, Equatable, Sendable {
    public var embedding: [Float]
    public var segments: [[TimeInterval]]

    public init(embedding: [Float], segments: [[TimeInterval]]) {
        self.embedding = embedding
        self.segments = segments
    }
}

public struct MeetingVoices: Codable, Equatable, Sendable {
    public var model: String
    public var voices: [String: MeetingVoice]

    public init(model: String, voices: [String: MeetingVoice]) {
        self.model = model
        self.voices = voices
    }
}
