import Foundation
import Testing
@testable import SilvanusKit

@Suite("Identity")
struct IdentityTests {
    @Test("Typed addresses: split on commas or spaces, lowercased, each once, words without @ dropped")
    func addresses() {
        #expect(Identity.addresses(in: "Sam.Rivera@acme.test, sam@home.test;sam.rivera@acme.test  nope <a@b.test>")
            == ["sam.rivera@acme.test", "sam@home.test", "a@b.test"])
        #expect(Identity.addresses(in: " ").isEmpty)
        #expect(Identity.addresses(in: "@acme.test, sam@").isEmpty)
        #expect(Identity.text(["b@x.test", "a@x.test"]) == "a@x.test, b@x.test")
    }

    @Test("The library's own address: the one on nearly every meeting that lists addresses")
    func ownAddressInLibrary() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        func meeting(_ attendees: [String]) -> MeetingInfo { MeetingInfo(title: "Acme kickoff", start: start, attendees: attendees) }
        let me = "sam.rivera@acme.test"
        let library = [meeting(["Priya Natarajan", me, "jordan@acme.test"]), meeting([me, "ana@acme.test"]),
                       meeting(["Sam.Rivera@acme.test", "lee@acme.test"]),
                       // Names only don't count, either way.
                       meeting(["Priya Natarajan", "Jordan Lee"]), meeting([])]
        #expect(Identity.ownAddress(in: library) == me)
        #expect(Identity.ownAddress(in: Array(library.prefix(2))) == nil)
        #expect(Identity.ownAddress(in: [meeting(["a@x.test", "b@x.test"]), meeting(["c@x.test", "d@x.test"]),
                                         meeting(["e@x.test", "f@x.test"])]) == nil)
    }
}

@Suite("Relabel")
struct RelabelTests {
    private func words(_ text: String, at start: TimeInterval) -> [Word] {
        text.split(separator: " ").enumerated().map { i, w in
            Word(text: String(w), start: start + Double(i) * 0.4, end: start + Double(i) * 0.4 + 0.3)
        }
    }

    private var transcript: Transcript {
        Transcript(lines: [TranscriptLine(side: .them, words: words("Hi there.", at: 0)),
                           TranscriptLine(side: .me, words: words("So", at: 2)),
                           TranscriptLine(side: .me, words: words("let me share.", at: 3)),
                           TranscriptLine(side: .them, words: words("Sure.", at: 20))], engine: "test")
    }

    private let old = """
        [00:00] **Priya, Jordan, and 3 others:** Hi there.

        [00:02] **Me:** So

        [00:03] **Me:** let me share.

        [00:20] **Priya, Jordan, and 3 others:** Sure.

        """

    @Test("The old file's names are read side by side with the transcript")
    func labels() {
        #expect(Relabel.labels(markdown: old, transcript: transcript) == [.them: "Priya, Jordan, and 3 others", .me: "Me"])
        // Already in paragraphs, it lines up too.
        #expect(Relabel.labels(markdown: transcript.markdown(me: "Me", them: "Priya") + "\n", transcript: transcript)
            == [.them: "Priya", .me: "Me"])
        // A file that doesn't line up gives nothing.
        #expect(Relabel.labels(markdown: "[00:00] **Me:** Hi", transcript: transcript).isEmpty)
    }

    @Test("A stale call-side owner moves to the new name; ticks, edits, and other lines stay")
    func todo() {
        let renames = ["Priya, Jordan, and 3 others": "Them"]
        let todo = """
            - [x] Priya, Jordan, and 3 others: send the plan
            - [ ] Me: book the room
              - [ ] Priya, Jordan, and 3 others: nested
            - [ ] Priya: call the venue
            A note I typed: Priya, Jordan, and 3 others
            """
        #expect(Relabel.todo(todo, renames: renames) == """
            - [x] Them: send the plan
            - [ ] Me: book the room
              - [ ] Them: nested
            - [ ] Priya: call the venue
            A note I typed: Priya, Jordan, and 3 others
            """)
        #expect(Relabel.todo(todo, renames: [:]) == todo)
    }

    @Test("A meeting's change: paragraphs in transcript.md, owners renamed in both lists")
    func change() {
        let change = Relabel.change(markdown: old, todo: "- [ ] Priya, Jordan, and 3 others: send it\n- [x] Me: done\n",
                                    written: "- [ ] Priya, Jordan, and 3 others: send it\n", transcript: transcript,
                                    names: (me: "Me", them: "Them"))
        #expect(change.transcript == "[00:00] **Them:** Hi there.\n\n[00:02] **Me:** So let me share.\n\n[00:20] **Them:** Sure.\n")
        #expect(change.todo == "- [ ] Them: send it\n- [x] Me: done\n")
        #expect(change.written == "- [ ] Them: send it\n")
        // Run again, nothing changes.
        let again = Relabel.change(markdown: change.transcript!, todo: change.todo!, written: change.written!,
                                   transcript: transcript, names: (me: "Me", them: "Them"))
        #expect(again.isEmpty)
    }
}
