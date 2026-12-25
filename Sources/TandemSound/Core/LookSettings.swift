// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Combine

/// The themes, in the order they are shown in. A new one needs a case here, a name and its colors in Palette.
enum AppTheme: String, CaseIterable {
    case duet, light, dark, cinema, vinyl

    var isDark: Bool { self != .light }
}

/// In the order of the themes they go with.
enum AppIcon: String, CaseIterable { case duet, paper, graphite, cinema, vinyl }

/// What the red button of the window does, in the order of the settings.
enum CloseAction: String, CaseIterable {
    /// The icon stays in the Dock with its dot, as with most programs.
    case dock
    /// The icon leaves the Dock, and the app waits in the menu bar.
    case menuBar
    case quit
}

/// The sign in the menu bar. While everybody talks or nobody hears anything, another one stands there.
enum MenuBarSign: String, CaseIterable {
    /// The logo.
    case waves
    case headphones, people

    /// Nil: drawn by the app itself.
    var symbol: String? {
        switch self {
        case .waves: return nil
        case .headphones: return "headphones"
        case .people: return "person.2.fill"
        }
    }
}

/// How the app looks and behaves and which language it speaks, saved as soon as it changes. Everything about the sound is in AppSettings.
@MainActor
final class Settings: ObservableObject {
    private let defaults: UserDefaults

    @Published var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    /// One theme by day and another by night, together with macOS.
    @Published var followsSystem: Bool { didSet { defaults.set(followsSystem, forKey: "followsSystem") } }
    @Published var dayTheme: AppTheme { didSet { defaults.set(dayTheme.rawValue, forKey: "dayTheme") } }
    @Published var nightTheme: AppTheme { didSet { defaults.set(nightTheme.rawValue, forKey: "nightTheme") } }
    /// The look of macOS now; it is not saved.
    @Published var isSystemDark = false
    @Published var language: AppLanguage { didSet { defaults.set(language.rawValue, forKey: "language"); Loc.apply(language) } }
    @Published var icon: AppIcon { didSet { defaults.set(icon.rawValue, forKey: "icon") } }

    @Published var closing: CloseAction { didSet { defaults.set(closing.rawValue, forKey: "closing") } }
    @Published var staysOnTop: Bool { didSet { defaults.set(staysOnTop, forKey: "staysOnTop") } }

    @Published var showsInMenuBar: Bool { didSet { defaults.set(showsInMenuBar, forKey: "menuBar") } }
    @Published var sign: MenuBarSign { didSet { defaults.set(sign.rawValue, forKey: "menuBarSign") } }
    /// The battery of the headphones next to the sign.
    @Published var showsBattery: Bool { didSet { defaults.set(showsBattery, forKey: "menuBarBattery") } }
    /// What the panel of the menu bar consists of.
    @Published var panel: PanelLayout { didSet { defaults.set(try? JSONEncoder().encode(panel), forKey: "panel") } }

    /// The window was open when it was last heard of: a launch at login brings it back only then.
    var isWindowOpen: Bool {
        get { defaults.object(forKey: "windowIsOpen") as? Bool ?? true }
        set { if newValue != isWindowOpen { defaults.set(newValue, forKey: "windowIsOpen") } }
    }

    /// The first time the icon leaves the Dock, the app says where it has gone.
    var hasSaidWhereItIs: Bool {
        get { defaults.bool(forKey: "saidWhereItIs") }
        set { defaults.set(newValue, forKey: "saidWhereItIs") }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let saved = Saved(defaults)
        theme = saved.theme
        followsSystem = saved.followsSystem
        dayTheme = saved.dayTheme
        nightTheme = saved.nightTheme
        language = saved.language
        icon = saved.icon
        closing = saved.closing
        staysOnTop = saved.staysOnTop
        showsInMenuBar = saved.showsInMenuBar
        sign = saved.sign
        showsBattery = saved.showsBattery
        panel = saved.panel
        Loc.apply(language)
    }

    /// The theme for now.
    var shownTheme: AppTheme { followsSystem ? isSystemDark ? nightTheme : dayTheme : theme }

    // MARK: Starting over

    /// What the user has chosen. Whether the window is open is not a choice.
    static let keys = ["theme", "followsSystem", "dayTheme", "nightTheme", "language", "icon", "closing", "staysOnTop", "menuBar", "menuBarSign", "menuBarBattery", "panel", "saidWhereItIs"]

    /// Something that "Reset" would put back. Themes and icons are a matter of taste and do not count.
    var isChanged: Bool {
        let usual = Saved(nil)
        var layout = panel
        layout.theme = usual.panel.theme
        return language != usual.language || closing != usual.closing || staysOnTop != usual.staysOnTop || showsInMenuBar != usual.showsInMenuBar || showsBattery != usual.showsBattery || layout != usual.panel
    }

    /// Everything as on the first day, at once in all windows.
    func reset() {
        let usual = Saved(nil)
        theme = usual.theme
        followsSystem = usual.followsSystem
        dayTheme = usual.dayTheme
        nightTheme = usual.nightTheme
        language = usual.language
        icon = usual.icon
        closing = usual.closing
        staysOnTop = usual.staysOnTop
        showsInMenuBar = usual.showsInMenuBar
        sign = usual.sign
        showsBattery = usual.showsBattery
        panel = usual.panel
        Self.keys.forEach(defaults.removeObject)
    }
}

/// What is saved, and the usual value of everything that is not. Nil: a Mac that has never seen Tandem Sound.
private struct Saved {
    let theme: AppTheme, followsSystem: Bool, dayTheme: AppTheme, nightTheme: AppTheme
    let language: AppLanguage, icon: AppIcon
    let closing: CloseAction, staysOnTop: Bool
    let showsInMenuBar: Bool, sign: MenuBarSign, showsBattery: Bool, panel: PanelLayout

    init(_ defaults: UserDefaults?) {
        func flag(_ key: String, _ usual: Bool) -> Bool { defaults?.object(forKey: key) as? Bool ?? usual }
        func choice<T: RawRepresentable>(_ key: String, _ usual: T) -> T where T.RawValue == String { defaults?.string(forKey: key).flatMap(T.init(rawValue:)) ?? usual }
        theme = choice("theme", .duet)
        followsSystem = flag("followsSystem", false)
        dayTheme = choice("dayTheme", .light)
        nightTheme = choice("nightTheme", .duet)
        language = choice("language", .system)
        icon = choice("icon", .duet)
        closing = choice("closing", .dock)
        staysOnTop = flag("staysOnTop", false)
        showsInMenuBar = flag("menuBar", true)
        sign = choice("menuBarSign", .waves)
        showsBattery = flag("menuBarBattery", false)
        panel = defaults?.data(forKey: "panel").flatMap { try? JSONDecoder().decode(PanelLayout.self, from: $0) } ?? PanelLayout()
    }
}
