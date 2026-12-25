// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

// The controls of all windows, drawn in the colors of the theme. Each one has all its states:
// usual, under the pointer, pressed, chosen and inactive. None of them gets a ring: it would stay there after the click.

// MARK: - Surfaces

/// A card with one part of a window.
struct Card<Content: View>: View {
    var padding = Metrics.cardMargin
    var isRed = false
    @ViewBuilder var content: () -> Content
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((isRed ? palette.redCard : palette.card).color, in: shape)
            .overlay(shape.strokeBorder((isRed ? palette.redLine : palette.line).color, lineWidth: 1))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous) }
}

/// The small heading of a card or of a part of the settings.
struct Heading: View {
    let text: String
    @Environment(\.palette) private var palette

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(palette.secondary.color)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A line between the rows of a card, from edge to edge.
struct Divide: View {
    @Environment(\.palette) private var palette
    @Environment(\.bleed) private var bleed
    var body: some View { palette.line.color.frame(height: 1).padding(.horizontal, -bleed).accessibilityHidden(true) }
}

private struct BleedKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    /// How far the lines of a card reach over its rows.
    var bleed: CGFloat {
        get { self[BleedKey.self] }
        set { self[BleedKey.self] = newValue }
    }
}

// MARK: - Buttons

/// A button with words on it: what it says and what it does.
struct Push {
    var symbol: String?
    let title: String
    var isMain = false
    /// There is no way back.
    var isRed = false
    var isReady = true
    var help = ""
    var shortcut: KeyboardShortcut?
    let action: () -> Void

    /// The room its sign and its words take.
    var width: CGFloat { Fit.width(title) + (symbol == nil ? 0 : Metrics.buttonSign) + Metrics.buttonEdges }
}

/// Fills the width it is given: a row, a bar or a sheet decides how wide its buttons are.
struct PushButton: View {
    let push: Push
    var height = Metrics.button
    /// The letters of a whole row become smaller together.
    var scale: CGFloat = 1

    var body: some View {
        Button(action: push.action) {
            HStack(spacing: 7) {
                if let symbol = push.symbol { Image(systemName: symbol).font(.system(size: 12.5 * scale, weight: .semibold)) }
                Text(verbatim: push.title)
            }
        }
        .buttonStyle(PushStyle(isMain: push.isMain, isRed: push.isRed, height: height, scale: scale))
        .keyboardShortcut(push.shortcut)
        .disabled(!push.isReady)
        .help(push.help)
    }
}

/// The look of all buttons with words. The main one is in the color of the theme.
struct PushStyle: ButtonStyle {
    var isMain = false
    var isRed = false
    var height = Metrics.button
    var scale: CGFloat = 1

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isMain: isMain, isRed: isRed, height: height, scale: scale) }

    private struct Face: View {
        let configuration: Configuration
        let isMain: Bool
        let isRed: Bool
        let height: CGFloat
        let scale: CGFloat
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            // While there is nothing to press, it is as gray as the others.
            let isLit = isMain && isEnabled, isAlert = isRed && isEnabled
            configuration.label
                .font(.system(size: 13 * scale, weight: isMain ? .semibold : .medium))
                .foregroundStyle((!isEnabled ? palette.secondary : isRed ? palette.onRed : isMain ? palette.onText : palette.text).color)
                .opacity(isEnabled ? 1 : 0.55)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background { if isAlert { Capsule().fill(palette.red.color).brightness(configuration.isPressed ? -0.09 : isHovered ? -0.04 : 0) } else if isLit { Capsule().fill(palette.onFill).brightness(configuration.isPressed ? -0.07 : isHovered ? 0.035 : 0) } else { Capsule().fill(fill.color) } }
                .overlay { if !isLit && !isAlert || palette.increased { Capsule().strokeBorder(palette.line.color, lineWidth: 1) } }
                .contentShape(Capsule())
                .onHover { isHovered = $0 }
        }

        private var fill: Tone { isEnabled ? configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button : palette.card }
    }
}

/// Round buttons with a sign: the window, the settings, the links, silence for everybody.
struct RoundButtonStyle: ButtonStyle {
    var size = Metrics.panelButton
    var isOn = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, size: size, isOn: isOn) }

    private struct Face: View {
        let configuration: Configuration
        let size: CGFloat
        let isOn: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle((isOn ? palette.onText : isEnabled ? palette.text : palette.secondary).color)
                .opacity(isEnabled ? 1 : 0.55)
                .frame(width: size, height: size)
                .background {
                    if isOn { Circle().fill(palette.onFill).brightness(configuration.isPressed ? -0.07 : isHovered ? 0.035 : 0) } else {
                        Circle().fill((!isEnabled ? palette.button : configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button).color)
                    }
                }
                .overlay { if palette.increased { Circle().strokeBorder(palette.line.color, lineWidth: 1) } }
                .contentShape(Circle())
                .onHover { isHovered = $0 }
        }
    }
}

