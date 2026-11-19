import Foundation

/// Where a voice's name came from.
public enum NameSource: String, Codable, Sendable { case callApp, voice, onlyOther, you }

/// What was worked out about a voice's name: where it came from, and the guess to
/// show for review when there is no sure name.
public struct VoiceNaming: Codable, Equatable, Sendable {
    public var source: NameSource?
    public var suggestion: String?

    public init(source: NameSource? = nil, suggestion: String? = nil) {
        self.source = source; self.suggestion = suggestion
    }
}

/// One voice on the call side: how long it talks, its clearest stretch to play back
/// (`sample` is `[start, end]` in seconds), and how its name was found.
public struct VoiceInfo: Codable, Equatable, Sendable {
    public var talk: TimeInterval
    public var sample: [TimeInterval]
    public var naming: VoiceNaming

    public init(talk: TimeInterval, sample: [TimeInterval], naming: VoiceNaming = VoiceNaming()) {
        self.talk = talk; self.sample = sample; self.naming = naming
    }
}

/// The label a transcript line is shown under.
public enum VoiceNames {
    /// The mic side is `me`. A call voice with a name in `speakers` has that name; one
    /// without is "Speaker N" (`ordinal`). A call line with no voice is `them`.
    public static func label(for line: TranscriptLine, speakers: [String: String], me: String, them: String) -> String {
        if line.side == .me { return me }
        guard let key = line.speaker else { return them }
        if let name = speakers[key] { return name }
        return "Speaker \(ordinal(key) ?? 1)"
    }

    /// Who speaks on the call side, for the model: the named voices, each once (by name, case
    /// folded), in order of first speech, and whether any voice shows as "Speaker N".
    public static func callSide(_ t: Transcript, speakers: [String: String]) -> (named: [String], unnamed: Bool) {
        var named: [String] = []
        var unnamed = false
        for line in t.lines.sorted(by: { $0.start < $1.start }) where line.side == .them {
            guard let key = line.speaker else { continue }
            let name = speakers[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if name.isEmpty { unnamed = true; continue }
            if !named.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { named.append(name) }
        }
        return (named, unnamed)
    }

    /// The number in a voice key: `"s3"` is 3. Nil when the key isn't an "s" and a number.
    public static func ordinal(_ key: String) -> Int? {
        guard key.first == "s" else { return nil }
        return Int(key.dropFirst())
    }
}

/// One stretch of the call audio a voice spoke, as the diarizer heard it.
public struct VoiceSegment: Codable, Equatable, Sendable {
    public var key: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(key: String, start: TimeInterval, end: TimeInterval) {
        self.key = key; self.start = start; self.end = end
    }
}

/// The rules for splitting the call side of a transcript by voice.
public enum VoiceSplit {
    /// Maps the diarizer's own speaker IDs to `s1`, `s2`… in order of each one's first speech.
    public static func keys(from segments: [(id: String, start: TimeInterval)]) -> [String: String] {
        var first: [String: (start: TimeInterval, order: Int)] = [:]
        for (i, s) in segments.enumerated() {
            if let f = first[s.id], f.start <= s.start { continue }
            first[s.id] = (s.start, first[s.id]?.order ?? i)
        }
        let ordered = first.sorted { ($0.value.start, $0.value.order) < ($1.value.start, $1.value.order) }
        return Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($1.key, "s\($0 + 1)") })
    }

    /// The voice of each word (one line's words): the key whose segments overlap it most.
    /// A word no segment covers takes the key of the nearest word that has one, else nil.
    public static func assign(_ words: [Word], to segments: [VoiceSegment]) -> [String?] {
        var keys: [String?] = words.map { w in
            var overlap: [String: TimeInterval] = [:]
            for s in segments {
                let o = min(w.end, s.end) - max(w.start, s.start)
                if o > 0 { overlap[s.key, default: 0] += o }
            }
            return overlap.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
        }
        let covered = keys
        for i in keys.indices where covered[i] == nil {
            let nearest = covered.indices.filter { covered[$0] != nil }
                .min { abs($0 - i) != abs($1 - i) ? abs($0 - i) < abs($1 - i) : $0 < $1 }
            keys[i] = nearest.flatMap { covered[$0] }
        }
        return keys
    }

    /// Folds a voice with under `minTalk` of talk into another when every one of its
    /// segments is within `gap` of a segment of one single other voice. Such a voice is a
    /// piece of that voice, not a person.
    public static func mergeFragments(_ segments: [VoiceSegment], minTalk: TimeInterval = 5, gap: TimeInterval = 1) -> [VoiceSegment] {
        var talk: [String: TimeInterval] = [:]
        for s in segments { talk[s.key, default: 0] += s.end - s.start }
        var target: [String: String] = [:]
        for (key, total) in talk where total < minTalk {
            var common: Set<String>?
            for s in segments where s.key == key {
                let near = Set(segments.filter {
                    $0.key != key && $0.start - gap <= s.end && s.start - gap <= $0.end
                }.map(\.key))
                common = common.map { $0.intersection(near) } ?? near
            }
            if let common, common.count == 1, let one = common.first { target[key] = one }
        }
        // Only into a voice that stays: a voice being merged away can't take another in.
        target = target.filter { target[$0.value] == nil }
        return segments.map { VoiceSegment(key: target[$0.key] ?? $0.key, start: $0.start, end: $0.end) }
            .sorted { $0.start < $1.start }
    }

    /// A name carries to a new voice when that voice covers more than this share of the old one's talk.
    public static let carryShare = 0.5

    /// Seconds two lists of `[start, end]` stretches share.
    public static func overlap(_ a: [[TimeInterval]], _ b: [[TimeInterval]]) -> TimeInterval {
        var total: TimeInterval = 0
        for x in a where x.count == 2 {
            for y in b where y.count == 2 {
                total += max(0, min(x[1], y[1]) - max(x[0], y[0]))
            }
        }
        return total
    }

    /// The new voice that shares the most time with an old voice's segments, and the share of the
    /// old voice's talk it covers. Nil when none overlaps it.
    public static func follow(_ old: [[TimeInterval]], into new: [String: [[TimeInterval]]]) -> (key: String, share: Double)? {
        let talk = old.filter { $0.count == 2 }.reduce(0) { $0 + max(0, $1[1] - $1[0]) }
        guard talk > 0 else { return nil }
        var best: (key: String, seconds: TimeInterval)?
        // At a tie, the voice that spoke first (the lower key).
        for key in new.keys.sorted(by: { (VoiceNames.ordinal($0) ?? .max, $0) < (VoiceNames.ordinal($1) ?? .max, $1) }) {
            let seconds = overlap(new[key] ?? [], old)
            if seconds > 0, seconds > best?.seconds ?? 0 { best = (key, seconds) }
        }
        return best.map { ($0.key, $0.seconds / talk) }
    }

    /// Names the user gave old voice keys, moved to the keys of a new split of the same audio: the
    /// new voice covering more than `carryShare` of the old voice's talk takes the name; otherwise
    /// the new voice with the most overlap gets it as a suggestion. A name that overlaps nothing is
    /// dropped. `old` and `new` are each voice's `[start, end]` segments.
    public static func carry(_ given: [String: String], old: [String: [[TimeInterval]]],
                             new: [String: [[TimeInterval]]]) -> (names: [String: String], suggestions: [String: String]) {
        var names: [String: String] = [:], suggestions: [String: String] = [:]
        for key in old.keys.sorted(by: { (VoiceNames.ordinal($0) ?? .max, $0) < (VoiceNames.ordinal($1) ?? .max, $1) }) {
            guard let name = given[key], let to = follow(old[key] ?? [], into: new), names[to.key] == nil else { continue }
            if to.share > carryShare {
                names[to.key] = name
                suggestions[to.key] = nil
            } else if suggestions[to.key] == nil {
                suggestions[to.key] = name
            }
        }
        return (names, suggestions)
    }

    /// Each voice's talk time and its sample: the 5 to 8 s window inside one segment that
    /// holds the most confident words, or the voice's longest segment when none reaches 5 s.
    /// `keys` is each of `words`' voice, in the same order.
    public static func info(_ segments: [VoiceSegment], words: [Word], keys: [String?]) -> [String: VoiceInfo] {
        var out: [String: VoiceInfo] = [:]
        for key in Set(segments.map(\.key)) {
            let mine = segments.filter { $0.key == key }.sorted { $0.start < $1.start }
            let clear = zip(words, keys).filter { $1 == key && $0.confidence >= TranscriptLayout.lowConfidence }.map(\.0)
            var best: (count: Int, window: [TimeInterval])?
            for s in mine where s.end - s.start >= 5 {
                let starts = [s.start] + clear.filter { $0.start >= s.start && $0.start < s.end }.map(\.start)
                for candidate in starts {
                    let a = max(s.start, min(candidate, s.end - 8))
                    let b = min(a + 8, s.end)
                    let count = clear.filter { $0.start >= a && $0.end <= b }.count
                    if best == nil || count > best!.count { best = (count, [a, b]) }
                }
            }
            let longest = mine.max { $0.end - $0.start < $1.end - $1.start }!
            out[key] = VoiceInfo(talk: mine.reduce(0) { $0 + $1.end - $1.start },
                                 sample: best?.window ?? [longest.start, longest.end])
        }
        return out
    }
}

