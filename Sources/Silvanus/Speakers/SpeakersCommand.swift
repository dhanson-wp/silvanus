import Foundation
import SilvanusKit

/// Splits a meeting's call audio into voices, headless.
///
///   APP_STORE=<dir> APP_SPEAKERS=<meeting id> Silvanus
/// stitches the meeting's audio when `audio/system.caf` isn't there yet, splits it into
/// voices (loading the diarizer model, downloading it the first time), saves
/// `<meeting>/voices.json`, and prints one line per voice: its key and talk time.
/// An existing `audio/system.caf` is reused as is, not stitched again.
/// APP_SPEAKERS_THRESHOLD (Double), APP_SPEAKERS_MIN, APP_SPEAKERS_MAX, and APP_SPEAKERS_COUNT
/// (Int) try other clustering settings (see `VoiceSplitter.Clustering`; the default is 0.6,
/// and a higher threshold gives more voices). They are printed on the SPEAKERS line.
/// Never opens the microphone or call audio.
enum SpeakersCommand {
    static func runIfRequested() -> Int32? {
        let env = ProcessInfo.processInfo.environment
        guard let id = env["APP_SPEAKERS"], !id.isEmpty else { return nil }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SPEAKERS refused: set APP_STORE")
            return 1
        }
        var code: Int32?
        Task { code = await run(id) }
        while code == nil { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        return code ?? 1
    }

    private static func run(_ id: String) async -> Int32 {
        let library = MeetingLibrary(root: Store.root)
        guard let audio = library.audioURL(for: id) else {
            print("SPEAKERS FAIL no meeting \(id)")
            return 1
        }
        do {
            let started = Date()
            var system = audio.appending(path: "system.caf")
            if !FileManager.default.fileExists(atPath: system.path) {
                guard let stitched = try await AfterCall.stitch(in: audio).system else {
                    print("SPEAKERS FAIL no call audio in \(audio.lastPathComponent)")
                    return 1
                }
                system = stitched
            }
            let splitter = VoiceSplitter.shared
            let downloaded = splitter.isModelDownloaded
            try await splitter.prepare()
            print("SPEAKERS model \(downloaded ? "loaded" : "downloaded and loaded")")
            let env = ProcessInfo.processInfo.environment
            let clustering = VoiceSplitter.Clustering(
                threshold: env["APP_SPEAKERS_THRESHOLD"].flatMap(Double.init),
                minSpeakers: env["APP_SPEAKERS_MIN"].flatMap(Int.init),
                maxSpeakers: env["APP_SPEAKERS_MAX"].flatMap(Int.init),
                numSpeakers: env["APP_SPEAKERS_COUNT"].flatMap(Int.init))
            let settings = [clustering.threshold.map { "threshold \($0)" }, clustering.minSpeakers.map { "min \($0)" },
                            clustering.maxSpeakers.map { "max \($0)" }, clustering.numSpeakers.map { "count \($0)" }]
                .compactMap { $0 }
            let custom = !settings.isEmpty
            let (_, voices) = try await splitter.split(system, clustering: custom ? clustering : nil)
            try library.saveMeetingVoices(voices, for: id)
            print("SPEAKERS \(voices.voices.count) voices in \(Int(Date().timeIntervalSince(started))) s, settings: \(custom ? settings.joined(separator: ", ") : "default")")
            for key in voices.voices.keys.sorted(by: { (VoiceNames.ordinal($0) ?? 0) < (VoiceNames.ordinal($1) ?? 0) }) {
                let segments = voices.voices[key]?.segments ?? []
                let talk = segments.reduce(0) { $0 + ($1[1] - $1[0]) }
                print(String(format: "%@  %.1fs  %d segments", key, talk, segments.count))
            }
            return voices.voices.isEmpty ? 1 : 0
        } catch {
            print("SPEAKERS FAIL \(error.localizedDescription)")
            return 1
        }
    }
}
