// Adapted from Yogurt (github.com/FrigadeHQ/yogurt), MIT License.
import Foundation

/// One element of a call app's Accessibility tree, as a later step copies it out of the
/// window: role, subrole, description, title, value, identifier, and the page's CSS classes.
public struct AXNode: Codable, Equatable, Sendable {
    public var role: String
    public var subrole: String?
    public var description: String?
    public var title: String?
    public var value: String?
    public var identifier: String?
    public var classes: [String]
    public var children: [AXNode]

    public init(role: String, subrole: String? = nil, description: String? = nil, title: String? = nil,
                value: String? = nil, identifier: String? = nil, classes: [String] = [],
                children: [AXNode] = []) {
        self.role = role
        self.subrole = subrole
        self.description = description
        self.title = title
        self.value = value
        self.identifier = identifier
        self.classes = classes
        self.children = children
    }
}

/// A window of a call app: its title, its identifier, and its tree.
public struct CallAppWindow: Codable, Equatable, Sendable {
    public var title: String?
    public var identifier: String?
    public var tree: AXNode

    public init(title: String?, identifier: String?, tree: AXNode) {
        self.title = title
        self.identifier = identifier
        self.tree = tree
    }
}

/// What a call app's window shows right now: who is marked as talking, everyone it shows,
/// and which of them is the person using this Mac.
public struct CallAppReading: Equatable, Sendable {
    public var speaking: [String]
    public var participants: [String]
    public var me: String?

    public init(speaking: [String] = [], participants: [String] = [], me: String? = nil) {
        self.speaking = speaking
        self.participants = participants
        self.me = me
    }
}

/// The two call apps whose windows are read: the Zoom app, and Meet in a browser.
public enum CallAppKind: String, Codable, Sendable {
    case zoom, meet

    /// The kind a running app's bundle id stands for, or nil when it isn't read.
    public static func kind(bundleID: String) -> CallAppKind? {
        switch bundleID {
        case "us.zoom.xos": .zoom
        case "com.google.Chrome", "company.thebrowser.Browser", "com.brave.Browser",
             "com.microsoft.edgemac": .meet
        default: nil
        }
    }
}

/// Reads who is in a call and who is talking from a call app's Accessibility tree. Every
/// rule fails towards reading nothing, so a changed app means an unnamed voice, never a
/// wrong name. Pure: it never touches Accessibility itself.
public enum CallAppTree {
    /// Meet marks the talking tile with a CSS class, a build name Google changes between
    /// releases. It sits on one tile and moves to whoever talks. When it is gone, nobody is
    /// marked.
    public static var meetTalkingClasses: [String] { ["v5h6Xc"] }

    /// What the call app shows right now.
    public static func read(_ windows: [CallAppWindow], kind: CallAppKind) -> CallAppReading {
        switch kind {
        case .zoom: readZoom(windows)
        case .meet: readMeet(windows)
        }
    }

    /// Whether a window of the call app is the call (or its floating video window), as
    /// opposed to the app's home, chat, or a browser tab that isn't Meet.
    public static func isCallWindow(title: String?, identifier: String?, kind: CallAppKind) -> Bool {
        switch kind {
        case .zoom:
            let title = title ?? "", identifier = identifier ?? ""
            // While the person shares their screen Zoom hides the meeting window and shows
            // its floating video window, which still shows the tiles and who is talking.
            return identifier.hasPrefix("zm.meeting") || title.hasPrefix("Zoom Meeting")
                || title.hasPrefix("Zoom Webinar") || title == "zoom floating video window"
        case .meet:
            return isMeetTitle(title)
        }
    }

    /// "Sam Rivera, Computer audio unmuted, Video off, Active speaker" gives Sam Rivera and
    /// that they're talking. Nil when the text isn't a tile.
    public static func zoomTile(_ description: String) -> (name: String, talking: Bool)? {
        guard let t = parseZoomTile(description) else { return nil }
        return (t.name, t.talking)
    }

    /// The tile with whether its name carries Zoom's "me" tag: the person using this Mac.
    private static func parseZoomTile(_ description: String) -> (name: String, talking: Bool, me: Bool)? {
        var fields = nfkc(description).replacingOccurrences(of: "、", with: ",")
            .split(separator: ",", omittingEmptySubsequences: false)
            .map { String($0).trimmingLeadingSpaces() }
        var talking = false, known = false
        while fields.count > 1 {
            let f = low(fields[fields.count - 1])
            if f == activeSpeaker {
                talking = true
                known = true
            } else if audioStates.contains(f) {
                known = true
            } else if matches(otherStatus, f) {
                // Other things Zoom appends say nothing about who it is.
            } else {
                break
            }
            fields.removeLast()
        }
        let raw = fields.joined(separator: ", ")
        guard known, let name = cleanZoom(raw) else { return nil }
        return (name, talking, tagsOf(raw).contains("me"))
    }

    // MARK: Zoom
    //
    // Each video tile is an AXTabGroup described "Name, Computer audio unmuted, Video off",
    // with ", Active speaker" at the end on the person talking (Zoom marks someone only with
    // three or more in the call). The participants panel, when open, is an AXOutline
    // "Participants list" with rows "Name (me)", "Name (Host)". The small floating window
    // says "Talking: Name". Zoom's English strings only.

