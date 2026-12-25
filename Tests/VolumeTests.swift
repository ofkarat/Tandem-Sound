// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// An output nobody hears: its volume, its clock and its calendar belong to the test.
private final class FakeOutput {
    let clock = FakeClock()
    var level: Loudness
    /// It misses what it is told.
    var isDeaf = false
    /// How many steps its own volume has.
    var steps: Double?
    private(set) var writes: [Loudness] = []
    private(set) var turns: [[Double]] = []
    private(set) var knob: Knob!
    private var later: [(at: Date, run: () -> Void)] = []

    init(_ volume: Double, isMuted: Bool = false, settled: TimeInterval = 0, isBluetooth: Bool = false) {
        level = Loudness(volume: volume, isMuted: isMuted)
        knob = Knob(step: 0.01, echo: 1.5, settled: clock.now + settled, isBluetooth: isBluetooth, read: { [unowned self] in level }, write: { [unowned self] new in
            writes.append(new)
            guard !isDeaf else { return }
            level = new
            if let steps { level.volume = (new.volume * steps).rounded(.down) / steps }
        })
        knob.clock = { [unowned self] in clock.now }
        knob.after = { [unowned self] in later.append((clock.now + $0, $1)) }
        knob.onTurn = { [unowned self] in turns.append([$0.volume, $1.volume]) }
    }

    /// Somebody turns it, or it says so.
    func says(_ volume: Double, isMuted: Bool = false) {
        level = Loudness(volume: volume, isMuted: isMuted)
        knob.changed()
    }

    func run(_ seconds: TimeInterval) {
        let end = clock.now + seconds
        while let next = later.indices.min(by: { later[$0].at < later[$1].at }), later[next].at <= end {
            let task = later.remove(at: next)
            clock.now = max(clock.now, task.at)
            task.run()
        }
        clock.now = end
    }

    var output: MacVolume.Output { .init(uid: "\(ObjectIdentifier(self))", key: "\(ObjectIdentifier(self))", knob: knob) }
}

private func several(_ volumes: [String: Double], everybody: Double = 0.5, own: Set<String> = []) -> AppSettings {
    var s = AppSettings()
    s.masterVolume = everybody
    for (address, volume) in volumes {
        s.devices[address] = DeviceSettings(address: address)
        s.devices[address]?.volume = volume
        s.devices[address]?.hasOwnVolume = own.contains(address)
    }
    return s
}

