import Foundation
import SilvanusKit
import SwiftUI
import UniformTypeIdentifiers

/// The sidebar pages. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case all, starred

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All Meetings"
        case .starred: "Starred"
        }
    }

    var symbol: String {
        switch self {
        case .all: "tray"
        case .starred: "star"
        }
    }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    init(library: MeetingLibrary) {
        self.library = library
        recorder = Recorder(library: library)
        summaryModels = SummaryModels()
        if Snapshot.requested {
            // A made-up downloaded model on a made-up Mac, whatever is on this one.
            summaryModels.physicalMemory = 32 << 30
            summaryModels.staged = [LocalModelCatalog.large.id: .downloaded]
        }
        appearance.apply()
        recorder.model = self
        refreshCalendar()
        summaryModels.changed = { [weak self] in self?.modelsChanged() }
        modelsChanged()
    }

    let library: MeetingLibrary
    /// Recording and the after-call pass (Recorder.swift).
    let recorder: Recorder
    /// The recording controls' window, made once per process.
    @ObservationIgnored private(set) var controls: RecordingPanel?
    /// Notices a meeting starting (CallDetector.swift), made once per process.
    @ObservationIgnored private(set) var detector: CallDetector?
    /// The "Meeting detected" prompt's window.
    @ObservationIgnored private(set) var meetingPrompt: MeetingPromptPanel?
    /// A call the detector noticed while Silvanus wasn't recording, until it ends or a
    /// recording starts. The menu bar's Record Meeting stays while it waits, so the prompt's
    /// offer is still there after Not now.
    var detectedCall: DetectedCall?
    /// Every meeting on disk, newest first. Setting it rebuilds the sidebar's folders and days.
    var meetings: [Meeting] = [] {
        didSet {
            folders = SidebarFolders.list(meetings)
            // A folder that no longer holds a meeting is gone from the sidebar, so stop showing it.
            if let folder, !folders.contains(where: { $0.name == folder }) {
                self.folder = nil
            } else {
                regroup()
            }
        }
    }
    /// Folders that hold no readable meeting.json.
    var unreadable: [URL] = []
    var sidebar: SidebarItem? = .all
    /// The selected meeting's id. A header request waiting for the old meeting is dropped.
    var selection: String? {
        didSet {
            if selection != oldValue {
                if selection != nil { showingTodos = false }
                headerRequest = nil
                selectionChanged?(selection)
            }
        }
    }
    /// Called after the selection changes (the notes canvas closes the old meeting's notes).
    @ObservationIgnored var selectionChanged: ((String?) -> Void)?
    /// Called with a meeting's id just before it's trashed, so the notes canvas can save
    /// typing still in it first.
    @ObservationIgnored var beforeTrash: ((String) -> Void)?
    /// The sidebar folder the meeting list shows; nil is All meetings.
    var folder: String? {
        didSet { if folder != oldValue { regroup() } }
    }
    /// When the sidebar last looked at the clock. The sidebar moves it at each midnight, and
    /// the days regroup only when the day changed.
    var now = Date() {
        didSet {
            if !Calendar.current.isDate(now, inSameDayAs: oldValue) { regroup() }
        }
    }
    /// The sidebar's folders, sorted, with their meeting counts. Rebuilt with `meetings`.
    private(set) var folders: [(name: String, count: Int)] = []
    /// The meetings the sidebar lists (the chosen folder's, or every one), grouped by day.
    /// Rebuilt only when the meetings, the folder, or the day change, never on a selection
    /// change, so arrow keys stay fast with hundreds of meetings.
    private(set) var visibleMeetings: [Meeting] = []
    private(set) var dayGroups: [DayGroup] = []
    /// The listed meetings' ids in sidebar order, for the arrow keys.
    private(set) var sidebarOrder: [String] = []
    /// How many times the days were rebuilt. The self-test reads it.
    @ObservationIgnored private(set) var regroupCount = 0
    /// True only for the reference-main snapshot (Snapshot.captureReferenceMain): My notes
    /// shows the editor without the meeting header, and the sidebar leaves out Folders, so
    /// the window has the same parts as the reference capture design/KIT.md was measured from.
    var referenceStage = false
    /// False when the sidebar is hidden (View > Hide Sidebar, ⌃⌘S, or the header button).
    var sidebarVisible = true
    /// What the canvas shows for the open meeting (the view pill, ⌘1, ⌘2, ⌘3). Leaving My
    /// notes saves the typing first, while the editor is still on screen.
    var canvasMode: CanvasMode = .notes {
        willSet { if newValue != canvasMode, canvasMode == .notes { leavingNotes?() } }
    }
    /// Where the transcript last asked to play from. The snapshot and self-test read it.
    @ObservationIgnored var lastSeek: TimeInterval?
    /// True while a meeting records.
    var isRecording: Bool { recorder.isRecording }
    /// Start Recording and Quick Note are always on: a missing permission opens the
    /// permissions sheet instead of failing.
    let canRecord = true
    /// The permissions sheet, shown by a Start Recording or Quick Note that needs
    /// Microphone access or System audio access first. Never shown at launch.
    var permissionsRequest: RecordRequest?
    /// A Meeting menu item waiting for the meeting header (Rename Meeting…, Show Attendees,
    /// Move to Folder > New Folder…). It stays until the header acts on it, so a request made
    /// from Transcript, where the header isn't on screen, lands once the header appears.
    var headerRequest: HeaderRequest?
    /// How many requests the header has carried out. The self-test reads it.
    @ObservationIgnored private(set) var handledHeaderRequests: [HeaderRequest] = []
    /// True while Settings takes the window (⌘, or the app menu's Settings…). Opening it saves
    /// the notes' typing first, while the editor is still on screen.
    var settingsOpen = false {
        willSet { if newValue, !settingsOpen { leavingNotes?() } }
    }
    /// Saves the open notes now (the notes canvas sets it). Called before My notes leaves
    /// the canvas.
    @ObservationIgnored var leavingNotes: (() -> Void)?
    /// Every meeting Move to Trash was asked for (menu or sidebar). The self-test reads it.
    @ObservationIgnored private(set) var trashRequests: [String] = []
    /// Settings reopens on the last pane. Test and snapshot runs use their own defaults.
    var settingsPane: SettingsPane = SettingsPane(rawValue: AppDefaults.shared.string(forKey: AppDefaults.settingsPaneKey) ?? "") ?? .general {
        didSet { AppDefaults.shared.set(settingsPane.rawValue, forKey: AppDefaults.settingsPaneKey) }
    }
    /// Settings > Appearance. Setting it saves it and applies it to every window.
    var appearance: AppearanceChoice = AppDefaults.appearance {
        didSet {
            AppDefaults.appearance = appearance
            appearance.apply()
        }
    }
    /// Settings > Summaries > Choose…: the chosen file's path. Nil uses the model Silvanus downloaded.
    var summaryModelPath: String? = AppDefaults.shared.string(forKey: AppDefaults.modelFileKey) {
        didSet {
            AppDefaults.shared.set(summaryModelPath, forKey: AppDefaults.modelFileKey)
            modelsChanged()
        }
    }
    /// Silvanus's own models and any download under way (AI/ModelDownloader.swift).
    /// Snapshots stage it, so they don't depend on what's on this Mac.
    let summaryModels: SummaryModels
    /// The model file that writes to-dos and summaries, or nil when there's none.
    var summaryModel: LocalModelFile.Found? { summaryModels.found(chosen: summaryModelPath) }

    /// Settings > Summaries > Choose…: pick a GGUF model file.
    func chooseSummaryModel() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Model File"
        panel.prompt = "Choose"
        panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let current = summaryModel?.url { panel.directoryURL = current.deletingLastPathComponent() }
        guard panel.runModal() == .OK, let url = panel.url, LocalModelFile.isModel(url) else { return }
        summaryModelPath = url.path
    }

    /// Asks before a downloaded model is deleted. The self-test answers for it.
    @ObservationIgnored var confirmRemoval: (CatalogModel, Int64) -> Bool = { model, bytes in
        let alert = NSAlert()
        alert.messageText = AppModel.removeQuestion(model)
        alert.informativeText = AppModel.removeDetail(bytes: bytes)
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func removeQuestion(_ model: CatalogModel) -> String { "Remove \(model.name)?" }
    static func removeDetail(bytes: Int64) -> String {
        "This deletes the \(LocalModelCatalog.size(bytes)) file from this Mac. To use the model again, you'd download it again."
    }

    /// Settings > Summaries > Remove: deletes a downloaded model (or what's arrived of
    /// one) after asking, naming how much would have to be downloaded again.
    func removeSummaryModel(_ model: CatalogModel) {
        let bytes: Int64 = if case let .partial(done) = summaryModels.state(of: model) { done } else { model.bytes }
        guard confirmRemoval(model, bytes) else { return }
        summaryModels.remove(model)
    }

    /// Home's model card is put away: by Not Now, or for good once a model is in place.
    var modelSetupHidden = AppDefaults.shared.bool(forKey: AppDefaults.modelSetupHiddenKey) {
        didSet { AppDefaults.shared.set(modelSetupHidden, forKey: AppDefaults.modelSetupHiddenKey) }
    }
    /// True while Home offers to download a model: there's none yet, and the card wasn't put away.
    var showsModelSetup: Bool { !modelSetupHidden && summaryModel == nil }

    /// A model arrived, left, or was chosen: once there is one, the Home card is done.
    private func modelsChanged() {
        if !modelSetupHidden, summaryModel != nil { modelSetupHidden = true }
    }

    // MARK: - Calendar

    /// Where events come from: the Mac's calendars, or made-up events in test runs.
    @ObservationIgnored var calendar: CalendarSource = AppDefaults.isTest ? .fixed([], access: .notAsked) : .live {
        didSet { refreshCalendar() }
    }
    /// Whether Silvanus may read the calendar. Home and Settings > Calendar show it.
    private(set) var calendarAccess: CalendarAccess = .notAsked
    /// Events from yesterday to two weeks ahead, read when access is allowed.
    private(set) var calendarEvents: [CalendarEvent] = []
    /// The accounts whose calendars the Mac has ("Google", "iCloud"). Settings > Calendar lists them.
    private(set) var calendarAccounts: [String] = []
    @ObservationIgnored private var watchingCalendar = false

    /// Today and the next six days for the home page's Coming up card. `now` only moves at
    /// midnight, so the clock decides which of today's events have ended.
    var comingUp: [CalendarRules.Day] { CalendarRules.comingUp(calendarEvents, now: max(now, Date())) }
    /// Show More on Coming up (and View > Whole Week on Home): the whole week, not just
    /// its first six or so events. Show Less folds it again.
    var comingUpExpanded = false

    /// View > Whole Week on Home: shows Home, with the whole week or folded again.
    func toggleWholeWeek() {
        comingUpExpanded.toggle()
        if !isHome { showHome() }
    }

    /// Where attendee photos come from: the Mac's Contacts, or made-up photos in test runs.
    @ObservationIgnored var contacts: ContactPhotos = AppDefaults.isTest ? .fixed([:], access: .notAsked) : .live {
        didSet {
            watchingContacts = false
            refreshPhotos(again: true)
        }
    }
    /// Whether Silvanus may read Contacts for attendee photos. Settings > Calendar shows it.
    private(set) var contactsAccess: CalendarAccess = .notAsked
    /// Contacts thumbnails for the calendar's attendees, by lowercased address, decoded once
    /// here so Home's redraws never decode them. Addresses with no photo are absent, and
    /// their circles show initials.
    private(set) var attendeePhotos: [String: NSImage] = [:]
    /// Addresses already looked up (with or without a photo), so Home never asks twice.
    @ObservationIgnored private var photosLookedUp: Set<String> = []
    @ObservationIgnored private var watchingContacts = false
    /// Bumped when every photo is forgotten, so a lookup still running is dropped.
    @ObservationIgnored private var photosGeneration = 0
    /// The wait after a Contacts change, so a burst of changes looks photos up once.
    @ObservationIgnored private var contactsSettle: Task<Void, Never>?
    /// Connect Calendar's or Connect Contacts' asking, while it runs. The self-test waits on it.
    @ObservationIgnored private(set) var connecting: Task<Void, Never>?

    /// Reads the events again. Cheap; called at launch, when Home shows, when the calendars
    /// change, and when a recording starts.
    func refreshCalendar(now: Date = Date()) {
        calendarAccess = calendar.access()
        guard calendarAccess == .allowed else {
            calendarEvents = []
            calendarAccounts = []
            refreshPhotos()
            return
        }
        calendarAccounts = calendar.accounts()
        // Added to what was found before: a calendar that stops showing an address doesn't
        // make it someone else's.
        let own = calendar.ownAddresses()
        if !own.isSubset(of: AppDefaults.foundAddresses) { AppDefaults.foundAddresses.formUnion(own) }
        calendarEvents = calendar.events(now.addingTimeInterval(-86_400), now.addingTimeInterval(14 * 86_400))
        if !watchingCalendar {
            watchingCalendar = true
            calendar.onChange { [weak self] in self?.refreshCalendar() }
        }
        refreshPhotos()
    }

    /// Connect Calendar (Home, Settings > Calendar): asks macOS once for the calendar, then
    /// for Contacts (attendee photos), then reads the events. Contacts is asked only here
    /// and from Connect Contacts, never at launch.
    func connectCalendar() {
        connecting = Task {
            _ = await calendar.request()
            if calendar.access() == .allowed, contacts.access() == .notAsked {
                _ = await contacts.request()
            }
            refreshCalendar()
        }
    }

    /// Connect Contacts (Settings > Calendar): asks macOS once for Contacts, for attendee photos.
    func connectContacts() {
        connecting = Task {
            _ = await contacts.request()
            refreshPhotos(again: true)
        }
    }

    /// Open System Settings… when Contacts access was turned down.
    func openContactsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Looks up photos for the week's attendees not looked up yet, off the main actor, so
    /// Home never waits on Contacts. With `again` (Contacts changed, or the source did), or
    /// without access, every photo is forgotten first and any lookup still running is dropped.
    func refreshPhotos(again: Bool = false) {
        contactsAccess = contacts.access()
        if again || contactsAccess != .allowed {
            photosGeneration += 1
            photosLookedUp = []
            if !attendeePhotos.isEmpty { attendeePhotos = [:] }
        }
        guard contactsAccess == .allowed else { return }
        if !watchingContacts {
            watchingContacts = true
            contacts.onChange { [weak self] in self?.contactsChanged() }
        }
        // Only the people on the week Coming up shows.
        let addresses = Set(comingUp.flatMap(\.events).flatMap(\.people).compactMap { $0.address?.lowercased() })
        let wanted = addresses.subtracting(photosLookedUp)
        guard !wanted.isEmpty else { return }
        photosLookedUp.formUnion(wanted)
        let source = contacts
        let generation = photosGeneration
        Task { [weak self] in
            let found = await source.photos(wanted).compactMapValues(NSImage.init(data:))
            guard let self, generation == self.photosGeneration else { return }
            self.attendeePhotos.merge(found) { _, new in new }
        }
    }

    /// Contacts changed: waits a second for a burst of changes (an iCloud sync) to settle,
    /// then looks every photo up again, once.
    private func contactsChanged() {
        contactsSettle?.cancel()
        contactsSettle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.refreshPhotos(again: true)
        }
    }

    /// The Contacts photo for someone invited, if there is one.
    func photo(for person: CalendarPerson) -> NSImage? {
        person.address.flatMap { attendeePhotos[$0.lowercased()] }
    }

    /// Add Google Calendar: opens System Settings > Internet Accounts, where a Google account
    /// is added with Calendars on. Its events then show up here on their own.
    func addCalendarAccount() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Open System Settings… when calendar access was turned down.
    func openCalendarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The calendar event a recording starting at `date` belongs to, if any.
    func calendarEvent(at date: Date) -> CalendarEvent? {
        refreshCalendar(now: date)
        return CalendarRules.event(at: date, in: calendarEvents)
    }

    /// A Coming up event was clicked: open its meeting, making it (titled after the event,
    /// with its attendees) the first time.
    func open(event: CalendarEvent) {
        if let made = CalendarRules.meeting(for: event, in: meetings) {
            open(made.id)
        } else {
            // An event that's on starts now; one still ahead keeps its own start.
            newMeeting(now: max(event.start, Date()),
                       title: event.title.isEmpty ? Meeting.untitled : event.title, attendees: event.attendees)
        }
    }

    /// Join: opens the event's call link, if it's on a call service's own domain.
    func join(_ event: CalendarEvent) {
        guard let link = event.link, CalendarRules.isCallLink(link) else { return }
        NSWorkspace.shared.open(link)
    }

    // MARK: - To-dos

    /// What's happening to a meeting's to-do list.
    enum TodoStatus: Equatable {
        case writing
        case failed(String)
    }

    static let writingTodos = "Writing to-dos…"
    static func todoFailure(_ reason: String) -> String { "Couldn't write to-dos: \(reason)" }

    /// Asks the model that writes to-dos: the local one. The self-test swaps in its own.
    @ObservationIgnored var askModel: TodoWriter.Ask = {
        try await LocalModel.ask(system: $0, user: $1)
    }
    /// Meetings whose to-do list is being written, or couldn't be.
    private(set) var todoStatus: [String: TodoStatus] = [:]
    /// Goes up each time a to-do list is written, so the Summary page reads it again.
    private(set) var todoRevision = 0
    /// One list at a time: the model is large.
    @ObservationIgnored private var todoWork: Task<Void, Never>?

    /// True when Meeting > Write To-dos can run: the meeting has a transcript and isn't being written.
    func canWriteTodos(_ id: String?) -> Bool {
        guard let id, let meeting = meetings.first(where: { $0.id == id }) else { return false }
        return !meeting.transcriptMarkdown.isEmpty && todoStatus[id] != .writing
    }

    /// Writes the meeting's to-dos from its transcript with the local model, keeping what
    /// the user changed (`Todos.merge`). `asked` is true from the menu: then a missing model
    /// is reported; after a call it's skipped quietly.
    @discardableResult
    func writeTodos(for id: String, asked: Bool) -> Task<Void, Never>? {
        // After a call, the to-dos and the summary come from one request.
        guard asked else { return writeAfterCall(for: id) }
        guard todoStatus[id] != .writing else { return todoWork }
        if !asked, !todoModelIsInjected, LocalModel.file() == nil { return nil }
        todoStatus[id] = .writing
        return queueModelJob(asked: asked) { [weak self] in
            guard let self else { return }
            do {
                if let saved = try await TodoWriter.write(id: id, library: library, ask: askModel) {
                    todoSaved(saved, for: id)
                }
                todoStatus[id] = nil
            } catch {
                print("TODOS \(id): \(error.localizedDescription)")
                todoStatus[id] = .failed(error.localizedDescription)
            }
            todoRevision += 1
            writerFinished(id)
        }
    }

    /// After a call: the to-dos and the summary from one request (`AfterCallWriter`), so
    /// the model reads the transcript once, at utility priority. Skipped quietly without a
    /// model. The `writeSummary(asked: false)` that follows it finds the summary already
    /// being written and waits on this instead.
    @discardableResult
    func writeAfterCall(for id: String) -> Task<Void, Never>? {
        guard todoStatus[id] != .writing, summaryStatus[id] != .writing else { return todoWork }
        if !todoModelIsInjected, LocalModel.file() == nil { return nil }
        todoStatus[id] = .writing
        summaryStatus[id] = .writing
        return queueModelJob(asked: false) { [weak self] in
            guard let self else { return }
            do {
                if let saved = try await AfterCallWriter.write(id: id, library: library, ask: askModel) {
                    todoSaved(saved.todo, for: id)
                    if let index = meetings.firstIndex(where: { $0.id == id }) { meetings[index].summary = saved.summary }
                }
                todoStatus[id] = nil
                summaryStatus[id] = nil
            } catch {
                print("AFTER-CALL NOTES \(id): \(error.localizedDescription)")
                todoStatus[id] = .failed(error.localizedDescription)
                summaryStatus[id] = .failed(error.localizedDescription)
            }
            todoRevision += 1
            writerFinished(id)
        }
    }

    /// Gives the model's memory back once its queue is empty. The self-test counts the calls.
    @ObservationIgnored var releaseModel: () async -> Void = { await LocalModel.release() }
    /// Writing jobs queued or running. The model is released when the last one ends.
    @ObservationIgnored private var modelJobs = 0

    /// Runs `job` after the jobs already queued: one at a time, since the model is large. The
    /// model stays loaded from one job to the next (after a call: the to-dos, then the summary,
    /// on one load) and is released when no job is left. After a call the jobs run at utility
    /// priority, behind what the user is doing; asked from the menu they run at user priority.
    private func queueModelJob(asked: Bool, _ job: @escaping () async -> Void) -> Task<Void, Never> {
        let earlier = todoWork
        modelJobs += 1
        let work = Task(priority: asked ? .userInitiated : .utility) { [weak self] in
            await earlier?.value
            await job()
            guard let self else { return }
            modelJobs -= 1
            if modelJobs == 0 { await releaseModel() }
        }
        todoWork = work
        return work
    }

    // MARK: - Summary

    static let writingSummary = "Writing the summary…"
    static func summaryFailure(_ reason: String) -> String { "Couldn't write the summary: \(reason)" }

    /// Meetings whose summary is being written, or couldn't be.
    private(set) var summaryStatus: [String: TodoStatus] = [:]

    /// True when Meeting > Write Summary can run: the meeting has a transcript and isn't being written.
    func canWriteSummary(_ id: String?) -> Bool {
        guard let id, let meeting = meetings.first(where: { $0.id == id }) else { return false }
        return !meeting.transcriptMarkdown.isEmpty && summaryStatus[id] != .writing
    }

    /// Writes the meeting's summary from its transcript with the local model, above
    /// anything already in `summary.md` (`Summaries.merge`). `asked` as for `writeTodos`.
    @discardableResult
    func writeSummary(for id: String, asked: Bool) -> Task<Void, Never>? {
        guard summaryStatus[id] != .writing else { return todoWork }
        if !asked, !todoModelIsInjected, LocalModel.file() == nil { return nil }
        summaryStatus[id] = .writing
        return queueModelJob(asked: asked) { [weak self] in
            guard let self else { return }
            do {
                if let saved = try await SummaryWriter.write(id: id, library: library, ask: askModel),
                   let index = meetings.firstIndex(where: { $0.id == id }) {
                    meetings[index].summary = saved
                }
                summaryStatus[id] = nil
            } catch {
                print("SUMMARY \(id): \(error.localizedDescription)")
                summaryStatus[id] = .failed(error.localizedDescription)
            }
            todoRevision += 1
            writerFinished(id)
        }
    }

    /// True when the self-test's model stands in for the file, so a run without one still writes.
    @ObservationIgnored var todoModelIsInjected = false

    // MARK: - Write buttons

    /// The two things the local model writes for a meeting, each with a button on Summary.
    enum WriteKind: CaseIterable {
        case todos, summary

        /// The button's words, and the Meeting menu item's.
        var title: String { self == .summary ? "Write Summary" : "Write To-dos" }
        /// The Meeting menu item's keys, named in the button's hover help.
        var shortcut: String { self == .summary ? "⌃⌘U" : "⌃⌘T" }
        var what: String {
            self == .summary ? "Summarize this meeting's transcript, on this Mac"
                : "List the to-dos from this meeting's transcript, on this Mac"
        }
    }

    /// The button's label while its file is being written.
    static let writing = "Writing…"

    /// How a Write button looks and what a click does.
    struct WriteButton: Equatable {
        enum Click: Equatable { case write, openSettings, nothing }

        var label: String
        /// What it does, for VoiceOver; `help` adds the shortcut.
        var hint: String
        var help: String
        var click: Click
        var isEnabled: Bool { click != .nothing }
    }

    /// The rule for a Write button: off while writing (and it says so), off without a
    /// transcript, a way to Settings > Summaries without a model file, else it writes.
    static func writeButton(_ kind: WriteKind, hasTranscript: Bool, isWriting: Bool, hasModel: Bool) -> WriteButton {
        let (label, hint, click): (String, String, WriteButton.Click) = if isWriting {
            (writing, kind == .summary ? writingSummary : writingTodos, .nothing)
        } else if !hasTranscript {
            (kind.title, "This meeting needs a transcript first", .nothing)
        } else if !hasModel {
            (kind.title, "There's no model file yet. Opens Settings > Summaries to choose one", .openSettings)
        } else {
            (kind.title, kind.what, .write)
        }
        return WriteButton(label: label, hint: hint, help: isWriting ? hint : "\(hint) (\(kind.shortcut))", click: click)
    }

    /// True when there's a model to ask: a model file, or the self-test's stand-in.
    var hasWritingModel: Bool { todoModelIsInjected || summaryModel != nil }

    /// The Write button for a meeting on Summary. `hasModel` is for the checks.
    func writeButton(_ kind: WriteKind, for id: String, hasModel: Bool? = nil) -> WriteButton {
        let transcript = meetings.first { $0.id == id }?.transcriptMarkdown ?? ""
        let status = kind == .summary ? summaryStatus[id] : todoStatus[id]
        return Self.writeButton(kind, hasTranscript: !transcript.isEmpty, isWriting: status == .writing,
                                hasModel: hasModel ?? hasWritingModel)
    }

    /// A click on a Write button: write, or open Settings > Summaries when there's no model file.
    @discardableResult
    func pressWrite(_ kind: WriteKind, for id: String, hasModel: Bool? = nil) -> Task<Void, Never>? {
        switch writeButton(kind, for: id, hasModel: hasModel).click {
        case .write: return kind == .summary ? writeSummary(for: id, asked: true) : writeTodos(for: id, asked: true)
        case .openSettings: openSettings(.summaries)
        case .nothing: break
        }
        return nil
    }

    /// Why a meeting's summary or to-dos couldn't be written, in the words the page shows; one line each.
    func writeFailures(for id: String) -> [String] {
        var lines: [String] = []
        if case let .failed(reason) = summaryStatus[id] { lines.append(Self.summaryFailure(reason)) }
        if case let .failed(reason) = todoStatus[id] { lines.append(Self.todoFailure(reason)) }
        return lines
    }

    /// True while the canvas shows the To-dos page (the sidebar's To-dos row, ⇧⌘T) in place
    /// of the open meeting. Opening a meeting leaves it.
    var showingTodos = false {
        willSet { if newValue, !showingTodos { leavingNotes?() } }
    }

    /// To-dos that belong to no meeting (`<root>/todo.md`), added on the To-dos page.
    private(set) var ownTodo = ""

    /// Open to-dos, mine and every meeting's: the count on the sidebar's To-dos row.
    var openTodoCount: Int {
        TodoBoard.openCount(meetings) + TodoBoard.items(in: ownTodo, meetingID: TodoBoard.own).count { !$0.done }
    }

    /// True while the canvas shows the home page: no meeting open, and not To-dos.
    var isHome: Bool { selection == nil && !showingTodos }

    /// Home (the sidebar's Home row, ⇧⌘H): closes the open meeting and shows what's coming up.
    func showHome() {
        refreshCalendar()
        settingsOpen = false
        showingTodos = false
        selection = nil
    }

    func showTodos() {
        settingsOpen = false
        showingTodos = true
    }

    /// Ticks or unticks a to-do from the To-dos page.
    func toggleTodo(_ item: TodoBoard.Item) {
        changeTodos(item.meetingID) { TodoBoard.toggled($0, line: item.line) }
    }

    /// Changes a to-do's words from the To-dos page; blank words remove it.
    func editTodo(_ item: TodoBoard.Item, text: String) {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines) != item.text else { return }
        changeTodos(item.meetingID) { TodoBoard.edited($0, line: item.line, text: text) }
    }

    func deleteTodo(_ item: TodoBoard.Item) {
        changeTodos(item.meetingID) { TodoBoard.removed($0, line: item.line) }
    }

    /// Adds an open to-do to a meeting's list, or to mine (`TodoBoard.own`).
    func addTodo(_ text: String, to list: String) {
        changeTodos(list) { TodoBoard.added($0, text: text) }
    }

    /// Meeting > New To-do: starts or extends the open meeting's list with a to-do to type
    /// over, and shows it on Summary with its words selected.
    static let newTodoText = "New to-do"
    /// The meeting whose newest to-do the Summary page should select. The page clears it.
    var todoToSelect: String?

    func newTodo(in id: String) {
        addTodo(Self.newTodoText, to: id)
        todoToSelect = id
        open(id)
        show(.summary)
    }

    /// Reads a list as it is on disk, changes it, and saves it. Nothing is written when
    /// `change` returns nil or the same text.
    private func changeTodos(_ list: String, _ change: (String) -> String?) {
        let own = list == TodoBoard.own
        let current = own ? library.readOwnTodo() : (library.readTodo(id: list) ?? "")
        guard let changed = change(current), changed != current else { return }
        do {
            if own {
                try library.saveOwnTodo(changed)
                ownTodo = changed
            } else {
                try library.saveTodo(changed, for: list)
                todoSaved(changed, for: list)
            }
            todoRevision += 1
        } catch {
            print("TODOS couldn't save \(own ? "my to-dos" : list): \(error.localizedDescription)")
        }
    }

    /// The Summary page saved the to-do list: keep the loaded copy current.
    func todoSaved(_ text: String, for id: String) {
        guard let index = meetings.firstIndex(where: { $0.id == id }) else { return }
        meetings[index].todo = text
    }

    /// Settings > General > Show in Dock. Saved only; no behavior yet.
    var showInDock: Bool = AppDefaults.showInDock {
        didSet { AppDefaults.showInDock = showInDock }
    }
    /// Settings > General > Prompt when a meeting starts. Turning it off hides a prompt
    /// that's up.
    var promptOnMeeting: Bool = AppDefaults.promptOnMeeting {
        didSet {
            AppDefaults.promptOnMeeting = promptOnMeeting
            if !promptOnMeeting {
                meetingPrompt?.hide()
                detectedCall = nil
            }
        }
    }
    /// Settings > General > Stop when the call ends. The recorder reads the saved value at
    /// each step, so turning it off cancels a countdown that's running.
    var stopWhenCallEnds: Bool = AppDefaults.stopWhenCallEnds {
        didSet { AppDefaults.stopWhenCallEnds = stopWhenCallEnds }
    }

    // Settings > Speakers
    var tellSpeakersApart: Bool = AppDefaults.tellSpeakersApart {
        didSet { AppDefaults.tellSpeakersApart = tellSpeakersApart }
    }
    /// Turning it on asks macOS for Accessibility, the only place that does. See `setReadCallApp`.
    private(set) var readCallApp: Bool = AppDefaults.readCallApp
    /// Turning it off keeps what's saved.
    var rememberVoices: Bool = AppDefaults.rememberVoices {
        didSet { AppDefaults.rememberVoices = rememberVoices }
    }
    /// Accessibility, for the footnote under Name speakers from Zoom and Meet. Reading never prompts.
    private(set) var accessibility: Permissions.State = .notAsked
    /// Saved Voices, as last read from voices.json.
    private(set) var voiceBook = VoiceBook()
    /// The once-only note about voices from an older speech model; nil when there's none to show.
    private(set) var staleVoicesNotice: String?
    /// Delete All Saved Voices is waiting for the answer to its confirmation.
    var deleteVoicesPending = false
    /// The menu asked; the pane raises the confirmation once it's on screen.
    var deleteVoicesAsked = false
    /// Why the last delete failed, until the next one works. Checks set `voiceBookWriter` to fail it.
    var voiceError: String?
    @ObservationIgnored var voiceBookWriter: ((VoiceBook) throws -> Void)?

    // A meeting's speakers: the Name speakers card, Rename Speaker…, Find Speakers
    /// Splits the call audio for Find Speakers. Checks put a fake here, so they never load the diarizer.
    @ObservationIgnored var speakerSplit: SpeakerPass.Split = .live
    /// Stitches a meeting's call track for Find Speakers; checks put a fake here.
    @ObservationIgnored var stitchCallAudio: (URL) async throws -> URL? = { try await AfterCall.stitch(in: $0).system }
    /// Speaker renames made while a meeting's to-dos or summary were being written, oldest
    /// first: the writer read the old labels, so they're applied again to what it saved.
    @ObservationIgnored private var renamesWhileWriting: [String: [(old: String, new: String)]] = [:]
    /// Meetings whose speakers are being found right now.
    private(set) var findingSpeakers: Set<String> = []
    /// Moves on each rename, Not Now, and Find Speakers, so the transcript and the card read again.
    private(set) var speakersRevision = 0
    /// The call voice of the transcript block that's selected or playing, for Rename Speaker….
    var transcriptSpeaker: TranscriptSpeaker?
    /// Rename Speaker… was chosen: the transcript asks for the new name.
    var speakerRenameAsked: TranscriptSpeaker?
}

