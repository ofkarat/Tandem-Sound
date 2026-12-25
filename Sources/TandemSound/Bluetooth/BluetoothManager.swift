// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreBluetooth
import Foundation
import IOBluetooth

/// A paired Bluetooth audio device.
struct BluetoothAudioDevice: Identifiable, Equatable {
    var id: String { address }
    let address: String          // aa-bb-cc-dd-ee-ff
    var name: String
    var isConnected: Bool
    var minorClass: UInt32
    var isApple: Bool
    var productID: Int
    /// AirPods or Beats with their model, or another maker's device (decides how it may be connected on its own).
    var family: DeviceFamily = .other
    var battery: BatteryInfo?

    /// Apple's number of the model.
    var model: Int? { if case .apple(let model) = family { return model } else { return nil } }

    /// By the model where it is known: the owner may have called them anything.
    var kind: DeviceIconKind {
        let n = (DeviceNames.modelName(productID: isApple ? productID : nil) ?? name).lowercased()
        if n.contains("airpods max") { return .overEar }
        if n.contains("airpods") || isApple && productID != 0 && n.contains("pods") { return .airpods }
        if n.contains("buds") || n.contains("pods") { return .inEar }
        switch minorClass {
        case 0x05, 0x0A: return .speaker          // loudspeaker, portable audio
        case 0x06, 0x01, 0x02: return .overEar    // headphones, wearable headset, hands-free
        default:
            if n.contains("speaker") || n.contains("boom") || n.contains("flip") || n.contains("charge") || n.contains("sound") { return .speaker }
            return .overEar
        }
    }
}

struct BatteryInfo: Equatable {
    var single: Int?
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var leftCharging = false
    var rightCharging = false
    var caseCharging = false
    var singleCharging = false
    /// Lowest earbud / device level, for warnings.
    var lowest: Int? { [single, left, right].compactMap { $0 }.min() }
    var isEmpty: Bool { single == nil && left == nil && right == nil && caseLevel == nil }
}

/// Paired Bluetooth audio devices, connect/disconnect through IOBluetooth (like blueutil).
final class BluetoothManager: NSObject, ObservableObject {
    @Published private(set) var devices: [BluetoothAudioDevice] = []
    /// false when the user denied Bluetooth access to the app.
    @Published private(set) var accessDenied = false
    /// true while macOS is still asking the user about Bluetooth: the device list is unknown, not empty.
    @Published private(set) var accessPending = false
    var onConnectionChange: ((String, Bool) -> Void)?     // address, connected
    /// A connection attempt ended without a connection.
    var onAttemptFailed: ((String, ConnectReason) -> Void)?
    /// Called once, after the first device list is available.
    var onReady: (() -> Void)?

    private var central: CBCentralManager?
    private var running = false

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    /// Devices the user is connecting with the switch right now ("Connecting…").
    @Published private(set) var pending: Set<String> = []
    /// Devices whose last attempt failed: the row says so until the next attempt, a connection, or a minute later.
    @Published private(set) var connectFailed: Set<String> = []
    private var pollTimer: Timer?
    private var lastConnected: [String: Bool] = [:]

    /// IOBluetooth blocks the calling thread while macOS shows the Bluetooth permission prompt, so
    /// the permission is settled first through CoreBluetooth (asynchronous), then IOBluetooth starts.
    func start() {
        switch CBManager.authorization {
        case .notDetermined:
            accessPending = true
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        case .denied, .restricted:
            accessDenied = true
            journal(.error, J("No Bluetooth access (System Settings → Privacy & Security → Bluetooth)"))
            startIOBluetooth()
        default:
            startIOBluetooth()
        }
    }

    private func startIOBluetooth() {
        guard !running else { return }
        running = true
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        refresh()
        batteries.start()
        // Fallback for changes that arrive without a notification (pairing, renaming, profile changes).
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        pollTimer?.tolerance = 1
        let ready = onReady
        onReady = nil
        ready?()
    }

