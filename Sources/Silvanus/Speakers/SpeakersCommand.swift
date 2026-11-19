import Foundation
import SilvanusKit

/// Splits a meeting's call audio into voices, headless.
///
///   APP_STORE=<dir> APP_SPEAKERS=<meeting id> Silvanus
/// stitches the meeting's audio when `audio/system.caf` isn't there yet, splits it into
/// voices (loading the diarizer model, downloading it the first time), saves
/// `<meeting>/voices.json`, and prints one line per voice: its key and talk time.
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
            let (_, voices) = try await splitter.split(system)
            try library.saveMeetingVoices(voices, for: id)
            print("SPEAKERS \(voices.voices.count) voices in \(Int(Date().timeIntervalSince(started))) s")
            for key in voices.voices.keys.sorted(by: { (VoiceNames.ordinal($0) ?? 0) < (VoiceNames.ordinal($1) ?? 0) }) {
                let talk = voices.voices[key]?.segments.reduce(0) { $0 + ($1[1] - $1[0]) } ?? 0
                print(String(format: "%@  %.1fs", key, talk))
            }
            return voices.voices.isEmpty ? 1 : 0
        } catch {
            print("SPEAKERS FAIL \(error.localizedDescription)")
            return 1
        }
    }
}
