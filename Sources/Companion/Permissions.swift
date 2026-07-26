import Foundation
import AppKit
import AVFoundation
import CoreGraphics
import ApplicationServices

// The macOS privacy permissions Companion needs to work fully.
enum AppPermission: String, CaseIterable, Identifiable {
    case microphone, screenRecording, accessibility

    var id: String { rawValue }

    var title: String {
        switch self {
        case .microphone:      "Microphone"
        case .screenRecording: "Screen Recording"
        case .accessibility:   "Accessibility"
        }
    }

    var detail: String {
        switch self {
        case .microphone:      "Record your voice — your side of the call."
        case .screenRecording: "Capture system audio — the other participants."
        case .accessibility:   "Detect Teams meetings, names & mute, and show the overlay."
        }
    }

    var icon: String {
        switch self {
        case .microphone:      "mic"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .accessibility:   "accessibility"
        }
    }

    var granted: Bool {
        switch self {
        case .microphone:      AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .screenRecording: CGPreflightScreenCaptureAccess()
        case .accessibility:   AXIsProcessTrusted()
        }
    }

    // Prompts where possible, and opens the exact System Settings pane.
    func requestAndOpen() {
        switch self {
        case .microphone:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            open("Privacy_Microphone")
        case .screenRecording:
            CGRequestScreenCaptureAccess()
            open("Privacy_ScreenCapture")
        case .accessibility:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as NSString
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            open("Privacy_Accessibility")
        }
    }

    private func open(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
