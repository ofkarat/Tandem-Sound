// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// A row of a card: a sign, a title with an explanation under it, and a control.
struct SettingsRow<Sign: View, Control: View>: View {
    let title: String
    var note: String?
    /// The other explanations that may stand here: the row has room for the longest from the beginning.
    var others: [String] = []
    @ViewBuilder var sign: () -> Sign
    @ViewBuilder var control: () -> Control
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: Metrics.rowGap) {
            sign().opacity(isEnabled ? 1 : 0.55)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle((isEnabled ? palette.text : palette.secondary).color)
                if let note { Steady(note, others: others).font(.system(size: 11.5)).foregroundStyle(palette.secondary.color) }
            }
            .opacity(isEnabled ? 1 : 0.7)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.vertical, 9)
        .frame(minHeight: note == nil ? Metrics.row : Metrics.noteRow)
    }
}

extension SettingsRow where Sign == EmptyView {
    init(title: String, note: String? = nil, others: [String] = [], @ViewBuilder control: @escaping () -> Control) {
        self.init(title: title, note: note, others: others, sign: { EmptyView() }, control: control)
    }
}

/// A text that may change without moving what stands under it.
struct Steady: View {
    let text: String
    let others: [String]

    init(_ text: String, others: [String]) { (self.text, self.others) = (text, others) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(others, id: \.self) { Text(verbatim: $0).hidden() }
            Text(verbatim: text)
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: text))
    }
}

/// The rows of a card. "hasSigns": somewhere a button with a sign stands at the end, and the other rows leave its place free.
struct Rows<Content: View>: View {
    var hasSigns = false
    var isRed = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        Card(padding: 0, isRed: isRed) { VStack(alignment: .leading, spacing: 0, content: content).padding(.horizontal, Metrics.rowMargin) }
            .environment(\.leavesRoomForSign, hasSigns)
            .environment(\.bleed, Metrics.rowMargin)
    }
}

/// Rows that are seldom needed. They stay behind their title until somebody looks for them.
struct Drawer<Content: View>: View {
    let title: String
    var note: String?
    var hasSigns = false
    @ViewBuilder let content: () -> Content
    @UIState private var isOpen = false
    @Environment(\.palette) private var palette

    var body: some View {
        Rows(hasSigns: hasSigns) {
            Button { isOpen.toggle() } label: {
                SettingsRow(title: title, note: note) {
                    Image(systemName: "chevron.down").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(palette.secondary.color).rotationEffect(.degrees(isOpen ? 180 : 0)).frame(width: Metrics.sign)
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            if isOpen {
                Divide()
                content()
            }
        }
    }
}

private struct SignRoomKey: EnvironmentKey { static let defaultValue = false }

private extension EnvironmentValues {
    var leavesRoomForSign: Bool {
        get { self[SignRoomKey.self] }
        set { self[SignRoomKey.self] = newValue }
    }
}

/// The end of a row: a list, a key or a button, and the signs after it. The fields of a card begin and end on the same lines.
struct RowEnd<Field: View>: View {
    var signs: [RowSign] = []
    @ViewBuilder let field: () -> Field
    @Environment(\.leavesRoomForSign) private var leavesRoom

    var body: some View {
        let place = Metrics.sign + Metrics.signGap
        HStack(spacing: Metrics.signGap) {
            field().frame(width: Metrics.field.width - CGFloat(max(0, signs.count - 1)) * place, height: Metrics.field.height)
            ForEach(signs.indices, id: \.self) { signs[$0] }
        }
        .padding(.trailing, signs.isEmpty && leavesRoom ? place : 0)
    }
}

extension RowEnd where Field == PushButton {
    init(_ title: String, isRed: Bool = false, isReady: Bool = true, signs: [RowSign] = [], action: @escaping () -> Void) {
        self.init(signs: signs) { PushButton(push: Push(title: title, isRed: isRed, isReady: isReady, action: action)) }
    }
}

/// A slider with its value, as wide as any other field.
struct SliderField: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.01
    var tone: Tone?
    /// The left ear is on the left in every language.
    var keepsSides = false
    let text: (Double) -> String
    @Environment(\.palette) private var palette
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        HStack(spacing: Metrics.gap) {
            ThemeSlider(label: label, value: $value, range: range, step: step, tone: tone).environment(\.layoutDirection, keepsSides ? .leftToRight : direction)
            Text(verbatim: text(value)).font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundStyle(palette.secondary.color).lineLimit(1).minimumScaleFactor(0.7).frame(width: Metrics.sliderValue, alignment: .trailing)
        }
    }
}

/// A row with a slider.
struct SliderRow: View {
    let title: String
    var note: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.01
    var keepsSides = false
    let text: (Double) -> String

    var body: some View {
        SettingsRow(title: title, note: note) { RowEnd { SliderField(label: title, value: $value, range: range, step: step, keepsSides: keepsSides, text: text) } }
    }
}

/// A row that is switched on and off.
struct ToggleRow<Sign: View>: View {
    let title: String
    var note: String?
    @Binding var isOn: Bool
    @ViewBuilder var sign: () -> Sign

    var body: some View { SettingsRow(title: title, note: note, sign: sign) { RowToggle(title: title, isOn: $isOn) } }
}

extension ToggleRow where Sign == EmptyView {
    init(_ title: String, _ note: String? = nil, isOn: Binding<Bool>) { self.init(title: title, note: note, isOn: isOn) { EmptyView() } }
}

struct RowToggle: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View { Toggle(isOn: $isOn) { Text(verbatim: title) }.toggleStyle(ThemeToggleStyle()) }
}

/// A button that is only a sign: remove, put back.
struct RowSign: View {
    let symbol: String
    let title: String
    var isReady = true
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)) }
            .buttonStyle(Style())
            .disabled(!isReady)
            .help(title)
            .accessibilityLabel(Text(verbatim: title))
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.fieldCorner, style: .continuous)
            configuration.label
                .foregroundStyle((isEnabled && isHovered ? palette.text : palette.secondary).color)
                .opacity(isEnabled ? 1 : 0.4)
                .frame(width: Metrics.sign, height: Metrics.sign)
                .background((!isEnabled ? palette.card : configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button).color, in: shape)
                .overlay { if palette.increased { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}

/// The tile with a sign at the beginning of a row.
struct SignTile<Sign: View>: View {
    var isRed = false
    @ViewBuilder var sign: () -> Sign
    @Environment(\.palette) private var palette

    var body: some View {
        sign()
            .foregroundStyle((isRed ? palette.onRed : palette.accent).color)
            .frame(width: Metrics.tile, height: Metrics.tile)
            .background((isRed ? palette.red : palette.button).color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A card with its heading above it.
struct Part<Content: View>: View {
    var title: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.heading) {
            if let title { Heading(title).padding(.leading, 4) }
            content()
        }
    }
}

/// A short line with a dot in front of it, and a word in bold at its beginning.
struct Point: View {
    let title: String?
    let text: String

    init(_ text: String) { title = nil; self.text = text }
    init(_ title: String, _ text: String) { self.title = title; self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "•").accessibilityHidden(true)
            (title.map { Text(verbatim: $0 + " ").bold() + Text(verbatim: text) } ?? Text(verbatim: text)).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
    }
}

/// What all sheets have in common: the title, the color, the margins and one of two widths.
struct SheetFace<Content: View>: View {
    let title: String
    var width = Metrics.message
    @ViewBuilder var content: () -> Content
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title).font(.system(size: 16, weight: .bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).padding(.bottom, 14)
            content()
        }
        .padding(Metrics.sheetMargin)
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .background(palette.panel.color.ignoresSafeArea())
    }
}
