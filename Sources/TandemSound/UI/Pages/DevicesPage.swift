// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// Every pair of headphones the Mac knows, with settings of its own.
struct DevicesPage: View {
    let navigation: Navigation
    @ObservedObject var model: AppModel
    @ObservedObject var bluetooth: BluetoothManager
    @Environment(\.column) private var column

    var body: some View {
        let known = model.knownDevices, chosen = known.first { $0.address == model.selectedSettingsDevice } ?? known.first
        VStack(alignment: .leading, spacing: Metrics.part) {
            if let chosen {
                let count = min(max(known.count, 2), max(2, Int((column + Metrics.gap) / (Metrics.field.width + Metrics.gap))))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Metrics.gap), count: count), spacing: Metrics.gap) {
                    ForEach(known) { device in DeviceTile(device: device, isHere: isHere(device.address), isChosen: device.address == chosen.address) { model.selectedSettingsDevice = device.address } }
                }
                DeviceSettingsView(address: chosen.address, isHere: isHere(chosen.address), navigation: navigation, model: model, bluetooth: bluetooth).id(chosen.address)
                Rows { SettingsRow(title: L("New headphones"), note: L("Pair them once in System Settings, then they appear here")) { RowEnd(L("Open")) { NSWorkspace.shared.open(BluetoothManager.settingsURL) } } }
            } else {
                Card {
                    VStack(spacing: 0) {
                        EmptyNote(symbol: "headphones", title: L("The Mac does not know any headphones yet"), text: L("Pair them once in System Settings, then they appear here"))
                        PushButton(push: Push(title: L("Pair headphones"), isMain: true) { NSWorkspace.shared.open(BluetoothManager.settingsURL) }, height: Metrics.bar).frame(width: Metrics.field.width).padding(.bottom, 20)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func isHere(_ address: String) -> Bool { bluetooth.device(address)?.isConnected == true || model.activeDevices.contains { $0.address == address } }
}

/// One of the pairs to choose from.
private struct DeviceTile: View {
    let device: DeviceSettings
    let isHere: Bool
    let isChosen: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                PersonBadge(device: device, side: Metrics.smallBadge)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: device.displayName).font(.system(size: 13, weight: .semibold))
                    Text(verbatim: device.hidden ? L("Hidden") : isHere ? L("Connected") : L("Not connected")).font(.system(size: 11.5)).foregroundStyle((isHere ? palette.accent : palette.secondary).color)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if isChosen { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(palette.accent.color).accessibilityHidden(true) }
            }
        }
        .buttonStyle(Style(isChosen: isChosen))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private struct Style: ButtonStyle {
        let isChosen: Bool
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isChosen: isChosen) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isChosen: Bool
        @Environment(\.palette) private var palette
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.blockCorner, style: .continuous)
            configuration.label
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, minHeight: Metrics.noteRow)
                .background { if isChosen { shape.fill(palette.chosen.color) } }
                .background((isChosen ? palette.card : configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.card).color, in: shape)
                .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}

