import FluidAudio
import Foundation
import SilvanusKit

/// Splits a call track into voices with FluidAudio's offline diarizer (pyannote community
/// preset, segments never overlap). The models download once, then everything runs offline.
actor VoiceSplitter {
    static let shared = VoiceSplitter()
    /// What a meeting's `voices.json` records as `model`: the diarizer and the library version.
    static let model = "pyannote-community-1 (FluidAudio 0.13.5)"
    /// Stretches shorter than this are noise, not speech.
    static let minSegment: TimeInterval = 0.3
    /// Only touched inside this actor; the manager itself isn't Sendable.
    nonisolated(unsafe) private var manager: OfflineDiarizerManager?

    nonisolated var isModelDownloaded: Bool {
        let dir = OfflineDiarizerModels.defaultModelsDirectory().appending(path: Repo.diarizer.folderName)
        return ModelNames.OfflineDiarizer.requiredModels.allSatisfy {
            FileManager.default.fileExists(atPath: dir.appending(path: $0).path)
        }
    }

    /// Loads the models, downloading them first if needed. The download reports no progress.
    func prepare() async throws {
        if manager != nil { return }
        let diarizer = OfflineDiarizerManager(config: .default)
        try await diarizer.prepareModels()
        manager = diarizer
    }

    /// Who spoke when in one audio file, with each voice's embedding (from its first
    /// segment: in 0.13.5 every segment of a cluster carries the cluster's average).
    func split(_ url: URL) async throws -> (segments: [VoiceSegment], voices: MeetingVoices) {
        try await prepare()
        guard let manager else { return ([], MeetingVoices(model: Self.model, voices: [:])) }
        let result = try await manager.process(url)
        let kept = result.segments
            .filter { TimeInterval($0.endTimeSeconds - $0.startTimeSeconds) >= Self.minSegment }
            .sorted { $0.startTimeSeconds < $1.startTimeSeconds }
        let keys = VoiceSplit.keys(from: kept.map { (id: $0.speakerId, start: TimeInterval($0.startTimeSeconds)) })
        var segments: [VoiceSegment] = []
        var voices: [String: MeetingVoice] = [:]
        for s in kept {
            guard let key = keys[s.speakerId] else { continue }
            let start = TimeInterval(s.startTimeSeconds), end = TimeInterval(s.endTimeSeconds)
            segments.append(VoiceSegment(key: key, start: start, end: end))
            voices[key, default: MeetingVoice(embedding: s.embedding, segments: [])].segments.append([start, end])
        }
        return (segments, MeetingVoices(model: Self.model, voices: voices))
    }
}
