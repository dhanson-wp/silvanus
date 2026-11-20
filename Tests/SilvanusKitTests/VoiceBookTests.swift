import Foundation
import Testing
@testable import SilvanusKit

@Suite("Saved voices") struct VoiceBookTests {
    /// A unit vector whose cosine distance from [1, 0] is `d`.
    func at(_ d: Float) -> [Float] {
        let c = 1 - d
        return [c, (1 - c * c).squareRoot()]
    }

    let query: [Float] = [1, 0]

    func book(_ prints: [(String, Float)], model: String = "m") -> VoiceBook {
        var b = VoiceBook(voices: [])
        for (i, (name, d)) in prints.enumerated() {
            b.teach(name: name, embedding: at(d), meetingID: "meet-\(i)", model: model, date: Date(timeIntervalSince1970: Double(i)))
        }
        return b
    }

    @Test("Teaching one person 12 times keeps the 10 newest prints")
    func teachKeepsNewestTen() {
        var b = VoiceBook(voices: [])
        for i in 0..<12 {
            b.teach(name: "Sam Rivera", embedding: [1, 0], meetingID: "m\(i)", model: "m", date: Date(timeIntervalSince1970: Double(i)))
        }
        #expect(b.voices.count == 1)
        let dates = b.voices[0].prints.map(\.date.timeIntervalSince1970).sorted()
        #expect(dates == (2..<12).map(Double.init))
    }

    @Test("Teaching from the same meeting twice leaves one print; names match ignoring case")
    func teachSameMeetingReplaces() {
        var b = VoiceBook(voices: [])
        b.teach(name: "Sam Rivera", embedding: [1, 0], meetingID: "a", model: "m", date: Date(timeIntervalSince1970: 1))
        b.teach(name: "sam rivera", embedding: [0, 1], meetingID: "a", model: "m", date: Date(timeIntervalSince1970: 2))
        #expect(b.voices.count == 1)
        #expect(b.voices[0].name == "Sam Rivera")
        #expect(b.voices[0].prints.count == 1)
        #expect(b.voices[0].prints[0].embedding == [0, 1])
        #expect(b.voices[0].meetings == 1)
    }

    // Distances relative to the tuned numbers (docs/FIXLOG.md), so retuning keeps these meaningful.
    let t = VoiceSimilarity.threshold, margin = VoiceSimilarity.margin

    @Test("A clear match gives a name")
    func clearMatchNames() {
        let b = book([("Sam Rivera", t / 2), ("Priya Shah", t + 2 * margin)])
        #expect(b.match(query, model: "m") == VoiceMatch(name: "Sam Rivera", suggestion: nil))
    }

    @Test("Two close people give only a suggestion")
    func ambiguousMatchIsOnlyASuggestion() {
        let b = book([("Sam Rivera", t / 2), ("Priya Shah", t / 2 + margin / 2)])
        let m = b.match(query, model: "m")
        #expect(m.name == nil)
        #expect(m.suggestion == "Sam Rivera")
    }

    @Test("A far voice gives nothing; a middling one gives a suggestion")
    func suggestionRange() {
        #expect(book([("Sam Rivera", t + margin * 1.5)]).match(query, model: "m") == VoiceMatch(name: nil, suggestion: nil))
        #expect(book([("Sam Rivera", t + margin / 2)]).match(query, model: "m") == VoiceMatch(name: nil, suggestion: "Sam Rivera"))
    }

    @Test("Tuned on measured voices: the same person across meetings names, different people don't even suggest")
    func tunedOnMeasuredVoices() {
        // Spoken test voices: the same voice 0.018 apart across meetings, different voices
        // 0.543 or more. Recorded calls: one person 0.157 apart across calls, different people 0.548 or more.
        let same: [Float] = [0.018, 0.157], different: [Float] = [0.543, 0.548]
        for d in same {
            #expect(book([("Sam Rivera", d)]).match(query, model: "m") == VoiceMatch(name: "Sam Rivera", suggestion: nil))
        }
        for d in different {
            #expect(book([("Sam Rivera", d)]).match(query, model: "m") == VoiceMatch(name: nil, suggestion: nil))
        }
        // The rule: the same person under the threshold, different people beyond it and the margin.
        #expect(same.allSatisfy { $0 < t } && different.allSatisfy { $0 > t + margin })
    }

    @Test("A print from another model never matches")
    func otherModelNeverMatches() {
        let b = book([("Sam Rivera", 0)], model: "old")
        #expect(b.match(query, model: "new") == VoiceMatch(name: nil, suggestion: nil))
        #expect(b.stale(model: "new").map(\.name) == ["Sam Rivera"])
        #expect(b.stale(model: "old").isEmpty)
    }

    @Test("Empty or mismatched vectors are never close")
    func distanceEdges() {
        #expect(VoiceSimilarity.cosineDistance([], []) == 1)
        #expect(VoiceSimilarity.cosineDistance([1, 0], [1, 0, 0]) == 1)
        #expect(VoiceSimilarity.cosineDistance([0, 0], [1, 0]) == 1)
        #expect(abs(VoiceSimilarity.cosineDistance([1, 0], [1, 0])) < 0.0001)
    }

    @Test("Forget removes one meeting's print")
    func forgetRemovesPrint() {
        var b = book([("Sam Rivera", 0.2)])
        b.forget(meetingID: "meet-0", name: "sam rivera")
        #expect(b.voices.first?.prints.isEmpty ?? true)
    }

    @Test("Deleting a person removes their embeddings from the file")
    func deleteRemovesEmbeddings() throws {
        var b = book([("Sam Rivera", 0.2), ("Priya Shah", 0.6)])
        b.delete(id: b.voices[0].id)
        let text = String(decoding: try VoiceBook.encoder().encode(b), as: UTF8.self)
        #expect(!text.contains("Sam Rivera"))
        #expect(text.contains("Priya Shah"))
        b.deleteAll()
        #expect(b.voices.isEmpty)
    }

    @Test("The book survives a round trip")
    func bookRoundTrips() throws {
        let b = book([("Sam Rivera", 0.2), ("Priya Shah", 0.6)])
        let data = try VoiceBook.encoder().encode(b)
        #expect(try VoiceBook.decoder().decode(VoiceBook.self, from: data) == b)
        let mv = MeetingVoices(model: "m", voices: ["s1": MeetingVoice(embedding: [1, 0], segments: [[0, 2.5]])])
        #expect(try VoiceBook.decoder().decode(MeetingVoices.self, from: VoiceBook.encoder().encode(mv)) == mv)
    }
}
