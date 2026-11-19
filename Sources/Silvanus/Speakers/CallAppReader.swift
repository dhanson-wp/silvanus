// Adapted from Yogurt (github.com/FrigadeHQ/yogurt), MIT License.
import AppKit
import ApplicationServices
import SilvanusKit
import Synchronization

/// Name speakers from Zoom and Meet: while a recording runs, reads who the call app shows as
/// talking and hands one `CallAppSample` per reading to `write` (the recorder appends it to the
/// meeting's `call-app.jsonl`), timed on the recording's own clock, so a reading lines up with
/// the stitched tracks.
///
/// It reads every second, or twice as long as the last read took when that's longer, one read
/// at a time: a slow app is read less often, so the reading never takes much of the Mac. While
/// the clock is held (Pause, audio lost), or once the setting is turned off, it reads nothing.
/// A reading with no call window, without Accessibility, or cut off partway, is written as not
/// ok, so the vote never takes a gap or half a tree for evidence.
/// What the window shows is read by `CallAppTree` (SilvanusKit).
@MainActor
final class CallAppReader {
    /// Where readings come from. `live` reads the call app through Accessibility; the
    /// self-test gives a fake, so no check ever reads another app's window.
    /// One copy of the call app's call windows. `complete` is false when the copy stopped
    /// early (an Accessibility call timed out, or the element budget ran out with elements
    /// left): a cut-off tree can drop a tile, and a three-person call read as two would name
    /// the wrong person, so such a reading is written as not ok.
    struct Copy: Sendable {
        var app: String
        var kind: CallAppKind
        var windows: [CallAppWindow]
        var complete = true
    }

    struct Source {
        /// The call app's call windows now, or nil when no call window is open.
        var windows: @MainActor () async -> Copy?
        /// Whether Accessibility is allowed. Reading it never prompts.
        var trusted: @MainActor () -> Bool
    }

    static let live = Source(windows: { await CallAppAccessibility.read() },
                             trusted: { Permissions.accessibility == .allowed })
    /// Reads nothing: test, snapshot, and self-test runs, unless a check gives a fake.
    static let off = Source(windows: { nil }, trusted: { false })

    /// The shortest wait between readings.
    static let interval: TimeInterval = 1

    /// The wait before the next reading: a second, or twice the last read's time.
    static func delay(after took: TimeInterval) -> TimeInterval { max(interval, 2 * took) }

    private let source: Source
    private let clock: CaptureClock
    private let write: (CallAppSample) -> Void
    /// Whether the setting is still on, asked before every reading.
    private let enabled: () -> Bool
    /// The wall clock the recording's clock is read at. The self-test sets it.
    var now: () -> Date = Date.init
    private var task: Task<Void, Never>?
    private var stopped = false

    init(source: Source, clock: CaptureClock, enabled: @escaping () -> Bool = { true },
         write: @escaping (CallAppSample) -> Void) {
        self.source = source
        self.clock = clock
        self.enabled = enabled
        self.write = write
    }

    /// Reads now, then keeps reading until `stop`. A second start does nothing.
    func start() {
        guard task == nil, !stopped else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let took = await self?.poll() else { return }
                try? await Task.sleep(for: .seconds(Self.delay(after: took)))
            }
        }
    }

    /// Stops reading. A read in flight finishes in the call app but is never written.
    func stop() {
        stopped = true
        task?.cancel()
        task = nil
    }

    /// One reading, written unless the setting is off, the clock is held, or the reader stopped
    /// meanwhile. Returns how long the read took, in seconds.
    @discardableResult
    func poll() async -> TimeInterval {
        guard !stopped, enabled(), let t = clock.captured(at: now()) else { return 0 }
        guard source.trusted() else {
            write(CallAppSample(t: t, ok: false))
            return 0
        }
        let began = ContinuousClock.now
        let found = await source.windows()
        let seconds = (ContinuousClock.now - began) / .seconds(1)
        guard !stopped, enabled() else { return seconds }
        guard let found, found.complete else {
            write(CallAppSample(t: t, ok: false))
            return seconds
        }
        let reading = CallAppTree.read(found.windows, kind: found.kind)
        write(CallAppSample(t: t, app: found.app, speaking: reading.speaking, participants: reading.participants,
                            me: reading.me))
        return seconds
    }
}

