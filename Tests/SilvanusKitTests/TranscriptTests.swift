import Foundation
import Testing
@testable import SilvanusKit

func testWords(_ text: String, from start: TimeInterval, step: TimeInterval = 0.4) -> [Word] {
    text.split(separator: " ").enumerated().map { i, w in
        Word(text: String(w), start: start + Double(i) * step, end: start + Double(i) * step + 0.3)
    }
}

@Test("Clock formats times", arguments: [(0.0, "00:00"), (252.9, "04:12"), (3725, "1:02:05")])
func clock(_ seconds: TimeInterval, text: String) {
    #expect(Clock.text(seconds) == text)
}

@Test("Word pieces join into words")
func wordPieces() {
    let tokens: [(text: String, start: TimeInterval, end: TimeInterval, confidence: Float)] = [
        ("▁Pur", 0.0, 0.2, 0.9), ("ple", 0.2, 0.4, 0.6), ("▁Fox", 0.5, 0.7, 0.95), (".", 0.7, 0.75, 0.99),
    ]
    let w = TranscriptBuilder.words(fromTokens: tokens, offset: 10)
    #expect(w.map(\.text) == ["Purple", "Fox."])
    #expect(w[0].start == 10 && w[0].end == 10.4)
    #expect(w[0].confidence == 0.6)
    let digits: [(text: String, start: TimeInterval, end: TimeInterval, confidence: Float)] = [
        ("▁in", 0, 0.2, 1), ("27", 0.2, 0.4, 1), ("▁min", 0.5, 0.6, 1), ("utes", 0.6, 0.7, 1),
    ]
    #expect(TranscriptBuilder.words(fromTokens: digits).map(\.text) == ["in", "27", "minutes"])
}

@Test("A bare space piece starts the next word, and a short pause inside a word keeps it whole")
func wordPiecesFromARealCall() {
    typealias Token = (text: String, start: TimeInterval, end: TimeInterval, confidence: Float)
    // The speech model sends a lone space before some words: "the" + " " + "es" "p" "res" "so".
    let spaced: [Token] = [(" the", 0, 0.08, 1), (" ", 0.08, 0.16, 1), ("es", 0.16, 0.24, 1), ("p", 0.24, 0.32, 1),
                           ("res", 0.32, 0.4, 1), ("so", 0.4, 0.48, 1), (" ", 0.5, 0.58, 1), ("vers", 0.58, 0.7, 1),
                           ("us", 0.7, 0.8, 1), ("▁", 0.8, 0.85, 1), ("tea", 0.85, 1, 1)]
    #expect(TranscriptBuilder.words(fromTokens: spaced).map(\.text) == ["the", "espresso", "versus", "tea"])
    // Pieces of one word 0.32 s apart stay one word; a long pause still starts a new one.
    let paused: [Token] = [(" really", 0, 0.32, 1), (" f", 0.32, 0.64, 1), ("ar", 0.96, 1.28, 1), (" with", 1.28, 1.6, 1),
                           ("out", 3, 3.2, 1)]
    #expect(TranscriptBuilder.words(fromTokens: paused).map(\.text) == ["really", "far", "with", "out"])
}

@Test("A pause starts a new line")
func linesSplitOnPause() {
    let w = testWords("one two three", from: 0) + testWords("four five", from: 5)
    let lines = TranscriptBuilder.lines(w, side: .me)
    #expect(lines.map(\.text) == ["one two three", "four five"])
}

@Test("Mic lines that repeat the call audio are removed, my own lines stay")
func echoFilter() {
    let them = testWords("so the hero would be the svg and the patterns are blocks", from: 10)
    let bleed = testWords("the hero would be the svg and the patterns", from: 10.2)
    let mine = testWords("that works can we keep it small", from: 20)
    let t = TranscriptBuilder.build(me: bleed + mine, them: them, engine: "test")
    #expect(t.removedEcho.map(\.text) == ["the hero would be the svg and the patterns"])
    #expect(t.lines.map(\.side) == [.them, .me])
    #expect(t.lines.last?.text == "that works can we keep it small")
}

@Test("The same words far apart in time are not echo")
func echoNeedsNearbyTime() {
    let them = testWords("we should ship it on thursday", from: 10)
    let mine = testWords("we should ship it on thursday", from: 300)
    #expect(TranscriptBuilder.build(me: mine, them: them, engine: "test").removedEcho.isEmpty)
}

@Test("Transcript Markdown names each side")
func transcriptMarkdown() {
    let t = Transcript(lines: [TranscriptLine(side: .me, words: testWords("hi there", from: 3)),
                               TranscriptLine(side: .them, words: testWords("hello", from: 65))], engine: "test")
    #expect(t.markdown(me: "Sam Rivera") == "[00:03] **Sam Rivera:** hi there\n\n[01:05] **Them:** hello")
}
