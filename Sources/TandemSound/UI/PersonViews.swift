// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

// What the window and the panel of the menu bar show about somebody who listens.

/// The round sign of a pair of headphones in its color.
struct PersonBadge: View {
    let device: DeviceSettings
    var side = Metrics.badge
    @Environment(\.palette) private var palette

    var body: some View {
        let tone = palette.person(device.color)
        Image(systemName: device.symbol)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: side * 0.46, weight: .medium))
            .foregroundStyle(tone.color)
            .frame(width: side, height: side)
            .background(tone.color.opacity(0.17), in: Circle())
            .accessibilityHidden(true)
    }
}

/// The battery, or a trouble with the sound. It always takes one line, also for those who say nothing about their battery.
struct PersonState: View {
    let address: String
    /// For a picture: nobody is asked.
    var example: BatteryInfo?
    @ObservedObject var model: AppModel
    @ObservedObject var bluetooth: BluetoothManager
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if let trouble = model.routeErrors[address] {
                Label(L("The sound does not get through. I am trying again"), systemImage: "exclamationmark.triangle").foregroundStyle(palette.warning.color).help(trouble)
            } else if let battery = example ?? bluetooth.device(address)?.battery, !battery.isEmpty {
                ViewThatFits(in: .horizontal) { ForEach(BatteryInfo.Detail.allCases, id: \.self) { level(battery, $0) } }
            } else {
                Text(verbatim: L("Connected"))
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(palette.secondary.color)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(height: Metrics.state, alignment: .leading)
    }

    private func level(_ battery: BatteryInfo, _ detail: BatteryInfo.Detail) -> some View {
        HStack(spacing: 4) {
            Image(systemName: battery.symbol).foregroundStyle((battery.main <= AppModel.lowBattery ? palette.warning : palette.secondary).color)
            Text(text(battery.parts(detail))).monospacedDigit()
        }
        .fixedSize()
    }

    /// What has to be charged stands out.
    private func text(_ parts: [BatteryInfo.Part]) -> AttributedString {
        var text = AttributedString(Fmt.list(parts.map(\.text)))
        for part in parts where part.level <= AppModel.lowBattery { if let place = text.range(of: part.text) { text[place].foregroundColor = palette.warning.color } }
        return text
    }
}

/// A volume of one's own among several who listen: a switch, and with it a slider in the place of the words.
struct OwnVolume: View {
    @Binding var isOn: Bool
    @Binding var volume: Double
    let highest: Double
    let tone: Tone
    var isHeard = true
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: Metrics.rowGap) {
            HStack(spacing: Metrics.gap) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(palette.secondary.color).frame(width: Metrics.mark).accessibilityHidden(true)
                if isOn { SliderField(label: L("Volume"), value: $volume, range: 0...highest, tone: tone, text: Fmt.percent).disabled(!isHeard) } else {
                    Text(verbatim: L("Own volume")).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            RowToggle(title: L("Own volume"), isOn: $isOn)
        }
        .frame(height: Metrics.slider)
        .help(L("The volume keys of the Mac leave this pair alone"))
    }
}

extension OwnVolume {
    init(address: String, model: AppModel, tone: Tone) {
        self.init(isOn: Binding(get: { model.deviceSettings(address).hasOwnVolume }, set: { model.setOwnVolume(address, $0) }),
                  volume: Binding(get: { model.deviceSettings(address).volume }, set: { model.setVolume(address, $0) }),
                  highest: model.maxVolume, tone: tone, isHeard: model.deviceSettings(address).soundOn)
    }
}

// MARK: - The three lists

/// What plays, how it sounds, and when it ends.
struct PersonLists: View {
    let address: String
    @ObservedObject var model: AppModel
    let openEqualizer: () -> Void

    var body: some View {
        // The letters of all three have one size: the largest one with which every line has room.
        ViewThatFits(in: .horizontal) {
            ForEach(Metrics.letters, id: \.self) { letters in
                VStack(spacing: Metrics.signGap) {
                    SourceMenu(address: address, model: model)
                    EqualizerMenu(target: .device(address), model: model, label: L("Equalizer"), openSliders: openEqualizer)
                    SleepMenu(address: address, model: model)
                }
                .environment(\.letters, letters)
            }
        }
    }
}

