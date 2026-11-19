import Foundation

/// Who the user is: their name and their own email addresses. Settings > General shows
/// both; the transcript leaves the addresses off the call side, and the model that writes
/// to-dos and summaries is told the name.
public enum Identity {
    /// The addresses in what was typed in Settings: split on commas, semicolons, spaces,
    /// or new lines, lowercased, each once, in order. Words without an @ are dropped.
    public static func addresses(in text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { ",; \n\t".contains($0) })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'")).lowercased() }
            .filter { address in
                guard let at = address.firstIndex(of: "@"), at != address.startIndex,
                      address.index(after: at) != address.endIndex else { return false }
                return seen.insert(address).inserted
            }
    }

    /// The addresses as Settings shows them: sorted, separated by commas.
    public static func text(_ addresses: Set<String>) -> String {
        addresses.sorted().joined(separator: ", ")
    }

    /// The user's own address, guessed from the meetings in the library: the address on
    /// nearly every meeting that lists addresses (`CalendarRules.ownAddress`). Every meeting
    /// in the library is one the user was at, so their address is the one they all share.
    /// Attendees given by name only don't count. Only worth asking while no own address is
    /// known: once one is, new meetings leave it off their attendees, and a colleague who's
    /// on most of them could look like the user.
    public static func ownAddress(in meetings: [MeetingInfo]) -> String? {
        CalendarRules.ownAddress(attendeesByEvent: meetings.map { info in
            info.attendees.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.contains(" ") && $0.contains("@") }
        })
    }
}
