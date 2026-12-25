// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// Where the panel stands: under its sign, as a whole on the screen.
enum PanelPlace {
    static let margin: CGFloat = 8, gap: CGFloat = 6
    /// At both sides of the panel, for its shadow.
    static let air: CGFloat = 36

    /// How high the panel may be. What is higher can be scrolled.
    static func room(under sign: CGRect, on screen: CGRect) -> CGFloat { min(sign.minY, screen.maxY) - gap - margin - screen.minY }

    static func frame(_ size: CGSize, under sign: CGRect, on screen: CGRect) -> CGRect {
        let x = min(max(sign.midX - size.width / 2, screen.minX + margin), screen.maxX - size.width - margin)
        let top = min(sign.minY, screen.maxY) - gap
        return CGRect(x: x.rounded(), y: max(top - size.height, screen.minY + margin).rounded(), width: size.width, height: size.height)
    }

    /// The window around the panel reaches down to the edge of the screen and can be seen only where the panel is. It stays as it is while the
    /// panel grows and shrinks in it: a window that changes its size flickers.
    static func window(around panel: CGRect, on screen: CGRect) -> CGRect {
        CGRect(x: panel.minX - air, y: screen.minY, width: panel.width + 2 * air, height: panel.maxY + gap - screen.minY)
    }
}

/// The panel under the waves in the menu bar. It takes the keyboard but does not bring the app to the front.
@MainActor
final class PanelController {
    private let makeContent: () -> PanelView
    private var panel: KeyPanel?
    private var place: (sign: CGRect, screen: CGRect) = (.zero, .zero)
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var monitor: Any?
    private var closed = Date.distantPast
    /// It is about to open.
    var onOpen: (() -> Void)?
    /// It has opened or closed.
    var onChange: (() -> Void)?

    init(content: @escaping () -> PanelView) { makeContent = content }

    var isShown: Bool { panel != nil }

    /// "sign": the place of the waves on the screen.
    func toggle(under sign: CGRect, on screen: NSScreen) {
        // The same click has just closed it by taking the keyboard away.
        guard panel == nil, Date().timeIntervalSince(closed) > 0.25 else { return close() }
        onOpen?()
        place = (sign, screen.visibleFrame)
        let new = KeyPanel(contentRect: CGRect(x: 0, y: 0, width: Metrics.panel, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.isFloatingPanel = true
        new.level = .popUpMenu
        new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        new.hidesOnDeactivate = false
        new.isReleasedWhenClosed = false
        new.isOpaque = false
        new.backgroundColor = .clear
        // The panel has a shadow of its own: it grows together with it.
        new.hasShadow = false
        new.animationBehavior = .utilityWindow
        new.title = "Tandem Sound"
        new.onCancel = { [weak self] in self?.close() }
        let content = NSHostingView(rootView: makeContent().modifier(Measured { [weak self] in self?.fit($0) }))
        content.sizingOptions = []
        new.contentView = content
        panel = new
        fit(CGSize(width: Metrics.panel, height: content.fittingSize.height))
        if DryRun.isOn { new.orderFrontRegardless() } else { new.makeKeyAndOrderFront(nil) }
        // No field is being edited until the user chooses one.
        DispatchQueue.main.async { new.makeFirstResponder(nil) }
        watch(new)
        onChange?()
    }

    func close() {
        guard let old = panel else { return }
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel = nil
        closed = Date()
        old.orderOut(nil)
        // Nothing of it stays in memory.
        old.contentView = nil
        onChange?()
    }

    private func fit(_ size: CGSize) {
        guard let panel else { return }
        let height = min(size.height, PanelPlace.room(under: place.sign, on: place.screen))
        let face = PanelPlace.frame(CGSize(width: size.width, height: height), under: place.sign, on: place.screen), frame = PanelPlace.window(around: face, on: place.screen)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        panel.face = face
    }

    /// A click elsewhere, another desktop or other displays: the panel goes away.
    private func watch(_ panel: NSPanel) {
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ object: Any? = nil) {
            observers.append((center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }))
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        guard !DryRun.isOn else { return }
        observe(.default, NSWindow.didResignKeyNotification, panel)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    private final class KeyPanel: NSPanel {
        var onCancel: (() -> Void)?
        /// What can be seen of it, on the screen.
        var face = CGRect.zero
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
        override func cancelOperation(_ sender: Any?) { onCancel?() }

        /// Next to the panel there is nothing but its shadow: a click there is a click elsewhere.
        override func sendEvent(_ event: NSEvent) {
            if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type), !face.contains(convertPoint(toScreen: event.locationInWindow)) { onCancel?(); return }
            endTyping(event)
            super.sendEvent(event)
        }
    }

    /// Tells the height of the content, which changes with what is on.
    private struct Measured: ViewModifier {
        let report: (CGSize) -> Void

        func body(content: Content) -> some View {
            content
                .background(GeometryReader { area in Color.clear.onChange(of: area.size, initial: true) { report(area.size) } })
                .padding(.top, PanelPlace.gap)
                .padding(.bottom, PanelPlace.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
