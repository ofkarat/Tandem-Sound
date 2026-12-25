// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// Everybody who listens, side by side, and what two people need at one Mac.
struct TogetherPage: View {
    let navigation: Navigation
    @ObservedObject var model: AppModel
    @ObservedObject var bluetooth: BluetoothManager
    @Environment(\.column) private var column
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.part) {
            if model.captureStatus == .denied {
                TroubleCard(title: L("I cannot hear your apps"), note: L("Allow Tandem Sound in System Settings, “Screen & System Audio Recording”, and open it again. I only pass the sound on, I record nothing."), button: L("Allow")) { NSWorkspace.shared.open(AudioCapturePermission.settingsURL) }
            }
            if bluetooth.accessDenied {
                TroubleCard(title: L("I cannot see your headphones"), note: L("Allow Tandem Sound in System Settings, “Bluetooth”."), button: L("Allow")) { NSWorkspace.shared.open(BluetoothManager.privacyURL) }
            }
            if model.activeDevices.isEmpty { nobody } else {
                cards
                Part(title: L("Tonight")) { SceneRow(model: model, height: Metrics.scene, hasNotes: true) }
            }
            others
            programs
        }
    }

    // MARK: Everybody

    private var nobody: some View {
        Card(padding: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 14) {
                    Image(systemName: "headphones").foregroundStyle(palette.person(.blue).color)
                    Image(systemName: "headphones").foregroundStyle(palette.person(.pink).color)
                }
                .font(.system(size: 38, weight: .light))
                .accessibilityHidden(true)
                Text(verbatim: L("Nobody is here yet")).font(.system(size: 17, weight: .bold)).padding(.top, 6)
                Text(verbatim: bluetooth.accessPending ? L("macOS is asking whether I may use Bluetooth. Please say yes, or I am just a pretty window.") : L("Turn on two pairs of headphones, and I will connect both. One is fine too: an equalizer never hurts."))
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondary.color)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Metrics.words)
                let isCalling = !model.couple.isEmpty && model.couple.allSatisfy(bluetooth.pending.contains)
                let push = model.couple.isEmpty ? Push(title: L("Pair headphones"), isMain: true) { NSWorkspace.shared.open(BluetoothManager.settingsURL) } : Push(title: L("Connect both"), isMain: true, isReady: !isCalling) { model.gather() }
                PushButton(push: push, height: Metrics.bar).frame(width: max(Metrics.field.width, push.width + Metrics.buttonAir)).padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 26)
            .frame(maxWidth: .infinity)
        }
    }

    private var cards: some View {
        let people = model.activeDevices, count = Self.columns(max(people.count, 2), in: column)
        return VStack(alignment: .leading, spacing: Metrics.personGap) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Metrics.personGap), count: count), spacing: Metrics.personGap) {
                ForEach(people) { PersonCard(address: $0.address, model: model, bluetooth: bluetooth) { navigation.equalizer($0, model) } }
                if people.count == 1 { FreePlace(guest: guest, bluetooth: bluetooth) { model.setConnected($0, true) } }
            }
            if model.tooManyDevices { Label(L("Many headphones at once: Bluetooth may begin to stutter"), systemImage: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(palette.warning.color).padding(.leading, 4) }
        }
    }

    /// Four stand two by two.
    static func columns(_ people: Int, in width: CGFloat) -> Int {
        let room = max(1, Int((width + Metrics.personGap) / (Metrics.person + Metrics.personGap)))
        return min(room, people == 4 ? 2 : min(people, 3))
    }

    // MARK: Not connected

    /// Who stands at the free place next to somebody who listens alone.
    private var guest: DeviceSettings? {
        guard model.activeDevices.count == 1 else { return nil }
        return model.absent.first { model.couple.contains($0.address) } ?? model.absent.first
    }

    @ViewBuilder private var others: some View {
        let list = model.absent.filter { $0.address != guest?.address }
        if !list.isEmpty {
            Part(title: model.activeDevices.isEmpty ? nil : L("Who else can join")) {
                Rows {
                    ForEach(list) { device in
                        if device.address != list.first?.address { Divide() }
                        AbsentRow(device: device, model: model, bluetooth: bluetooth)
                    }
                }
            }
        }
    }

    // MARK: Programs

    /// The last part of the page: whatever begins to play or ends moves nothing else.
    @ViewBuilder private var programs: some View {
        let list = model.programsWithVolume
        if !list.isEmpty {
            Part(title: L("Volume of the apps")) {
                Rows {
                    ForEach(list) { program in
                        if program.id != list.first?.id { Divide() }
                        SettingsRow(title: program.name, sign: { ProgramIcon(image: model.programImage(program.id)) }) { RowEnd { ProgramVolume(program: program, model: model) } }
                    }
                }
            }
        }
    }
}

