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

// MARK: Splitting the call side by voice

private func words(_ spans: [(TimeInterval, TimeInterval)], confidence: Float = 1) -> [Word] {
    spans.enumerated().map { Word(text: "w\($0.offset)", start: $0.element.0, end: $0.element.1, confidence: confidence) }
}

@Test("Voices are numbered in order of first speech")
func keysInOrderOfFirstSpeech() {
    let keys = VoiceSplit.keys(from: [(id: "7", start: 5), (id: "2", start: 1), (id: "7", start: 9)])
    #expect(keys == ["2": "s1", "7": "s2"])
}

@Test("A word takes the voice that overlaps it most")
func wordsTakeOverlappingVoice() {
    let segs = [VoiceSegment(key: "s1", start: 0, end: 3), VoiceSegment(key: "s2", start: 4, end: 8)]
    #expect(VoiceSplit.assign(words([(0, 0.3), (5, 5.3)]), to: segs) == ["s1", "s2"])
}

@Test("A word in a gap between voices takes its nearest neighbor's voice")
func uncoveredWordTakesNeighbor() {
    let segs = [VoiceSegment(key: "s1", start: 0, end: 2), VoiceSegment(key: "s1", start: 2.2, end: 4)]
    let w = words([(0.5, 0.8), (2.0, 2.2), (3, 3.3)])
    #expect(VoiceSplit.assign(w, to: segs) == ["s1", "s1", "s1"])
    #expect(VoiceSplit.assign(words([(9, 9.3)]), to: segs) == [nil])
}

@Test("A call line splits where the voice changes; mic lines stay")
func linesSplitWhereVoiceChanges() {
    let callWords = words([(0, 0.3), (1, 1.3), (5, 5.3), (6, 6.3)])
    let me = line(.me, "Hello there", at: 3)
    let t = Transcript(lines: [me, TranscriptLine(side: .them, words: callWords)], engine: "test")
    let segs = [VoiceSegment(key: "s1", start: 0, end: 2), VoiceSegment(key: "s2", start: 4, end: 8)]
    let out = TranscriptBuilder.withVoices(t, segments: segs)
    #expect(out.lines.map(\.side) == [.them, .me, .them])
    #expect(out.lines.map(\.speaker) == ["s1", nil, "s2"])
    #expect(out.lines[0].words.count == 2 && out.lines[2].words.count == 2)
    #expect(out.lines[1] == me)
    #expect(Set(out.voices.keys) == ["s1", "s2"])
}

@Test("A short voice that only ever sits beside one other voice merges into it")
func shortFragmentMerges() {
    let near1 = [VoiceSegment(key: "s1", start: 0, end: 10), VoiceSegment(key: "s3", start: 10.5, end: 11.5),
                 VoiceSegment(key: "s1", start: 12, end: 20), VoiceSegment(key: "s3", start: 20.5, end: 21.5)]
    #expect(Set(VoiceSplit.mergeFragments(near1).map(\.key)) == ["s1"])
    let both = [VoiceSegment(key: "s1", start: 0, end: 10), VoiceSegment(key: "s3", start: 10.5, end: 11.5),
                VoiceSegment(key: "s2", start: 12, end: 20)]
    #expect(Set(VoiceSplit.mergeFragments(both).map(\.key)) == ["s1", "s2", "s3"])
}

@Test("A voice's sample is a 5 to 8 second stretch inside one segment")
func sampleWindowIsFiveToEightSeconds() {
    let segs = [VoiceSegment(key: "s1", start: 0, end: 3), VoiceSegment(key: "s1", start: 10, end: 30)]
    let w = (0..<40).map { Word(text: "w", start: 10 + Double($0) * 0.5, end: 10 + Double($0) * 0.5 + 0.3) }
    let info = VoiceSplit.info(segs, words: w, keys: Array(repeating: "s1", count: w.count))
    let s = info["s1"]!.sample
    #expect(info["s1"]!.talk == 23)
    #expect(s[0] >= 10 && s[1] <= 30)
    #expect((5...8).contains(s[1] - s[0]))
    let short = VoiceSplit.info([VoiceSegment(key: "s2", start: 1, end: 4), VoiceSegment(key: "s2", start: 6, end: 7)], words: [], keys: [])
    #expect(short["s2"]!.sample == [1, 4])
}