    func stop() {
        running = false
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.values.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
        for a in attempts.values {
            a.timeout.cancel()
            if !a.device.isConnected() { _ = a.device.closeConnection() }
        }
        attempts.removeAll()
        pollTimer?.invalidate()
        batteries.stop()
    }

    /// Bluetooth addresses of the current Core Audio Bluetooth outputs (set by the app model).
    var coreAudioOutputs: () -> Set<String> = { [] }
    /// Core Audio's name for the output of a Bluetooth address (set by the app model).
    var coreAudioName: (String) -> String? = { _ in nil }
    /// The name a device had the last time (set by the app model).
    var savedName: (String) -> String? = { _ in nil }
    /// Cached system_profiler data (names, product IDs; battery levels).
    let profiler = SystemProfilerBluetooth()
    /// Battery levels of the connected devices from every source.
    private(set) lazy var batteries: BatteryService = {
        let s = BatteryService(profiler: profiler)
        s.onChange = { [weak self] in self?.refreshSoon() }
        return s
    }()

    // MARK: - Names

    /// Apple headphones whose model macOS was asked for.
    private var modelRequested: Set<String> = []
    private var nameRequestedAt: [String: Date] = [:]
    private var nameRequestInFlight: String?
    /// What IOBluetooth called the devices while they were connected (see DeviceNames).
    private var said: [String: Set<String>] = [:]

    /// The name its owner gave the device; before anybody knows it, what the device says itself, or its model. "" when there is no name at all.
    private func resolveName(_ d: IOBluetoothDevice, address: String, connected: Bool, productID: Int?) -> String {
        // In the first moment after a disconnection it is still the name of the connection.
        if connected || lastConnected[address] == true, let name = DeviceNames.clean(d.name, address: address) { said[address, default: []].insert(name) }
        let entry = profiler.entries[address]
        if let name = DeviceNames.choose(coreAudio: connected ? coreAudioName(address) : nil, bluetooth: d.name, saved: savedName(address), system: entry?.name, said: said[address] ?? [], address: address) { return name }
        if connected { requestRemoteName(d, address: address) }
        // look again at most every 5 minutes; the list is refreshed when it arrives
        profiler.refresh(maxAge: 300) { [weak self] in self?.refreshSoon() }
        return DeviceNames.modelName(productID: productID) ?? DeviceNames.modelName(productID: entry?.productID, vendorID: entry?.vendorID) ?? ""
    }

    /// For the log.
    private func title(_ d: IOBluetoothDevice, _ address: String) -> String { device(address)?.name ?? d.name ?? address }

    /// Asks the device for its name over the existing connection: one request at a time, at most every
    /// 10 minutes per device, never while a connection is being set up. The app never runs a device
    /// inquiry (discovery), so a request can never overlap one of its own.
    private func requestRemoteName(_ d: IOBluetoothDevice, address: String) {
        guard nameRequestInFlight == nil, attempts.isEmpty else { return }
        if let t = nameRequestedAt[address], Date().timeIntervalSince(t) < 600 { return }
        nameRequestedAt[address] = Date()
        if d.remoteNameRequest(self) == kIOReturnSuccess {
            nameRequestInFlight = address
            journal(.info, J("Asking %@ for its name", address))
        }
    }