extension AppModel {
    /// Rereads Saved Voices and the Accessibility state; shows the older-model notice if it
    /// hasn't been shown yet.
    func refreshSpeakers(showStaleNotice: Bool = false) {
        voiceBook = library.readVoiceBook()
        accessibility = Permissions.accessibility
        if showStaleNotice, staleVoicesNotice == nil, !AppDefaults.staleVoicesNoticeShown,
           !voiceBook.stale(model: VoiceSplitter.model).isEmpty {
            staleVoicesNotice = SpeakersWords.staleNotice
            AppDefaults.staleVoicesNoticeShown = true
        }
    }

    /// The notice stays while Settings > Speakers is open, then it's gone for good.
    func dismissStaleVoicesNotice() { staleVoicesNotice = nil }

    /// The switch for Name speakers from Zoom and Meet: turning it on asks macOS for Accessibility.
    func setReadCallApp(_ on: Bool) {
        readCallApp = on
        AppDefaults.readCallApp = on
        if on { accessibility = Permissions.requestAccessibility() }
    }

    func openAccessibilitySettings() { Permissions.openSettings("Privacy_Accessibility") }

    func deleteVoice(id: String) {
        var book = library.readVoiceBook()
        book.delete(id: id)
        saveVoices(book)
    }

    func deleteAllVoices() {
        var book = library.readVoiceBook()
        book.deleteAll()
        saveVoices(book)
    }

