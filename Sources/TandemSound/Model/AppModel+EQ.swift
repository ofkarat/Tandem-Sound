// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation

/// Whose sound the equalizer changes.
enum EQTarget: Hashable {
    /// A pair of headphones by its Bluetooth address.
    case device(String)
    /// An output of the Mac by its key.
    case output(String)
}

extension AppModel {
    // MARK: Whose sound

    /// The headphones that are here, then the outputs of the Mac itself, then the other headphones.
    var eqTargets: (here: [EQTarget], outputs: [EQTarget], others: [EQTarget]) {
        let cards = Set(activeDevices.map(\.output.uid)), here = activeDevices.map(\.address)
        return (here.map(EQTarget.device),
                deviceMonitor.outputs.filter { !cards.contains($0.uid) && !$0.isBluetooth }.map { .output(outputKey($0)) },
                knownDevices.filter { !$0.hidden && !here.contains($0.address) }.map { .device($0.address) })
    }

    func eqSetting(_ target: EQTarget) -> EQSetting {
        switch target {
        case .device(let address): return deviceSettings(address).eq
        case .output(let key): return settings.macEQ.outputs[key] ?? .off
        }
    }

    private func change(_ target: EQTarget, _ change: (inout EQSetting) -> Void) {
        var setting = eqSetting(target)
        change(&setting)
        guard setting != eqSetting(target) else { return }
        switch target {
        case .device(let address): update(address) { $0.eq = setting }
        case .output(let key):
            var mac = settings.macEQ
            mac.outputs[key] = setting
            if let device = deviceMonitor.device(uid: outputUID(key)) { mac.outputNames[key] = outputDisplayName(device) }
            settings.macEQ = mac
        }
    }

    func targetName(_ target: EQTarget) -> String {
        switch target {
        case .device(let address): return name(address)
        case .output(let key):
            if let device = deviceMonitor.device(uid: outputUID(key)) { return outputKey(device) == key ? outputDisplayName(device) : settings.macEQ.outputNames[key] ?? device.name }
            return settings.macEQ.outputNames[key] ?? outputUID(key)
        }
    }

    // MARK: Presets

    func preset(_ id: String) -> EQPreset? { EQ.builtIn(id) ?? settings.sound.customPresets.first { $0.id == id } }

    func presetName(_ preset: EQPreset) -> String { EQ.builtIn(preset.id) == nil ? preset.name : L(preset.name) }

    func gains(_ setting: EQSetting) -> [Double] { setting.isManual ? setting.manual : preset(setting.presetID)?.gains ?? EQ.flat }

    /// "Rock", or "Manual".
    func soundName(_ setting: EQSetting) -> String { setting.isManual ? L("Manual") : presetName(preset(setting.presetID) ?? EQ.builtIn[0]) }

    /// The sliders go to where the preset has them.
    func choosePreset(_ id: String, for target: EQTarget) { change(target) { $0.presetID = id } }

    /// Back to the sliders as they were moved by hand. The first time they begin with what plays now.
    func chooseManual(_ target: EQTarget) {
        let now = gains(eqSetting(target))
        change(target) {
            if EQ.isFlat($0.manual) { $0.manual = now }
            $0.presetID = EQSetting.manualID
        }
    }

    /// Whoever moves a slider sets the sound by hand.
    func setBand(_ band: Int, _ gain: Double, for target: EQTarget) {
        var new = gains(eqSetting(target))
        guard new.indices.contains(band), new[band] != gain else { return }
        new[band] = gain
        change(target) { ($0.presetID, $0.manual) = (EQSetting.manualID, EQ.normalized(new)) }
    }

