import Foundation
import SilvanusKit

/// Tells a meeting's speakers apart and names them, headless.
///
///   APP_STORE=<dir> APP_SPEAKERS=<meeting id> Silvanus
/// stitches the meeting's audio when `audio/system.caf` isn't there yet, then runs the
/// after-call pass's speakers step (`SpeakerPass.run`) on its transcript: splits the call
/// side into voices (loading the diarizer model, downloading it the first time), names each
/// one, and saves `voices.json`, `meeting.json`, and the transcript. It prints one line per
/// voice: `s1  42.0s  Sam Rivera  (callApp)`, then each saved person's cosine distance from it
/// (their closest print from another meeting, as `VoiceSimilarity` compares them), nearest
/// first: what the saved-voice threshold is tuned on. The meeting needs a transcript (APP_TRANSCRIBE).
/// An existing `audio/system.caf` is reused as is, not stitched again.
/// APP_SPEAKERS_THRESHOLD (Double), APP_SPEAKERS_MIN, APP_SPEAKERS_MAX, and APP_SPEAKERS_COUNT
/// (Int) try other clustering settings (see `VoiceSplitter.Clustering`; the default is 0.8,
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
        guard let transcript = library.readTranscript(id: id) else {
            print("SPEAKERS FAIL no transcript for \(id): run APP_TRANSCRIBE first")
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
            let split = SpeakerPass.Split(run: { url in
                try await VoiceSplitter.shared.split(url, clustering: custom ? clustering : nil)
            })
            // Read before the pass teaches this meeting's voices, which would match themselves.
            let book = library.readVoiceBook()
            let t = await SpeakerPass.run(meetingID: id, library: library, transcript: transcript, systemTrack: system,
                                          split: split, me: AppDefaults.meName)
            if let error = t.voiceError {
                print("SPEAKERS FAIL \(error)")
                return 1
            }
            let speakers = library.meeting(id: id)?.info.speakers ?? [:]
            let found = library.readMeetingVoices(id: id)
            func distances(_ key: String) -> String {
                guard let found, let embedding = found.voices[key]?.embedding else { return "" }
                let near = book.voices.compactMap { saved -> (String, Float)? in
                    let ds = saved.prints.filter { $0.model == found.model && $0.meetingID != id }
                        .map { VoiceSimilarity.cosineDistance(embedding, $0.embedding) }
                    return ds.min().map { (saved.name, $0) }
                }.sorted { $0.1 < $1.1 }
                return near.isEmpty ? "" : "  saved: " + near.map { String(format: "%@ %.3f", $0.0, max(0, $0.1)) }.joined(separator: ", ")
            }
            print("SPEAKERS \(t.voices.count) voices in \(Int(Date().timeIntervalSince(started))) s, settings: \(custom ? settings.joined(separator: ", ") : "default")")
            for key in t.voices.keys.sorted(by: { (VoiceNames.ordinal($0) ?? 0) < (VoiceNames.ordinal($1) ?? 0) }) {
                guard let voice = t.voices[key] else { continue }
                let name = speakers[key] ?? "Speaker \(VoiceNames.ordinal(key) ?? 1)"
                let source = voice.naming.source?.rawValue ?? voice.naming.suggestion.map { "suggested: \($0)" } ?? "unnamed"
                print(String(format: "%@  %.1fs  %@  (%@)", key, voice.talk, name, source) + distances(key))
            }
            return t.voices.isEmpty ? 1 : 0
        } catch {
            print("SPEAKERS FAIL \(error.localizedDescription)")
            return 1
        }
    }
}
