// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

struct GeneralPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    let notices: Notices
    @UIState private var opensAtLogin = false
    @UIState private var loginNeedsApproval = false
    /// Whose theme the pictures choose while it follows the system.
    @UIState private var isNight = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.part) {
            Rows {
                SettingsRow(title: L("Language")) {
                    RowEnd { PopUp(label: L("Language"), choices: [(AppLanguage.system, L("Same as the system"))] + AppLanguage.all.map { ($0, $0.ownName) }, selection: $settings.language) }
                }
            }
            Part(title: L("Theme")) {
                Rows {
                    ToggleRow(L("Change together with the system"), L("One theme by day, another by night"), isOn: $settings.followsSystem)
                    Divide()
                    VStack(spacing: 12) {
                        Segments(label: L("Theme"), choices: [(false, L("By day")), (true, L("By night"))], selection: $isNight).disabled(!settings.followsSystem)
                        themes(settings.followsSystem ? isNight ? $settings.nightTheme : $settings.dayTheme : $settings.theme)
                    }
                    .padding(.vertical, Metrics.cardMargin)
                }
            }
            Part(title: L("App icon")) {
                Card {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(AppIcon.allCases, id: \.self) { icon in
                            PictureChoice(title: icon.title, isSelected: settings.icon == icon, radius: 20, action: { settings.icon = icon }) { AppIconView(icon: icon, side: Metrics.choiceIcon).padding(9) }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Metrics.heading) {
                HStack(spacing: Metrics.heading) {
                    RedButtonSign()
                    Heading(L("The red button of the window"))
                }
                .padding(.leading, 4)
                Rows {
                    ForEach(CloseAction.allCases, id: \.self) { action in
                        if action != CloseAction.allCases.first { Divide() }
                        ChoiceRow(title: action.title, note: action.note(hasIcon: settings.showsInMenuBar), others: [action.note(hasIcon: true), action.note(hasIcon: false)], isChosen: settings.closing == action) { settings.closing = action }
                    }
                }
            }
            Rows {
                SettingsRow(title: L("Open at login"), note: loginNotes[loginNeedsApproval ? 1 : 0], others: loginNotes) {
                    RowToggle(title: L("Open at login"), isOn: Binding(get: { opensAtLogin }, set: { isOn in
                        LoginItem.set(isOn)
                        if DryRun.isOn { opensAtLogin = isOn } else { look() }
                    }))
                }
                Divide()
                ToggleRow(L("Window always on top"), L("Next to a movie, for example"), isOn: $settings.staysOnTop)
            }
            Part(title: L("Tell me when")) {
                Rows {
                    ToggleRow(L("Somebody's headphones are gone"), L("A small plate in the corner of the screen, whatever app is in front"), isOn: $model.settings.general.notifyDisconnected)
                    Divide()
                    ToggleRow(L("The battery is low"), isOn: $model.settings.general.notifyLowBattery)
                }
            }
            KeysDrawer(model: model, notices: notices)
            TuningDrawer(model: model)
        }
        .onAppear(perform: look)
    }

    private var loginNotes: [String] { [L("So that headphones never have to wait for me"), L("Allow Tandem Sound in System Settings, General, Login Items")] }

    private func themes(_ value: Binding<AppTheme>) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(AppTheme.allCases, id: \.self) { theme in
                PictureChoice(title: theme.title, isSelected: value.wrappedValue == theme, radius: 13, action: { value.wrappedValue = theme }) { ThemePicture(theme: theme).padding(4) }
            }
        }
    }

    private func look() {
        opensAtLogin = LoginItem.isOn
        loginNeedsApproval = LoginItem.needsApproval
    }
}

extension CloseAction {
    var title: String {
        switch self {
        case .menuBar: return L("Goes to the menu bar")
        case .dock: return L("Stays in the Dock")
        case .quit: return L("Quits for good")
        }
    }

    /// "hasIcon": without the icon in the menu bar the app could not be found there.
    func note(hasIcon: Bool) -> String {
        switch self {
        case .menuBar: return hasIcon ? L("The icon leaves the Dock, the sound goes on. The app waits in the menu bar and is back in a second.") : L("The icon in the menu bar is off, so I stay in the Dock.")
        case .dock: return L("As with most apps: the dot under the icon shows that it is running.")
        case .quit: return L("Then macOS plays in one pair again, and the sound is back where it was.")
        }
    }
}

/// The red button of a window, as macOS shows it under the pointer.
private struct RedButtonSign: View {
    var body: some View {
        Circle()
            .fill(Tone(0xFF5F57).color)
            .overlay(Circle().strokeBorder(Tone(0xE0443E).color, lineWidth: 0.75))
            .overlay(Image(systemName: "xmark").font(.system(size: 7, weight: .black)).foregroundStyle(Tone(0x5A0A06).color))
            .frame(width: Metrics.redButton, height: Metrics.redButton)
            .accessibilityHidden(true)
    }
}

/// One of several answers, with an explanation.
private struct ChoiceRow: View {
    let title: String
    let note: String
    let others: [String]
    let isChosen: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            SettingsRow(title: title, note: note, others: others, sign: { mark }) { EmptyView() }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var mark: some View {
        Circle().strokeBorder((isChosen ? palette.accent : palette.secondary).color, lineWidth: isChosen ? 5.5 : 1.5).frame(width: Metrics.mark, height: Metrics.mark).accessibilityHidden(true)
    }
}

/// A picture with its name under it: a theme or an icon.
struct PictureChoice<Picture: View>: View {
    let title: String
    let isSelected: Bool
    /// The corner radius of the ring around the chosen picture.
    let radius: CGFloat
    let action: () -> Void
    @ViewBuilder let picture: () -> Picture
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture().overlay { if isSelected { RoundedRectangle(cornerRadius: radius, style: .continuous).inset(by: 1).stroke(palette.accent.color, lineWidth: 2) } }
                Text(verbatim: title)
            }
        }
        .buttonStyle(NameStyle(isSelected: isSelected))
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private struct NameStyle: ButtonStyle {
        let isSelected: Bool
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isSelected: isSelected) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isSelected: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            configuration.label
                // One weight: bolder words may need another line and move what is under them.
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle((isSelected ? palette.accent : isHovered ? palette.text : palette.secondary).color)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .opacity(!isEnabled ? 0.5 : configuration.isPressed ? 0.7 : 1)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

/// A small window in the colors of a theme.
private struct ThemePicture: View {
    let theme: AppTheme

    var body: some View {
        let own = Palette(theme), shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        HStack(spacing: 0) {
            own.sidebar.color.frame(width: 22)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(own.text.color.opacity(0.85)).frame(width: 30, height: 4)
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(own.card.color)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(own.line.color, lineWidth: 1))
                Capsule().fill(own.onFill).frame(height: 9)
            }
            .padding(7)
        }
        .frame(height: Metrics.theme)
        .background(LinearGradient(colors: own.window.colors, startPoint: .top, endPoint: .bottom))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        .accessibilityHidden(true)
    }
}
