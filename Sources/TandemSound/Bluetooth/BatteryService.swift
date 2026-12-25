// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreBluetooth
import Foundation

/// Battery levels of the connected Bluetooth audio devices, merged from every source there is:
/// - IOBluetooth: bluetoothd's own values, in 1 % steps;
/// - IOKit accessory power sources: left, right, case, and whether each is charging;
/// - system_profiler: only for connected devices (it keeps old values for the rest);
/// - Bluetooth LE: the standard Battery Service 0x180F (GATT), and the proximity broadcasts of AirPods and
///   Beats (10 % steps, charging flags, and whether the case reports at all).
/// For every part the most recently changed value wins; a 10 % broadcast step does not replace a precise
/// value that agrees with it. Nothing is guessed: a part that no source reports stays empty, and the case is
/// shown only while a live source says it reports (lid open, earbud in the case).
final class BatteryService: NSObject {
    enum Source: CaseIterable { case ioBluetooth, ioKit, systemProfiler, gatt, broadcast }
    enum Part: CaseIterable { case left, right, caseLevel, single }

    /// A connected audio device the service looks after (set by BluetoothManager).
    struct Target: Equatable {
        let address: String
        let names: [String]
        /// Apple/Beats model (proximity broadcasts carry it), nil for other makers.
        let appleModel: Int?
    }

    private struct Level {
        var value: Int
        var charging: Bool?
        var coarse: Bool
        var changedAt: Date
        var seenAt: Date
    }

    var targets: [Target] = [] {
        didSet { if targets != oldValue { targetsChanged(from: oldValue) } }
    }
    /// The merged levels of every target (only parts some source reports).
    private(set) var merged: [String: BatteryInfo] = [:]
    /// Called on the main queue when a level arrives from an asynchronous source.
    var onChange: (() -> Void)?
    /// The last proximity broadcast with a normal signal, by AirPods/Beats model: which headphones are on and nearby.
    private(set) var sightings: [Int: ProximitySighting] = [:]
    /// Called (main queue) for every such broadcast.
    var onSighting: ((Int) -> Void)?

    private let profiler: SystemProfilerBluetooth
    private var levels: [String: [Part: [Source: Level]]] = [:]
    /// Last time a live source said the case of the device reports.
    private var caseSeenAt: [String: Date] = [:]
    private var timer: Timer?
    private var central: CBCentralManager?
    private var gatt: [UUID: (peripheral: CBPeripheral, address: String)] = [:]
    private var scanStop: DispatchWorkItem?
    private var scanUntil = Date.distantPast

    static let pollInterval: TimeInterval = 30
    private static let profilerInterval: TimeInterval = 55
    private static let scanWindow: TimeInterval = 10
    private static let caseTimeout: TimeInterval = 40
    /// How long a value stays valid after its source last reported it.
    private static func expiry(_ s: Source) -> TimeInterval {
        switch s {
        case .ioBluetooth: return 30        // read every 3 s
        case .ioKit, .gatt, .broadcast: return 95
        case .systemProfiler: return 130
        }
    }
    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    init(profiler: SystemProfilerBluetooth) {
        self.profiler = profiler
        super.init()
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in self?.poll() }
        // Bluetooth LE only when the app already has Bluetooth access (never prompts from here)
        if CBManager.authorization == .allowedAlways {
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        stopScan()
        for g in gatt.values { central?.cancelPeripheralConnection(g.peripheral) }
        gatt.removeAll()
    }

    // MARK: - Readings

    /// Records one value. `coarse`: 10 % steps (proximity broadcasts).
    func record(_ address: String, _ part: Part, _ value: Int?, charging: Bool? = nil, source: Source, coarse: Bool = false) {
        guard let value, (0...100).contains(value) else { return }
        let now = Date()
        var parts = levels[address, default: [:]]
        var bySource = parts[part, default: [:]]
        if var l = bySource[source], l.value == value, l.charging == charging || charging == nil {
            l.seenAt = now
            bySource[source] = l
        } else {
            bySource[source] = Level(value: value, charging: charging ?? bySource[source]?.charging, coarse: coarse, changedAt: now, seenAt: now)
        }
        parts[part] = bySource
        levels[address] = parts
        if part == .caseLevel, source == .ioBluetooth || source == .broadcast { caseSeenAt[address] = now }
    }

