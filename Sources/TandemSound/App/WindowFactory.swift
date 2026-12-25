// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// Builds the window. The checks of the layout use it as well.
@MainActor
enum WindowFactory {
    static func main<Content: View>(_ view: Content) -> NSWindow {
        // The window has the size it is given, whatever its content is.
        let content = NSHostingController(rootView: view)
        content.sizingOptions = []
        // The content reaches under the title bar and draws the header there itself.
        content.safeAreaRegions = []
        let window = MainWindow(contentViewController: content)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        // The empty toolbar gives the title bar the height of the header.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        // The green button makes the window larger, not full-screen.
        window.collectionBehavior = [.fullScreenNone]
        window.setFrame(CGRect(origin: window.frame.origin, size: Metrics.window), display: false)
        // macOS adds the height of the toolbar to whatever it is given.
        window.minSize = Metrics.smallest
        window.floor = CGSize(width: Metrics.smallest.width, height: 2 * Metrics.smallest.height - window.minSize.height)
        turn(window)
        return window
    }

    /// The title bar with its buttons follows the direction of the language, also when the language is changed on the fly.
    static func turn(_ window: NSWindow?) {
        let direction: NSUserInterfaceLayoutDirection = Loc.isRightToLeft ? .rightToLeft : .leftToRight
        guard let window, let frame = window.contentView?.superview else { return }
        let isTurned = frame.userInterfaceLayoutDirection != direction
        frame.userInterfaceLayoutDirection = direction
        // The buttons move only when the title bar is built anew.
        if isTurned, window.isVisible { window.toolbar = NSToolbar() }
    }

    /// A window for a sheet; Esc is up to the buttons inside.
    static func sheet<Content: View>(_ view: Content) -> NSWindow {
        let content = NSHostingController(rootView: view)
        content.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        return window
    }
}

private final class MainWindow: NSWindow {
    /// Smaller than this the window does not get. SwiftUI sets both limits to nothing as soon as the window is shown.
    var floor = CGSize.zero {
        didSet { (minSize, contentMinSize) = (floor, floor) }
    }

    override var minSize: NSSize {
        get { super.minSize }
        set { super.minSize = raised(newValue) }
    }

    override var contentMinSize: NSSize {
        get { super.contentMinSize }
        set { super.contentMinSize = raised(newValue) }
    }

    private func raised(_ size: NSSize) -> NSSize { NSSize(width: max(size.width, floor.width), height: max(size.height, floor.height)) }

    /// The title bar follows the language of the app, not that of macOS.
    override var windowTitlebarLayoutDirection: NSUserInterfaceLayoutDirection { Loc.isRightToLeft ? .rightToLeft : .leftToRight }

    override func sendEvent(_ event: NSEvent) {
        endTyping(event)
        super.sendEvent(event)
    }
}

extension NSWindow {
    /// A click next to the field that is being typed in ends the typing: nothing shows that the keyboard still belongs to it.
    func endTyping(_ event: NSEvent) {
        guard event.type == .leftMouseDown, firstResponder !== self, let active = firstResponder as? NSView else { return }
        if active is NSText, active.bounds.contains(active.convert(event.locationInWindow, from: nil)) { return }
        makeFirstResponder(nil)
    }
}
