// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// The sign in the menu bar. A click opens the panel, a right click the menu.
@MainActor
final class StatusItemController: NSObject {
    private let settings: Settings
    private let model: AppModel
    private let panel: PanelController
    private let openWindow: () -> Void
    private let openSettings: () -> Void
    private(set) var item: NSStatusItem?
    private var monitor: Any?
    /// What is drawn now: the name of the picture and the text next to it.
    private var drawn: (sign: String, text: String)?

    init(settings: Settings, model: AppModel, panel: PanelController, openWindow: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.settings = settings
        self.model = model
        self.panel = panel
        self.openWindow = openWindow
        self.openSettings = openSettings
        super.init()
    }

    /// Called at the launch and whenever something about the sign or the sound has changed.
    func update() {
        guard settings.showsInMenuBar else { return remove() }
        if item == nil { create() }
        draw()
    }

    /// The sign says at a glance why it is quiet.
    private func draw() {
        let isMuted = model.settings.masterMuted && !model.activeDevices.isEmpty
        let special = model.isTalking ? "bubble.left.and.bubble.right.fill" : isMuted ? "speaker.slash.fill" : nil
        let sign = special ?? settings.sign.rawValue
        let levels = settings.showsBattery ? model.activeDevices.compactMap { model.bluetooth.device($0.address)?.battery?.lowest } : []
        let text = levels.map { Fmt.percent($0) }.joined(separator: "  ")
        guard drawn?.sign != sign || drawn?.text != text, let button = item?.button else { return }
        drawn = (sign, text)
        button.image = special.map(AppImages.symbol) ?? AppImages.menuBar(settings.sign)
        button.title = text
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .medium)
        button.imagePosition = text.isEmpty ? .imageOnly : .imageLeading
    }

    private func create() {
        let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        new.button?.setAccessibilityLabel("Tandem Sound")
        new.button?.target = self
        new.button?.action = #selector(press)
        new.button?.sendAction(on: .leftMouseDown)
        // The button must not see a click that opens the menu: the menu takes the end of the click for itself,
        // and the button would wait for it and hold up the whole app.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.opensMenu(event) ?? false } ? nil : event
        }
        item = new
    }

    private func remove() {
        guard let old = item else { return }
        panel.close()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        item = nil
        drawn = nil
        NSStatusBar.system.removeStatusItem(old)
    }

    // MARK: Clicks

    private func opensMenu(_ event: NSEvent) -> Bool {
        guard let window = item?.button?.window, event.window === window,
              event.type == .rightMouseDown || event.modifierFlags.contains(.control) else { return false }
        showMenu()
        return true
    }

    @objc private func press() {
        let event = NSApp.currentEvent
        guard let button = item?.button, let window = button.window else { return }
        var sign = window.convertToScreen(button.convert(button.bounds, to: nil))
        var screen = window.screen
        // Every display has its own sign: the panel opens under the one that was clicked.
        let mouse = NSEvent.mouseLocation
        if event?.type == .leftMouseDown, let clicked = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }), clicked != screen {
            sign = CGRect(x: mouse.x, y: clicked.visibleFrame.maxY, width: 0, height: 0)
            screen = clicked
        }
        guard let screen = screen ?? NSScreen.main else { return }
        panel.toggle(under: sign, on: screen)
    }

    private func showMenu() {
        panel.close()
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = Loc.isRightToLeft ? .rightToLeft : .leftToRight
        menu.addItem(withTitle: L("Open Window"), action: #selector(open), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Settings…"), action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Quit Tandem Sound"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "").target = NSApp
        // With a menu of its own the item would open it at every click.
        item?.menu = menu
        item?.button?.performClick(nil)
        item?.menu = nil
    }

    @objc private func open() { openWindow() }
    @objc private func showSettings() { openSettings() }
}
