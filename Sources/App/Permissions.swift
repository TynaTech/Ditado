import AppKit
import ApplicationServices
import AVFoundation

extension Permission {
    var isGranted: Bool {
        switch self {
        case .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .inputMonitoring: CGPreflightListenEventAccess()
        case .accessibility: AXIsProcessTrusted()
        }
    }

    static var missing: Set<Permission> { Set(allCases.filter { !$0.isGranted }) }

    /// Asks macOS, which also lists the app in System Settings, and opens that page when macOS no longer asks.
    @MainActor
    func request() {
        switch self {
        case .microphone:
            guard AVCaptureDevice.authorizationStatus(for: .audio) != .notDetermined else {
                Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
                return
            }
            openSettings("Privacy_Microphone")
        case .inputMonitoring:
            if !CGRequestListenEventAccess() { openSettings("Privacy_ListenEvent") }
        case .accessibility:
            // The value of kAXTrustedCheckOptionPrompt, a global var that Swift 6 refuses.
            if !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) {
                openSettings("Privacy_Accessibility")
            }
        }
    }

    @MainActor
    private func openSettings(_ page: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(page)")!)
    }
}
