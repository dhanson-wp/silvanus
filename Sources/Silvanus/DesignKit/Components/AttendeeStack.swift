import AppKit
import SilvanusKit
import SwiftUI

/// The people invited to a Coming up event, as overlapping circles: up to four, or three
/// and a "+N" for the rest (`Avatars.split`). Each circle is the person's Contacts photo, or
/// their initials on one of the avatar colors. Hovering a circle names that person; hovering
/// "+N" names the rest. VoiceOver reads the whole list once.
///
///   ( SR )( PS )( JL )( +2 )     24 across, each 20 after the last, a 1.5 ring in the card's color
struct AttendeeStack: View {
    let people: [CalendarPerson]
    var photo: (CalendarPerson) -> NSImage? = { _ in nil }

    var body: some View {
        let split = Avatars.split(people.count)
        let shown = Array(people.prefix(split.shown))
        let rest = Array(people.dropFirst(split.shown))
        HStack(spacing: Metric.avatarStep - Metric.avatarSize) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                AvatarCircle(person: person, photo: photo(person))
                    .help(person.name)
                    // The first person sits on top, each next one tucked behind.
                    .zIndex(Double(shown.count - index))
            }
            if split.extra > 0 {
                Text("+\(split.extra)")
                    .kitType(.avatar)
                    .foregroundStyle(Ink.textSecondary)
                    .frame(width: Metric.avatarSize, height: Metric.avatarSize)
                    .background(Ink.controlHover, in: Circle())
                    .overlay(Circle().strokeBorder(Ink.divider, lineWidth: Metric.comingUpBorder))
                    .help(Avatars.names(rest))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("With \(Avatars.names(people))")
    }
}

/// One attendee's circle: their photo, or their initials on their avatar color.
private struct AvatarCircle: View {
    let person: CalendarPerson
    let photo: NSImage?

    var body: some View {
        let style = Ink.avatars[Avatars.style(for: person, styles: Ink.avatars.count)]
        ZStack {
            if let photo {
                Image(nsImage: photo)
                    .resizable()
                    .scaledToFill()
            } else {
                style.ground
                Text(Avatars.initials(person.name))
                    .kitType(.avatar)
                    .foregroundStyle(style.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(width: Metric.avatarSize, height: Metric.avatarSize)
        .clipShape(Circle())
        // The ring keeps overlapping circles apart; it's the card's color, so it reads as a gap.
        .overlay(Circle().strokeBorder(Ink.canvas, lineWidth: Metric.avatarRing))
    }
}