    /// Saved Voices change only when voices.json was written; otherwise the list stays and the
    /// system's reason is shown, as for a meeting that can't be moved to the Trash.
    private func saveVoices(_ book: VoiceBook) {
        do {
            try (voiceBookWriter ?? library.saveVoiceBook)(book)
            voiceBook = book
            voiceError = nil
        } catch {
            voiceError = error.localizedDescription
            if !SelfTest.requested { NSApp.presentError(error) }
        }
    }

    /// Edit > Delete All Saved Voices: shows the pane, and asks first when there's something to delete.
    func askDeleteAllVoices() {
        openSettings(.speakers)
        refreshSpeakers()
        deleteVoicesAsked = true
    }

    // MARK: Speakers on a meeting's page

    /// What the meeting's page shows about its speakers: Retry after a failed split, the Name
    /// speakers card while a voice with enough talk time has no name (until Not Now), or nothing.
    func speakerNotice(for id: String) -> SpeakerNotice {
        guard let t = library.readTranscript(id: id), !t.voices.isEmpty || t.voiceError != nil,
              let info = meetings.first(where: { $0.id == id })?.info ?? library.meeting(id: id)?.info else { return .hidden }
        if let error = t.voiceError { return .retry(error) }
        guard !info.speakersReviewed else { return .hidden }
        let myNames = AppDefaults.myNames
        let joined = CallAppVote.othersJoined(library.readCallAppLog(id: id), myNames: myNames)
        let rows = SpeakerReview.rows(t, speakers: info.speakers, joined: joined, invitees: info.attendees,
                                      book: library.readVoiceBook(), myNames: myNames)
        return rows.isEmpty ? .hidden : .review(rows: rows, callAppOff: !AppDefaults.readCallApp)
    }

