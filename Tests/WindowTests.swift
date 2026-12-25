// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// The real window with everything in it, but nobody sees it: it is as good as transparent and does not come to the front.
@MainActor private final class OwnWindow {
    let window: NSWindow, settings: Settings, navigation = Navigation()
    private static let name = "com.ofkarat.tandemsound.tests.window"

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let defaults = UserDefaults(suiteName: Self.name)!
        defaults.removePersistentDomain(forName: Self.name)
        settings = Settings(defaults: defaults)
        window = WindowFactory.main(MainView(settings: settings, navigation: navigation, updates: UpdateController(defaults: defaults, current: Version("3.3")!, installer: nil), model: .shared, notices: Notices()))
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true
    }

    func close() {
        window.close()
        window.contentViewController = nil
        settings.language = .system
        UserDefaults.standard.removePersistentDomain(forName: Self.name)
    }
}

@MainActor func windowTests() async {
    let main = WindowPlace.Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 0, y: 82, width: 1512, height: 867))
    let side = WindowPlace.Display(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), visible: CGRect(x: 1512, y: 0, width: 1920, height: 1055))

    await test("the window: first in the middle, later where it was left, always as a whole on a display") {
        let size = Metrics.window
        equal(WindowPlace.frame(saved: nil, size: size, displays: [main], main: main), CGRect(x: 296, y: 156, width: 920, height: 720))
        let left = CGRect(origin: CGPoint(x: 1700, y: 200), size: size)
        equal(WindowPlace.frame(saved: left, size: size, displays: [main, side], main: main), left)
        let alone = WindowPlace.frame(saved: left, size: size, displays: [main], main: main)
        expect(main.visible.contains(alone), "the other display is gone: \(alone)")
        expect(main.visible.contains(WindowPlace.frame(saved: CGRect(origin: CGPoint(x: 100, y: -300), size: size), size: size, displays: [main], main: main)), "never behind the Dock")
    }
    await test("the panel stands under its sign and never beyond the edge of the screen") {
        let size = CGSize(width: Metrics.panel, height: 600)
        for x in stride(from: CGFloat(0), through: 1512, by: 84) {
            let frame = PanelPlace.frame(size, under: CGRect(x: x, y: 958, width: 30, height: 24), on: main.visible)
            expect(main.visible.contains(frame), "\(x): \(frame)"); expect(frame.maxY < 958)
        }
        // Whatever the height of the panel is, the window around it stays the same and shows it as a whole.
        let sign = CGRect(x: 700, y: 958, width: 30, height: 24), room = PanelPlace.room(under: sign, on: main.visible)
        let faces = [180, 420, room].map { PanelPlace.frame(CGSize(width: Metrics.panel, height: $0), under: sign, on: main.visible) }, windows = faces.map { PanelPlace.window(around: $0, on: main.visible) }
        for (window, face) in zip(windows, faces) { equal(window, windows[0]); expect(window.contains(face) && main.visible.contains(face)); equal(window.midX, face.midX) }
        equal(faces.last?.height, room, "the highest panel is as high as the room under the sign")
    }
    await test("the menu fits in the smallest window, two cards stand side by side, four two by two") {
        for size in [Metrics.smallest, Metrics.window] { expect(Metrics.Room(size).menuEnd + 28 <= size.height, "\(size)") }
        let narrow = Metrics.Room(Metrics.smallest), column = narrow.column(in: Metrics.smallest.width - narrow.menu)
        equal(TogetherPage.columns(2, in: column), 2); equal(TogetherPage.columns(3, in: column), 2); equal(TogetherPage.columns(3, in: Metrics.column), 3); equal(TogetherPage.columns(4, in: Metrics.column), 2); equal(TogetherPage.columns(1, in: 100), 1)
    }

    guard !NSScreen.screens.isEmpty else { return expect(false, "no display") }
    let own = OwnWindow(), window = own.window
    defer { own.close() }

    await test("the window never gets smaller than 720 × 480: before it is shown, after it, on every page and in every direction of writing") {
        @MainActor func squeeze(_ what: String) async {
            window.setFrame(CGRect(origin: window.frame.origin, size: CGSize(width: 300, height: 200)), display: true)
            _ = await until { window.frame.size == Metrics.smallest }
            equal(window.frame.size, CGSize(width: 720, height: 480), what)
        }
        equal(window.frame.size, Metrics.window)
        await squeeze("not shown yet")
        window.orderFront(nil)
        await squeeze("shown")
        for language in [AppLanguage.de, .ar, .en] {
            own.settings.language = language
            WindowFactory.turn(window)
            for page in Page.allCases {
                own.navigation.page = page
                try await Task.sleep(nanoseconds: 30_000_000)
                await squeeze("\(page), \(language.rawValue)")
            }
        }
        // Whoever asks for less gets the smallest size, and more is still possible.
        window.minSize = .zero; window.contentMinSize = .zero
        await squeeze("without limits")
        window.setFrame(CGRect(origin: window.frame.origin, size: CGSize(width: 900, height: 600)), display: true)
        equal(window.frame.size, CGSize(width: 900, height: 600))
    }
    await test("a size saved by an older version is raised to the smallest one") {
        let name = "com.ofkarat.tandemsound.tests.places", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(NSStringFromRect(CGRect(x: 200, y: 500, width: 720, height: 66)), forKey: "window")
        WindowPlaces(defaults: defaults).place(window)
        equal(window.frame.size, Metrics.smallest); expect(window.screen?.visibleFrame.contains(window.frame) == true)
    }
    await test("the panel has one width, whatever is in it, in every language") {
        let model = AppModel.shared
        var settings = AppSettings()
        for (index, name) in ["AirPods Pro", "Sony WH-1000XM5"].enumerated() {
            var device = DeviceSettings(address: "\(index)")
            device.lastKnownName = name; device.order = index
            settings.devices[device.address] = device
        }
        settings.together.usual = ["0", "1"]
        model.setSettingsQuietly(settings)
        defer { model.setSettingsQuietly(AppSettings()) }
        for style in PanelLayout.PeopleStyle.allCases {
            own.settings.panel.choose(.full); own.settings.panel.people = style
            for language in AppLanguage.all {
                own.settings.language = language
                let size = NSHostingView(rootView: PanelView(settings: own.settings, model: model, isPicture: true)).fittingSize
                equal(size.width, Metrics.panel, language.rawValue); expect(size.height > 400 && size.height < 900, "\(language.rawValue): \(size.height)")
            }
        }
    }
}