    /// IOBluetooth values, read with the device list.
    func recordIOBluetooth(_ address: String, _ b: BatteryInfo?) {
        guard let b else { return }
        record(address, .left, b.left, source: .ioBluetooth)
        record(address, .right, b.right, source: .ioBluetooth)
        record(address, .caseLevel, b.caseLevel, source: .ioBluetooth)
        record(address, .single, b.single, source: .ioBluetooth)
    }

    /// Recomputes `merged`; true when it changed.
    @discardableResult
    func recompute() -> Bool {
        let now = Date()
        var out: [String: BatteryInfo] = [:]
        for t in targets {
            guard let parts = levels[t.address] else { continue }
            var b = BatteryInfo()
            if let (v, c) = Self.pick(parts[.left], now) { b.left = v; b.leftCharging = c }
            if let (v, c) = Self.pick(parts[.right], now) { b.right = v; b.rightCharging = c }
            if let (v, c) = Self.pick(parts[.single], now) { b.single = v; b.singleCharging = c }
            if let seen = caseSeenAt[t.address], now.timeIntervalSince(seen) <= Self.caseTimeout,
               let (v, c) = Self.pick(parts[.caseLevel], now) {
                b.caseLevel = v
                b.caseCharging = c
            }
            if !b.isEmpty { out[t.address] = b }
        }
        guard out != merged else { return false }
        merged = out
        return true
    }

    private static func pick(_ candidates: [Source: Level]?, _ now: Date) -> (Int, Bool)? {
        guard let candidates else { return nil }
        let live = candidates.filter { now.timeIntervalSince($0.value.seenAt) <= expiry($0.key) }.map(\.value)
        guard let newest = live.max(by: { $0.changedAt < $1.changedAt }) else { return nil }
        var value = newest.value
        if newest.coarse, let precise = live.filter({ !$0.coarse && agrees($0.value, coarse: newest.value) })
            .max(by: { $0.changedAt < $1.changedAt }) {
            value = precise.value
        }
        let charging = live.filter { $0.charging != nil }.max(by: { $0.seenAt < $1.seenAt })?.charging ?? false
        return (value, charging)
    }

    /// A broadcast level n·10 % covers n·10…n·10+9 %.
    private static func agrees(_ precise: Int, coarse: Int) -> Bool { precise >= coarse - 1 && precise <= coarse + 10 }

    private func changed() {
        if recompute() { onChange?() }
    }

    private func targetsChanged(from old: [Target]) {
        let now = Set(targets.map(\.address))
        for gone in Set(old.map(\.address)).subtracting(now) {
            levels[gone] = nil
            caseSeenAt[gone] = nil
            for (id, g) in gatt where g.address == gone {
                central?.cancelPeripheralConnection(g.peripheral)
                gatt[id] = nil
            }
        }
        let added = now.subtracting(old.map(\.address))
        if !added.isEmpty {
            // on connect: right away, and again once the device has reported its levels
            DispatchQueue.main.async { [weak self] in self?.poll(force: true) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.poll(force: true) }
        }
    }

    // MARK: - Polling

    private var profilerPolledAt: Date?

    /// Asks every polled source (every 30 s, and when a device connects).
    func poll(force: Bool = false) {
        guard !targets.isEmpty else { return }
        readAccessoryPowerSources()
        // system_profiler is a separate program: only while a device has no precise level from bluetoothd
        let now = Date()
        let needed = targets.contains { t in
            !(levels[t.address] ?? [:]).values.contains { $0[.ioBluetooth].map { now.timeIntervalSince($0.seenAt) < Self.expiry(.ioBluetooth) } ?? false }
        }
        if force || needed && profilerPolledAt.map({ now.timeIntervalSince($0) >= Self.profilerInterval }) ?? true {
            profilerPolledAt = Date()
            profiler.refresh(maxAge: force ? 0 : 20) { [weak self] in self?.readProfiler() }
        }
        pollGATT()
        if targets.contains(where: { $0.appleModel != nil }) { scan(for: Self.scanWindow) }
        changed()
    }