    /// Not Now on the Name speakers card: it stays hidden for this meeting. The sidebar's
    /// marker stays until every voice has a name.
    func namesNotNow(_ id: String) {
        update(id) { $0.info.speakersReviewed = true }
        speakersRevision += 1
    }

    /// Names call voice `key` (the card, a transcript label, Rename Speaker…), with every other
    /// voice shown under the same name, since they're one speaker. Saves `meeting.json`,
    /// `transcript.json` (the name marked as yours, so Find Speakers keeps it) and
    /// `transcript.md`, and the to-dos and summary when the old label was in them. With
    /// Remember Voices on, the voice is taught under the new name and the old name forgets this
    /// meeting. False when nothing was renamed; a file that can't be written shows why.
    @discardableResult
    func renameSpeaker(meetingID id: String, key: String, name: String) -> Bool {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty, canRenameSpeakers(in: id),
              var meeting = library.meeting(id: id), var t = library.readTranscript(id: id),
              t.voices[key] != nil || t.lines.contains(where: { $0.speaker == key }) else { return false }
        let keys: [String] = meeting.info.speakers[key].map { old in
            meeting.info.speakers.filter { VoiceNames.ordinal($0.key) != nil && $0.value == old }.keys
                .sorted { (VoiceNames.ordinal($0) ?? .max, $0) < (VoiceNames.ordinal($1) ?? .max, $1) }
        } ?? [key]
        let names = AppDefaults.speakerNames(meeting.info)
        let before = readNotes(id)
        var after = before
        var speakers = meeting.info.speakers
        var markdown: String?
        var forget: [String] = []
        var moved: [(old: String, new: String)] = []
        for k in keys {
            let old = speakers[k] ?? "Speaker \(VoiceNames.ordinal(k) ?? 1)"
            if old != new, !moved.contains(where: { $0.old == old }) { moved.append((old, new)) }
            let r = SpeakerRename.apply(key: k, to: new, meetingID: id, speakers: speakers, transcript: t,
                                        me: names.me, them: names.them, todo: after.todo, writtenTodo: after.writtenTodo,
                                        summary: after.summary, writtenSummary: after.writtenSummary)
            speakers = r.speakers
            markdown = r.transcriptMarkdown
            after = SpeakerRename.Notes(todo: r.todo, writtenTodo: r.writtenTodo, summary: r.summary, writtenSummary: r.writtenSummary)
            if let old = r.forget?.name, !forget.contains(old) { forget.append(old) }
            t.voices[k]?.naming = VoiceNaming(source: .you)
        }
        meeting.info.speakers = speakers
        meeting.info.speakersNeedNames = SpeakerReview.needsNames(t, speakers: speakers)
        // The writer read the old label; what it saves gets the new one when it's done.
        if todoStatus[id] == .writing || summaryStatus[id] == .writing {
            renamesWhileWriting[id, default: []] += moved
        }
        do {
            try library.saveTranscript(t, markdown: markdown, for: id)
            try library.saveInfo(meeting)
            try saveNotes(after, was: before, for: id)
        } catch {
            if !SelfTest.requested { NSApp.presentError(error) }
            refreshMeeting(id)
            return false
        }
        if AppDefaults.rememberVoices {
            var book = library.readVoiceBook()
            for old in forget { book.forget(meetingID: id, name: old) }
            if let voices = library.readMeetingVoices(id: id) {
                for k in keys {
                    guard let embedding = voices.voices[k]?.embedding else { continue }
                    book.teach(name: new, embedding: embedding, meetingID: id, model: voices.model, date: .now)
                }
            }
            // Someone left with no voice from any meeting can't be recognized.
            book.voices.removeAll { $0.prints.isEmpty }
            if book != library.readVoiceBook() { saveVoices(book) }
        }
        refreshMeeting(id)
        if after.todo != before.todo || after.summary != before.summary { todoRevision += 1 }
        return true
    }

