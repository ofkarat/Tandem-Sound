// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// AutoConnector with a fake clock, fake Bluetooth and no real waiting.
private final class Bench {
    let connector = AutoConnector()
    var devices: [String: AutoConnectPolicy.Device] = [:]
    var sightings: [Int: ProximitySighting] = [:]
    var time = Date(timeIntervalSince1970: 1_000_000)
    var attempts: [(String, ConnectReason)] = []
    var scans = 0
    var log: [String] = []
    private var timers: [(at: Date, run: () -> Void)] = []

    init() {
        connector.device = { [unowned self] in self.devices[$0] }
        connector.sighting = { [unowned self] in self.sightings[$0] }
        connector.scan = { [unowned self] _ in self.scans += 1 }
        connector.connect = { [unowned self] in self.attempts.append(($0, $1)) }
        connector.log = { [unowned self] in self.log.append($1) }
        connector.now = { [unowned self] in self.time }
        connector.after = { [unowned self] t, f in self.timers.append((self.time.addingTimeInterval(t), f)) }
    }

    func advance(_ seconds: TimeInterval) {
        let end = time.addingTimeInterval(seconds)
        while let i = timers.indices.filter({ timers[$0].at <= end }).min(by: { timers[$0].at < timers[$1].at }) {
            let t = timers.remove(at: i)
            time = max(time, t.at)
            t.run()
        }
        time = end
    }

    func broadcast(_ model: Int, rssi: Int = -50) {
        if AutoConnectPolicy.isNormalSignal(rssi) { sightings[model] = ProximitySighting(date: time, rssi: rssi) }
        connector.seen(model: model)
    }
}

private let pro3 = 0x2027, airPods2 = 0x200F