    @objc func remoteNameRequestComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        nameRequestInFlight = nil
        refreshSoon()
    }

    private var refreshScheduled = false
    private func refreshSoon() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.refreshScheduled = false
            self?.refresh()
        }
    }

    private func isAudio(_ d: IOBluetoothDevice, address: String) -> Bool {
        if d.deviceClassMajor == UInt32(kBluetoothDeviceClassMajorAudio) { return true }
        if BTPrivate.isAudioSink(d) { return true }
        return coreAudioOutputs().contains(address)
    }

    func refresh() {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        var list: [BluetoothAudioDevice] = []
        var batteryTargets: [BatteryService.Target] = []
        let outputs = coreAudioOutputs()
        for d in paired {
            guard let raw: String = d.addressString else { continue }
            let addr = BluetoothAddress.normalize(raw)
            guard outputs.contains(addr) || isAudio(d, address: addr) else { continue }
            let connected = d.isConnected()
            let appleFlag = BTPrivate.isApple(d)
            let productID = BTPrivate.productID(d)
            let isApple = appleFlag ?? false
            var item = BluetoothAudioDevice(
                address: addr,
                name: resolveName(d, address: addr, connected: connected, productID: productID),
                isConnected: connected,
                minorClass: d.deviceClassMinor,
                isApple: isApple,
                productID: productID ?? 0)
            item.family = DeviceFamily.identify(apple: appleFlag, productID: productID, entry: profiler.entries[addr],
                                                names: [d.name, item.name])
            // Their picture depends on it.
            if item.family == .apple(model: nil), modelRequested.insert(addr).inserted { profiler.refresh(maxAge: 60) { [weak self] in self?.refreshSoon() } }
            if connected {
                batteries.recordIOBluetooth(addr, BTPrivate.battery(d))
                var appleModel: Int?
                if case .apple(let m) = item.family { appleModel = m }
                let names = [d.name, item.name, coreAudioName(addr), profiler.entries[addr]?.name].compactMap { $0 }.filter { !$0.isEmpty }
                batteryTargets.append(.init(address: addr, names: Array(Set(names)), appleModel: appleModel))
                if disconnectNotifications[addr] == nil {
                    disconnectNotifications[addr] = d.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
                }
            } else {
                if let n = disconnectNotifications.removeValue(forKey: addr) { n.unregister() }
            }
            list.append(item)
            if connected { attemptSucceeded(addr) }
            if let was = lastConnected[addr], was != connected { onConnectionChange?(addr, connected) }
            lastConnected[addr] = connected
        }
        batteries.targets = batteryTargets
        batteries.recompute()
        for i in list.indices where list[i].isConnected { list[i].battery = batteries.merged[list[i].address] }
        if list != devices { devices = list }
    }

    func device(_ address: String) -> BluetoothAudioDevice? { devices.first { $0.address == address } }

    private func ioDevice(_ address: String) -> IOBluetoothDevice? {
        IOBluetoothDevice(addressString: address)
    }

    // MARK: - Connect / disconnect

    /// One attempt. The IOBluetoothDevice is kept until it ends: IOBluetooth does not retain it, and without it
    /// `connectionComplete` never arrives. macOS does not always report a failure even so, hence the timeout.
    private struct Attempt {
        let device: IOBluetoothDevice
        let reason: ConnectReason
        /// Automatic attempts of other makers' devices leave no message in the device row.
        let quiet: Bool
        let started = Date()
        let timeout: DispatchWorkItem
    }

    private enum AttemptFailure { case timeout, status(IOReturn), notStarted(IOReturn), cancelled }

    private var attempts: [String: Attempt] = [:]

    func connect(_ address: String, reason: ConnectReason) {
        guard running else { return }
        if let a = attempts[address] {
            // an automatic attempt is already running and the user pressed the switch: show it as theirs
            if reason == .manual, a.reason != .manual { pending.insert(address) }
            return
        }
        guard let d = ioDevice(address), !d.isConnected() else { return }
        connectFailed.remove(address)
        let timeout = DispatchWorkItem { [weak self] in self?.attemptEnded(address, .timeout) }
        var quiet = false
        if reason != .manual, case .other? = device(address)?.family { quiet = true }
        attempts[address] = Attempt(device: d, reason: reason, quiet: quiet, timeout: timeout)
        if reason == .manual { pending.insert(address) }
        journal(.connection, J("Connecting %@ (%@)…", title(d, address), reason.text))
        DispatchQueue.main.asyncAfter(deadline: .now() + AutoConnectPolicy.attemptTimeout, execute: timeout)
        let st = d.openConnection(self)
        if st != kIOReturnSuccess { attemptEnded(address, .notStarted(st)) }
    }

    private func attemptSucceeded(_ address: String) {
        if connectFailed.contains(address) { connectFailed.remove(address) }
        guard let a = attempts.removeValue(forKey: address) else { return }
        a.timeout.cancel()
        pending.remove(address)
        journal(.connection, J("Connected %@ in %.1f s (%@)", title(a.device, address), Date().timeIntervalSince(a.started), a.reason.text))
    }

    private func attemptEnded(_ address: String, _ failure: AttemptFailure) {
        if case .timeout = failure, attempts[address]?.device.isConnected() == true {
            attemptSucceeded(address)
            refresh()
            return
        }
        guard let a = attempts.removeValue(forKey: address) else { return }
        a.timeout.cancel()
        let byUser = pending.remove(address) != nil
        let name = title(a.device, address)
        switch failure {
        case .cancelled:
            _ = a.device.closeConnection()
            journal(.connection, J("Connecting %@ was cancelled (%@)", name, a.reason.text))
            return
        case .timeout:
            _ = a.device.closeConnection()   // stops macOS from paging the device any longer
            journal(.error, J("Could not connect %@: the device is off or too far away (%@, no answer in %d s)", name, a.reason.text,
                                          Int(AutoConnectPolicy.attemptTimeout)))
        case .status(let st), .notStarted(let st):
            journal(.error, J("Could not connect %@: the device is off or too far away (%@, error %@)", name, a.reason.text,
                                          String(format: "0x%08X", UInt32(bitPattern: st))))
        }
        if byUser || !a.quiet {
            connectFailed.insert(address)
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                guard let self, self.attempts[address] == nil else { return }
                self.connectFailed.remove(address)
            }
        }
        onAttemptFailed?(address, a.reason)
    }

    func disconnect(_ address: String) {
        guard running else { return }
        if attempts[address] != nil { attemptEnded(address, .cancelled) }
        guard let d = ioDevice(address), d.isConnected() else { return }
        let st = d.closeConnection()
        journal(.disconnection, J("Disconnecting %@", title(d, address)) + (st == kIOReturnSuccess ? "" : " (\(st))"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
    }

    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        guard let addr = device?.addressString.map(BluetoothAddress.normalize) else { return }
        if status == kIOReturnSuccess { attemptSucceeded(addr) } else { attemptEnded(addr, .status(status)) }
        refresh()
    }

    @objc func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    @objc func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!
    static let privacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!
}

