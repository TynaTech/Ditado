import AppKit
import ApplicationServices

/// Copies text, which stays on the pasteboard, and presses ⌘V in the frontmost app.
@MainActor
final class Paster {
    enum Outcome: String { case pasted, copied }

    /// An app may still be taking the text in, and would miss a Return that came right after it.
    static let returnDelay: Duration = .milliseconds(200)

    private let pasteboard: NSPasteboard
    private let canPaste: () -> Bool
    private let frontmostApp: () -> pid_t?
    private let sendPaste: () -> Void
    private let sendReturn: () -> Void

    init(
        pasteboard: NSPasteboard = .general,
        canPaste: @escaping () -> Bool = { AXIsProcessTrusted() },
        frontmostApp: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        sendPaste: @escaping () -> Void = { Paster.press(.v, flags: .maskCommand) },
        sendReturn: @escaping () -> Void = { Paster.press(.returnKey) }
    ) {
        self.pasteboard = pasteboard
        self.canPaste = canPaste
        self.frontmostApp = frontmostApp
        self.sendPaste = sendPaste
        self.sendReturn = sendReturn
    }

    /// Without Accessibility the text is only copied, for the user to paste.
    func paste(_ text: String, pressingReturn: Bool = false) -> Outcome {
        copy(text)
        guard canPaste() else { return .copied }
        sendPaste()
        if pressingReturn { pressReturn(in: frontmostApp()) }
        return .pasted
    }

    /// Only in the app that got the text: in another one, Return could send or confirm something else.
    private func pressReturn(in app: pid_t?) {
        Task {
            try? await Task.sleep(for: Self.returnDelay)
            if frontmostApp() == app { sendReturn() }
        }
    }

    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private enum Key: CGKeyCode { case v = 9, returnKey = 36 }

    private nonisolated static func press(_ key: Key, flags: CGEventFlags = []) {
        // A private source, so keys the user still holds don't join the shortcut.
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key.rawValue, keyDown: isDown)
            event?.flags = flags
            event?.post(tap: .cgSessionEventTap)
        }
    }
}
