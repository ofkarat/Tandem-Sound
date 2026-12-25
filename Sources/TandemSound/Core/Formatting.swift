// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Numbers with their units, in the language of the app.
enum Fmt {
    static func percent(_ value: Int, locale: Locale = Loc.locale) -> String { (Double(value) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale)) }
    static func percent(_ value: Double) -> String { percent(Int((value * 100).rounded())) }

    static func ms(_ value: Double) -> String { L("%d ms", Int(value.rounded())) }

    /// Decibels with the precision the value has: "+5", "−1.5", "+3.95".
    static func decibels(_ value: Double) -> String {
        if abs(value) < 0.005 { return "0" }
        var text = String(format: "%.2f", abs(value))
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return (value > 0 ? "+" : "−") + text
    }

    /// "5 minutes", "1 hour".
    static func minutes(_ count: Int) -> String { Duration.seconds(count * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(Loc.locale)) }

    /// What is left on a clock that runs backwards: "9:41".
    static func countdown(_ seconds: TimeInterval) -> String {
        let left = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", left / 60, left % 60)
    }

    static func balance(_ value: Double) -> String {
        let part = percent(abs(value))
        return abs(value) < 0.005 ? part : (value < 0 ? L("L") : L("R")) + " " + part
    }

    /// "02:30", or "2:30 AM" with a 12-hour clock.
    static func time(_ date: Date) -> String {
        guard [.zeroToTwentyThree, .oneToTwentyFour].contains(Loc.locale.hourCycle) else { return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Loc.locale)) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Chinese and Japanese put no space between sentences.
    static var betweenSentences: String { ["ja", "zh-Hans", "zh-Hant"].contains(Loc.code) ? "" : " " }

    /// "Mail, Notes, Safari".
    static func list(_ words: [String]) -> String {
        let separator: String
        switch Loc.locale.language.languageCode?.identifier {
        case "ja", "zh": separator = "、"
        case "ar": separator = "، "
        default: separator = ", "
        }
        return words.joined(separator: separator)
    }
}
