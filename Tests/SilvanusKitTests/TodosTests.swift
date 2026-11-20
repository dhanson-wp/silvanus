import Foundation
import Testing
@testable import SilvanusKit

@Suite("To-dos") struct TodosTests {
    @Test("The answer's list items become checkboxes; other lines and repeats are dropped")
    func parseAnswer() {
        let answer = """
            Here are the to-dos:
            - [ ] Sam Rivera: send the project plan by Friday
            * Priya Shah: book the review room
            - [x] Sam Rivera: Send the project plan by Friday.
            Thanks!
            """
        #expect(Todos.parse(answer) == [
            "- [ ] Sam Rivera: send the project plan by Friday",
            "- [ ] Priya Shah: book the review room",
        ])
    }

    @Test("NONE, or an answer with no list, is no to-dos")
    func parseNone() {
        #expect(Todos.parse("NONE").isEmpty)
        #expect(Todos.parse("- NONE").isEmpty)
        #expect(Todos.parse("There were no commitments in this call.").isEmpty)
    }

    @Test("The request carries who is reading, their notes, and the transcript")
    func request() {
        let text = Todos.request(transcript: "[00:01] **Sam Rivera:** I'll send it.\n", notes: "Plan due Friday\n",
                                 speakers: Todos.Speakers(me: "Sam Rivera", name: "Sam Rivera"))
        #expect(text.contains("The person reading this list is Sam Rivera."))
        #expect(text.contains("Plan due Friday"))
        #expect(text.hasSuffix("**Sam Rivera:** I'll send it."))
        #expect(!Todos.request(transcript: "x", notes: "  \n").contains("own notes"))
    }

    @Test("The request says who Me is, that Them may be several people, and when to name an owner")
    func requestSaysWhoIsWho() {
        let text = Todos.request(transcript: "x", speakers: Todos.Speakers(me: "Me", name: "Sam Rivera"))
        #expect(text.contains("The person reading this list is Sam Rivera."))
        #expect(text.contains("\"Me\" is Sam Rivera. When someone says Sam or Sam Rivera, they mean \"Me\""))
        #expect(text.contains("marked \"Them\". That may be one person or several"))
        #expect(text.contains("Write \"Me\" as the owner of Sam Rivera's own to-dos."))
        #expect(text.contains("by name only when the transcript makes clear who will do it; otherwise write \"Them\""))
        // One other person invited: they're the call side.
        let one = Todos.request(transcript: "x", speakers: Todos.Speakers(me: "Me", name: "Sam Rivera", them: "Priya Natarajan"))
        #expect(one.contains("\"Priya Natarajan\" is the other person on the call."))
        #expect(!one.contains("several"))
        // No name known: the reader is the Me side; a name that is the label isn't said twice.
        #expect(Todos.request(transcript: "x").contains("The person reading this list is the one marked \"Me\""))
        #expect(!Todos.request(transcript: "x", speakers: Todos.Speakers(me: "Sam Rivera", name: "Sam Rivera"))
            .contains("one person, not two"))
    }

    @Test("The request says unnamed speakers are unknown, and never to guess")
    func promptsExplainUnnamedSpeakers() {
        let sentence = "Speaker 1, Speaker 2, and so on are people whose names aren't known; never guess their names."
        let text = Todos.request(transcript: "x", speakers: Todos.Speakers(me: "Me", name: "Sam Rivera", unnamed: true))
        #expect(text.contains(sentence))
        #expect(!text.contains("marked \"Them\""))
        // No voices: SILV-1's sentences, and no Speaker N.
        let plain = Todos.request(transcript: "x", speakers: Todos.Speakers(me: "Me", name: "Sam Rivera"))
        #expect(!plain.contains(sentence))
        #expect(plain.contains("marked \"Them\". That may be one person or several"))
    }

    @Test("The request names the other people on the call")
    func promptsNameOthers() {
        let two = Todos.request(transcript: "x", speakers: Todos.Speakers(me: "Me", name: "Jordan Lee",
                                                                         others: ["Sam Rivera", "Priya Shah"]))
        #expect(two.contains("The other people on the call are Sam Rivera and Priya Shah; each is marked by name in the transcript."))
        #expect(!two.contains("Speaker 1"))
        #expect(!two.contains("marked \"Them\""))
        let three = Todos.request(transcript: "x", speakers: Todos.Speakers(others: ["Sam Rivera", "Priya Shah", "Alex Kim"],
                                                                           unnamed: true))
        #expect(three.contains("The other people on the call are Sam Rivera, Priya Shah, and Alex Kim;"))
        #expect(three.contains("never guess their names."))
        let one = Todos.request(transcript: "x", speakers: Todos.Speakers(others: ["Sam Rivera"]))
        #expect(one.contains("\"Sam Rivera\" is the other person on the call."))
        let oneAndMore = Todos.request(transcript: "x", speakers: Todos.Speakers(others: ["Sam Rivera"], unnamed: true))
        #expect(oneAndMore.contains("Sam Rivera is on the call, marked by name in the transcript."))
        #expect(!oneAndMore.contains("the other person"))
    }

    @Test("With voices on the call side, an unclear to-do's owner is Them, never the one invitee")
    func fallbackOwnerIsThemWithVoices() {
        // Sam was the one invitee, but the call side is split into voices.
        for speakers in [Todos.Speakers(me: "Me", name: "Jordan Lee", them: "Sam Rivera", unnamed: true),
                         Todos.Speakers(me: "Me", name: "Jordan Lee", them: "Sam Rivera", others: ["Priya Shah"]),
                         Todos.Speakers(me: "Me", name: "Jordan Lee", them: "Sam Rivera", others: ["Sam Rivera", "Priya Shah"])] {
            let text = Todos.request(transcript: "x", speakers: speakers)
            #expect(text.contains("otherwise write \"Them\" as its owner."))
            #expect(!text.contains("otherwise write \"Sam Rivera\""))
        }
        // No voices: the one invitee is the call side, as before.
        let plain = Todos.request(transcript: "x", speakers: Todos.Speakers(me: "Me", name: "Jordan Lee", them: "Sam Rivera"))
        #expect(plain.contains("otherwise write \"Sam Rivera\" as its owner."))
    }

    @Test("A first list, or one I never touched, is replaced by the new answer")
    func untouchedListIsReplaced() {
        let old = "- [ ] Sam: send the plan\n"
        #expect(Todos.merge(existing: "", written: "", generated: ["- [ ] Sam: send the plan"]) == old)
        #expect(Todos.merge(existing: old, written: old, generated: ["- [ ] Priya: book the room"]) == "- [ ] Priya: book the room\n")
    }

    @Test("With no to-dos the file says so, and a later answer replaces that line")
    func noneLine() {
        #expect(Todos.merge(existing: "", written: "", generated: []) == Todos.none + "\n")
        #expect(Todos.merge(existing: Todos.none + "\n", written: Todos.none + "\n", generated: ["- [ ] Sam: send the plan"])
            == "- [ ] Sam: send the plan\n")
    }

    @Test("A list I ticked, edited, or added to keeps every line and gains only new to-dos")
    func changedListIsKept() {
        let written = "- [ ] Sam: send the plan\n- [ ] Priya: book the room\n"
        let mine = "- [x] Sam: send the plan\n- [ ] Call the venue myself\n"
        let merged = Todos.merge(existing: mine, written: written,
                                 generated: ["- [ ] Sam: send the plan", "- [ ] Priya: book the room", "- [ ] Jordan: share the deck"])
        // Ticked stays ticked, mine stays, the one I deleted doesn't come back, the new one is added.
        #expect(merged == "- [x] Sam: send the plan\n- [ ] Call the venue myself\n- [ ] Jordan: share the deck\n")
    }

    @Test("A changed list is left alone when the new answer has no to-dos")
    func changedListSurvivesNone() {
        let mine = "- [x] Sam: send the plan\n"
        #expect(Todos.merge(existing: mine, written: "- [ ] Sam: send the plan\n", generated: []) == mine)
    }

    @Test("The page is the heading, the list, then the summary; only the list comes back out")
    func page() {
        let page = TodoPage(summary: "## Overview\nAgreed on scope.\n")
        let text = page.text(todo: "- [ ] Sam: send the plan\n")
        #expect(text == "## To-dos\n- [ ] Sam: send the plan\n\n## Overview\nAgreed on scope.\n")
        #expect(page.todo(in: text) == "- [ ] Sam: send the plan\n")
        #expect(page.todo(in: text.replacingOccurrences(of: "[ ]", with: "[x]")) == "- [x] Sam: send the plan\n")
        #expect(page.lockedPrefix == 10)
        #expect(page.lockedSuffix == ("\n\n## Overview\nAgreed on scope.\n" as NSString).length)
    }

    @Test("With no summary nothing follows the list; an emptied list is empty")
    func pageWithoutSummary() {
        let page = TodoPage(summary: "")
        #expect(page.text(todo: "- [ ] One\n") == "## To-dos\n- [ ] One")
        #expect(page.todo(in: "## To-dos\n- [ ] One\n- [ ] Two") == "- [ ] One\n- [ ] Two\n")
        #expect(page.todo(in: "## To-dos\n") == "")
        #expect(page.todo(in: "To-dos gone") == nil)
    }
}

