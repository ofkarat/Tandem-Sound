// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

@MainActor func languageTests() async {
    /// "%@", "%1$@", "%d" → the kinds in the order of the arguments.
    func placeholders(_ text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: "%(?:([0-9]+)\\$)?(?:\\.[0-9]+)?(@|ld|d|f)")
        var next = 0
        let text = text.replacingOccurrences(of: "%%", with: "")
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match -> (Int, String) in
            let number = Range(match.range(at: 1), in: text).flatMap { Int(text[$0]) }
            next += 1
            return (number ?? next, String(text[Range(match.range(at: 2), in: text)!]))
        }.sorted { $0.0 < $1.0 }.map { "\($0.0)\($0.1)" }
    }
    func catalog(_ name: String) throws -> [String: [String: String]] {
        let url = repository.appendingPathComponent("Resources/\(name).xcstrings")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        return (root["strings"] as! [String: [String: Any]]).mapValues { entry in
            (entry["localizations"] as? [String: [String: Any]] ?? [:]).compactMapValues { ($0["stringUnit"] as? [String: Any])?["value"] as? String }
        }
    }

    await test("40 languages, each named in itself") {
        equal(Set(Loc.supported), ["en", "uk", "ru", "de", "fr", "es", "es-419", "it", "pt-BR", "pt-PT", "nl", "pl", "cs", "sk", "sl", "hr", "hu", "ro", "bg", "el",
                                   "tr", "sv", "da", "nb", "fi", "et", "lv", "lt", "ca", "ja", "ko", "zh-Hans", "zh-Hant", "vi", "th", "id", "ms", "hi", "ar", "he"])
        equal(Loc.supported.count, 40)
        equal(Set(AppLanguage.all.map(\.ownName)).count, 40, "all names differ")
        equal(AppLanguage.de.ownName, "Deutsch"); equal(AppLanguage.ja.ownName, "日本語"); equal(AppLanguage.uk.ownName, "Українська")
    }
    await test("every text is translated into every language and keeps its substitutions") {
        // The names of the presets are not among the words of the code, and these three are put together.
        let words = try quoted(after: "\\bL\\(").union(SupportNetwork.all.compactMap(\.note)).union(EQ.builtIn.map(\.name))
        let log = try quoted(after: "\\bJ\\(").union(["system output", "system input", "alert sounds output"])
        for (table, languages, keys) in [("Localizable", Loc.supported, words), ("Journal", Loc.journalLanguages, log), ("InfoPlist", Loc.supported, ["NSAudioCaptureUsageDescription", "NSBluetoothAlwaysUsageDescription"])] {
            let texts = try catalog(table)
            equal(Set(texts.keys).symmetricDifference(keys), [], "\(table): used in the code and in the catalog")
            for (key, values) in texts {
                equal(Set(values.keys), Set(languages), "\(table): \(key)")
                for (language, value) in values {
                    expect(!value.trimmingCharacters(in: .whitespaces).isEmpty, "\(language): \(key)")
                    if table != "InfoPlist" { equal(placeholders(value), placeholders(key), "\(language): \(key)") }
                    if language != "en", key.count > 24, !key.contains("©") { expect(value != key, "\(language), not translated: \(key)") }
                }
            }
        }
    }
    await test("what's new: every version in all 40 languages, CHANGELOG.md says the same in English") {
        defer { Loc.apply(.system) }
        let all = VersionNews.load(), english = all.compactMap { $0.stories["en"] }
        let changes = try String(contentsOf: repository.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
        let lines = changes.components(separatedBy: .newlines).filter { !$0.isEmpty && !$0.hasPrefix("# ") }
        equal(lines, zip(all, english).flatMap { ["## " + $0.version, $1.intro] + $1.points.map { "- **\($0.title)** \($0.text)" } })
        equal(all.map(\.version), ["3.4", "3.3", "3.2", "3.1", "3.0", "2.0", "1.1", "1.0"])
        equal(all.first?.version, try String(contentsOf: repository.appendingPathComponent("VERSION"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))
        func texts(_ story: VersionNews.Story) -> [String] { [story.intro] + story.points.flatMap { [$0.title, $0.text] } }
        for (news, original) in zip(all, english) {
            equal(Set(news.stories.keys), Set(Loc.supported), news.version)
            for (language, story) in news.stories {
                let place = "\(news.version), \(language)"
                equal(story.points.count, original.points.count, place)
                for (text, source) in zip(texts(story), texts(original)) {
                    expect(!text.isEmpty && text == text.trimmingCharacters(in: .whitespacesAndNewlines), place)
                    if language != "en" { expect(text != source, "\(place), not translated: \(source)") }
                    // The first letter gives a line its direction.
                    if ["ar", "he"].contains(language) { expect(text.first(where: \.isLetter).map { Loc.isRightToLeft(String($0)) } == true, "\(place): \(text)") }
                }
            }
            for language in AppLanguage.all {
                Loc.apply(language)
                equal(news.story?.intro, news.stories[language.rawValue]?.intro, language.rawValue)
            }
        }
    }
    await test("the words on the buttons, in the lists and in the menu have room in every language") {
        defer { Loc.apply(.system) }
        let small = Metrics.Room(Metrics.smallest), column = small.column(in: Metrics.smallest.width - small.menu), builder = column - Metrics.picture(in: column) - Metrics.part
        func share(_ count: CGFloat, of width: CGFloat) -> CGFloat { (width - (count - 1) * Metrics.gap) / count }
        /// "least": how much smaller the letters may become.
        func fits(_ texts: [String], _ room: CGFloat, _ what: String, least: CGFloat = 0.75, size: CGFloat = 13, _ weight: NSFont.Weight = .semibold) {
            for text in texts where Fit.width(text, size, weight) * least > room { expect(false, "\(Loc.code), \(what): \(text) needs \(Int(Fit.width(text, size, weight))) of \(Int(room))") }
        }
        for language in AppLanguage.all {
            Loc.apply(language)
            fits(Page.allCases.map(\.title), small.word, "the menu", .medium)
            fits([L("Let's talk"), L("Sound back")], column / 3 - Metrics.buttonEdges - Metrics.buttonSign, "the bar")
            fits([L("Connect"), L("Disconnect"), L("Open"), L("Add"), L("Default"), L("Allow"), L("Start anew"), L("Reset"), L("Test"), L("Check"), L("Show")], Metrics.field.width - 2 * (Metrics.sign + Metrics.signGap) - Metrics.buttonEdges, "a button", .medium)
            fits([L("Connect")], Metrics.panelConnect - Metrics.buttonEdges, "the panel", .medium)
            // A list on a card: what it is about, and what is chosen.
            let card = (column - Metrics.personGap) / 2 - 2 * Metrics.personMargin - 47
            for (label, values, sign) in [(L("What plays"), [L("All Mac Audio"), L("Nothing")], 0), (L("Equalizer"), EQ.builtIn.map { L($0.name) } + [L("Manual")], 0), (L("Sleep timer"), [L("Off")], 0), (L("Sleep timer"), [L("Time is up")], 20)] as [(String, [String], CGFloat)] {
                for value in values { let need = Fit.width(label, 12.5, .regular) * 0.7 + (Fit.width(value, 13, .medium) + sign) * 0.78; expect(need <= card, "\(language.rawValue), a card: \(label), \(value) need \(Int(need)) of \(Int(card))") }
            }
            fits([L("Own volume")], (column - Metrics.personGap) / 2 - 2 * Metrics.personMargin - Metrics.rowGap - Metrics.toggle.width - Metrics.mark - Metrics.gap, "a card", .regular)
            fits([L("Quick"), L("Standard"), L("Full"), L("Volume"), L("Everything")], (builder - 2 * Metrics.segmentsMargin) / 3 - Metrics.buttonEdges, "three choices")
            fits([L("As last time"), L("Over-ear headphones"), L("In-ear headphones"), L("By itself"), L("Manual"),
                  L("Shortest delay"), L("In between"), L("Most stable"), L("Speakers of the Mac"), L("Silence"), L("As macOS likes"), L("As in macOS"), L("Same as the system"), L("Same as the app")] + EQ.builtIn.map { L($0.name) }, Metrics.field.width - 37, "a list", .medium)
            fits(TogetherScene.allCases.map(\.title), share(3, of: column) - 24, "the evening", size: 13.5)
            fits(TogetherScene.allCases.map(\.title), share(3, of: Metrics.panel - 2 * Metrics.panelMargin) - 16, "the evening in the panel", least: 0.6, size: 12)
        }
    }
    await test("the built app has all of it") {
        for language in Loc.supported {
            let folder = Bundle(path: Loc.resources.path(forResource: language, ofType: "lproj") ?? "")
            expect(folder != nil, language)
            let start = folder?.localizedString(forKey: "Open", value: "?", table: "Localizable") ?? "?"
            expect(start != "?", language)
        }
    }
    await test("the language of the system and its variants") {
        for (system, ours) in ["zh-TW": "zh-Hant", "zh-HK": "zh-Hant", "zh-Hant-HK": "zh-Hant", "zh-CN": "zh-Hans", "zh-Hans-SG": "zh-Hans", "zh-Hans-TW": "zh-Hans",
                               "es-MX": "es-419", "es-AR": "es-419", "es-US": "es-419", "es-419": "es-419", "es-ES": "es", "es": "es",
                               "pt-AO": "pt-PT", "pt-PT": "pt-PT", "pt-MZ": "pt-PT", "pt-BR": "pt-BR", "pt": "pt-BR",
                               "no": "nb", "nb-NO": "nb", "nn-NO": "nb", "uk-UA": "uk", "ru-UA": "ru", "en-GB": "en", "de-AT": "de", "fr-CA": "fr", "iw": "he"] {
            equal(Loc.resolve(.system, preferred: [system]), ours, system)
        }
        equal(Loc.resolve(.system, preferred: ["ka-GE", "de-DE"]), "de", "the next language of the user")
        equal(Loc.resolve(.system, preferred: ["ka-GE"]), "en", "otherwise English")
        equal(Loc.resolve(.ru, preferred: ["en-US"]), "ru")
    }
    await test("\"Same as the system\": each of the 40 languages is found, and the one of this Mac is shown") {
        for language in Loc.supported { equal(Loc.resolve(.system, preferred: [language, "en"]), language) }
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String] ?? []
        equal(Loc.systemLanguages(), global, "as in System Settings")
        Loc.apply(.de)
        equal(L("Headphones"), "Kopfhörer")
        Loc.apply(.system)
        equal(Loc.code, global.lazy.compactMap(Loc.match).first ?? "en")
    }
    await test("the journal: four languages, otherwise English") {
        for (language, journal) in ["ru": "ru", "uk": "uk", "en": "en", "es": "es", "es-419": "es", "de": "en", "ar": "en", "ja": "en"] {
            equal(Loc.journalCode(for: language), journal, language)
        }
    }
    await test("the journal goes back seven days and no further") {
        let text = "2026-12-01 10:00:00.000 [app] a\nmore of a\n2026-12-10 09:59:59.999 [app] b\n2026-12-10 10:00:00.000 [app] c\nmore of c\n2026-12-11 08:00:00.000 [app] d\n"
        equal(EventLog.lines(of: text, since: "2026-12-10 10:00:00.000"), "2026-12-10 10:00:00.000 [app] c\nmore of c\n2026-12-11 08:00:00.000 [app] d\n")
        equal(EventLog.lines(of: text, since: "2026-11-01 00:00:00.000"), text); equal(EventLog.lines(of: text, since: "2026-12-12 00:00:00.000"), ""); equal(EventLog.lines(of: "", since: "2026-12-12 00:00:00.000"), "")
        let file = EventLog.shared.prepareFile(), aside = file.deletingLastPathComponent().appendingPathComponent("Tandem Sound.old.log")
        journal(.info, "a line of now")
        let lately = try String(contentsOf: file, encoding: .utf8)
        try Data(("2020-01-01 00:00:00.000 [app] long ago\nand more of it\n" + lately).utf8).write(to: file)
        try Data("older still".utf8).write(to: aside)
        EventLog.shared.tidy()
        let kept = try String(contentsOf: file, encoding: .utf8)
        equal(kept, lately); expect(kept.hasSuffix("a line of now\n") && !FileManager.default.fileExists(atPath: aside.path))
    }
    await test("Arabic and Hebrew go from right to left") {
        defer { Loc.apply(.system) }
        for language in AppLanguage.all {
            Loc.apply(language)
            equal(Loc.isRightToLeft, [.ar, .he].contains(language), language.rawValue)
        }
    }
    await test("numbers by the rules of the language") {
        defer { Loc.apply(.system) }
        for language in AppLanguage.all {
            Loc.apply(language)
            let texts = [Fmt.percent(10), Fmt.percent(0.62), Fmt.ms(118), Fmt.balance(-0.3), Fmt.balance(0), Fmt.decibels(3.95), Fmt.minutes(5), Fmt.minutes(60), Fmt.time(Date())]
            for text in texts { expect(!text.isEmpty && !text.unicodeScalars.contains { $0.properties.numericType == .decimal && !("0"..."9").contains($0) }, "\(language.rawValue): \(text)") }
        }
        equal(Fmt.decibels(5), "+5"); equal(Fmt.decibels(-1.5), "−1.5"); equal(Fmt.decibels(0.001), "0")
        Loc.apply(.en); equal([5, 60].map(Fmt.minutes), ["5 minutes", "1 hour"]); Loc.apply(.ru); equal([5, 60].map(Fmt.minutes), ["5 минут", "1 час"])
    }
}
