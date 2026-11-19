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
/// the clock is held (Pause, audio lost) it reads nothing. A reading with no call window, or
/// without Accessibility, is written as not ok, so the vote never takes a gap for evidence.
/// What the window shows is read by `CallAppTree` (SilvanusKit).
@MainActor
final class CallAppReader {
    /// Where readings come from. `live` reads the call app through Accessibility; the
    /// self-test gives a fake, so no check ever reads another app's window.
    struct Source {
        /// The call app's call windows now, or nil when no call window is open.
        var windows: @MainActor () async -> (app: String, kind: CallAppKind, windows: [CallAppWindow])?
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
    /// The wall clock the recording's clock is read at. The self-test sets it.
    var now: () -> Date = Date.init
    private var task: Task<Void, Never>?
    private var stopped = false

    init(source: Source, clock: CaptureClock, write: @escaping (CallAppSample) -> Void) {
        self.source = source
        self.clock = clock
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

    /// One reading, written unless the clock is held or the reader stopped meanwhile. Returns
    /// how long the read took, in seconds.
    @discardableResult
    func poll() async -> TimeInterval {
        guard !stopped, let t = clock.captured(at: now()) else { return 0 }
        guard source.trusted() else {
            write(CallAppSample(t: t, ok: false))
            return 0
        }
        let began = ContinuousClock.now
        let found = await source.windows()
        let seconds = (ContinuousClock.now - began) / .seconds(1)
        guard !stopped else { return seconds }
        guard let found else {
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
/// after 0.3 s. Chromium builds a page's tree only when an assistive app asks, so each browser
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
    static func read() async -> (app: String, kind: CallAppKind, windows: [CallAppWindow])? {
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
    private static func copy(_ apps: [App]) async -> (app: String, kind: CallAppKind, windows: [CallAppWindow])? {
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
            var budget = zoom ? 1_500 : 4_000
            let copied = windows.prefix(maxWindows).map { w in
                CallAppWindow(title: text(attribute(w, kAXTitleAttribute)),
                              identifier: text(attribute(w, kAXIdentifierAttribute)),
                              tree: node(w, depth: 0, maxDepth: zoom ? 14 : 40, budget: &budget, zoom: zoom))
            }
            return (target.bundleID, target.kind, copied)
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

    /// One element and what's under it, bounded in depth and in elements (Zoom's toolbar lists
    /// itself as its own child). An app that stops answering ends the copy.
    private static func node(_ e: AXUIElement, depth: Int, maxDepth: Int, budget: inout Int, zoom: Bool) -> AXNode {
        budget -= 1
        AXUIElementSetMessagingTimeout(e, timeout)
        var raw: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(e, keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
        if result == .cannotComplete { budget = 0 }
        let values = (raw as? [AnyObject]) ?? []
        // A missing attribute comes back as an AXValue error: only real values count.
        func at(_ i: Int) -> AnyObject? {
            guard i < values.count else { return nil }
            let v = values[i]
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }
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
        guard depth < maxDepth, budget > 0, let kids = at(7) as? [AXUIElement], !kids.isEmpty else { return n }
        for kid in kids {
            if budget <= 0 { break }
            n.children.append(node(kid, depth: depth + 1, maxDepth: maxDepth, budget: &budget, zoom: zoom))
        }
        return n
    }
}