    private func readProfiler() {
        for t in targets {
            guard let e = profiler.entries[t.address], e.connected else { continue }
            record(t.address, .left, e.battery["Left"], source: .systemProfiler)
            record(t.address, .right, e.battery["Right"], source: .systemProfiler)
            record(t.address, .caseLevel, e.battery["Case"], source: .systemProfiler)
            record(t.address, .single, e.battery["Main"], source: .systemProfiler)
        }
        changed()
    }
    private func readAccessoryPowerSources() {
        let all = BTPrivate.accessoryBatteries()
        guard !all.isEmpty else { return }
        for t in targets {
            // the accessory carries the device name (or, for Apple models, the model); its case is in the same group
            let uniqueModel = t.appleModel != nil && targets.filter { $0.appleModel == t.appleModel }.count == 1
            let named = all.filter { a in
                a.part != "Case" && (t.names.contains { $0.caseInsensitiveCompare(a.name) == .orderedSame }
                                     || uniqueModel && a.productID == t.appleModel)
            }
            guard !named.isEmpty else { continue }
            let groups = Set(named.compactMap(\.group))
            let parts = named + all.filter { $0.part == "Case" && $0.group.map(groups.contains) == true }
            for a in parts {
                switch a.part {
                case "Left": record(t.address, .left, a.level, charging: a.charging, source: .ioKit)
                case "Right": record(t.address, .right, a.level, charging: a.charging, source: .ioKit)
                case "Case": record(t.address, .caseLevel, a.level, charging: a.charging, source: .ioKit)
                default: record(t.address, .single, a.level, charging: a.charging, source: .ioKit)
                }
            }
        }
    }

    // MARK: - Bluetooth LE: Battery Service (GATT)

    private func pollGATT() {
        guard let central, central.state == .poweredOn else { return }
        for p in central.retrieveConnectedPeripherals(withServices: [Self.batteryService]) {
            if let g = gatt[p.identifier] {
                readLevel(g.peripheral)
                continue
            }
            guard let name = p.name, let t = targets.first(where: { t in t.names.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }) else { continue }
            gatt[p.identifier] = (p, t.address)
            p.delegate = self
            central.connect(p)
        }
    }

    private func readLevel(_ p: CBPeripheral) {
        guard p.state == .connected,
              let c = p.services?.first(where: { $0.uuid == Self.batteryService })?.characteristics?.first(where: { $0.uuid == Self.batteryLevel }) else { return }
        p.readValue(for: c)
    }

    // MARK: - Bluetooth LE: proximity broadcasts (AirPods, Beats)

    /// Listens for proximity broadcasts for at least `seconds` from now (also when Bluetooth is still starting).
    func scan(for seconds: TimeInterval) {
        scanUntil = max(scanUntil, Date().addingTimeInterval(seconds))
        guard let central, central.state == .poweredOn else { return }
        let left = scanUntil.timeIntervalSinceNow
        guard left > 0 else { return }
        if scanStop == nil {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
        scanStop?.cancel()
        let stop = DispatchWorkItem { [weak self] in self?.stopScan() }
        scanStop = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: stop)
    }

    private func stopScan() {
        scanStop?.cancel()
        scanStop = nil
        scanUntil = .distantPast
        if central?.isScanning == true { central?.stopScan() }
    }

    /// When a proximity broadcast was last taken for a device.
    private(set) var lastBroadcast: [String: Date] = [:]

