import Foundation
import Testing
@testable import SilvanusKit

private func line(_ side: Side, _ text: String, at start: TimeInterval, confidence: Float = 1) -> TranscriptLine {
    let words = text.split(separator: " ").enumerated().map { i, w in
        Word(text: String(w), start: start + Double(i) * 0.4, end: start + Double(i) * 0.4 + 0.3, confidence: confidence)
    }
    return TranscriptLine(side: side, words: words)
}

private let kickoff = Transcript(lines: [
    line(.me, "Thanks for joining.", at: 0),
    line(.me, "Let's start with scope.", at: 3),
    line(.them, "Sounds good.", at: 6),
    line(.them, "We have two questions.", at: 9),
    line(.me, "Go ahead.", at: 14),
], engine: "test", processedAt: Date(timeIntervalSince1970: 0))

@Test("Consecutive lines from one side share one speaker label")
func blocksMergeSameSide() {
    let blocks = TranscriptLayout.blocks(kickoff, me: "Sam Rivera")
    #expect(blocks.map(\.speaker) == ["Sam Rivera", "Them", "Sam Rivera"])
    #expect(blocks.map(\.side) == [.me, .them, .me])
    #expect(blocks[0].text == "Thanks for joining. Let's start with scope.")
    #expect(blocks[1].text == "Sounds good. We have two questions.")
    #expect(blocks.map(\.start) == [0, 6, 14])
}

@Test("Each block knows where its words start in the whole transcript")
func blocksCountWords() {
    let blocks = TranscriptLayout.blocks(kickoff, me: "Sam Rivera")
    #expect(blocks.map(\.firstWord) == [0, 7, 13])
    #expect(blocks.map(\.id) == [0, 1, 2])
    let all = TranscriptLayout.words(blocks)
    #expect(all.count == 15)
    #expect(all[7].text == "Sounds")
}

@Test("A named call speaker replaces Them")
func blocksUseSpeakerName() {
    let blocks = TranscriptLayout.blocks(kickoff, me: "Me", them: "Priya Natarajan")
    #expect(blocks.map(\.speaker) == ["Me", "Priya Natarajan", "Me"])
}

@Test("An empty transcript, or lines with no words, has no blocks")
func blocksEmpty() {
    let empty = Transcript(lines: [], engine: "test")
    #expect(TranscriptLayout.blocks(empty, me: "Me").isEmpty)
    let blank = Transcript(lines: [TranscriptLine(side: .me, words: [])], engine: "test")
    #expect(TranscriptLayout.blocks(blank, me: "Me").isEmpty)
}

@Test("Words under 0.6 confidence are low", arguments: [(Float(0.59), true), (0.6, false), (1, false), (0, true)])
func lowConfidence(_ confidence: Float, low: Bool) {
    #expect(TranscriptLayout.isLowConfidence(Word(text: "x", start: 0, end: 1, confidence: confidence)) == low)
}

@Test("The length is the last word's end")
func duration() {
    #expect(abs(TranscriptLayout.duration(kickoff) - 14.7) < 0.000_1)
    #expect(TranscriptLayout.duration(Transcript(lines: [], engine: "test")) == 0)
}

@Test("A 20,000-word transcript lays out quickly")
func blocksAreFast() {
    var lines: [TranscriptLine] = []
    for i in 0..<1_000 {
        lines.append(line(i % 3 == 2 ? .me : .them, Array(repeating: "word", count: 20).joined(separator: " "), at: Double(i) * 9))
    }
    let t = Transcript(lines: lines, engine: "test")
    let clock = ContinuousClock()
    let elapsed = clock.measure { _ = TranscriptLayout.blocks(t, me: "Me") }
    #expect(TranscriptLayout.words(TranscriptLayout.blocks(t, me: "Me")).count == 20_000)
    #expect(elapsed < .milliseconds(100))
}

