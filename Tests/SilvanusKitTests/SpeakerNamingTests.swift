import Foundation
import Testing
@testable import SilvanusKit

@Suite("Naming each voice") struct SpeakerNamingTests {
    func at(_ d: Float) -> [Float] {
        let c = 1 - d
        return [c, (1 - c * c).squareRoot()]
    }

    func book(_ prints: [(String, Float)]) -> VoiceBook {
        var b = VoiceBook(voices: [])
        for (i, (name, d)) in prints.enumerated() {
            b.teach(name: name, embedding: at(d), meetingID: "m\(i)", model: "m", date: Date(timeIntervalSince1970: Double(i)))
        }
        return b
    }

    func input(keys: [String] = ["s1"], talk: TimeInterval = 30, samples: [CallAppSample] = [],
               book: VoiceBook = VoiceBook(), invitees: [String] = [], myNames: [String] = ["Alex Kim"]) -> NamingInput {
        var segments: [VoiceSegment] = []
        var info: [String: VoiceInfo] = [:]
        var embeddings: [String: [Float]] = [:]
        for (i, k) in keys.enumerated() {
            let start = Double(i) * 100
            segments.append(VoiceSegment(key: k, start: start, end: start + talk))
            info[k] = VoiceInfo(talk: talk, sample: [start, start + 8])
            embeddings[k] = [1, 0]
        }
        return NamingInput(segments: segments, info: info, embeddings: embeddings, model: "m", samples: samples,
                           book: book, invitees: invitees, myNames: myNames, ownAddresses: [])
    }

    /// One reading a second, from `from` to `to`, showing `name` as the one other speaker.
    func marks(_ name: String, from: Int, to: Int, participants: [String] = []) -> [CallAppSample] {
        (from..<to).map { CallAppSample(t: Double($0), speaking: [name], participants: participants) }
    }

    @Test("The call app's vote beats a saved voice, and is taught")
    func callAppBeatsSavedVoice() {
        let r = SpeakerNaming.name(input(samples: marks("Sam Rivera", from: 0, to: 20), book: book([("Priya Shah", 0.1)])))
        #expect(r.names["s1"] == "Sam Rivera")
        #expect(r.info["s1"]?.naming.source == .callApp)
        #expect(r.teach["s1"] == "Sam Rivera")
    }

    @Test("A saved voice names a voice when the app showed nothing")
    func savedVoiceWhenNoMarks() {
        let r = SpeakerNaming.name(input(book: book([("Priya Shah", 0.1)])))
        #expect(r.names["s1"] == "Priya Shah")
        #expect(r.info["s1"]?.naming.source == .voice)
        #expect(r.teach.isEmpty)
    }

    /// Voices with their own talk times, one other participant who joined.
    func talks(_ talks: [String: TimeInterval]) -> NamingInput {
        var base = input(keys: [], samples: [CallAppSample(t: 0, participants: ["Alex Kim", "Jordan Lee"], me: "Alex Kim")])
        for (i, (k, t)) in talks.sorted(by: { $0.key < $1.key }).enumerated() {
            let start = Double(i) * 1000
            base.segments.append(VoiceSegment(key: k, start: start, end: start + t))
            base.info[k] = VoiceInfo(talk: t, sample: [start, start + 8])
            base.embeddings[k] = [1, 0]
        }
        return base
    }

    @Test("Stray scraps don't stop the one other person naming every voice")
    func scrapsDontBlockOnlyOther() {
        let r = SpeakerNaming.name(talks(["s1": 398, "s2": 8, "s3": 12.5]))
        #expect(r.names == ["s1": "Jordan Lee", "s2": "Jordan Lee", "s3": "Jordan Lee"])
        #expect(r.info.values.allSatisfy { $0.naming.source == .onlyOther })
    }

    @Test("A real second voice blocks the one other person")
    func realSecondVoiceBlocksOnlyOther() {
        let r = SpeakerNaming.name(talks(["s1": 398, "s2": 40]))
        #expect(r.names.isEmpty)
        #expect(r.info.values.allSatisfy { $0.naming.source != .onlyOther })
    }