@Test("With no voices the transcript is unchanged")
func noVoicesKeepsOldBehavior() {
    let t = Transcript(lines: [line(.me, "Hi", at: 0), line(.them, "Hello there", at: 1)], engine: "test")
    #expect(TranscriptBuilder.withVoices(t, segments: []) == t)
}

@Test("Two short voices that only border each other both stay")
func mutualShortFragmentsStay() {
    let segs = [VoiceSegment(key: "s3", start: 0, end: 2), VoiceSegment(key: "s4", start: 2.5, end: 4.5)]
    #expect(VoiceSplit.mergeFragments(segs) == segs)
}

@Test("A chain of short voices never merges into a voice that was itself merged away")
func chainDoesNotLeaveStrayKey() {
    let segs = [VoiceSegment(key: "C", start: 0, end: 20), VoiceSegment(key: "B", start: 20.5, end: 21.5),
                VoiceSegment(key: "A", start: 22, end: 23), VoiceSegment(key: "C", start: 30, end: 40),
                VoiceSegment(key: "B", start: 40.5, end: 41.5)]
    let out = VoiceSplit.mergeFragments(segs)
    let keys = Set(out.map(\.key))
    #expect(!keys.contains("B"))
    #expect(keys.contains("C"))
    // A did not follow B: B no longer exists, so nothing may point at it.
    #expect(out.first { $0.start == 22 }?.key == "A")
}

@Test("The call side's named voices come once each, in order of first speech, and unnamed ones are flagged")
func callSideNames() {
    func line(_ side: Side, _ start: TimeInterval, _ speaker: String?) -> TranscriptLine {
        TranscriptLine(side: side, words: [Word(text: "Hi.", start: start, end: start + 0.5)], speaker: speaker)
    }
    let t = Transcript(lines: [line(.them, 0, "s2"), line(.me, 1, nil), line(.them, 2, "s1"), line(.them, 3, "s3"),
                               line(.them, 4, "s2")], engine: "test")
    let named = VoiceNames.callSide(t, speakers: ["me": "Jordan Lee", "s1": "Sam Rivera", "s2": "Priya Shah", "s3": "sam rivera"])
    #expect(named.named == ["Priya Shah", "Sam Rivera"])
    #expect(!named.unnamed)
    let some = VoiceNames.callSide(t, speakers: ["s1": "Sam Rivera", "s2": " "])
    #expect(some.named == ["Sam Rivera"])
    #expect(some.unnamed)
    let none = VoiceNames.callSide(Transcript(lines: [line(.them, 0, nil)], engine: "test"), speakers: [:])
    #expect(none.named.isEmpty && !none.unnamed)
}

@Test("A user's name follows its voice to the new key that covers more than half of it")
func carryFollowsVoice() {
    let old: [String: [[TimeInterval]]] = ["s1": [[0, 20]], "s2": [[25, 45]]]
    // Split again, the keys swapped: Sam's voice (0–20) is now s2.
    let swapped: [String: [[TimeInterval]]] = ["s1": [[25, 45]], "s2": [[0, 12], [14, 20]]]
    let moved = VoiceSplit.carry(["s1": "Jordan Lee"], old: old, new: swapped)
    #expect(moved.names == ["s2": "Jordan Lee"])
    #expect(moved.suggestions.isEmpty)
    #expect(VoiceSplit.follow([[0, 20]], into: swapped)?.key == "s2")
    #expect(VoiceSplit.follow([[0, 20]], into: swapped)?.share == 0.9)
}

@Test("A user's name with no voice covering more than half of it is only a suggestion, and with no overlap it's dropped")
func carryWithoutClearVoice() {
    let old: [String: [[TimeInterval]]] = ["s1": [[0, 20]], "s2": [[25, 45]]]
    // Sam's 20 s split in two halves: neither covers more than half.
    let halves: [String: [[TimeInterval]]] = ["s1": [[0, 10]], "s2": [[10, 20]], "s3": [[50, 60]]]
    let out = VoiceSplit.carry(["s1": "Jordan Lee", "s2": "Priya Shah"], old: old, new: halves)
    #expect(out.names.isEmpty)
    #expect(out.suggestions == ["s1": "Jordan Lee"])
    #expect(VoiceSplit.follow([[25, 45]], into: halves) == nil)
    #expect(VoiceSplit.overlap([[0, 10], [20, 30]], [[5, 25]]) == 10)
}
