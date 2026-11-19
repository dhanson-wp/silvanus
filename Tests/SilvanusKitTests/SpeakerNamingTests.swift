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

    @Test("The one other person who joined names the one voice")
    func onlyOtherFromJoined() {
        let samples = [CallAppSample(t: 0, participants: ["Alex Kim", "Jordan Lee"], me: "Alex Kim")]
        let r = SpeakerNaming.name(input(samples: samples))
        #expect(r.names["s1"] == "Jordan Lee")
        #expect(r.info["s1"]?.naming.source == .onlyOther)
        #expect(r.teach.isEmpty)
    }

    @Test("Two voices with real talk never take the one other person")
    func onlyOtherNeedsOneVoice() {
        let samples = [CallAppSample(t: 0, participants: ["Alex Kim", "Jordan Lee"], me: "Alex Kim")]
        let r = SpeakerNaming.name(input(keys: ["s1", "s2"], talk: 30, samples: samples))
        #expect(r.names.isEmpty)
        #expect(r.info["s1"]?.naming.source == nil)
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
        let r = SpeakerNaming.name(input(book: book([("Sam Rivera", 0.7)])))
        #expect(r.names.isEmpty)
        #expect(r.info["s1"]?.naming.suggestion == "Sam Rivera")
        #expect(r.info["s1"]?.naming.source == nil)
    }
}
