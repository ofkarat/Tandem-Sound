// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// The chosen icon in the Dock. While the app is open it sets the icon itself; when it is closed,
/// the small plug-in inside the app does it (PlugIns/DockTile).
@MainActor
enum DockIcon {
    private static let changed = Notification.Name("com.ofkarat.tandemsound.icon")

    /// With a window the app is in the Dock like any other. Without one the menu bar is enough, unless the user wants the icon
    /// to stay. Somebody who has hidden the sign in the menu bar as well would have no way back.
    static func isNeeded(hasWindow: Bool, showsInMenuBar: Bool, closing: CloseAction) -> Bool { hasWindow || closing == .dock || !showsInMenuBar }

    static func show(_ icon: AppIcon) {
        NSApp.applicationIconImage = AppImages.icon(icon)
        // The plug-in reads the choice from the settings of the app.
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        DistributedNotificationCenter.default().postNotificationName(changed, object: nil, userInfo: nil, deliverImmediately: true)
    }
}
