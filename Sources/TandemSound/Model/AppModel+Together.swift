// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// What two people need and no player has: to talk, to fall asleep, to hear the same moment.
extension AppModel {
    /// How much of the usual sound reaches a device just now. The ear takes a square for an even way down.
    func presence(_ address: String) -> Double {
        let left = sleepTimers[address]?.presence() ?? 1
        return talkLevel * left * left
    }

    // MARK: Everybody here

    /// Who listens together: those of the last time, before the first time the first two in the order of the cards.
    var couple: [String] {
        let known = knownDevices.filter { !$0.hidden && bluetooth.device($0.address) != nil }.map(\.address)
        let usual = settings.together.usual.filter(known.contains)
        return usual.count > 1 ? usual : known.count > 1 ? Array(known.prefix(2)) : []
    }

    /// One press, and all of them are connected. Another one at the end of the evening, and they are free again.
    func gather() {
        for address in couple where !bluetooth.pending.contains(address) && !activeDevices.contains(where: { $0.address == address }) { setConnected(address, true) }
    }

    func release() { for address in couple where activeDevices.contains(where: { $0.address == address }) { setConnected(address, false) } }

    // MARK: Talking

    /// What is left of the volume during a talk.
    private static let talkVolume = 0.15

    /// Everybody's sound goes down, and comes back just as it was.
    func setTalking(_ on: Bool) {
        guard on != isTalking else { return }
        isTalking = on
        journal(.info, on ? J("Talk: the sound is turned down") : J("Talk: the sound is back"))
        let goal = on ? Self.talkVolume : 1, start = talkLevel
        var step = 0
        talkRamp?.invalidate()
        // A third of a second is quick and still does not feel like a cut.
        talkRamp = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            step += 1
            self.talkLevel = step >= 8 ? goal : start + (goal - start) * Double(step) / 8
            if step >= 8 { timer.invalidate() }
            self.applyAllVolumes()
        }
    }

    // MARK: Falling asleep

    /// After so many minutes this pair goes silent. Nil: the timer is off. Whoever it has silenced hears again.
    func setSleepTimer(_ address: String, _ minutes: Int?) {
        let isSilent = sleepTimers[address]?.isOver() == true
        if let minutes {
            sleepTimers[address] = SleepTimer(minutes: minutes)
            journal(.info, J("Sleep timer: %@ goes silent in %d min", name(address), minutes))
        } else {
            guard sleepTimers.removeValue(forKey: address) != nil else { return }
            journal(.info, J("Sleep timer: off (%@)", name(address)))
        }
        if isSilent, !deviceSettings(address).soundOn { update(address) { $0.soundOn = true } }
        applyAllVolumes()
        watchSleepTimers()
    }

    /// A timer that has done its work waits, silent, until the sound is switched on again: that is how the card knows why it is quiet.
    private func watchSleepTimers() {
        sleepClock?.invalidate()
        sleepClock = nil
        guard sleepTimers.values.contains(where: { !$0.isOver() }) else { return }
        let clock = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.sleepTimersTick() }
        clock.tolerance = 0.1
        RunLoop.main.add(clock, forMode: .common)
        sleepClock = clock
    }

    private func sleepTimersTick() {
        if sleepTimers.values.contains(where: { $0.left() < SleepTimer.fading }) { applyAllVolumes() }
        for address in sleepTimers.filter({ $0.value.isOver() }).keys where deviceSettings(address).soundOn {
            // Whoever is not here at the end begins the next time as usual.
            guard activeDevices.contains(where: { $0.address == address }) else { sleepTimers[address] = nil; continue }
            update(address) { $0.soundOn = false }
            journal(.info, J("Sleep timer: %@ is silent", name(address)))
        }
        if sleepTimers.values.allSatisfy({ $0.isOver() }) { watchSleepTimers() }
    }

    /// Before the app quits: nobody talks and nobody sleeps any more.
    func everybodyIsHere() {
        talkRamp?.invalidate()
        sleepClock?.invalidate()
        sleepClock = nil
        talkLevel = 1
        isTalking = false
        sleepTimers.removeAll()
    }

    // MARK: The same moment

    /// Headphones of different makers are late by different amounts. The quick ones wait, and everybody laughs at once.
    func lineUp() {
        var new: [String: Double] = [:]
        if settings.together.inSync {
            new = Together.waits(activeDevices.compactMap { device in
                let own = deviceSettings(device.address)
                guard own.soundOn, let route = routing.routes[device.address], route.isRunning else { return nil }
                return .init(address: device.address, source: own.source, latency: route.latency + own.delayMs)
            }, now: syncDelay)
        }
        guard new != syncDelay else { return }
        syncDelay = new
        for (address, wait) in new { journal(.route, J("In sync: %@ waits %d ms", name(address), Int(wait))) }
        applyAllVolumes()
    }

    // MARK: Scenes

    /// Programs that play now and may go to somebody.
    var playing: [String] {
        let exceptions = Set(settings.programs.exceptions.map(\.key))
        return programs.filter { $0.isPlaying && !exceptions.contains($0.id) }.map(\.id)
    }

    /// A second press puts everything back as it was before.
    func toggleScene(_ scene: TogetherScene) {
        let isOn = settings.together.scene == scene, addresses = activeDevices.map(\.address)
        settings.play(isOn ? nil : scene, for: addresses, shares: Together.share(playing, among: addresses))
        journal(.info, isOn ? J("Scene: everything is as before") : J("Scene: %@", scene.title))
    }
}

extension TogetherScene {
    var title: String {
        switch self {
        case .movie: return L("Movie for two")
        case .own: return L("To each their own")
        case .night: return L("Night show")
        }
    }

    var note: String {
        switch self {
        case .movie: return L("One sound for both, voices in front")
        case .own: return L("Whatever plays now, one app for each")
        case .night: return L("Loud is quieter, quiet is louder")
        }
    }

    var symbol: String {
        switch self {
        case .movie: return "popcorn"
        case .own: return "arrow.triangle.branch"
        case .night: return "moon.stars"
        }
    }
}
