// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Opens a copy of the app once this one has quit: two copies never run together.
enum Relaunch {
    static func afterQuit(_ app: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // A trial goes on as a trial.
        let trial = DryRun.isOn ? ["--env", "TANDEMSOUND_DRY_RUN=1"] : []
        process.arguments = ["-c", "pid=$1; shift; while kill -0 \"$pid\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$@\"", "sh", String(getpid())] + trial + [app.path]
        try? process.run()
    }
}
