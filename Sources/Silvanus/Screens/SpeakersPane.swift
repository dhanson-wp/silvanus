import SilvanusKit
import SwiftUI

/// The words Settings > Speakers shares with the menus (docs/GLOSSARY.md).
enum SpeakersWords {
    static let tellApartDescription = "Splits the call audio into speakers after each call. Nothing leaves your Mac."
    static let readCallAppDescription = "While recording, notes who the call app shows as talking."
    static let rememberDescription = "Recognizes people you've named in later meetings. Voices are saved as numbers, never audio."
    static let savedVoicesDescription = "The people Silvanus can recognize. Delete one to forget that voice."
    static let noSavedVoices = "No saved voices"
    static let staleNotice = "Some saved voices came from an older speech model and were rebuilt or removed."
    static let deleteAllTitle = "Delete all saved voices?"
    static let deleteAllMessage = "Silvanus stops recognizing these people. Names already in your transcripts stay."

    /// Under Name speakers from Zoom and Meet, the way Calendar's footnote reads.
    static func accessibilityFootnote(_ state: Permissions.State) -> String {
        switch state {
        case .allowed: "Allowed"
        case .notAsked: "macOS asks once, when you turn this on."
        case .denied: "Accessibility access is off for Silvanus."
        }
    }

    static func meetings(_ count: Int) -> String { count == 1 ? "1 meeting" : "\(count) meetings" }
}

/// Settings > Speakers: three switches, and Saved Voices with Delete and Delete All.
struct SpeakersPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            SettingRow.toggle("Tell Speakers Apart", description: SpeakersWords.tellApartDescription,
                              isOn: $model.tellSpeakersApart)
            SettingRow(title: "Name speakers from Zoom and Meet", description: SpeakersWords.readCallAppDescription,
                       footnote: SpeakersWords.accessibilityFootnote(model.accessibility)) {
                HStack(spacing: Space.sm) {
                    if model.readCallApp, model.accessibility == .denied {
                        Button("Open System Settings…", action: model.openAccessibilitySettings)
                            .buttonStyle(KitButtonStyle())
                    }
                    Toggle("Name speakers from Zoom and Meet",
                           isOn: Binding(get: { model.readCallApp }, set: { model.setReadCallApp($0) }))
                        .toggleStyle(KitSwitchStyle(title: "Name speakers from Zoom and Meet"))
                        .accessibilityLabel("Name speakers from Zoom and Meet")
                }
            }
            SettingRow.toggle("Remember Voices", description: SpeakersWords.rememberDescription,
                              isOn: $model.rememberVoices)
            SettingRow(title: "Saved Voices", description: SpeakersWords.savedVoicesDescription,
                       footnote: model.staleVoicesNotice) {
                Button("Delete All") { model.deleteVoicesPending = true }
                    .buttonStyle(KitButtonStyle())
                    .disabled(model.voiceBook.voices.isEmpty)
                    .help("Forget every saved voice")
                    .accessibilityLabel("Delete all saved voices")
            }
            voices
        }
        .onAppear { model.refreshSpeakers(showStaleNotice: true) }
        .onChange(of: model.deleteVoicesAsked, initial: true) { _, asked in
            guard asked else { return }
            model.deleteVoicesAsked = false
            model.deleteVoicesPending = !model.voiceBook.voices.isEmpty
        }
        .onDisappear { model.dismissStaleVoicesNotice() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshSpeakers()
        }
        .confirmationDialog(SpeakersWords.deleteAllTitle, isPresented: $model.deleteVoicesPending, titleVisibility: .visible) {
            Button("Delete All", role: .destructive) { model.deleteAllVoices() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(SpeakersWords.deleteAllMessage)
        }
    }

    @ViewBuilder
    private var voices: some View {
        if model.voiceBook.voices.isEmpty {
            ContentUnavailableView(SpeakersWords.noSavedVoices, systemImage: KitIcon.settingsSpeakers.symbol)
                .frame(maxWidth: .infinity)
                .padding(.top, Space.lg)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.voiceBook.voices) { voice in
                        HStack(spacing: Space.lg) {
                            Text(voice.name)
                                .kitType(.rowTitle)
                                .foregroundStyle(Ink.text)
                                .lineLimit(1)
                            Spacer(minLength: Space.lg)
                            Text(SpeakersWords.meetings(voice.meetings))
                                .kitType(.label)
                                .foregroundStyle(Ink.textSecondary)
                            Button("Delete") { model.deleteVoice(id: voice.id) }
                                .buttonStyle(KitButtonStyle())
                                .accessibilityLabel("Delete \(voice.name)")
                        }
                        .frame(minHeight: Space.xxl + Space.lg)
                        .accessibilityElement(children: .contain)
                    }
                }
            }
            .frame(maxHeight: Metric.settingRowPitch * 4)
        }
    }
}
