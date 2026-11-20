// Adapted from Yogurt (github.com/FrigadeHQ/yogurt), MIT License.
import Foundation

/// One reading of the call app during a recording, `t` seconds in. `me` is the user's own tile
/// (Meet shows "You"); it never counts as a call voice.
public struct CallAppSample: Codable, Equatable, Sendable {
    public var t: TimeInterval
    public var app: String?
    public var speaking: [String]
    public var participants: [String]
    public var me: String?
    /// False: the app couldn't be read at this moment (no window, no permission).
    public var ok: Bool

    public init(t: TimeInterval, app: String? = nil, speaking: [String] = [], participants: [String] = [],
                me: String? = nil, ok: Bool = true) {
        self.t = t; self.app = app; self.speaking = speaking; self.participants = participants
        self.me = me; self.ok = ok
    }
}

/// `call-app.jsonl`: one reading per line, written as the recording goes.
public enum CallAppLog {
    /// A reading stands until the next one, but never longer than this: a stuck app never keeps naming someone.
    public static let hold: TimeInterval = 2

    /// One JSON line, no newline.
    public static func line(_ s: CallAppSample) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(s), let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Every good line; a line that isn't a reading is skipped, so one torn write loses one reading.
    public static func parse(_ text: String) -> [CallAppSample] {
        let decoder = JSONDecoder()
        return text.split(whereSeparator: \.isNewline).compactMap {
            try? decoder.decode(CallAppSample.self, from: Data($0.utf8))
        }
    }
}

/// Who a voice is, from what the call app showed while it talked.
public enum CallAppVote {
    /// A name with case, Unicode width, and whitespace folded.
    static func fold(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .lowercased()
    }

    private static func isMe(_ name: String, _ s: CallAppSample, _ myNames: [String]) -> Bool {
        let n = fold(name)
        if let me = s.me, fold(me) == n { return true }
        return myNames.contains { !$0.isEmpty && fold($0) == n }
    }

    /// Who the call side was at one reading, or nil when it can't be told: in a two-person call the
    /// other person (only with `roster`), otherwise the one non-me speaker. Without `roster` only a
    /// real speaking mark counts: with two real voices on the call side, the roster can't say which is talking.
    public static func who(at s: CallAppSample, myNames: [String], roster: Bool = true) -> String? {
        guard s.ok else { return nil }
        var seen = Set<String>()
        let people = s.participants.filter { seen.insert(fold($0)).inserted }
        // A speaker tile can name someone before the roster refreshes; that's no evidence of a two-person call.
        let speakerOutsideRoster = s.speaking.contains { !isMe($0, s, myNames) && !seen.contains(fold($0)) }
        if roster, people.count == 2, !speakerOutsideRoster {
            let mine = people.filter { isMe($0, s, myNames) }
            if mine.count == 1, let other = people.first(where: { !isMe($0, s, myNames) }) { return other }
        }
        var others: [String] = []
        for name in s.speaking where !isMe(name, s, myNames) && !others.contains(where: { fold($0) == fold(name) }) {
            others.append(name)
        }
        return others.count == 1 ? others[0] : nil
    }

    /// Seconds each name was shown over all of one voice's segments, each reading held for `CallAppLog.hold` at most.
    /// `roster` as in `who(at:myNames:roster:)`.
    public static func tally(_ segments: [VoiceSegment], samples: [CallAppSample],
                             myNames: [String], roster: Bool = true) -> [String: TimeInterval] {
        let sorted = samples.sorted { $0.t < $1.t }
        var seconds: [String: TimeInterval] = [:]
        for (i, s) in sorted.enumerated() {
            guard let name = who(at: s, myNames: myNames, roster: roster) else { continue }
            let from = s.t
            let to = min(i + 1 < sorted.count ? sorted[i + 1].t : .infinity, s.t + CallAppLog.hold)
            for seg in segments {
                let overlap = min(to, seg.end) - max(from, seg.start)
                if overlap > 0 { seconds[name, default: 0] += overlap }
            }
        }
        return seconds
    }

    /// The name with the most time, when it has at least `minSeconds` and more than `share` of all marked time.
    public static func winner(_ tally: [String: TimeInterval], minSeconds: TimeInterval = 8,
                              share: Double = 0.6) -> String? {
        let total = tally.values.reduce(0, +)
        guard let best = tally.max(by: { $0.value < $1.value }) else { return nil }
        return best.value >= minSeconds && best.value > share * total ? best.key : nil
    }

    /// Everyone seen in the call but the user, each once, in the order first seen.
    public static func othersJoined(_ samples: [CallAppSample], myNames: [String]) -> [String] {
        var order: [(key: String, name: String)] = []
        for s in samples {
            for p in s.participants where !isMe(p, s, myNames) && !order.contains(where: { $0.key == fold(p) }) {
                order.append((fold(p), p))
            }
        }
        // Someone marked "me" in a later reading is never one of the others.
        let mine = Set(samples.compactMap { $0.me.map(fold) })
        return order.filter { !mine.contains($0.key) }.map(\.name)
    }
}
