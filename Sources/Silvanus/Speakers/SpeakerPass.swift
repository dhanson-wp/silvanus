import Foundation
import SilvanusKit

/// The speakers step of the after-call pass: splits the call side by voice, names each voice
/// (`SpeakerNaming`), and saves the names, the meeting's voices, and what the saved voices learn.
enum SpeakerPass {
    /// Splits a call track into voices. `.live` is the diarizer; checks pass a fake, so they
    /// never load or download its model.
    struct Split {
        var run: (URL) async throws -> (segments: [VoiceSegment], voices: MeetingVoices)

        static var live: Split {
            Split(run: { url in try await VoiceSplitter.shared.split(url, clustering: nil) })
        }
    }

    /// What `AfterCall.run` calls after the words: `run` when Tell Speakers Apart is on, a
    /// split was given, and the call side was recorded and has words; otherwise the transcript as it is.
    static func runIfOn(meetingID: String, library: MeetingLibrary, transcript: Transcript, systemTrack: URL?,
                        split: Split?, me: String) async -> Transcript {
        guard AppDefaults.tellSpeakersApart, let split, let systemTrack, hasCallWords(transcript) else { return transcript }
        return await run(meetingID: meetingID, library: library, transcript: transcript, systemTrack: systemTrack,
                         split: split, me: me)
    }

    /// Whether anyone on the call side said a word. A Quick Note or an in-person meeting
    /// records a call track too, but there's no one in it to tell apart.
    static func hasCallWords(_ t: Transcript) -> Bool {
        t.lines.contains { $0.side == .them && !$0.words.isEmpty }
    }