@Test("A time picks the word being said then, or the last one before it")
func wordAtTime() {
    let words = TranscriptLayout.words(TranscriptLayout.blocks(kickoff, me: "Me"))
    #expect(TranscriptLayout.wordIndex(at: 0, in: words) == 0)
    #expect(TranscriptLayout.wordIndex(at: 0.5, in: words) == 1)
    #expect(TranscriptLayout.wordIndex(at: 6, in: words) == 7)
    #expect(TranscriptLayout.wordIndex(at: 5, in: words) == 6)
    #expect(TranscriptLayout.wordIndex(at: 999, in: words) == 14)
    #expect(TranscriptLayout.wordIndex(at: -1, in: words) == nil)
    #expect(TranscriptLayout.wordIndex(at: 1, in: []) == nil)
}

@Test("Speech levels: the share of each slice of time that has words in it")
func activityLevels() {
    // Words cover 0 to 1 and 3 to 4 of a 4-second transcript.
    let t = Transcript(lines: [
        TranscriptLine(side: .me, words: [Word(text: "a", start: 0, end: 1)]),
        TranscriptLine(side: .them, words: [Word(text: "b", start: 3, end: 4)]),
    ], engine: "test")
    #expect(TranscriptLayout.activity(t, slices: 4) == [1, 0, 0, 1])
    #expect(TranscriptLayout.activity(t, slices: 8) == [1, 1, 0, 0, 0, 0, 1, 1])
    #expect(TranscriptLayout.activity(t, slices: 2) == [0.5, 0.5])
    #expect(TranscriptLayout.activity(Transcript(lines: [], engine: "test"), slices: 3) == [0, 0, 0])
}

@Test("Speaker names: the meeting's own names win, then the defaults")
func speakerNames() {
    let start = Date(timeIntervalSince1970: 0)
    let unmapped = SpeakerNames.resolve(info: MeetingInfo(title: "Acme kickoff", start: start), defaultMe: "Me")
    #expect(unmapped.me == "Me" && unmapped.them == "Them")
    let mapped = SpeakerNames.resolve(info: MeetingInfo(title: "Acme kickoff", start: start,
                                                        speakers: ["me": "Sam Rivera", "them": "Priya Natarajan"]),
                                      defaultMe: "Me")
    #expect(mapped.me == "Sam Rivera" && mapped.them == "Priya Natarajan")
    let blank = SpeakerNames.resolve(info: MeetingInfo(title: "Acme kickoff", start: start, speakers: ["me": " ", "them": ""]),
                                     defaultMe: "Jordan Lee")
    #expect(blank.me == "Jordan Lee" && blank.them == "Them")
}

@Test("The call side is named only when exactly one other person is on the invite")
func speakerNamesFromAttendees() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    func them(_ attendees: [String], me: String = "Me", name: String = "", own: Set<String> = [],
              speakers: [String: String] = [:]) -> String {
        SpeakerNames.resolve(info: MeetingInfo(title: "Acme kickoff", start: start, attendees: attendees, speakers: speakers),
                             defaultMe: me, ownAddresses: own, myName: name).them
    }
    #expect(them(["Priya Natarajan"]) == "Priya Natarajan")
    #expect(them(["priya.natarajan@acme.test"]) == "Priya Natarajan")
    // Several people invited: the invite doesn't say who came or who spoke.
    #expect(them(["jordan_lee@acme.test", "priya@acme.test"]) == "Them")
    #expect(them(["Priya Natarajan", "Jordan Lee", "Ana Okafor", "Ben", "Cy"]) == "Them")
    // I'm left out: by my own address, by the name an own address spells, by the
    // transcript's name for me, or by my name from Settings.
    #expect(them(["sam.rivera@acme.test", "priya@acme.test"], own: ["Sam.Rivera@acme.test"]) == "Priya")
    #expect(them(["Sam Rivera", "priya@acme.test"], own: ["sam.rivera@acme.test"]) == "Priya")
    #expect(them(["sam.rivera@acme.test", "priya@acme.test"], me: "Sam Rivera") == "Priya")
    #expect(them(["Sam Rivera", "Priya"], name: "Sam Rivera") == "Priya")
    // Without knowing who I am, two names are two other people.
    #expect(them(["sam.rivera@acme.test", "priya@acme.test"]) == "Them")
    // The same person twice counts once.
    #expect(them(["Priya", "priya@acme.test"]) == "Priya")
    // Nobody else, or a name the meeting already has: those win.
    #expect(them([]) == "Them")
    #expect(them(["sam.rivera@acme.test"], me: "Sam Rivera") == "Them")
    #expect(them(["priya@acme.test", "jordan@acme.test"], speakers: ["them": "Acme team"]) == "Acme team")
}

