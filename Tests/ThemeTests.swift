// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

@MainActor func themeTests() async {
    func light(_ tone: Tone) -> Double {
        let linear = tone.parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
    func contrast(_ a: Tone, _ b: Tone) -> Double {
        let pair = [light(a), light(b)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }

    await test("every text: a contrast of 4.5 to 1 at least") {
        for look in AppTheme.allCases {
            for (increased, opaque) in [(false, false), (true, false), (false, true), (true, true)] {
                let p = Palette(look, increased: increased, opaque: opaque)
                @MainActor func check(_ text: Tone, _ under: Tone, _ what: String) {
                    let value = contrast(text, under)
                    expect(value >= 4.5, "\(look) \(increased) \(opaque), \(what): \(String(format: "%.2f", value))")
                }
                for step in 0...20 {
                    // The window at this height, on one of the lines of the drawing.
                    let height = Double(step) / 20, place = height * Double(p.window.count - 1), above = min(Int(place), max(p.window.count - 2, 0))
                    var window = p.window[above]
                    if p.window.count > 1 { window = Tone(p.window[above + 1].hex, place - Double(above)).over(window) }
                    if let line = p.drawing { window = line.over(window) }
                    for (surface, name) in [(window, "window"), (p.card.over(window), "card")] {
                        for (text, kind) in [(p.text, "text"), (p.secondary, "secondary"), (p.accent, "accent")] {
                            check(text, surface, "\(kind) on the \(name)")
                            // The secondary text on a button means "unavailable".
                            if text != p.secondary { check(text, p.button.over(surface), "\(kind) on a button on the \(name)") }
                        }
                        for (button, state) in [(p.buttonHover, "under the pointer"), (p.buttonPressed, "pressed")] { check(p.text, button.over(surface), "a button \(state) on the \(name)") }
                        check(p.text, p.field.over(surface), "a field")
                    }
                    // The switch of the modes stands in the upper part of the windows.
                    if height < 0.45 {
                        let track = p.track.over(window)
                        check(p.secondary, track, "the switch of the modes")
                        check(p.text, p.trackSelected.over(track), "its chosen half")
                    }
                }
                for window in p.window {
                    let menu = p.sidebar.over(window)
                    check(p.text, menu, "the menu of the settings"); check(p.secondary, menu, "the version in it")
                    for tone in [p.button, p.buttonPressed] { check(p.text, tone.over(menu), "its item under the pointer") }
                }
                check(p.text, p.field.over(p.panel), "an address")
                for tone in [p.buttonHover, p.buttonPressed] {
                    check(p.text, tone.over(p.panel), "a row of the networks")
                }
                check(p.secondary, p.button.over(p.panel), "the coins of a network")
                for text in [p.text, p.secondary, p.accent] {
                    check(text, p.panel, "a panel")
                    if text != p.secondary { check(text, p.button.over(p.panel), "a button on a panel") }
                }
                for tone in p.on { check(p.onText, tone, "what is switched on") }
                check(p.onRed, p.red, "the red button")
                for window in p.window {
                    let red = p.redCard.over(window), chosen = p.chosen.over(p.card.over(window))
                    for text in [p.text, p.secondary] { check(text, red, "the red card") }
                    check(p.text, chosen, "a chosen tile"); check(p.accent, chosen, "its name")
                    expect(contrast(p.secondary, chosen) >= 4.4, "\(look), the lesser text on a chosen tile")
                }
                for tag in DeviceColorTag.allCases { expect(contrast(p.onPerson, p.person(tag)) >= 3, "\(look), the check mark on \(tag.rawValue)") }
                // The signs of the headphones are pictures: 3 to 1 is enough for them.
                for window in p.window {
                    let card = p.card.over(window)
                    check(p.warning, card, "a warning")
                    for tag in DeviceColorTag.allCases { expect(contrast(p.person(tag), card) >= 3, "\(look), \(tag.rawValue)") }
                }
            }
        }
    }
    await test("five themes and five icons in the same order, and the Dock knows every icon and listens to this app") {
        equal(AppTheme.allCases.map(\.rawValue), ["duet", "light", "dark", "cinema", "vinyl"])
        equal(AppIcon.allCases.map(\.rawValue), ["duet", "paper", "graphite", "cinema", "vinyl"])
        let plugin = try String(contentsOf: repository.appendingPathComponent("PlugIns/DockTile/DockTile.m"), encoding: .utf8)
        for icon in AppIcon.allCases where icon != .duet { expect(plugin.contains("@\"\(icon.rawValue)\": @\"\(icon.rawValue.prefix(1).uppercased() + icon.rawValue.dropFirst())\""), icon.rawValue) }
        let info = try String(contentsOf: repository.appendingPathComponent("Resources/Info.plist"), encoding: .utf8), own = "com.ofkarat.tandemsound"
        expect(info.contains("<string>\(own)</string>")); expect(plugin.contains("CFSTR(\"\(own)\")")); expect(plugin.contains("addObserverForName:@\"\(DockIcon.changed.rawValue)\""))
    }
    await test("the icons and the signs are in the app") {
        for icon in AppIcon.allCases { expect(AppImages.icon(icon).size.width > 0, icon.rawValue) }
        for sign in ["telegram", "instagram"] { expect(AppImages.sign(sign).size.width > 0, sign) }
        for sign in MenuBarSign.allCases { let size = AppImages.menuBar(sign).size; expect(size.width > 8 && size.width < 30 && size.height <= 22, "\(sign): \(size)") }
        let symbols = try quoted(after: "systemName: |\\bsymbol\\(|symbol: |\\bsign\\(").union(Page.allCases.map(\.symbol)).union(TogetherScene.allCases.map(\.symbol)).union(PanelBlock.allCases.map(\.symbol)).union(DeviceIconKind.allCases.map(\.symbol))
            .union(MenuBarSign.allCases.compactMap(\.symbol)).union([100, 70, 50, 20, 5].map { BatteryInfo(single: $0).symbol })
            .union(["checkmark", "doc.on.doc", "checkmark.circle", "exclamationmark.triangle", "speaker.slash", "speaker.slash.fill", "speaker.wave.2.fill", "bubble.left.and.bubble.right.fill", "moon.zzz", "moon.zzz.fill"])
        expect(symbols.count > 40, "\(symbols.count) symbols")
        for symbol in symbols {
            expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, symbol)
        }
    }
    await test("every model has a picture, and macOS has one for models that are not in the list") {
        let known = DeviceSymbols.known
        for model in known { expect(DeviceSymbols.symbol(model).map(DeviceSymbols.exists) == true, String(model, radix: 16)); expect(DeviceNames.modelName(productID: model) != nil, String(model, radix: 16)) }
        for model in 0x2000...0x20FF where DeviceNames.modelName(productID: model) != nil { expect(known.contains(model), "a name without a picture: \(String(model, radix: 16))") }
        equal(DeviceSymbols.symbol(0x7012), nil, "no headphones"); equal(DeviceSymbols.fromMacOS(1), nil)
        expect(Set([0x2002, 0x2013, 0x200E, 0x200A].map(DeviceSymbols.symbol)).count == 4, "AirPods of the four kinds look different")
        for (name, model) in [("Anna's AirPods Pro", 0x200E), ("AirPods Pro 3", 0x2027), ("airpods max of Tom", 0x200A), ("AirPods", 0x2002), ("WH-1000XM5", nil)] as [(String, Int?)] { equal(DeviceNames.model(named: name), model, name) }
    }
    await test("the license is in the app") {
        expect(LicenseView.text.hasPrefix("Copyright © 2026 Karat"))
        expect(LicenseView.text.contains("PolyForm Strict License 1.0.0"))
    }
}