/// The face of a list: what it is about, what is chosen now, and an arrow.
struct ListFace<Value: View>: View {
    var label: String?
    @ViewBuilder let value: () -> Value
    @Environment(\.palette) private var palette
    @Environment(\.letters) private var letters

    var body: some View {
        HStack(spacing: 7) {
            if let label {
                Text(verbatim: label).font(.system(size: 12.5 * letters)).foregroundStyle(palette.secondary.color).lineLimit(1).minimumScaleFactor(0.7 / letters)
                Spacer(minLength: 0)
            }
            HStack(spacing: 6, content: value).font(.system(size: 13 * letters, weight: .medium)).lineLimit(1).minimumScaleFactor(0.78 / letters).layoutPriority(1)
            if label == nil { Spacer(minLength: 0) }
            Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .semibold))
        }
    }
}

extension View {
    /// A menu that looks like any other list of the app.
    func listMenu(_ label: String, _ value: String) -> some View {
        menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(FieldStyle())
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(Text(verbatim: value))
    }
}

/// A line of a menu with a check mark before what is chosen.
struct MenuChoice: View {
    let title: String
    let isChosen: Bool
    let choose: () -> Void
    var body: some View { Toggle(isOn: Binding(get: { isChosen }, set: { _ in choose() })) { Text(verbatim: title) } }
}

/// Which programs a pair of headphones plays.
struct SourceMenu: View {
    let address: String
    @ObservedObject var model: AppModel

    var body: some View {
        let source = model.deviceSettings(address).source, name = model.sourceDescription(source)
        Menu {
            Toggle(isOn: Binding(get: { source == .allMac }, set: { if $0 { model.setSource(address, .allMac) } })) { Label(L("All Mac Audio"), systemImage: "macbook") }
            let playing = model.programs.filter(\.isPlaying), others = model.programs.filter { !$0.isPlaying }
            let missing = source.appKeys.filter { key in !model.programs.contains { $0.id == key } }
            Section(L("Playing now")) {
                if playing.isEmpty { Text(verbatim: L("Nothing is playing")) } else { ForEach(playing) { item($0.id, $0.name, source) } }
            }
            if !missing.isEmpty { Section(L("Not open")) { ForEach(missing, id: \.self) { item($0, model.programName($0), source) } } }
            if !others.isEmpty {
                Divider()
                Menu(L("Other apps")) { ForEach(others) { item($0.id, $0.name, source) } }
            }
        } label: {
            ListFace(label: L("What plays")) {
                if case .apps(let keys) = source, let first = keys.first { ProgramIcon(image: model.programImage(first), side: 17) }
                Text(verbatim: name)
            }
        }
        .listMenu(L("What plays"), name)
    }

    private func item(_ key: String, _ name: String, _ source: SourceSelection) -> some View {
        Toggle(isOn: Binding(get: { source.appKeys.contains(key) }, set: { _ in model.toggleProgram(key, for: address) })) {
            Label { Text(verbatim: name) } icon: { Image(nsImage: model.menuImage(key)) }
        }
    }
}

/// The sliders set by hand and all presets, one under the other.
struct EqualizerMenu<Commands: View>: View {
    let target: EQTarget
    @ObservedObject var model: AppModel
    /// Written on the face of the list, where nothing next to it says what it is about.
    var label: String?
    /// Opens the page with the sliders. Nil: they are right here.
    var openSliders: (() -> Void)?
    @ViewBuilder var commands: () -> Commands

    var body: some View {
        let setting = model.eqSetting(target), name = model.soundName(setting), own = model.settings.sound.customPresets
        Menu {
            commands()
            MenuChoice(title: L("Manual") + (openSliders == nil ? "" : "…"), isChosen: setting.isManual) {
                model.chooseManual(target)
                openSliders?()
            }
            ForEach([EQ.builtIn, own].filter { !$0.isEmpty }, id: \.first?.id) { presets in
                Divider()
                ForEach(presets) { preset in MenuChoice(title: model.presetName(preset), isChosen: setting.presetID == preset.id) { model.choosePreset(preset.id, for: target) } }
            }
        } label: { ListFace(label: label) { Text(verbatim: name) } }
            .listMenu(L("Equalizer"), name)
    }
}

