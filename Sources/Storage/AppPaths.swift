import Foundation

enum AppPaths {
    static let support = URL.applicationSupportDirectory.appending(path: "Ditado", directoryHint: .isDirectory)
    static let recordings = support.appending(path: "Recordings", directoryHint: .isDirectory)
    static let history = support.appending(path: "history.json")
    static let model = support.appending(path: "Models/ggml-large-v3-turbo-q5_0.bin")
    static let localDictionary = support.appending(path: "dicionario.txt")
    /// The local one, unless the `dictionaryFile` setting names another, such as one in a Dropbox folder that several
    /// Macs share. Without the setting the app never looks there, or macOS would ask for access to Dropbox.
    static var dictionary: URL {
        UserDefaults.standard.string(forKey: "dictionaryFile").map { URL(filePath: $0) } ?? localDictionary
    }
}
