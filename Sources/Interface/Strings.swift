import Foundation

/// The languages the interface speaks.
enum Language: String, CaseIterable, Identifiable, Sendable {
    case portuguese = "pt-BR"
    case english = "en"

    var id: Self { self }

    /// In the language itself, so that whoever can't read the current one finds theirs.
    var name: String {
        switch self {
        case .portuguese: "Português"
        case .english: "English"
        }
    }

    /// The first of the Mac's languages that the app speaks, or English.
    static func preferred(among identifiers: [String] = Locale.preferredLanguages) -> Language {
        identifiers.lazy
            .compactMap { Locale(identifier: $0).language.languageCode }
            .compactMap { code in allCases.first { Locale(identifier: $0.rawValue).language.languageCode == code } }
            .first ?? .english
    }
}

/// Every text of the interface, in both languages.
struct Strings: Equatable, Sendable {
    let language: Language

    private func pick(_ portuguese: String, _ english: String) -> String {
        switch language {
        case .portuguese: portuguese
        case .english: english
        }
    }

    // MARK: - Menu

    var ready: String { pick("Pronto: ⌘ direito duas vezes", "Ready: right ⌘ twice") }
    var loading: String { pick("Carregando o Whisper…", "Loading Whisper…") }
    func downloadingModel(_ fraction: Double) -> String {
        let percent = Int(fraction * 100)
        return pick("Baixando o modelo de voz: \(percent)%", "Downloading the voice model: \(percent)%")
    }
    var noModel: String { pick("Falta o modelo de voz", "The voice model is missing") }
    var engineFailed: String { pick("O Whisper falhou ao abrir", "Whisper failed to open") }
    var start: String { pick("Iniciar ditado", "Start Dictation") }
    var stop: String { pick("Parar e colar", "Stop and Paste") }
    var setUp: String { pick("Preparar o Ditado…", "Set Up Ditado…") }
    var history: String { pick("Histórico", "History") }
    var noHistory: String { pick("Nenhum texto ainda", "No text yet") }
    var microphone: String { pick("Microfone", "Microphone") }
    var defaultMicrophone: String { pick("Padrão do macOS", "macOS Default") }
    var editDictionary: String { pick("Editar dicionário…", "Edit Dictionary…") }
    var recoverAudio: String { pick("Recuperar último áudio", "Recover Last Audio") }
    var options: String { pick("Opções", "Options") }
    var liveText: String { pick("Texto ao vivo", "Live Text") }
    var beep: String { pick("Beep ao começar", "Beep at Start") }
    var mute: String { pick("Silenciar o Mac enquanto grava", "Mute the Mac While Recording") }
    var returnAfterPasting: String { pick("Enter após colar", "Press Return After Pasting") }
    var openAtLogin: String { pick("Abrir com o Mac", "Open at Login") }
    var spokenLanguage: String { pick("Idioma da fala", "Spoken Language") }
    func name(of language: SpeechLanguage) -> String {
        switch language {
        case .portuguese: pick("Português", "Portuguese")
        case .english: pick("Inglês", "English")
        case .detected: pick("Detectar", "Detect")
        }
    }
    var interfaceLanguage: String { pick("Idioma do app", "App Language") }
    var automaticLanguage: String { pick("Automático (o do macOS)", "Automatic (Same as macOS)") }
    var about: String { pick("Sobre o Ditado", "About Ditado") }
    var checkForUpdates: String { pick("Procurar atualizações…", "Check for Updates…") }
    var quit: String { pick("Sair do Ditado", "Quit Ditado") }

    func ignoredTerms(_ count: Int) -> String {
        count == 1
            ? pick("1 termo ignorado: a lista passou do limite", "1 term ignored: the list is over the limit")
            : pick("\(count) termos ignorados: a lista passou do limite", "\(count) terms ignored: the list is over the limit")
    }

    // MARK: - Pill

