import Foundation
import Testing
@testable import SilvanusKit

private func node(_ role: String, subrole: String? = nil, description: String? = nil, title: String? = nil,
                  value: String? = nil, classes: [String] = [], _ children: [AXNode] = []) -> AXNode {
    AXNode(role: role, subrole: subrole, description: description, title: title, value: value,
           identifier: nil, classes: classes, children: children)
}

private func zoomWindow(_ children: [AXNode]) -> CallAppWindow {
    CallAppWindow(title: "Zoom Meeting", identifier: "zm.meeting", tree: node("AXWindow", children))
}

/// A Meet tile: the tile element, six wrappers, then the name's text (the tile is 7 levels above it).
private func meetTile(_ name: String, classes: [String] = []) -> AXNode {
    var inner = node("AXStaticText", value: name)
    for _ in 0..<6 { inner = node("AXGroup", [inner]) }
    return node("AXGroup", classes: classes, [inner])
}

private func meetWindow(_ children: [AXNode]) -> CallAppWindow {
    CallAppWindow(title: "Meet - Acme kickoff", identifier: nil,
                  tree: node("AXWindow", [node("AXWebArea", [node("AXGroup", children)])]))
}

@Test("A Zoom tile's description gives the name and whether they're talking")
func zoomTileParses() {
    let talking = CallAppTree.zoomTile("Sam Rivera, Computer audio unmuted, Video off, Active speaker")
    #expect(talking?.name == "Sam Rivera")
    #expect(talking?.talking == true)
    let quiet = CallAppTree.zoomTile("Priya Shah, Computer audio muted")
    #expect(quiet?.name == "Priya Shah")
    #expect(quiet?.talking == false)
    #expect(CallAppTree.zoomTile("Share Screen") == nil)
}

@Test("Zoom's own tag after a name is never part of it, and (me) says who the user is")
func zoomSelfIsMe() {
    let tiles = [
        node("AXTabGroup", description: "Alex Kim (Host, me), Computer audio muted, Video off"),
        node("AXTabGroup", description: "Sam Rivera, Computer audio unmuted, Video off, Active speaker"),
    ]
    let reading = CallAppTree.read([zoomWindow(tiles)], kind: .zoom)
    #expect(reading.me == "Alex Kim")
    #expect(reading.participants == ["Alex Kim", "Sam Rivera"])
    #expect(reading.speaking == ["Sam Rivera"])
}

@Test("The participants list names who is me")
func zoomParticipantsListMe() {
    let list = node("AXOutline", description: "Participants list", [
        node("AXRow", [node("AXStaticText", value: "Alex Kim (Host, me)")]),
        node("AXRow", [node("AXStaticText", value: "Priya Shah")]),
    ])
    let reading = CallAppTree.read([zoomWindow([list])], kind: .zoom)
    #expect(reading.me == "Alex Kim")
    #expect(reading.participants == ["Alex Kim", "Priya Shah"])
}

@Test("The floating window's Talking label names who's speaking")
func zoomFloatingTalking() {
    let reading = CallAppTree.read([zoomWindow([node("AXStaticText", value: "Talking: Priya Shah")])], kind: .zoom)
    #expect(reading.speaking == ["Priya Shah"])
}

@Test("The Meet tile carrying the talking class is who's speaking")
func meetTalkingClass() {
    let window = meetWindow([
        meetTile("Sam Rivera", classes: CallAppTree.meetTalkingClasses),
        meetTile("Priya Shah"),
    ])
    let reading = CallAppTree.read([window], kind: .meet)
    #expect(reading.speaking == ["Sam Rivera"])
    #expect(reading.participants == ["Sam Rivera", "Priya Shah"])
}

@Test("With no talking class, nobody is marked as speaking")
func meetNoClassNobodySpeaking() {
    let reading = CallAppTree.read([meetWindow([meetTile("Sam Rivera"), meetTile("Priya Shah")])], kind: .meet)
    #expect(reading.speaking == [])
    #expect(reading.participants == ["Sam Rivera", "Priya Shah"])
    #expect(reading.me == nil)
}

@Test("Meet's own tile is labelled You, and that is me")
func meetYouIsMe() {
    let reading = CallAppTree.read([meetWindow([meetTile("You"), meetTile("Sam Rivera")])], kind: .meet)
    #expect(reading.me == "You")
}

@Test("A toast and a chat message are never read as people")
func meetIgnoresToastsAndChat() {
    var toast = node("AXStaticText", value: "Jordan Lee")
    for _ in 0..<6 { toast = node("AXGroup", [toast]) }
    let toastTile = node("AXGroup", [node("AXGroup", subrole: "AXApplicationAlert", [toast])])
    var chatText = node("AXStaticText", value: "Casey Park")
    for _ in 0..<6 { chatText = node("AXGroup", [chatText]) }
    let chatTile = node("AXGroup", [node("AXGroup", description: "In-call messages chat", [chatText])])
    let reading = CallAppTree.read([meetWindow([meetTile("Sam Rivera"), toastTile, chatTile])], kind: .meet)
    #expect(reading.participants == ["Sam Rivera"])
}

@Test("A sentence or a time in a Meet window is not a name")
func meetNameRules() {
    let window = meetWindow([meetTile("Your camera is on."), meetTile("10:30 AM"), meetTile("Priya Shah")])
    #expect(CallAppTree.read([window], kind: .meet).participants == ["Priya Shah"])
}

@Test("Call windows are matched by title or identifier")
func callWindowMatch() {
    #expect(CallAppTree.isCallWindow(title: "Meet - Acme kickoff", identifier: nil, kind: .meet))
    #expect(!CallAppTree.isCallWindow(title: "Inbox", identifier: nil, kind: .meet))
    #expect(CallAppTree.isCallWindow(title: nil, identifier: "zm.meeting.123", kind: .zoom))
    #expect(CallAppTree.isCallWindow(title: "zoom floating video window", identifier: nil, kind: .zoom))
    #expect(CallAppTree.isCallWindow(title: "Zoom Meeting", identifier: nil, kind: .zoom))
    #expect(!CallAppTree.isCallWindow(title: "Zoom Workplace", identifier: nil, kind: .zoom))
}

@Test("Zoom and the browsers are told apart by bundle id")
func callAppKinds() {
    #expect(CallAppKind.kind(bundleID: "us.zoom.xos") == .zoom)
    #expect(CallAppKind.kind(bundleID: "com.google.Chrome") == .meet)
    #expect(CallAppKind.kind(bundleID: "company.thebrowser.Browser") == .meet)
    #expect(CallAppKind.kind(bundleID: "com.brave.Browser") == .meet)
    #expect(CallAppKind.kind(bundleID: "com.microsoft.edgemac") == .meet)
    #expect(CallAppKind.kind(bundleID: "com.apple.Safari") == nil)
}
