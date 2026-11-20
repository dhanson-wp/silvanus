import Foundation

/// A meeting's written summary: what the local model is asked, what's kept of its
/// answer, and how a new answer meets a `summary.md` that already has something in it.
public enum Summaries {
    public static let system = """
        You write a short summary of a meeting from its transcript, for someone who was there. \
        Use only what was said. Never invent a name, number, date, or decision. The request says who is who.

        Answer in Markdown with these sections, in this order, and nothing else:

        ## Overview
        Two or three sentences on what the meeting was about and where it ended up.

        ## Decisions
        - One line per decision that was made.

        ## Open questions
        - One line per question left unanswered.

        Leave out Decisions or Open questions when there were none. Don't list to-dos: they're kept elsewhere. \
        Keep every line short and plain.
        """

    /// The request: who is who, the user's own notes when there are any, and the transcript.
    public static func request(transcript: String, notes: String = "", speakers: Todos.Speakers = Todos.Speakers()) -> String {
        var intro = speakers.intro(reading: "summary")
        intro.append("Name someone only when the transcript makes clear who it was; otherwise say \"\(speakers.fallback)\".")
        return Todos.body(intro: intro, transcript: transcript, notes: notes)
    }

    /// The summary in the model's answer: from its first heading on, without code fences
    /// or a closing remark after a blank line that isn't part of a section. Empty when the
    /// answer has no heading.
    public static func parse(_ answer: String) -> String {
        var lines = answer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        lines.removeAll { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
        guard let first = lines.firstIndex(where: { $0.hasPrefix("## ") }) else { return "" }
        let text = lines[first...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "" : text + "\n"
    }

    /// What `summary.md` becomes when the model writes a summary.
    /// - `existing`: the file now. `written`: what the model wrote last time.
    /// An empty file gets the summary. A file that starts with the last answer has that
    /// part replaced. Anything else (an imported summary) is kept, under the new one.
    public static func merge(existing: String, written: String, generated: String) -> String {
        let old = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = written.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = generated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty else { return existing }
        if old.isEmpty { return new + "\n" }
        let rest = !last.isEmpty && old.hasPrefix(last)
            ? String(old.dropFirst(last.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            : old
        return rest.isEmpty ? new + "\n" : new + "\n\n" + rest + "\n"
    }
}

/// After a call, the to-dos and the summary in one request: the transcript is the longest
/// part of either request, so the model reads it once instead of twice. Writing either
/// one on its own (the Meeting menu) still asks `Todos` or `Summaries` alone.
public enum TodosAndSummary {
    public static let system = """
        You read a meeting transcript and write two things for someone who was there: \
        the to-dos people committed to, and a short summary. Use only what was said. \
        Never invent a to-do, name, number, date, or decision.

        Answer in Markdown with these sections, in this order, and nothing else:

        ## To-dos
        - [ ] Owner: what they will do, with the deadline if one was said

        ## Overview
        Two or three sentences on what the meeting was about and where it ended up.

        ## Decisions
        - One line per decision that was made.

        ## Open questions
        - One line per question left unanswered.

        A to-do is something a person said they will do after the meeting, or was asked to do and agreed to. \
        Ideas, opinions, and things already done are not to-dos. Write each to-do once, short and specific. \
        If there are no to-dos, write NONE under To-dos. \
        Leave out Decisions or Open questions when there were none. Don't repeat the to-dos in the other sections. \
        The request says who is who in the transcript. Name a person only as it says, and only \
        when the transcript makes clear who it was. Keep every line short and plain.
        """

    /// The request: who is who, the user's own notes when there are any, and the transcript.
    public static func request(transcript: String, notes: String = "", speakers: Todos.Speakers = Todos.Speakers()) -> String {
        var intro = speakers.intro(reading: "page")
        intro.append("Write \"\(speakers.me)\" as the owner of \(speakers.name.isEmpty ? "the reader" : speakers.name)'s own to-dos. "
            + "Give a to-do to anyone else by name only when the transcript makes clear who will do it; "
            + "otherwise write \"\(speakers.fallback)\" as its owner.")
        return Todos.body(intro: intro, transcript: transcript, notes: notes)
    }

    /// The answer split in two: the to-dos (`Todos.parse` of the To-dos section) and the
    /// summary (`Summaries.parse` of everything after it). Nil when the answer has no
    /// summary heading, so nothing is saved from an answer that went wrong.
    public static func parse(_ answer: String) -> (todos: [String], summary: String)? {
        let lines = answer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let isTodoHeading = { (line: String) in
            line.hasPrefix("## ") && line.dropFirst(3).lowercased().filter(\.isLetter).hasPrefix("todo")
        }
        let todoStart = lines.firstIndex(where: isTodoHeading)
        let summaryStart = lines.indices.first { index in
            lines[index].hasPrefix("## ") && !isTodoHeading(lines[index]) && index > (todoStart ?? -1)
        }
        guard let summaryStart else { return nil }
        let summary = Summaries.parse(lines[summaryStart...].joined(separator: "\n"))
        guard !summary.isEmpty else { return nil }
        let todoLines = lines[(todoStart.map { $0 + 1 } ?? 0)..<summaryStart]
        return (Todos.parse(todoLines.joined(separator: "\n")), summary)
    }
}