    /// The meeting's to-dos and summary as they are on disk, each with what the model last wrote.
    private func readNotes(_ id: String) -> SpeakerRename.Notes {
        func nonEmpty(_ text: String) -> String? { text.isEmpty ? nil : text }
        return SpeakerRename.Notes(todo: library.readTodo(id: id), writtenTodo: nonEmpty(library.readWrittenTodo(id: id)),
                                   summary: library.readSummary(id: id), writtenSummary: nonEmpty(library.readWrittenSummary(id: id)))
    }

    /// Writes the to-dos and summary that changed from `was`.
    private func saveNotes(_ notes: SpeakerRename.Notes, was: SpeakerRename.Notes, for id: String) throws {
        if let todo = notes.todo, todo != was.todo || notes.writtenTodo != was.writtenTodo {
            try library.saveTodo(todo, written: notes.writtenTodo != was.writtenTodo ? notes.writtenTodo : nil, for: id)
        }
        if let summary = notes.summary, summary != was.summary || notes.writtenSummary != was.writtenSummary {
            try library.saveSummary(summary, written: notes.writtenSummary ?? "", for: id)
        }
    }

    /// A to-do or summary writer for `id` ended: the speaker renames made while it ran are put
    /// into what it saved, since it was asked with the old labels. Kept until neither is writing.
    private func writerFinished(_ id: String) {
        guard let renames = renamesWhileWriting[id], !renames.isEmpty else { return }
        if todoStatus[id] != .writing, summaryStatus[id] != .writing { renamesWhileWriting[id] = nil }
        let before = readNotes(id)
        let after = renames.reduce(before) { SpeakerRename.relabel($1.old, to: $1.new, in: $0) }
        guard after != before else { return }
        do {
            try saveNotes(after, was: before, for: id)
        } catch {
            if !SelfTest.requested { NSApp.presentError(error) }
        }
        refreshMeeting(id)
        todoRevision += 1
    }

