// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// "2.1" as numbers: 2.10 is newer than 2.9.
struct Version: Comparable, Codable {
    let text: String
    private let parts: [Int]

    /// Nil: this is not a version made of numbers.
    init?(_ text: String) {
        let plain = text.hasPrefix("v") || text.hasPrefix("V") ? String(text.dropFirst()) : text
        let parts = plain.split(separator: ".", omittingEmptySubsequences: false).map { $0.allSatisfy(\.isASCII) ? Int($0) : nil }
        guard (1...4).contains(parts.count), parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        self.text = plain
        self.parts = parts.compactMap { $0 }
    }

    /// 2.1 and 2.1.0 are the same.
    private var padded: [Int] { parts + Array(repeating: 0, count: 4 - parts.count) }
    static func == (a: Version, b: Version) -> Bool { a.padded == b.padded }
    static func < (a: Version, b: Version) -> Bool { a.padded.lexicographicallyPrecedes(b.padded) }

    static var current: Version {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(Version.init) ?? Version("0")!
    }
}

/// A version published on GitHub.
struct Release: Codable, Equatable {
    struct File: Codable, Equatable {
        var url: URL
        var size: Int
        /// In hexadecimal digits.
        var sha256: String
    }

    var version: Version
    /// The description of the release, in Markdown.
    var text: String
    /// Nil: there is no disk image in it that could be checked.
    var file: File?

    /// The answer of https://api.github.com/repos/<owner>/<name>/releases/latest.
    init?(answer: Data) {
        struct Answer: Decodable {
            struct Asset: Decodable { var name: String; var browser_download_url: URL; var size: Int; var digest: String? }
            var tag_name: String
            var body: String?
            var assets: [Asset]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: answer), let version = Version(answer.tag_name) else { return nil }
        self.version = version
        // GitHub does not allow more.
        text = String((answer.body ?? "").prefix(125_000))
        let images = answer.assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        let image = images.first { $0.name.contains(version.text) } ?? images.first
        if let image, let digest = image.digest?.lowercased(), digest.hasPrefix("sha256:"), digest.count == 71 {
            file = File(url: image.browser_download_url, size: image.size, sha256: String(digest.dropFirst(7)))
        }
    }

    // MARK: The description

    static let point = "• "
    /// The headings of the news; the version may come after them. In the other languages a heading ends with the code: "Deutsch (de)".
    private static let titles = ["en": "what's new", "ru": "что нового", "uk": "що нового"]

    /// The whole description, as plain lines.
    var notes: [String] { Self.lines(text) }

    /// Only what is new, in the given language or in English. A description without such a part is shown as a whole.
    func news(in language: String) -> [String] {
        for code in [language, "en"] {
            let news = part(in: code)
            if !news.isEmpty { return news }
        }
        return notes
    }

    /// From the heading of the language to the next one or to the end of the folded block.
    private func part(in language: String) -> [String] {
        let all = text.split(whereSeparator: \.isNewline)
        guard let start = all.firstIndex(where: { Self.isHeading($0, of: language) }) else { return [] }
        return Self.lines(all[(start + 1)...].prefix { !Self.isHeading($0) && !$0.contains("</details>") }.joined(separator: "\n"))
    }

    private static func isHeading(_ line: Substring) -> Bool { line.range(of: "^ {0,3}#{1,6}\\s", options: .regularExpression) != nil }

    private static func isHeading(_ line: Substring, of language: String) -> Bool {
        guard isHeading(line), let words = lines(String(line)).first else { return false }
        guard let title = titles[language] else { return words.hasSuffix("(\(language))") }
        let plain = words.lowercased().replacingOccurrences(of: "[’‘ʼ`´]", with: "'", options: .regularExpression)
        return plain.hasPrefix(title) && plain.dropFirst(title.count).first?.isLetter != true
    }

    /// Markdown without its marks; the points of a list begin with "point".
    private static func lines(_ markdown: String) -> [String] {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return markdown.split(whereSeparator: \.isNewline).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            var mark = ""
            if line.hasPrefix("#") {
                line = String(line.drop { $0 == "#" })
            } else if let first = line.first, "-*+".contains(first), line.dropFirst().first == " " {
                line = String(line.dropFirst(2))
                mark = point
            }
            line = line.trimmingCharacters(in: .whitespaces)
            if let plain = try? AttributedString(markdown: line, options: options) { line = String(plain.characters) }
            return line.isEmpty ? nil : mark + line
        }
    }
}
