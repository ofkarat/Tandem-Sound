// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The small tools of macOS.
enum CommandLineTool {
    /// Runs a tool and returns everything it printed.
    static func output(_ path: String, _ arguments: [String]) -> String { run(path, arguments).output }

    static func run(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