    /// Find Speakers works on a meeting with a transcript and call audio, when it isn't
    /// recording, transcribing, already finding its speakers, or having its to-dos or summary
    /// written (new names would miss what the writer saves).
    func canFindSpeakers(_ id: String?) -> Bool {
        guard let id, meetings.contains(where: { $0.id == id }), !recorder.isBusy(id), !findingSpeakers.contains(id),
              todoStatus[id] != .writing, summaryStatus[id] != .writing,
              let folder = library.folderURL(for: id),
              FileManager.default.fileExists(atPath: folder.appending(path: MeetingFolder.transcriptJSON).path) else { return false }
        let audio = folder.appending(path: MeetingFolder.audio)
        return FileManager.default.fileExists(atPath: audio.appending(path: "system.caf").path)
            || !SegmentWriter.segments(named: "system", in: audio).isEmpty
    }

    /// Meeting > Find Speakers, and Retry after a failed split: splits the meeting's call audio
    /// into voices again and names them (`SpeakerPass.run`), stitching `audio/system.caf` first
    /// when it isn't there. Names you gave stay with their voices. Never fails quietly: a call
    /// track that can't be stitched, or isn't there, is a failed split (`voiceError`, with
    /// Retry); a transcript that can't be read shows the reason.
    @discardableResult
    func findSpeakers(_ id: String) -> Task<Void, Never>? {
        guard canFindSpeakers(id), let audio = library.audioURL(for: id) else { return nil }
        findingSpeakers.insert(id)
        let library = library, split = speakerSplit, stitch = stitchCallAudio
        return Task { [weak self] in
            if let transcript = library.readTranscript(id: id) {
                var system = audio.appending(path: "system.caf")
                var failure: FindSpeakersFailure?
                if !FileManager.default.fileExists(atPath: system.path) {
                    do {
                        if let stitched = try await stitch(audio) { system = stitched } else { failure = .noCallAudio }
                    } catch {
                        failure = .stitch(error.localizedDescription)
                    }
                }
                await SpeakerPass.run(meetingID: id, library: library, transcript: transcript, systemTrack: system,
                                      split: failure.map { failure in SpeakerPass.Split { _ in throw failure } } ?? split,
                                      me: AppDefaults.meName)
            } else if !SelfTest.requested {
                NSApp.presentError(FindSpeakersFailure.noTranscript)
            }
            guard let self else { return }
            findingSpeakers.remove(id)
            refreshMeeting(id)
            refreshSpeakers()
        }
    }

    /// A meeting's speakers can be renamed when it isn't recording or transcribing and its
    /// speakers aren't being found. Rename Speaker…, the transcript's labels, and the card's
    /// Done are off otherwise, so a typed name is never dropped.
    func canRenameSpeakers(in id: String) -> Bool {
        !recorder.isBusy(id) && !findingSpeakers.contains(id)
    }

    /// Meeting > Rename Speaker…: asks for a new name for the selected or playing block's voice.
    var canRenameSpeaker: Bool {
        guard let speaker = transcriptSpeaker else { return false }
        return speaker.meetingID == selection && canvasMode == .transcript && !settingsOpen
            && canRenameSpeakers(in: speaker.meetingID)
    }

