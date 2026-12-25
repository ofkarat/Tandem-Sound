// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Only one copy of the app may run: a second one shows the first and leaves.
enum SingleInstance {
    static let showRequest = Notification.Name("com.ofkarat.tandemsound.show")
    private static var descriptor: Int32 = -1

    /// Takes the lock; false when another copy holds it. The lock goes away with the process, even after a crash.
    static func acquire() -> Bool {
        let url = AppPaths.lockFile
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let file = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        // Without a lock file the app still works.
        guard file >= 0 else { return true }
        if flock(file, LOCK_EX | LOCK_NB) == 0 {
            descriptor = file
            return true
        }
        close(file)
        return false
    }

    static func release() {
        guard descriptor >= 0 else { return }
        close(descriptor)
        descriptor = -1
    }

    static func showTheOtherCopy() {
        DistributedNotificationCenter.default().postNotificationName(showRequest, object: nil, userInfo: nil, deliverImmediately: true)
        let own = getpid()
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.ofkarat.tandemsound")
            .first { $0.processIdentifier != own }?
            .activate()
    }
}
