import Foundation
import Testing
@testable import SilvanusKit

@Suite("Calendar rules") struct CalendarRulesTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-11-10 10:00 UTC.
    private let ten = Date(timeIntervalSince1970: 1_794_304_800)

    private func event(_ title: String, at offset: TimeInterval, minutes: Double = 30, link: String? = nil,
                       allDay: Bool = false, declined: Bool = false) -> CalendarEvent {
        CalendarEvent(id: title, title: title, start: ten.addingTimeInterval(offset), end: ten.addingTimeInterval(offset + minutes * 60),
                      isAllDay: allDay, declined: declined, link: link.flatMap(URL.init(string:)))
    }

    @Test("A recording belongs to the event that's on when it starts, or starts within 10 minutes")
    func eventAtStart() {
        let events = [event("Acme kickoff", at: 0), event("Design review", at: 3_600)]
        #expect(CalendarRules.event(at: ten.addingTimeInterval(120), in: events)?.title == "Acme kickoff")
        #expect(CalendarRules.event(at: ten.addingTimeInterval(3_600 - 300), in: events)?.title == "Design review")
        #expect(CalendarRules.event(at: ten.addingTimeInterval(1_800), in: events) == nil)
        #expect(CalendarRules.event(at: ten.addingTimeInterval(-900), in: events) == nil)
    }

    @Test("A recording a few minutes off the event's start still takes the event, and its meeting links back")
    func fewMinutesOff() {
        let kickoff = CalendarEvent(id: "kickoff", title: "Acme kickoff", start: ten, end: ten.addingTimeInterval(1_800),
                                    people: [CalendarPerson(name: "Sam Rivera", address: "sam.rivera@acme.test"),
                                             CalendarPerson(name: "Priya Shah")])
        for offset in [-9.5 * 60, -60, 0, 7 * 60, 29 * 60] as [TimeInterval] {
            let start = ten.addingTimeInterval(offset)
            #expect(CalendarRules.event(at: start, in: [kickoff])?.attendees == ["Sam Rivera", "Priya Shah"], "\(offset)")
            let made = Meeting(info: MeetingInfo(id: "made", title: "Acme kickoff", start: start))
            #expect(CalendarRules.meeting(for: kickoff, in: [made])?.id == "made", "\(offset)")
        }
        // More than 10 minutes early, or after the event ends, is a different recording.
        for offset in [-11 * 60, 30 * 60] as [TimeInterval] {
            #expect(CalendarRules.event(at: ten.addingTimeInterval(offset), in: [kickoff]) == nil, "\(offset)")
        }
    }

    @Test("With two events at once, the one with a call link wins")
    func linkWins() {
        let events = [event("Focus time", at: 0, minutes: 120), event("Acme kickoff", at: -600, minutes: 60, link: "https://meet.google.com/abc-defg-hij")]
        #expect(CalendarRules.event(at: ten.addingTimeInterval(60), in: events)?.title == "Acme kickoff")
    }

    @Test("All-day and declined events never name a recording")
    func skipped() {
        let events = [event("Company holiday", at: -36_000, minutes: 1_440, allDay: true), event("Optional sync", at: 0, declined: true)]
        #expect(CalendarRules.event(at: ten, in: events) == nil)
    }

    @Test("Coming up is today and the next six days, in time order, without declined, all-day, or finished events")
    func comingUp() {
        let events = [
            event("Earlier standup", at: -7_200),
            event("Design review", at: 3_600),
            event("Acme kickoff", at: -600, minutes: 60),
            event("Declined", at: 7_200, declined: true),
            event("Holiday", at: 0, minutes: 1_440, allDay: true),
            event("Tomorrow sync", at: 86_400),
            event("Later this week", at: 86_400 * 3),
            event("Last day", at: 86_400 * 6),
            event("Next week", at: 86_400 * 7),
        ]
        let days = CalendarRules.comingUp(events, now: ten, calendar: calendar)
        #expect(days.count == 7)
        #expect(days[0].isToday && days.dropFirst().allSatisfy { !$0.isToday })
        #expect(days[0].events.map(\.title) == ["Acme kickoff", "Design review"])
        #expect(days[1].events.map(\.title) == ["Tomorrow sync"])
        #expect(days[3].events.map(\.title) == ["Later this week"])
        #expect(days[6].events.map(\.title) == ["Last day"])
        #expect(!days.flatMap(\.events).map(\.title).contains("Next week"))
        #expect(CalendarRules.isNow(days[0].events[0], now: ten))
        #expect(!CalendarRules.isNow(days[0].events[1], now: ten))
    }

    @Test("The week spans seven calendar days across a daylight saving change")
    func daylightSaving() {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        // Friday 2026-10-30 09:00 in New York; clocks go back on Sunday 2026-11-01.
        let friday = newYork.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 9))!
        let thursdayNight = newYork.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 23))!
        let nextFriday = newYork.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 0, minute: 30))!
        let events = [
            CalendarEvent(id: "late", title: "Late call", start: thursdayNight, end: thursdayNight.addingTimeInterval(1_800)),
            CalendarEvent(id: "next", title: "Next week", start: nextFriday, end: nextFriday.addingTimeInterval(1_800)),
        ]
        let days = CalendarRules.comingUp(events, now: friday, calendar: newYork)
        #expect(days.map { newYork.component(.day, from: $0.date) } == [30, 31, 1, 2, 3, 4, 5])
        #expect(days[6].events.map(\.title) == ["Late call"])
        #expect(!days.flatMap(\.events).map(\.title).contains("Next week"))
    }

    /// A week of days from today, with `counts[i]` events on day i.
    private func week(_ counts: [Int]) -> [CalendarRules.Day] {
        counts.enumerated().map { offset, count in
            let day = ten.addingTimeInterval(Double(offset) * 86_400)
            return CalendarRules.Day(date: day, isToday: offset == 0,
                                     events: (0..<count).map { event("Day \(offset) #\($0)", at: Double(offset) * 86_400 + Double($0) * 3_600) })
        }
    }

    @Test("The week folds at about six events, by whole days, and leaves out empty days after today")
    func weekFolds() {
        let days = week([2, 0, 3, 2, 0, 1, 4])
        let folded = CalendarRules.week(days, expanded: false)
        #expect(folded.days.map(\.events.count) == [2, 3])
        #expect(folded.hidden == 7)
        let open = CalendarRules.week(days, expanded: true)
        #expect(open.days.map(\.events.count) == [2, 3, 2, 1, 4])
        #expect(open.hidden == 0)
    }

    @Test("An empty today still shows, and a quiet week shows every day with events")
    func quietWeek() {
        let folded = CalendarRules.week(week([0, 0, 1, 0, 2, 0, 0]), expanded: false)
        #expect(folded.days.map(\.events.count) == [0, 1, 2])
        #expect(folded.days[0].isToday)
        #expect(folded.hidden == 0)
        let empty = CalendarRules.week(week([0, 0, 0, 0, 0, 0, 0]), expanded: false)
        #expect(empty.days.count == 1 && empty.days[0].isToday && empty.hidden == 0)
    }

    @Test("A busy today and the next day with events always show, past the fold")
    func busyDays() {
        let folded = CalendarRules.week(week([8, 0, 5, 1]), expanded: false)
        #expect(folded.days.map(\.events.count) == [8, 5])
        #expect(folded.hidden == 1)
        let busyTomorrow = CalendarRules.week(week([0, 9, 1]), expanded: false)
        #expect(busyTomorrow.days.map(\.events.count) == [0, 9])
        #expect(busyTomorrow.hidden == 1)
    }

    @Test("Join links are found in the event's text, on the call services' own domains only")
    func joinLinks() {
        #expect(CalendarRules.joinLink(in: [nil, "Room 4", "Join: https://acme.zoom.us/j/123456789?pwd=abc"])?.host() == "acme.zoom.us")
        #expect(CalendarRules.joinLink(in: ["https://example.com/agenda and https://meet.google.com/abc-defg-hij"])?.host() == "meet.google.com")
        #expect(CalendarRules.joinLink(in: ["https://zoom.us.example.com/j/1", "http://zoom.us/j/1", "https://notzoom.us/j/1"]) == nil)
        #expect(CalendarRules.isCallLink(URL(string: "https://teams.microsoft.com/l/meetup-join/abc")!))
    }

    @Test("An event's meeting is the one with its title that started during it")
    func meetingForEvent() {
        let kickoff = event("Acme kickoff", at: 0)
        let made = Meeting(info: MeetingInfo(id: "made", title: "Acme kickoff", start: ten.addingTimeInterval(-120)))
        let old = Meeting(info: MeetingInfo(id: "old", title: "Acme kickoff", start: ten.addingTimeInterval(-86_400 * 7)))
        #expect(CalendarRules.meeting(for: kickoff, in: [old, made])?.id == "made")
        #expect(CalendarRules.meeting(for: kickoff, in: [old]) == nil)
    }

    @Test("My address is the one on nearly every meeting with others")
    func ownAddress() {
        let me = "sam.rivera@acme.test"
        let weeks: [[String]] = [[me, "priya@acme.test"], [me, "jordan@acme.test", "priya@acme.test"],
                                 ["Sam.Rivera@acme.test", "lee@acme.test"], [me, "ana@acme.test"]]
        #expect(CalendarRules.ownAddress(attendeesByEvent: weeks) == me)
        // A meeting I'm not on still leaves me as most of them.
        #expect(CalendarRules.ownAddress(attendeesByEvent: weeks + [["priya@acme.test", "jordan@acme.test"]]) == me)
        // Too few meetings, or nobody on most of them: no guess.
        #expect(CalendarRules.ownAddress(attendeesByEvent: Array(weeks.prefix(2))) == nil)
        #expect(CalendarRules.ownAddress(attendeesByEvent: [["a@x.test", "b@x.test"], ["c@x.test", "d@x.test"],
                                                            ["e@x.test", "f@x.test"]]) == nil)
        // Meetings with nobody else don't count.
        #expect(CalendarRules.ownAddress(attendeesByEvent: [[me], [me], ["priya@acme.test"]]) == nil)
        // One-on-ones with the same person: either could be me, so no guess.
        let oneOnOnes = Array(repeating: [me, "priya@acme.test"], count: 4)
        #expect(CalendarRules.ownAddress(attendeesByEvent: oneOnOnes) == nil)
        #expect(CalendarRules.ownAddress(attendeesByEvent: oneOnOnes + [[me, "jordan@acme.test"]]) == me)
    }
}
