import AppKit
import AVFoundation
import os
import ServiceManagement
import SwiftUI

/// Builds the app's parts, connects them and keeps the menu's model current.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum Setting {
        static let microphone = "microphoneID"
        static let loginItemOffered = "loginItemOffered"
        static let liveText = "showsLiveText"
        static let beeps = "beeps"
        static let mutesMac = "mutesMac"
        static let pressesReturn = "pressesReturn"
        static let language = "language"
        static let speechLanguage = "speechLanguage"
    }

    private static let permissionCheckInterval: Duration = .seconds(2)
    /// Without a dictation for this long, the app may restart into an update.
    private static let quietTime: TimeInterval = 5 * 60
    private static let log = Logger(subsystem: "tech.tyna.ditado", category: "app")

    let model = AppModel()
    private let hotkey = HotkeyMonitor()
    private let whisper = WhisperEngine()
    private let paster = Paster()
    private let dictionary = DictionaryStore()
    private let outputMute = OutputMute()
    private let beep = NSSound(named: "beep")
    private var controller: DictationController!
    private var setupWindow: NSWindow?
    private let download = ModelDownload()
    private var updater: Updater?
    private var permissionWatch: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = DictationController(
            model: model,
            recorder: AudioRecorder(),
            detector: SpeechDetector(),
            whisper: whisper,
            paster: paster,
            history: HistoryStore(),
            dictionary: dictionary,
            beep: { [beep] in beep?.play() },
            outputMute: outputMute
        )
        connect()
        readOptions()
        openAtLoginByDefault()
        watchMicrophones()

        model.missingPermissions = Permission.missing
        if model.missingPermissions.isEmpty { hotkey.start() }
        prepareModel()
        if !model.missingPermissions.isEmpty || !model.hasModel { showSetup() }
        startUpdater()
        // Apart from Whisper: macOS may hold the first read of Dropbox until the user allows it.
        Task {
            await dictionary.refresh().value
            await controller.refreshIgnoredTerms()
        }
    }

    /// Frees the model first: whisper.cpp aborts the process when it exits with one loaded.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        outputMute.restore()
        Task {
            await whisper.unload()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func connect() {
        hotkey.onTap = { [controller] in controller!.handleTaps($0) }
        hotkey.onEscape = { [controller] in controller!.cancel() }
        controller.onEscapeNeeded = { [hotkey] in hotkey.setCapturesEscape($0) }
        controller.onSetupNeeded = { [weak self] in self?.showSetup() }

        model.actions = AppModel.Actions(
            toggleDictation: { [controller] in controller!.toggle() },
            copy: { [paster] in paster.copy($0.text) },
            selectMicrophone: { [model] id in
                UserDefaults.standard.set(id, forKey: Setting.microphone)
                model.selectedMicrophoneID = id
            },
            setOpensAtLogin: { [weak self] in self?.setOpensAtLogin($0) },
            setOptions: { [weak self] in self?.setOptions($0) },
            setLanguage: { [weak self] in self?.setLanguage($0) },
            setSpeechLanguage: { [model] language in
                model.speechLanguage = language
                UserDefaults.standard.set(language.rawValue, forKey: Setting.speechLanguage)
            },
            editDictionary: { [dictionary, model] in
                do {
                    let file = try dictionary.fileForEditing(header: model.strings.dictionaryHeader)
                    NSWorkspace.shared.open(file)
                } catch {
                    Self.log.error("dictionary not opened: \(error)")
                }
            },
            recoverAudio: { [controller] in controller!.recoverAudio() },
            grant: { $0.request() },
            prepareModel: { [weak self] in self?.prepareModel() },
            showSetup: { [weak self] in self?.showSetup() },
            checkForUpdates: { [weak self] in self?.updater?.checkForUpdates() },
            showAbout: {
                NSApp.activate()
                NSApp.orderFrontStandardAboutPanel(nil)
            },
            quit: { NSApp.terminate(nil) }
        )
    }

    // MARK: - Whisper

    /// Loads the model, once it is on this Mac.
    private func prepareModel() {
        model.engine = download.isDone ? .loading : .downloading(DownloadProgress(total: download.source.size))
        Task {
            do {
                if !download.isDone {
                    try await download.run { [model] progress in
                        // One that comes late must not hide what happened since.
                        Task { @MainActor in if !model.hasModel { model.engine = .downloading(progress) } }
                    }
                    model.engine = .loading
                }
                try await whisper.load()
                model.engine = .ready
            } catch let failure as ModelDownload.Failure {
                Self.log.error("model not downloaded: \(String(describing: failure), privacy: .public)")
                model.engine = .downloadFailed(failure)
            } catch {
                Self.log.error("Whisper did not load: \(error)")
                model.engine = .failed
            }
        }
    }

    // MARK: - Updates

    private func startUpdater() {
        updater = Updater { [weak self] in self?.isIdle ?? false }
        updater?.start()
        model.canUpdate = updater != nil
    }

    private var isIdle: Bool {
        !model.isDictating && setupWindow?.isVisible != true && Date.now.timeIntervalSince(controller.lastUse) > Self.quietTime
    }

    // MARK: - Setup

    private func showSetup() {
        if setupWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(model: model)))
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            // macOS doesn't let an app opened in the background come forward, so its window would open behind the others.
            window.level = .floating
            window.collectionBehavior = .moveToActiveSpace
            window.center()
            setupWindow = window
        }
        setupWindow?.title = model.strings.setupTitle
        NSApp.activate()
        setupWindow?.makeKeyAndOrderFront(nil)
        setupWindow?.orderFrontRegardless()
        watchPermissions()
    }

    /// macOS doesn't tell when a permission is granted, so look until all of them are.
    private func watchPermissions() {
        guard permissionWatch == nil else { return }
        permissionWatch = Task {
            repeat {
                model.missingPermissions = Permission.missing
                hotkey.start()
                try? await Task.sleep(for: Self.permissionCheckInterval)
            } while !(Permission.missing.isEmpty && hotkey.isListening)
            model.missingPermissions = []
            permissionWatch = nil
        }
    }

    // MARK: - Microphones

    private func watchMicrophones() {
        model.selectedMicrophoneID = UserDefaults.standard.string(forKey: Setting.microphone)
        refreshMicrophones()
        for change in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshMicrophones), name: change, object: nil)
        }
    }

    @objc private func refreshMicrophones() {
        model.microphones = Microphone.available()
    }

    // MARK: - Options

    /// As in `Options` until the user changes one.
    private func readOptions() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [Setting.liveText: true, Setting.beeps: true, Setting.mutesMac: true])
        model.options = Options(
            showsLiveText: defaults.bool(forKey: Setting.liveText),
            beeps: defaults.bool(forKey: Setting.beeps),
            mutesMac: defaults.bool(forKey: Setting.mutesMac),
            pressesReturn: defaults.bool(forKey: Setting.pressesReturn))
        model.language = defaults.string(forKey: Setting.language).flatMap(Language.init)
        if let spoken = defaults.string(forKey: Setting.speechLanguage).flatMap(SpeechLanguage.init) { model.speechLanguage = spoken }
    }

    private func setLanguage(_ language: Language?) {
        model.language = language
        UserDefaults.standard.set(language?.rawValue, forKey: Setting.language)
        setupWindow?.title = model.strings.setupTitle
    }

    private func setOptions(_ options: Options) {
        model.options = options
        UserDefaults.standard.set(options.showsLiveText, forKey: Setting.liveText)
        UserDefaults.standard.set(options.beeps, forKey: Setting.beeps)
        UserDefaults.standard.set(options.mutesMac, forKey: Setting.mutesMac)
        UserDefaults.standard.set(options.pressesReturn, forKey: Setting.pressesReturn)
    }

    // MARK: - Login item

    /// Only once, so turning it off in the menu lasts.
    private func openAtLoginByDefault() {
        if !UserDefaults.standard.bool(forKey: Setting.loginItemOffered) {
            UserDefaults.standard.set(true, forKey: Setting.loginItemOffered)
            setOpensAtLogin(true)
        }
        model.opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Self.log.error("login item not changed: \(error)")
        }
        model.opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
