import SilvanusKit
import SwiftUI

/// The top of a meeting's Transcript and Summary: what Silvanus has to say about its
/// speakers (`AppModel.speakerNotice`). While Find Speakers runs, "Finding speakers…"; after a
/// split that failed, "Speakers couldn't be told apart" with Retry (Transcript only); while a
/// voice with enough talk time has no name, the Name speakers card. Nothing otherwise.
struct MeetingSpeakers: View {
    @Environment(AppModel.self) private var model
    let meeting: Meeting
    /// Whether a failed split shows here (the Transcript) or not (the Summary).
    var showsRetry = true

    @State private var notice: (key: Key, value: SpeakerNotice)?

    /// Reads again for another meeting, a rename or Not Now, a new transcript, or the
    /// Name speakers from Zoom and Meet switch.
    private struct Key: Equatable {
        let id: String
        let revision: Int
        let info: MeetingInfo
        let transcript: Int
        let readCallApp: Bool
    }

    var body: some View {
        let key = Key(id: meeting.id, revision: model.speakersRevision, info: meeting.info,
                      transcript: meeting.transcriptMarkdown.count, readCallApp: model.readCallApp)
        // A stack, not a Group: an empty Group drops its modifiers, and the task would never run.
        VStack(alignment: .leading, spacing: 0) {
            if model.findingSpeakers.contains(meeting.id) {
                line(SpeakersWords.finding)
                    .padding(.top, Space.md)
            } else if let notice, notice.key.id == meeting.id {
                switch notice.value {
                case let .retry(reason) where showsRetry:
                    HStack(spacing: Space.md) {
                        line(SpeakersWords.notTold)
                            .help(reason)
                        Button("Retry") { model.findSpeakers(meeting.id) }
                            .buttonStyle(KitButtonStyle())
                            .disabled(!model.canFindSpeakers(meeting.id))
                            .help("Find this meeting's speakers again (⌥⌘S)")
                    }
                    .padding(.top, Space.md)
                case let .review(rows, callAppOff):
                    NameSpeakersCard(meetingID: meeting.id, rows: rows, callAppOff: callAppOff)
                default:
                    EmptyView()
                }
            }
        }
        .padding(.leading, Metric.contentX - Metric.canvasX)
        .padding(.trailing, Metric.contentTrailing)
        .task(id: key) { notice = (key, model.speakerNotice(for: meeting.id)) }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .kitType(.label)
            .foregroundStyle(Ink.textSecondary)
    }
}

/// The words on a meeting's speakers (docs/GLOSSARY.md).
extension SpeakersWords {
    static let finding = "Finding speakers…"
    static let notTold = "Speakers couldn't be told apart"
    static let callAppOff = "Turn on Name speakers from Zoom and Meet in Settings to skip this next time."
    static let recognized = "Recognized from earlier meetings"
}

/// The Name speakers card (S-017): "2 speakers need names", then one row per voice with
/// enough talk time and no name, in order of first speech: its dot, a play button for its
/// clearest few seconds, its talk time, the longest thing it said, and a name field whose
/// menu offers the people who joined, then the invitees, then saved voices. Return in a
/// field, or a pick from its menu, names the voice at once (the row leaves the card). Done
/// names the rest that have one typed, and Not Now puts the card away for this meeting.
struct NameSpeakersCard: View {
    @Environment(AppModel.self) private var model
    let meetingID: String
    let rows: [ReviewRow]
    let callAppOff: Bool

    @State private var names: [String: String] = [:]
    @State private var player = MeetingPlayer()
    @State private var loaded = false
    /// The row whose sample is playing.
    @State private var playing: String?
    @State private var stopper: Task<Void, Never>?

    static func title(_ count: Int) -> String {
        count == 1 ? "1 speaker needs a name" : "\(count) speakers need names"
    }