private struct DeviceSettingsView: View {
    let address: String
    let isHere: Bool
    let navigation: Navigation
    @ObservedObject var model: AppModel
    @ObservedObject var bluetooth: BluetoothManager
    @FocusState private var isNaming: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let own = model.deviceSettings(address), isPlaying = model.activeDevices.contains { $0.address == address }
        Rows {
            HStack(spacing: Metrics.rowGap) {
                PersonBadge(device: own)
                TextField(text: name, prompt: Text(verbatim: own.deviceName).foregroundColor(palette.secondary.color)) { Text(verbatim: L("Name")) }
                    .textFieldStyle(.plain)
                    .font(.system(size: 14.5, weight: .semibold))
                    .focused($isNaming)
                    .onSubmit { model.deviceNameCommitted(address) }
                    .onChange(of: isNaming) { _, isOn in if !isOn { model.deviceNameCommitted(address) } }
                    .padding(.horizontal, 11)
                    .frame(height: Metrics.input)
                    .background(palette.field.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(palette.line.color, lineWidth: 1))
                RowEnd(isHere ? L("Disconnect") : L("Connect"), isReady: !bluetooth.pending.contains(address) && bluetooth.device(address) != nil) { model.setConnected(address, !isHere) }
            }
            .padding(.vertical, 12)
            Divide()
            SettingsRow(title: L("Equalizer")) { RowEnd { EqualizerMenu(target: .device(address), model: model, openSliders: { navigation.equalizer(.device(address), model) }) } }
            Divide()
            ToggleRow(L("Night Mode"), L("Loud is quieter, quiet is louder"), isOn: model.binding(address, \.nightMode))
            Divide()
            SettingsRow(title: L("Volume when they connect")) { RowEnd { PopUp(label: L("Volume when they connect"), choices: Self.volumes(own.startVolume), selection: model.binding(address, \.startVolume)) } }
            Divide()
            SliderRow(title: L("Not louder than"), note: L("For children and for ears that will be needed later"), value: model.binding(address, \.maxVolume), range: 0.3...1, text: Fmt.percent)
            Divide()
            ToggleRow(L("Connect by themselves"), L("When I open and when the connection breaks"), isOn: model.binding(address, \.connectsItself))
            Divide()
            SettingsRow(title: L("Color")) { tints(own) }
        }
        Drawer(title: L("More")) {
            SliderRow(title: L("Left or right"), value: Binding(get: { own.balance }, set: { new in model.update(address) { $0.balance = abs(new) < 0.04 ? 0 : new } }), range: -1...1, keepsSides: true, text: Fmt.balance)
            Divide()
            ToggleRow(L("Mono"), L("One earbud for each of you? Then both hear everything"), isOn: model.binding(address, \.mono))
            Divide()
            ToggleRow(L("Swap left and right"), isOn: model.binding(address, \.swapChannels))
            Divide()
            SettingsRow(title: L("A tone on the left, then on the right")) { RowEnd(L("Test"), isReady: isPlaying && model.testingDevice == nil) { model.testDevice(address) } }
            Divide()
            SliderRow(title: L("Delay by hand"), note: L("If the sync is a little off for your ears"), value: model.binding(address, \.delayMs), range: 0...500, step: 5, text: Fmt.ms)
            Divide()
            SettingsRow(title: L("Kind")) { RowEnd { PopUp(label: L("Kind"), choices: [(DeviceIconKind?.none, L("As in macOS"))] + DeviceIconKind.allCases.map { ($0, title($0)) }, selection: model.binding(address, \.icon)) } }
            Divide()
            SettingsRow(title: L("Rename in macOS too"), note: renaming, others: [L("Not every model allows it"), L("macOS did not allow it, so the new name is only here")]) { RowToggle(title: L("Rename in macOS too"), isOn: $model.settings.general.renameInMacOS) }
            Divide()
            ToggleRow(L("Hide"), L("They stay paired, I just do not mention them"), isOn: model.binding(address, \.hidden))
        }
    }

    /// As the last time, or one of ten.
    private static func volumes(_ now: Double?) -> [(value: Double?, title: String)] {
        let steps = Set((1...10).map { Double($0) / 10 } + [now].compactMap { $0 })
        return [(nil, L("As last time"))] + steps.sorted().map { ($0, Fmt.percent($0)) }
    }

    private func tints(_ own: DeviceSettings) -> some View {
        HStack(spacing: 0) {
            ForEach(DeviceColorTag.allCases) { tag in
                Button { model.update(address) { $0.color = tag } } label: {
                    Circle().fill(palette.person(tag).color).frame(width: Metrics.tint, height: Metrics.tint)
                        .overlay { if own.color == tag { Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(palette.onPerson.color) } }
                        .frame(width: Metrics.tintPlace, height: Metrics.tintPlace)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: tag.title))
                .accessibilityAddTraits(own.color == tag ? .isSelected : [])
            }
        }
    }

    /// Typing a new name clears what was said about the one before.
    private var name: Binding<String> {
        Binding(get: { model.deviceSettings(address).customName }, set: { new in
            model.update(address) { $0.customName = new }
            if model.renameStatus[address] != nil, model.renameStatus[address] != .working { model.renameStatus[address] = nil }
        })
    }

    private var renaming: String {
        switch model.renameStatus[address] {
        case .working: return L("Renaming in macOS…")
        case .renamed: return L("Renamed in macOS too")
        case .failed: return L("macOS did not allow it, so the new name is only here")
        case nil: return L("Not every model allows it")
        }
    }

    private func title(_ kind: DeviceIconKind) -> String {
        switch kind {
        case .overEar: return L("Over-ear headphones")
        case .inEar: return L("In-ear headphones")
        case .airpods: return "AirPods"
        case .speaker: return L("Speaker")
        case .other: return L("Other")
        }
    }
}

extension DeviceColorTag {
    /// For VoiceOver.
    var title: String {
        switch self {
        case .blue: return L("Blue")
        case .pink: return L("Pink")
        case .purple: return L("Purple")
        case .orange: return L("Orange")
        case .green: return L("Green")
        case .yellow: return L("Yellow")
        case .teal: return L("Teal")
        case .red: return L("Red")
        case .mint: return L("Mint")
        case .indigo: return L("Indigo")
        case .brown: return L("Brown")
        case .gray: return L("Gray")
        }
    }
}
