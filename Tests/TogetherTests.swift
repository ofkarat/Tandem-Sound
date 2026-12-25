// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

@MainActor func togetherTests() {
    typealias Listener = Together.Listener
    check("the quick headphones wait for the slow ones, and only those who hear the same") {
        let two = [Listener(address: "a", source: .allMac, latency: 160), Listener(address: "b", source: .allMac, latency: 278)]
        equal(Together.waits(two), ["a": 118])
        equal(Together.waits([two[0]]), [:], "alone")
        equal(Together.waits([two[0], Listener(address: "b", source: .apps(["x"]), latency: 278)]), [:], "each their own")
        equal(Together.waits([Listener(address: "a", source: .nothing, latency: 1), Listener(address: "b", source: .nothing, latency: 300)]), [:], "nothing plays")
        let three = two + [Listener(address: "c", source: .allMac, latency: 190)]
        equal(Together.waits(three), ["a": 118, "c": 88])
        let after = three.map { $0.latency + (Together.waits(three)[$0.address] ?? 0) }
        equal(Set(after), [278], "then everybody hears the same moment")
        equal(Together.waits([Listener(address: "a", source: .allMac, latency: 5), Listener(address: "b", source: .allMac, latency: 5000)]), ["a": 400], "never longer than this")
    }
    check("a difference nobody hears does not touch the sound") {
        func waits(_ slow: Double, _ now: [String: Double]) -> [String: Double] { Together.waits([.init(address: "a", source: .allMac, latency: 160), .init(address: "b", source: .allMac, latency: slow)], now: now) }
        equal(waits(168, [:]), [:])
        equal(waits(270, ["a": 118]), ["a": 118], "the measurement trembles a little")
        equal(waits(300, ["a": 118]), ["a": 140])
        equal(waits(160, ["a": 118]), [:], "the slow pair became quick")
    }
    check("the sleep timer: everything as usual until the last minute, then slowly down to nothing, never up again") {
        let start = Date(timeIntervalSince1970: 1000), timer = SleepTimer(minutes: 5, from: start)
        func at(_ second: Double) -> Date { start.addingTimeInterval(second) }
        for (second, left) in [(0, 1), (239, 1), (240, 1), (270, 0.5), (300, 0), (9000, 0), (-500, 1)] as [(Double, Double)] { equal(timer.presence(at(second)), left, "\(second) s") }
        expect(!timer.isOver(at(299)) && timer.isOver(at(300)))
        var last = 1.0
        for half in 0...620 {
            let now = timer.presence(at(Double(half) / 2))
            expect(now <= last && last - now < 0.02, "\(half) half seconds: \(last) → \(now)")
            last = now
        }
        equal([0, 0.4, 240, 299.2, 300].map { Fmt.countdown(timer.left(at($0))) }, ["5:00", "5:00", "1:00", "0:01", "0:00"]); equal(Fmt.countdown(3600), "60:00")
        equal(SleepTimer.minutes, SleepTimer.minutes.sorted())
    }
    check("the sleep timer of one pair does not touch the other, and the sound comes back with its switch") {
        let model = AppModel.shared
        defer { model.everybodyIsHere(); model.setSettingsQuietly(AppSettings()) }
        var own = AppSettings()
        for address in ["a", "b"] { own.devices[address] = DeviceSettings(address: address) }
        model.setSettingsQuietly(own)
        model.setSleepTimer("a", 5)
        equal(model.presence("a"), 1); equal(model.sleepTimers.keys.sorted(), ["a"])
        model.setSleepTimer("a", nil); equal(model.sleepTimers, [:])
        // It has just done its work.
        model.sleepTimers["a"] = SleepTimer(end: Date().addingTimeInterval(-1)); model.update("a") { $0.soundOn = false }
        equal(model.presence("a"), 0); equal(model.presence("b"), 1); expect(model.sleepTimers["a"]?.isOver() == true, "the card says why it is silent")
        model.setSoundOn("a", true); equal(model.presence("a"), 1); equal(model.sleepTimers, [:])
        // Somebody wakes up and wants a little more.
        for minutes in [15, nil] {
            model.sleepTimers["a"] = SleepTimer(end: Date().addingTimeInterval(-1)); model.update("a") { $0.soundOn = false }
            model.setSleepTimer("a", minutes); equal(model.presence("a"), 1); equal(model.settings.devices["a"]?.soundOn, true); equal(model.sleepTimers.count, minutes == nil ? 0 : 1)
        }
        model.setSleepTimer("a", nil)
        // Whoever switches the sound off needs no timer.
        model.setSleepTimer("b", 30); model.setSoundOn("b", true); equal(model.sleepTimers.count, 1); model.setSoundOn("b", false); equal(model.sleepTimers, [:])
    }
    check("a scene lends the headphones its sound and gives them back as they were") {
        var settings = AppSettings()
        for address in ["a", "b"] { settings.devices[address] = DeviceSettings(address: address) }
        settings.devices["a"]?.eq = EQSetting(presetID: "rock"); settings.devices["b"]?.source = .apps(["music"]); settings.devices["b"]?.nightMode = true
        let before = settings
        settings.play(.movie, for: ["a", "b"])
        for address in ["a", "b"] { equal(settings.devices[address]?.source, .allMac); equal(settings.devices[address]?.eq.presetID, "vocalBooster") }
        settings.play(.own, for: ["a", "b"], shares: ["a": "tv"])
        equal(settings.devices["a"]?.source, .apps(["tv"])); equal(settings.devices["a"]?.eq.presetID, "rock", "from the first scene to the second"); equal(settings.devices["b"]?.source, .apps(["music"]), "nothing was left for them")
        settings.play(.night, for: ["a", "b"]); expect(settings.devices["a"]?.nightMode == true)
        settings.devices["a"]?.volume = 0.1
        settings.play(nil, for: ["a", "b"])
        equal(settings.devices["a"]?.volume, 0.1, "the volume is nobody's business"); settings.devices["a"]?.volume = before.devices["a"]!.volume; equal(settings, before)
    }
    check("what is chosen by hand during a scene stays, and the scene is over") {
        let model = AppModel.shared
        defer { model.setSettingsQuietly(AppSettings()) }
        for (change, isOver) in [({ $0.volume = 0.3 }, false), ({ $0.soundOn = false }, false), ({ $0.eq.presetID = "jazz" }, true), ({ $0.source = .nothing }, true), ({ $0.nightMode = true }, true)] as [((inout DeviceSettings) -> Void, Bool)] {
            var settings = AppSettings()
            for address in ["a", "b"] { settings.devices[address] = DeviceSettings(address: address) }
            settings.play(.movie, for: ["a", "b"])
            model.setSettingsQuietly(settings)
            model.update("a", change)
            equal(model.settings.together.scene, isOver ? nil : .movie); equal(model.settings.together.before.isEmpty, isOver); equal(model.settings.devices["b"]?.eq.presetID, "vocalBooster")
            var wanted = settings.devices["a"]!
            change(&wanted); equal(model.settings.devices["a"], wanted)
        }
    }
    check("to each their own: one program for each, in the order of the cards") {
        equal(Together.share(["tv", "music"], among: ["a", "b"]), ["a": "tv", "b": "music"])
        equal(Together.share(["tv"], among: ["a", "b"]), ["a": "tv"]); equal(Together.share(["1", "2", "3"], among: ["a", "b"]), ["a": "1", "b": "2"]); equal(Together.share([], among: ["a"]), [:])
    }
    check("what belongs to two is kept, and older settings get it") {
        var new = AppSettings()
        new.devices["aa-bb"] = DeviceSettings(address: "aa-bb")
        new.play(.own, for: ["aa-bb"], shares: ["aa-bb": "x"])
        new.together.inSync = false
        equal(try SettingsCoding.decode(SettingsCoding.encode(new)), new)
        let old = try SettingsCoding.decode(Data(#"{"version":3,"general":{"menuBarMode":false,"theme":"dark","language":"uk","cardStyle":"compact"}}"#.utf8))
        equal(old.together, TogetherSettings()); equal(old.general, GeneralSettings())
    }
}