    /// The sliders under a name. A preset of the user's own that has this name gives up its place.
    func savePreset(from target: EQTarget, name: String) {
        let gains = gains(eqSetting(target)), old = settings.sound.customPresets.firstIndex { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        let id = old.map { settings.sound.customPresets[$0].id } ?? "user-" + UUID().uuidString
        if let old { settings.sound.customPresets[old].gains = gains } else { settings.sound.customPresets.append(EQPreset(id: id, name: freeName(name), gains: gains)) }
        journal(.info, J("Equalizer preset saved: %@", name))
        choosePreset(id, for: target)
    }

    func renamePreset(_ id: String, to name: String) {
        guard let index = settings.sound.customPresets.firstIndex(where: { $0.id == id }), settings.sound.customPresets[index].name != name else { return }
        settings.sound.customPresets[index].name = freeName(name, except: id)
    }

    /// Whoever listens with it goes on with the same sound, only without the name.
    func deletePreset(_ id: String) {
        guard let old = settings.sound.customPresets.first(where: { $0.id == id }) else { return }
        func release(_ setting: inout EQSetting) { if setting.presetID == id { (setting.presetID, setting.manual) = (EQSetting.manualID, old.gains) } }
        var new = settings
        new.sound.customPresets.removeAll { $0.id == id }
        for address in new.devices.keys { release(&new.devices[address]!.eq) }
        for output in new.macEQ.outputs.keys { release(&new.macEQ.outputs[output]!) }
        for address in new.together.before.keys { release(&new.together.before[address]!.eq) }
        settings = new
    }

    /// Two presets never have the same name.
    private func freeName(_ wish: String, except id: String? = nil) -> String {
        let taken = Set((EQ.builtIn + settings.sound.customPresets).filter { $0.id != id }.map(presetName) + [L("Manual")])
        guard taken.contains(wish) else { return wish }
        return (2...).lazy.map { "\(wish) \($0)" }.first { !taken.contains($0) }!
    }

    // MARK: The outputs of the Mac

    private func outputUID(_ key: String) -> String {
        guard let mark = key.range(of: "#", options: .backwards) else { return key }
        return String(key[..<mark.lowerBound])
    }

    /// Settings key of an output: its UID, plus the data source when the device has several
    /// (built-in speakers vs headphone jack on some Macs), so each keeps its own preset.
    func outputKey(_ device: AudioDeviceInfo) -> String {
        guard OutputDataSource.list(device.id).count > 1, let now = OutputDataSource.current(device.id) else { return device.uid }
        return device.uid + "#" + String(now, radix: 16)
    }

    private func outputDisplayName(_ device: AudioDeviceInfo) -> String {
        guard OutputDataSource.list(device.id).count > 1, let now = OutputDataSource.current(device.id), let source = OutputDataSource.name(device.id, now), !source.isEmpty, source != device.name else { return device.name }
        return device.name + ", " + source
    }

    /// Where the Mac itself plays now. Headphones with a card keep the sound of their card there, too.
    var systemOutputTarget: EQTarget? {
        guard let output = deviceMonitor.defaultOutput, !output.isAggregate else { return nil }
        if activeDevices.contains(where: { $0.output.uid == output.uid }), let address = output.bluetoothAddress { return .device(address) }
        return .output(outputKey(output))
    }

    /// Why nobody hears the equalizer of the Mac just now. Nil: everything is fine.
    var macEQIdleReason: String? {
        if activeDevices.contains(where: { deviceSettings($0.address).source == .allMac }) { return L("All sound goes to the headphones now") }
        if settings.system.unrouted == .silence { return L("Silence is chosen for apps nobody listens to: Fine-tuning") }
        return systemOutputTarget == nil ? L("The Mac has no sound output now") : nil
    }

    /// UID of the output whose sound goes through the equalizer now; nil when it is flat or not applicable
    /// (then nothing is added to the sound path at all).
    func macEQActiveOutputUID() -> String? {
        guard macEQIdleReason == nil, let target = systemOutputTarget, let output = deviceMonitor.defaultOutput, !EQ.isFlat(gains(eqSetting(target))) else { return nil }
        return output.uid
    }

    /// Parameters of the "system" route (programs with their own volume and the equalizer of the Mac).
    func systemRouteParams() -> EngineParams {
        var params = EngineParams()
        if case .output(let key)? = systemOutputTarget { params.eqGains = gains(eqSetting(.output(key))).map(Float.init) }
        return params
    }

    /// Follows the data source of the system output (plugging headphones into the jack switches presets).
    func watchSystemOutputDataSource() {
        let id = deviceMonitor.defaultOutput?.id ?? AudioObjectID(kAudioObjectUnknown)
        guard id != watchedSystemOutput else { return }
        systemOutputListeners.removeAll()
        watchedSystemOutput = id
        guard id != kAudioObjectUnknown else { return }
        systemOutputListeners.add(id, CA.address(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput)) { [weak self] in
            self?.objectWillChange.send()
            self?.scheduleReroute()
        }
    }
}

/// Data sources of an output device (e.g. internal speakers / headphones on the same built-in device).
enum OutputDataSource {
    static func list(_ id: AudioObjectID) -> [UInt32] {
        var a = CA.address(kAudioDevicePropertyDataSources, kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func current(_ id: AudioObjectID) -> UInt32? {
        CA.uint32(id, CA.address(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput))
    }

    static func name(_ id: AudioObjectID, _ source: UInt32) -> String? {
        var a = CA.address(kAudioDevicePropertyDataSourceNameForIDCFString, kAudioObjectPropertyScopeOutput)
        var src = source
        var name: Unmanaged<CFString>? = nil
        var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
        let st: OSStatus = withUnsafeMutablePointer(to: &src) { sp in
            withUnsafeMutablePointer(to: &name) { np in
                var t = AudioValueTranslation(mInputData: UnsafeMutableRawPointer(sp), mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                                              mOutputData: UnsafeMutableRawPointer(np), mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size))
                return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &t)
            }
        }
        guard st == noErr, let n = name else { return nil }
        return n.takeRetainedValue() as String
    }
}