extension DeviceFamily {
    /// AirPods and Beats have Apple's vendor ID and a product ID 0x20xx.
    static func identify(apple: Bool?, productID: Int?, entry: SystemProfilerBluetooth.Entry?, names: [String?]) -> DeviceFamily {
        let audioModels = 0x2000...0x20FF
        let isApple = apple ?? entry?.vendorID.map { $0 == DeviceNames.appleVendorID }
        if isApple == false { return .other }
        let model = (apple == true ? productID : nil) ?? (entry?.vendorID == DeviceNames.appleVendorID ? entry?.productID : nil)
        if isApple == true { return .apple(model: model.flatMap { audioModels.contains($0) ? $0 : nil }) }
        // nothing knows the maker yet: go by the name
        let looksApple = names.compactMap { $0?.lowercased() }.contains { $0.contains("airpods") || $0.contains("beats") }
        return looksApple ? .apple(model: nil) : .other
    }
}

extension BluetoothManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let auth = CBManager.authorization
        guard auth != .notDetermined else { return }
        accessPending = false
        accessDenied = auth == .denied || auth == .restricted
        if accessDenied {
            journal(.error, J("No Bluetooth access (System Settings → Privacy & Security → Bluetooth)"))
        }
        self.central = nil
        startIOBluetooth()
    }
}