func volumeTests() {
    check("a hand on the volume is told once, and what was set here is no hand") {
        let speakers = FakeOutput(0.5)
        speakers.knob.begin(); equal(speakers.knob.now?.volume, 0.5); equal(speakers.writes, [], "to look at it changes nothing")
        speakers.knob.turn(.init(volume: 0.7)); speakers.knob.changed(); equal(speakers.writes, [.init(volume: 0.7)])
        speakers.knob.turn(.init(volume: 0.7)); equal(speakers.writes.count, 1, "it is there already")
        speakers.run(2); equal(speakers.turns, [])
        speakers.says(0.9); speakers.knob.changed(); equal(speakers.turns, [[0.9, 0.7]])
        speakers.says(0.905); equal(speakers.turns.count, 1, "that is rounding"); speakers.says(0.9, isMuted: true); equal(speakers.turns.count, 2, "silence counts as well")
        // Keys that are held down: every step counts, and nothing is written back.
        for step in 1...10 { speakers.says(0.9 - Double(step) / 16); speakers.run(0.03) }
        equal(speakers.turns.count, 12); equal(speakers.writes.count, 1)
    }
    check("headphones answer late, and sometimes with the volume before: that is no hand either") {
        let pods = FakeOutput(0.5, isBluetooth: true)
        pods.knob.changed(); equal(pods.turns, [], "before the first volume from here nobody listens to them")
        pods.knob.turn(.init(volume: 0.7)); pods.run(0.4); pods.says(0.5); pods.run(0.4); pods.says(0.7); pods.run(5)
        equal(pods.turns, []); equal(pods.writes.count, 1)
        pods.says(0.3); equal(pods.turns, [[0.3, 0.7]])
    }
    check("headphones that miss a change are told once more; then their word counts") {
        for isDeaf in [false, true] {
            let pods = FakeOutput(0.5, isBluetooth: true)
            pods.isDeaf = true
            pods.knob.turn(.init(volume: 0.7)); pods.run(0.2); pods.knob.changed(); equal(pods.writes.count, 1)
            pods.isDeaf = isDeaf
            pods.run(1.4); equal(pods.writes.count, 2); pods.run(5)
            equal(pods.turns, isDeaf ? [[0.5, 0.7]] : []); equal(pods.writes.count, 2)
        }
    }
    check("headphones with a few steps only: what they make of a volume is no hand, and a real one is still noticed") {
        for steps in [10, 15, 16, 30, 127] as [Double] {
            let pods = FakeOutput(0.5, settled: 2, isBluetooth: true)
            pods.steps = steps
            for percent in stride(from: 100, through: 0, by: -1) {
                // Some answer at once, some only after three seconds.
                pods.knob.turn(.init(volume: Double(percent) / 100)); pods.run(percent % 2 == 0 ? 0.3 : 3); pods.knob.changed(); pods.run(5)
            }
            equal(pods.turns, [], "\(steps) steps")
            let asked = pods.writes.count
            pods.knob.turn(.init(volume: 0)); equal(pods.writes.count, asked, "it is as good as there")
            pods.says(1 / steps); equal(pods.turns, steps > 100 ? [] : [[1 / steps, 0]]); pods.says(0.5); equal(pods.turns.last?.first, 0.5)
        }
    }
    check("the first moments of a connection: they begin with a volume of theirs and get the right one again") {
        let pods = FakeOutput(1, settled: 2, isBluetooth: true)
        pods.knob.turn(.init(volume: 0.4)); equal(pods.level.volume, 0.4, "the first one is set in any case")
        for _ in 0..<3 { pods.run(0.3); pods.says(0.9); equal(pods.level.volume, 0.4) }
        pods.run(5); equal(pods.turns, []); pods.says(0.5); equal(pods.turns, [[0.5, 0.4]])
    }

    check("the volume of the Mac is lent to those who listen, and afterwards the Mac is as loud as before") {
        let speakers = FakeOutput(0.3), mac = MacVolume()
        var notes: [(own: Double?, then: Double)] = []
        mac.onLend = { notes.append(($1?.volume, speakers.level.volume)) }
        mac.move(to: speakers.output); equal(mac.now?.volume, 0.3); expect(!mac.isLent); mac.giveBack(); equal(speakers.writes, [])
        mac.lend(.init(volume: 0.6)); equal(speakers.level.volume, 0.6); equal(mac.own?.volume, 0.3); expect(mac.isLent)
        mac.lend(.init(volume: 0.7)); equal(speakers.level.volume, 0.7); equal(mac.own?.volume, 0.3, "it is lent only once")
        mac.turn(.init(volume: 1.4)); equal(speakers.level.volume, 1, "the Mac ends here")
        mac.giveBack(); equal(speakers.level, .init(volume: 0.3)); expect(!mac.isLent)
        equal(notes.map(\.own), [0.3, nil]); equal(notes[0].then, 0.3, "written down before anything is changed"); equal(notes[1].then, 0.3, "crossed out after everything is back")
    }
    check("whoever has silenced the Mac finds it silent") {
        for (before, during) in [(true, false), (false, true), (true, true), (false, false)] {
            let speakers = FakeOutput(0.3, isMuted: before), mac = MacVolume()
            mac.move(to: speakers.output); mac.lend(.init(volume: 0.6)); expect(!speakers.level.isMuted, "the keys turn what is heard")
            mac.turn(.init(volume: 0.6, isMuted: during)); mac.giveBack()
            equal(speakers.level, .init(volume: 0.3, isMuted: before || during))
        }
    }
    check("another output in the middle of a movie: the first one is as before, and the keys go on with the next") {
        let speakers = FakeOutput(0.3), screen = FakeOutput(0.9), mac = MacVolume()
        mac.move(to: speakers.output); mac.lend(.init(volume: 0.6)); mac.move(to: screen.output)
        equal(speakers.level.volume, 0.3); equal(screen.level.volume, 0.6); equal(mac.own?.volume, 0.9)
        mac.giveBack(); equal(screen.level.volume, 0.9)
        mac.move(to: nil); mac.lend(.init(volume: 0.5)); mac.turn(.init(volume: 0.2)); mac.giveBack(); expect(mac.now == nil && !mac.isLent, "an output without a volume")
    }
    check("AirPods vanish for a second: how loud the Mac itself was is not forgotten") {
        for (pause, hand, own) in [(3, nil, 0.3), (3, 0.5, 0.5), (300, nil, 0.3), (3, 0, 0)] as [(TimeInterval, Double?, Double)] {
            let speakers = FakeOutput(0.3), mac = MacVolume()
            mac.clock = { speakers.clock.now }
            mac.move(to: speakers.output); mac.lend(.init(volume: 0.6)); mac.turn(.init(volume: 0.6, isMuted: hand == 0)); mac.giveBack()
            speakers.run(pause)
            if let hand, hand > 0 { speakers.says(hand) }
            mac.lend(.init(volume: 0.6)); equal(mac.own, .init(volume: own == 0 ? 0.3 : own), "\(pause) s, \(hand ?? -1)")
        }
    }

    check("alone it is the volume of the Mac, and among several the same for all, or one of their own") {
        let s = several(["a": 0.9, "b": 0.2, "c": 0.1], everybody: 0.6, own: ["a"])
        equal(s.volume("a", among: ["a"]), 0.6); expect(!s.hasOwnVolume("a", among: ["a"]))
        equal(["a", "b", "c"].map { s.volume($0, among: ["a", "b", "c"]) }, [0.9, 0.6, 0.6])
    }
    check("the switch itself is not heard; whoever goes back to the others hears it like the others") {
        let here = ["a", "b"]
        var s = several(["a": 0.9, "b": 0.2], everybody: 0.6)
        s.setOwnVolume(true, of: "a", among: here); equal(here.map { s.volume($0, among: here) }, [0.6, 0.6])
        s.devices["a"]?.volume = 0.8; equal(here.map { s.volume($0, among: here) }, [0.8, 0.6])
        s.masterVolume = 0.3; equal(here.map { s.volume($0, among: here) }, [0.8, 0.3], "the keys leave them alone")
        var alone = s
        alone.setOwnVolume(true, of: "b", among: here); alone.setOwnVolume(false, of: "a", among: here); equal(here.map { alone.volume($0, among: here) }, [0.8, 0.3], "nobody is there to go back to")
        s.setOwnVolume(false, of: "a", among: here); equal(here.map { s.volume($0, among: here) }, [0.3, 0.3])
    }
    check("the first one brings their volume along, of several the quietest counts; whoever comes later joins in") {
        var s = several(["a": 0.7, "b": 0.2], everybody: 0.5)
        s.masterMuted = true
        s.listenersChanged(from: [], to: ["a"]); equal(s.volume("a", among: ["a"]), 0.7); expect(!s.masterMuted, "a new evening is not silent")
        s.masterMuted = true; s.masterVolume = 0.4
        s.listenersChanged(from: ["a"], to: ["a", "b"]); equal(["a", "b"].map { s.volume($0, among: ["a", "b"]) }, [0.4, 0.4]); expect(s.masterMuted, "silence is for all")
        s.listenersChanged(from: ["a", "b"], to: []); equal(["a", "b"].map { s.devices[$0]!.volume }, [0.4, 0.4], "as loud as they have heard it")
        s.devices["b"]?.volume = 0.3; s.listenersChanged(from: [], to: ["a", "b"]); equal(s.masterVolume, 0.3)
    }
    check("a volume chosen for the beginning is for those it was chosen for") {
        var s = several(["a": 0.7, "b": 0.2], everybody: 0.6)
        s.devices["b"]?.startVolume = 0.9
        var alone = s
        alone.listenersChanged(from: [], to: ["b"]); equal(alone.volume("b", among: ["b"]), 0.9); expect(alone.devices["b"]?.hasOwnVolume == false)
        s.listenersChanged(from: ["a"], to: ["a", "b"]); equal(["a", "b"].map { s.volume($0, among: ["a", "b"]) }, [0.6, 0.9])
        // After a short loss nothing begins anew.
        s.devices["b"]?.volume = 0.1; s.listenersChanged(from: ["a", "b"], to: ["a"]); s.listenersChanged(from: ["a"], to: ["a", "b"], back: ["b"]); equal(["a", "b"].map { s.volume($0, among: ["a", "b"]) }, [0.6, 0.1])
    }
    check("the app opens in the middle of a song: it is as loud as before, and silence stays silence") {
        var s = several(["a": 0.9, "b": 0.8], everybody: 0.6)
        s.devices["a"]?.startVolume = 0.3
        s.masterMuted = true
        for (isMuted, unrouted, isSilent) in [(false, .builtInSpeakers, false), (true, .builtInSpeakers, true), (true, .silence, true), (true, .dontTouch, false)] as [(Bool, UnroutedMode, Bool)] {
            var now = s
            now.system.unrouted = unrouted
            now.listened("a", .init(volume: 0.45, isMuted: isMuted), among: ["a"]); equal(now.volume("a", among: ["a"]), 0.45); equal(now.masterMuted, isSilent)
        }
        s.listened("a", .init(volume: 0.45), among: ["a", "b"]); equal(["a", "b"].map { s.volume($0, among: ["a", "b"]) }, [0.45, 0.45], "for the other one it is not louder either")
    }
    check("the app quits: one pair goes on, and nobody is woken up") {
        var s = several(["a": 0.5, "b": 0.5, "c": 0.5])
        s.devices["a"]?.source = .apps(["x"])
        func heir(_ heard: String...) -> [String] { s.heir(among: heard).map { [$0.address, $0.isSilent ? "silent" : "aloud"] } ?? [] }
        equal(heir(), [], "nobody hears anything"); equal(heir("a"), ["a", "aloud"]); equal(heir("a", "b", "c"), ["b", "aloud"], "whoever hears everything goes first")
        s.devices["b"]?.soundOn = false; equal(heir("a", "b", "c"), ["c", "aloud"]); equal(heir("a", "b"), ["a", "aloud"]); equal(heir("b"), ["b", "silent"], "the movie has put them to sleep")
        s.masterMuted = true; equal(heir("a", "b", "c"), ["c", "silent"])
    }
    check("the limit of a pair is its own; the others may be louder") {
        var s = several(["a": 0.5, "b": 0.5], everybody: 0.9)
        s.devices["a"]?.maxVolume = 0.6
        equal(["a", "b"].map { s.volume($0, among: ["a", "b"]) }, [0.6, 0.9]); equal(s.ceiling(among: ["a", "b"]), 1); equal(s.ceiling(among: ["a"]), 0.6)
        s.sound.boost = .p150; equal(s.ceiling(among: ["a", "b"]), 1.5); equal(s.ceiling(among: ["a"]), 0.6); equal(s.ceiling(among: []), 1.5)
    }
    check("the slider brings the sound back, as that of the Mac does; a shortcut that turns it down does not") {
        let model = AppModel.shared
        defer { model.setSettingsQuietly(AppSettings()) }
        var silent = AppSettings()
        silent.masterMuted = true
        for (turn, volume, isMuted) in [({ $0.setEverybodysVolume(0.3) }, 0.3, false), ({ $0.setEverybodysVolume(0) }, 0, true), ({ $0.nudgeEverybody(0.05) }, 0.55, false), ({ $0.nudgeEverybody(-0.05) }, 0.45, true)] as [((AppModel) -> Void, Double, Bool)] {
            model.setSettingsQuietly(silent)
            turn(model)
            expect(abs(model.everybody.volume - volume) < 1e-9 && model.everybody.isMuted == isMuted, "\(volume): \(model.everybody)")
        }
    }
    check("the list of the apps: whoever begins to play comes last, a pause or a ring moves nothing, whoever quits is gone") {
        let clock = FakeClock(), open: Set = ["music", "mail", "movie"]
        var list = HeardPrograms()
        @discardableResult func look(_ playing: String..., open here: Set<String>? = nil) -> TimeInterval? { list.update(playing: playing, open: here ?? open, now: clock.now)?.timeIntervalSince(clock.now) }
        equal(look(), nil); equal(list.keys, []); equal(look("music"), nil); equal(list.keys, ["music"])
        // A message rings in the middle of a song, and then the song pauses.
        clock.run(60); look("mail", "music"); equal(list.keys, ["music", "mail"]); clock.run(1); equal(look("music"), 300)
        clock.run(30); equal(look(), 270); equal(list.keys, ["music", "mail"]); clock.run(200); equal(look("music"), 70, "it goes on where it was"); equal(list.keys, ["music", "mail"])
        clock.run(70); equal(look("music"), nil); equal(list.keys, ["music"], "the message is long forgotten")
        look("movie", "music"); equal(list.keys, ["music", "movie"]); look("movie", open: ["movie", "mail"]); equal(list.keys, ["movie"])
        clock.run(3600); equal(look(), 300, "an hour of playing is no hour of silence"); clock.run(299); look(); equal(list.keys, ["movie"]); clock.run(1); look(); equal(list.keys, [])
    }
    check("whatever others do, nobody hears a difference in their own ears") {
        let all = ["a", "b", "c", "d"]
        var random = SystemRandomNumberGenerator(), here: [String] = [], s = several(["a": 0.1, "b": 0.4, "c": 0.7, "d": 1])
        s.devices["c"]?.startVolume = 0.35; s.devices["d"]?.maxVolume = 0.5
        func heard() -> [String: Double] { Dictionary(uniqueKeysWithValues: here.map { ($0, s.volume($0, among: here)) }) }
        for step in 0..<20_000 {
            let who = all.randomElement(using: &random)!, before = heard()
            var isSpared: (String) -> Bool = { _ in true }
            switch Int.random(in: 0..<4, using: &random) {
            case 0:
                let old = here
                if let place = here.firstIndex(of: who) { here.remove(at: place) } else { here = all.filter { here.contains($0) || $0 == who } }
                s.listenersChanged(from: old, to: here, back: Bool.random(using: &random) ? [who] : [])
            case 1: s.setOwnVolume(true, of: who, among: here)
            case 2: s.setOwnVolume(false, of: who, among: here); isSpared = { $0 != who }
            default:
                let level = Double.random(in: 0...1, using: &random)
                if s.hasOwnVolume(who, among: here) { s.devices[who]?.volume = level; isSpared = { $0 != who } } else { s.masterVolume = level; let now = s, there = here; isSpared = { now.hasOwnVolume($0, among: there) } }
            }
            let after = heard()
            for (address, level) in before where isSpared(address) { if let now = after[address] { expect(abs(now - level) < 1e-9, "step \(step), \(address): \(level) → \(now)") } }
            for (address, level) in after { expect(level >= 0 && level <= s.limit(address)) }
        }
    }
}
