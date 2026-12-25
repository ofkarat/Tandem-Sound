// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation

/// A Core Audio device as Tandem Sound sees it.
struct AudioDeviceInfo: Hashable, Identifiable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let transport: UInt32
    let outputChannels: Int
    let inputChannels: Int

    var isBluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
    var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
    var isAggregate: Bool { transport == kAudioDeviceTransportTypeAggregate }
    var hasOutput: Bool { outputChannels > 0 }
    var hasInput: Bool { inputChannels > 0 }

    /// Bluetooth address in IOBluetooth notation (`aa-bb-cc-dd-ee-ff`) parsed from the device UID.
    var bluetoothAddress: String? {
        guard isBluetooth else { return nil }
        return BluetoothAddress.normalize(fromUID: uid)
    }

    static func load(_ id: AudioObjectID) -> AudioDeviceInfo? {
        guard let uid = CA.string(id, CA.address(kAudioDevicePropertyDeviceUID)) else { return nil }
        let name = CA.string(id, CA.address(kAudioObjectPropertyName)) ?? uid
        let transport = CA.uint32(id, CA.address(kAudioDevicePropertyTransportType)) ?? 0
        return AudioDeviceInfo(id: id, uid: uid, name: name, transport: transport,
                               outputChannels: CA.channelCount(id, scope: kAudioObjectPropertyScopeOutput),
                               inputChannels: CA.channelCount(id, scope: kAudioObjectPropertyScopeInput))
    }
}

/// What a built-in output really is. Macs with a separate device for the headphone jack list both as
/// "built-in", in any order, so the transport type alone is not enough.
enum BuiltInOutput: Equatable {
    case speakers, headphoneJack, unknown

    private static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    // kAudioStreamTerminalType… four-character codes and the USB-style codes of the built-in audio drivers
    private static let speakerTerminals: Set<UInt32> = [kAudioStreamTerminalTypeSpeaker, 0x0301]
    private static let headphoneTerminals: Set<UInt32> = [kAudioStreamTerminalTypeHeadphones, 0x0302]
    private static let internalSpeaker = code("ispk"), headphones = code("hdpn")

    static func identify(uid: String, terminals: [UInt32], sources: [UInt32]) -> BuiltInOutput {
        // one device for both on older Macs: its data sources include the internal speaker
        if sources.contains(internalSpeaker) { return .speakers }
        if sources.contains(headphones) || terminals.contains(where: headphoneTerminals.contains) { return .headphoneJack }
        if terminals.contains(where: speakerTerminals.contains) { return .speakers }
        if uid.localizedCaseInsensitiveContains("headphone") { return .headphoneJack }
        if uid.localizedCaseInsensitiveContains("speaker") { return .speakers }
        return .unknown
    }

    static func identify(_ d: AudioDeviceInfo) -> BuiltInOutput {
        let scope = kAudioObjectPropertyScopeOutput
        let terminals = CA.objectIDs(d.id, CA.address(kAudioDevicePropertyStreams, scope))
            .compactMap { CA.uint32($0, CA.address(kAudioStreamPropertyTerminalType)) }
        return identify(uid: d.uid, terminals: terminals, sources: OutputDataSource.list(d.id))
    }

    /// The speakers among the built-in outputs; never the headphone jack.
    static func speakers<D>(among outputs: [(device: D, kind: BuiltInOutput)]) -> D? {
        (outputs.first { $0.kind == .speakers } ?? outputs.first { $0.kind == .unknown })?.device
    }
}

/// Decides where the Mac itself plays while headphones are connected. macOS moves its output to whatever connects, but the headphones get their
/// sound from Tandem Sound. Wired, USB and HDMI outputs are the choice of the user and stay.
struct OutputKeeper {
    /// The output of the user's choice.
    private(set) var chosen: String?
    /// An output without a volume, a display for example. The speakers have taken its place: the keys of the Mac would turn nothing there.
    private(set) var replaced: String?
    private var mayReplace = true

    struct Scene {
        var outputs: [AudioDeviceInfo] = []
        /// The outputs of the headphones with a card.
        var cards: Set<String> = []
        var speakers: AudioDeviceInfo?
        /// The headphones play everything already: nothing is heard from the Mac itself, wherever it plays.
        var isSilent = false
        var hasVolume: (AudioDeviceInfo) -> Bool = { _ in true }
    }

    static func mustLeave(_ output: AudioDeviceInfo?, cards: Set<String>) -> Bool {
        guard let output else { return false }
        return output.isBluetooth || cards.contains(output.uid)
    }

    mutating func begin(_ now: AudioDeviceInfo?) { if let now, !Self.mustLeave(now, cards: []) { chosen = now.uid } }
    mutating func choose(_ now: AudioDeviceInfo) { (chosen, replaced) = (now.uid, nil) }