@Test("A one-on-one never puts me on the call side")
func oneOnOneLeavesMeOut() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    // A calendar that gives addresses, mine first, as Google's do.
    let info = MeetingInfo(title: "Sam / Priya sync", start: start, attendees: ["sam.rivera@acme.test", "priya.natarajan@acme.test"])
    func them(own: Set<String> = [], name: String = "") -> String {
        SpeakerNames.resolve(info: info, defaultMe: "Me", ownAddresses: own, myName: name).them
    }
    // Known by my address, or by my name (Settings, or this Mac's account name): the other person.
    #expect(them(own: ["sam.rivera@acme.test"]) == "Priya Natarajan")
    #expect(them(name: "Sam Rivera") == "Priya Natarajan")
    // Not known at all: Them, never "Sam Rivera and Priya Natarajan".
    #expect(them() == "Them")
    #expect(!them().contains("Sam"))
}

@Test("One side's lines join into a paragraph while its pauses are short")
func paragraphsJoinShortPauses() {
    let lines = [
        line(.me, "So", at: 0), line(.me, "Let me", at: 1.5), line(.me, "share my screen.", at: 4),
        // A long pause starts a new paragraph, though the same side speaks.
        line(.me, "Okay.", at: 20),
        line(.them, "Sounds good.", at: 22),
        // The call side's line started before mine ended: still one turn each.
        line(.me, "Next is pricing.", at: 23), line(.me, "Then shipping.", at: 25),
    ]
    let paragraphs = TranscriptLayout.paragraphs(lines)
    #expect(paragraphs.map(\.text) == ["So Let me share my screen.", "Okay.", "Sounds good.", "Next is pricing. Then shipping."])
    #expect(paragraphs.map(\.side) == [.me, .me, .them, .me])
    #expect(paragraphs.map(\.start) == [0, 20, 22, 23])
}

@Test("A paragraph that has run a minute ends at its next line")
func paragraphsBreakLongTurns() {
    let lines = (0..<20).map { line(.them, "We talked about the plan.", at: Double($0) * 5) }
    let paragraphs = TranscriptLayout.paragraphs(lines)
    #expect(paragraphs.count == 2)
    #expect(paragraphs.map(\.start) == [0, 65])
    #expect(paragraphs.flatMap(\.words).count == lines.flatMap(\.words).count)
}

@Test("Paragraphs keep every word with its time, so a click on any word still finds it")
func paragraphsKeepWords() {
    let lines = [line(.me, "So", at: 0), line(.them, "Yes.", at: 0.5), line(.me, "Let me", at: 1), line(.me, "share.", at: 2)]
    let t = Transcript(lines: lines, engine: "test")
    let blocks = TranscriptLayout.blocks(t, me: "Me")
    let words = TranscriptLayout.words(blocks)
    #expect(words.count == 5 && Set(words.map(\.start)) == Set(lines.flatMap(\.words).map(\.start)))
    #expect(blocks.map(\.firstWord) == [0, 4])
    #expect(blocks.allSatisfy { block in block.words.indices.allSatisfy { words[block.firstWord + $0] == block.words[$0] } })
    #expect(t.markdown(me: "Sam Rivera") == "[00:00] **Sam Rivera:** So Let me share.\n\n[00:00] **Them:** Yes.")
}

