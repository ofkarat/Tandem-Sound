// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation

// Who is how loud. There is one volume for everybody, and it is that of the Mac: its keys and its menu bar turn the headphones.
// Whoever wants it otherwise has a volume of their own.

extension AppSettings {
    /// Somebody alone has nobody to be different from.
    func hasOwnVolume(_ address: String, among here: [String]) -> Bool { here.count > 1 && devices[address]?.hasOwnVolume == true }

    /// The limit of the headphones, or of all.
    func limit(_ address: String) -> Double {
        let own = devices[address]?.maxVolume ?? 1
        return own < 0.999 ? own : sound.boost.maxVolume
    }

    /// How loud somebody hears it.
    func volume(_ address: String, among here: [String]) -> Double {
        min(max(hasOwnVolume(address, among: here) ? devices[address]?.volume ?? masterVolume : masterVolume, 0), limit(address))
    }

    /// Above the highest limit nobody would hear a difference.
    func ceiling(among here: [String]) -> Double { here.filter { !hasOwnVolume($0, among: here) }.map(limit).max() ?? sound.boost.maxVolume }

    /// The first moment: macOS has played for somebody already, and they are not to notice who does it from now on. Whoever leaves the output of the Mac
    /// to macOS has its keys turn the headphones themselves, also when they are silent.
    mutating func listened(_ address: String, _ now: Loudness, among here: [String]) {
        devices[address]?.volume = now.volume
        listenersChanged(from: [], to: here, back: [address])
        masterMuted = now.isMuted && system.unrouted != .dontTouch
    }

    /// Who goes on listening when Tandem Sound is gone, out of those who hear something from it. macOS itself plays for one pair only: for somebody who
    /// hears everything, or else for the first one. Silence stays silence: whoever has fallen asleep over a movie is not to be woken up by the end of it.
    func heir(among heard: [String]) -> (address: String, isSilent: Bool)? {
        let listening = heard.filter { devices[$0]?.soundOn == true }
        guard let address = listening.first(where: { devices[$0]?.source == .allMac }) ?? listening.first ?? heard.first else { return nil }
        return (address, masterMuted || listening.isEmpty)
    }

    /// The switch changes nothing by itself. Whoever goes back to the others has the volume of the others; with nobody there, they bring theirs.
    mutating func setOwnVolume(_ isOn: Bool, of address: String, among here: [String]) {
        guard var own = devices[address], own.hasOwnVolume != isOn else { return }
        if isOn { own.volume = volume(address, among: here) } else if !here.contains(where: { $0 != address && !hasOwnVolume($0, among: here) }) { masterVolume = own.volume }
        own.hasOwnVolume = isOn
        devices[address] = own
    }

    /// Somebody comes or goes. Whoever listens on hears no difference. "back": they were lost for a moment only.
    mutating func listenersChanged(from old: [String], to new: [String], back: Set<String> = []) {
        // Everybody takes along what they have heard: that is how loud it is the next time.
        for address in old where !hasOwnVolume(address, among: old) {
            let heard = volume(address, among: old)
            devices[address]?.volume = heard
        }
        for address in new where !old.contains(address) && !back.contains(address) {
            guard let start = devices[address]?.startVolume else { continue }
            let level = min(start, limit(address))
            devices[address]?.volume = level
            // It was chosen for them, not for those who are here already.
            if new.count > 1 { devices[address]?.hasOwnVolume = true }
        }
        // Whoever had the volume of everybody and has it still, keeps it. Otherwise it is that of the newcomer, of several the quietest.
        if old.isEmpty, back.isEmpty, !new.isEmpty { masterMuted = false }
        guard !old.contains(where: { new.contains($0) && !hasOwnVolume($0, among: old) && !hasOwnVolume($0, among: new) }) else { return }
        if let quietest = new.filter({ !hasOwnVolume($0, among: new) }).compactMap({ devices[$0]?.volume }).min() { masterVolume = quietest }
    }
}

extension AppModel {
    var here: [String] { activeDevices.map(\.address) }

    /// Those who have the volume of everybody.
    var followers: [String] {
        let here = here
        return here.filter { !settings.hasOwnVolume($0, among: here) }
    }

    /// Somebody hears something, or will in a moment, with the volume of everybody.
    var isShared: Bool { followers.contains(where: routing.wants) }

    /// It comes out of their headphones already.
    var isHeard: Bool { followers.contains { routing.wants($0) && routing.route($0)?.isRunning == true } }

    /// Nobody is left whom the volume of everybody would reach.
    var isEverybodyOnTheirOwn: Bool { !here.isEmpty && followers.isEmpty }