    func requestSpeakerRename() {
        guard canRenameSpeaker else { return }
        speakerRenameAsked = transcriptSpeaker
    }

    /// Puts a meeting's details, transcript, to-dos, and summary back from disk after its
    /// speakers changed (never its notes, which the open page may be editing).
    private func refreshMeeting(_ id: String) {
        if let fresh = library.meeting(id: id), let index = meetings.firstIndex(where: { $0.id == id }) {
            var meeting = meetings[index]
            meeting.info = fresh.info
            meeting.transcriptMarkdown = fresh.transcriptMarkdown
            meeting.todo = fresh.todo
            meeting.summary = fresh.summary
            if meeting != meetings[index] { meetings[index] = meeting }
        }
        speakersRevision += 1
    }

    @ObservationIgnored private static var servicesStarted = false

    /// Once per process, when the app's model is made: the recording controls' window, and the
    /// launch pass that finishes recordings cut off by a quit or crash, and saved voices from
    /// an older voice model rebuilt in the background (not in checks or snapshots, which
    /// drive the recorder themselves).
    func startRecordingServices() {
        guard !Self.servicesStarted else { return }
        Self.servicesStarted = true
        refreshSpeakers()
        controls = RecordingPanel(recorder: recorder, model: self)
        meetingPrompt = MeetingPromptPanel(model: self)
        detector = makeDetector()
        if !SelfTest.requested && !Snapshot.requested {
            recorder.recoverInterrupted(library: library)
            SpeakerPass.rebuildStaleAtLaunch(library: library)
            // Checks and snapshots drive their own detector with a fake probe.
            detector?.start()
        }
    }

    /// A call detector wired to this model: a meeting start shows the prompt (and the menu
    /// bar's Record Meeting), the call's end takes both away, and each poll tells the
    /// recorder whether a call app is using the microphone.
    func makeDetector(probe: CallDetector.Probe = .live) -> CallDetector {
        let detector = CallDetector(probe: probe, isRecording: { [weak self] in self?.recorder.isRecording ?? false },
                                    isEnabled: { [weak self] in self?.promptOnMeeting ?? false })
        detector.meetingStarted = { [weak self] appName in self?.callDetected(appName: appName) }
        detector.meetingEnded = { [weak self] in self?.callEnded() }
        // A call app using the microphone, or playing (muted): Stop when the call ends watches them.
        detector.callAppsChanged = { [weak self] input, output in
            self?.recorder.callAppRunning = input
            self?.recorder.callAppPlaying = output
        }
        return detector
    }

    /// A call started while Silvanus isn't recording: offer to record it, once.
    func callDetected(appName: String?) {
        guard !recorder.isRecording else { return }
        detectedCall = DetectedCall(appName: appName)
        meetingPrompt?.show(appName: appName)
    }

    /// The call ended: a prompt still up is stale.
    func callEnded() {
        detectedCall = nil
        meetingPrompt?.hide()
    }

    /// The prompt's Record meeting and the menu bar's Record Meeting: records like ⇧⌘R,
    /// after checking that it can (the permissions sheet opens in the main window if not).
    func recordDetectedCall() {
        meetingPrompt?.hide()
        record(.startRecording)
        if permissionsRequest != nil {
            NSApp.activate()
            NSApp.windows.first { $0.canBecomeMain && !($0 is NSPanel) }?.makeKeyAndOrderFront(nil)
        }
    }

    /// Seeds when asked (scratch stores only), then reads the meetings from disk.
    convenience init(root: URL) {
        // Test, snapshot, and self-test runs (scratch stores) delete instead of using the real Trash.
        let library = Store.isScratch
            ? MeetingLibrary(root: root, trash: { try FileManager.default.removeItem(at: $0) })
            : MeetingLibrary(root: root)
        self.init(library: library)
        SeedData.seedIfRequested(library: library)
        reload()
        startRecordingServices()
    }

    /// Hides or shows the sidebar, sliding the canvas with the kit's selection curve.
    func toggleSidebar() {
        // Settings keeps its list on screen; the hide button is its back button then.
        guard !settingsOpen else { return }
        withAnimation(Motion.select) { sidebarVisible.toggle() }
    }

    /// Settings…, ⌘,: Settings takes the canvas column, and the sidebar column shows its list.
    /// `pane` picks the pane to show; nil keeps the last one.
    func openSettings(_ pane: SettingsPane? = nil) {
        if let pane { settingsPane = pane }
        settingsOpen = true
    }

    /// The back button and Escape: back to the meeting.
    func closeSettings() {
        settingsOpen = false
    }

    /// False while the meeting records or transcribes (or waits to): its files are in use.
    func canTrash(_ id: String) -> Bool { !recorder.isBusy(id) }

    /// The tooltip on Move to Trash: why it's off, when it is.
    func trashHelp(_ id: String?) -> String {
        guard let id, recorder.isBusy(id) else { return "Move this meeting to the Trash (⌘⌫)" }
        return recorder.meetingID == id ? "Stop recording before moving this meeting to the Trash"
            : "Wait for transcription to finish before moving this meeting to the Trash"
    }

    /// Meeting > Move to Trash (⌘⌫) and the sidebar row's menu. A failure shows the
    /// system's reason, and the meeting stays. A meeting that records or transcribes stays.
    func trash(_ id: String) {
        trashRequests.append(id)
        guard canTrash(id) else { return }
        do {
            try moveToTrash(id)
        } catch {
            NSApp.presentError(error)
        }
    }

    /// Moves a meeting to the Trash, after its open notes are saved, and reloads.
    func moveToTrash(_ id: String) throws {
        beforeTrash?(id)
        try library.moveToTrash(id)
        if selection == id { selection = nil }
        reload()
    }

    /// The notes canvas saved a meeting's notes: keep the app's copy the same, so nothing
    /// that saves the meeting later writes older notes.
    func notesSaved(_ text: String, for id: String) {
        guard let index = meetings.firstIndex(where: { $0.id == id }) else { return }
        meetings[index].notes = text
    }

    func reload() {
        let loaded = library.loadAll()
        meetings = loaded.meetings
        unreadable = loaded.unreadable
        ownTodo = library.readOwnTodo()
        learnOwnAddress()
    }

    /// Adds the address on nearly every meeting in the library to the user's own
    /// (`Identity.ownAddress`): the fallback for a calendar that never says which is theirs.
    /// Only while no own address is known (see `Identity.ownAddress`).
    func learnOwnAddress() {
        guard AppDefaults.ownAddresses.isEmpty, let guess = Identity.ownAddress(in: meetings.map(\.info)) else { return }
        AppDefaults.foundAddresses.insert(guess)
    }

    /// Settings > General > Your name, as typed. Empty shows Me on transcripts.
    var myName: String {
        get { AppDefaults.shared.string(forKey: AppDefaults.meNameKey) ?? "" }
        set {
            let name = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if name != myName { AppDefaults.shared.set(name, forKey: AppDefaults.meNameKey) }
        }
    }

    /// What Your name shows before one is typed: the Mac account's name the model is told.
    var namePlaceholder: String {
        let name = AppDefaults.userName
        return name.isEmpty ? "Me" : name
    }

    /// Settings > General > Your email addresses: the ones in use, separated by commas.
    /// Typing replaces the found ones; clearing the field goes back to them.
    var myAddresses: String {
        get { Identity.text(AppDefaults.ownAddresses) }
        set {
            let typed = Set(Identity.addresses(in: newValue))
            guard typed != AppDefaults.ownAddresses || typed.isEmpty else { return }
            AppDefaults.typedAddresses = typed.isEmpty ? nil : typed
        }
    }