@Suite("To-do board") struct TodoBoardTests {
    private func meeting(_ id: String, _ todo: String) -> Meeting {
        Meeting(info: MeetingInfo(id: id, title: id.capitalized, start: Date(timeIntervalSince1970: 1_793_975_400)), todo: todo)
    }

    @Test("Only checkbox lines are to-dos, and each remembers its line")
    func items() {
        let items = TodoBoard.items(in: "- [ ] Sam: send the plan\nA plain line\n- [x] Priya: book the room\n", meetingID: "kickoff")
        #expect(items.map(\.text) == ["Sam: send the plan", "Priya: book the room"])
        #expect(items.map(\.done) == [false, true])
        #expect(items.map(\.line) == [0, 2])
        #expect(TodoBoard.items(in: Todos.none + "\n", meetingID: "kickoff").isEmpty)
    }

    @Test("The board lists meetings with something still to do, done ones included in their group")
    func groups() {
        let board = TodoBoard.groups([
            meeting("kickoff", "- [ ] Sam: send the plan\n- [x] Priya: book the room\n"),
            meeting("sync", "- [x] Jordan: share the deck\n"),
            meeting("review", Todos.none + "\n"),
            meeting("notes", ""),
        ])
        #expect(board.map(\.meetingID) == ["kickoff"])
        #expect(board.first?.items.count == 2)
        #expect(board.first?.open == 1)
    }

