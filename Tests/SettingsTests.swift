// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

private func migrated(_ json: String) throws -> AppSettings { try SettingsCoding.decode(Data(json.utf8)) }

/// Settings as version 3.1 wrote them (shortened).
private let v5 = """
{"version":5,"masterVolume":0.8,"general":{"alwaysOnTop":true,"notifyConnected":true,"notifyDisconnected":false,"lowBatteryThreshold":30},
 "devices":{
  "aa":{"address":"aa","lastKnownName":"AirPods Pro","autoConnectOnLaunch":false,"autoReconnect":true,"reconnectAttempts":5,"volumeOnConnect":"fixed","fixedVolume":0.6,"volume":0.33,"showBattery":false,
        "eq":{"presetID":"movieDialogue","customGains":[3],"enabled":true}},
  "bb":{"address":"bb","customName":"Mine","autoConnectOnLaunch":true,"volumeOnConnect":"last","fixedVolume":0.5,"source":{"apps":{"_0":["com.apple.Safari"]}},"eq":{"presetID":"user-1"}},
  "cc":{"address":"cc","soundOnConnect":false,"defaultSource":{"nothing":{}},"volumeOnConnect":7}},
 "macEQ":{"enabled":false,"outputs":{"speakers":{"presetID":"rock","customGains":[1]}}},
 "sound":{"fadeMs":900,"favoritePresets":["rock"],"autoBufferFrames":{"aa:output":128},"customPresets":[{"id":"user-1","name":"Evening","gains":[1,2,3,4,5,6,7,8,9,10],"preamp":-3}]},
 "keys":{"isOn":true,"start":6400,"codes":{"talk":40,"device1Up":18,"6B1B36C5-7B0A-4C07-9E1B-5A1D0F7C2C11":19},"volumeKeys":"allDevices","volumeStep":10},
 "profiles":{"profiles":[{"id":"6B1B36C5-7B0A-4C07-9E1B-5A1D0F7C2C11","name":"Evening","devices":{}}]},
 "together":{"sleepMinutes":10,"scene":"movie","before":{"aa":{"soundOn":true,"volume":0.5,"source":{"allMac":{}},"eq":{"presetID":"bass"},"nightMode":true,"balance":0,"mono":false,"swapChannels":false,"delayMs":0,"maxVolume":1}}}}
"""

