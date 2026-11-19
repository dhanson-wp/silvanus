import Foundation
import SilvanusKit

/// Writes a meeting's to-do list: asks a model for the to-dos in the transcript and
/// saves them to `todo.md`, keeping what the user changed (`Todos.merge`).
enum TodoWriter {
    /// Asks a model: the system text, then the request. The local model by default;
    /// a connector to another model would be another one of these.
    typealias Ask = (_ system: String, _ user: String) async throws -> String

    /// Returns the list as saved, or nil when the meeting has no transcript to read. The
    /// request says who is who (`AppDefaults.speakers`); `me` names the mic side.
    @discardableResult
    static func write(id: String, library: MeetingLibrary, me: String = AppDefaults.meName, ask: Ask) async throws -> String? {
        guard let meeting = library.meeting(id: id), !meeting.transcriptMarkdown.isEmpty else { return nil }
        let speakers = AppDefaults.speakers(meeting.info, me: me, transcript: library.readTranscript(id: id))
        let answer = try await ask(Todos.system, Todos.request(transcript: meeting.transcriptMarkdown, notes: meeting.notes,
                                                               speakers: speakers))
        return try save(Todos.parse(answer), id: id, library: library)
    }

    /// Saves the model's to-dos, merged with the list as it is now.
    static func save(_ generated: [String], id: String, library: MeetingLibrary) throws -> String {
        // Read again: the list may have been edited while the model was writing.
        let merged = Todos.merge(existing: library.readTodo(id: id) ?? "", written: library.readWrittenTodo(id: id),
                                 generated: generated)
        let written = generated.isEmpty ? Todos.none + "\n" : generated.joined(separator: "\n") + "\n"
        try library.saveTodo(merged, written: written, for: id)
        return merged
    }
}

/// Writes a meeting's summary: asks a model to summarize the transcript and saves it to
/// `summary.md`, above anything that was there before (`Summaries.merge`).
enum SummaryWriter {
    /// Returns the summary file as saved, or nil when the meeting has no transcript to read.
    @discardableResult
    static func write(id: String, library: MeetingLibrary, me: String = AppDefaults.meName,
                      ask: TodoWriter.Ask) async throws -> String? {
        guard let meeting = library.meeting(id: id), !meeting.transcriptMarkdown.isEmpty else { return nil }
        let speakers = AppDefaults.speakers(meeting.info, me: me, transcript: library.readTranscript(id: id))
        let answer = try await ask(Summaries.system, Summaries.request(transcript: meeting.transcriptMarkdown, notes: meeting.notes,
                                                                       speakers: speakers))
        let generated = Summaries.parse(answer)
        guard !generated.isEmpty else { throw LocalModelError.failed("writing the summary") }
        return try save(generated, id: id, library: library)
    }

    /// Saves the model's summary above what `summary.md` already has.
    static func save(_ generated: String, id: String, library: MeetingLibrary) throws -> String {
        let merged = Summaries.merge(existing: library.readSummary(id: id) ?? "", written: library.readWrittenSummary(id: id),
                                     generated: generated)
        try library.saveSummary(merged, written: generated, for: id)
        return merged
    }
}

/// After a call: the to-dos and the summary from one request (`TodosAndSummary`), so the
/// model reads the transcript once. Saved the same way as either one on its own.
enum AfterCallWriter {
    /// Returns both files as saved, or nil when the meeting has no transcript to read.
    @discardableResult
    static func write(id: String, library: MeetingLibrary, me: String = AppDefaults.meName,
                      ask: TodoWriter.Ask) async throws -> (todo: String, summary: String)? {
        guard let meeting = library.meeting(id: id), !meeting.transcriptMarkdown.isEmpty else { return nil }
        let speakers = AppDefaults.speakers(meeting.info, me: me, transcript: library.readTranscript(id: id))
        let answer = try await ask(TodosAndSummary.system,
                                   TodosAndSummary.request(transcript: meeting.transcriptMarkdown, notes: meeting.notes,
                                                           speakers: speakers))
        guard let parsed = TodosAndSummary.parse(answer) else { throw LocalModelError.failed("writing the to-dos and summary") }
        let todo = try TodoWriter.save(parsed.todos, id: id, library: library)
        let summary = try SummaryWriter.save(parsed.summary, id: id, library: library)
        return (todo, summary)
    }
}