    @Test("The count is the open to-dos across every meeting")
    func openCount() {
        #expect(TodoBoard.openCount([meeting("a", "- [ ] One\n- [ ] Two\n- [x] Three\n"), meeting("b", "- [ ] Four\n")]) == 3)
    }

    @Test("Ticking changes only that line's box, and unticking puts it back")
    func toggled() {
        let todo = "- [ ] Sam: send the plan\n- [ ] Priya: book the room\n"
        let ticked = TodoBoard.toggled(todo, line: 1)
        #expect(ticked == "- [ ] Sam: send the plan\n- [x] Priya: book the room\n")
        #expect(TodoBoard.toggled(ticked ?? "", line: 1) == todo)
        #expect(TodoBoard.toggled(todo, line: 2) == nil)
        #expect(TodoBoard.toggled("Plain\n", line: 0) == nil)
    }

    @Test("A new to-do goes at the end, open, and replaces the no-to-dos line")
    func added() {
        #expect(TodoBoard.added("", text: "Call the venue") == "- [ ] Call the venue\n")
        #expect(TodoBoard.added("- [x] One\n", text: " Two\nthree ") == "- [x] One\n- [ ] Two three\n")
        #expect(TodoBoard.added(Todos.none + "\n", text: "One") == "- [ ] One\n")
        #expect(TodoBoard.added("- [ ] One\n", text: "   ") == "- [ ] One\n")
    }

    @Test("Editing changes a to-do's words and keeps its box; blank words remove it")
    func edited() {
        let todo = "- [x] Sam: send the plan\n- [ ] Priya: book the room\n"
        #expect(TodoBoard.edited(todo, line: 0, text: "Sam: send the final plan") == "- [x] Sam: send the final plan\n- [ ] Priya: book the room\n")
        #expect(TodoBoard.edited(todo, line: 1, text: "") == "- [x] Sam: send the plan\n")
        #expect(TodoBoard.edited(todo, line: 5, text: "x") == nil)
    }

    @Test("Removing the last to-do leaves an empty list")
    func removed() {
        #expect(TodoBoard.removed("- [ ] One\n- [ ] Two\n", line: 0) == "- [ ] Two\n")
        #expect(TodoBoard.removed("- [ ] One\n", line: 0) == "")
        #expect(TodoBoard.removed("Plain\n", line: 0) == nil)
    }
}