func settingsTests() {
    check("the settings of 3.1: whatever has become simpler means the same as before") {
        let s = try migrated(v5)
        equal(s.version, 7); expect(!s.general.notifyDisconnected && s.general.notifyLowBattery)
        equal(["aa", "bb", "cc"].map { s.devices[$0]?.connectsItself }, [true, true, false]); equal(["aa", "bb", "cc"].map { s.devices[$0]?.startVolume }, [0.6, nil, nil])
        equal(s.devices["aa"]?.deviceName, "AirPods Pro"); equal(s.devices["bb"]?.displayName, "Mine"); equal(s.devices["bb"]?.source, .apps(["com.apple.Safari"]))
        equal(s.devices["aa"]?.eq.presetID, "vocalBooster"); equal(s.devices["aa"]?.eq.manual, EQ.normalized([3])); equal(s.devices["bb"]?.eq.presetID, "user-1"); equal(s.sound.customPresets, [EQPreset(id: "user-1", name: "Evening", gains: (1...10).map(Double.init))])
        equal(s.sound.autoBufferFrames, ["aa:output": 128])
        equal(s.keys.codes, ["talk": 40], "the keys of what is gone are free again"); equal(s.keys.keyStart, .standard)
        equal(s.together.scene, .movie); equal(s.together.before, ["aa": BeforeScene(source: .allMac, eq: EQSetting(presetID: "bassBooster"), nightMode: true)])
    }
    check("the equalizer of the Mac had a switch: without it the speakers keep their own sound") {
        equal(try migrated(v5).macEQ.outputs["speakers"]?.presetID, "off")
        let on = try migrated(v5.replacingOccurrences(of: #""macEQ":{"enabled":false"#, with: #""macEQ":{"enabled":true"#))
        equal(on.macEQ.outputs["speakers"]?.presetID, "rock"); equal(on.macEQ.outputs["speakers"]?.manual, EQ.normalized([1]))
    }
    check("up to 3.2 everybody had a volume of their own and a share of it: now it is as loud as it was heard, together as for the quietest") {
        let s = try migrated(v5)
        for (address, volume) in ["aa": 0.264, "bb": 0.4, "cc": 0.4] { expect(abs((s.devices[address]?.volume ?? 0) - volume) < 1e-9, address); expect(s.devices[address]?.hasOwnVolume == false) }
        expect(abs(s.masterVolume - 0.264) < 1e-9)
        equal(try migrated(#"{"version":6,"masterVolume":0.7}"#).masterVolume, 0.5, "without headphones"); equal(try migrated(#"{"version":7,"masterVolume":0.7}"#).masterVolume, 0.7)
    }
    check("the picture was saved as a kind up to 3.2: now it is that of macOS, and what is chosen later stays") {
        let old = #"{"version":6,"devices":{"aa":{"address":"aa","icon":"speaker","lastKnownName":"JBL Flip 6"},"bb":{"address":"bb","icon":"airpods","lastKnownName":"Anna's AirPods Pro 3"}}}"#
        let s = try migrated(old)
        equal(s.devices["aa"]?.icon, nil); equal(s.devices["aa"]?.kind, .speaker); equal(s.devices["aa"]?.symbol, "hifispeaker")
        equal(s.devices["bb"]?.symbol, DeviceSymbols.symbol(0x2027)); expect(s.devices["bb"]?.symbol != "airpods")
        let chosen = try migrated(old.replacingOccurrences(of: #""version":6"#, with: #""version":7"#)); equal(chosen.devices["bb"]?.icon, .airpods); equal(chosen.devices["bb"]?.symbol, "airpods")
    }
    check("the settings of 3.3 are read as they were written") {
        var s = try migrated(v5)
        s.devices["aa"]?.connectsItself = false
        s.devices["aa"]?.startVolume = nil
        s.devices["cc"]?.startVolume = 0.2
        s.macEQ.outputs["speakers"]?.presetID = "jazz"
        s.keys.codes = [:]
        s.masterVolume = 0.9
        if var own = s.devices["aa"] { (own.model, own.kind, own.icon, own.hasOwnVolume) = (0x2027, .inEar, .speaker, true); s.devices["aa"] = own }
        equal(try SettingsCoding.decode(SettingsCoding.encode(s)), s)
    }
    check("a file without a version, with gaps and with nonsense: the rest is as usual") {
        let s = try migrated(#"{"devices":{"aa":{"address":"aa","volume":"loud","color":"plaid","balance":0.5}},"keys":{"start":0}}"#)
        var own = DeviceSettings(address: "aa")
        own.balance = 0.5
        equal(s.devices, ["aa": own]); equal(s.system, SystemSettings()); equal(s.keys.keyStart, .standard); equal(s.version, 7)
        for text in ["", "[]", "{"] { expect((try? migrated(text)) == nil, text) }
    }
    check("new settings: nobody is called, everything sounds as it is, the first two colors are those of the logo") {
        let own = DeviceSettings(address: "x")
        expect(!own.connectsItself && own.soundOn && !own.nightMode && !own.hasOwnVolume); equal(own.eq, .off); equal(own.source, .allMac); equal(own.startVolume, nil)
        equal(Array(DeviceColorTag.allCases.prefix(2)), [.blue, .pink]); expect(!AppSettings().isChanged)
    }
}

@MainActor func lookTests() async {
    let name = "com.ofkarat.tandemsound.tests.look", defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name); Loc.apply(.system) }

    await test("the first launch: the sign in the menu bar, the red button leaves the app in the Dock, one theme for day and night") {
        defaults.removePersistentDomain(forName: name)
        let settings = Settings(defaults: defaults)
        equal(settings.theme, .duet); equal(settings.icon, .duet); equal(settings.language, .system); expect(!settings.followsSystem); equal(settings.shownTheme, .duet)
        expect(settings.showsInMenuBar && !settings.showsBattery && !settings.staysOnTop); equal(settings.sign, .waves); equal(settings.closing, .dock); equal(settings.panel, PanelLayout()); expect(settings.isWindowOpen && !settings.hasSaidWhereItIs)
        equal(CloseAction.allCases, [.dock, .menuBar, .quit]); equal(Page.settings, .general); equal(Array(Page.allCases.suffix(4)), [.general, .menu, .support, .about])
    }
    await test("what is chosen is there again after the next launch; unknown words are of no harm") {
        defaults.removePersistentDomain(forName: name)
        let settings = Settings(defaults: defaults)
        settings.theme = .vinyl; settings.icon = .vinyl; settings.closing = .quit; settings.sign = .people; settings.showsBattery = true; settings.staysOnTop = true; settings.isWindowOpen = false
        settings.panel.choose(.full); settings.panel.people = .slim; settings.panel.theme = "light"; settings.followsSystem = true; settings.nightTheme = .cinema
        let again = Settings(defaults: defaults)
        equal(again.theme, .vinyl); equal(again.icon, .vinyl); equal(again.closing, .quit); equal(again.sign, .people); expect(again.showsBattery && again.staysOnTop && !again.isWindowOpen); equal(again.panel, settings.panel)
        equal(again.shownTheme, .light); again.isSystemDark = true; equal(again.shownTheme, .cinema)
        for key in ["theme", "icon", "closing", "menuBarSign"] { defaults.set("neon", forKey: key) }
        defaults.set(Data("?".utf8), forKey: "panel")
        let broken = Settings(defaults: defaults)
        equal(broken.theme, .duet); equal(broken.icon, .duet); equal(broken.closing, .dock); equal(broken.sign, .waves); equal(broken.panel, PanelLayout())
    }
    await test("the icon in the Dock comes and goes with the window, or stays") {
        @MainActor func isNeeded(_ hasWindow: Bool, _ inMenuBar: Bool, _ closing: CloseAction) -> Bool { DockIcon.isNeeded(hasWindow: hasWindow, showsInMenuBar: inMenuBar, closing: closing) }
        expect(isNeeded(true, true, .menuBar)); expect(isNeeded(true, false, .menuBar))
        expect(!isNeeded(false, true, .menuBar)); expect(isNeeded(false, true, .dock)); expect(isNeeded(false, false, .menuBar), "the only way back")
    }
    await test("the red button without the icon in the menu bar: the note says that the app stays in the Dock") {
        for language in AppLanguage.all {
            Loc.apply(language)
            for action in CloseAction.allCases { equal(action.note(hasIcon: false) == action.note(hasIcon: true), action != .menuBar, "\(language.rawValue), \(action)") }
        }
        Loc.apply(.system)
    }
    /// Everything that can be chosen, one line for each published property.
    @MainActor func choices(_ s: Settings) -> [Choice] {
        ([s.theme, s.followsSystem, s.dayTheme, s.nightTheme, s.language, s.icon, s.closing, s.staysOnTop, s.showsInMenuBar, s.sign, s.showsBattery, s.panel] as [any Equatable]).map(Choice.init)
    }
    await test("reset: every choice is as on the first day, and what has happened is not a choice") {
        defaults.removePersistentDomain(forName: name)
        let model = AppModel.shared, s = Settings(defaults: defaults), usual = choices(s), updates = UpdateController(defaults: defaults, installer: nil)
        defer { model.setSettingsQuietly(AppSettings()) }
        // The look of macOS is no choice; everything else is in the list.
        equal(Mirror(reflecting: s).children.filter { $0.label?.hasPrefix("_") == true }.count, usual.count + 1)
        s.theme = .vinyl; s.followsSystem = true; s.dayTheme = .cinema; s.nightTheme = .dark; s.language = .de; s.icon = .vinyl; s.closing = .quit; s.staysOnTop = true
        s.showsInMenuBar = false; s.sign = .people; s.showsBattery = true; s.panel.choose(.quick); s.hasSaidWhereItIs = true; s.isWindowOpen = false; updates.isAutomatic = false
        defaults.set("{{1, 2}, {3, 4}}", forKey: "window")
        for (one, other) in zip(choices(s), usual) { expect(one != other, "not changed by the test: \(one)") }
        var sound = AppSettings()
        sound.sound.boost = .p150
        for (index, address) in ["bb", "aa"].enumerated() {
            var own = DeviceSettings(address: address)
            (own.lastKnownName, own.customName, own.color, own.order, own.volume, own.maxVolume) = ("AirPods \(address)", "Mine", .gray, index, 0.9, 0.95)
            (own.model, own.kind, own.icon, own.hasOwnVolume) = (0x2027, .airpods, .speaker, true)
            sound.devices[address] = own
        }
        model.setSettingsQuietly(sound)

        FactoryReset.run(s, updates, model, defaults: defaults)
        equal(choices(s), usual); expect(updates.isAutomatic && !s.hasSaidWhereItIs && !s.isWindowOpen); equal(Loc.code, Loc.resolve(.system), "the language too")
        for key in Settings.keys + ["window"] { expect(defaults.object(forKey: key) == nil, "\(key) is still saved") }
        equal(choices(Settings(defaults: defaults)), usual, "after the next launch as well")
        let devices = model.settings.devices.values.sorted { $0.order < $1.order }
        equal(devices.map(\.address), ["bb", "aa"], "the headphones stay known, in their places"); equal(devices.map(\.displayName), ["AirPods bb", "AirPods aa"]); equal(devices.map(\.color), [.blue, .pink])
        equal(devices.map(\.volume), [0.5, 0.5]); expect(!devices.contains(where: \.hasOwnVolume)); equal(devices.map(\.maxVolume), [1, 1]); equal(devices.map(\.model), [0x2027, 0x2027]); equal(devices.map(\.icon), [nil, nil]); equal(model.settings.sound, AppSettings().sound); expect(!model.settings.isChanged)
    }
    await test("reset: there is something to do only after a change; a theme, an icon and what is turned while listening are none") {
        let model = AppModel.shared, updates = UpdateController(defaults: defaults, installer: nil)
        defer { model.setSettingsQuietly(AppSettings()); defaults.removePersistentDomain(forName: name) }
        defaults.removePersistentDomain(forName: name)
        let s = Settings(defaults: defaults)
        @MainActor func isNeeded() -> Bool { FactoryReset.isNeeded(s, updates, model, opensAtLogin: false) }
        let taste: [@MainActor (Settings) -> Void] = [{ $0.theme = .vinyl }, { $0.followsSystem = true }, { $0.dayTheme = .cinema }, { $0.nightTheme = .dark }, { $0.icon = .vinyl }, { $0.sign = .people }, { $0.panel.theme = "light" }]
        let looks: [@MainActor (Settings) -> Void] = [{ $0.language = .de }, { $0.closing = .menuBar }, { $0.staysOnTop = true }, { $0.showsInMenuBar = false }, { $0.showsBattery = true }, { $0.panel.showsAbsent = false }, { $0.panel.showsBattery = false }, { $0.panel.people = .slim }]
        expect(!isNeeded(), "on the first day")
        for (index, change) in taste.enumerated() { change(s); expect(!isNeeded(), "taste \(index)"); s.reset() }
        for (index, change) in looks.enumerated() { change(s); expect(isNeeded(), "change \(index)"); s.reset(); expect(!isNeeded(), "after the reset of change \(index)") }
        @MainActor func sound(_ change: (inout AppSettings) -> Void) -> Bool {
            var new = AppSettings()
            new.devices["aa"] = DeviceSettings(address: "aa")
            change(&new)
            model.setSettingsQuietly(new)
            return isNeeded()
        }
        let evening: [(inout AppSettings) -> Void] = [
            { _ in }, { $0.masterVolume = 0.2 }, { $0.masterMuted = true }, { $0.devices["aa"]?.volume = 0.9 }, { $0.devices["aa"]?.hasOwnVolume = true }, { $0.devices["aa"]?.model = 0x2027 }, { $0.devices["aa"]?.kind = .inEar }, { $0.devices["aa"]?.source = .nothing }, { $0.devices["aa"]?.soundOn = false }, { $0.devices["aa"]?.color = .gray },
            { $0.devices["aa"]?.icon = .speaker }, { $0.devices["aa"]?.lastKnownName = "AirPods" }, { $0.devices["aa"]?.eq.manual = EQ.normalized([3]) }, { $0.together.usual = ["aa", "bb"] }, { $0.sound.autoBufferFrames = ["x": 512] },
            { $0.programs.knownNames = ["x": "X"] }, { $0.programs.volumes = ["x": 0.5] }, { $0.macEQ.outputNames = ["x": "X"] }, { $0.macEQ.outputs = ["x": .off] },
            // An evening that is not over yet: afterwards it gives everything back.
            { $0.play(.movie, for: ["aa"]) }, { $0.play(.night, for: ["aa"]) }]
        let changes: [(inout AppSettings) -> Void] = [
            { $0.devices["aa"]?.customName = "Mine" }, { $0.devices["aa"]?.eq = EQSetting(presetID: "rock") }, { $0.devices["aa"]?.nightMode = true }, { $0.devices["aa"]?.startVolume = 0.3 }, { $0.devices["aa"]?.maxVolume = 0.7 },
            { $0.devices["aa"]?.connectsItself = true }, { $0.devices["aa"]?.hidden = true }, { $0.devices["aa"]?.balance = 0.2 }, { $0.macEQ.outputs = ["x": EQSetting(presetID: "rock")] }, { $0.sound.boost = .p200 },
            { $0.sound.customPresets = [EQPreset(id: "user-1", name: "Evening", gains: EQ.flat)] }, { $0.keys.isOn = false }, { $0.keys.codes["talk"] = nil }, { $0.together.inSync = false },
            { $0.general.notifyDisconnected.toggle() }, { $0.system.keepBuiltInMic.toggle() }]
        for (index, change) in evening.enumerated() { expect(!sound(change), "while listening \(index)") }
        for (index, change) in changes.enumerated() { expect(sound(change), "change of the sound \(index)"); model.resetSettings(); expect(!isNeeded(), "after the reset of the sound \(index)") }
        expect(FactoryReset.isNeeded(s, updates, model, opensAtLogin: true))
        updates.isAutomatic = false
        expect(isNeeded(), "the daily check")
    }
    await test("every key of the settings is known to the reset") {
        let code = try String(contentsOf: repository.appendingPathComponent("Sources/TandemSound/Core/LookSettings.swift"), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: "defaults\\.set\\([^\n]*?forKey: \"([^\"]+)\"\\)")
        let written = Set(pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)).map { String(code[Range($0.range(at: 1), in: code)!]) })
        equal(written.subtracting(["windowIsOpen"]), Set(Settings.keys))
    }
    await test("the panel: blocks change places, the last one stays, unknown ones do no harm") {
        var panel = PanelLayout()
        equal(panel.scheme, .usual); expect(panel.showsAbsent && panel.showsBattery); panel.choose(.quick); equal(panel.shown, [.talk, .people, .everybody]); equal(panel.scheme, .quick); expect(!panel.showsAbsent)
        panel.move(from: 1, to: 0); equal(panel.shown, [.people, .talk, .everybody]); equal(panel.scheme, nil); panel.move(from: 0, to: 99); equal(panel.shown, [.people, .talk, .everybody])
        for block in [.everybody, .talk, .people] as [PanelBlock] { panel.set(block, false) }
        equal(panel.shown, [.people]); expect(!panel.canTurnOff(.people))
        equal(try JSONDecoder().decode(PanelLayout.self, from: JSONEncoder().encode(panel)), panel)
        let other = try JSONDecoder().decode(PanelLayout.self, from: Data(#"{"order":["programs","teleport","programs","talk"],"on":["teleport"],"people":"huge"}"#.utf8))
        equal(Array(other.order.prefix(2)), [.programs, .talk]); equal(other.order.count, PanelBlock.allCases.count); equal(other.on, PanelLayout().on); equal(other.people, .usual); expect(other.hasHeader)
        // Up to version 3.1 there was a block more.
        let old = try JSONDecoder().decode(PanelLayout.self, from: Data(#"{"order":["talk","people","everybody","scenes","sets","programs"],"on":["talk","people","everybody","scenes","sets","programs"],"showsAbsent":true}"#.utf8))
        equal(old.scheme, .full); expect(old.showsBattery, "new in 3.4")
        for scheme in PanelLayout.Scheme.allCases { panel.showsBattery = false; panel.choose(scheme); expect(!panel.showsBattery, "it is no part of a scheme") }
        equal(try JSONDecoder().decode(PanelLayout.self, from: JSONEncoder().encode(panel)), panel)
    }
    await test("a dragged row goes past its neighbours") {
        let rows: [CGFloat] = [50, 50, 80, 50]
        func place(_ start: Int, _ distance: CGFloat) -> [CGFloat] { let p = Reorder.place(heights: rows, start: start, distance: distance); return [CGFloat(p.index), p.offset] }
        equal(place(0, 0), [0, 0]); equal(place(0, 20), [0, 20])
        equal(place(0, 30), [1, -20], "past the middle of the next one"); equal(place(0, 1000)[0], 3); equal(place(3, -1000)[0], 0)
        equal(place(9, 5), [9, 0], "a row that is not there")
    }
}

private struct Choice: Equatable {
    let value: any Equatable

    static func == (one: Choice, other: Choice) -> Bool {
        func isSame<Value: Equatable>(_ value: Value) -> Bool { value == other.value as? Value }
        return isSame(one.value)
    }
}
