// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Started right from the disk image: offers to move the app to Applications.
@MainActor
enum ApplicationsMover {
    nonisolated static func runsFromDiskImage(_ bundle: URL = Bundle.main.bundleURL) -> Bool {
        let path = bundle.path
        // macOS may run a freshly downloaded app from a hidden read-only copy.
        if path.contains("/AppTranslocation/") { return true }
        guard path.hasPrefix("/Volumes/") else { return false }
        return (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
    }

    /// True when the app was moved and this copy has to quit.
    static func offerIfNeeded() -> Bool {
        guard runsFromDiskImage() else { return false }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = L("Move Tandem Sound to the Applications folder?")
        alert.informativeText = L("The app was opened from the disk image. In the Applications folder it stays on this Mac after the image is ejected.")
        alert.addButton(withTitle: L("Move to Applications"))
        alert.addButton(withTitle: L("Not Now"))
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        do {
            let copy = try copyToApplications()
            journal(J("The app was moved to %@", copy.path))
            Relaunch.afterQuit(copy)
            return true
        } catch {
            journal(J("The app could not be moved: %@", error.localizedDescription))
            let failure = NSAlert(error: error)
            failure.messageText = L("Tandem Sound could not be moved. Drag it to the Applications folder yourself.")
            failure.runModal()
            return false
        }
    }

    private static func copyToApplications() throws -> URL {
        let fm = FileManager.default
        let folder = DryRun.applicationsFolder ?? URL(fileURLWithPath: "/Applications", isDirectory: true)
        let target = folder.appendingPathComponent("Tandem Sound.app", isDirectory: true)
        // An older copy goes to the Trash, not away for good.
        if fm.fileExists(atPath: target.path) { try fm.trashItem(at: target, resultingItemURL: nil) }
        try fm.copyItem(at: Bundle.main.bundleURL, to: target)
        return target
    }
}
