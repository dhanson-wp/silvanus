import Foundation
import Testing
@testable import SilvanusKit

private func line(_ side: Side, _ text: String, at start: TimeInterval, speaker: String? = nil) -> TranscriptLine {
    let words = text.split(separator: " ").enumerated().map { i, w in
        Word(text: String(w), start: start + Double(i) * 0.4, end: start + Double(i) * 0.4 + 0.3)
    }
    return TranscriptLine(side: side, words: words, speaker: speaker)
}

@Test("An old transcript with no voices still decodes and reads the same")
func decodesOldTranscript() throws {
    let json = """
    {"lines":[
      {"side":"me","words":[{"text":"Hello","start":0,"end":0.5,"confidence":1}]},
      {"side":"them","words":[{"text":"Hi","start":1,"end":1.5,"confidence":1}]}
    ],"removedEcho":[],"engine":"test","processedAt":0}
    """
    let t = try JSONDecoder().decode(Transcript.self, from: Data(json.utf8))
    #expect(t.lines.allSatisfy { $0.speaker == nil })
    #expect(t.voices.isEmpty)
    #expect(t.voiceError == nil)
    #expect(t.markdown(me: "Alex Kim", them: "Sam Rivera") == "[00:00] **Alex Kim:** Hello\n\n[00:01] **Sam Rivera:** Hi")
}

@Test("Voices and each line's voice survive a round trip")
func roundTripsVoices() throws {
    var t = Transcript(lines: [line(.them, "Hello there", at: 0, speaker: "s1")], engine: "test",
                       processedAt: Date(timeIntervalSince1970: 0))
    t.voices["s1"] = VoiceInfo(talk: 42, sample: [10, 16], naming: VoiceNaming(source: .callApp, suggestion: nil))
    let back = try JSONDecoder().decode(Transcript.self, from: JSONEncoder().encode(t))
    #expect(back == t)
    #expect(back.lines[0].speaker == "s1")
}

@Test("A voice is labeled with its name, else Speaker N, else the call side's name")
func labelsVoices() {
    let speakers = ["s1": "Sam Rivera"]
    func label(_ l: TranscriptLine) -> String {
        VoiceNames.label(for: l, speakers: speakers, me: "Alex Kim", them: "Them")
    }
    #expect(label(line(.me, "Hi", at: 0)) == "Alex Kim")
    #expect(label(line(.them, "Hi", at: 0, speaker: "s1")) == "Sam Rivera")
    #expect(label(line(.them, "Hi", at: 0, speaker: "s2")) == "Speaker 2")
    #expect(label(line(.them, "Hi", at: 0)) == "Them")
    #expect(VoiceNames.ordinal("s3") == 3)
    #expect(VoiceNames.ordinal("x") == nil)

    let t = Transcript(lines: [line(.them, "Hello there", at: 0, speaker: "s1"),
                               line(.them, "Over here", at: 2, speaker: "s2")], engine: "test")
    #expect(t.markdown(me: "Alex Kim", speakers: speakers)
        == "[00:00] **Sam Rivera:** Hello there\n\n[00:02] **Speaker 2:** Over here")
}

@Test("Two voices on the call side never share a block")
func blocksSplitOnVoiceChange() {
    let t = Transcript(lines: [line(.them, "Hello there", at: 0, speaker: "s1"),
                               line(.them, "Over here", at: 2, speaker: "s2")], engine: "test")
    let blocks = TranscriptLayout.blocks(t, me: "Alex Kim", speakers: ["s1": "Sam Rivera"])
    #expect(blocks.map(\.speaker) == ["Sam Rivera", "Speaker 2"])
    #expect(blocks.map(\.text) == ["Hello there", "Over here"])
}

@Test("A short reply from another voice waits out a paragraph only if the same voice resumes")
func interjectionComparesVoice() {
    let t = Transcript(lines: [line(.them, "So we plan to", at: 0, speaker: "s1"),
                               line(.them, "Yeah", at: 1, speaker: "s2"),
                               line(.them, "ship on Friday.", at: 2, speaker: "s1")], engine: "test")
    let blocks = TranscriptLayout.blocks(t, me: "Alex Kim")
    #expect(blocks.map(\.text) == ["So we plan to ship on Friday.", "Yeah"])
    #expect(blocks.map(\.speaker) == ["Speaker 1", "Speaker 2"])
}
