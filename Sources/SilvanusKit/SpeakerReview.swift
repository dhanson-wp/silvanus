import Foundation

/// One voice on the "N speakers need names" card.
public struct ReviewRow: Equatable, Identifiable, Sendable {
    /// The voice's key ("s2").
    public var id: String
    public var talk: TimeInterval
    public var sample: [TimeInterval]
    public var quote: String
    public var suggestions: [String]

    public init(id: String, talk: TimeInterval, sample: [TimeInterval], quote: String, suggestions: [String]) {
        self.id = id; self.talk = talk; self.sample = sample; self.quote = quote; self.suggestions = suggestions
    }
}

public enum SpeakerReview {
    public static let maxSuggestions = 6
    public static let quoteLength = 120

    private static func isNamed(_ key: String, _ speakers: [String: String]) -> Bool {
        !(speakers[key]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// The substantial voices (`SpeakerNaming.isSubstantial`) with no name, in order of first speech.
    /// None after a failed split: its voices are the last split's, kept for the next try.
    public static func rows(_ t: Transcript, speakers: [String: String], joined: [String], invitees: [String],
                            book: VoiceBook, myNames: [String]) -> [ReviewRow] {
        guard t.voiceError == nil else { return [] }
        let mine = Set(myNames.map { $0.lowercased() })
        return t.voices.keys.filter { !isNamed($0, speakers) && SpeakerNaming.isSubstantial($0, in: t.voices) }
            .sorted { (VoiceNames.ordinal($0) ?? .max, $0) < (VoiceNames.ordinal($1) ?? .max, $1) }
            .map { key in
                let info = t.voices[key]!
                var seen = Set<String>()
                let suggestions = ([info.naming.suggestion].compactMap { $0 } + joined + invitees + book.voices.map(\.name))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && !mine.contains($0.lowercased()) && seen.insert($0.lowercased()).inserted }
                let longest = t.lines.filter { $0.speaker == key }.max { $0.words.count < $1.words.count }
                return ReviewRow(id: key, talk: info.talk, sample: info.sample, quote: cut(longest?.text ?? ""),
                                 suggestions: Array(suggestions.prefix(maxSuggestions)))
            }
    }

    /// Whether any voice would be on the card.
    public static func needsNames(_ t: Transcript, speakers: [String: String]) -> Bool {
        t.voiceError == nil && t.voices.contains { !isNamed($0.key, speakers) && SpeakerNaming.isSubstantial($0.key, in: t.voices) }
    }

    /// `text` cut to 120 characters on a word boundary, with "…".
    static func cut(_ text: String) -> String {
        guard text.count > quoteLength else { return text }
        let head = String(text.prefix(quoteLength))
        let words = head.split(separator: " ", omittingEmptySubsequences: true)
        // The cut fell inside a word when the next character isn't a space: drop that word.
        let next = text[text.index(text.startIndex, offsetBy: quoteLength)]
        let kept = next == " " ? words : Array(words.dropLast())
        return (kept.isEmpty ? head : kept.joined(separator: " ")) + "…"
    }
}

/// What renaming one voice changes.
public struct RenameResult: Sendable {
    public var speakers: [String: String]
    public var transcriptMarkdown: String
    public var todo: String?
    public var writtenTodo: String?
    public var summary: String?
    public var writtenSummary: String?
    public var teach: (key: String, name: String)
    public var forget: (meetingID: String, name: String)?
}

public enum SpeakerRename {
    /// Names voice `key` `name`: sets `speakers[key]`, writes `transcript.md` again, and
    /// moves the old label ("Speaker 2" or the old name) to the new one in the to-dos
    /// (owner prefix only, so edits and ticks stay) and the summary (whole words). The
    /// summary's generated part (`writtenSummary`) is replaced where the summary still
    /// holds it unchanged; when the user has edited it away, every whole-word match in
    /// the summary is replaced, since typed text can't be told from generated.
    public static func apply(key: String, to name: String, meetingID: String, speakers: [String: String],
                             transcript: Transcript, me: String, them: String,
                             todo: String?, writtenTodo: String?, summary: String?, writtenSummary: String?) -> RenameResult {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = transcript.lines.first { $0.speaker == key } ?? TranscriptLine(side: .them, words: [], speaker: key)
        let old = VoiceNames.label(for: line, speakers: speakers, me: me, them: them)
        var out = speakers
        out[key] = new
        let body = transcript.markdown(me: me, them: them, speakers: out)
        let files = relabel(old, to: new, in: Notes(todo: todo, writtenTodo: writtenTodo, summary: summary,
                                                    writtenSummary: writtenSummary))
        return RenameResult(
            speakers: out,
            transcriptMarkdown: body.isEmpty ? "" : body + "\n",
            todo: files.todo,
            writtenTodo: files.writtenTodo,
            summary: files.summary,
            writtenSummary: files.writtenSummary,
            teach: (key, new),
            forget: speakers[key] != nil && old != new ? (meetingID, old) : nil)
    }

    /// A meeting's to-dos and summary, each with what the model last wrote; nil for a file that isn't there.
    public struct Notes: Equatable, Sendable {
        public var todo: String?
        public var writtenTodo: String?
        public var summary: String?
        public var writtenSummary: String?

        public init(todo: String?, writtenTodo: String?, summary: String?, writtenSummary: String?) {
            self.todo = todo; self.writtenTodo = writtenTodo; self.summary = summary; self.writtenSummary = writtenSummary
        }
    }

    /// The to-dos and summary with speaker label `old` moved to `new`: the to-dos' owner prefix
    /// only, so edits and ticks stay, and whole words in the summary (its generated part where
    /// the summary still holds it unchanged, else everywhere). Also for a list or summary the
    /// model wrote from the old label while the speaker was being renamed.
    public static func relabel(_ old: String, to new: String, in notes: Notes) -> Notes {
        guard old != new else { return notes }
        let renames = [old: new]
        return Notes(
            todo: notes.todo.map { Relabel.todo($0, renames: renames) },
            writtenTodo: notes.writtenTodo.map { Relabel.todo($0, renames: renames) },
            summary: notes.summary.map { text in
                if let written = notes.writtenSummary, !written.isEmpty, let range = text.range(of: written) {
                    return text.replacingCharacters(in: range, with: replaceWords(old, with: new, in: written))
                }
                return replaceWords(old, with: new, in: text)
            },
            writtenSummary: notes.writtenSummary.map { replaceWords(old, with: new, in: $0) })
    }

    /// `text` with `old` replaced by `new` where `old` isn't part of a longer word.
    static func replaceWords(_ old: String, with new: String, in text: String) -> String {
        guard !old.isEmpty,
              let regex = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: old) + "(?![\\p{L}\\p{N}])")
        else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: new))
    }
}
