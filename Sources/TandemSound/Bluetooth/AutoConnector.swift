// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Why a connection is attempted.
enum ConnectReason: String {
    case manual, launch, reconnect, wake

    /// For the log.
    var text: String {
        switch self {
        case .manual: return J("manually")
        case .launch: return J("at launch")
        case .reconnect: return J("after a lost connection")
        case .wake: return J("after sleep")
        }
    }
}

/// The last proximity broadcast (Bluetooth LE) of an AirPods or Beats model.
struct ProximitySighting: Equatable {
    var date: Date
    var rssi: Int
}

/// Which kind of headphones a paired device is, as far as automatic connections care.
enum DeviceFamily: Equatable {
    /// AirPods and Beats: they broadcast their model while they are on. nil: the model is not known.
    case apple(model: Int?)
    case other
}

/// When Tandem Sound may connect a device on its own. Connecting to headphones that are off makes macOS
/// page them for many seconds (which also disturbs the headphones that are playing), so an automatic
/// attempt is made only for a device that is really there:
/// - AirPods and Beats: a broadcast of the same model within the last 10 s with a normal signal;
/// - other devices: one quiet attempt.
enum AutoConnectPolicy {
    static let freshness: TimeInterval = 10
    static let minimumRSSI = -70
    /// An attempt that has not succeeded by then is stopped.
    static let attemptTimeout: TimeInterval = 12

    struct Device: Equatable {
        var family: DeviceFamily
        var connected = false
        var hidden = false
        /// The user wants them to be called.
        var connectsItself = false
    }

    enum Decision: Equatable {
        case connect
        /// AirPods or Beats: listen for their broadcast first.
        case waitForBroadcast
        case no
    }

    static func isNear(_ s: ProximitySighting?, now: Date) -> Bool {
        guard let s else { return false }
        let age = now.timeIntervalSince(s.date)
        return age >= -1 && age <= freshness && isNormalSignal(s.rssi)
    }

    /// CoreBluetooth reports 127 when there is no reading.
    static func isNormalSignal(_ rssi: Int) -> Bool { rssi < 0 && rssi >= minimumRSSI }

    static func decide(_ d: Device, reason: ConnectReason, sighting: ProximitySighting?, now: Date) -> Decision {
        guard !d.connected else { return .no }
        if reason == .manual { return .connect }
        // After sleep everybody who was here before comes back, as long as nobody has to be called in vain.
        guard !d.hidden, d.connectsItself || reason == .wake else { return .no }
        switch d.family {
        case .apple(let model):
            guard model != nil else { return .no }
            return isNear(sighting, now: now) ? .connect : .waitForBroadcast
        case .other:
            return d.connectsItself ? .connect : .no
        }
    }

    /// Attempts after a lost connection: other makers' devices get a single one.
    static func attempts(_ d: Device) -> Int {
        if case .other = d.family { return 1 }
        return 3
    }
}

/// Runs the automatic connections: at launch, after a lost connection, after sleep.
/// Everything it touches is injected, so the tests drive it with a fake clock and no Bluetooth.
final class AutoConnector {
    var device: (String) -> AutoConnectPolicy.Device? = { _ in nil }
    var sighting: (Int) -> ProximitySighting? = { _ in nil }
    /// Listen for proximity broadcasts for so many seconds.
    var scan: (TimeInterval) -> Void = { _ in }
    /// Starts an attempt; its outcome comes back through `attemptEnded`.
    var connect: (String, ConnectReason) -> Void = { _, _ in }
    var log: (EventLog.Category, String) -> Void = { _, _ in }
    var name: (String) -> String = { $0 }
    var now: () -> Date = Date.init
    var after: (TimeInterval, @escaping () -> Void) -> Void = { t, f in DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }

    /// While the Mac sleeps, lost connections are not answered (waking up handles them).
    var sleeping = false {
        didSet { if sleeping { waiting.removeAll(); reconnects.removeAll() } }
    }

    private struct Waiting { let reason: ConnectReason; let token: Int }
    private struct Reconnect { var attempt: Int; let token: Int }

    private var userDisconnected: Set<String> = []
    private var waiting: [String: Waiting] = [:]
    private var reconnects: [String: Reconnect] = [:]
    private var lastToken = 0

    private func nextToken() -> Int { lastToken += 1; return lastToken }

    // MARK: Events

    func launched(_ addresses: [String]) { addresses.forEach { start($0, .launch) } }

    func woke(_ addresses: [String]) {
        addresses.filter { !userDisconnected.contains($0) }.forEach { start($0, .wake) }
    }

    /// The user pressed the switch: automatic connections of this device stop.
    func userConnects(_ address: String) {
        userDisconnected.remove(address)
        cancel(address)
    }

    func userDisconnects(_ address: String) {
        userDisconnected.insert(address)
        cancel(address)
    }

    func connected(_ address: String) {
        userDisconnected.remove(address)
        cancel(address)
    }

    func connectionLost(_ address: String) {
        guard !sleeping, !userDisconnected.contains(address), let d = device(address), d.connectsItself, !d.hidden else { return }
        guard reconnects[address] == nil else { return }
        reconnects[address] = Reconnect(attempt: 0, token: nextToken())
        scheduleReconnect(address)
    }

    /// Outcome of an attempt started through `connect` (`connected` handles success).
    func attemptFailed(_ address: String, _ reason: ConnectReason) {
        if reason == .reconnect { scheduleReconnect(address) }
    }

    /// A proximity broadcast arrived.
    func seen(model: Int) {
        for (address, w) in waiting {
            guard let d = device(address), d.family == .apple(model: model) else { continue }
            let decision = AutoConnectPolicy.decide(d, reason: w.reason, sighting: sighting(model), now: now())
            if decision == .waitForBroadcast { continue }
            waiting[address] = nil
            if decision == .connect { connect(address, w.reason) }
        }
    }

    // MARK: Steps

    private func cancel(_ address: String) {
        waiting[address] = nil
        reconnects[address] = nil
    }

    private func start(_ address: String, _ reason: ConnectReason) {
        guard waiting[address] == nil, let d = device(address) else { return }
        var seen: ProximitySighting?
        if case .apple(let m?) = d.family { seen = sighting(m) }
        switch AutoConnectPolicy.decide(d, reason: reason, sighting: seen, now: now()) {
        case .no:
            if reason == .reconnect { reconnects[address] = nil }
        case .connect:
            connect(address, reason)
        case .waitForBroadcast:
            let w = Waiting(reason: reason, token: nextToken())
            waiting[address] = w
            scan(AutoConnectPolicy.freshness)
            after(AutoConnectPolicy.freshness) { [weak self] in
                guard let self, self.waiting[address]?.token == w.token else { return }
                self.waiting[address] = nil
                if reason == .reconnect {
                    self.scheduleReconnect(address)
                } else {
                    self.log(.info, J("%@ is not nearby: not connecting (%@)", self.name(address), reason.text))
                }
            }
        }
    }

    private func scheduleReconnect(_ address: String) {
        guard var r = reconnects[address], let d = device(address), !d.connected else { reconnects[address] = nil; return }
        r.attempt += 1
        guard r.attempt <= AutoConnectPolicy.attempts(d) else {
            reconnects[address] = nil
            log(.info, J("Gave up reconnecting %@", name(address)))
            return
        }
        reconnects[address] = r
        after(TimeInterval(2 + r.attempt * 2)) { [weak self] in
            guard let self, self.reconnects[address]?.token == r.token, !self.sleeping else { return }
            guard self.device(address)?.connected == false else { self.reconnects[address] = nil; return }
            self.start(address, .reconnect)
        }
    }
}