    @Test("A voice is substantial at 30 s, or at 5 % of the talk, and never under 5 s")
    func smallShareStillCountsWhenLong() {
        let long = talks(["s1": 3347 - 86, "s2": 86]).info
        #expect(SpeakerNaming.isSubstantial("s2", in: long))
        let short = talks(["s1": 1790 - 29, "s2": 29]).info
        #expect(!SpeakerNaming.isSubstantial("s2", in: short))
        let share = talks(["s1": 80, "s2": 20]).info
        #expect(SpeakerNaming.isSubstantial("s2", in: share))
        let tiny = talks(["s1": 10, "s2": 4]).info
        #expect(!SpeakerNaming.isSubstantial("s2", in: tiny))
        #expect(!SpeakerNaming.isSubstantial("s9", in: tiny))
    }

    @Test("The one other person who joined names the one voice")
    func onlyOtherFromJoined() {
        let samples = [CallAppSample(t: 0, participants: ["Alex Kim", "Jordan Lee"], me: "Alex Kim")]
        let r = SpeakerNaming.name(input(samples: samples))
        #expect(r.names["s1"] == "Jordan Lee")
        #expect(r.info["s1"]?.naming.source == .onlyOther)
        #expect(r.teach.isEmpty)
    }

    @Test("Two substantial voices never take the one other person")
    func onlyOtherNeedsOneVoice() {
        let samples = [CallAppSample(t: 0, participants: ["Alex Kim", "Jordan Lee"], me: "Alex Kim")]
        let r = SpeakerNaming.name(input(keys: ["s1", "s2"], talk: 30, samples: samples))
        #expect(r.names.isEmpty)
        #expect(r.info["s1"]?.naming.source == nil)
    }

    /// One reading a second, from `from` to `to`, of a two-person roster (the user and Sam) with `speaking` marked.
    func roster(from: Int, to: Int, speaking: [String] = []) -> [CallAppSample] {
        (from..<to).map {
            CallAppSample(t: Double($0), speaking: speaking, participants: ["Alex Kim", "Sam Rivera"], me: "Alex Kim")
        }
    }

    @Test("A two-person roster with no speaking marks names neither of two real voices")
    func rosterAloneNamesNoneOfTwoVoices() {
        let r = SpeakerNaming.name(input(keys: ["s1", "s2"], talk: 30, samples: roster(from: 0, to: 140)))
        #expect(r.names.isEmpty)
        #expect(r.info.values.allSatisfy { $0.naming.source != .callApp })
        #expect(r.teach.isEmpty)
    }

    @Test("With two real voices only real speaking marks name one, and only it is taught")
    func rosterMarksNameOnlyTheMarkedVoice() {
        let samples = roster(from: 0, to: 30, speaking: ["Sam Rivera"]) + roster(from: 100, to: 130)
        let r = SpeakerNaming.name(input(keys: ["s1", "s2"], talk: 30, samples: samples))
        #expect(r.names == ["s1": "Sam Rivera"])
        #expect(r.info["s1"]?.naming.source == .callApp)
        #expect(r.info["s2"]?.naming.source == nil)
        #expect(r.teach == ["s1": "Sam Rivera"])
    }

    @Test("A voice too small to be substantial is never taught")
    func scrapIsNeverTaught() {
        var base = talks(["s1": 398, "s2": 9])
        base.samples = marks("Priya Shah", from: 1000, to: 1009)
        let r = SpeakerNaming.name(base)
        #expect(r.names["s2"] == "Priya Shah")
        #expect(r.teach["s2"] == nil)
    }

    @Test("Without readings the one other invitee names the voice")
    func onlyOtherFallsBackToInvite() {
        let r = SpeakerNaming.name(input(invitees: ["Alex Kim", "Sam Rivera"]))
        #expect(r.names["s1"] == "Sam Rivera")
        #expect(r.info["s1"]?.naming.source == .onlyOther)
    }

    @Test("Two voices the app called Sam are both Sam")
    func sameNameTwice() {
        var samples = marks("Sam Rivera", from: 0, to: 20)
        samples += marks("Sam Rivera", from: 100, to: 120)
        let r = SpeakerNaming.name(input(keys: ["s1", "s2"], samples: samples))
        #expect(r.names["s1"] == "Sam Rivera")
        #expect(r.names["s2"] == "Sam Rivera")
    }

    @Test("An unclear match leaves the voice unnamed with a suggestion")
    func unnamedKeepsSuggestion() {
        let r = SpeakerNaming.name(input(book: book([("Sam Rivera", VoiceSimilarity.threshold + VoiceSimilarity.margin / 2)])))
        #expect(r.names.isEmpty)
        #expect(r.info["s1"]?.naming.suggestion == "Sam Rivera")
        #expect(r.info["s1"]?.naming.source == nil)
    }
}
