// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// Whose sound, which preset, and ten sliders. Nothing else.
struct EqualizerPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @UIState private var naming: Naming?
    /// The slider under the pointer tells its value.
    @UIState private var pointed: Int?
    @Environment(\.palette) private var palette
    @Environment(\.room) private var room

    /// A preset that gets its name. Nil: the sliders become a preset.
    private struct Naming: Identifiable {
        let id = UUID()
        var preset: EQPreset?
    }

    private var target: EQTarget? {
        let all = model.eqTargets, list = all.here + all.outputs + all.others
        return model.eqTarget.flatMap { list.contains($0) ? $0 : nil } ?? list.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.heading) {
            if let target {
                Card(padding: Metrics.personMargin) {
                    VStack(spacing: 14) {
                        HStack(spacing: Metrics.rowGap) {
                            targets(target)
                            EqualizerMenu(target: target, model: model, commands: { commands(target) })
                        }
                        sliders(target)
                    }
                }
                Text(verbatim: note(target)).font(.system(size: 12)).foregroundStyle(palette.secondary.color).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
        }
        .sheet(item: $naming) { naming in
            Themed(settings: settings) {
                PresetSheet(title: naming.preset == nil ? L("New preset") : L("Rename the preset"), note: naming.preset == nil && !model.settings.sound.customPresets.isEmpty ? L("With the name of a preset of yours it takes its place.") : nil, name: naming.preset?.name ?? "") { name in
                    if let name { if let preset = naming.preset { model.renamePreset(preset.id, to: name) } else if let target { model.savePreset(from: target, name: name) } }
                    self.naming = nil
                }
            }
        }
    }

    // MARK: The lists

    private func targets(_ target: EQTarget) -> some View {
        let all = model.eqTargets, name = model.targetName(target)
        return Menu {
            ForEach([all.here, all.outputs, all.others].filter { !$0.isEmpty }, id: \.self) { group in
                if group.first != (all.here + all.outputs + all.others).first { Divider() }
                ForEach(group, id: \.self) { one in MenuChoice(title: model.targetName(one), isChosen: one == target) { model.eqTarget = one } }
            }
        } label: {
            ListFace {
                Image(systemName: symbol(target)).symbolRenderingMode(.hierarchical).font(.system(size: 12.5)).foregroundStyle(tone(target).color)
                Text(verbatim: name)
            }
        }
        .listMenu(L("Whose sound"), name)
    }

    /// What can be done with the sliders and with a preset of one's own.
    @ViewBuilder private func commands(_ target: EQTarget) -> some View {
        let setting = model.eqSetting(target), own = model.settings.sound.customPresets.first { $0.id == setting.presetID }
        Button { naming = Naming() } label: { Text(verbatim: L("Save As…")) }.disabled(!setting.isManual)
        if let own {
            Button { naming = Naming(preset: own) } label: { Text(verbatim: L("Rename…")) }
            Button { model.deletePreset(own.id) } label: { Text(verbatim: L("Delete")) }
        }
        Divider()
    }

    private func symbol(_ target: EQTarget) -> String {
        if case .device(let address) = target { return model.deviceSettings(address).symbol }
        return "speaker.wave.2"
    }

    private func tone(_ target: EQTarget) -> Tone {
        if case .device(let address) = target { return palette.person(model.deviceSettings(address).color) }
        return palette.accent
    }

    /// Why nobody hears it, or a word of encouragement.
    private func note(_ target: EQTarget) -> String {
        let encouragement = L("Move a slider and save. Your ears know better than any preset.")
        guard case .output = target else { return encouragement }
        return model.systemOutputTarget != target ? L("Works when the Mac plays here") : model.macEQIdleReason ?? encouragement
    }

    // MARK: The sliders

    private func sliders(_ target: EQTarget) -> some View {
        let gains = model.gains(model.eqSetting(target)), tone = tone(target)
        return HStack(alignment: .top, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(EQ.bands.indices, id: \.self) { band in
                    let hertz = EQ.bands[band], isPointed = pointed == band
                    VStack(spacing: 0) {
                        Text(verbatim: Fmt.decibels(gains[band])).font(.system(size: 11, weight: .medium)).monospacedDigit().opacity(isPointed ? 1 : 0).frame(height: Metrics.bandValue)
                        EQSlider(title: hertz >= 1000 ? L("%d kHz", Int(hertz / 1000)) : L("%d Hz", Int(hertz)), tone: tone, value: Binding(get: { gains[band] }, set: { model.setBand(band, $0, for: target) }))
                            .frame(width: Metrics.bandWidth, height: room.band)
                            .help(L("Double-click to reset to 0 dB"))
                        Text(verbatim: EQ.label(hertz)).font(.system(size: 11)).foregroundStyle((isPointed ? palette.text : palette.secondary).color).frame(height: Metrics.bandValue)
                    }
                    .fixedSize()
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onHover { if $0 { pointed = band } else if pointed == band { pointed = nil } }
                }
            }
            // Zero is a line from the first slider to the last one.
            .background(alignment: .top) { palette.line.color.frame(height: 1).padding(.top, Metrics.bandValue + (room.band - 1) / 2) }
            VStack(alignment: .trailing, spacing: 0) {
                ForEach([EQ.range.upperBound, 0, EQ.range.lowerBound], id: \.self) { gain in
                    if gain != EQ.range.upperBound { Spacer(minLength: 0) }
                    Text(verbatim: L("%@ dB", Fmt.decibels(gain)))
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(palette.secondary.color)
            .frame(height: room.band - EQSliderControl.margin + Metrics.bandValue)
            .padding(.top, (Metrics.bandValue + EQSliderControl.margin) / 2)
            .accessibilityHidden(true)
        }
        .lineLimit(1)
        // Low tones are on the left in every language.
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Asks for the name of a preset.
private struct PresetSheet: View {
    let title: String
    let note: String?
    let done: (String?) -> Void
    @UIState private var name: String
    @Environment(\.palette) private var palette

    init(title: String, note: String?, name: String, done: @escaping (String?) -> Void) {
        self.title = title
        self.note = note
        self.done = done
        _name = UIState(initialValue: name)
    }

    var body: some View {
        SheetFace(title: title) {
            NameField(label: L("Name"), hint: L("My Preset"), text: $name)
            if let note { Text(verbatim: note).font(.system(size: 12)).foregroundStyle(palette.secondary.color).fixedSize(horizontal: false, vertical: true).padding(.top, 9) }
            SheetButtons(action: L("Save"), isReady: !NameField.clean(name).isEmpty, cancel: { done(nil) }) { done(NameField.clean(name)) }
        }
    }
}
