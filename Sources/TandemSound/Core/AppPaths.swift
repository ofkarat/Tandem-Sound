// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// TANDEMSOUND_DRY_RUN=1: every step runs, but instead of touching the Mac the log says what would have happened.
enum DryRun {
    private static let environment = ProcessInfo.processInfo.environment
    static let isOn = environment["TANDEMSOUND_DRY_RUN"] == "1"

    /// Only with TANDEMSOUND_DRY_RUN=1: a stand-in for /Applications.
    static let applicationsFolder: URL? = isOn ? environment["TANDEMSOUND_TEST_APPLICATIONS"].map { URL(fileURLWithPath: $0, isDirectory: true) } : nil

    /// Only with TANDEMSOUND_DRY_RUN=1: an answer about a new version that does not come from GitHub.
    static let updates: URL? = isOn ? environment["TANDEMSOUND_TEST_UPDATES"].flatMap(URL.init(string:)) : nil

    /// Only with TANDEMSOUND_DRY_RUN=1: behaves as if macOS had opened the app at login.
    static let opensAtLogin = isOn && environment["TANDEMSOUND_TEST_LOGIN"] == "1"
}

/// Where Tandem Sound keeps its own files. The tests point "root" at a temporary folder.
enum AppPaths {
    static var root: URL?

    /// The trial mode has settings of its own, so a trial never changes the real ones.
    static var defaults: UserDefaults = DryRun.isOn ? (UserDefaults(suiteName: "com.ofkarat.tandemsound.dryrun") ?? .standard) : .standard

    static var logs: URL {
        if let root { return root.appendingPathComponent("Logs", isDirectory: true) }
        return FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Tandem Sound", isDirectory: true)
    }

    static var logFile: URL { logs.appendingPathComponent("Tandem Sound.log") }

    static var support: URL {
        if let root { return root.appendingPathComponent("Support", isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tandem Sound", isDirectory: true)
    }

    static var lockFile: URL { support.appendingPathComponent(DryRun.isOn ? "Tandem Sound (dry run).lock" : "Tandem Sound.lock") }
}
