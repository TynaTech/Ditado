import Foundation

/// Fixed swaps, such as "cloud code = Claude Code". Whole words only; capitals and accents don't matter.
struct Replacements: Equatable, Sendable {
    private struct Swap: Equatable {
        let words: [String]
        let replacement: String
    }

    /// The longest first, so "git hub app" wins over "git hub".
    private let swaps: [Swap]

    /// Lines without both sides are ignored.
    init(_ lines: [String]) {
        swaps = lines.compactMap { line in
            guard let sign = line.firstIndex(of: "=") else { return nil }
            let words = Self.words(in: line[..<sign]).map { Self.plain(line[$0]) }
            let replacement = line[line.index(after: sign)...].trimmingCharacters(in: .whitespaces)
            return words.isEmpty || replacement.isEmpty ? nil : Swap(words: words, replacement: replacement)
        }
        .sorted { $0.words.count > $1.words.count }
    }

    func apply(to text: String) -> String {
        guard !swaps.isEmpty else { return text }
        let ranges = Self.words(in: text[...])
        let plain = ranges.map { Self.plain(text[$0]) }
        var result = ""
        var copied = text.startIndex
        var index = 0
        while index < ranges.count {
            guard let swap = swaps.first(where: { matches($0.words, at: index, plain, ranges, text) }) else {
                index += 1
                continue
            }
            result += text[copied..<ranges[index].lowerBound] + swap.replacement
            index += swap.words.count
            copied = ranges[index - 1].upperBound
        }
        return result + text[copied...]
    }

    /// The words must follow each other with only spaces or hyphens between them.
    private func matches(_ words: [String], at index: Int, _ plain: [String], _ ranges: [Range<String.Index>], _ text: String) -> Bool {
        let end = index + words.count
        guard end <= plain.count, plain[index..<end].elementsEqual(words) else { return false }
        return (index + 1..<end).allSatisfy { next in
            text[ranges[next - 1].upperBound..<ranges[next].lowerBound].allSatisfy { $0.isWhitespace || $0 == "-" }
        }
    }

    private static func words(in text: Substring) -> [Range<String.Index>] {
        text.ranges(of: /[\p{L}\p{N}]+/)
    }

    private static func plain(_ word: Substring) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