    private func handleBroadcast(_ f: ProximityBattery, rssi: Int) {
        if AutoConnectPolicy.isNormalSignal(rssi) {
            sightings[f.model] = ProximitySighting(date: Date(), rssi: rssi)
            onSighting?(f.model)
        }
        guard rssi >= -75, rssi < 0 else { return }
        let same = targets.filter { $0.appleModel == f.model }
        guard same.count == 1, let t = same.first else { return }
        let now = Date()
        if let last = lastBroadcast[t.address], now.timeIntervalSince(last) < 1 { return }
        // Other people's earbuds of the same model can be near: their levels must match this device's.
        var checked = false
        for (part, v) in [(Part.left, f.left), (.right, f.right)] {
            guard let v, let precise = levels[t.address]?[part]?
                .filter({ $0.key != .broadcast && now.timeIntervalSince($0.value.seenAt) < 120 }).values
                .max(by: { $0.seenAt < $1.seenAt }) else { continue }
            guard Self.agrees(precise.value, coarse: v) else { return }
            checked = true
        }
        if !checked && rssi < -60 { return }
        lastBroadcast[t.address] = now
        if ProximityBattery.singleBattery.contains(f.model) {
            record(t.address, .single, f.left ?? f.right, charging: f.leftCharging || f.rightCharging, source: .broadcast, coarse: true)
        } else {
            record(t.address, .left, f.left, charging: f.leftCharging, source: .broadcast, coarse: true)
            record(t.address, .right, f.right, charging: f.rightCharging, source: .broadcast, coarse: true)
        }
        record(t.address, .caseLevel, f.caseLevel, charging: f.caseCharging, source: .broadcast, coarse: true)
        changed()
    }
}

extension BatteryService: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            scan(for: 0)   // a scan asked for before Bluetooth was ready
            poll()
        } else {
            scanStop?.cancel()
            scanStop = nil
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              let f = ProximityBattery(data) else { return }
        handleBroadcast(f, rssi: rssi.intValue)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([Self.batteryService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        gatt[p.identifier] = nil
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        gatt[p.identifier] = nil
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == Self.batteryService }) else { return }
        p.discoverCharacteristics([Self.batteryLevel], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let c = s.characteristics?.first(where: { $0.uuid == Self.batteryLevel }) else { return }
        p.readValue(for: c)
        if c.properties.contains(.notify) { p.setNotifyValue(true, for: c) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard error == nil, c.uuid == Self.batteryLevel, let v = c.value?.first, let g = gatt[p.identifier] else { return }
        record(g.address, .single, Int(v), source: .gatt)
        changed()
    }
}

/// Battery part of Apple's proximity-pairing broadcast (manufacturer data 0x004C, type 0x07), sent by
/// AirPods and Beats: levels in 10 % steps (15 = unknown), charging flags. Which earbud sends decides
/// which half-byte is the left one.
struct ProximityBattery: Equatable {
    let model: Int
    let left: Int?
    let right: Int?
    let caseLevel: Int?
    let leftCharging: Bool
    let rightCharging: Bool
    let caseCharging: Bool

    /// Models with one battery (headphones, neckbands).
    static let singleBattery: Set<Int> = [0x200A, 0x201F, 0x202D, 0x2003, 0x2005, 0x2006, 0x2009, 0x200C, 0x200D, 0x2010, 0x2017, 0x201A, 0x2025, 0x2038]

    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= 11, b[0] == 0x4C, b[1] == 0x00, b[2] == 0x07, b[3] >= 9, b[4] == 0x01 else { return nil }
        model = Int(b[5]) | Int(b[6]) << 8
        guard (0x2000...0x20FF).contains(model) else { return nil }
        let fromLeft = b[7] & 0x20 != 0
        let this = b[8] & 0x0F, other = b[8] >> 4
        func level(_ n: UInt8) -> Int? { n <= 10 ? Int(n) * 10 : nil }
        left = level(fromLeft ? this : other)
        right = level(fromLeft ? other : this)
        caseLevel = level(b[9] & 0x0F)
        let thisCharging = b[9] & 0x10 != 0, otherCharging = b[9] & 0x20 != 0
        leftCharging = fromLeft ? thisCharging : otherCharging
        rightCharging = fromLeft ? otherCharging : thisCharging
        caseCharging = b[9] & 0x40 != 0
    }
}