    var cancel: String { pick("Cancelar", "Cancel") }
    var confirm: String { pick("Transcrever e colar", "Transcribe and paste") }
    var transcribing: String { pick("Transcrevendo", "Transcribing") }
    var nothingHeard: String { pick("Nada foi ouvido", "Nothing was heard") }
    var copied: String { pick("Copiado: cole com ⌘V", "Copied: paste with ⌘V") }
    var recovered: String { pick("Texto recuperado e copiado", "Text recovered and copied") }
    var transcriptionFailed: String { pick("Falhou. O áudio está guardado no menu", "Failed. The audio is kept in the menu") }
    var unreadableAudio: String { pick("O áudio não pôde ser lido", "The audio couldn’t be read") }
    var noMicrophone: String { pick("Nenhum microfone encontrado", "No microphone found") }
    var microphoneFailed: String { pick("O microfone não abriu", "The microphone didn’t open") }

    // MARK: - Setup

    var setupTitle: String { pick("Preparar o Ditado", "Set Up Ditado") }
    var allSet: String { pick("Pronto. Dê dois toques no ⌘ direito e fale.", "All set. Tap the right ⌘ twice and speak.") }
    var voiceModel: String { pick("Modelo de voz", "Voice Model") }
    var voiceModelReady: String { pick("Modelo de voz: pronto", "Voice model: ready") }
    var staysOnThisMac: String { pick("Fica neste Mac. Sua voz não sai dele.", "It stays on this Mac, and so does your voice.") }
    var tryAgain: String { pick("Tentar de novo", "Try Again") }

    func downloading(_ progress: DownloadProgress) -> String {
        if progress.isWaiting {
            return pick("Sem conexão. Continua sozinho quando ela voltar.", "No connection. It goes on by itself when it’s back.")
        }
        let received = Self.megabytes(progress.received), total = Self.megabytes(progress.total)
        let amount = pick("Baixando: \(received) de \(total) MB", "Downloading: \(received) of \(total) MB")
        guard let seconds = progress.secondsLeft else { return amount }
        let minutes = Int((seconds / 60).rounded(.up))
        return amount + (seconds < 60
            ? pick(", menos de 1 min", ", less than 1 min")
            : pick(", cerca de \(minutes) min", ", about \(minutes) min"))
    }

    func downloadFailed(_ failure: ModelDownload.Failure) -> String {
        switch failure {
        case .noSpace(let missing):
            let megabytes = Self.megabytes(missing) + 1
            return pick("Falta espaço no Mac: libere \(megabytes) MB.", "Not enough space: free up \(megabytes) MB.")
        case .damaged: return pick("O arquivo chegou com defeito.", "The file arrived damaged.")
        case .refused: return pick("O servidor recusou o download.", "The server refused the download.")
        }
    }

    private static func megabytes(_ bytes: Int64) -> Int64 { bytes / 1_000_000 }

    var allow: String { pick("Liberar", "Allow") }
    var functionKeyNote: String {
        pick(
            "Em teclado Apple, para usar fn duas vezes, escolha Não Fazer Nada em Ajustes do Sistema › Teclado › Tecla 🌐.",
            "On an Apple keyboard, to use fn twice, choose Do Nothing in System Settings › Keyboard › Press 🌐 key to.")
    }

    func allow(_ permission: Permission) -> String { "\(allow) \(name(of: permission))" }
    func allowed(_ permission: Permission) -> String { "\(name(of: permission)): \(pick("liberado", "allowed"))" }

    /// As macOS names it.
    func name(of permission: Permission) -> String {
        switch permission {
        case .microphone: microphone
        case .inputMonitoring: pick("Monitoramento de Entrada", "Input Monitoring")
        case .accessibility: pick("Acessibilidade", "Accessibility")
        }
    }

    func reason(for permission: Permission) -> String {
        switch permission {
        case .microphone: pick("Para gravar sua voz.", "To record your voice.")
        case .inputMonitoring: pick("Para perceber o ⌘ direito.", "To notice the right ⌘.")
        case .accessibility: pick("Para colar o texto no app aberto.", "To paste the text into the open app.")
        }
    }

    // MARK: - Dictionary

    /// The start of a new dictionary file.
    var dictionaryHeader: String {
        pick(
            """
            # Dicionário do Ditado: um nome ou termo por linha.
            # Os primeiros valem mais: o Whisper só aceita um número limitado.
            # Para trocar o que ele ainda erra: errado = certo

            """,
            """
            # Ditado’s dictionary: one name or term per line.
            # The first ones count more: Whisper takes a limited number.
            # To swap what it still gets wrong: wrong = right

            """)
    }
}
