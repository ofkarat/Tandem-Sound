// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// Shortcuts that work in every app.
struct KeysDrawer: View {
    @ObservedObject var model: AppModel
    let notices: Notices

    var body: some View {
        let keeper = KeyKeeper(model: model, notices: notices), keys = model.settings.keys
        Drawer(title: L("Keys"), note: L("They work in every app"), hasSigns: true) {
            ToggleRow(L("Keyboard shortcuts"), isOn: $model.settings.keys.isOn)
            Group {
                Divide()
                SettingsRow(title: L("The beginning of all shortcuts"), note: L("Hold these keys and press your own. This way shortcuts work even where you type")) {
                    RowEnd(signs: [.reset(isReady: keys.keyStart != .standard) { keeper.setStart(.standard) }]) {
                        KeyStartField(start: keys.keyStart, choose: keeper.setStart) { notices.show(L("Two keys at least, and one of them ⌃ or ⌘"), isTrouble: true) }
                    }
                }
                ForEach(HotkeyAction.allCases) { action in
                    Divide()
                    KeyRow(action: action, model: model, keeper: keeper)
                }
                Divide()
                SettingsRow(title: L("All keys as they were")) { RowEnd(L("Default"), isReady: keeper.isChanged) { keeper.reset() } }
            }
            .disabled(!keys.isOn)
        }
    }
}

/// Everything that works well as it is, for those who want it otherwise.
struct TuningDrawer: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Drawer(title: L("Fine-tuning"), note: L("Everything works well as it is. But if your ears insist…"), hasSigns: true) {
            choice(L("Louder than 100%"), L("For quiet movies. It never crackles"), [(BoostLimit.off, L("No")), (.p150, Fmt.percent(150)), (.p200, Fmt.percent(200))], $model.settings.sound.boost)
            Divide()
            ToggleRow(L("Laugh at the same moment"), L("Quicker headphones wait for the slower ones"), isOn: Binding(get: { model.settings.together.inSync }, set: { model.settings.together.inSync = $0; model.lineUp() }))
            Divide()
            choice(L("Buffer"), L("“By itself” finds the shortest delay without dropouts for every pair"), [(BufferMode.auto, L("By itself")), (.lowLatency, L("Shortest delay")), (.balanced, L("In between")), (.stable, L("Most stable"))], $model.settings.sound.bufferMode)
            Divide()
            choice(L("Apps nobody listens to"), nil, [(UnroutedMode.builtInSpeakers, L("Speakers of the Mac")), (.silence, L("Silence")), (.dontTouch, L("As macOS likes"))], $model.settings.system.unrouted)
            Divide()
            ToggleRow(L("Keep the microphone of the Mac"), L("With the microphone of the headphones the music sounds like a telephone"), isOn: $model.settings.system.keepBuiltInMic)
            Divide()
            SettingsRow(title: L("Apps I do not touch"), note: L("They always play where the Mac itself plays")) { RowEnd { adding } }
            ForEach(model.settings.programs.exceptions) { program in
                Divide()
                SettingsRow(title: program.name, sign: { ProgramIcon(image: model.programImage(program.key)) }) { RowSign(symbol: "xmark", title: L("Remove")) { model.removeException(program.key) } }
            }
            Divide()
            SettingsRow(title: L("Start the sound anew"), note: L("If something is silent that should not be")) { RowEnd(L("Start anew")) { model.restartEngine() } }
        }
    }

    private func choice<Value: Hashable>(_ title: String, _ note: String?, _ choices: [(value: Value, title: String)], _ selection: Binding<Value>) -> some View {
        SettingsRow(title: title, note: note) { RowEnd { PopUp(label: title, choices: choices, selection: selection) } }
    }

    /// Lists the programs to choose one from.
    private var adding: some View {
        let choices = model.programChoices.filter { program in !model.settings.programs.exceptions.contains { $0.key == program.key } }
        return Menu {
            if choices.isEmpty { Text(verbatim: L("Nothing found")) }
            ForEach(choices) { program in
                Button { model.addException(program) } label: { Label { Text(verbatim: program.name) } icon: { Image(nsImage: model.menuImage(program.key)) } }
            }
        } label: { Text(verbatim: L("Add")) }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(PushStyle())
    }
}