extension TranscriptBuilder {
    /// Splits a built transcript's call lines by voice: a line breaks where the voice changes,
    /// keeping its words, order, and times. Mic lines and the removed echo are left alone.
    /// With no segments the transcript comes back unchanged.
    public static func withVoices(_ t: Transcript, segments: [VoiceSegment]) -> Transcript {
        guard !segments.isEmpty else { return t }
        let merged = VoiceSplit.mergeFragments(segments)
        var lines: [TranscriptLine] = []
        var allWords: [Word] = []
        var allKeys: [String?] = []
        for line in t.lines {
            guard line.side == .them else { lines.append(line); continue }
            let keys = VoiceSplit.assign(line.words, to: merged)
            allWords += line.words; allKeys += keys
            var run: [Word] = []
            var runKey: String?
            for (w, k) in zip(line.words, keys) {
                if !run.isEmpty && k != runKey {
                    lines.append(TranscriptLine(side: .them, words: run, speaker: runKey)); run = []
                }
                runKey = k; run.append(w)
            }
            if !run.isEmpty { lines.append(TranscriptLine(side: .them, words: run, speaker: runKey)) }
        }
        // At equal start times my line comes first.
        let ordered = lines.enumerated().sorted { a, b in
            if a.element.start != b.element.start { return a.element.start < b.element.start }
            if a.element.side != b.element.side { return a.element.side == .me }
            return a.offset < b.offset
        }.map(\.element)
        var out = t
        out.lines = ordered
        out.voices = VoiceSplit.info(merged, words: allWords, keys: allKeys)
        out.voiceError = nil
        return out
    }
}
