// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

private func device(_ change: (inout DeviceSettings) -> Void = { _ in }) -> DeviceSettings {
    var d = DeviceSettings(address: "a")
    d.source = .apps(["com.apple.Safari"])
    d.volume = 0.42
    change(&d)
    return d
}

func connectionMemoryTests() {
    let t = Date(timeIntervalSince1970: 1_000_000)

    check("a loss of a second: source, sound and volume come back, whatever a new connection begins with") {
        var m = ConnectionMemory()
        var d = device { $0.soundOn = false; $0.hasOwnVolume = true }
        m.lost("a", d, at: t)
        (d.soundOn, d.hasOwnVolume, d.volume) = (true, false, 0.9)
        let state = m.returned("a", at: t.addingTimeInterval(1))
        expect(state != nil)
        d.applyConnected(restoring: state)
        equal(d.source, .apps(["com.apple.Safari"]))
        equal(d.soundOn, false)
        equal(d.volume, 0.42)
        expect(d.hasOwnVolume)
    }
    check("up to 2 minutes is a short loss, longer is a new connection") {
        var m = ConnectionMemory()
        m.lost("a", device(), at: t)
        expect(m.returned("a", at: t.addingTimeInterval(120)) != nil, "120 s")
        m.lost("a", device(), at: t)
        expect(m.returned("a", at: t.addingTimeInterval(121)) == nil, "121 s")
        expect(m.returned("a", at: t.addingTimeInterval(122)) == nil, "used once")
        expect(m.returned("never seen", at: t) == nil)
    }
    check("a new connection: with sound, the same programs, and the volume of the last time") {
        var d = device { $0.soundOn = false }
        d.applyConnected(restoring: nil)
        equal(d.source, .apps(["com.apple.Safari"])); equal(d.soundOn, true); equal(d.volume, 0.42)
    }
    check("a volume the vanishing device reported is not kept") {
        var m = ConnectionMemory()
        m.turned("a", volume: 0.42, isOwn: false, at: t)
        m.turned("a", volume: 0.2, isOwn: true, at: t.addingTimeInterval(0.3))
        let state = m.lost("a", device { $0.volume = 0; $0.hasOwnVolume = true }, at: t.addingTimeInterval(0.8))
        equal(state.volume, 0.42); expect(!state.hasOwnVolume)
        equal(m.returned("a", at: t.addingTimeInterval(2)), state)
    }
    check("a volume set on the headphones well before the loss is kept") {
        var m = ConnectionMemory()
        m.turned("a", volume: 0.42, isOwn: false, at: t)
        equal(m.lost("a", device { $0.volume = 0.6 }, at: t.addingTimeInterval(5)).volume, 0.6)
    }
    check("changes made while the device was away win") {
        var m = ConnectionMemory()
        m.lost("a", device(), at: t)
        m.changedWhileAway("a", device { $0.source = .allMac; $0.volume = 0.1 })
        let s = m.returned("a", at: t.addingTimeInterval(30))
        equal(s?.source, .allMac)
        equal(s?.volume, 0.1)
        m.changedWhileAway("b", device())
        expect(m.returned("b", at: t) == nil, "a device that was not lost is not remembered")
    }
    check("losses one after another keep the first state") {
        var m = ConnectionMemory()
        var d = device()
        for i in 0..<4 {
            m.lost("a", d, at: t.addingTimeInterval(Double(i) * 10))
            d.applyConnected(restoring: m.returned("a", at: t.addingTimeInterval(Double(i) * 10 + 1)))
        }
        equal(State(d), State(device()))
    }
}

private typealias State = ConnectionMemory.State
