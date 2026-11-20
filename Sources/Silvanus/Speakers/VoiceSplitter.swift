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

    nonisolated var isModelDownloaded: Bool {
        let dir = OfflineDiarizerModels.defaultModelsDirectory().appending(path: Repo.diarizer.folderName)
        return ModelNames.OfflineDiarizer.requiredModels.allSatisfy {
            FileManager.default.fileExists(atPath: dir.appending(path: $0).path)
        }
    }

    /// Downloads the models if needed (no progress is reported). The manager isn't Sendable,
    /// so each `split` loads its own from the cache on disk.
    func prepare() async throws {
        try await OfflineDiarizerManager(config: .default).prepareModels()
    }

    /// Whether a split failed only because the track has no speech (a silent call track):
    /// that's no voices, not a failure.
    static func isNoSpeech(_ error: any Error) -> Bool {
        guard let error = error as? OfflineDiarizationError, case .noSpeechDetected = error else { return false }
        return true
    }

    /// FluidAudio's own 0.6 merged distinct people on real calls; 0.8 separated them.
    static let defaultThreshold = 0.8

    /// Clustering settings to try instead of the app's default (a headless debug path).
    /// `threshold` is a cosine similarity in (0, 1.41]: FluidAudio cuts the clustering at
    /// distance sqrt(2 - 2 * threshold), so higher gives more speakers and lower gives fewer.
    struct Clustering: Sendable {
        var threshold: Double?
        var minSpeakers: Int?
        var maxSpeakers: Int?
        var numSpeakers: Int?
    }

    /// Who spoke when in one audio file, with each voice's embedding (from its first
    /// segment: in 0.13.5 every segment of a cluster carries the cluster's average).
    /// `clustering` overrides the default settings (threshold 0.8 unless it gives one); nil keeps them.
    func split(_ url: URL, clustering: Clustering? = nil) async throws -> (segments: [VoiceSegment], voices: MeetingVoices) {
        var config = OfflineDiarizerConfig.default
        config.clustering.threshold = Self.defaultThreshold
        if let c = clustering {
            if let t = c.threshold { config.clustering.threshold = t }
            config.clustering.minSpeakers = c.minSpeakers
            config.clustering.maxSpeakers = c.maxSpeakers
            config.clustering.numSpeakers = c.numSpeakers
        }
        let diarizer = OfflineDiarizerManager(config: config)
        try await diarizer.prepareModels()
        let result = try await diarizer.process(url)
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
