// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Remembers what a device was doing when it dropped off, so that a short loss of connection (AirPods often
/// disappear for a second) changes nothing: source, "Sound" switch and volume come back exactly as they were.
struct ConnectionMemory {
    static let window: TimeInterval = 120
    /// A volume the device reports this close to the loss belongs to its disconnection, not to a hand.
    static let volumeNoise: TimeInterval = 1.5

    struct State: Equatable {
        var soundOn: Bool
        var volume: Double
        var hasOwnVolume: Bool
        var source: SourceSelection

        init(_ d: DeviceSettings) {
            soundOn = d.soundOn
            volume = d.volume
            hasOwnVolume = d.hasOwnVolume
            source = d.source
        }
    }

    private struct Dropped { var state: State; let at: Date }
    private var dropped: [String: Dropped] = [:]
    private var turns: [String: (volume: Double, isOwn: Bool, at: Date)] = [:]

    /// The volume has changed on the device itself: a hand, or the driver. "volume" and "isOwn" are what was before.
    mutating func turned(_ address: String, volume: Double, isOwn: Bool, at now: Date) {
        // of a burst of changes the first "before" counts
        if let first = turns[address], now.timeIntervalSince(first.at) < Self.volumeNoise {
            turns[address]?.at = now
        } else {
            turns[address] = (volume, isOwn, now)
        }
    }

    /// The device is gone. Returns the state to keep in the settings.
    @discardableResult
    mutating func lost(_ address: String, _ d: DeviceSettings, at now: Date) -> State {
        var s = State(d)
        if let turn = turns.removeValue(forKey: address), now.timeIntervalSince(turn.at) < Self.volumeNoise { (s.volume, s.hasOwnVolume) = (turn.volume, turn.isOwn) }
        dropped[address] = Dropped(state: s, at: now)
        return s
    }

    /// The user changed the device while it was away: that is what it comes back with.
    mutating func changedWhileAway(_ address: String, _ d: DeviceSettings) {
        guard let x = dropped[address] else { return }
        dropped[address] = Dropped(state: State(d), at: x.at)
    }

    /// The device is back: its state if it was away for a short time, nil when it counts as a new connection.
    mutating func returned(_ address: String, at now: Date) -> State? {
        turns[address] = nil
        guard let x = dropped.removeValue(forKey: address) else { return nil }
        let away = now.timeIntervalSince(x.at)
        return away >= 0 && away <= Self.window ? x.state : nil
    }

    mutating func forgetAll() {
        dropped.removeAll()
        turns.removeAll()
    }
}

extension DeviceSettings {
    /// What the device starts with after it connected: exactly its earlier state after a short loss, otherwise with its sound on.
    mutating func applyConnected(restoring state: ConnectionMemory.State?) {
        guard let state else { return soundOn = true }
        (soundOn, source, volume, hasOwnVolume) = (state.soundOn, state.source, state.volume, state.hasOwnVolume)
    }
}