    private static let activeSpeaker = "active speaker"
    private static let audioStates: Set<String> = ["computer audio unmuted", "computer audio muted"]
    private static let talkingLabel = "Talking"
    private static let participantsList = "participants list"
    private static let otherStatus = #"^(video (on|off)|no audio|telephone.*|screen sharing.*|pinned|spotlighted)$"#
    private static let tag = #"me|host|co-host|guest|interpreter|participant id: [^),]*"#
    private static let tagSuffix = #"\s*[(（]\s*(?:\#(tag))(?:\s*[,，、]\s*(?:\#(tag)))*\s*[)）]\s*$"#

    private static func readZoom(_ windows: [CallAppWindow]) -> CallAppReading {
        var speaking: [String] = [], participants: [String] = []
        var me: String?
        for window in windows {
            walk(window.tree) { n, up in
                if n.role == "AXTabGroup", let words = n.description ?? n.title,
                   let tile = parseZoomTile(words) {
                    participants.append(tile.name)
                    if tile.me { me = tile.name }
                    if tile.talking { speaking.append(tile.name) }
                }
                // The floating window's "Talking: Name".
                if n.role == "AXStaticText" {
                    for raw in [n.value, n.title] {
                        guard let raw else { continue }
                        let v = nfkc(raw)
                        guard v.hasPrefix(talkingLabel) else { continue }
                        var rest = String(v.dropFirst(talkingLabel.count)).trimmingLeadingSpaces()
                        guard rest.hasPrefix(":") || rest.hasPrefix("：") else { continue }
                        rest.removeFirst()
                        if let name = cleanZoom(rest) { speaking.append(name) }
                    }
                }
                // A row of the participants list: its first text is the name, "(me)" on the
                // person using this Mac.
                if n.role == "AXRow",
                   up.contains(where: { $0.role == "AXOutline" && low($0.description ?? $0.title ?? "") == participantsList }) {
                    var text: String?
                    walk(n) { x, _ in
                        if text == nil, x.role == "AXStaticText" { text = x.value ?? x.title }
                    }
                    guard let text, let name = cleanZoom(text) else { return }
                    participants.append(name)
                    if tagsOf(text).contains("me") { me = name }
                }
            }
        }
        return CallAppReading(speaking: uniq(speaking), participants: uniq(participants), me: me)
    }