    private func regroup() {
        regroupCount += 1
        visibleMeetings = SidebarFolders.filter(meetings, folder: folder)
        dayGroups = DayGroups.days(visibleMeetings, now: now, calendar: .current)
        sidebarOrder = dayGroups.flatMap(\.meetings).map(\.id)
    }

    /// Opens a meeting: a click on its row, or Return on the selected one. The canvas shows
    /// the selected meeting; once it has a text view it takes keyboard focus here too.
    func open(_ id: String) {
        showingTodos = false
        selection = id
    }

    /// The open meeting, if any.
    var selectedMeeting: Meeting? {
        guard let selection else { return nil }
        return meetings.first { $0.id == selection }
    }

    /// Switches the canvas, sliding the view pill's segment with the kit's selection curve.
    func show(_ mode: CanvasMode) {
        settingsOpen = false
        withAnimation(Motion.select) { canvasMode = mode }
    }

    /// New Meeting (⌘N, the sidebar's new meeting button): a meeting page for notes, without
    /// recording, filed in the folder the sidebar shows. It opens on My notes.
    @discardableResult
    func newMeeting(now: Date = Date(), title: String = Meeting.untitled, attendees: [String] = []) -> Meeting? {
        let meeting = Meeting(info: MeetingInfo(title: title, start: now, attendees: attendees, folder: folder))
        // The full save is safe here: a new id gets a new folder, so there's nothing to overwrite.
        guard (try? library.save(meeting)) != nil else { return nil }
        settingsOpen = false
        let index = meetings.firstIndex { $0.info.start <= meeting.info.start } ?? meetings.endIndex
        meetings.insert(meeting, at: index)
        open(meeting.id)
        canvasMode = .notes
        return meeting
    }

    /// Renames a meeting on disk and in the sidebar. Spaces are tidied; an empty title is
    /// ignored (the old one stays, nothing is written). The folder on disk keeps its name.
    func rename(_ id: String, to title: String) {
        let cleaned = MeetingTitle.clean(title)
        guard !cleaned.isEmpty else { return }
        update(id) { $0.info.title = cleaned }
    }

    /// Meeting > Rename Meeting…: the open meeting's title turns editable. The header lives
    /// on Summary and My notes, so Transcript switches to My notes first.
    func requestRename() { request(.rename) }

    /// Meeting > Show Attendees: opens the date chip's list of attendees.
    func requestAttendees() { request(.attendees) }

    /// Meeting > Move to Folder > New Folder…: asks for a folder name.
    func requestNewFolder() { request(.newFolder) }

    /// The meeting header calls this once it has acted on `headerRequest`.
    func headerRequestHandled() {
        if let headerRequest { handledHeaderRequests.append(headerRequest) }
        headerRequest = nil
    }

    private func request(_ request: HeaderRequest) {
        headerRequest = request
        if canvasMode == .transcript { show(.notes) }
    }

    /// Files a meeting in a sidebar folder, or takes it out of one (nil).
    func setFolder(_ id: String, to name: String?) {
        let cleaned = name.map(MeetingTitle.clean).flatMap { $0.isEmpty ? nil : $0 }
        update(id) { $0.info.folder = cleaned }
    }

    /// Start Recording (⇧⌘R, the canvas header's Record button), or Stop while a meeting
    /// records. It records into the open meeting when that has no audio yet
    /// (`RecordingRules`), otherwise into a new meeting titled with the date and time.
    func startRecording() {
        if recorder.isRecording {
            recorder.stop()
        } else {
            record(.startRecording)
        }
    }

    /// The meeting Start Recording would record into, or nil for a new one.
    var recordingTarget: String? {
        guard let meeting = selectedMeeting, !settingsOpen else { return nil }
        let audio = library.audioURL(for: meeting.id)
        let files = audio.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []
        let transcript = library.notesURL(for: meeting.id)?.deletingLastPathComponent()
            .appending(path: MeetingFolder.transcriptJSON)
        let hasTranscript = transcript.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        return RecordingRules.canRecord(into: meeting, hasAudio: RecordingRules.hasSegments(files),
                                        hasTranscript: hasTranscript) ? meeting.id : nil
    }

    /// Starts a recording now, or opens the permissions sheet when access is missing. The
    /// sheet's Start Recording comes back with `fromSheet`: it needs only the microphone, and
    /// system audio never blocks (it's a warning if call audio can't start).
    func record(_ request: RecordRequest, fromSheet: Bool = false) {
        guard !recorder.isRecording else { return }
        let ready = fromSheet ? recorder.micReady() : recorder.permissionsReady()
        guard ready else {
            permissionsRequest = request
            return
        }
        permissionsRequest = nil
        do {
            try recorder.start(into: request == .quickNote ? nil : recordingTarget, quickNote: request == .quickNote)
            meetingPrompt?.hide()
            detectedCall = nil
        } catch {
            print("RECORDER couldn't start: \(error.localizedDescription)")
        }
    }

    /// A word or a timestamp in the Transcript view was clicked: play from `time`. Playback is
    /// wired in after calls; until then the transcript only shows the time.
    func seek(_ time: TimeInterval) { lastSeek = time }

    /// Quick Note (⌥⌘N, the canvas header's mic): a new meeting that records right away.
    func quickNote() {
        record(.quickNote)
    }

    /// Saves a change to one meeting's details (`meeting.json` only, never the notes or other
    /// files from this copy), then puts it back in `meetings` so the sidebar refreshes. A
    /// failed save changes nothing.
    private func update(_ id: String, _ change: (inout Meeting) -> Void) {
        guard let index = meetings.firstIndex(where: { $0.id == id }) else { return }
        var meeting = meetings[index]
        change(&meeting)
        guard meeting.info != meetings[index].info, (try? library.saveInfo(meeting)) != nil else { return }
        meetings[index] = meeting
    }
}

/// What a meeting's page shows about its speakers (`AppModel.speakerNotice`).
enum SpeakerNotice: Equatable {
    case hidden
    /// The call audio couldn't be split: "Speakers couldn't be told apart", with Retry. The reason is its tooltip.
    case retry(String)
    /// The Name speakers card. `callAppOff` adds the line about Name speakers from Zoom and Meet.
    case review(rows: [ReviewRow], callAppOff: Bool)

    var rows: [ReviewRow] { if case let .review(rows, _) = self { rows } else { [] } }
    var isRetry: Bool { if case .retry = self { true } else { false } }
    var callAppOff: Bool { if case let .review(_, off) = self { off } else { false } }
}

/// Why Find Speakers couldn't split a meeting's call audio.
enum FindSpeakersFailure: LocalizedError {
    case noCallAudio
    case stitch(String)
    case noTranscript

    var errorDescription: String? {
        switch self {
        case .noCallAudio: "This meeting has no call audio."
        case let .stitch(reason): "The call audio couldn't be put together: \(reason)"
        case .noTranscript: "This meeting's transcript couldn't be read."
        }
    }
}

/// A call voice in the open transcript: whose block is selected or playing.
struct TranscriptSpeaker: Equatable {
    var meetingID: String
    var key: String
    /// The name it shows under ("Speaker 2" when it has none).
    var label: String
}

/// A call waiting to be recorded: the app using the microphone, when detection can name it.
struct DetectedCall: Equatable {
    var appName: String?
}

/// What the permissions sheet starts once access is given.
enum RecordRequest: Identifiable, Equatable {
    case startRecording, quickNote

    var id: Self { self }
}
