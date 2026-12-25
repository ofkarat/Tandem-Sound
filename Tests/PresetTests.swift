// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The list as Apple's players have it. Its order, the names and the values never change.
private let list = """
off | Flat | 0 0 0 0 0 0 0 0 0 0
acoustic | Acoustic | 5 4.9 3.95 1.05 2.15 1.75 3.5 4.1 3.55 2.15
classical | Classical | 4.75 3.75 3 2.5 -1.5 -1.5 0 2.25 3.25 3.75
dance | Dance | 3.57 6.55 4.99 0 1.92 3.65 5.15 4.54 3.59 0
deep | Deep | 4.95 3.55 1.75 1 2.85 2.5 1.45 -2.15 -3.55 -4.6
electronic | Electronic | 4.25 3.8 1.2 0 -2.15 2.25 0.85 1.25 3.95 4.8
hipHop | Hip-Hop | 5 4.25 1.5 3 -1 -1 1.5 -0.5 2 3
bassBooster | Bass Booster | 5.5 4.25 3.5 2.5 1.25 0 0 0 0 0
trebleBooster | Treble Booster | 0 0 0 0 0 1.25 2.5 3.5 4.25 5.5
vocalBooster | Vocal Booster | -1.5 -3 -3 1.5 3.75 3.75 3 1.5 0 -1.5
jazz | Jazz | 4 3 1.5 2.25 -1.5 -1.5 0 1.5 3 3.75
latin | Latin | 4.5 3 0 0 -1.5 -1.5 -1.5 0 3 4.5
loudness | Loudness | 6 4 0 0 -2 0 -1 -5 5 1
lounge | Lounge | -3 -1.5 -0.5 1.5 4 2.5 0 -1.5 2 1
piano | Piano | 3 2 0 2.5 3 1.5 3.5 4.5 3 3.5
pop | Pop | -1.5 -1 0 2 4 4 2 0 -1 -1.5
rnb | R&B | 2.62 6.92 5.65 1.33 -2.19 -1.5 2.32 2.65 3 3.75
bassReducer | Bass Reducer | -5.5 -4.25 -3.5 -2.5 -1.25 0 0 0 0 0
trebleReducer | Treble Reducer | 0 0 0 0 0 -1.25 -2.5 -3.5 -4.25 -5.5
rock | Rock | 5 4 3 1.5 -0.5 -1 0.5 2.5 3.5 4.5
smallSpeakers | Small Speakers | 5.5 4.25 3.5 2.5 1.25 0 -1.25 -2.5 -3.5 -4.25
spokenWord | Spoken Word | -3.46 -0.47 0 0.69 3.46 4.61 4.84 4.28 2.54 0
"""

