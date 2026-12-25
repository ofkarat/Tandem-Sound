// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The panel of the menu bar: what is needed in the middle of a movie, in the order the user has chosen. Whatever is switched on
/// stays in its place, and what belongs to it comes under it.
struct PanelView: View {
    @ObservedObject var settings: Settings
    let model: AppModel
    /// The page about the menu bar shows it as a picture: with two listeners, even when nobody is here.
    var isPicture = false
    /// Nil: the main window as it was.
    var openWindow: (Page?) -> Void = { _ in }

    var body: some View {
        Themed(settings: settings) {
            Face(settings: settings, model: model, bluetooth: model.bluetooth, isPicture: isPicture, openWindow: openWindow)
                .modifier(OwnTheme(theme: settings.panel.theme.flatMap(AppTheme.init)))
        }
    }

    /// The panel may have another theme than the window.
    private struct OwnTheme: ViewModifier {
        let theme: AppTheme?
        @Environment(\.palette) private var palette
        @Environment(\.colorScheme) private var scheme

        func body(content: Content) -> some View {
            let own = theme.map { Palette($0, increased: palette.increased, opaque: palette.opaque) } ?? palette
            content
                .environment(\.palette, own)
                .environment(\.colorScheme, theme.map { $0.isDark ? .dark : .light } ?? scheme)
                .foregroundStyle(own.text.color)
                .tint(own.accent.color)
        }
    }

    private struct Face: View {
        @ObservedObject var settings: Settings
        @ObservedObject var model: AppModel
        @ObservedObject var bluetooth: BluetoothManager
        let isPicture: Bool
        let openWindow: (Page?) -> Void
        @Environment(\.palette) private var palette
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.panelCorner, style: .continuous) }

        var body: some View {
            ViewThatFits(in: .vertical) {
                blocks
                // With many listeners and blocks it may be higher than the screen. A scroll bar would take its room from the blocks.
                ScrollView(.vertical) { blocks }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: Metrics.panel)
            .background(ThemeBackground())
            .clipShape(shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
            .background(shape.inset(by: 1).fill(.black).shadow(color: .black.opacity(0.4), radius: 16, y: 8))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.activeDevices.map(\.address))
        }

        private var blocks: some View {
            VStack(alignment: .leading, spacing: 8) {
                if settings.panel.hasHeader { header }
                ForEach(settings.panel.shown, id: \.self) { block($0) }
            }
            .padding(Metrics.panelMargin)
            .fixedSize(horizontal: false, vertical: true)
        }

        private var header: some View {
            HStack(spacing: 6) {
                AppIconView(icon: settings.icon, side: Metrics.panelIcon)
                Text(verbatim: "Tandem Sound").font(.system(size: 13.5, weight: .semibold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer()
                round("macwindow", L("Open Window")) { openWindow(nil) }
                round("gearshape", L("Settings")) { openWindow(.settings) }
            }
            .padding(.leading, 4)
            .padding(.bottom, 1)
        }

        private func round(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
            Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                .buttonStyle(RoundButtonStyle())
                .help(title)
                .accessibilityLabel(Text(verbatim: title))
        }

        // MARK: Blocks

        @ViewBuilder private func block(_ block: PanelBlock) -> some View {
            switch block {
            case .talk: PushButton(push: .talk(model), height: Metrics.panelWide)
            case .people: people
            case .everybody: PanelCard { EverybodyVolume(model: model) }
            case .scenes: SceneRow(model: model, height: Metrics.panelScene, hasNotes: false).disabled(model.activeDevices.isEmpty && !isPicture)
            case .programs: programs
            }
        }

        /// Everybody in the order of the cards. Whoever joins stays in the same place, and what belongs to them comes under the name.
        @ViewBuilder private var people: some View {
            let hasAbsent = settings.panel.showsAbsent, here = Set(model.activeDevices.map(\.address)), isExample = isPicture && here.isEmpty
            let list = isExample ? Self.examples.filter { hasAbsent || $0.soundOn } : model.listed(withAbsent: hasAbsent)
            if list.isEmpty {
                PanelCard { Text(verbatim: L("Nobody is here yet")).font(.system(size: 13)).foregroundStyle(palette.secondary.color).frame(maxWidth: .infinity, minHeight: Metrics.panelButton) }
            }
            // Above the others: they grow under it, and it does not run away from the pointer.
            if hasAbsent, model.couple.count > 1 || isExample { PanelCard { both(isHere: isExample || here.isSuperset(of: model.couple)) } }
            ForEach(list) { own in
                PanelCard {
                    PanelPerson(own: own, style: settings.panel.people, showsBattery: settings.panel.showsBattery, isHere: isExample ? own.soundOn : here.contains(own.address), isPicture: isExample, model: model, bluetooth: bluetooth) {
                        model.eqTarget = .device(own.address)
                        openWindow(.equalizer)
                    }
                }
            }
        }

        /// Two who listen and one who may join.
        private static let examples = [("AirPods Pro", DeviceColorTag.blue, false, true), ("AirPods Max", .pink, true, true), ("Beats Studio Pro", .purple, false, false)].map { name, color, hasOwnVolume, isHere in
            var own = DeviceSettings(address: name)
            (own.lastKnownName, own.color, own.hasOwnVolume, own.volume, own.soundOn) = (name, color, hasOwnVolume, 0.35, isHere)
            return own
        }

        /// The two who always listen together: one button for the beginning of the evening and for its end.
        private func both(isHere: Bool) -> some View {
            HStack(spacing: 8) {
                Image(systemName: "person.2").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.accent.color).frame(width: Metrics.mark).accessibilityHidden(true)
                Text(verbatim: L("Both at once")).font(.system(size: 13, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                PushButton(push: Push(title: isHere ? L("Disconnect") : L("Connect"), isReady: !model.couple.contains(where: bluetooth.pending.contains)) { if isHere { model.release() } else { model.gather() } }, height: Metrics.panelButton).frame(width: Metrics.panelConnect)
            }
        }

        private var programs: some View {
            // There is room for four: whoever plays goes before whoever has just stopped.
            let all = model.programsWithVolume, chosen = Set((all.filter(\.isPlaying) + all.filter { !$0.isPlaying }).prefix(4).map(\.id)), list = all.filter { chosen.contains($0.id) }
            return PanelCard(title: L("Volume of the apps")) {
                VStack(spacing: 4) {
                    if list.isEmpty { Text(verbatim: L("Nothing is playing")).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).frame(maxWidth: .infinity, minHeight: Metrics.panelButton, alignment: .leading) }
                    ForEach(list) { program in
                        HStack(spacing: Metrics.gap) {
                            ProgramIcon(image: model.programImage(program.id), side: 20).help(program.name)
                            ProgramVolume(program: program, model: model)
                        }
                        .frame(height: Metrics.panelButton)
                    }
                }
            }
        }
    }
}

