import Foundation

/// How the Transcript view groups a transcript: one block per turn, under one speaker label.
public enum TranscriptLayout {
    /// Words below this confidence get the dotted underline.
    public static let lowConfidence: Float = 0.6

    /// One speaker's turn: consecutive lines from one side, merged under one label.
    public struct Block: Equatable, Identifiable, Sendable {
        /// The block's place in the transcript, from 0.
        public var id: Int
        public var side: Side
        public var speaker: String
        public var words: [Word]
        /// Where this block's first word sits among every word of the transcript, so a
        /// word is named by one number across blocks.
        public var firstWord: Int
        /// The call voice's key ("s2"), for its color and Rename; nil for the mic side and an
        /// unsplit call side. Voices named the same share the first one's key.
        public var key: String? = nil

        public var start: TimeInterval { words.first?.start ?? 0 }
        public var text: String { words.map(\.text).joined(separator: " ") }
    }

    /// The transcript's paragraphs: one block per paragraph (`paragraphs(_:)`), under its
    /// side's name. `me` and `them` are the names shown for the two sides. Lines with no
    /// words are skipped. `speakers` names the call voices by key (`VoiceNames`).
    public static func blocks(_ t: Transcript, me: String, them: String = "Them",
                              speakers: [String: String] = [:]) -> [Block] {
        var blocks: [Block] = []
        var count = 0
        for paragraph in paragraphs(t.lines, speakers: speakers) {
            blocks.append(Block(id: blocks.count, side: paragraph.side, speaker: VoiceNames.label(for: paragraph, speakers: speakers, me: me, them: them),
                                words: paragraph.words, firstWord: count, key: paragraph.side == .them ? paragraph.speaker : nil))
            count += paragraph.words.count
        }
        return blocks
    }

    /// Every word in the blocks, in order: index `firstWord + i` is a block's word `i`.
    public static func words(_ blocks: [Block]) -> [Word] {
        blocks.flatMap(\.words)
    }

    public static func isLowConfidence(_ word: Word) -> Bool {
        word.confidence < lowConfidence
    }

    /// The transcript's length: where its last word ends.
    public static func duration(_ t: Transcript) -> TimeInterval {
        t.lines.reduce(0) { max($0, $1.end) }
    }
}

extension TranscriptLayout {
    /// A pause longer than this between one side's lines starts a new paragraph.
    public static let paragraphPause: TimeInterval = 8
    /// A paragraph that has run this long ends at its next line.
    public static let paragraphLength: TimeInterval = 60

    /// A line this short from one side ("Yeah.", "Um", "Sorry. Go on.") said over the other
    /// side (it starts before their last word ends, or cuts into their sentence) doesn't
    /// break up their paragraph.
    public static let interjection = 3

    /// The lines as paragraphs, for the Transcript page and `transcript.md`: one voice's
    /// consecutive lines join while the pause between them is short (`paragraphPause`),
    /// so a turn reads as one paragraph, not a row of fragments ("So", "Let me"). A
    /// paragraph that has run a minute ends at its next line, so a long turn still breaks
    /// up. A short line from the other side said over a paragraph (`interjection`) waits,
    /// and follows the paragraph once it ends; a short reply between sentences stays put. Lines with no words
    /// are skipped; no word is lost, and each keeps its time.
    public static func paragraphs(_ lines: [TranscriptLine], speakers: [String: String] = [:]) -> [TranscriptLine] {
        // Two voices named the same are one speaker: they take the first key that has the name.
        var first: [String: String] = [:]
        for key in speakers.keys.sorted(by: { (VoiceNames.ordinal($0) ?? .max, $0) < (VoiceNames.ordinal($1) ?? .max, $1) }) {
            if let name = speakers[key], first[name] == nil { first[name] = key }
        }
        let lines = lines.filter { !$0.words.isEmpty }.map { line -> TranscriptLine in
            guard line.side == .them, let key = line.speaker, let name = speakers[key], let one = first[name], one != key else { return line }
            var same = line
            same.speaker = one
            return same
        }
        // Two voices are two speakers, even on one side.
        func sameVoice(_ a: TranscriptLine, _ b: TranscriptLine) -> Bool { a.side == b.side && a.speaker == b.speaker }
        func joins(_ line: TranscriptLine, _ paragraph: TranscriptLine) -> Bool {
            sameVoice(paragraph, line) && line.start - paragraph.end <= paragraphPause
                && paragraph.end - paragraph.start < paragraphLength
        }
        var out: [TranscriptLine] = []
        var held: [TranscriptLine] = []
        func add(_ line: TranscriptLine) {
            if let last = out.last, joins(line, last) { out[out.count - 1].words += line.words } else { out.append(line) }
        }
        func flush() {
            let waiting = held
            held = []
            for line in waiting { add(line) }
        }
        for (index, line) in lines.enumerated() {
            if let last = out.last, !sameVoice(last, line), line.words.count <= interjection,
               line.start < last.end || !(last.words.last?.text.last.map { ".?!".contains($0) } ?? false),
               let next = lines[(index + 1)...].first(where: { sameVoice($0, last) || $0.words.count > interjection }),
               sameVoice(next, last), joins(next, last) {
                held.append(line)
                continue
            }
            if let last = out.last, joins(line, last) {
                out[out.count - 1].words += line.words
            } else {
                flush()
                add(line)
            }
        }
        flush()
        return out
    }
}