extension EqualizerMenu where Commands == EmptyView {
    init(target: EQTarget, model: AppModel, label: String? = nil, openSliders: @escaping () -> Void) {
        self.init(target: target, model: model, label: label, openSliders: openSliders, commands: { EmptyView() })
    }
}

/// The timer that lets this pair fall silent. While it runs, it shows how long there is still sound, and afterwards that it was the timer.
struct SleepMenu: View {
    let address: String
    @ObservedObject var model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        let timer = model.sleepTimers[address]
        Menu {
            MenuChoice(title: L("Off"), isChosen: timer == nil) { model.setSleepTimer(address, nil) }
            Section(L("After this time only this pair goes silent")) {
                ForEach(SleepTimer.minutes, id: \.self) { minutes in Button { model.setSleepTimer(address, minutes) } label: { Text(verbatim: Fmt.minutes(minutes)) } }
            }
        } label: {
            ListFace(label: L("Sleep timer")) {
                if let timer { Countdown(timer: timer) } else { Text(verbatim: L("Off")) }
            }
            .foregroundStyle((timer == nil ? palette.text : palette.person(model.deviceSettings(address).color)).color)
        }
        .listMenu(L("Sleep timer"), timer.map { $0.isOver() ? L("Time is up") : Fmt.countdown($0.left()) } ?? L("Off"))
        .disabled(timer == nil && !model.deviceSettings(address).soundOn)
    }
}

/// A moon, and how long there is still sound.
struct Countdown: View {
    let timer: SleepTimer

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "moon.zzz.fill").imageScale(.small)
            if timer.isOver() { Text(verbatim: L("Time is up")) } else {
                // Counted from an hour before the end, so that the seconds change together with it.
                TimelineView(.periodic(from: timer.end.addingTimeInterval(-3600), by: 1)) { now in Text(verbatim: Fmt.countdown(timer.left(now.date))).monospacedDigit() }
            }
        }
        .lineLimit(1)
    }
}

// MARK: - Programs

/// The icon of a program.
struct ProgramIcon: View {
    let image: NSImage
    var side = Metrics.icon
    var body: some View { Image(nsImage: image).resizable().interpolation(.high).frame(width: side, height: side).accessibilityHidden(true) }
}

/// The volume of a program, from nothing to twice as loud.
struct ProgramVolume: View {
    let program: AudioProgram
    @ObservedObject var model: AppModel

    var body: some View {
        SliderField(label: program.name, value: Binding(get: { model.programVolume(program.id) }, set: { model.setProgramVolume(program.id, $0) }), range: 0...2, text: Fmt.percent)
    }
}

extension BatteryInfo {
    /// How much is said where there is less room: every part, both earbuds as one, only the lowest of them.
    enum Detail: CaseIterable { case full, short, least }

    struct Part { let text: String, level: Int }

    /// "L 85 %", "R 80 %", "case 60 %".
    func parts(_ detail: Detail = .full) -> [Part] {
        var parts: [Part] = []
        if detail == .full {
            if let left { parts.append(.init(text: L("L") + " " + Fmt.percent(left), level: left)) }
            if let right { parts.append(.init(text: L("R") + " " + Fmt.percent(right), level: right)) }
        }
        if parts.isEmpty, let lowest { parts.append(.init(text: Fmt.percent(lowest), level: lowest)) }
        if let caseLevel, detail != .least || parts.isEmpty { parts.append(.init(text: L("case %@", Fmt.percent(caseLevel)), level: caseLevel)) }
        return parts
    }

    var text: String? { isEmpty ? nil : Fmt.list(parts().map(\.text)) }

    /// What the picture of the battery shows.
    var main: Int { lowest ?? caseLevel ?? 0 }

    var symbol: String {
        switch main {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}
