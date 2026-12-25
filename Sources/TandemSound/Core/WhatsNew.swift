// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// What each version has brought, in every language of the app. Resources/News.json is the only place where it is written:
/// Scripts/release_notes.py takes the description of a release from it, and a test compares it with CHANGELOG.md.
struct VersionNews: Decodable, Identifiable {
    struct Story: Decodable {
        struct Point: Decodable { let title: String; let text: String }
        let intro: String
        let points: [Point]
    }

    let version: String
    /// By the code of the language.
    let stories: [String: Story]
    var id: String { version }

    var story: Story? { stories[Loc.code] ?? stories["en"] }

    private struct File: Decodable { let versions: [VersionNews] }

    /// From the newest version to the first. Reads the file: only for the page that shows it.
    static func load() -> [VersionNews] {
        guard let url = Loc.resources.url(forResource: "News", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode(File.self, from: data))?.versions ?? []
    }
}
