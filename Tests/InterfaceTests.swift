import AppKit
import SwiftUI
import Testing

@MainActor
struct InterfaceSnapshotTests {
    @Test(arguments: [0, 30, 70, 100])
    func pillRecording(percent: Int) throws {
        let model = PillModel()
        model.level = Float(percent) / 100
        try snapshot(onBackdrop(PillView(model: model)), named: "pill-recording-\(percent)")
    }

    @Test func pillTranscribing() throws {
        let model = PillModel()
        model.phase = .transcribing
        try snapshot(onBackdrop(PillView(model: model)), named: "pill-transcribing")
    }

    @Test(arguments: [
        ("curto", "", "abre o arquivo de"),
        ("longo", "Abre o arquivo de configuração, muda o tempo de espera para dez segundos e depois sobe para o servidor de teste, "
            + "porque o cliente quer ver isso hoje", "à tarde, antes da reunião"),
    ])
    func pillWithLiveText(name: String, sure: String, unsure: String) throws {
        let model = PillModel()
        model.level = 0.7
        model.liveText = LiveText(sure: sure, unsure: unsure)
        try snapshot(onBackdrop(PillView(model: model)), named: "pill-live-text-\(name)")
    }

    @Test func pillMessage() throws {
        let model = PillModel()
        model.phase = .message("Copiado, use Cmd+V")
        try snapshot(onBackdrop(PillView(model: model)), named: "pill-message")
    }

    @Test(arguments: Language.allCases, ["downloading", "waiting", "failed", "permissions", "ready"])
    func setup(language: Language, step: String) throws {
        let model = AppModel()
        model.language = language
        model.missingPermissions = step == "ready" ? [] : [.inputMonitoring, .accessibility]
        model.engine = switch step {
        case "downloading": .downloading(DownloadProgress(received: 258_000_000, total: 574_041_195, secondsLeft: 50))
        case "waiting": .downloading(DownloadProgress(received: 258_000_000, total: 574_041_195, isWaiting: true))
        case "failed": .downloadFailed(.noSpace(missing: 412_000_000))
        default: .ready
        }
        try snapshot(window(SetupView(model: model)), named: "setup-\(step)-\(language.rawValue)")
    }

    /// A dark backdrop, so that the pill's edge shows in the picture.
    private func onBackdrop(_ view: some View) -> some View {
        view.padding(16).background(Color(red: 0.13, green: 0.13, blue: 0.2))
    }

    private func window(_ view: some View) -> some View {
        view.background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .light)
    }

    /// Draws the view in an offscreen window: ImageRenderer can't draw AppKit controls such as the spinner.
    private func snapshot(_ view: some View, named name: String) throws {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        let scale = 3.0
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)

        // A blank drawing has one colour only.
        var colours = Set<NSColor>()
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
                if let colour = bitmap.colorAt(x: x, y: y) { colours.insert(colour) }
            }
        }
        #expect(colours.count > 2)

        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: ".build-debug/snapshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: folder.appending(path: "\(name).png"))
    }
}

@MainActor
struct InterfaceTextTests {
    @Test func shortHistoryTitleIsKept() {
        #expect(MenuContent.historyTitle("Olá, tudo bem?") == "Olá, tudo bem?")
        let exact = String(repeating: "a", count: 50)
        #expect(MenuContent.historyTitle(exact) == exact)
    }

    @Test func longHistoryTitleIsCutWithEllipsis() {
        let title = MenuContent.historyTitle(String(repeating: "a", count: 51))
        #expect(title == String(repeating: "a", count: 49) + "…")
    }

    @Test func historyTitleIsOneLine() {
        #expect(MenuContent.historyTitle("  primeira linha\n\nsegunda\tlinha ") == "primeira linha segunda linha")
    }

    @Test func historyTitleHasNoSpaceBeforeEllipsis() {
        let title = MenuContent.historyTitle(String(repeating: "a", count: 48) + " bcdef")
        #expect(title == String(repeating: "a", count: 48) + "…")
    }

    @Test func ignoredTermsLineAgreesWithTheCount() {
        let portuguese = Strings(language: .portuguese), english = Strings(language: .english)
        #expect(portuguese.ignoredTerms(1) == "1 termo ignorado: a lista passou do limite")
        #expect(portuguese.ignoredTerms(3) == "3 termos ignorados: a lista passou do limite")
        #expect(english.ignoredTerms(1) == "1 term ignored: the list is over the limit")
        #expect(english.ignoredTerms(3) == "3 terms ignored: the list is over the limit")
    }

    @Test(arguments: [
        (["pt-BR", "en-US"], Language.portuguese),
        (["pt-PT"], .portuguese),
        (["en-BR", "pt-BR"], .english),
        (["fr-FR", "pt-BR"], .portuguese),
        (["ja-JP"], .english),
        ([], .english),
    ])
    func followsTheFirstLanguageOfTheMacItSpeaks(identifiers: [String], expected: Language) {
        #expect(Language.preferred(among: identifiers) == expected)
    }

    @Test func downloadLineSaysHowMuchAndHowLong() {
        let english = Strings(language: .english), portuguese = Strings(language: .portuguese)
        var progress = DownloadProgress(received: 100_500_000, total: 574_041_195)
        #expect(english.downloading(progress) == "Downloading: 100 of 574 MB")
        progress.secondsLeft = 130
        #expect(portuguese.downloading(progress) == "Baixando: 100 de 574 MB, cerca de 3 min")
        progress.secondsLeft = 20
        #expect(portuguese.downloading(progress) == "Baixando: 100 de 574 MB, menos de 1 min")
    }

    @Test(arguments: [
        (["pt-BR"], SpeechLanguage.portuguese),
        (["pt-BR", "pt-PT"], .portuguese),
        (["en-US", "en-GB"], .english),
        (["en-US", "pt-US"], .detected),
        (["es-ES"], .detected),
        ([], .detected),
    ])
    func dictationStartsInTheOnlyLanguageOfTheMac(identifiers: [String], expected: SpeechLanguage) {
        #expect(SpeechLanguage.preferred(among: identifiers) == expected)
    }

    @Test func theChosenLanguageWinsOverTheMac() {
        let model = AppModel()
        model.language = .english
        #expect(model.strings.quit == "Quit Ditado")
        model.language = .portuguese
        #expect(model.strings.quit == "Sair do Ditado")
    }
}
