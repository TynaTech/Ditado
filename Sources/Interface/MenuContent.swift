import SwiftUI

/// The items of the menu bar menu, for a `MenuBarExtra` in `.menu` style.
struct MenuContent: View {
    let model: AppModel

    var body: some View {
        Text(stateLine)
        Button(model.isDictating ? strings.stop : strings.start) { model.actions.toggleDictation() }
        if !model.missingPermissions.isEmpty || !model.hasModel {
            Button(strings.setUp) { model.actions.showSetup() }
        }
        Divider()
        Menu(strings.history) {
            if model.recentHistory.isEmpty {
                Text(strings.noHistory)
            } else {
                ForEach(model.recentHistory) { entry in
                    Button(Self.historyTitle(entry.text)) { model.actions.copy(entry) }
                }
            }
        }
        Menu(strings.microphone) {
            Picker(strings.microphone, selection: microphoneSelection) {
                Text(strings.defaultMicrophone).tag(String?.none)
                ForEach(model.microphones) { microphone in
                    Text(verbatim: microphone.name).tag(String?.some(microphone.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        Button(strings.editDictionary) { model.actions.editDictionary() }
        if model.ignoredTermCount > 0 {
            Text(strings.ignoredTerms(model.ignoredTermCount))
        }
        if model.hasRecoverableAudio {
            Button(strings.recoverAudio) { model.actions.recoverAudio() }
        }
        Divider()
        Menu(strings.options) {
            Toggle(strings.liveText, isOn: option(\.showsLiveText))
            Toggle(strings.beep, isOn: option(\.beeps))
            Toggle(strings.mute, isOn: option(\.mutesMac))
            Toggle(strings.returnAfterPasting, isOn: option(\.pressesReturn))
            Toggle(strings.openAtLogin, isOn: Binding(
                get: { model.opensAtLogin },
                set: { model.actions.setOpensAtLogin($0) }))
            Divider()
            Menu(strings.spokenLanguage) {
                Picker(strings.spokenLanguage, selection: Binding(
                    get: { model.speechLanguage },
                    set: { model.actions.setSpeechLanguage($0) })
                ) {
                    ForEach(SpeechLanguage.allCases) { language in
                        Text(strings.name(of: language)).tag(language)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Menu(strings.interfaceLanguage) {
                Picker(strings.interfaceLanguage, selection: Binding(
                    get: { model.language },
                    set: { model.actions.setLanguage($0) })
                ) {
                    Text(strings.automaticLanguage).tag(Language?.none)
                    ForEach(Language.allCases) { language in
                        Text(verbatim: language.name).tag(Language?.some(language))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
        Button(strings.about) { model.actions.showAbout() }
        if model.canUpdate {
            Button(strings.checkForUpdates) { model.actions.checkForUpdates() }
        }
        Button(strings.quit) { model.actions.quit() }
    }

    private var strings: Strings { model.strings }

    private func option(_ path: WritableKeyPath<Options, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.options[keyPath: path] },
            set: { isOn in
                var options = model.options
                options[keyPath: path] = isOn
                model.actions.setOptions(options)
            })
    }

    private var stateLine: String {
        switch model.engine {
        case .loading: strings.loading
        case .ready: strings.ready
        case .downloading(let progress): strings.downloadingModel(progress.fraction)
        case .downloadFailed: strings.noModel
        case .failed: strings.engineFailed
        }
    }

    /// A disconnected microphone shows as the default one, which is what records then.
    private var microphoneSelection: Binding<String?> {
        Binding(
            get: { model.microphones.first { $0.id == model.selectedMicrophoneID }?.id },
            set: { model.actions.selectMicrophone($0) })
    }

    /// One line of at most 50 characters, ellipsis included.
    static func historyTitle(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > 50 else { return line }
        return line.prefix(49).trimmingCharacters(in: .whitespaces) + "…"
    }
}