    /// Splits `systemTrack` into voices and names them. With no call-side words there's
    /// nothing to split: the transcript goes back to one call side, with no voices and no error. Saves `<meeting>/voices.json`, the
    /// names into `meeting.json` `speakers`, the people who joined into an empty `attendees`,
    /// and what the call app named into the saved voices when Remember Voices is on; then
    /// `transcript.json` and `transcript.md`. A name the user gave a voice (`.you` in the last
    /// transcript) moves to the new voice that is clearly the same one (`VoiceSplit.carry`), or
    /// becomes that voice's suggestion; every other voice name is worked out again. Never
    /// throws: a failed split gives the transcript with one call side and `voiceError` set, and
    /// leaves the names, the last voices, and `voices.json` as they were, for the next try. A
    /// call track the diarizer finds no speech on is no voices, not a failure.
    /// `meeting.json` also says whether a voice still needs a name (the sidebar's marker), and
    /// a new split shows the Name speakers card again (`speakersReviewed` off).
    /// `me` names the mic side when the meeting doesn't.
    @discardableResult
    static func run(meetingID: String, library: MeetingLibrary, transcript: Transcript, systemTrack: URL,
                    split: Split, me: String) async -> Transcript {
        // What the last split found, read before anything is written over it: transcript.json
        // says which names the user gave (a rename marks them there), voices.json where each voice spoke.
        let saved = library.readTranscript(id: meetingID)?.voices ?? [:]
        let prior = saved.isEmpty ? transcript.voices : saved
        let priorSegments = library.readMeetingVoices(id: meetingID)?.voices.mapValues(\.segments) ?? [:]
        // A rerun starts from one call side again.
        var plain = transcript
        plain.lines = plain.lines.map { var line = $0; line.speaker = nil; return line }
        plain.voices = [:]
        plain.voiceError = nil

        guard hasCallWords(transcript) else {
            if var meeting = library.meeting(id: meetingID), meeting.info.speakersNeedNames {
                meeting.info.speakersNeedNames = false
                try? library.saveInfo(meeting)
            }
            if plain != transcript { save(plain, meetingID: meetingID, library: library, me: me) }
            return plain
        }

        let found: (segments: [VoiceSegment], voices: MeetingVoices)
        do {
            found = try await split.run(systemTrack)
        } catch where VoiceSplitter.isNoSpeech(error) {
            found = ([], MeetingVoices(model: VoiceSplitter.model, voices: [:]))
        } catch {
            plain.voices = prior
            plain.voiceError = error.localizedDescription
            // Nothing to name until a split works: the sidebar shows no marker meanwhile.
            if var meeting = library.meeting(id: meetingID), meeting.info.speakersNeedNames {
                meeting.info.speakersNeedNames = false
                try? library.saveInfo(meeting)
            }
            save(plain, meetingID: meetingID, library: library, me: me)
            return plain
        }

        // Read after the split, which takes a while, so a change made meanwhile is kept.
        guard var meeting = library.meeting(id: meetingID) else { return plain }
        var voiced = TranscriptBuilder.withVoices(plain, segments: found.segments)
        let segments = VoiceSplit.mergeFragments(found.segments)
        let samples = library.readCallAppLog(id: meetingID)
        let myNames = AppDefaults.myNames
        if meeting.info.attendees.isEmpty, samples.contains(where: \.ok) {
            meeting.info.attendees = CallAppVote.othersJoined(samples, myNames: myNames)
        }

        let remember = AppDefaults.rememberVoices
        var book = remember ? library.readVoiceBook() : VoiceBook()
        let embeddings = found.voices.voices.mapValues(\.embedding)
        let result = SpeakerNaming.name(NamingInput(
            segments: segments, info: voiced.voices, embeddings: embeddings, model: found.voices.model,
            samples: samples, book: book, invitees: meeting.info.attendees, myNames: myNames,
            ownAddresses: AppDefaults.ownAddresses))

        // The names the user gave, followed to the new keys; every other voice name is dropped.
        var newSegments: [String: [[TimeInterval]]] = [:]
        for s in segments { newSegments[s.key, default: []].append([s.start, s.end]) }
        let given = meeting.info.speakers.filter { key, name in
            VoiceNames.ordinal(key) != nil && prior[key]?.naming.source == .you
                && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let carried = VoiceSplit.carry(given, old: priorSegments, new: newSegments)
        meeting.info.speakers = meeting.info.speakers.filter { VoiceNames.ordinal($0.key) == nil }

        // Names the user gave win, and are never taught here (a rename teaches).
        var info = result.info
        var teach = result.teach
        for key in info.keys {
            if let name = carried.names[key] {
                meeting.info.speakers[key] = name
                info[key]?.naming = VoiceNaming(source: .you)
                teach[key] = nil
            } else if let name = result.names[key] {
                meeting.info.speakers[key] = name
            } else if let name = carried.suggestions[key] {
                info[key]?.naming.suggestion = name
            }
        }
        voiced.voices = info
        // New voices: the Name speakers card shows again for any left without a name.
        meeting.info.speakersNeedNames = SpeakerReview.needsNames(voiced, speakers: meeting.info.speakers)
        meeting.info.speakersReviewed = false

        // The meeting's voices under the transcript's keys: a fragment folded into a voice is part of it.
        var mine: [String: MeetingVoice] = [:]
        for s in segments {
            guard let embedding = embeddings[s.key] else { continue }
            mine[s.key, default: MeetingVoice(embedding: embedding, segments: [])].segments.append([s.start, s.end])
        }
        try? library.saveMeetingVoices(MeetingVoices(model: found.voices.model, voices: mine), for: meetingID)
        try? library.saveInfo(meeting)
        if remember, !teach.isEmpty {
            for (key, name) in teach {
                guard let embedding = embeddings[key] else { continue }
                book.teach(name: name, embedding: embedding, meetingID: meetingID, model: found.voices.model, date: .now)
            }
            try? library.saveVoiceBook(book)
        }
        save(voiced, meetingID: meetingID, library: library, me: me)
        return voiced
    }

    /// Writes `transcript.json`, and `transcript.md` labeled as the meeting says.
    static func save(_ t: Transcript, meetingID: String, library: MeetingLibrary, me: String) {
        guard let meeting = library.meeting(id: meetingID) else { return }
        try? library.saveTranscript(t, markdown: markdown(t, info: meeting.info, me: me), for: meetingID)
    }

    /// `transcript.md`'s text: the mic side and the call side named as the meeting says, and
    /// each call voice by its name or "Speaker N".
    static func markdown(_ t: Transcript, info: MeetingInfo, me: String) -> String {
        let names = AppDefaults.speakerNames(info, me: me)
        return t.markdown(me: names.me, them: names.them, speakers: info.speakers) + "\n"
    }

    /// Saved voices from another voice model can't be compared with new ones. Each stale print
    /// is rebuilt from its meeting's call audio, when `audio/system.caf` and `voices.json` are
    /// still there: the audio is split again, and the new voice covering more than half of the
    /// old voice's talk (`VoiceSplit.follow`) gives the embedding, under the same name. Prints
    /// that can't be rebuilt, or have no such voice, are dropped, and so are people left with none. A split that fails keeps its prints as
    /// they are (they never match, and the next launch tries again). Counts are prints.
    @discardableResult
    static func rebuildStale(library: MeetingLibrary, split: Split, model: String) async -> (rebuilt: Int, removed: Int) {
        let stale = library.readVoiceBook().stale(model: model)
        guard !stale.isEmpty else { return (0, 0) }
        var splits: [String: MeetingVoices?] = [:]
        // Each stale print's new embedding, or nil to drop it. Keyed by person and meeting.
        var outcome: [String: [Float]?] = [:]
        func key(_ name: String, _ meetingID: String) -> String { name.lowercased() + "\n" + meetingID }

        for voice in stale {
            for print in voice.prints where print.model != model {
                let id = print.meetingID
                // The old voice: the meeting's voice keys with this name, and their stored segments.
                guard let audio = library.audioURL(for: id)?.appending(path: "system.caf"),
                      FileManager.default.fileExists(atPath: audio.path),
                      let old = library.readMeetingVoices(id: id),
                      let meeting = library.meeting(id: id) else { outcome[key(voice.name, id)] = .some(nil); continue }
                let was = meeting.info.speakers
                    .filter { VoiceNames.ordinal($0.key) != nil && $0.value.caseInsensitiveCompare(voice.name) == .orderedSame }
                    .flatMap { old.voices[$0.key]?.segments ?? [] }
                guard !was.isEmpty else { outcome[key(voice.name, id)] = .some(nil); continue }
                if splits[id] == nil { splits[id] = .some(try? await split.run(audio).voices) }
                // A split that failed leaves the print for the next launch.
                guard let fresh = splits[id] ?? nil else { continue }
                // The new voice covering more than half of the old one's talk; else the print is dropped.
                let to = VoiceSplit.follow(was, into: fresh.voices.mapValues(\.segments))
                let embedding: [Float]? = to.flatMap { $0.share > VoiceSplit.carryShare ? fresh.voices[$0.key]?.embedding : nil }
                outcome[key(voice.name, id)] = .some(embedding)
            }
        }

        // Read again: the after-call pass may have taught a voice while the audio was split.
        var book = library.readVoiceBook()
        var rebuilt = 0, removed = 0
        for v in book.voices.indices {
            let name = book.voices[v].name
            book.voices[v].prints = book.voices[v].prints.compactMap { print in
                guard print.model != model, let result = outcome[key(name, print.meetingID)] else { return print }
                guard let embedding = result else { removed += 1; return nil }
                rebuilt += 1
                return VoicePrint(meetingID: print.meetingID, embedding: embedding, model: model, date: print.date)
            }
        }
        book.voices.removeAll { $0.prints.isEmpty }
        try? library.saveVoiceBook(book)
        return (rebuilt, removed)
    }

    /// Once at launch, in the background: rebuilds saved voices from an older voice model,
    /// when Remember Voices is on. Never in test, snapshot, or self-test runs.
    static func rebuildStaleAtLaunch(library: MeetingLibrary) {
        guard !AppDefaults.isTest, AppDefaults.rememberVoices,
              !library.readVoiceBook().stale(model: VoiceSplitter.model).isEmpty else { return }
        Task(priority: .background) {
            await rebuildStale(library: library, split: .live, model: VoiceSplitter.model)
        }
    }
}
