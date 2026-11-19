import Foundation
import SilvanusKit

/// Brings past meetings up to today's speaker names and paragraphs, headless.
///
///   APP_STORE=<dir> APP_RELABEL=all Silvanus        (or a meeting id)
/// writes each meeting's `transcript.md` again from its `transcript.json` (one paragraph
/// per turn, the call side named only when one other person was invited), and moves to-dos
/// owned by a side's old name to its new one in `todo.md` (`Relabel`). Ticks, edits, notes,
/// and summaries are left alone. Prints one line per meeting it changes, then a count.
/// APP_RELABEL_DRY=1 prints the same lines and writes nothing.
///
/// Who the user is comes from APP_ME_NAME (the mic side's name; default Me), APP_USER_NAME,
/// and APP_OWN_ADDRESSES (comma-separated), plus the address on nearly every meeting in the
/// folder (`Identity.ownAddress`) when none of those gives one. Refuses without APP_STORE.
enum RelabelCommand {
    static func runIfRequested() -> Int32? {
        let env = ProcessInfo.processInfo.environment
        guard let which = env["APP_RELABEL"], !which.isEmpty else { return nil }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("RELABEL refused: set APP_STORE")
            return 1
        }
        let dry = !(env["APP_RELABEL_DRY"] ?? "").isEmpty
        let library = MeetingLibrary(root: Store.root)
        let meetings = library.loadAll().meetings
        let me = env["APP_ME_NAME"].flatMap { $0.isEmpty ? nil : $0 } ?? AppDefaults.meName
        let name = env["APP_USER_NAME"] ?? AppDefaults.userName
        var own = AppDefaults.ownAddresses.union(Identity.addresses(in: env["APP_OWN_ADDRESSES"] ?? ""))
        if own.isEmpty, let guess = Identity.ownAddress(in: meetings.map(\.info)) { own.insert(guess) }
        print("RELABEL me \"\(me)\", own addresses: \(own.isEmpty ? "none" : Identity.text(own))\(dry ? " (dry run)" : "")")

        var changed = 0, failed = 0
        for meeting in meetings where which == "all" || meeting.id == which {
            guard let transcript = library.readTranscript(id: meeting.id),
                  let folder = library.notesURL(for: meeting.id)?.deletingLastPathComponent() else { continue }
            let names = SpeakerNames.resolve(info: meeting.info, defaultMe: me, ownAddresses: own, myName: name)
            let change = Relabel.change(markdown: meeting.transcriptMarkdown, todo: library.readTodo(id: meeting.id) ?? "",
                                        written: library.readWrittenTodo(id: meeting.id), transcript: transcript, names: names,
                                        speakers: meeting.info.speakers)
            guard !change.isEmpty else { continue }
            changed += 1
            let renamed = change.renames.map { "\"\($0.key)\" → \"\($0.value)\"" }.sorted().joined(separator: ", ")
            let files = [change.transcript.map { _ in "transcript.md" }, change.todo.map { _ in "todo.md" }].compactMap { $0 }
            print("RELABEL \(meeting.id) \(meeting.displayTitle): \(files.joined(separator: ", "))\(renamed.isEmpty ? "" : "; \(renamed)")")
            guard !dry else { continue }
            do {
                if let text = change.transcript {
                    try Data(text.utf8).write(to: folder.appending(path: MeetingFolder.transcript), options: .atomic)
                }
                if change.todo != nil || change.written != nil {
                    try library.saveTodo(change.todo ?? meeting.todo, written: change.written, for: meeting.id)
                }
            } catch {
                failed += 1
                print("RELABEL FAIL \(meeting.id): \(error.localizedDescription)")
            }
        }
        print("RELABEL \(dry ? "would change" : "changed") \(changed) of \(meetings.count) meetings\(failed > 0 ? ", \(failed) failed" : "")")
        return failed == 0 ? 0 : 1
    }
}
