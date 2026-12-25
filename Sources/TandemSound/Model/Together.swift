// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The rules for two, apart from the sound itself, so that the tests can go through them.
enum Together {
    /// What one pair of headphones hears.
    struct Listener: Equatable {
        let address: String
        let source: SourceSelection
        /// From the program to the ear, without anything added here.
        let latency: Double
    }

    /// How long each one waits for the slowest among those who hear the same. Whoever hears something of their own waits for nobody.
    /// "now": the waits in force. A difference nobody can hear is no reason to touch the sound.
    static func waits(_ listeners: [Listener], now: [String: Double] = [:]) -> [String: Double] {
        var waits: [String: Double] = [:]
        for listener in listeners {
            let same = listeners.filter { $0.source == listener.source && $0.source != .nothing }
            guard same.count > 1, let slowest = same.map(\.latency).max() else { continue }
            let wait = min((slowest - listener.latency).rounded(), 400)
            if let old = now[listener.address], abs(old - wait) < 12 { waits[listener.address] = old } else if wait >= 12 { waits[listener.address] = wait }
        }
        return waits
    }

    /// "To each their own": the programs that play now, one for each, in the order of the cards. Whoever is left without one keeps what they hear.
    static func share(_ playing: [String], among addresses: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: zip(addresses, playing).map { ($0, $1) })
    }
}

/// One pair goes silent by itself after so many minutes. The other one plays on.
struct SleepTimer: Equatable {
    static let minutes = [5, 10, 15, 30, 45, 60]
    /// The last seconds, in which the sound fades away: a sudden silence wakes people up.
    static let fading: TimeInterval = 60

    let end: Date

    init(end: Date) { self.end = end }
    init(minutes: Int, from now: Date = Date()) { end = now.addingTimeInterval(Double(minutes) * 60) }

    func left(_ now: Date = Date()) -> TimeInterval { max(0, end.timeIntervalSince(now)) }
    func isOver(_ now: Date = Date()) -> Bool { left(now) <= 0 }

    /// How much of the sound there still is, from 1 to 0.
    func presence(_ now: Date = Date()) -> Double {
        let part = min(left(now) / Self.fading, 1)
        return part * part * (3 - 2 * part)
    }
}

extension AppSettings {
    /// Sets the headphones for an evening. Nil: they are as before. "shares": who gets which program.
    mutating func play(_ scene: TogetherScene?, for addresses: [String], shares: [String: String] = [:]) {
        // From one scene to another: what was there before the first one counts.
        for (address, old) in together.before {
            devices[address]?.source = old.source
            devices[address]?.eq = old.eq
            devices[address]?.nightMode = old.nightMode
        }
        (together.scene, together.before) = (scene, [:])
        guard let scene else { return }
        for address in addresses {
            guard var own = devices[address] else { continue }
            together.before[address] = BeforeScene(source: own.source, eq: own.eq, nightMode: own.nightMode)
            switch scene {
            case .movie: (own.source, own.eq.presetID) = (.allMac, "vocalBooster")
            case .own: if let program = shares[address] { own.source = .apps([program]) }
            case .night: own.nightMode = true
            }
            devices[address] = own
        }
    }
}

/// Everything about the headphones set for an evening with one button.
enum TogetherScene: String, Codable, CaseIterable, Identifiable {
    /// The same for everybody, voices in front.
    case movie
    /// Each program goes to somebody else.
    case own
    /// Loud things quieter, quiet things louder.
    case night
    var id: String { rawValue }
}