    /// Where the Mac should play instead. Nil: it plays where it should.
    mutating func move(_ now: AudioDeviceInfo, _ scene: Scene) -> AudioDeviceInfo? {
        func output(_ uid: String?) -> AudioDeviceInfo? { scene.outputs.first { $0.uid == uid && !Self.mustLeave($0, cards: scene.cards) } }
        if !scene.isSilent { mayReplace = true }
        if Self.mustLeave(now, cards: scene.cards) {
            let better = (replaced == nil ? output(chosen) : nil) ?? scene.speakers
            return better?.uid == now.uid ? nil : better
        }
        let isOnSpeakers = now.uid == scene.speakers?.uid
        if let old = replaced {
            if isOnSpeakers, scene.isSilent { return nil }
            replaced = nil
            if isOnSpeakers, let back = output(old) { return back }
            // Somebody has chosen that very output again: then it stays, also without a volume.
            if now.uid == old { mayReplace = false }
        }
        chosen = now.uid
        guard scene.isSilent, mayReplace, !isOnSpeakers, !scene.hasVolume(now), let speakers = scene.speakers, scene.hasVolume(speakers) else { return nil }
        replaced = now.uid
        return speakers
    }
}

enum BluetoothAddress {
    /// Extracts `aa-bb-cc-dd-ee-ff` from strings like `AA-BB-CC-DD-EE-FF:output` or `aa:bb:...`.
    static func normalize(fromUID uid: String) -> String? {
        guard let r = uid.range(of: "([0-9A-Fa-f]{2}[-:]){5}[0-9A-Fa-f]{2}", options: .regularExpression) else { return nil }
        return normalize(String(uid[r]))
    }

    static func normalize(_ address: String) -> String {
        address.lowercased().replacingOccurrences(of: ":", with: "-")
    }
}

/// Watches the device list and the default devices.
final class AudioDeviceMonitor {
    private(set) var devices: [AudioDeviceInfo] = []
    /// The Mac's own speakers (not the headphone jack); nil on Macs without speakers.
    private(set) var builtInSpeakers: AudioDeviceInfo?
    var onChange: (() -> Void)?
    var onDefaultsChange: (() -> Void)?
    private let listeners = CAListenerBag()

    init() {
        reload()
        listeners.add(CA.system, CA.address(kAudioHardwarePropertyDevices)) { [weak self] in
            self?.reload()
            self?.onChange?()
        }
        for sel in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            listeners.add(CA.system, CA.address(sel)) { [weak self] in self?.onDefaultsChange?() }
        }
    }

    func reload() {
        let list = CA.allDeviceIDs.compactMap { AudioDeviceInfo.load($0) }
        guard list != devices else { return }
        devices = list
        builtInSpeakers = BuiltInOutput.speakers(among: list.filter { $0.isBuiltIn && $0.hasOutput }.map { ($0, BuiltInOutput.identify($0)) })
    }

    var outputs: [AudioDeviceInfo] { devices.filter { $0.hasOutput && !$0.isAggregate } }

    var builtInMicrophone: AudioDeviceInfo? {
        devices.first { $0.isBuiltIn && $0.hasInput && !$0.hasOutput } ?? devices.first { $0.isBuiltIn && $0.hasInput }
    }

    func device(id: AudioObjectID) -> AudioDeviceInfo? { devices.first { $0.id == id } }
    func device(uid: String) -> AudioDeviceInfo? { devices.first { $0.uid == uid } }

    var defaultOutput: AudioDeviceInfo? { CA.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice).flatMap { device(id: $0) } }
    var defaultInput: AudioDeviceInfo? { CA.defaultDevice(kAudioHardwarePropertyDefaultInputDevice).flatMap { device(id: $0) } }
    var defaultSystemOutput: AudioDeviceInfo? { CA.defaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice).flatMap { device(id: $0) } }
}

/// Hardware volume of an output device (if it has one).
enum DeviceVolume {
    private static func volumeElements(_ device: AudioObjectID) -> [AudioObjectPropertyElement] {
        let main = CA.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain)
        if CA.isSettable(device, main) { return [kAudioObjectPropertyElementMain] }
        let channels: [AudioObjectPropertyElement] = [1, 2].filter {
            CA.isSettable(device, CA.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, $0))
        }
        return channels
    }

    static func hasHardwareVolume(_ device: AudioObjectID) -> Bool { !volumeElements(device).isEmpty }

    static func get(_ device: AudioObjectID) -> Float? {
        let els = volumeElements(device)
        let vals = els.compactMap { CA.float32(device, CA.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, $0)) }
        guard !vals.isEmpty else { return nil }
        return vals.max()
    }

    static func set(_ device: AudioObjectID, _ value: Float) {
        let v = max(0, min(1, value))
        for el in volumeElements(device) {
            CA.setFloat32(device, CA.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, el), v)
        }
    }

    static func addresses(_ device: AudioObjectID) -> [AudioObjectPropertyAddress] {
        volumeElements(device).map { CA.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, $0) }
    }
}