extension TranscriptLayout {
    /// The word being said at `time`: the last word that starts at or before it. Nil before
    /// the first word. The words must be sorted by start (as `words(_:)` returns them).
    public static func wordIndex(at time: TimeInterval, in words: [Word]) -> Int? {
        var low = 0, high = words.count
        while low < high {
            let mid = (low + high) / 2
            if words[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// How much speech each of `slices` equal slices of the transcript holds, from 0 (none)
    /// to 1 (words the whole time). The player strip draws it until audio levels are wired.
    public static func activity(_ t: Transcript, slices: Int) -> [Double] {
        guard slices > 0 else { return [] }
        var levels = [Double](repeating: 0, count: slices)
        let length = duration(t)
        guard length > 0 else { return levels }
        let slice = length / Double(slices)
        for line in t.lines {
            for word in line.words where word.end > word.start {
                var i = max(0, min(slices - 1, Int(word.start / slice)))
                while i < slices {
                    let from = Double(i) * slice, to = from + slice
                    let covered = min(word.end, to) - max(word.start, from)
                    if covered > 0 { levels[i] += covered / slice }
                    if word.end <= to { break }
                    i += 1
                }
            }
        }
        return levels.map { min(1, $0) }
    }
}

extension TranscriptLayout {
    /// The link scheme of a word in a paragraph: `silvanus-word:<index>`.
    public static let linkScheme = "silvanus-word"

    /// A block's paragraph: each word and the space after it is one link to the word's index
    /// in the whole transcript (`firstWord + i`), so a click anywhere up to the next word
    /// picks that word. `style` styles the word itself (not its space), given its index.
    public static func paragraph(_ block: Block,
                                 style: (Int, Word, inout AttributedString) -> Void = { _, _, _ in }) -> AttributedString {
        var out = AttributedString()
        for (i, word) in block.words.enumerated() {
            let index = block.firstWord + i
            let link = URL(string: "\(linkScheme):\(index)")
            var run = AttributedString(word.text)
            style(index, word, &run)
            run.link = link
            out.append(run)
            if i < block.words.count - 1 {
                var space = AttributedString(" ")
                space.link = link
                out.append(space)
            }
        }
        return out
    }

    /// The word index in a paragraph's link, or nil for any other link.
    public static func wordIndex(link url: URL) -> Int? {
        guard url.scheme == linkScheme else { return nil }
        return Int(url.absoluteString.dropFirst(linkScheme.count + 1))
    }
}

/// The names the transcript shows for its two sides.
public enum SpeakerNames {
    /// What the call side is called when it isn't one known person.
    public static let them = "Them"

    /// The meeting's own names win (`speakers["me"]`, `speakers["them"]`, when not blank).
    /// Otherwise the mic side is `defaultMe`, and the call side is named only when exactly
    /// one other person is on the invite ("Priya Natarajan"); with several, or nobody, it's
    /// "Them": the invite says who was asked, not who came or who spoke. `ownAddresses`
    /// and `myName` are the user's (Settings > General), so they're never on the call side.
    public static func resolve(info: MeetingInfo, defaultMe: String, ownAddresses: Set<String> = [],
                               myName: String = "") -> (me: String, them: String) {
        func name(_ key: Side) -> String? {
            let value = info.speakers[key.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? nil : value
        }
        let me = name(.me) ?? defaultMe
        let them = name(.them) ?? onlyOther(info.attendees, me: [me, myName], ownAddresses: ownAddresses) ?? Self.them
        return (me, them)
    }

    /// The one other person on the invite, by name; nil when there are several, or nobody.
    public static func onlyOther(_ attendees: [String], me: [String], ownAddresses: Set<String> = []) -> String? {
        let people = others(attendees, me: me, ownAddresses: ownAddresses)
        return people.count == 1 ? people[0] : nil
    }

    /// The attendees other than the user, by name, each once. The user is any of
    /// `ownAddresses`, a name in `me`, or the name an own address spells
    /// ("sam.rivera@…" is "Sam Rivera").
    public static func others(_ attendees: [String], me: [String], ownAddresses: Set<String> = []) -> [String] {
        let own = Set(ownAddresses.map { $0.lowercased() })
        let myKeys = Set((me + ownAddresses.map(personName)).map(key).filter { !$0.isEmpty })
        var seen = Set<String>()
        var names: [String] = []
        for attendee in attendees {
            let raw = attendee.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, !own.contains(raw.lowercased()) else { continue }
            let name = personName(raw)
            let k = key(name)
            guard !k.isEmpty, !myKeys.contains(k), seen.insert(k).inserted else { continue }
            names.append(name)
        }
        return names
    }

    /// A person's name from a calendar attendee: the name itself, or for an email address,
    /// its part before the @ in words ("priya.natarajan@…" is "Priya Natarajan").
    public static func personName(_ attendee: String) -> String {
        let value = attendee.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = value.firstIndex(of: "@") else { return value }
        let words = value[..<at].split(whereSeparator: { ".-_+".contains($0) || $0.isNumber })
        let name = words.map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ")
        return name.isEmpty ? value : name
    }

    /// Letters only, lowercased: "Sam Rivera" and "sam.rivera" match.
    private static func key(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) }.map(Character.init))
    }
}
