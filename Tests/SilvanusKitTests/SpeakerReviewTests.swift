import Foundation
import Testing
@testable import SilvanusKit

private func line(_ text: String, at start: TimeInterval, speaker: String?, side: Side = .them) -> TranscriptLine {
    let words = text.split(separator: " ").enumerated().map { i, w in
        Word(text: String(w), start: start + Double(i) * 0.4, end: start + Double(i) * 0.4 + 0.3)
    }
    return TranscriptLine(side: side, words: words, speaker: speaker)
}

private func transcript() -> Transcript {
    var t = Transcript(lines: [line("Hello everyone, thanks for joining.", at: 0, speaker: "s1"),
                               line("Happy to be here today.", at: 20, speaker: "s2"),
                               line("Same for me.", at: 40, speaker: "s3")], engine: "test")
    t.voices = ["s1": VoiceInfo(talk: 60, sample: [0, 6]),
                "s2": VoiceInfo(talk: 30, sample: [20, 26], naming: VoiceNaming(source: nil, suggestion: "Priya Shah")),
                "s3": VoiceInfo(talk: 3, sample: [40, 43])]
    return t
}

@Suite("SpeakerReview")
struct SpeakerReviewTests {
    @Test("Short and named voices are skipped")
    func rowsSkipShortAndNamed() {
        let t = transcript()
        let rows = SpeakerReview.rows(t, speakers: ["s1": "Sam Rivera"], joined: [], invitees: [], book: VoiceBook(), myNames: [])
        #expect(rows.map(\.id) == ["s2"])
        #expect(SpeakerReview.needsNames(t, speakers: ["s1": "Sam Rivera"]))
        #expect(!SpeakerReview.needsNames(t, speakers: ["s1": "Sam Rivera", "s2": "Priya Shah"]))
    }

    @Test("After a failed split, the last split's voices kept for the next try get no card")
    func noRowsAfterFailedSplit() {
        var t = transcript()
        t.voiceError = "The voice model didn't load."
        #expect(SpeakerReview.rows(t, speakers: [:], joined: [], invitees: [], book: VoiceBook(), myNames: []).isEmpty)
        #expect(!SpeakerReview.needsNames(t, speakers: [:]))
    }

    @Test("A scrap on a long call gets no row; a real voice does")
    func rowsSkipScraps() {
        var t = transcript()
        t.voices = ["s1": VoiceInfo(talk: 400, sample: [0, 6]), "s2": VoiceInfo(talk: 12.5, sample: [20, 26])]
        #expect(SpeakerReview.rows(t, speakers: ["s1": "Sam Rivera"], joined: [], invitees: [], book: VoiceBook(), myNames: []).isEmpty)
        #expect(!SpeakerReview.needsNames(t, speakers: ["s1": "Sam Rivera"]))
        t.voices["s2"] = VoiceInfo(talk: 40, sample: [20, 26])
        #expect(SpeakerReview.rows(t, speakers: ["s1": "Sam Rivera"], joined: [], invitees: [], book: VoiceBook(), myNames: []).map(\.id) == ["s2"])
        #expect(SpeakerReview.needsNames(t, speakers: ["s1": "Sam Rivera"]))
    }

    @Test("Suggestions run own, joined, invitees, saved, without duplicates or my names")
    func suggestionsOrder() {
        let book = VoiceBook(voices: [SavedVoice(name: "Casey Park"), SavedVoice(name: "Alex Kim")])
        let rows = SpeakerReview.rows(transcript(), speakers: ["s1": "Sam Rivera"], joined: ["Sam Rivera", "Priya Shah"],
                                      invitees: ["Jordan Lee"], book: book, myNames: ["Alex Kim"])
        #expect(rows[0].suggestions == ["Priya Shah", "Sam Rivera", "Jordan Lee", "Casey Park"])
    }

    @Test("A long quote is cut on a word boundary")
    func quoteCut() {
        let long = String(repeating: "word ", count: 40)
        var t = transcript()
        t.lines = [line(long, at: 0, speaker: "s2")]
        let q = SpeakerReview.rows(t, speakers: [:], joined: [], invitees: [], book: VoiceBook(), myNames: []).first { $0.id == "s2" }!.quote
        #expect(q.hasSuffix("…"))
        #expect(q.count <= 121)
        #expect(!q.dropLast().hasSuffix(" "))
        #expect(q.dropLast().split(separator: " ").allSatisfy { $0 == "word" })
    }

    @Test("Renaming relabels the transcript and to-dos")
    func renameRelabelsEverywhere() {
        let r = SpeakerRename.apply(key: "s2", to: "Priya Shah", meetingID: "m1", speakers: [:], transcript: transcript(),
                                    me: "Me", them: "Them", todo: "- [ ] Speaker 2: send the deck", writtenTodo: "- [ ] Speaker 2: send the deck",
                                    summary: nil, writtenSummary: nil)
        #expect(r.transcriptMarkdown.contains("**Priya Shah:** Happy"))
        #expect(!r.transcriptMarkdown.contains("Speaker 2"))
        #expect(r.todo == "- [ ] Priya Shah: send the deck")
        #expect(r.writtenTodo == "- [ ] Priya Shah: send the deck")
        #expect(r.teach == ("s2", "Priya Shah"))
        #expect(r.forget == nil)
        #expect(r.speakers["s2"] == "Priya Shah")
    }

