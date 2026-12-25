// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// The report at the lower edge.
struct NoticeView: View {
    @ObservedObject var notices: Notices
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let notice = notices.notice {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                Button { notices.hide() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: notice.isTrouble ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(palette.accent.color)
                        Text(verbatim: notice.text).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.leading).lineLimit(3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(palette.panel.color, in: shape)
                    .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: Metrics.notice)
                .padding(.horizontal, Metrics.sheetMargin)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .id(notice.id)
            }
        }
        .animation(.easeOut(duration: 0.2), value: notices.notice)
    }
}

/// The bar at the lower edge of a page, always in view: the main button takes a third of it, and what is turned most often the rest.
struct BottomBar<Rest: View>: View {
    let push: Push
    @ViewBuilder let rest: () -> Rest
    @Environment(\.palette) private var palette
    @Environment(\.room) private var room

    var body: some View {
        GeometryReader { area in
            let button = area.size.width / 3
            HStack(spacing: 2 * Metrics.rowGap) {
                rest().frame(maxWidth: .infinity)
                PushButton(push: push, height: Metrics.bar, scale: Fit.scale([push.width], in: button)).frame(width: button)
            }
        }
        .frame(height: Metrics.bar)
        .frame(maxWidth: Metrics.column)
        .padding(.horizontal, room.margin)
        .padding(.top, Metrics.barTop)
        .padding(.bottom, Metrics.barBottom)
        .frame(maxWidth: .infinity)
        .background { palette.panel.color.opacity(palette.opaque ? 1 : 0.55).accessibilityHidden(true) }
        .overlay(alignment: .top) { Divide() }
    }
}

/// A slider in the colors of the theme.
struct ThemeSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.01
    /// The color of somebody's headphones instead of that of the theme.
    var tone: Tone?
    @Environment(\.palette) private var palette
    @Environment(\.layoutDirection) private var direction
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { area in
            let knob = Metrics.sliderKnob, room = area.size.width - knob
            let share = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            ZStack(alignment: .leading) {
                Capsule().fill(palette.switchOff.color).frame(height: Metrics.sliderLine)
                Capsule().fill(tone.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(palette.onFill)).frame(width: room * share + knob / 2, height: Metrics.sliderLine)
                Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .overlay { if palette.increased { Circle().strokeBorder(palette.line.color, lineWidth: 1) } }
                    .frame(width: knob, height: knob)
                    .offset(x: room * share)
            }
            .frame(maxHeight: .infinity)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                var part = Double((drag.location.x - knob / 2) / max(1, room))
                if direction == .rightToLeft { part = 1 - part }
                set(range.lowerBound + min(max(part, 0), 1) * (range.upperBound - range.lowerBound))
            })
        }
        .frame(height: Metrics.slider)
        .focusable(true, interactions: .activate)
        .onMoveCommand { move in
            switch move {
            case .left: set(value - step * (direction == .rightToLeft ? -1 : 1))
            case .right: set(value + step * (direction == .rightToLeft ? -1 : 1))
            case .down: set(value - step)
            case .up: set(value + step)
            default: break
            }
        }
        .accessibilityRepresentation { Slider(value: $value, in: range, step: step) { Text(verbatim: label) } }
    }

    private func set(_ new: Double) {
        let rounded = min(max((new / step).rounded() * step, range.lowerBound), range.upperBound)
        if rounded != value { value = rounded }
    }
}

/// A page or a list with nothing in it yet: a sign, what it is for, and what to press.
struct EmptyNote: View {
    let symbol: String
    let title: String
    var text: String?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(palette.accent.color)
                .frame(width: Metrics.emptySign, height: Metrics.emptySign)
                .background(palette.button.color, in: Circle())
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(verbatim: title).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
            if let text { Text(verbatim: text).font(.system(size: 13)).foregroundStyle(palette.secondary.color).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: Metrics.words) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

/// A question with one action.
struct QuestionSheet: View {
    let title: String
    let text: String
    let action: String
    var isRed = false
    let close: () -> Void
    let perform: () -> Void

    var body: some View {
        SheetFace(title: title) {
            Text(verbatim: text).font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            SheetButtons(action: action, isRed: isRed, cancel: close) { close(); perform() }
        }
    }
}

/// The buttons of a sheet at its lower corner, all as wide as the longest of them. "others": what else may stand on them later.
struct SheetBar: View {
    let buttons: [Push]
    var others: [String] = []

    var body: some View {
        let width = max(Metrics.sheetButton.width, ((buttons.map(\.title) + others).map { Fit.width($0) }.max() ?? 0) + Metrics.buttonEdges + Metrics.buttonAir)
        HStack(spacing: Metrics.gap) {
            Spacer(minLength: 0)
            ForEach(buttons.indices, id: \.self) { PushButton(push: buttons[$0], height: Metrics.sheetButton.height).frame(maxWidth: width) }
        }
        .padding(.top, 18)
    }
}

/// "Cancel" and what the sheet is for.
struct SheetButtons: View {
    let action: String
    /// Red: Return does not press it, a hand has to.
    var isRed = false
    var isReady = true
    let cancel: () -> Void
    let perform: () -> Void

    var body: some View {
        SheetBar(buttons: [Push(title: L("Cancel"), shortcut: .cancelAction, action: cancel), Push(title: action, isMain: !isRed, isRed: isRed, isReady: isReady, shortcut: isRed ? nil : .defaultAction, action: perform)])
    }
}

/// One line to write a name in.
struct NameField: View {
    let label: String
    let hint: String
    @Binding var text: String
    /// The sheet begins with this field.
    var isFirst = true
    var height = Metrics.input
    @FocusState private var isFocused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        TextField(text: $text, prompt: Text(verbatim: hint).foregroundColor(palette.secondary.color)) { Text(verbatim: label) }
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .padding(.horizontal, 11)
            .frame(height: height)
            .background(palette.field.color, in: shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
            .focused($isFocused)
            .onAppear { isFocused = isFirst }
    }

    static func clean(_ text: String) -> String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }
}