/// The bar at the lower edge: what concerns everybody, always in view.
struct TogetherBar: View {
    @ObservedObject var model: AppModel
    var body: some View { BottomBar(push: .talk(model)) { EverybodyVolume(model: model, side: Metrics.bar - 4) } }
}

extension Push {
    /// Quieter for everybody, and back.
    static func talk(_ model: AppModel) -> Push {
        let isTalking = model.isTalking
        return Push(symbol: isTalking ? "speaker.wave.2" : "bubble.left.and.bubble.right", title: isTalking ? L("Sound back") : L("Let's talk"), isMain: true, isReady: isTalking || !model.activeDevices.isEmpty, help: isTalking ? L("Talked it over? Then on we go") : L("Turns it down for everybody")) { model.setTalking(!isTalking) }
    }
}

/// The volume of everybody, which is that of the Mac, and silence for everybody.
struct EverybodyVolume: View {
    @ObservedObject var model: AppModel
    var side = Metrics.panelButton

    var body: some View {
        let isMuted = model.everybody.isMuted, isIdle = model.isEverybodyOnTheirOwn
        HStack(spacing: Metrics.gap) {
            Button { model.setEverybodysSilence(!isMuted) } label: { Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 12.5, weight: .medium)) }
                .buttonStyle(RoundButtonStyle(size: side, isOn: isMuted))
                .help(L("Silence for everybody"))
                .accessibilityLabel(Text(verbatim: L("Silence for everybody")))
                .accessibilityAddTraits(isMuted ? .isSelected : [])
            SliderField(label: L("Volume for everybody"), value: Binding(get: { model.everybody.volume }, set: { model.setEverybodysVolume($0) }), range: 0...model.highestForEverybody, text: Fmt.percent)
                .help(isIdle ? L("Everybody has a volume of their own") : L("The same as the volume of the Mac"))
                .disabled(isIdle)
                // Whoever turns it hears something again.
                .opacity(isMuted && !isIdle ? 0.45 : 1)
        }
    }
}

// MARK: - A card

/// One listener: the sound, among others a volume of their own, what plays, how it sounds, and when it ends.
private struct PersonCard: View {
    let address: String
    @ObservedObject var model: AppModel
    @ObservedObject var bluetooth: BluetoothManager
    let openEqualizer: (EQTarget) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let own = model.deviceSettings(address)
        Card(padding: Metrics.personMargin) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 11) {
                    PersonBadge(device: own)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: own.displayName).font(.system(size: 14.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        PersonState(address: address, model: model, bluetooth: bluetooth)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RowToggle(title: L("Sound"), isOn: model.soundBinding(address)).help(L("Sound"))
                }
                if model.here.count > 1 { OwnVolume(address: address, model: model, tone: palette.person(own.color)) }
                PersonLists(address: address, model: model) { openEqualizer(.device(address)) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: own.displayName))
    }
}