    /// What the slider for everybody shows: the volume of the Mac, whoever has it now.
    var everybody: Loudness {
        let common = Loudness(volume: settings.masterVolume, isMuted: settings.masterMuted)
        guard !isShared, let mac = macLoudness else { return common }
        return Loudness(volume: mac.volume, isMuted: here.isEmpty ? mac.isMuted : settings.masterMuted)
    }

    /// Where that slider ends: the Mac itself does not go beyond 100%.
    var highestForEverybody: Double { isShared || macLoudness == nil ? maxVolume : 1 }

    /// As with the slider of the Mac: whoever turns it up while everything is silent wants to hear something.
    func setEverybodysVolume(_ volume: Double) {
        if volume > 0, everybody.isMuted { setEverybodysSilence(false) }
        turnEverybody(volume)
    }

    private func turnEverybody(_ volume: Double) {
        if isShared || macLoudness == nil { settings.masterVolume = min(max(volume, 0), settings.ceiling(among: here)) } else { turnMac { $0.volume = volume } }
    }

    /// Silence for all who listen, whatever volume they have. With nobody here it is the Mac that falls silent.
    func setEverybodysSilence(_ isOn: Bool) { if here.isEmpty, macLoudness != nil { turnMac { $0.isMuted = isOn } } else { settings.masterMuted = isOn } }

    /// One press of a shortcut.
    func nudgeEverybody(_ change: Double) {
        let now = everybody
        if now.isMuted, change > 0 { setEverybodysSilence(false) }
        turnEverybody(now.volume + change)
    }

    func setOwnVolume(_ address: String, _ isOn: Bool) { settings.setOwnVolume(isOn, of: address, among: here) }

    /// The slider on a card.
    func setVolume(_ address: String, _ volume: Double) { update(address) { $0.volume = min(max(volume, 0), settings.limit(address)) } }

    // MARK: To the ears

    func applyAllVolumes() {
        let here = here
        for device in activeDevices {
            knobs[device.output.id]?.turn(Loudness(volume: min(settings.volume(device.address, among: here), 1)))
            routing.setParams(device.address, engineParams(for: device))
        }
        if routing.wants("system") { routing.setParams("system", systemRouteParams()) }
        shareMacVolume()
    }

    /// What is left to do for the route once the headphones have done their part.
    func gain(_ device: ActiveDevice) -> Float {
        let volume = settings.volume(device.address, among: here)
        // A talk and somebody's sleep leave the volume of the headphones themselves alone.
        let presence = Float(presence(device.address))
        if device.hasHardwareVolume { return Float(max(volume, 1)) * presence }
        return Float(volume <= 1 ? volume * volume : volume) * presence
    }

    // MARK: The volume in the headphones

    /// AirPods answer to every change, sometimes a second later.
    private static let echo: TimeInterval = 1.5

    func watchKnobs() {
        let turnable = activeDevices.filter(\.hasHardwareVolume)
        for old in knobs.keys where !turnable.contains(where: { $0.output.id == old }) {
            knobListeners.remove(object: old)
            knobs[old] = nil
        }
        for device in turnable where knobs[device.output.id] == nil {
            let id = device.output.id, settled = (connectedAt[device.address] ?? .distantPast).addingTimeInterval(2)
            let knob = Knob(step: 0.01, echo: Self.echo, settled: settled, isBluetooth: true, read: { DeviceVolume.get(id).map { Loudness(volume: Double($0)) } }, write: { DeviceVolume.set(id, Float($0.volume)) })
            knob.onTurn = { [weak self] new, old in self?.turned(device, new.volume, before: old.volume) }
            knobs[id] = knob
            for address in DeviceVolume.addresses(id) { knobListeners.add(id, address) { [weak knob] in knob?.changed() } }
        }
    }

    /// Somebody has turned the volume on the headphones themselves.
    private func turned(_ device: ActiveDevice, _ volume: Double, before: Double) {
        let address = device.address, here = here
        // Whoever does so while the sound fades away, or after it, is not asleep.
        if let timer = sleepTimers[address], timer.left() < SleepTimer.fading {
            setSleepTimer(address, nil)
            setSoundOn(address, true)
        }
        memory.turned(address, volume: before, isOwn: settings.devices[address]?.hasOwnVolume == true, at: Date())
        if settings.hasOwnVolume(address, among: here) { setVolume(address, volume) } else if here.count == 1 || device.output.uid == deviceMonitor.defaultOutput?.uid { settings.masterVolume = min(volume, settings.ceiling(among: here)) } else {
            // They have turned their own ears, not those of the others.
            var new = settings
            new.setOwnVolume(true, of: address, among: here)
            new.devices[address]?.volume = min(volume, settings.limit(address))
            settings = new
            journal(.info, J("%@ has a volume of its own now: it was turned on the headphones", name(address)))
        }
        // Above the limit it goes back at once.
        applyAllVolumes()
    }

