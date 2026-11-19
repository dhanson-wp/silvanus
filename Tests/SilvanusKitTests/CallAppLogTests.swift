import Foundation
import Testing
@testable import SilvanusKit

private func sample(_ t: TimeInterval, speaking: [String] = [], participants: [String] = [],
                    me: String? = nil, ok: Bool = true) -> CallAppSample {
    CallAppSample(t: t, app: "zoom", speaking: speaking, participants: participants, me: me, ok: ok)
}

@Test("The call-app log writes one line per reading and skips bad lines when read back")
func logRoundTrips() {
    let s = sample(1, speaking: ["Sam Rivera"], participants: ["Sam Rivera", "Alex Kim"], me: "Alex Kim")
    let s2 = sample(3.5, ok: false)
    let text = CallAppLog.line(s) + "\n" + "garbage\n" + CallAppLog.line(s2)
    #expect(!CallAppLog.line(s).contains("\n"))
    #expect(CallAppLog.parse(text) == [s, s2])
}

@Test("A reading that failed is not evidence")
func failedReadingsAreNotEvidence() {
    let samples = (0..<30).map { sample(Double($0), speaking: ["Sam Rivera"], ok: false) }
    let tally = CallAppVote.tally([VoiceSegment(key: "s1", start: 0, end: 30)], samples: samples, myNames: [])
    #expect(tally.isEmpty)
}

@Test("A reading holds for two seconds at most")
func readingHoldsAtMostTwoSeconds() {
    let samples = [sample(0, speaking: ["Sam Rivera"]), sample(30)]
    let tally = CallAppVote.tally([VoiceSegment(key: "s1", start: 0, end: 30)], samples: samples, myNames: [])
    #expect(tally == ["Sam Rivera": 2])
}

@Test("In a two-person call the call side is the other person")
func twoPersonCallIsTheOther() {
    let s = sample(0, participants: ["Alex Kim", "Sam Rivera"])
    #expect(CallAppVote.who(at: s, myNames: ["Alex Kim"]) == "Sam Rivera")
}

@Test("With several people, one non-me speaker is the answer; two or none are not")
func singleSpeakerOnly() {
    let all = ["Alex Kim", "Sam Rivera", "Priya Shah"]
    #expect(CallAppVote.who(at: sample(0, speaking: ["Priya Shah", "Alex Kim"], participants: all, me: "Alex Kim"), myNames: []) == "Priya Shah")
    #expect(CallAppVote.who(at: sample(0, speaking: ["Priya Shah", "Sam Rivera"], participants: all), myNames: []) == nil)
    #expect(CallAppVote.who(at: sample(0, speaking: [], participants: all), myNames: []) == nil)
    #expect(CallAppVote.who(at: sample(0, speaking: ["sam  rivera"], participants: all), myNames: []) == "sam  rivera")
}

@Test("A name is folded for case, width, and spaces when compared with mine")
func namesFold() {
    let s = sample(0, participants: ["ＡＬＥＸ  Kim", "Sam Rivera"])
    #expect(CallAppVote.who(at: s, myNames: ["alex kim"]) == "Sam Rivera")
}

@Test("A winner needs eight seconds and more than sixty percent")
func winnerNeedsEightSecondsAndSixtyPercent() {
    #expect(CallAppVote.winner(["Sam": 7.9]) == nil)
    #expect(CallAppVote.winner(["Sam": 9, "Priya": 7]) == nil)
    #expect(CallAppVote.winner(["Sam": 9, "Priya": 5]) == "Sam")
}

@Test("Everyone but me, once, in the order first seen; a later me marks them out of the earlier ones")
func othersJoinedExcludesMe() {
    let samples = [
        sample(0, participants: ["Alex Kim (me)", "Sam Rivera", "Priya Shah"]),
        sample(1, participants: ["Sam Rivera", "sam rivera", "Jordan Lee"]),
        sample(2, participants: ["Alex Kim (me)"], me: "Alex Kim (me)"),
    ]
    #expect(CallAppVote.othersJoined(samples, myNames: []) == ["Sam Rivera", "Priya Shah", "Jordan Lee"])
    #expect(CallAppVote.othersJoined(samples, myNames: ["Priya Shah"]) == ["Sam Rivera", "Jordan Lee"])
}
