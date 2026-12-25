// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The languages of the interface. The raw value is the folder with the texts.
enum AppLanguage: String, CaseIterable {
    case system
    case en, uk, ru, de, fr, es
    case es419 = "es-419"
    case it
    case ptBR = "pt-BR"
    case ptPT = "pt-PT"
    case nl, pl, cs, sk, sl, hr, hu, ro, bg, el, tr, sv, da, nb, fi, et, lv, lt, ca, ja, ko
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case vi, th, id, ms, hi, ar, he

    /// The language named in itself: "Deutsch", "日本語".
    var ownName: String {
        // "español (Latinoamérica)", "português (Brasil)": macOS writes the first letter small where the language does.
        let name = Locale(identifier: rawValue).localizedString(forIdentifier: rawValue) ?? rawValue
        return name.prefix(1).uppercased(with: Locale(identifier: rawValue)) + name.dropFirst()
    }

    static let all = allCases.filter { $0 != .system }
}

/// In-app localization. The texts live in String Catalogs (Resources/*.xcstrings), compiled by build.sh
/// into <lang>.lproj. The language can be switched at runtime.
enum Loc {
    static let supported = AppLanguage.all.map(\.rawValue)
    /// The journal is kept in these languages only, in English for all the others.
    static let journalLanguages = ["en", "ru", "uk", "es"]

    /// The tests have no app bundle and point this at the built resources.
    static var resources: Bundle = .main

    private struct Current {
        var code = "en"
        var bundle = Bundle.main
        var journalCode = "en"
        var journalBundle = Bundle.main
    }

    private static let lock = NSLock()
    private static var stored = Current()
    private static var current: Current { lock.lock(); defer { lock.unlock() }; return stored }

    static var code: String { current.code }
    static var bundle: Bundle { current.bundle }
    static var journalBundle: Bundle { current.journalBundle }
    static var isRightToLeft: Bool { ["ar", "he"].contains(code) }
    /// The same for a text that may be in another language than the interface: it has Hebrew or Arabic letters.
    static func isRightToLeft(_ text: String) -> Bool { text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) } }

    // MARK: Choosing the language

    static func resolve(_ setting: AppLanguage, preferred: [String] = systemLanguages()) -> String {
        if setting != .system { return setting.rawValue }
        return preferred.lazy.compactMap(match).first ?? "en"
    }

    /// The interface language for a language chosen in System Settings: "zh-TW" is "zh-Hant", "es-MX" is "es-419".
    static func match(_ identifier: String) -> String? {
        let full = Locale.Language(identifier: identifier)
        let language = full.languageCode?.identifier ?? String(identifier.prefix(2))
        let region = full.region?.identifier
        switch language {
        case "zh", "yue":
            let script = full.script?.identifier ?? Locale.Language(identifier: full.maximalIdentifier).script?.identifier
            return script == "Hant" ? "zh-Hant" : "zh-Hans"
        case "es":
            // Spain with its islands, Equatorial Guinea and the Philippines follow the European norm.
            return region == nil || ["ES", "EA", "IC", "GQ", "PH"].contains(region) ? "es" : "es-419"
        case "pt": return region == nil || region == "BR" ? "pt-BR" : "pt-PT"
        case "no", "nb", "nn": return "nb"
        case "iw": return "he"
        case "in": return "id"
        case "mo": return "ro"
        default: return supported.contains(language) ? language : nil
        }
    }

    /// The languages chosen in System Settings, without the choice made in this app. A language chosen there
    /// for Tandem Sound alone (General, Language & Region, Applications) comes first.
    static func systemLanguages() -> [String] {
        func languages(_ app: CFString) -> [String] {
            CFPreferencesCopyValue("AppleLanguages" as CFString, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? []
        }
        let own = isInstalled && !UserDefaults.standard.bool(forKey: ownMark) ? languages(kCFPreferencesCurrentApplication) : []
        let all = own + languages(kCFPreferencesAnyApplication)
        return all.isEmpty ? Locale.preferredLanguages : all
    }

    /// "AppleLanguages" of the app was written by the app itself, not in System Settings.
    private static let ownMark = "languageIsSetHere"
    /// Not a trial and not the tests: those must not touch the settings of the real app.
    private static var isInstalled: Bool { !DryRun.isOn && AppPaths.root == nil }

    /// The few texts that come from macOS itself follow the choice on the next launch.
    private static func tellSystem(_ setting: AppLanguage) {
        guard isInstalled else { return }
        let defaults = UserDefaults.standard
        if setting != .system {
            defaults.set([setting.rawValue], forKey: "AppleLanguages")
            defaults.set(true, forKey: ownMark)
        } else if defaults.bool(forKey: ownMark) {
            defaults.removeObject(forKey: "AppleLanguages")
            defaults.removeObject(forKey: ownMark)
        }
    }

    static func journalCode(for code: String) -> String {
        if code == "es-419" { return "es" }
        return journalLanguages.contains(code) ? code : "en"
    }

    static func apply(_ setting: AppLanguage) {
        func folder(_ code: String) -> Bundle {
            resources.path(forResource: code, ofType: "lproj").flatMap { Bundle(path: $0) } ?? resources
        }
        tellSystem(setting)
        let code = resolve(setting)
        let journal = journalCode(for: code)
        let new = Current(code: code, bundle: folder(code), journalCode: journal, journalBundle: folder(journal))
        lock.lock()
        stored = new
        lock.unlock()
    }

    // MARK: Locales

    /// The app's language with the user's region, calendar and 12/24-hour clock. Digits are always 0 to 9: they are typed.
    static var locale: Locale { locale(for: code) }
    static var journalLocale: Locale { locale(for: current.journalCode) }

    static func locale(for code: String, system: Locale = .current) -> Locale {
        var parts = Locale.Components(locale: system)
        parts.languageComponents = Locale.Language.Components(identifier: code)
        parts.hourCycle = system.hourCycle
        parts.numberingSystem = Locale.NumberingSystem("latn")
        return Locale(components: parts)
    }

    /// The user's calendar speaking the app's language.
    static var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar
    }
}

/// Text of the interface. Keys are the English source strings.
func L(_ key: String) -> String {
    // The name of the app is never broken into two lines.
    let text = Loc.bundle.localizedString(forKey: key, value: key, table: "Localizable").replacingOccurrences(of: "Tandem Sound", with: "Tandem\u{A0}Sound")
    // Without the mark a sentence that begins with "Tandem Sound" would run from left to right as a whole.
    return Loc.isRightToLeft ? "\u{200F}" + text : text
}

func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), locale: Loc.locale, arguments: args)
}

/// Text of the journal.
func J(_ key: String) -> String {
    Loc.journalBundle.localizedString(forKey: key, value: key, table: "Journal")
}

func J(_ key: String, _ args: CVarArg...) -> String {
    String(format: J(key), locale: Loc.journalLocale, arguments: args)
}