func autoConnectTests() {
    typealias P = AutoConnectPolicy
    let t = Date()

    check("AirPods: only with a fresh broadcast of the same model and a normal signal") {
        let d = P.Device(family: .apple(model: pro3), connectsItself: true)
        equal(P.decide(d, reason: .launch, sighting: nil, now: t), .waitForBroadcast)
        equal(P.decide(d, reason: .launch, sighting: .init(date: t.addingTimeInterval(-3), rssi: -50), now: t), .connect)
        equal(P.decide(d, reason: .launch, sighting: .init(date: t.addingTimeInterval(-11), rssi: -50), now: t), .waitForBroadcast, "too old")
        equal(P.decide(d, reason: .launch, sighting: .init(date: t, rssi: -85), now: t), .waitForBroadcast, "too far")
        equal(P.decide(d, reason: .launch, sighting: .init(date: t, rssi: 127), now: t), .waitForBroadcast, "no reading")
    }
    check("AirPods of an unknown model are never connected automatically") {
        let d = P.Device(family: .apple(model: nil), connectsItself: true)
        for r in [ConnectReason.launch, .reconnect, .wake] { equal(P.decide(d, reason: r, sighting: nil, now: t), .no) }
        equal(P.decide(d, reason: .manual, sighting: nil, now: t), .connect)
    }
    check("other devices: only when the user turned automatic connection on") {
        equal(P.decide(.init(family: .other), reason: .launch, sighting: nil, now: t), .no)
        equal(P.decide(.init(family: .other), reason: .wake, sighting: nil, now: t), .no)
        equal(P.decide(.init(family: .other, connectsItself: true), reason: .launch, sighting: nil, now: t), .connect)
        for reason in [ConnectReason.wake, .reconnect] { equal(P.decide(.init(family: .other, connectsItself: true), reason: reason, sighting: nil, now: t), .connect) }
    }
    check("connected and hidden devices are left alone") {
        equal(P.decide(.init(family: .other, connected: true, connectsItself: true), reason: .launch, sighting: nil, now: t), .no)
        equal(P.decide(.init(family: .other, hidden: true, connectsItself: true), reason: .launch, sighting: nil, now: t), .no)
    }
    check("launch with AirPods that are off: a scan, no attempt") {
        let b = Bench()
        b.devices["a"] = .init(family: .apple(model: airPods2), connectsItself: true)
        b.connector.launched(["a"])
        b.broadcast(pro3)                       // someone else's model
        b.broadcast(airPods2, rssi: -90)        // same model, far away
        b.advance(60)
        equal(b.scans, 1)
        equal(b.attempts.count, 0)
        b.broadcast(airPods2)                   // the window is over
        equal(b.attempts.count, 0)
    }
    check("launch with auto-connect off: nothing at all") {
        let b = Bench()
        b.devices["a"] = .init(family: .apple(model: airPods2))
        b.devices["o"] = .init(family: .other)
        b.connector.launched(["a", "o"])
        b.advance(60)
        equal(b.scans, 0)
        equal(b.attempts.count, 0)
        equal(b.log, [])
    }
    check("launch with AirPods that are on: connected once they broadcast") {
        let b = Bench()
        b.devices["a"] = .init(family: .apple(model: airPods2), connectsItself: true)
        b.connector.launched(["a"])
        b.advance(4)
        b.broadcast(airPods2)
        b.broadcast(airPods2)
        equal(b.attempts.map(\.0), ["a"])
        equal(b.attempts.first?.1, .launch)
    }
    check("lost AirPods: three windows, attempts only when they are back") {
        let b = Bench()
        b.devices["a"] = .init(family: .apple(model: pro3), connectsItself: true)
        b.connector.connectionLost("a")
        b.advance(120)
        equal(b.scans, 3)
        equal(b.attempts.count, 0)
        b.connector.connectionLost("a")          // a later loss starts over
        b.advance(5)
        b.broadcast(pro3)
        equal(b.attempts.map(\.1), [.reconnect])
        b.connector.attemptFailed("a", .reconnect)
        b.advance(7)                             // the broadcast is 6 s old: still counts
        equal(b.attempts.count, 2, "a failed attempt is followed by the next one")
        b.connector.attemptFailed("a", .reconnect)
        b.advance(9)                             // now it is too old: listen again
        equal(b.attempts.count, 2)
        equal(b.scans, 5)
        b.devices["a"]?.connected = true
        b.connector.connected("a")
        b.advance(120)
        equal(b.attempts.count, 2)
    }
    check("a lost device of another maker: one attempt") {
        let b = Bench()
        b.devices["o"] = .init(family: .other, connectsItself: true)
        b.connector.connectionLost("o")
        b.advance(5)
        b.connector.attemptFailed("o", .reconnect)
        b.advance(120)
        equal(b.attempts.count, 1)
    }
    check("a device disconnected by the user is not reconnected, also after sleep") {
        let b = Bench()
        b.devices["o"] = .init(family: .other, connectsItself: true)
        b.connector.userDisconnects("o")
        b.connector.connectionLost("o")
        b.connector.woke(["o"])
        b.advance(120)
        equal(b.attempts.count, 0)
    }
    check("sleep stops reconnecting; waking up restores what is nearby") {
        let b = Bench()
        b.devices["a"] = .init(family: .apple(model: pro3), connectsItself: true)
        b.connector.connectionLost("a")
        b.connector.sleeping = true
        b.connector.connectionLost("a")
        b.advance(60)
        equal(b.attempts.count, 0)
        equal(b.scans, 0)
        b.connector.sleeping = false
        b.connector.woke(["a"])
        b.broadcast(pro3)
        equal(b.attempts.map(\.1), [.wake])
    }
    check("maker and model: IOBluetooth, then system_profiler, then the name") {
        let apple = SystemProfilerBluetooth.Entry(name: "AirPods", productID: airPods2, vendorID: 0x4C, connected: false)
        let sony = SystemProfilerBluetooth.Entry(name: "WH-1000XM5", productID: 0x0DF0, vendorID: 0x054C, connected: false)
        equal(DeviceFamily.identify(apple: true, productID: pro3, entry: nil, names: []), .apple(model: pro3))
        equal(DeviceFamily.identify(apple: true, productID: nil, entry: apple, names: []), .apple(model: airPods2))
        equal(DeviceFamily.identify(apple: nil, productID: nil, entry: apple, names: []), .apple(model: airPods2))
        equal(DeviceFamily.identify(apple: nil, productID: nil, entry: sony, names: ["WH-1000XM5"]), .other)
        equal(DeviceFamily.identify(apple: false, productID: 0x2027, entry: nil, names: []), .other)
        equal(DeviceFamily.identify(apple: nil, productID: nil, entry: nil, names: ["AirPods Mary"]), .apple(model: nil))
        equal(DeviceFamily.identify(apple: nil, productID: nil, entry: nil, names: ["JBL Flip 5"]), .other)
        equal(DeviceFamily.identify(apple: true, productID: 0x7012, entry: nil, names: []), .apple(model: nil), "an Apple device that is not headphones")
    }
    check("the kind of new headphones: by the model, then by the name, then by what Bluetooth says about them") {
        for (model, icon) in [(pro3, DeviceIconKind.airpods), (0x200A, .overEar), (0x2017, .overEar), (0x2011, .inEar)] {
            equal(BluetoothAudioDevice(address: "a", name: "My favorites", isConnected: true, minorClass: 6, isApple: true, productID: model).kind, icon, String(model, radix: 16))
        }
        for (name, isApple, minor, icon) in [("AirPods Pro", true, 6, DeviceIconKind.airpods), ("AirPods Max", true, 6, .overEar), ("Anna's AirPods", false, 6, .airpods), ("Galaxy Buds3", false, 6, .inEar),
                                             ("WH-1000XM5", false, 6, .overEar), ("JBL Flip 6", false, 5, .speaker), ("JBL Flip 6", false, 0, .speaker)] as [(String, Bool, UInt32, DeviceIconKind)] {
            equal(BluetoothAudioDevice(address: "a", name: name, isConnected: true, minorClass: minor, isApple: isApple, productID: 0).kind, icon, name)
        }
    }
}
