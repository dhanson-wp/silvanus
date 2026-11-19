import AppKit
import Foundation
import SilvanusKit

/// Every defaults read and write in the app goes through `AppDefaults.shared`,
/// including `@AppStorage(..., store: AppDefaults.shared)`.
/// Test, snapshot, and self-test runs (APP_STORE, APP_SNAPSHOT, or --selftest)
/// use their own suite, cleared at launch, so they never change the settings
/// of the copy people use and always start from the defaults.
enum AppDefaults {
    nonisolated static let testSuite = "com.derekhanson.silvanus.test"

    /// True for test, snapshot, and self-test runs.
    nonisolated static var isTest: Bool {
        let env = ProcessInfo.processInfo.environment
        return !(env["APP_STORE"] ?? "").isEmpty
            || !(env["APP_SNAPSHOT"] ?? "").isEmpty
            || CommandLine.arguments.contains("--selftest")
    }

    static let shared: UserDefaults = {
        guard isTest, let suite = UserDefaults(suiteName: testSuite) else { return .standard }
        suite.removePersistentDomain(forName: testSuite)
        return suite
    }()
}

/// What Settings > Appearance offers: follow the Mac, or always light or dark.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// nil follows the Mac.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// Makes every window of the app use this appearance.
    @MainActor func apply() {
        NSApplication.shared.appearance = nsAppearance
    }
}

/// The settings that have a Settings pane. Reads and writes go through `AppDefaults.shared`.
extension AppDefaults {
    static let appearanceKey = "appearance.mode"
    static let showInDockKey = "general.showInDock"
    static let promptOnMeetingKey = "general.promptOnMeeting"
    static let stopWhenCallEndsKey = "general.stopWhenCallEnds"
    static let settingsPaneKey = "settings.pane"
    static let meNameKey = "meName"
    /// The model file chosen in Settings > Summaries; unset uses the one Silvanus downloaded.
    nonisolated static let modelFileKey = "summaries.modelFile"
    /// True once Home's model card was put away: by Not Now, or because a model is in place.
    static let modelSetupHiddenKey = "summaries.setupHidden"

    /// The name the transcript shows for the mic side: the name set in Settings > General,
    /// or "Me" until one is set.
    static var meName: String {
        let name = shared.string(forKey: meNameKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Me" : name
    }

    /// The user's real name, which the model is told: the one set in Settings > General, else
    /// this Mac's account name. Empty in test runs until one is set, so no real name shows up.
    static var userName: String {
        let name = shared.string(forKey: meNameKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty || isTest { return name }
        return NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The addresses Silvanus found on its own: the calendar's (`CalendarSource.ownAddresses`)
    /// and the library's (`Identity.ownAddress`). Each refresh adds to them.
    static let ownAddressesKey = "calendar.ownAddresses"
    /// The addresses typed in Settings > General. Once set, they're used instead of the found ones.
    static let typedAddressesKey = "identity.addresses"

    static var foundAddresses: Set<String> {
        get { Set(shared.stringArray(forKey: ownAddressesKey) ?? []) }
        set { shared.set(newValue.sorted(), forKey: ownAddressesKey) }
    }

    /// The addresses typed in Settings; nil until something is typed. Clearing the field
    /// goes back to the found ones.
    static var typedAddresses: Set<String>? {
        get { shared.stringArray(forKey: typedAddressesKey).map(Set.init) }
        set {
            if let newValue, !newValue.isEmpty { shared.set(newValue.sorted(), forKey: typedAddressesKey) }
            else { shared.removeObject(forKey: typedAddressesKey) }
        }
    }

    /// The user's own email addresses: the ones typed in Settings, else the ones found.
    /// They're left off a transcript's call side.
    static var ownAddresses: Set<String> {
        typedAddresses ?? foundAddresses
    }

    /// The names a meeting's transcript shows for its two sides.
    static func speakerNames(_ info: MeetingInfo, me: String = meName) -> (me: String, them: String) {
        SpeakerNames.resolve(info: info, defaultMe: me, ownAddresses: ownAddresses, myName: userName)
    }

    /// Who is who in a meeting's transcript, for the model that writes to-dos and summaries.
    /// `transcript` adds the call side's voices: the named people, and whether any is "Speaker N".
    static func speakers(_ info: MeetingInfo, me: String = meName, transcript: Transcript? = nil) -> Todos.Speakers {
        let names = speakerNames(info, me: me)
        let voices = transcript.map { VoiceNames.callSide($0, speakers: info.speakers) } ?? (named: [], unnamed: false)
        return Todos.Speakers(me: names.me, name: userName, them: names.them, others: voices.named, unnamed: voices.unnamed)
    }

    /// Every name the user goes by, for telling them apart from the people on the call: the
    /// mic side's label, their real name, and the names in their own addresses.
    static var myNames: [String] {
        [meName, userName].filter { !$0.isEmpty } + ownAddresses.sorted().map(SpeakerNames.personName)
    }

    static let tellSpeakersApartKey = "speakers.tellApart"
    static let readCallAppKey = "speakers.readCallApp"
    static let rememberVoicesKey = "speakers.remember"
    static let staleVoicesNoticeShownKey = "speakers.staleNoticeShown"

    /// Settings > Speakers shows its older-speech-model notice once; this says it has.
    static var staleVoicesNoticeShown: Bool {
        get { shared.bool(forKey: staleVoicesNoticeShownKey) }
        set { shared.set(newValue, forKey: staleVoicesNoticeShownKey) }
    }

    /// Settings > Speakers > Tell Speakers Apart: the after-call pass splits the call side
    /// into voices. On until it's turned off.
    static var tellSpeakersApart: Bool {
        get { shared.object(forKey: tellSpeakersApartKey) as? Bool ?? true }
        set { shared.set(newValue, forKey: tellSpeakersApartKey) }
    }

    /// Settings > Speakers > Name speakers from Zoom and Meet: read who the call app shows
    /// as talking while recording. Off until it's turned on.
    static var readCallApp: Bool {
        get { shared.object(forKey: readCallAppKey) as? Bool ?? false }
        set { shared.set(newValue, forKey: readCallAppKey) }
    }

    /// Settings > Speakers > Remember Voices: teach and match saved voices. On until it's
    /// turned off; turning it off keeps what's saved.
    static var rememberVoices: Bool {
        get { shared.object(forKey: rememberVoicesKey) as? Bool ?? true }
        set { shared.set(newValue, forKey: rememberVoicesKey) }
    }

    static var appearance: AppearanceChoice {
        get { AppearanceChoice(rawValue: shared.string(forKey: appearanceKey) ?? "") ?? .system }
        set { shared.set(newValue.rawValue, forKey: appearanceKey) }
    }

    /// Settings > General > Prompt when a meeting starts. On until it's turned off.
    static var promptOnMeeting: Bool {
        get { shared.object(forKey: promptOnMeetingKey) as? Bool ?? true }
        set { shared.set(newValue, forKey: promptOnMeetingKey) }
    }

    /// Settings > General > Stop when the call ends. On until it's turned off.
    static var stopWhenCallEnds: Bool {
        get { shared.object(forKey: stopWhenCallEndsKey) as? Bool ?? true }
        set { shared.set(newValue, forKey: stopWhenCallEndsKey) }
    }

    /// Saved only for now; the Dock icon follows it once that behavior lands.
    static var showInDock: Bool {
        get { shared.object(forKey: showInDockKey) as? Bool ?? true }
        set { shared.set(newValue, forKey: showInDockKey) }
    }
}
