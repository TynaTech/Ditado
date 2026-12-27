import Foundation
import Sparkle

/// Keeps the copies other people downloaded up to date. Sparkle looks once a day and downloads by itself;
/// the new version goes in when nobody needs the app.
@MainActor
final class Updater: NSObject {
    private static let idleCheckInterval: Duration = .seconds(60)

    private let isIdle: () -> Bool
    private var controller: SPUStandardUpdaterController?

    /// nil in the copies built without an address for updates: they have nowhere to look.
    init?(feed: String? = Bundle.main.infoDictionary?["SUFeedURL"] as? String, isIdle: @escaping () -> Bool) {
        guard let feed, !feed.isEmpty else { return nil }
        self.isIdle = isIdle
        super.init()
    }

    func start() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// Runs `install` the first time the app is idle.
    func whenIdle(checkingEvery interval: Duration = idleCheckInterval, _ install: @escaping () -> Void) -> Task<Void, Never> {
        Task {
            while !isIdle() {
                do { try await Task.sleep(for: interval) } catch { return }
            }
            install()
        }
    }
}

extension Updater: SPUUpdaterDelegate {
    /// Without this, Sparkle would wait for the user to quit, and this app stays open for weeks.
    func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        _ = whenIdle(immediateInstallHandler)
        return true
    }
}