// MARK: - Switches

/// Two or more choices side by side: "Quick | Standard | Full".
struct Segments<Value: Hashable>: View {
    let label: String
    let choices: [(value: Value, title: String)]
    @Binding var selection: Value
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { area in
            let scale = Fit.scale(choices.map { Fit.width($0.title) + Metrics.buttonEdges }, in: (area.size.width - 2 * Metrics.segmentsMargin) / CGFloat(max(1, choices.count)))
            HStack(spacing: 0) {
                ForEach(choices, id: \.value) { choice in
                    Button { selection = choice.value } label: { Text(verbatim: choice.title) }
                        .buttonStyle(SegmentStyle(selected: selection == choice.value, scale: scale))
                        .accessibilityAddTraits(selection == choice.value ? .isSelected : [])
                }
            }
            .padding(Metrics.segmentsMargin)
        }
        .frame(height: Metrics.segments)
        .background(palette.track.color, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.line.color, lineWidth: palette.look.isDark || palette.increased ? 1 : 0))
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: label))
    }

    private struct SegmentStyle: ButtonStyle {
        let selected: Bool
        let scale: CGFloat
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, selected: selected, scale: scale) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let scale: CGFloat
        @Environment(\.palette) private var palette
        @UIState private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 13 * scale, weight: selected ? .semibold : .medium))
                .foregroundStyle((selected || isHovered ? palette.text : palette.secondary).color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if selected {
                        Capsule().fill(palette.trackSelected.color)
                            .shadow(color: .black.opacity(palette.look.isDark ? 0 : 0.14), radius: 1.5, y: 1)
                    }
                }
                .opacity(configuration.isPressed && !selected ? 0.7 : 1)
                .contentShape(Capsule())
                .onHover { isHovered = $0 }
        }
    }
}

/// The switch of a row in the settings.
struct ThemeToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { EmptyView() }
            .buttonStyle(Face(isOn: configuration.isOn))
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }

    private struct Face: ButtonStyle {
        let isOn: Bool
        func makeBody(configuration: Configuration) -> some View { Knob(isOn: isOn, isPressed: configuration.isPressed) }
    }

    private struct Knob: View {
        let isOn: Bool
        let isPressed: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @UIState private var isHovered = false

        var body: some View {
            Capsule()
                .fill(isOn ? AnyShapeStyle(palette.onFill) : AnyShapeStyle(palette.switchOff.color))
                .brightness(isPressed ? -0.07 : isHovered && isEnabled ? 0.03 : 0)
                .overlay { if !isOn || palette.increased { Capsule().strokeBorder(palette.line.color, lineWidth: 1) } }
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white)
                        .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                        .padding(2.5)
                }
                .frame(width: Metrics.toggle.width, height: Metrics.toggle.height)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Capsule())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOn)
                .onHover { isHovered = $0 }
        }
    }
}

// MARK: - Pop-up list

/// A list that opens under its current value. As wide as its place, whatever is chosen.
struct PopUp<Value: Hashable>: View {
    let label: String
    let choices: [(value: Value, title: String)]
    @Binding var selection: Value
    /// The sign that says what the list is about, where no words do.
    var symbol: String?
    /// The icon of a program before its name.
    var picture: ((Value) -> NSImage?)?

    var body: some View {
        let title = choices.first { $0.value == selection }?.title ?? ""
        Menu {
            Picker(selection: $selection) {
                ForEach(choices, id: \.value) { choice in
                    Label { Text(verbatim: choice.title) } icon: { if let image = picture?(choice.value) { Image(nsImage: image) } }.tag(choice.value)
                }
            } label: { Text(verbatim: label) }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
                if let image = picture?(selection) { Image(nsImage: image).accessibilityHidden(true) }
                Text(verbatim: title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FieldStyle())
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: title))
    }
}

/// The face of a list and of everything that stands in the place of one.
struct FieldStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.fieldCorner, style: .continuous)
            configuration.label
                .foregroundStyle((isEnabled ? palette.text : palette.secondary).color)
                .opacity(isEnabled ? 1 : 0.55)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: Metrics.field.height, maxHeight: Metrics.field.height)
                .background((!isEnabled ? palette.card : configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button).color, in: shape)
                .overlay { if palette.increased || !isEnabled { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}
