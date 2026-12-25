// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// The menu bar menus, in the language chosen in the app.
@MainActor
enum MainMenu {
    static func make(target: AppDelegate, about: Selector, settings: Selector, support: Selector) -> NSMenu {
        let main = NSMenu()

        let app = add("Tandem Sound", to: main)
        app.addItem(withTitle: L("About Tandem Sound"), action: about, keyEquivalent: "").target = target
        app.addItem(.separator())
        app.addItem(withTitle: L("Settings…"), action: settings, keyEquivalent: ",").target = target
        app.addItem(.separator())
        app.addItem(withTitle: L("Hide Tandem Sound"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: L("Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: L("Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: L("Quit Tandem Sound"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // Copying the texts that can be selected needs the usual editing commands.
        let edit = add(L("Edit"), to: main)
        edit.addItem(withTitle: L("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let window = add(L("Window"), to: main)
        window.addItem(withTitle: L("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: L("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = window

        let help = add(L("Help"), to: main)
        help.addItem(withTitle: L("Support Tandem Sound"), action: support, keyEquivalent: "").target = target
        NSApp.helpMenu = help
        return main
    }

    private static func add(_ title: String, to main: NSMenu) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.userInterfaceLayoutDirection = Loc.isRightToLeft ? .rightToLeft : .leftToRight
        let item = main.addItem(withTitle: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return menu
    }
}
