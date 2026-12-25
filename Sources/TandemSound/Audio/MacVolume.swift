// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AudioToolbox
import CoreAudio
import Foundation

struct Loudness: Codable, Equatable {
    var volume: Double
    var isMuted = false

    /// Nothing is to be heard.
    var isSilent: Bool { isMuted || volume < 0.01 }

    func isClose(to other: Loudness, within step: Double) -> Bool { isMuted == other.isMuted && abs(volume - other.volume) < step }
}

/// A volume that Tandem Sound turns and others turn as well: that of an output of the Mac, or the one in the headphones themselves.
/// It tells only what others have done. An output also answers to what was set here, sometimes late and with the value before.
final class Knob {
    private let read: () -> Loudness?
    private let write: (Loudness) -> Void
    /// Smaller differences come from rounding.
    private let step: Double
    /// So long after a change of its own an answer says nothing about a hand.
    private let echo: TimeInterval
    /// Until then the headphones begin with a volume of theirs, and it is set again: a few times at most.
    private let settled: Date
    private var insisted = 0
    /// Headphones miss a change now and then, so they are told once more before their answer counts. And many have sixteen steps only:
    /// what they make of a volume is no hand either, and it may take them a while to say so.
    private let isBluetooth: Bool
    private var mayRepeat = false
    private var rounded: Loudness?
    private static let coarse = 0.11, late: TimeInterval = 4
    private var setAt = Date.distantPast
    /// As far as it is known. Nil: whatever comes next is really set, and nothing is heard before it.
    private(set) var now: Loudness?
    /// Somebody has turned it: how loud it is and how loud it was.
    var onTurn: (_ new: Loudness, _ old: Loudness) -> Void = { _, _ in }
    var clock: () -> Date = Date.init
    var after: (TimeInterval, @escaping () -> Void) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) }

    init(step: Double, echo: TimeInterval, settled: Date = .distantPast, isBluetooth: Bool = false, read: @escaping () -> Loudness?, write: @escaping (Loudness) -> Void) {
        (self.step, self.echo, self.settled, self.isBluetooth, self.read, self.write) = (step, echo, settled, isBluetooth, read, write)
    }

    /// Begins with what there is.
    func begin() { now = read() }
    func forget() { now = nil }

    func turn(_ new: Loudness) {
        if let now, now.isMuted == new.isMuted, abs(now.volume - new.volume) < 0.0005 { return }
        (now, rounded, mayRepeat) = (new, nil, isBluetooth)
        set(new)
    }

    private func set(_ level: Loudness) {
        setAt = clock()
        write(level)
    }

    /// The output says that something has changed.
    func changed() { look(isAnswer: false) }

    /// "isAnswer": it has differed since the last change from here.
    private func look(isAnswer: Bool) {
        guard let old = now, let new = read(), !new.isClose(to: old, within: step), rounded?.isClose(to: new, within: step) != true else { return }
        if clock() < settled, insisted < 3 {
            insisted += 1
            return set(old)
        }
        let time = clock().timeIntervalSince(setAt)
        guard time >= echo else { return lookLater(echo - time) }
        if isAnswer, mayRepeat {
            mayRepeat = false
            set(old)
            return lookLater(echo)
        }
        if isBluetooth, time < Self.late, new.isClose(to: old, within: Self.coarse) { return rounded = new }
        (now, rounded) = (new, nil)
        onTurn(new, old)
    }

    private func lookLater(_ wait: TimeInterval) { after(wait) { [weak self] in self?.look(isAnswer: true) } }
}

/// The volume of the Mac: what its keys, the menu bar and Control Center turn. It is that of the output the Mac plays on. While somebody
/// listens with headphones, it is lent to them; afterwards the output is as loud as it was before.
final class MacVolume {
    struct Output {
        let uid: String
        /// Speakers and headphone jack of some Macs are one device with two volumes.
        let key: String
        let knob: Knob
    }

    private(set) var output: Output?
    /// How loud the output itself was before its volume was lent.
    private(set) var own: Loudness?
    /// Nil: this output has no volume that could be turned.
    var now: Loudness? { output?.knob.now }
    var isLent: Bool { own != nil }
    var clock: () -> Date = Date.init
    /// Written down before anything is changed, so that it can be put back even after a crash.
    var onLend: (_ uid: String, _ own: Loudness?) -> Void = { _, _ in }

    private struct Return {
        let key: String, own: Loudness, left: Loudness, date: Date
    }
    private var last: Return?

    /// The Mac plays on another output now. Those who listen notice nothing of it.
    func move(to new: Output?) {
        let shared = isLent ? now : nil
        giveBack()
        output = new
        new?.knob.begin()
        if let shared { lend(shared) }
    }

    /// From now on it is the volume of those who listen.
    func lend(_ level: Loudness) {
        guard let output, own == nil, let before = now else { return turn(level) }
        // AirPods vanish for a second now and then. What was left behind is not how loud the output itself was.
        let isBack = last.map { $0.key == output.key && clock().timeIntervalSince($0.date) < ConnectionMemory.window && $0.left.isClose(to: before, within: 0.01) } ?? false
        let own = isBack ? last?.own ?? before : before
        onLend(output.uid, own)
        self.own = own
        turn(level)
    }

    func turn(_ level: Loudness) { output?.knob.turn(Loudness(volume: min(max(level.volume, 0), 1), isMuted: level.isMuted)) }

    /// Nobody listens any more. Whoever has muted the Mac finds it muted.
    func giveBack() {
        guard let output, let own else { return }
        let left = Loudness(volume: own.volume, isMuted: own.isMuted || now?.isMuted == true)
        last = Return(key: output.key, own: own, left: left, date: clock())
        self.own = nil
        turn(left)
        onLend(output.uid, nil)
    }
}

/// The volume of an output as macOS shows and turns it: one number for both sides, which keeps their balance, and silence.
enum OutputLoudness {
    private static let slider = CA.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
    private static let silence = CA.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)

    static func canTurn(_ device: AudioObjectID) -> Bool { CA.isSettable(device, slider) || DeviceVolume.hasHardwareVolume(device) }

    static func read(_ device: AudioObjectID) -> Loudness? {
        guard let volume = (CA.isSettable(device, slider) ? CA.float32(device, slider) : nil) ?? DeviceVolume.get(device) else { return nil }
        return Loudness(volume: Double(volume), isMuted: isSilenced(device))
    }

    static func write(_ device: AudioObjectID, _ new: Loudness) {
        if CA.isSettable(device, slider) { CA.setFloat32(device, slider, Float(new.volume)) } else { DeviceVolume.set(device, Float(new.volume)) }
        setSilence(device, new.isMuted)
    }

    static func canSilence(_ device: AudioObjectID) -> Bool { CA.isSettable(device, silence) }
    static func isSilenced(_ device: AudioObjectID) -> Bool { CA.uint32(device, silence) == 1 }
    static func setSilence(_ device: AudioObjectID, _ isOn: Bool) { if canSilence(device), isSilenced(device) != isOn { CA.setUInt32(device, silence, isOn ? 1 : 0) } }

    /// Whatever may change.
    static func addresses(_ device: AudioObjectID) -> [AudioObjectPropertyAddress] { [slider, silence].filter { CA.has(device, $0) } + DeviceVolume.addresses(device) }
}
