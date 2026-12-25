// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

#if !TANDEMSOUND_TESTS
import AppKit

@main
enum Entry {
    @MainActor static func main() {
        // "Tandem Sound --tandem-watchdog <pid>": the helper that puts the sound of the Mac back after a crash. It never returns.
        Watchdog.runIfRequested()
        guard SingleInstance.acquire() else {
            SingleInstance.showTheOtherCopy()
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
