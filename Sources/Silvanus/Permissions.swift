import AVFoundation
import AppKit
import ApplicationServices

/// The two permissions Silvanus needs: the microphone (my side) and System
/// Audio Recording (their side). The screen that asks for them comes with the
/// recording controls. Accessibility is a third, only for Name speakers from Zoom and Meet:
/// asked when that setting is turned on, never before.
enum Permissions {
    enum State: Equatable { case notAsked, allowed, denied }

    static var microphone: State {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }

    static func requestMicrophone() async -> State {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        return microphone
    }

    static let systemAudioAskedKey = "permissions.systemAudioAsked"

    /// macOS has no public way to read the System Audio Recording permission.
    /// Silvanus remembers that it asked. Silence is normal, so nothing warns about it.
    static var systemAudioAsked: Bool { AppDefaults.shared.bool(forKey: systemAudioAskedKey) }
    static func markSystemAudioAsked() { AppDefaults.shared.set(true, forKey: systemAudioAskedKey) }

    /// Starts call-audio capture for a moment, which makes macOS show its prompt.
    static func requestSystemAudio() async {
        let dir = FileManager.default.temporaryDirectory.appending(path: "silvanus-permission-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let capture = SystemCapture()
        try? capture.start(into: SegmentWriter(directory: dir, name: "probe", recordingStart: .now))
        try? await Task.sleep(for: .seconds(1))
        capture.stop()
        try? FileManager.default.removeItem(at: dir)
        markSystemAudioAsked()
    }

    static let accessibilityAskedKey = "permissions.accessibilityAsked"

    /// Accessibility, which reading the call app's window needs. macOS only says whether it's
    /// allowed: not allowed after Silvanus asked counts as denied. Reading it never prompts.
    static var accessibility: State {
        if AXIsProcessTrusted() { return .allowed }
        return AppDefaults.shared.bool(forKey: accessibilityAskedKey) ? .denied : .notAsked
    }

    /// Shows macOS's Accessibility prompt. Only turning on Name speakers from Zoom and Meet
    /// calls it; no check ever does.
    @discardableResult
    static func requestAccessibility() -> State {
        // kAXTrustedCheckOptionPrompt's value, spelled out: the global isn't concurrency-safe.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        AppDefaults.shared.set(true, forKey: accessibilityAskedKey)
        return accessibility
    }

    static var needsSetup: Bool { microphone != .allowed || !systemAudioAsked }

    static func openSettings(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