/// Somebody who listens, as large as the user wants it, or somebody who may join.
private struct PanelPerson: View {
    let own: DeviceSettings
    let style: PanelLayout.PeopleStyle
    let showsBattery: Bool
    let isHere: Bool
    let isPicture: Bool
    @ObservedObject var model: AppModel
    @ObservedObject var bluetooth: BluetoothManager
    let openEqualizer: () -> Void
    @Environment(\.palette) private var palette

    /// Earbuds with a case, or a pair with one battery.
    private static func example(_ own: DeviceSettings) -> BatteryInfo { own.hasOwnVolume ? BatteryInfo(single: 45) : BatteryInfo(left: 85, right: 80, caseLevel: 60) }

    var body: some View {
        let tone = palette.person(own.color)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: own.symbol).symbolRenderingMode(.hierarchical).font(.system(size: 13, weight: .medium)).foregroundStyle(tone.color).frame(width: Metrics.mark).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: own.displayName).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if isHere, showsBattery { PersonState(address: own.address, example: isPicture ? Self.example(own) : nil, model: model, bluetooth: bluetooth) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isHere {
                    let isReady = !bluetooth.pending.contains(own.address) && bluetooth.device(own.address)?.isConnected != true
                    PushButton(push: Push(title: L("Connect"), isReady: isPicture || isReady) { model.setConnected(own.address, true) }, height: Metrics.panelButton).frame(width: Metrics.panelConnect)
                } else if style != .slim {
                    if style == .usual, let timer = model.sleepTimers[own.address] { Countdown(timer: timer).font(.system(size: 12, weight: .medium)).foregroundStyle(tone.color).fixedSize() }
                    RowToggle(title: L("Sound"), isOn: isPicture ? .constant(true) : model.soundBinding(own.address))
                }
            }
            if isHere {
                if isPicture { OwnVolume(isOn: .constant(own.hasOwnVolume), volume: .constant(own.volume), highest: 1, tone: tone) } else if model.here.count > 1 { OwnVolume(address: own.address, model: model, tone: tone) }
                if style == .full { PersonLists(address: own.address, model: model, openEqualizer: openEqualizer) }
            }
        }
        .frame(minHeight: Metrics.panelButton)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: own.displayName))
    }
}

/// A block of the panel.
private struct PanelCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: () -> Content
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.blockCorner, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let title { Heading(title).padding(.leading, 1).padding(.bottom, 8) }
            content()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card.color, in: shape)
        // What a growing card has no room for yet.
        .clipShape(shape)
        .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
    }
}
