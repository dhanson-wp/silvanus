import Foundation

/// Bringing a past meeting's files up to today's speaker names: `transcript.md` is
/// written again from `transcript.json`, and to-dos owned by a side's old name move to
/// its new one. Nothing else in `todo.md` changes, so ticks and edits are kept.
public enum Relabel {
    /// The name `transcript.md` gave each side, read against the transcript it was written
    /// from: one entry per line (before paragraphs) or per paragraph. A side that went by
    /// more than one name, or a file that doesn't line up with the transcript, gives nothing.
    public static func labels(markdown: String, transcript: Transcript) -> [Side: String] {
        let found = speakers(in: markdown)
        let withWords = transcript.lines.filter { !$0.words.isEmpty }
        let sides: [Side]
        if found.count == withWords.count {
            sides = withWords.map(\.side)
        } else if found.count == TranscriptLayout.paragraphs(transcript.lines).count {
            sides = TranscriptLayout.paragraphs(transcript.lines).map(\.side)
        } else {
            return [:]
        }
        var names: [Side: Set<String>] = [:]
        for (side, name) in zip(sides, found) { names[side, default: []].insert(name) }
        return names.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    /// The speaker of each entry in `transcript.md`, in order: `[04:12] **Sam Rivera:** text`.
    static func speakers(in markdown: String) -> [String] {
        markdown.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.hasPrefix("["), let close = line.range(of: "] **"),
                  let end = line.range(of: ":** ", range: close.upperBound..<line.endIndex)
                    ?? line.range(of: ":**", range: close.upperBound..<line.endIndex) else { return nil }
            return String(line[close.upperBound..<end.lowerBound])
        }
    }

    /// The old name to the new, for each side whose name changed.
    public static func renames(old: [Side: String], new: (me: String, them: String)) -> [String: String] {
        var out: [String: String] = [:]
        if let me = old[.me], me != new.me { out[me] = new.me }
        if let them = old[.them], them != new.them, out[them] == nil { out[them] = new.them }
        return out
    }

    /// `todo` with each to-do whose owner is an old name owned by the new one instead:
    /// `- [x] Priya, Jordan, and 3 others: send the plan` becomes `- [x] Them: send the plan`.
    /// Its box, its words, and every other line stay as they are.
    public static func todo(_ todo: String, renames: [String: String]) -> String {
        guard !renames.isEmpty else { return todo }
        return todo.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let text = String(line)
            for mark in ["- [ ] ", "- [x] ", "- [X] ", "* [ ] ", "* [x] "] {
                guard let box = text.range(of: mark), text[..<box.lowerBound].allSatisfy(\.isWhitespace) else { continue }
                let rest = text[box.upperBound...]
                guard let colon = rest.range(of: ": "), let new = renames[String(rest[..<colon.lowerBound])] else { return text }
                return String(text[..<box.upperBound]) + new + String(rest[colon.lowerBound...])
            }
            return text
        }.joined(separator: "\n")
    }

    /// What one meeting's files become, or nil for a file that stays as it is.
    public struct Change: Equatable, Sendable {
        public var transcript: String?
        public var todo: String?
        public var written: String?
        public var renames: [String: String]

        public var isEmpty: Bool { transcript == nil && todo == nil && written == nil }
    }

    /// The new `transcript.md` (from `transcript`, under `names`), and `todo.md` and the
    /// model's last list (`written`) with owners renamed, for a meeting whose files are
    /// `markdown` and `todo` now.
    public static func change(markdown: String, todo: String, written: String, transcript: Transcript,
                              names: (me: String, them: String), speakers: [String: String] = [:]) -> Change {
        let body = transcript.markdown(me: names.me, them: names.them, speakers: speakers)
        let fresh = body.isEmpty ? "" : body + "\n"
        // A voice's own name ("Sam Rivera", "Speaker 2") is never a side's name to move.
        let voiceLabels = Set(speakers.values).union(transcript.lines.compactMap { $0.speaker }.map { "Speaker \(VoiceNames.ordinal($0) ?? 1)" })
        let renames = renames(old: labels(markdown: markdown, transcript: transcript), new: names)
            .filter { !voiceLabels.contains($0.key) }
        let newTodo = Self.todo(todo, renames: renames), newWritten = Self.todo(written, renames: renames)
        return Change(transcript: fresh == markdown ? nil : fresh, todo: newTodo == todo ? nil : newTodo,
                      written: newWritten == written ? nil : newWritten, renames: renames)
    }
}