@Test("A short reply said over the other side waits until their paragraph ends")
func paragraphsHoldInterjections() {
    let lines = [
        line(.them, "We could ship the export first", at: 0),
        line(.me, "Yeah.", at: 3),
        line(.them, "and add the live sync later.", at: 4),
        // Said over the end of their sentence.
        line(.me, "Um", at: 6),
        line(.them, "That keeps it small.", at: 8),
        // A reply that's more than a few words is a turn of its own.
        line(.me, "That works for me, let's do it.", at: 11),
        line(.them, "Great.", at: 15),
    ]
    let paragraphs = TranscriptLayout.paragraphs(lines)
    // The held replies follow the paragraph, and my next turn joins them.
    #expect(paragraphs.map(\.text) == ["We could ship the export first and add the live sync later. That keeps it small.",
                                       "Yeah. Um That works for me, let's do it.", "Great."])
    #expect(paragraphs.map(\.side) == [.them, .me, .them])
    #expect(paragraphs.flatMap(\.words).count == lines.flatMap(\.words).count)
    // A short line that isn't said over anyone stays where it is.
    #expect(TranscriptLayout.paragraphs([line(.them, "Questions?", at: 0), line(.me, "No.", at: 2)]).map(\.text) == ["Questions?", "No."])
}

@Test("Times read aloud", arguments: [(0.0, "0 seconds"), (1, "1 second"), (14.9, "14 seconds"), (60, "1 minute"),
                                      (65, "1 minute 5 seconds"), (125, "2 minutes 5 seconds"), (3725, "1 hour 2 minutes 5 seconds"),
                                      (7200, "2 hours")])
func spokenTime(_ seconds: TimeInterval, text: String) {
    #expect(Clock.spoken(seconds) == text)
}

@Test("Times read aloud to the minute", arguments: [(0.0, "less than a minute"), (59.9, "less than a minute"), (60, "1 minute"),
                                                     (754, "12 minutes"), (3600, "1 hour"), (3900, "1 hour 5 minutes"),
                                                     (7199, "1 hour 59 minutes")])
func spokenMinutes(_ seconds: TimeInterval, text: String) {
    #expect(Clock.spokenMinutes(seconds) == text)
}

@Test("Each word's run, with its trailing space, links to its index in the whole transcript")
func paragraphLinks() {
    let words = ["Café", "is", "open", "🎉", "today"].enumerated().map { i, w in
        Word(text: w, start: Double(i), end: Double(i) + 0.5, confidence: i == 0 ? 0.3 : 1)
    }
    let block = TranscriptLayout.Block(id: 2, side: .them, speaker: "Them", words: words, firstWord: 40)
    var styled: [Int] = []
    let text = TranscriptLayout.paragraph(block) { index, _, _ in styled.append(index) }
    #expect(String(text.characters) == "Café is open 🎉 today")
    #expect(styled == [40, 41, 42, 43, 44])
    var linked: [(String, Int)] = []
    for run in text.runs {
        guard let url = run.link, let index = TranscriptLayout.wordIndex(link: url) else { continue }
        let piece = String(text[run.range].characters)
        if let last = linked.last, last.1 == index { linked[linked.count - 1].0 += piece } else { linked.append((piece, index)) }
    }
    #expect(linked.map(\.0) == ["Café ", "is ", "open ", "🎉 ", "today"])
    #expect(linked.map(\.1) == [40, 41, 42, 43, 44])
    #expect(TranscriptLayout.wordIndex(link: URL(string: "https://example.com/3")!) == nil)
}

@Test("A call voice's block carries its key; voices named the same share the first key")
func blocksCarryVoiceKeys() {
    func voice(_ text: String, at start: TimeInterval, _ key: String) -> TranscriptLine {
        var l = line(.them, text, at: start); l.speaker = key; return l
    }
    let t = Transcript(lines: [
        line(.me, "Thanks for joining.", at: 0),
        voice("Sounds good.", at: 3, "s1"),
        voice("Two questions.", at: 20, "s2"),
        voice("And a third.", at: 40, "s3"),
        line(.them, "Bye.", at: 60),
    ], engine: "test")
    let blocks = TranscriptLayout.blocks(t, me: "Me", speakers: ["s1": "Sam Rivera", "s3": "Sam Rivera"])
    #expect(blocks.map(\.key) == [nil, "s1", "s2", "s1", nil])
    #expect(blocks.map(\.speaker) == ["Me", "Sam Rivera", "Speaker 2", "Sam Rivera", "Them"])
}
