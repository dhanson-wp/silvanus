import Testing
@testable import SilvanusKit

@Suite("Avatars") struct AvatarsTests {
    @Test("Up to four people get circles; past that, three and a +N")
    func split() {
        #expect(Avatars.split(0) == (0, 0))
        #expect(Avatars.split(1) == (1, 0))
        #expect(Avatars.split(4) == (4, 0))
        #expect(Avatars.split(5) == (3, 2))
        #expect(Avatars.split(12) == (3, 9))
        #expect(Avatars.split(-1) == (0, 0))
    }

    @Test("Initials come from the first and last words, or an address's name part")
    func initials() {
        #expect(Avatars.initials("Sam Rivera") == "SR")
        #expect(Avatars.initials("Priya") == "P")
        #expect(Avatars.initials("  jordan   van der lee ") == "JL")
        #expect(Avatars.initials("jordan.lee@acme.test") == "JL")
        #expect(Avatars.initials("sam_rivera-ops@acme.test") == "SO")
        #expect(Avatars.initials("ops@acme.test") == "O")
        #expect(Avatars.initials("Sam Rivera (Acme)") == "SR")
        #expect(Avatars.initials("Élodie Martin") == "ÉM")
        #expect(Avatars.initials("Rivera, Sam") == "SR")
        #expect(Avatars.initials("Rivera, Sam (Acme)") == "SR")
        #expect(Avatars.initials("+1 555 0100") == "?")
        #expect(Avatars.initials("") == "?")
    }

    @Test("A person's color is the same every time, keyed on their address")
    func style() {
        let sam = CalendarPerson(name: "Sam Rivera", address: "sam@acme.test")
        let samAgain = CalendarPerson(name: "Sam R.", address: "SAM@acme.test")
        #expect(Avatars.style(for: sam, styles: 3) == Avatars.style(for: samAgain, styles: 3))
        #expect((0..<3).contains(Avatars.style(for: CalendarPerson(name: "Priya Shah"), styles: 3)))
        #expect(Avatars.style(for: sam, styles: 0) == 0)
        // Three made-up people don't all land on one color.
        let styles = Set(["Sam Rivera", "Priya Shah", "Jordan Lee", "Alex Kim"].map { Avatars.style(for: CalendarPerson(name: $0), styles: 3) })
        #expect(styles.count > 1)
    }

    @Test("Names read as a list")
    func names() {
        let people = ["Sam Rivera", "Priya Shah", "Jordan Lee"].map { CalendarPerson(name: $0) }
        #expect(Avatars.names([]) == "")
        #expect(Avatars.names(Array(people.prefix(1))) == "Sam Rivera")
        #expect(Avatars.names(Array(people.prefix(2))) == "Sam Rivera and Priya Shah")
        #expect(Avatars.names(people) == "Sam Rivera, Priya Shah, and Jordan Lee")
    }
}
