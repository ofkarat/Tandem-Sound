// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Combine
import CoreAudio
import IOKit
import SwiftUI

/// A connected Bluetooth output that Tandem Sound routes to.
struct ActiveDevice: Identifiable, Equatable {
    var id: String { address }
    let address: String
    let output: AudioDeviceInfo
    let hasHardwareVolume: Bool
}

final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var settings = AppSettings() {
        didSet { if !suppressDidSet { settingsChanged(from: oldValue) } }
    }
    @Published private(set) var activeDevices: [ActiveDevice] = []
    @Published private(set) var programs: [AudioProgram] = []
    @Published var heardPrograms = HeardPrograms()
    @Published private(set) var captureStatus: AudioCapturePermission.Status = .unknown
    @Published private(set) var routeErrors: [String: String] = [:]
    /// Result of the last "rename in macOS" per device.
    @Published var renameStatus: [String: RenameStatus] = [:]
    @Published var selectedSettingsDevice: String?
    @Published private(set) var testingDevice: String?
    @Published private(set) var testingChannel = 0
    /// Both have turned the sound down to talk.
    @Published var isTalking = false
    /// The pairs that go silent by themselves.
    @Published var sleepTimers: [String: SleepTimer] = [:]
    /// What the faster headphones wait so that everybody hears the same moment, in milliseconds.
    @Published var syncDelay: [String: Double] = [:]
    /// How far the sound is turned down for a talk just now: 1 is not at all.
    var talkLevel = 1.0
    var talkRamp: Timer?
    var sleepClock: Timer?
    /// The app around the sound: its window, and a plate in the corner of the screen with a title and a text.
    var showWindow: () -> Void = {}
    var tell: (String, String) -> Void = { _, _ in }
    /// Data source listener on the system output (built-in jack vs speakers on some Macs).
    let systemOutputListeners = CAListenerBag()
    var watchedSystemOutput = AudioObjectID(kAudioObjectUnknown)
    /// Whose sound the page of the equalizer shows.
    @Published var eqTarget: EQTarget?

    /// The volume of the Mac as it is now. Nil: its output has none.
    @Published var macLoudness: Loudness?

    let bluetooth = BluetoothManager()
    let deviceMonitor = AudioDeviceMonitor()
    let programMonitor = AudioProgramMonitor()
    let routing = RoutingEngine()
    let macVolume = MacVolume()
    let macListeners = CAListenerBag()
    /// The volumes in the headphones themselves, by their outputs.
    var knobs: [AudioObjectID: Knob] = [:]
    let knobListeners = CAListenerBag()
    private(set) var systemGuard: SystemAudioGuard?

    private var suppressDidSet = false
    private var started = false
    private var engineAllowed = false
    private var saveWork: DispatchWorkItem?
    private var rerouteWork: DispatchWorkItem?
    private var cancellables: Set<AnyCancellable> = []
    private(set) var connectedAt: [String: Date] = [:]
    private var outputKeeper = OutputKeeper()
    let autoConnector = AutoConnector()
    /// State of devices that dropped off a moment ago.
    var memory = ConnectionMemory()
    private var lowBatteryNotified: Set<String> = []
    private var routeFailures: [String: Int] = [:]
    private var connectedBeforeSleep: [String] = []
    private var testWork: [DispatchWorkItem] = []
    private var keepAlive: Set<String> = []
    /// Counts down to the rest of the equalizer while nothing plays.
    private var silence: Timer?
    /// Looks again at whoever has fallen silent.
    var forgetWork: DispatchWorkItem?

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        loadSettings()
        journal(.info, J("Tandem Sound %@ started (macOS %@)", Version.current.text, ProcessInfo.processInfo.operatingSystemVersionString))
        // The sound I pass on is no reason for the Mac to stay awake. Whoever plays it, a movie or a song, keeps it awake as always.
        CA.setUInt32(CA.system, CA.address(kAudioHardwarePropertySleepingIsAllowed), 1)
        systemGuard = SystemAudioGuard()
        outputKeeper.begin(deviceMonitor.defaultOutput)
        setUpMacVolume()

        routing.bufferMode = settings.sound.bufferMode
        routing.autoBufferFrames = settings.sound.autoBufferFrames
        routing.onAutoBufferChange = { [weak self] uid, frames in
            guard let self else { return }
            var s = self.settings
            s.sound.autoBufferFrames[uid] = frames
            self.setSettingsQuietly(s)
        }
        routing.onTick = { [weak self] in self?.lineUp() }
        routing.onFailure = { [weak self] spec, error in self?.routeFailed(spec, error) }
        routing.onStarted = { [weak self] spec in
            guard let self else { return }
            self.routeFailures[spec.id] = 0
            self.routeErrors[spec.id] = nil
            self.keepOutputs()
            // No key of the Mac reaches these headphones any more. Silence that was made in them before would last for ever.
            if let own = self.activeDevices.first(where: { $0.address == spec.id }), own.output.uid != self.deviceMonitor.defaultOutput?.uid { OutputLoudness.setSilence(own.output.id, false) }
            self.shareMacVolume()
            self.listenToSilence()
        }

        deviceMonitor.onChange = { [weak self] in self?.devicesChanged() }
        deviceMonitor.onDefaultsChange = { [weak self] in self?.defaultsChanged() }
        programMonitor.onChange = { [weak self] in self?.programsChanged(structural: true) }
        programMonitor.onPlayingChange = { [weak self] in self?.programsChanged(structural: false) }

        bluetooth.onConnectionChange = { [weak self] addr, connected in self?.bluetoothConnectionChanged(addr, connected) }
        setUpAutoConnector()
        bluetooth.$devices.receive(on: DispatchQueue.main).sink { [weak self] list in
            self?.bluetoothListChanged(list)
        }.store(in: &cancellables)
        bluetooth.onReady = { [weak self] in self?.bluetoothReady() }
        bluetooth.coreAudioOutputs = { [weak self] in Set(self?.deviceMonitor.outputs.compactMap(\.bluetoothAddress) ?? []) }
        bluetooth.coreAudioName = { [weak self] addr in self?.deviceMonitor.outputs.first { $0.bluetoothAddress == addr }?.name }
        bluetooth.savedName = { [weak self] addr in self?.settings.devices[addr]?.lastKnownName }
        bluetooth.start()

        programsChanged(structural: true)
        journal(.info, J("Programs with audio: %@", programMonitor.visiblePrograms.map(\.name).joined(separator: ", ")))
        keepOutputs()
        registerHotkeys()
        observeSleep()

        devicesChanged(isLaunch: true)
        checkCapturePermission { [weak self] in
            guard let self else { return }
            self.engineAllowed = true
            self.devicesChanged()
        }
    }

    private func bluetoothReady() {
        let paired = bluetooth.devices.map { "\($0.name) [\($0.address)] \($0.isConnected ? J("connected") : J("not connected"))" }
        journal(.info, J("Bluetooth audio devices: %@", paired.isEmpty ? "–" : paired.joined(separator: "; ")))
        autoConnectAtLaunch()
    }

    /// Stops all routes and puts the system audio back as it was. Whoever listens goes on listening: macOS itself plays in their headphones then.
    func shutdown() {
        guard started else { return }
        let isHeard = nameHeir()
        everybodyIsHere()
        started = false
        saveNow()
        silence?.invalidate()
        HotKeys.set([])
        // While the headphones still play, nobody hears the Mac change its output and its volume.
        keepMacVolume()
        macListeners.removeAll()
        systemGuard?.restoreAll(isHeld: isHeard)
        routing.shutdown()
        bluetooth.stop()
        journal(.info, J("Tandem Sound quit; system audio restored"))
    }

    func restartEngine() {
        journal(.info, J("Restarting the audio engine"))
        knobs.values.forEach { $0.forget() }
        deviceMonitor.reload()
        programMonitor.reload()
        routeErrors.removeAll()
        routeFailures.removeAll()
        routing.bufferMode = settings.sound.bufferMode
        routing.autoBufferFrames = settings.sound.autoBufferFrames
        checkCapturePermission { [weak self] in
            self?.engineAllowed = true
            self?.routing.rebuildAll()
            self?.devicesChanged()
        }
        guard captureStatus != .authorized else { return }
        // Whatever plays would only be silent.
        keepMacVolume()
        routing.stopAll()
    }

    private func checkCapturePermission(_ then: @escaping () -> Void) {
        captureStatus = AudioCapturePermission.status
        switch captureStatus {
        case .authorized:
            then()
        case .denied:
            journal(.error, J("No permission to capture audio from programs (Privacy & Security → Screen & System Audio Recording)"))
        case .unknown:
            AudioCapturePermission.request { [weak self] granted in
                guard let self else { return }
                self.captureStatus = granted ? .authorized : AudioCapturePermission.status
                if granted || self.captureStatus != .denied { then() } else {
                    journal(.error, J("No permission to capture audio from programs (Privacy & Security → Screen & System Audio Recording)"))
                }
            }
        }
    }

    // MARK: - Settings persistence

    static let defaultsKey = "TandemSoundSettings"

    private func loadSettings() {
        suppressDidSet = true
        defer { suppressDidSet = false }
        if let d = AppPaths.defaults.data(forKey: AppModel.defaultsKey) {
            do { settings = try SettingsCoding.decode(d) } catch {
                // the next save would overwrite them: keep what could not be read
                AppPaths.defaults.set(d, forKey: AppModel.defaultsKey + ".unreadable")
                journal(.error, J("Settings could not be read: %@", error.localizedDescription))
            }
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func saveNow() {
        saveWork?.cancel()
        // As if everybody were gone: whoever comes back hears it as loud as now.
        var last = settings
        last.listenersChanged(from: here, to: [])
        if let d = try? SettingsCoding.encode(last) { AppPaths.defaults.set(d, forKey: AppModel.defaultsKey) }
    }

    private func settingsChanged(from old: AppSettings) {
        scheduleSave()
        guard started else { return }
        let new = settings
        if old.keys != new.keys { registerHotkeys() }
        if old.system != new.system { systemChanged(from: old.system) }
        routing.autoBufferFrames = new.sound.autoBufferFrames
        if old.sound.bufferMode != new.sound.bufferMode {
            routing.bufferMode = new.sound.bufferMode
            journal(.route, J("Rebuilding routes for the new buffer settings"))
            routing.rebuildAll()
        }
        if old.devices.mapValues(\.hidden) != new.devices.mapValues(\.hidden) || old.devices.mapValues(\.order) != new.devices.mapValues(\.order) {
            devicesChanged()
            return
        }
        // Nobody is louder than allowed, and the sliders show it.
        var allowed = new
        for (address, own) in new.devices where own.volume > new.limit(address) { allowed.devices[address]?.volume = new.limit(address) }
        allowed.masterVolume = min(new.masterVolume, new.ceiling(among: here))
        if allowed != new { setSettingsQuietly(allowed) }
        scheduleReroute()
        applyAllVolumes()
    }

    /// Changes settings without triggering the didSet pipeline (used from inside it).
    func setSettingsQuietly(_ s: AppSettings) {
        suppressDidSet = true
        settings = s
        suppressDidSet = false
        scheduleSave()
    }

    // MARK: - Reset

    /// The headphones stay known, in their places and with their usual colors. Nobody who listens just now gets it louder than before.
    func resetSettings() {
        let old = settings, here = here
        var fresh = AppSettings()
        for (place, own) in old.devices.values.sorted(by: { $0.order < $1.order }).enumerated() {
            var device = DeviceSettings(address: own.address)
            device.lastKnownName = own.lastKnownName
            device.color = DeviceColorTag.allCases[place % DeviceColorTag.allCases.count]
            (device.model, device.kind) = (own.model, own.kind)
            device.order = place
            if here.contains(own.address) { fresh.masterVolume = min(fresh.masterVolume, old.volume(own.address, among: here)) }
            fresh.devices[own.address] = device
        }
        memory.forgetAll()
        settings = fresh
        devicesChanged()
    }

    // MARK: - Devices

    var maxVolume: Double { settings.sound.boost.maxVolume }

    func name(_ address: String) -> String {
        if let s = settings.devices[address] { return s.displayName }
        return deviceSettings(address).displayName
    }

    func deviceSettings(_ address: String) -> DeviceSettings {
        settings.devices[address] ?? newDeviceSettings(address: address, name: bluetooth.device(address)?.name ?? "")
    }

    func newDeviceSettings(address: String, name: String) -> DeviceSettings {
        var d = DeviceSettings(address: address)
        d.lastKnownName = name
        let used = Set(settings.devices.values.map(\.color))
        d.color = DeviceColorTag.allCases.first { !used.contains($0) } ?? .blue
        if let own = bluetooth.device(address) { (d.model, d.kind) = (own.model, own.kind) }
        d.order = (settings.devices.values.map(\.order).max() ?? -1) + 1
        return d
    }

    /// Known devices (settings + paired), in the user's order.
    var knownDevices: [DeviceSettings] {
        var all = settings.devices
        for b in bluetooth.devices where all[b.address] == nil { all[b.address] = newDeviceSettings(address: b.address, name: b.name) }
        return all.values.sorted { $0.order != $1.order ? $0.order < $1.order : $0.displayName < $1.displayName }
    }

    private func bluetoothListChanged(_ list: [BluetoothAudioDevice]) {
        var s = settings
        for b in list {
            guard var own = s.devices[b.address] else {
                s.devices[b.address] = newDeviceSettings(address: b.address, name: b.name)
                continue
            }
            if !b.name.isEmpty { own.lastKnownName = b.name }
            // A model that was known once stays known.
            (own.model, own.kind) = (b.model ?? own.model, b.kind)
            s.devices[b.address] = own
        }
        if s != settings { settings = s }
        checkBatteries(list)
    }

    private func bluetoothConnectionChanged(_ address: String, _ connected: Bool) {
        if connected {
            journal(.connection, J("Bluetooth connected: %@", name(address)))
            autoConnector.connected(address)
        } else {
            journal(.disconnection, J("Bluetooth disconnected: %@", name(address)))
            autoConnector.connectionLost(address)
        }
        devicesChanged()
    }

    /// Re-evaluates which Bluetooth outputs are active. "isLaunch": macOS may have played in them already.
    func devicesChanged(isLaunch: Bool = false) {
        guard started else { return }
        deviceMonitor.reload()
        var list: [ActiveDevice] = []
        for out in deviceMonitor.outputs where out.isBluetooth {
            guard let addr = out.bluetoothAddress else { continue }
            if settings.devices[addr]?.hidden == true { continue }
            list.append(ActiveDevice(address: addr, output: out, hasHardwareVolume: DeviceVolume.hasHardwareVolume(out.id)))
        }
        list.sort { deviceSettings($0.address).order < deviceSettings($1.address).order }

        let old = here, new = list.map(\.address)
        // The last pair is gone, and in a moment the Mac plays aloud again.
        if new.isEmpty { keepMacVolume() }
        if list != activeDevices { activeDevices = list }
        if Set(old) != Set(new) {
            var back: Set<String> = []
            for address in new where !old.contains(address) && deviceActivated(address) { back.insert(address) }
            var s = settings
            // Whoever listens already goes on as loud as it is, and silent if it is.
            if isLaunch, let own = list.first(where: { $0.output.uid == deviceMonitor.defaultOutput?.uid }), let now = OutputLoudness.read(own.output.id) {
                s.listened(own.address, now, among: new)
            } else { s.listenersChanged(from: old, to: new, back: back) }
            setSettingsQuietly(s)
            for address in old where !new.contains(address) { deviceDeactivated(address) }
        }
        // Whoever has listened together may be called together the next time.
        let together = list.map(\.address)
        if together.count > 1, Set(together) != Set(settings.together.usual) {
            var s = settings
            s.together.usual = together
            setSettingsQuietly(s)
        }
        watchKnobs()
        keepOutputs()
        followOutput()
        scheduleReroute(immediate: true)
        applyAllVolumes()
    }

    /// True when they were lost for a moment only.
    private func deviceActivated(_ address: String) -> Bool {
        connectedAt[address] = Date()
        var s = settings
        let coreAudioName = DeviceNames.clean(activeDevices.first { $0.address == address }?.output.name, address: address)
        var d = s.devices[address] ?? newDeviceSettings(address: address, name: bluetooth.device(address)?.name ?? coreAudioName ?? "")
        if let coreAudioName { d.lastKnownName = coreAudioName }
        let restored = memory.returned(address, at: Date())
        d.applyConnected(restoring: restored)
        s.devices[address] = d
        setSettingsQuietly(s)
        if d.soundOn, sleepTimers[address]?.isOver() == true { sleepTimers[address] = nil }
        let out = activeDevices.first { $0.address == address }
        journal(.connection, J("Audio device ready: %@ (%@, volume: %@)", d.displayName, out?.output.name ?? "",
                                           out?.hasHardwareVolume == true ? J("hardware") : J("software")))
        if restored != nil {
            journal(.info, J("%@ is back after a short loss: plays as before (%@)", d.displayName, sourceDescription(d.source)))
        }
        if tooManyDevices { journal(.info, J("More than %d devices are active at once: Bluetooth may start to stutter", Self.enoughDevices)) }
        return restored != nil
    }

    private func deviceDeactivated(_ address: String) {
        routeErrors[address] = nil
        routeFailures[address] = nil
        syncDelay[address] = nil
        let state = memory.lost(address, deviceSettings(address), at: Date())
        // A volume that vanishing headphones report is nobody's choice.
        var s = settings
        s.devices[address]?.volume = state.volume
        s.devices[address]?.hasOwnVolume = state.hasOwnVolume
        setSettingsQuietly(s)
        let n = name(address)
        journal(.disconnection, J("Audio device gone: %@", n))
        if settings.general.notifyDisconnected {
            // AirPods often vanish for a second: only a loss that lasts is worth a notification
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.started, !self.activeDevices.contains(where: { $0.address == address }) else { return }
                self.tell(n, L("Gone. The movie goes on without them"))
            }
        }
    }

    /// With more of them Bluetooth has too much to carry.
    private static let enoughDevices = 3
    var tooManyDevices: Bool { activeDevices.filter { deviceSettings($0.address).soundOn }.count > Self.enoughDevices }

    /// From here on a battery is low, in percent.
    static let lowBattery = 20

    /// One warning per part: each earbud, the case, or the device's single battery. A part is warned
    /// about again only after it went back above the threshold (+5 %); not while it charges.
    private func checkBatteries(_ list: [BluetoothAudioDevice]) {
        guard settings.general.notifyLowBattery else { return }
        for b in list where b.isConnected {
            guard let bat = b.battery else { continue }
            let n = name(b.address)
            let parts: [(key: String, level: Int?, charging: Bool, text: String)] = [
                ("L", bat.left, bat.leftCharging, BatteryInfo(left: bat.left).text ?? ""),
                ("R", bat.right, bat.rightCharging, BatteryInfo(right: bat.right).text ?? ""),
                ("C", bat.caseLevel, bat.caseCharging, BatteryInfo(caseLevel: bat.caseLevel).text ?? ""),
                ("S", bat.single, bat.singleCharging, BatteryInfo(single: bat.single).text ?? ""),
            ]
            for p in parts {
                guard let level = p.level else { continue }
                let id = b.address + "#" + p.key
                if level <= Self.lowBattery {
                    if !p.charging, lowBatteryNotified.insert(id).inserted {
                        tell(n, L("The battery is low: %@", p.text))
                        journal(.info, J("Low battery: %@", n + ", " + p.text))
                    }
                } else if level > Self.lowBattery + 5 {
                    lowBatteryNotified.remove(id)
                }
            }
        }
    }

    // MARK: - Device controls

    func update(_ address: String, _ change: (inout DeviceSettings) -> Void) {
        let old = deviceSettings(address)
        var new = old, all = settings
        change(&new)
        if !activeDevices.contains(where: { $0.address == address }) { memory.changedWhileAway(address, new) }
        all.devices[address] = new
        // What is chosen by hand during a scene stays, and the scene is over.
        if all.together.scene != nil, old.source != new.source || old.eq != new.eq || old.nightMode != new.nightMode { (all.together.scene, all.together.before) = (nil, [:]) }
        settings = all
    }

    func setSoundOn(_ address: String, _ on: Bool) {
        // A pair that is silent already needs no timer, and one that has done its work is not needed any more.
        if !on || sleepTimers[address]?.isOver() == true { setSleepTimer(address, nil) }
        update(address) { $0.soundOn = on }
    }

    // MARK: - Engine parameters

    func engineParams(for dev: ActiveDevice) -> EngineParams {
        let d = deviceSettings(dev.address)
        var p = EngineParams()
        p.gain = gain(dev)
        p.enabled = d.soundOn && !settings.masterMuted
        p.eqGains = gains(d.eq).map(Float.init)
        p.night = d.nightMode
        p.balance = Float(d.balance)
        p.mono = d.mono
        p.swap = d.swapChannels
        p.delayMs = Float(d.delayMs + (syncDelay[dev.address] ?? 0))
        if testingDevice == dev.address { p.testTone = Int32(testingChannel) }
        return p
    }

    // MARK: - Programs

    private func programsChanged(structural: Bool) {
        let visible = programMonitor.visiblePrograms
        if visible != programs { programs = visible }
        listenToPrograms()
        listenToSilence()
        for p in programMonitor.programs where p.isApp && settings.programs.knownNames[p.id] == nil {
            settings.programs.knownNames[p.id] = p.name
        }
        if structural { scheduleReroute() }
    }

    /// The equalizer of the Mac rests while nothing plays, and is back before anybody notices.
    private func listenToSilence() {
        guard !programMonitor.programs.contains(where: \.isPlaying) else {
            silence?.invalidate()
            silence = nil
            if routing.isResting { routing.rest(false) }
            return
        }
        guard silence == nil else {
            // A route that has started meanwhile.
            if routing.isResting { routing.rest(true) }
            return
        }
        let timer = Timer(timeInterval: 30, repeats: false) { [weak self] _ in self?.routing.rest(true) }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        silence = timer
    }

    // MARK: - Routing

    func scheduleReroute(immediate: Bool = false) {
        rerouteWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.reroute() }
        rerouteWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (immediate ? 0.01 : 0.05), execute: w)
    }

    private func reroute() {
        guard started, engineAllowed else { return }
        keepOutputs()
        // Whoever had silenced the Mac before does not want to hear anything from it while its volume is that of the headphones.
        let isQuiet = macVolume.own?.isSilent == true
        var input = RoutingInput()
        input.devices = activeDevices.map { dev in
            let d = deviceSettings(dev.address)
            return RoutingInput.Device(address: dev.address, name: d.displayName, outputUID: dev.output.uid, source: d.source)
        }
        input.programs = programMonitor.programs
        input.exceptions = Set(settings.programs.exceptions.map(\.key))
        input.programVolumes = settings.programs.volumes
        input.ownProcess = programMonitor.ownProcessObject
        input.alertProcesses = isQuiet ? [] : programMonitor.alertSoundProcesses
        input.unrouted = isQuiet && settings.system.unrouted == .builtInSpeakers ? .silence : settings.system.unrouted
        input.systemOutputUID = deviceMonitor.defaultOutput?.uid
        input.builtInUID = deviceMonitor.builtInSpeakers?.uid
        input.keepAliveDevices = keepAlive
        input.macEQOutputUID = macEQActiveOutputUID()
        watchSystemOutputDataSource()
        let specs = RoutingPlanner.plan(input)
        var params: [String: EngineParams] = [:]
        for dev in activeDevices { params[dev.address] = engineParams(for: dev) }
        params["system"] = systemRouteParams()
        // Nobody will hear anything in the headphones: the Mac gets its volume back before it plays aloud again.
        if !specs.contains(where: { followers.contains($0.id) }) { keepMacVolume() }
        routing.apply(specs, params: params)
        shareMacVolume()
    }

    private func routeFailed(_ spec: RouteSpec, _ error: Error) {
        // the device went away while its route was starting: nothing failed
        if CA.deviceID(forUID: spec.outputUID) == nil {
            devicesChanged()
            return
        }
        let n = (routeFailures[spec.id] ?? 0) + 1
        routeFailures[spec.id] = n
        routeErrors[spec.id] = error.localizedDescription
        if n == 1 { tell(spec.name, L("The sound does not get through. I am trying again")) }
        if n <= 3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 2) { [weak self] in self?.scheduleReroute() }
        }
    }

    // MARK: - System outputs / inputs

    private func systemChanged(from old: SystemSettings) {
        if old.unrouted != settings.system.unrouted, settings.system.unrouted == .dontTouch { systemGuard?.restoreSystemOutput() }
        if old.keepBuiltInMic, !settings.system.keepBuiltInMic { systemGuard?.restoreInput() }
        keepOutputs()
    }

    private func defaultsChanged() {
        deviceMonitor.reload()
        keepOutputs()
        followOutput()
        shareMacVolume()
        scheduleReroute()
    }

    /// macOS itself plays in these headphones, and their sound from here is still on its way. Until it is there, the Mac must not go back to its speakers:
    /// everybody around would hear what was meant for two ears.
    private func isTakingOver(_ output: AudioDeviceInfo) -> Bool {
        // Whoever has just come is not among those here yet.
        guard let address = activeDevices.first(where: { $0.output.uid == output.uid })?.address ?? output.bluetoothAddress, routing.route(address)?.isRunning != true else { return false }
        let own = deviceSettings(address), exceptions = settings.programs.exceptions.map(\.key)
        switch own.source {
        case .allMac: return !own.hidden
        case .apps(let keys): return !own.hidden && keys.contains { programMonitor.program($0) != nil && !exceptions.contains($0) }
        case .nothing: return false
        }
    }

    /// Keeps macOS from moving its output and its input to freshly connected headphones.
    private func keepOutputs() {
        guard started, let systemGuard else { return }
        let cards = Set(activeDevices.map(\.output.uid))
        if let now = deviceMonitor.defaultOutput, !isTakingOver(now) {
            if settings.system.unrouted != .dontTouch {
                let scene = OutputKeeper.Scene(outputs: deviceMonitor.outputs, cards: cards, speakers: deviceMonitor.builtInSpeakers, isSilent: hearsAll && isHeard, hasVolume: { OutputLoudness.canTurn($0.id) })
                if !OutputKeeper.mustLeave(now, cards: cards) { systemGuard.outputChosen(now.uid) }
                if let better = outputKeeper.move(now, scene) { systemGuard.setDefaultOutput(better) }
            } else if now.isBluetooth, let address = now.bluetoothAddress, let date = connectedAt[address], Date().timeIntervalSince(date) < 15,
                      let before = outputKeeper.chosen, before != now.uid, let device = deviceMonitor.device(uid: before) {
                systemGuard.setDefaultOutput(device)
            } else {
                outputKeeper.choose(now)
                systemGuard.outputChosen(now.uid)
            }
        }
        // The alert sounds of macOS and its microphone stay with the Mac. With the microphone of the headphones music sounds like a telephone.
        if OutputKeeper.mustLeave(deviceMonitor.defaultSystemOutput, cards: cards), let speakers = deviceMonitor.builtInSpeakers { systemGuard.setSystemOutput(speakers) }
        if settings.system.keepBuiltInMic, let input = deviceMonitor.defaultInput, input.isBluetooth, let own = deviceMonitor.builtInMicrophone { systemGuard.setDefaultInput(own) }
    }

    // MARK: - Sleep / wake

    private func observeSleep() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.autoConnector.sleeping = true
            self.routing.ignoreDropouts(for: 30)
            self.connectedBeforeSleep = self.bluetooth.devices.filter(\.isConnected).map(\.address)
            journal(.info, J("Mac is going to sleep"))
            // It may wake up without the headphones.
            self.keepMacVolume()
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.routing.ignoreDropouts(for: 20)
            journal(.info, J("Mac woke up"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self else { return }
                self.autoConnector.sleeping = false
                self.autoConnector.woke(self.connectedBeforeSleep)
                self.restartEngine()
            }
        }
    }

    // MARK: - Test tone

    func testDevice(_ address: String) {
        testWork.forEach { $0.cancel() }
        testWork.removeAll()
        keepAlive.insert(address)
        testingDevice = address
        testingChannel = 0
        scheduleReroute(immediate: true)
        journal(.info, J("Test sound: %@", name(address)))
        let steps: [(Double, Int)] = [(0.4, 1), (2.0, 0), (2.4, 2), (4.0, 0)]
        for (t, ch) in steps {
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.testingChannel = ch
                if let dev = self.activeDevices.first(where: { $0.address == address }) {
                    self.routing.setParams(address, self.engineParams(for: dev))
                }
            }
            testWork.append(w)
            DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
        }
        let end = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.testingDevice = nil
            self.keepAlive.remove(address)
            self.scheduleReroute()
        }
        testWork.append(end)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.4, execute: end)
    }

    // MARK: - Shortcuts

    func registerHotkeys() {
        guard settings.keys.isOn else { return HotKeys.set([]) }
        HotKeys.set(HotkeyAction.allCases.compactMap { action in
            settings.keys.combo(action).map { .init(keys: $0) { [weak self] in self?.perform(action) } }
        })
    }

    func perform(_ action: HotkeyAction) {
        switch action {
        case .talk: setTalking(!isTalking)
        case .toggleAll: setEverybodysSilence(!everybody.isMuted)
        case .masterUp: nudgeEverybody(0.05)
        case .masterDown: nudgeEverybody(-0.05)
        case .gather: gather()
        case .showWindow: showWindow()
        }
    }
}
