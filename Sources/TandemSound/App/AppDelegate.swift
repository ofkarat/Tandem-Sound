// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings = Settings(defaults: AppPaths.defaults)
    private let model = AppModel.shared
    private let notices = Notices()
    private lazy var updates = UpdateController(defaults: AppPaths.defaults)
    private lazy var places = WindowPlaces(defaults: AppPaths.defaults)
    private lazy var plates = Plates(settings: settings)
    private lazy var panel: PanelController = PanelController { [unowned self] in
        PanelView(settings: settings, model: model) { [weak self] page in
            self?.panel.close()
            self?.showWindow(page)
        }
    }
    private lazy var statusItem: StatusItemController = StatusItemController(settings: settings, model: model, panel: panel, openWindow: { [weak self] in self?.showWindow(nil) }, openSettings: { [weak self] in self?.showWindow(.settings) })
    private let navigation = Navigation()
    private(set) var window: NSWindow?
    private var subscriptions: Set<AnyCancellable> = []
    private var systemLook: NSKeyValueObservation?
    private var updateSheet: NSWindow?
    private var signals: [DispatchSourceSignal] = []

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if ApplicationsMover.offerIfNeeded() {
            NSApp.terminate(nil)
            return
        }
        // Also when the app is ended from outside, the sound of the Mac goes back to where it was.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
        connect()
        DispatchQueue.global(qos: .utility).async { EventLog.shared.tidy() }
        DockIcon.show(settings.icon)
        NSApp.mainMenu = makeMenu()
        model.start()
        statusItem.update()
        // At login the window comes back only when it was open the last time.
        let isLogin = LoginItem.opened(by: event) || DryRun.opensAtLogin
        if !isLogin { showWindow(nil) } else if settings.isWindowOpen { showWindow(nil, quietly: true) }
        updates.schedule()
        leaveDock()
    }

    private func connect() {
        model.showWindow = { [weak self] in self?.showWindow(nil) }
        model.tell = { [weak self] title, text in self?.plates.show(title, text) { self?.showWindow(.together) } }
        // One thing at a time on the screen: the panel takes the place of the window.
        panel.onOpen = { [weak self] in
            guard let window = self?.window, window.isVisible, window.attachedSheet == nil else { return }
            self?.settings.isWindowOpen = false
            window.close()
        }
        panel.onChange = { [weak self] in
            guard let self else { return }
            self.statusItem.item?.button?.highlight(self.panel.isShown)
            if !self.panel.isShown { self.tidy() }
        }
        systemLook = NSApp.observe(\.effectiveAppearance, options: .initial) { [weak self] app, _ in
            MainActor.assumeIsolated {
                let isDark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                if self?.settings.isSystemDark != isDark { self?.settings.isSystemDark = isDark }
            }
        }
        updates.onFound = { [weak self] byHand in self?.offerUpdate(byHand: byHand) }
        updates.onInstalled = { [weak self] in
            self?.closeUpdate()
            Relaunch.afterQuit(Bundle.main.bundleURL)
            NSApp.terminate(nil)
        }

        // Values arrive before they are stored, so the reaction waits for the next turn of the run loop.
        func react<P: Publisher>(to publisher: P, _ action: @escaping @MainActor (AppDelegate) -> Void) where P.Failure == Never {
            publisher.receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { if let self { action(self) } } }
                .store(in: &subscriptions)
        }
        react(to: settings.$language.dropFirst()) { $0.languageChanged() }
        react(to: settings.$icon.dropFirst()) { DockIcon.show($0.settings.icon) }
        react(to: settings.$staysOnTop.dropFirst()) { me in me.window?.level = me.settings.staysOnTop ? .floating : .normal }
        react(to: settings.$showsInMenuBar.dropFirst()) { me in
            me.statusItem.update()
            me.leaveDock()
        }
        react(to: settings.$sign.dropFirst()) { $0.statusItem.update() }
        react(to: settings.$showsBattery.dropFirst()) { $0.statusItem.update() }
        react(to: model.$isTalking.dropFirst()) { $0.statusItem.update() }
        // The battery and the silence for everybody: a moment later is soon enough.
        react(to: model.objectWillChange.throttle(for: 0.5, scheduler: DispatchQueue.main, latest: true)) { $0.statusItem.update() }
        react(to: model.bluetooth.$devices.dropFirst()) { $0.statusItem.update() }
        react(to: navigation.$page) { $0.window?.title = $0.navigation.page.title }

        let center = NotificationCenter.default
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (AppDelegate) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { $0.updates.schedule() }
        // The 12/24-hour clock, the region or the language of the system.
        observe(center, NSLocale.currentLocaleDidChangeNotification) { me in
            Loc.apply(me.settings.language)
            me.languageChanged()
        }
        observe(center, NSApplication.didChangeScreenParametersNotification) { me in
            if let window = me.window, window.isVisible, !window.isMiniaturized { me.places.place(window) }
            me.places.displaysChanged()
        }
        observe(DistributedNotificationCenter.default(), SingleInstance.showRequest) { $0.showWindow(nil) }
    }

    private func languageChanged() {
        NSApp.mainMenu = makeMenu()
        window?.title = navigation.page.title
        WindowFactory.turn(window)
        settings.objectWillChange.send()
        model.objectWillChange.send()
    }

    private func makeMenu() -> NSMenu {
        MainMenu.make(target: self, about: #selector(showAbout), settings: #selector(showSettings), support: #selector(showSupport))
    }

    // MARK: Window

    /// "quietly": macOS opens the app at login, and the user may be busy with something else already.
    private func showWindow(_ page: Page?, quietly: Bool = false) {
        // A new window begins with everybody.
        if let page { navigation.page = page } else if window == nil { navigation.page = .together }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if window == nil {
            let new = WindowFactory.main(MainView(settings: settings, navigation: navigation, updates: updates, model: model, notices: notices))
            new.title = navigation.page.title
            new.delegate = self
            new.level = settings.staysOnTop ? .floating : .normal
            window = new
        }
        guard let window else { return }
        settings.isWindowOpen = true
        let isBack = enterDock()
        if !window.isVisible, !window.isMiniaturized { places.place(window) }
        if quietly {
            window.orderFront(nil)
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            // An app that has just come back to the Dock gets its menus only with the second call.
            if isBack { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { NSApp.activate() } }
        }
        // No field is being edited until the user chooses one.
        DispatchQueue.main.async { if window.attachedSheet == nil { window.makeFirstResponder(nil) } }
        offerUpdate(byHand: false)
    }

    /// Whether the icon has just come back.
    private func enterDock() -> Bool {
        guard NSApp.activationPolicy() != .regular else { return false }
        NSApp.setActivationPolicy(.regular)
        DockIcon.show(settings.icon)
        return true
    }

    /// No window is open: the icon leaves the Dock, unless the user keeps it there. The app goes on in the menu bar.
    private func leaveDock() {
        // The next window may be on its way already.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            guard !panel.isShown, NSApp.activationPolicy() == .regular, !DockIcon.isNeeded(hasWindow: window != nil, showsInMenuBar: settings.showsInMenuBar, closing: settings.closing) else { return }
            NSApp.setActivationPolicy(.accessory)
            // macOS puts everything of the app away with the icon, but the plates must stay.
            plates.stay()
            sayWhereItIs()
        }
    }

    /// Only the first time the icon leaves the Dock, so that nobody thinks the app is gone.
    private func sayWhereItIs() {
        guard !settings.hasSaidWhereItIs else { return }
        settings.hasSaidWhereItIs = true
        plates.show(L("I am up here, in the menu bar"), for: 5)
    }

    @objc private func showSettings() { showWindow(.settings) }
    @objc private func showAbout() { showWindow(.about) }
    @objc private func showSupport() { showWindow(.support) }

    /// The red button and Command-W: what comes after them is the choice of the user.
    /// Quitting begins right here, as with Command-Q.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        settings.isWindowOpen = false
        guard settings.closing == .quit else { return true }
        NSApp.terminate(nil)
        return false
    }

    /// The window is built anew the next time: a closed one takes neither memory nor time.
    func windowWillClose(_ notification: Notification) {
        guard let old = notification.object as? NSWindow, old === window else { return }
        window = nil
        DispatchQueue.main.async { [self] in
            old.contentViewController = nil
            tidy()
        }
    }

    /// Nothing is open: what was needed only for drawing goes back to macOS.
    private func tidy() {
        guard window == nil, !panel.isShown else { return }
        AppImages.forget()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
        leaveDock()
    }

    /// An open sheet must not hold up a restart of the Mac.
    func windowWillBeginSheet(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        DispatchQueue.main.async { window.attachedSheet?.preventsApplicationTerminationWhenModal = false }
    }

    /// A new version found meanwhile waited for this.
    func windowDidEndSheet(_ notification: Notification) {
        DispatchQueue.main.async { [self] in offerUpdate(byHand: false) }
    }

    func windowDidMove(_ notification: Notification) { if let window { places.remember(window) } }
    func windowDidResize(_ notification: Notification) { if let window { places.remember(window) } }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // At login macOS may ask twice: for the login item and for the last session.
        if !LoginItem.opened(by: NSAppleEventManager.shared().currentAppleEvent) { showWindow(nil) }
        return false
    }

    /// The sound goes back to macOS first. That may take a moment, and nobody has to watch it.
    func applicationWillTerminate(_ notification: Notification) {
        window?.orderOut(nil)
        panel.close()
        model.shutdown()
    }

    // MARK: Updates

    /// Shows the new version in the open window. By itself only once for every version.
    private func offerUpdate(byHand: Bool) {
        guard updates.found != nil, byHand || updates.isFresh, updateSheet == nil else { return }
        guard let window, window.isVisible, !window.isMiniaturized, window.attachedSheet == nil else { return }
        updates.prepareOffer()
        let later = { [weak self] in
            self?.updates.postpone()
            self?.closeUpdate()
        }
        let sheet = WindowFactory.sheet(Themed(settings: settings) { [updates, icon = settings.icon] in UpdateView(updates: updates, icon: icon, close: later) })
        updateSheet = sheet
        window.beginSheet(sheet)
    }

    private func closeUpdate() {
        guard let sheet = updateSheet else { return }
        updates.cancelInstalling()
        updateSheet = nil
        sheet.sheetParent?.endSheet(sheet)
    }
}