/// The place next to somebody who listens alone.
private struct FreePlace: View {
    let guest: DeviceSettings?
    @ObservedObject var bluetooth: BluetoothManager
    let connect: (String) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous)
        VStack(spacing: 10) {
            Image(systemName: "headphones").font(.system(size: 30, weight: .light)).foregroundStyle(palette.secondary.color).accessibilityHidden(true)
            Text(verbatim: L("There is room for one more")).font(.system(size: 14.5, weight: .semibold))
            if let guest {
                let isTrying = bluetooth.pending.contains(guest.address)
                Text(verbatim: guest.displayName).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).lineLimit(2)
                PushButton(push: Push(title: isTrying ? L("Connecting…") : L("Connect"), isReady: !isTrying) { connect(guest.address) }).frame(maxWidth: Metrics.sheetButton.width)
                Text(verbatim: bluetooth.connectFailed.contains(guest.address) ? L("No answer: they are off or too far away") : " ").font(.system(size: 11.5)).foregroundStyle(palette.secondary.color)
            } else {
                Text(verbatim: L("Pair them once in System Settings, then they appear here")).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).lineLimit(3)
                PushButton(push: Push(title: L("Open")) { NSWorkspace.shared.open(BluetoothManager.settingsURL) }).frame(maxWidth: Metrics.sheetButton.width)
            }
        }
        .multilineTextAlignment(.center)
        .padding(Metrics.personMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(shape.strokeBorder(palette.line.color, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
    }
}

/// Paired headphones that are not connected.
private struct AbsentRow: View {
    let device: DeviceSettings
    @ObservedObject var model: AppModel
    @ObservedObject var bluetooth: BluetoothManager

    var body: some View {
        let isTrying = bluetooth.pending.contains(device.address)
        SettingsRow(title: device.displayName, note: isTrying ? L("Connecting…") : bluetooth.connectFailed.contains(device.address) ? L("No answer: they are off or too far away") : L("Not connected"), sign: { PersonBadge(device: device, side: Metrics.smallBadge) }) {
            RowEnd(L("Connect"), isReady: !isTrying) { model.setConnected(device.address, true) }
        }
    }
}

// MARK: - The evening

/// Three evenings with one button each; the same button ends them.
struct SceneRow: View {
    @ObservedObject var model: AppModel
    let height: CGFloat
    let hasNotes: Bool

    var body: some View {
        // One size of letters for all three.
        GeometryReader { area in
            let width = max(0, (area.size.width - 2 * Metrics.gap) / 3), size: CGFloat = hasNotes ? 13.5 : 12
            let scale = Fit.scale(TogetherScene.allCases.map { Fit.width($0.title, size) }, in: width - 24)
            HStack(spacing: Metrics.gap) {
                ForEach(TogetherScene.allCases) { scene in
                    let isOn = model.settings.together.scene == scene
                    Button { model.toggleScene(scene) } label: {
                        VStack(alignment: hasNotes ? .leading : .center, spacing: 4) {
                            Image(systemName: scene.symbol).font(.system(size: hasNotes ? 18 : 16, weight: .medium)).frame(height: Metrics.sceneSign)
                            Text(verbatim: scene.title).font(.system(size: size * scale, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            if hasNotes { Text(verbatim: scene.note).font(.system(size: 11.5)).opacity(0.85).lineLimit(2).multilineTextAlignment(.leading).frame(maxHeight: .infinity, alignment: .top) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: hasNotes ? .leading : .center)
                    }
                    .buttonStyle(TileStyle(isOn: isOn, padding: hasNotes ? 12 : 8))
                    .frame(width: width)
                    // With nothing to listen to there is nothing to share.
                    .disabled(scene == .own && !isOn && model.playing.isEmpty)
                    .help(scene.note)
                    .accessibilityLabel(Text(verbatim: scene.title))
                    .accessibilityHint(Text(verbatim: scene.note))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .frame(height: height)
    }
}

/// The face of a tile.
private struct TileStyle: ButtonStyle {
    let isOn: Bool
    let padding: CGFloat
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isOn: isOn, padding: padding) }

    private struct Face: View {
        let configuration: Configuration
        let isOn: Bool
        let padding: CGFloat
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.blockCorner, style: .continuous)
            configuration.label
                .foregroundStyle((isOn ? palette.onText : palette.text).color)
                .padding(padding)
                .background {
                    if isOn { shape.fill(palette.onFill).brightness(configuration.isPressed ? -0.07 : isHovered ? 0.035 : 0) } else {
                        shape.fill((isEnabled && configuration.isPressed ? palette.buttonPressed : isEnabled && isHovered ? palette.buttonHover : palette.card).color)
                    }
                }
                .overlay { if !isOn { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
                .opacity(isEnabled ? 1 : 0.5)
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}

/// Something is in the way: what it is and one button that helps.
private struct TroubleCard: View {
    let title: String
    let note: String
    let button: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let push = Push(title: button, isMain: true, action: action)
        Card(padding: Metrics.personMargin) {
            HStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 20)).foregroundStyle(palette.warning.color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.system(size: 13.5, weight: .semibold))
                    Text(verbatim: note).font(.system(size: 12)).foregroundStyle(palette.secondary.color)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                PushButton(push: push, height: Metrics.sheetButton.height).frame(width: max(Metrics.sheetButton.width, push.width + Metrics.buttonAir))
            }
        }
    }
}
