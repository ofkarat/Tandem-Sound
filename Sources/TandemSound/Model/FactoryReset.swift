// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// "Reset everything": all that can be chosen is as on the first day again. The sound goes on.
@MainActor
enum FactoryReset {
    /// Without a change there is nothing to reset.
    static func isNeeded(_ settings: Settings, _ updates: UpdateController, _ model: AppModel, opensAtLogin: Bool) -> Bool {
        settings.isChanged || model.settings.isChanged || !updates.isAutomatic || opensAtLogin
    }

    static func run(_ settings: Settings, _ updates: UpdateController, _ model: AppModel, defaults: UserDefaults = AppPaths.defaults) {
        settings.reset()
        model.resetSettings()
        WindowPlaces.forget(defaults)
        updates.isAutomatic = true
        if LoginItem.isOn { LoginItem.set(false) }
        journal(J("All settings are as on the first day"))
    }
}

extension AppSettings {
    /// Something that "Reset" would put back. What is turned and chosen while listening (the volume, what plays, the evening) is no setting,
    /// and the color, the kind and the place of the headphones are a matter of taste.
    var isChanged: Bool {
        var now = self
        let usual = AppSettings()
        // An evening lends the headphones a sound of its own.
        for (address, before) in together.before {
            now.devices[address]?.eq = before.eq
            now.devices[address]?.nightMode = before.nightMode
        }
        (now.together.scene, now.together.before, now.together.usual) = (nil, [:], [])
        (now.masterVolume, now.masterMuted, now.programs.volumes) = (usual.masterVolume, usual.masterMuted, [:])
        now.devices = now.devices.filter(\.value.isChanged)
        now.macEQ.outputs = now.macEQ.outputs.filter { $0.value.presetID != EQSetting.off.presetID }
        // What the app writes down for itself.
        (now.macEQ.outputNames, now.sound.autoBufferFrames, now.programs.knownNames) = ([:], [:], [:])
        return now != usual
    }
}

private extension DeviceSettings {
    var isChanged: Bool {
        var usual = DeviceSettings(address: address)
        (usual.lastKnownName, usual.color, usual.model, usual.kind, usual.icon, usual.order) = (lastKnownName, color, model, kind, icon, order)
        (usual.soundOn, usual.hasOwnVolume, usual.volume, usual.source) = (soundOn, hasOwnVolume, volume, source)
        // Sliders that were moved once are kept, but nobody hears them.
        if eq.presetID == usual.eq.presetID { usual.eq = eq }
        return self != usual
    }
}