    /// Talk time as the card shows it: "45 s", "2 min", "2 min 5 s".
    static func talk(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        guard whole >= 60 else { return "\(whole) s" }
        return whole % 60 == 0 ? "\(whole / 60) min" : "\(whole / 60) min \(whole % 60) s"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                Text(Self.title(rows.count))
                    .kitType(.rowTitle)
                    .fontWeight(.medium)
                    .foregroundStyle(Ink.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.sm)
                Button("Not Now") { stop(); model.namesNotNow(meetingID) }
                    .buttonStyle(KitButtonStyle())
                    .help("Hide this for this meeting. Speakers stay numbered until you name them.")
                Button("Done", action: done)
                    .buttonStyle(KitButtonStyle())
                    .disabled(!model.canRenameSpeakers(in: meetingID))
                    .help("Name the speakers you typed a name for")
            }
            .gridProbe("nameSpeakersTitle", area: "nameSpeakers")
            ForEach(rows) { row in
                rowView(row)
                    .gridProbe("nameSpeakersRow-\(row.id)", area: "nameSpeakers")
            }
            if callAppOff {
                Text(SpeakersWords.callAppOff)
                    .kitType(.label)
                    .foregroundStyle(Ink.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .gridProbe("nameSpeakersHint", area: "nameSpeakers")
            }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.canvas, in: RoundedRectangle(cornerRadius: Metric.comingUpCorner))
        .overlay(RoundedRectangle(cornerRadius: Metric.comingUpCorner).strokeBorder(Ink.divider, lineWidth: Metric.comingUpBorder))
        .gridArea("nameSpeakers", inset: Space.lg)
        .padding(.top, Space.md)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.title(rows.count))
        .onDisappear { stop() }
    }

    private func label(_ row: ReviewRow) -> String { "Speaker \(VoiceNames.ordinal(row.id) ?? 1)" }

    private func rowView(_ row: ReviewRow) -> some View {
        let label = label(row)
        return HStack(spacing: Space.sm) {
            Circle()
                .fill(Ink.speaker((VoiceNames.ordinal(row.id) ?? 1) - 1))
                .frame(width: Metric.speakerDot, height: Metric.speakerDot)
                .accessibilityHidden(true)
            IconButton(playing == row.id ? .stop : .play, playing == row.id ? "Stop \(label)" : "Play \(label)",
                       help: playing == row.id ? "Stop" : "Play a few seconds of \(label)",
                       action: canPlay(row) ? { toggle(row) } : nil)
                .environment(\.onCanvas, true)
            Text(label)
                .kitType(.label)
                .fontWeight(.medium)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .fixedSize()
            Text(Self.talk(row.talk))
                .kitType(.monoSmall)
                .foregroundStyle(Ink.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel("talks for \(Self.talk(row.talk))")
            Text("“\(row.quote)”")
                .kitType(.label)
                .foregroundStyle(Ink.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(row.quote)
            nameField(row, label: label)
        }
    }

    private func nameField(_ row: ReviewRow, label: String) -> some View {
        HStack(spacing: Space.xs) {
            TextField("Name", text: Binding(get: { names[row.id] ?? "" }, set: { names[row.id] = $0 }))
                .textFieldStyle(.roundedBorder)
                .frame(width: Metric.settingFieldWidth)
                .onSubmit { name(row, names[row.id] ?? "") }
                .accessibilityLabel("Name for \(label)")
            Menu {
                ForEach(row.suggestions, id: \.self) { suggestion in
                    Button(suggestion) { name(row, suggestion) }
                }
            } label: {
                KitIconView(.attendees)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(row.suggestions.isEmpty)
            .help(row.suggestions.isEmpty ? "No suggestions" : "Pick from the people on this call")
            .accessibilityLabel("Suggestions for \(label)")
        }
    }

    private func name(_ row: ReviewRow, _ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if playing == row.id { stop() }
        if model.renameSpeaker(meetingID: meetingID, key: row.id, name: text) { names[row.id] = nil }
    }

    private func done() {
        // Busy: keep what was typed for when it can be saved.
        guard model.canRenameSpeakers(in: meetingID) else { return }
        stop()
        for row in rows { name(row, names[row.id] ?? "") }
        // Whatever is still unnamed stays numbered; the card goes away.
        model.namesNotNow(meetingID)
    }

    // MARK: Samples

    private func canPlay(_ row: ReviewRow) -> Bool {
        row.sample.count == 2 && row.sample[1] > row.sample[0] && audio != nil
    }

    private var audio: URL? {
        guard let folder = model.library.audioURL(for: meetingID),
              FileManager.default.fileExists(atPath: folder.appending(path: "system.caf").path) else { return nil }
        return folder
    }

    private func toggle(_ row: ReviewRow) {
        if playing == row.id { stop(); return }
        stop()
        guard let audio else { return }
        if !loaded { loaded = player.load(audio: audio) }
        guard loaded else { return }
        playing = row.id
        player.play(from: row.sample[0])
        let length = row.sample[1] - row.sample[0]
        stopper = Task {
            try? await Task.sleep(for: .seconds(length))
            if !Task.isCancelled { stop() }
        }
    }

    private func stop() {
        stopper?.cancel()
        stopper = nil
        if playing != nil { player.pause() }
        playing = nil
    }
}