/// The live read: the call app's call windows copied out of its Accessibility tree, read-only
/// (nothing in the app is clicked or changed). The frontmost running Zoom or Chromium browser
/// with a call window wins. The copy is bounded: at most 4 windows, 1,500 elements and 14
/// levels for Zoom, 4,000 elements and 40 levels for Meet, and every Accessibility call gives up
/// after 0.3 s; a copy cut short by either says so (`Copy.complete`). Chromium builds a page's tree only when an assistive app asks, so each browser
/// process is asked once (AXManualAccessibility), the way screen readers do.
nonisolated enum CallAppAccessibility {
    /// A running app that may hold a call.
    struct App: Sendable {
        var pid: pid_t
        var bundleID: String
        var kind: CallAppKind
    }

    /// The attributes copied for every element, in one call each.
    private static let keys: [String] = [kAXRoleAttribute, kAXSubroleAttribute, kAXDescriptionAttribute,
                                         kAXTitleAttribute, kAXValueAttribute, kAXIdentifierAttribute,
                                         "AXDOMClassList", kAXChildrenAttribute]
    private static let timeout: Float = 0.3
    private static let maxWindows = 4
    /// Browser processes already asked to build their page tree.
    private static let askedTree = Mutex<Set<pid_t>>([])

    /// The running call apps, frontmost first. Reads the workspace on the main actor, then
    /// copies the tree off it, since each Accessibility call can wait on the call app.
    @MainActor
    static func read() async -> CallAppReader.Copy? {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> App? in
            guard let id = app.bundleIdentifier, let kind = CallAppKind.kind(bundleID: id) else { return nil }
            return App(pid: app.processIdentifier, bundleID: id, kind: kind)
        }
        let ordered = apps.filter { $0.pid == front } + apps.filter { $0.pid != front }
        guard !ordered.isEmpty else { return nil }
        return await copy(ordered)
    }

    /// The first app, in order, with a call window: its call windows, copied.
    @concurrent
    private static func copy(_ apps: [App]) async -> CallAppReader.Copy? {
        for target in apps {
            let app = AXUIElementCreateApplication(target.pid)
            AXUIElementSetMessagingTimeout(app, timeout)
            let windows = callWindows(app, kind: target.kind)
            guard !windows.isEmpty else { continue }
            if target.kind == .meet {
                let ask = askedTree.withLock { $0.insert(target.pid).inserted }
                if ask { AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) }
            }
            let zoom = target.kind == .zoom
            var walk = Walk(budget: zoom ? 1_500 : 4_000)
            let copied = windows.prefix(maxWindows).map { w in
                CallAppWindow(title: text(attribute(w, kAXTitleAttribute)),
                              identifier: text(attribute(w, kAXIdentifierAttribute)),
                              tree: node(w, depth: 0, maxDepth: zoom ? 14 : 40, walk: &walk, zoom: zoom))
            }
            return CallAppReader.Copy(app: target.bundleID, kind: target.kind, windows: copied, complete: walk.complete)
        }
        return nil
    }

    /// The app's windows that hold the call (`CallAppTree.isCallWindow`).
    private static func callWindows(_ app: AXUIElement, kind: CallAppKind) -> [AXUIElement] {
        let all = (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        return all.filter { w in
            AXUIElementSetMessagingTimeout(w, timeout)
            return CallAppTree.isCallWindow(title: text(attribute(w, kAXTitleAttribute)),
                                            identifier: text(attribute(w, kAXIdentifierAttribute)), kind: kind)
        }
    }

    private static func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    /// Text worth keeping: never empty, at most 300 characters.
    private static func text(_ value: AnyObject?) -> String? {
        guard let s = value as? String, !s.isEmpty else { return nil }
        return s.count > 300 ? String(s.prefix(300)) : s
    }

    /// How much of the copy is left, and whether it has run whole so far.
    private struct Walk {
        var budget: Int
        /// False once an Accessibility call timed out or the budget ran out with elements left.
        var complete = true

        /// An app that stops answering ends the copy, and the copy isn't whole.
        mutating func timedOut() {
            budget = 0
            complete = false
        }
    }

    /// One element and what's under it, bounded in depth and in elements (Zoom's toolbar lists
    /// itself as its own child). A timeout, or elements left when the budget runs out, marks
    /// the copy incomplete; the depth bound doesn't (it's where the call apps' tiles end).
    private static func node(_ e: AXUIElement, depth: Int, maxDepth: Int, walk: inout Walk, zoom: Bool) -> AXNode {
        walk.budget -= 1
        AXUIElementSetMessagingTimeout(e, timeout)
        var raw: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(e, keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
        if result == .cannotComplete { walk.timedOut() }
        let values = (raw as? [AnyObject]) ?? []
        // A missing attribute comes back as an AXValue error: only real values count. One that
        // timed out ends the copy.
        func at(_ i: Int) -> AnyObject? {
            guard i < values.count else { return nil }
            let v = values[i]
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError {
                var error = AXError.success
                if AXValueGetValue(v as! AXValue, .axError, &error), error == .cannotComplete { walk.timedOut() }
                return nil
            }
            return v
        }
        let role = text(at(0)) ?? ""
        var n = AXNode(role: role, subrole: text(at(1)), description: text(at(2)), title: text(at(3)),
                       // What someone types is never copied.
                       value: role == "AXTextField" || role == "AXTextArea" ? nil : text(at(4)),
                       identifier: text(at(5)), classes: Array(((at(6) as? [String]) ?? []).prefix(20)))
        // A Zoom tile's description ("Name, Computer audio muted, …") says it all; its children
        // are buttons. The gallery around the tiles is a tab group too ("Gallery view"), so only
        // a described tile stops the walk.
        if zoom, role == "AXTabGroup", n.description?.contains(",") == true { return n }
        guard depth < maxDepth, let kids = at(7) as? [AXUIElement], !kids.isEmpty else { return n }
        for kid in kids {
            if walk.budget <= 0 {
                walk.complete = false
                break
            }
            n.children.append(node(kid, depth: depth + 1, maxDepth: maxDepth, walk: &walk, zoom: zoom))
        }
        return n
    }
}