    // MARK: The volume of the Mac

    func setUpMacVolume() {
        macVolume.onLend = { [weak self] uid, own in self?.systemGuard?.lend(uid, own) }
        followOutput()
    }

    /// The keys turn the output the Mac plays on, whichever it is.
    func followOutput() {
        let output = deviceMonitor.defaultOutput
        // Headphones with a card tell about their volume themselves.
        guard let output, !activeDevices.contains(where: { $0.output.uid == output.uid }), OutputLoudness.canTurn(output.id) else {
            macListeners.removeAll()
            macVolume.move(to: nil)
            return showMacVolume()
        }
        let id = output.id, key = "\(id) " + outputKey(output)
        guard macVolume.output?.key != key else { return }
        macListeners.removeAll()
        let isFar = output.isBluetooth
        let knob = Knob(step: isFar ? 0.01 : 0.004, echo: isFar ? Self.echo : 0.25, isBluetooth: isFar, read: { OutputLoudness.read(id) }, write: { OutputLoudness.write(id, $0) })
        knob.onTurn = { [weak self] new, old in self?.turnedOnMac(new, before: old) }
        macVolume.move(to: .init(uid: output.uid, key: key, knob: knob))
        for address in OutputLoudness.addresses(id) {
            macListeners.add(id, address) { [weak self] in
                self?.followOutput()
                self?.macVolume.output?.knob.changed()
            }
        }
        showMacVolume()
    }

    /// Written down all the time: after a crash it is too late to ask. True: their headphones play what macOS will play there.
    @discardableResult
    func nameHeir() -> Bool {
        // Without a volume of its own a pair would be as loud as can be all of a sudden.
        let heard = activeDevices.filter { $0.hasHardwareVolume && routing.wants($0.address) }
        guard let heir = settings.heir(among: heard.map(\.address)), let device = heard.first(where: { $0.address == heir.address }), !heir.isSilent || OutputLoudness.canSilence(device.output.id) else {
            systemGuard?.name(heir: nil)
            return false
        }
        systemGuard?.name(heir: .init(uid: device.output.uid, isSilent: heir.isSilent))
        return routing.route(heir.address)?.isRunning == true
    }

    /// While somebody listens, the volume of the Mac is that of everybody. It changes hands only when the sound comes out of the headphones already
    /// and goes back before it comes out of the Mac again: nobody around is to notice anything.
    func shareMacVolume() {
        nameHeir()
        guard isHeard else { return keepMacVolume() }
        if !macVolume.isLent, let own = macVolume.now {
            // What other apps play on the Mac itself does not become louder than it was.
            let volume = hearsAll || own.isSilent ? settings.masterVolume : min(settings.masterVolume, own.volume)
            macVolume.lend(Loudness(volume: volume, isMuted: settings.masterMuted))
            journal(.info, J("The volume of the Mac turns the headphones now (%@)", deviceMonitor.defaultOutput?.name ?? ""))
            if volume < settings.masterVolume { settings.masterVolume = volume }
            // Whoever had silenced the Mac does not want to hear it now either.
            if own.isSilent { scheduleReroute() }
        } else { macVolume.turn(Loudness(volume: settings.masterVolume, isMuted: settings.masterMuted)) }
        showMacVolume()
    }

    /// Nobody listens: the Mac is as loud as it was.
    func keepMacVolume() {
        guard let own = macVolume.own else { return }
        macVolume.giveBack()
        journal(.info, J("The volume of the Mac is as before (%@)", deviceMonitor.defaultOutput?.name ?? ""))
        if own.isSilent { scheduleReroute() }
        showMacVolume()
    }

    /// Somebody hears everything the Mac plays, so nothing comes out of the Mac itself.
    var hearsAll: Bool { here.contains { deviceSettings($0).source == .allMac } }

    /// The keys, the menu bar, Control Center or another app.
    private func turnedOnMac(_ new: Loudness, before: Loudness) {
        var now = settings
        if !here.isEmpty, new.isMuted != before.isMuted { now.masterMuted = new.isMuted }
        // The Mac ends at 100%. Whoever is louder than that stays so.
        if macVolume.isLent, new.volume != before.volume, new.volume < 0.999 || now.masterVolume < 1 { now.masterVolume = min(new.volume, now.ceiling(among: here)) }
        settings = now
        // Above the limit of the headphones it goes back at once.
        applyAllVolumes()
        showMacVolume()
    }

    private func turnMac(_ change: (inout Loudness) -> Void) {
        guard var new = macVolume.now else { return }
        change(&new)
        macVolume.turn(new)
        showMacVolume()
    }

    private func showMacVolume() { if macLoudness != macVolume.now { macLoudness = macVolume.now } }
}