@MainActor func presetTests() {
    let model = AppModel.shared, mine = EQTarget.device("a"), other = EQTarget.device("b"), speakers = EQTarget.output("speakers")
    defer { model.setSettingsQuietly(AppSettings()); Loc.apply(.system) }
    @MainActor func fresh() {
        var settings = AppSettings()
        for address in ["a", "b"] { settings.devices[address] = DeviceSettings(address: address) }
        model.setSettingsQuietly(settings)
        Loc.apply(.en)
    }
    @MainActor func sliders(_ target: EQTarget) -> [Double] { model.gains(model.eqSetting(target)) }
    @MainActor func name(_ target: EQTarget) -> String { model.soundName(model.eqSetting(target)) }
    let rock = EQ.builtIn("rock")!.gains

    check("22 presets with the usual names, values and order") {
        let rows = list.split(separator: "\n").map { $0.components(separatedBy: " | ") }
        equal(EQ.builtIn.map(\.id), rows.map { $0[0] }); equal(EQ.builtIn.map(\.name), rows.map { $0[1] })
        for (preset, row) in zip(EQ.builtIn, rows) { equal(preset.gains, row[2].split(separator: " ").map { Double($0)! }, preset.id) }
    }
    check("a preset moves the sliders to its places; whoever moves one of them sets the sound by hand") {
        fresh()
        equal(name(mine), "Flat"); equal(sliders(mine), EQ.flat)
        model.choosePreset("rock", for: mine); equal(name(mine), "Rock"); equal(sliders(mine), rock); equal(sliders(other), EQ.flat, "only here")
        model.setBand(4, 3, for: mine)
        equal(name(mine), "Manual"); equal(sliders(mine), rock.enumerated().map { $0 == 4 ? 3 : $1 }, "the others stay where the preset had them")
        model.setBand(0, 99, for: mine); equal(sliders(mine)[0], 12, "never beyond the end")
    }
    check("the sliders moved by hand wait while a preset plays") {
        fresh()
        model.setBand(2, -4, for: mine)
        let own = sliders(mine)
        model.choosePreset("jazz", for: mine); model.choosePreset("off", for: mine); equal(sliders(mine), EQ.flat)
        model.chooseManual(mine); equal(sliders(mine), own); equal(name(mine), "Manual")
        model.choosePreset("rock", for: other); model.chooseManual(other); equal(sliders(other), rock, "the first time they begin with what plays")
    }
    check("the speakers of the Mac have a sound of their own") {
        fresh()
        model.choosePreset("dance", for: speakers)
        equal(name(speakers), "Dance"); equal(name(mine), "Flat"); equal(model.settings.macEQ.outputs["speakers"]?.presetID, "dance")
    }
    check("the sliders under a name: the same name again takes its place, that of a ready-made one never does") {
        fresh()
        model.setBand(0, 6, for: mine); model.savePreset(from: mine, name: "Evening")
        equal(name(mine), "Evening"); equal(model.settings.sound.customPresets.map(\.name), ["Evening"])
        model.setBand(0, 3, for: mine); model.savePreset(from: mine, name: "evening")
        equal(model.settings.sound.customPresets.count, 1); equal(model.settings.sound.customPresets[0].gains[0], 3); equal(name(mine), "Evening")
        model.setBand(1, 3, for: mine); model.savePreset(from: mine, name: "Rock")
        equal(name(mine), "Rock 2"); equal(EQ.builtIn("rock")?.gains, rock)
        let evening = model.settings.sound.customPresets[0].id
        model.renamePreset(evening, to: "Rock"); equal(model.settings.sound.customPresets[0].name, "Rock 3")
        model.renamePreset(evening, to: "Morning"); equal(model.settings.sound.customPresets[0].name, "Morning")
        model.renamePreset("rock", to: "Mine"); equal(EQ.builtIn("rock")?.name, "Rock")
    }
    check("whoever listens with a preset that is deleted goes on with the same sound") {
        fresh()
        model.setBand(3, 5, for: mine); model.savePreset(from: mine, name: "Evening")
        let id = model.eqSetting(mine).presetID, sound = sliders(mine)
        model.choosePreset(id, for: other); model.choosePreset(id, for: speakers)
        model.deletePreset(id)
        for target in [mine, other, speakers] { equal(name(target), "Manual"); equal(sliders(target), sound) }
        equal(model.settings.sound.customPresets, []); model.deletePreset("rock"); expect(EQ.builtIn("rock") != nil)
    }
    check("a preset of an earlier version leads to the one that sounds most like it") {
        func chosen(_ id: String) throws -> String { try JSONDecoder().decode(EQSetting.self, from: Data(#"{"presetID":"\#(id)","customGains":[1,2]}"#.utf8)).presetID }
        for (old, new) in ["movieDialogue": "vocalBooster", "toneMegaBass": "bassBooster", "metal": "rock", "voicePodcast": "vocalBooster", "games": "spokenWord", "bass": "bassBooster", "rock": "rock", "user-1": "user-1", "custom": "custom"] { equal(try chosen(old), new) }
        equal(try JSONDecoder().decode(EQSetting.self, from: Data(#"{"presetID":"custom","customGains":[1,2]}"#.utf8)).manual, EQ.normalized([1, 2]))
    }
}