    @Test("Renaming to an existing name joins the two voices")
    func renameToExistingNameJoins() {
        var t = transcript()
        t.lines = [line("First part", at: 0, speaker: "s1"), line("second part", at: 3, speaker: "s2")]
        let speakers = ["s1": "Sam Rivera"]
        #expect(TranscriptLayout.blocks(t, me: "Me", speakers: speakers).count == 2)
        let r = SpeakerRename.apply(key: "s2", to: "Sam Rivera", meetingID: "m1", speakers: speakers, transcript: t,
                                    me: "Me", them: "Them", todo: nil, writtenTodo: nil, summary: nil, writtenSummary: nil)
        #expect(r.speakers["s1"] == "Sam Rivera" && r.speakers["s2"] == "Sam Rivera")
        let blocks = TranscriptLayout.blocks(t, me: "Me", speakers: r.speakers)
        #expect(blocks.count == 1 && blocks[0].speaker == "Sam Rivera")
        #expect(r.transcriptMarkdown.components(separatedBy: "**Sam Rivera:**").count == 2)
    }

    @Test("A reworded to-do keeps its wording; only the owner changes")
    func renameKeepsUserEdits() {
        let edited = "- [x] Speaker 2: send the deck by Friday, not Monday\n- [ ] Me: book the room"
        let r = SpeakerRename.apply(key: "s2", to: "Priya Shah", meetingID: "m1", speakers: [:], transcript: transcript(),
                                    me: "Me", them: "Them", todo: edited, writtenTodo: "- [ ] Speaker 2: send the deck",
                                    summary: nil, writtenSummary: nil)
        #expect(r.todo == "- [x] Priya Shah: send the deck by Friday, not Monday\n- [ ] Me: book the room")
    }

    @Test("Renaming a named voice forgets its print under the old name")
    func renameMovesPrint() {
        let r = SpeakerRename.apply(key: "s1", to: "Jordan Lee", meetingID: "m1", speakers: ["s1": "Sam Rivera"], transcript: transcript(),
                                    me: "Me", them: "Them", todo: "- [ ] Sam Rivera: call", writtenTodo: nil, summary: nil, writtenSummary: nil)
        #expect(r.forget?.meetingID == "m1" && r.forget?.name == "Sam Rivera")
        #expect(r.todo == "- [ ] Jordan Lee: call")
    }

    @Test("The summary's whole-word label is replaced, not parts of longer words")
    func renameSummary() {
        let written = "Speaker 2 agreed. Speaker 20 did not."
        let r = SpeakerRename.apply(key: "s2", to: "Priya Shah", meetingID: "m1", speakers: [:], transcript: transcript(),
                                    me: "Me", them: "Them", todo: nil, writtenTodo: nil,
                                    summary: "My note about Speaker 2.\n\n" + written, writtenSummary: written)
        #expect(r.summary == "My note about Speaker 2.\n\nPriya Shah agreed. Speaker 20 did not.")
        #expect(r.writtenSummary == "Priya Shah agreed. Speaker 20 did not.")
    }

    @Test("Relabeling a meeting with voices keeps their names")
    func relabelKeepsVoiceNames() {
        let t = transcript()
        let change = Relabel.change(markdown: "", todo: "", written: "", transcript: t, names: (me: "Me", them: "Them"),
                                    speakers: ["s1": "Sam Rivera"])
        #expect(change.transcript?.contains("**Sam Rivera:**") == true)
        #expect(change.transcript?.contains("**Speaker 2:**") == true)
    }

    @Test("Relabeling never moves a voice's to-do owner to the side's name")
    func relabelKeepsVoiceOwnersInTodos() {
        var t = Transcript(lines: [line("Hello everyone, thanks for joining.", at: 0, speaker: "s1")], engine: "test")
        t.voices = ["s1": VoiceInfo(talk: 60, sample: [0, 6])]
        let speakers = ["s1": "Sam Rivera"]
        let markdown = t.markdown(me: "Me", them: "Them", speakers: speakers) + "\n"
        let todo = "- [ ] Sam Rivera: send the deck"
        let change = Relabel.change(markdown: markdown, todo: todo, written: todo, transcript: t,
                                    names: (me: "Me", them: "Them"), speakers: speakers)
        #expect(change.todo == nil && change.written == nil)
        #expect(change.renames.isEmpty)
    }

    @Test("A list and summary written from the old label take the new name afterwards")
    func relabelAfterTheWriter() {
        let notes = SpeakerRename.Notes(todo: "- [x] Speaker 2: send the plan\n- [ ] Speaker 20: book it\n",
                                        writtenTodo: "- [ ] Speaker 2: send the plan\n",
                                        summary: "## Overview\nSpeaker 2 owns the plan.\n\nMy note on Speaker 2.\n",
                                        writtenSummary: "## Overview\nSpeaker 2 owns the plan.\n")
        let out = SpeakerRename.relabel("Speaker 2", to: "Priya Shah", in: notes)
        #expect(out.todo == "- [x] Priya Shah: send the plan\n- [ ] Speaker 20: book it\n")
        #expect(out.writtenTodo == "- [ ] Priya Shah: send the plan\n")
        #expect(out.summary == "## Overview\nPriya Shah owns the plan.\n\nMy note on Speaker 2.\n")
        #expect(out.writtenSummary == "## Overview\nPriya Shah owns the plan.\n")
        #expect(SpeakerRename.relabel("Sam", to: "Sam", in: notes) == notes)
    }
}
