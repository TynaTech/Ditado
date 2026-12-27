import SwiftUI

@main
struct DitadoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: delegate.model)
        } label: {
            Image(systemName: icon)
                .accessibilityLabel("Ditado")
        }
        .menuBarExtraStyle(.menu)
    }

    private var icon: String {
        if delegate.model.isDictating { return "mic.fill" }
        return delegate.model.missingPermissions.isEmpty ? "mic" : "mic.badge.xmark"
    }
}
