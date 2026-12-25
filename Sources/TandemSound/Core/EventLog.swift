// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation
import os

/// The journal: ~/Library/Logs/Tandem Sound/Tandem Sound.log, mirrored to the system log. It is there to find out what went wrong lately,
/// not to keep a record of the user: whatever is older than a week goes away by itself.
final class EventLog {
    static let shared = EventLog()

    enum Category: String { case connection, disconnection, route, error, info }

    private let logger = Logger(subsystem: "com.ofkarat.tandemsound", category: "events")
    private let lock = NSLock()
    private static let day: TimeInterval = 86_400, limit = 1_000_000
    private var tidied = Date.distantPast
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// The starts of the routes tell about themselves from queues of their own.
    func add(_ category: Category, _ message: String) {
        logger.info("[\(category.rawValue, privacy: .public)] \(message, privacy: .public)")
        lock.lock()
        defer { lock.unlock() }
        let trial = DryRun.isOn ? "[" + J("trial") + "] " : ""
        let line = Data("\(formatter.string(from: Date())) [\(category.rawValue)] \(trial)\(message)\n".utf8)
        guard let handle = open() else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.write(contentsOf: line)
        if size > Self.limit || Date().timeIntervalSince(tidied) > Self.day { forgetOld() }
    }

    /// Makes sure there is a file to show.
    func prepareFile() -> URL {
        tidy()
        lock.lock()
        defer { lock.unlock() }
        try? open()?.close()
        return AppPaths.logFile
    }

    /// Also at every launch: the app may have been closed for weeks.
    func tidy() {
        lock.lock()
        defer { lock.unlock() }
        forgetOld()
    }

    private func forgetOld() {
        tidied = Date()
        // Older versions put a long journal aside.
        try? FileManager.default.removeItem(at: AppPaths.logs.appendingPathComponent("Tandem Sound.old.log"))
        guard let data = try? Data(contentsOf: AppPaths.logFile) else { return }
        let text = String(decoding: data, as: UTF8.self)
        var week = Self.lines(of: text, since: formatter.string(from: tidied.addingTimeInterval(-7 * Self.day)))
        // Something writes again and again: only the last lines matter.
        if week.utf8.count > Self.limit { week = String(week.suffix(Self.limit / 4).drop { $0 != "\n" }.dropFirst()) }
        if week.utf8.count < text.utf8.count { try? Data(week.utf8).write(to: AppPaths.logFile, options: .atomic) }
    }

    /// The journal from a moment on, both as it is written in the lines. A line without a time belongs to the one before it.
    static func lines(of text: String, since moment: String) -> String {
        var start = text.startIndex
        while start < text.endIndex {
            let line = text[start...].prefix { $0 != "\n" }
            if line.first?.isNumber == true, line.prefix(moment.count) >= moment { return String(text[start...]) }
            start = line.endIndex < text.endIndex ? text.index(after: line.endIndex) : text.endIndex
        }
        return ""
    }

    private func open() -> FileHandle? {
        let fm = FileManager.default
        let url = AppPaths.logFile
        try? fm.createDirectory(at: AppPaths.logs, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        return try? FileHandle(forWritingTo: url)
    }
}

/// Writes a line to the journal.
func journal(_ category: EventLog.Category, _ message: String) { EventLog.shared.add(category, message) }
func journal(_ message: String) { EventLog.shared.add(.info, message) }
