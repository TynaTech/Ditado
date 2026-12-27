import AppKit
import Testing

@MainActor
struct PasterTests {
    private let pasteboard = NSPasteboard.withUniqueName()

    @Test func pastedTextStaysCopied() {
        pasteboard.clearContents()
        pasteboard.setString("antes", forType: .string)

        var seen: String?
        let paster = Paster(pasteboard: pasteboard, canPaste: { true }, sendPaste: { [pasteboard] in
            seen = pasteboard.string(forType: .string)
        })
        #expect(paster.paste("ditado") == .pasted)
        #expect(seen == "ditado")
        #expect(pasteboard.string(forType: .string) == "ditado")
    }

    @Test func withoutPermissionTheTextStaysCopied() async throws {
        let paster = Paster(
            pasteboard: pasteboard, canPaste: { false }, sendPaste: { Issue.record("must not press ⌘V") },
            sendReturn: { Issue.record("must not press Return") })
        #expect(paster.paste("ditado", pressingReturn: true) == .copied)
        #expect(pasteboard.string(forType: .string) == "ditado")
        try await Task.sleep(for: Paster.returnDelay * 2)
    }

    /// `apps` is the one in front when the text is pasted, then the one there when Return is due.
    private func keys(pressingReturn: Bool, apps: [pid_t]) async throws -> [String] {
        var keys: [String] = []
        var apps = apps
        let paster = Paster(
            pasteboard: pasteboard, canPaste: { true }, frontmostApp: { apps.removeFirst() },
            sendPaste: { keys.append("⌘V") }, sendReturn: { keys.append("Return") })
        _ = paster.paste("ditado", pressingReturn: pressingReturn)
        #expect(keys == ["⌘V"])
        try await Task.sleep(for: Paster.returnDelay * 2)
        return keys
    }

    @Test func returnFollowsTheTextWhenAsked() async throws {
        #expect(try await keys(pressingReturn: true, apps: [1, 1]) == ["⌘V", "Return"])
        #expect(try await keys(pressingReturn: false, apps: []) == ["⌘V"])
    }

    @Test func returnNeverGoesToAnotherApp() async throws {
        #expect(try await keys(pressingReturn: true, apps: [1, 2]) == ["⌘V"])
    }
}
