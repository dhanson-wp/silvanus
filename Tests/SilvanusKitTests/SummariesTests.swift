import Foundation
import Testing
@testable import SilvanusKit

@Suite("Summaries") struct SummariesTests {
    @Test("The summary starts at the answer's first heading; fences and lead-ins are dropped")
    func parse() {
        let answer = "Here's the summary:\n```markdown\n## Overview\nAgreed on scope.\n\n## Decisions\n- Launch in March\n```\n"
        #expect(Summaries.parse(answer) == "## Overview\nAgreed on scope.\n\n## Decisions\n- Launch in March\n")
        #expect(Summaries.parse("I can't summarize this.") == "")
    }

    @Test("The request names the reader and carries the transcript")
    func request() {
        let text = Summaries.request(transcript: "[00:01] **Sam Rivera:** Hello.",
                                     speakers: Todos.Speakers(me: "Me", name: "Sam Rivera"))
        #expect(text.contains("The person reading this summary is Sam Rivera."))
        #expect(text.contains("\"Me\" is Sam Rivera."))
        #expect(text.contains("Name someone only when the transcript makes clear who it was; otherwise say \"Them\"."))
        #expect(text.hasSuffix("**Sam Rivera:** Hello."))
    }

    @Test("The summary request says unnamed speakers are unknown, and names the others")
    func promptsExplainUnnamedSpeakers() {
        let sentence = "Speaker 1, Speaker 2, and so on are people whose names aren't known; never guess their names."
        let speakers = Todos.Speakers(me: "Me", name: "Jordan Lee", others: ["Sam Rivera", "Priya Shah"], unnamed: true)
        for text in [Summaries.request(transcript: "x", speakers: speakers),
                     TodosAndSummary.request(transcript: "x", speakers: speakers)] {
            #expect(text.contains(sentence))
            #expect(text.contains("The other people on the call are Sam Rivera and Priya Shah; each is marked by name in the transcript."))
        }
        #expect(!Summaries.request(transcript: "x", speakers: Todos.Speakers(me: "Me", name: "Jordan Lee")).contains(sentence))
    }

    @Test("With voices on the call side, the summary's fallback is Them, never the one invitee")
    func fallbackIsThemWithVoices() {
        let speakers = Todos.Speakers(me: "Me", name: "Jordan Lee", them: "Sam Rivera", unnamed: true)
        let summary = Summaries.request(transcript: "x", speakers: speakers)
        #expect(summary.contains("otherwise say \"Them\"."))
        #expect(!summary.contains("otherwise say \"Sam Rivera\""))
        let both = TodosAndSummary.request(transcript: "x", speakers: speakers)
        #expect(both.contains("otherwise write \"Them\" as its owner."))
        #expect(!both.contains("otherwise write \"Sam Rivera\""))
        // No voices: the one invitee, as before.
        let plain = Todos.Speakers(me: "Me", name: "Jordan Lee", them: "Sam Rivera")
        #expect(Summaries.request(transcript: "x", speakers: plain).contains("otherwise say \"Sam Rivera\"."))
    }

    @Test("An empty summary.md gets the new summary")
    func mergeIntoEmpty() {
        #expect(Summaries.merge(existing: "", written: "", generated: "## Overview\nNew.\n") == "## Overview\nNew.\n")
    }

    @Test("Writing again replaces what the model wrote last time")
    func mergeReplacesOwn() {
        let old = "## Overview\nOld.\n"
        #expect(Summaries.merge(existing: old, written: old, generated: "## Overview\nNew.\n") == "## Overview\nNew.\n")
    }

    @Test("An imported summary is kept under the new one, and stays there on the next write")
    func mergeKeepsImported() {
        let imported = "## Imported summary\n\nA recap as it came in.\n"
        let first = Summaries.merge(existing: imported, written: "", generated: "## Overview\nOne.\n")
        #expect(first == "## Overview\nOne.\n\n## Imported summary\n\nA recap as it came in.\n")
        let second = Summaries.merge(existing: first, written: "## Overview\nOne.\n", generated: "## Overview\nTwo.\n")
        #expect(second == "## Overview\nTwo.\n\n## Imported summary\n\nA recap as it came in.\n")
    }

    @Test("An answer with no summary changes nothing")
    func mergeNothing() {
        #expect(Summaries.merge(existing: "## Overview\nOld.\n", written: "", generated: "") == "## Overview\nOld.\n")
    }
}

@Suite("To-dos and summary in one request")
struct TodosAndSummaryTests {
    @Test("The answer splits into the to-dos and the summary")
    func parse() {
        let answer = """
            Here you go:
            ## To-dos
            - [ ] Me: send the plan by Friday
            - [ ] Them: share the deck

            ## Overview
            Agreed on scope.

            ## Decisions
            - Launch in March.
            """
        let parsed = TodosAndSummary.parse(answer)
        #expect(parsed?.todos == ["- [ ] Me: send the plan by Friday", "- [ ] Them: share the deck"])
        #expect(parsed?.summary == "## Overview\nAgreed on scope.\n\n## Decisions\n- Launch in March.\n")
    }

    @Test("No to-dos, a To-do heading spelled another way, or none at all")
    func parseVariants() {
        #expect(TodosAndSummary.parse("## To-dos\nNONE\n\n## Overview\nQuiet week.")?.todos == [])
        #expect(TodosAndSummary.parse("## Todos\n- [ ] Me: call\n## Overview\nX.")?.todos == ["- [ ] Me: call"])
        #expect(TodosAndSummary.parse("- [ ] Me: call\n\n## Overview\nX.")?.todos == ["- [ ] Me: call"])
    }

    @Test("An answer without a summary saves nothing")
    func parseFails() {
        #expect(TodosAndSummary.parse("- [ ] Me: call") == nil)
        #expect(TodosAndSummary.parse("## To-dos\n- [ ] Me: call") == nil)
    }

    @Test("The request says who is who and carries the transcript")
    func request() {
        let text = TodosAndSummary.request(transcript: "[00:01] **Me:** Hello.", speakers: Todos.Speakers(me: "Me", name: "Sam Rivera"))
        #expect(text.contains("\"Me\" is Sam Rivera."))
        #expect(text.contains("otherwise write \"Them\" as its owner."))
        #expect(text.hasSuffix("**Me:** Hello."))
    }
}