    /// Zoom's own tags after a name, alone or together ("(Host, me)"): never part of it.
    private static func cleanZoom(_ raw: String) -> String? {
        var name = nfkc(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        while let r = name.range(of: tagSuffix, options: [.regularExpression, .caseInsensitive]) {
            name.removeSubrange(r)
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name.lowercased().hasPrefix("participants (") ? nil : name
    }

    /// "Alex Kim (Host, me)" gives host, me.
    private static func tagsOf(_ raw: String) -> [String] {
        var out: [String] = []
        var name = nfkc(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        while let r = name.range(of: tagSuffix, options: [.regularExpression, .caseInsensitive]) {
            let inner = name[r].trimmingCharacters(in: CharacterSet(charactersIn: " ()（）"))
            out += inner.split(whereSeparator: { ",，、".contains($0) }).map { low(String($0)) }
            name.removeSubrange(r.lowerBound...)
        }
        return out
    }

    // MARK: Meet
    //
    // Meet marks nobody as talking in words. Each tile shows the person's name as text, and
    // the talking tile gets a CSS class, which the browser's tree carries. A tile is the
    // element seven levels above a name's text, holding just that one name.

    private static let tileUp = 7
    /// Text in Meet's window that is never a person: times, the meeting code, chat.
    private static let notAName = #"^\d{1,2}[:.]\d{2}(\s?[AP]M)?$|^[a-z]{3}-[a-z]{4}-[a-z]{3}$|says in chat|^(AM|PM)$|^\d+$"#
    /// Meet's own words that stand alone like a name.
    private static let meetWords: Set<String> = ["meet", "reframe", "captions", "chat", "people", "activities",
                                                 "host controls", "present", "raise hand", "reactions",
                                                 "recaptcha", "upgrade"]
    /// The chat panel: its messages stand alone like names.
    private static let meetChat = #"\b(chat|messages?)\b"#
    /// The window and page carry the meeting's name ("Weekly chat"): only what's inside them
    /// is checked for the chat panel.
    private static let meetPage: Set<String> = ["AXWindow", "AXWebArea"]
    /// Lowercase words that sit inside real names.
    private static let particles: Set<String> = ["de", "del", "della", "der", "den", "di", "da", "das", "do", "dos",
                                                 "du", "la", "le", "van", "von", "ter", "ten", "y", "e", "bin",
                                                 "binti", "al", "el", "ibn", "zu"]
    /// A toast, banner or other live area: Meet's messages, never a tile.
    private static let live: Set<String> = ["AXApplicationAlert", "AXApplicationStatus", "AXApplicationLog",
                                            "AXApplicationTimer", "AXApplicationMarquee"]

    private static func isMeetTitle(_ title: String?) -> Bool {
        guard let title else { return false }
        return title.range(of: #"\bMeet\b"#, options: .regularExpression) != nil
    }

    private static func isLive(_ n: AXNode) -> Bool {
        live.contains(n.role) || (n.subrole.map(live.contains) ?? false)
    }

    /// A tile's name, or nil for anything else Meet writes in a box of its own: sentences
    /// from toasts and the lobby, times and dates, a shared tab's title, and control labels.
    /// A name has no digits and no sentence ending, at most five words, and in a name of
    /// several words every word starts with a capital letter (or is a particle like "de").
    /// Getting a person wrong means an unnamed voice, never another name.
    private static func meetName(_ text: String) -> String? {
        var name = nfkc(text)
        if let r = name.range(of: #"\s*\((presenting|presentation|you)[^)]*\)\s*$"#,
                              options: [.regularExpression, .caseInsensitive]) {
            name.removeSubrange(r)
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2, name.count <= 60, name.range(of: #"\p{L}"#, options: .regularExpression) != nil,
              !matches(notAName, name) else { return nil }
        if name.range(of: #"\d|[?!…:/⌘]|\.\.|\s[-–—|]\s"#, options: .regularExpression) != nil
            || meetWords.contains(low(name)) { return nil }
        let words = name.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        // Initials end with a period ("Jr."); a sentence does too.
        if name.hasSuffix("."), let last = words.last, last.dropLast().count > 2 { return nil }
        if words.count > 5 { return nil }
        if words.count > 1, words.contains(where: { $0.first?.isLowercase == true && !particles.contains($0) }) {
            return nil
        }
        return name
    }

    private static func readMeet(_ windows: [CallAppWindow]) -> CallAppReading {
        let marks = Set(meetTalkingClasses)
        // The names under each tile, in the order the tiles are first seen.
        var order: [[Int]] = []
        var groups: [[Int]: (tile: AXNode, names: [String])] = [:]
        for (w, window) in windows.enumerated() {
            if let title = window.title, !isMeetTitle(title) { continue }
            let skip = Set((window.title ?? "").components(separatedBy: " - ").map(low))
            walk(window.tree) { n, up, path in
                guard n.role == "AXStaticText", up.count >= tileUp, !up.contains(where: isLive),
                      !up.contains(where: { !meetPage.contains($0.role) && matches(meetChat, $0.description ?? $0.title ?? "", caseInsensitive: true) })
                else { return }
                guard let text = n.value ?? n.title, let name = meetName(text), !skip.contains(low(name)) else { return }
                let rootDepth = up.count - tileUp
                let key = [w] + Array(path.prefix(rootDepth))
                if groups[key] == nil {
                    order.append(key)
                    groups[key] = (up[rootDepth], [])
                }
                groups[key]!.names.append(name)
            }
        }
        var speaking: [String] = [], participants: [String] = []
        var me: String?
        for key in order {
            guard let (tile, names) = groups[key] else { continue }
            let one = uniq(names)
            guard one.count == 1 else { continue }
            participants.append(one[0])
            // Meet labels the person's own tile "You".
            if low(one[0]) == "you" { me = one[0] }
            var talking = false
            walk(tile) { x, _ in
                if x.classes.contains(where: marks.contains) { talking = true }
            }
            if talking { speaking.append(one[0]) }
        }
        return CallAppReading(speaking: uniq(speaking), participants: uniq(participants), me: me)
    }

    // MARK: Helpers

    private static func nfkc(_ s: String) -> String { s.precomposedStringWithCompatibilityMapping }

    private static func low(_ s: String) -> String {
        nfkc(s).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ pattern: String, _ s: String, caseInsensitive: Bool = true) -> Bool {
        var options: String.CompareOptions = [.regularExpression]
        if caseInsensitive { options.insert(.caseInsensitive) }
        return s.range(of: pattern, options: options) != nil
    }

    /// Distinct names, ignoring case, in the order first seen (the last spelling wins).
    private static func uniq(_ names: [String]) -> [String] {
        var order: [String] = [], spelled: [String: String] = [:]
        for n in names {
            let k = n.lowercased()
            if spelled[k] == nil { order.append(k) }
            spelled[k] = n
        }
        return order.map { spelled[$0]! }
    }

    /// Visits every element, with the elements above it.
    private static func walk(_ n: AXNode, _ visit: (AXNode, [AXNode]) -> Void) {
        walk(n) { node, up, _ in visit(node, up) }
    }

    /// Visits every element, with the elements above it and its path of child indexes.
    private static func walk(_ n: AXNode, up: [AXNode] = [], path: [Int] = [],
                             _ visit: (AXNode, [AXNode], [Int]) -> Void) {
        visit(n, up, path)
        for (i, child) in n.children.enumerated() {
            walk(child, up: up + [n], path: path + [i], visit)
        }
    }
}

private extension String {
    func trimmingLeadingSpaces() -> String {
        String(drop(while: { $0.isWhitespace }))
    }
}
