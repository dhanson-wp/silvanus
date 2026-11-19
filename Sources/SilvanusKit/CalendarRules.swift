import Foundation

/// Someone invited to an event: their name (or address, when the calendar has no name)
/// and their email address when the calendar has one.
public struct CalendarPerson: Equatable, Hashable, Sendable {
    public var name: String
    public var address: String?

    public init(name: String, address: String? = nil) {
        self.name = name
        self.address = address
    }
}

/// One event from the Mac's calendars, as much of it as Silvanus uses. Read-only.
public struct CalendarEvent: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    /// The other people invited, in the calendar's order.
    public var people: [CalendarPerson]
    /// The other people invited, by name.
    public var attendees: [String] { people.map(\.name) }
    public var isAllDay: Bool
    /// True when I declined it.
    public var declined: Bool
    /// The call's link, when it's a Zoom, Meet, or Teams link.
    public var link: URL?

    /// `attendees` are names with no addresses; `people` wins when both are given.
    public init(id: String, title: String, start: Date, end: Date, attendees: [String] = [], people: [CalendarPerson]? = nil,
                isAllDay: Bool = false, declined: Bool = false, link: URL? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.people = people ?? attendees.map { CalendarPerson(name: $0) }
        self.isAllDay = isAllDay
        self.declined = declined
        self.link = link
    }
}

/// The rules for the calendar connection: which event a recording belongs to, what
/// Coming up shows, and which links Join may open.
public enum CalendarRules {
    /// A recording may start this long before its event does.
    public static let early: TimeInterval = 10 * 60

    /// The hosts Join opens: the call services' own domains, and nothing else.
    static let callHosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com"]

    /// The first Zoom, Meet, or Teams link in an event's URL, location, or notes.
    public static func joinLink(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, range: range) {
                if let url = match.url, isCallLink(url) { return url }
            }
        }
        return nil
    }

    /// True for an https link on one of the call services' own domains.
    public static func isCallLink(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased() else { return false }
        return callHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The event a recording that starts at `date` belongs to: one that's on then, or
    /// starts within 10 minutes. All-day and declined events never match. With several,
    /// one with a call link wins, then the one that started last.
    public static func event(at date: Date, in events: [CalendarEvent]) -> CalendarEvent? {
        events.filter { !$0.isAllDay && !$0.declined && $0.start.addingTimeInterval(-early) <= date && date < $0.end }
            .sorted { a, b in
                if (a.link != nil) != (b.link != nil) { return a.link != nil }
                return a.start > b.start
            }
            .first
    }

    /// A day on the Coming up card.
    public struct Day: Equatable, Identifiable, Sendable {
        public var date: Date
        public var isToday: Bool
        public var events: [CalendarEvent]

        public var id: Date { date }
    }

    /// How many days Coming up covers: today and the next six.
    public static let comingUpDays = 7

    /// Today and the next six days, each with its events in time order. Declined and
    /// all-day events are left out, and so are today's events that have already ended.
    public static func comingUp(_ events: [CalendarEvent], now: Date, calendar: Calendar = .current,
                                days: Int = comingUpDays) -> [Day] {
        let today = calendar.startOfDay(for: now)
        return (0..<max(days, 1)).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let shown = events.filter { !$0.isAllDay && !$0.declined && $0.start >= day && $0.start < next && $0.end > now }
                .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            return Day(date: day, isToday: offset == 0, events: shown)
        }
    }

    /// About how many events Coming up shows before Show more: what fits the default window.
    public static let comingUpFold = 6

    /// The days Coming up shows, and how many events wait behind Show more. Today always
    /// shows, empty or not; later days only when they have events. Days are never split:
    /// whole days are added while the events shown stay within `limit`, and the first day
    /// with events after today always shows. `expanded` (Show more) shows every day with events.
    public static func week(_ days: [Day], expanded: Bool, limit: Int = comingUpFold) -> (days: [Day], hidden: Int) {
        let kept = days.filter { $0.isToday || !$0.events.isEmpty }
        if expanded { return (kept, 0) }
        var shown: [Day] = []
        var count = 0
        for day in kept {
            let fits = count + day.events.count <= limit
            // Today, and the first later day with events, show even when they're busy.
            let always = day.isToday || !shown.contains { !$0.isToday }
            guard fits || always else { break }
            shown.append(day)
            count += day.events.count
        }
        let hidden = kept.dropFirst(shown.count).reduce(0) { $0 + $1.events.count }
        return (shown, hidden)
    }

    /// True while the event is on.
    public static func isNow(_ event: CalendarEvent, now: Date) -> Bool {
        event.start <= now && now < event.end
    }

    /// The meeting already made for this event, if any: same title, started from 10
    /// minutes before the event until its end.
    public static func meeting(for event: CalendarEvent, in meetings: [Meeting]) -> Meeting? {
        meetings.first {
            $0.info.title == event.title && $0.info.start >= event.start.addingTimeInterval(-early) && $0.info.start < event.end
        }
    }

    /// The user's own address, guessed from their calendar: the one address on at least
    /// four in five of their meetings with others (three or more of them). Nil when no
    /// address is that common, or when two are equally common (a run of one-on-ones with
    /// the same person can't say which of the two is the user). `attendeesByEvent` holds
    /// each event's attendee addresses.
    public static func ownAddress(attendeesByEvent: [[String]]) -> String? {
        let meetings = attendeesByEvent.map { Set($0.map { $0.lowercased() }) }.filter { $0.count >= 2 }
        guard meetings.count >= 3 else { return nil }
        var counts: [String: Int] = [:]
        for meeting in meetings { for address in meeting { counts[address, default: 0] += 1 } }
        let ranked = counts.sorted { $0.value > $1.value }
        guard let best = ranked.first, best.value * 5 >= meetings.count * 4,
              ranked.dropFirst().first?.value != best.value else { return nil }
        return best.key
    }
}
