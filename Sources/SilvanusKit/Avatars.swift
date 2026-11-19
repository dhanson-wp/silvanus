import Foundation

/// The rules for the attendee circles on a Coming up event: how many show, the "+N"
/// after them, each person's initials, and which of the avatar colors they get.
public enum Avatars {
    /// At most this many circles, counting the "+N" one.
    public static let maxCircles = 4

    /// How many people get their own circle, and the number on the "+N" circle after them
    /// (0 for none). Up to `max` people all show; past that, `max - 1` show and the rest
    /// are counted, so the stack is never wider than `max` circles.
    public static func split(_ count: Int, max: Int = maxCircles) -> (shown: Int, extra: Int) {
        let count = Swift.max(count, 0)
        let max = Swift.max(max, 1)
        if count <= max { return (count, 0) }
        return (max - 1, count - (max - 1))
    }

    /// Up to two initials: the first letters of the first and last words of a name ("Sam
    /// Rivera" is SR, "Priya" is P). An address uses the part before the @, split at dots,
    /// dashes, and underscores ("jordan.lee@acme.test" is JL). Uppercased; "?" for a name
    /// with no letters. A trailing "(Acme)" is left out, and "Rivera, Sam" is SR.
    public static func initials(_ name: String) -> String {
        // "(Acme)" after a name is the company, not part of the name.
        var text = name.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("@"), !text.contains(" ") {
            text = String(text.prefix { $0 != "@" }).replacingOccurrences(of: "[._-]+", with: " ", options: .regularExpression)
        }
        // "Rivera, Sam", as Exchange and Outlook send names, is Sam Rivera.
        let parts = text.split(separator: ",", omittingEmptySubsequences: true)
        if parts.count == 2 { text = "\(parts[1]) \(parts[0])" }
        // Each word's first letter: words with none ("+1", "–") are skipped.
        let words = text.split(whereSeparator: \.isWhitespace).compactMap { word in word.first { $0.isLetter } }
        guard let first = words.first else { return "?" }
        let last = words.count > 1 ? words.last : nil
        return (String(first) + (last.map(String.init) ?? "")).uppercased()
    }

    /// Which of `styles` avatar colors a person gets: the same every launch and on every
    /// Mac, from their address when there is one, else their name. (Swift's `hashValue`
    /// changes every launch, so it isn't used.)
    public static func style(for person: CalendarPerson, styles: Int) -> Int {
        guard styles > 0 else { return 0 }
        let key = (person.address ?? person.name).lowercased()
        let sum = key.unicodeScalars.reduce(UInt64(0)) { ($0 &* 31) &+ UInt64($1.value) }
        return Int(sum % UInt64(styles))
    }

    /// What VoiceOver and the hover tip say for a stack: "Sam Rivera, Priya Shah, and Jordan Lee".
    public static func names(_ people: [CalendarPerson]) -> String {
        let names = people.map(\.name)
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + ", and " + names[names.count - 1]
        }
    }
}
