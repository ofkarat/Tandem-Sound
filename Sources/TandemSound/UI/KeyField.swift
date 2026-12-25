// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The key of something, after the beginning that all shortcuts share. A click, and the next key is taken, whether alone or with
/// the modifiers held. Esc and a click elsewhere leave everything as it was, Delete takes the key away.
struct KeyField: View {
    let label: String
    let start: KeyStart
    let key: UInt32?
    let choose: (UInt32?) -> Void
    @UIState private var monitor: Any?

    private var isListening: Bool { monitor != nil }

    var body: some View {
        Button { if isListening { stop() } else { listen() } } label: {
            HStack(spacing: 8) {
                if isListening || key != nil { Text(verbatim: start.text).kerning(1.5).fontWeight(.regular).opacity(isListening ? 1 : 0.8) }
                Text(verbatim: isListening ? L("press a key…") : key.map(KeyCombo.name) ?? L("No key")).fontWeight(key == nil && !isListening ? .regular : .semibold)
            }
            // Keys are written from left to right in every language.
            .environment(\.layoutDirection, .leftToRight)
        }
        .buttonStyle(Style(isListening: isListening, isEmpty: key == nil))
        .help(L("Click and press a key. Esc changes nothing, ⌫ leaves it without a key."))
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: key.map { KeyCombo($0, start).text } ?? L("No key")))
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func listen() {
        HotKeys.isPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            guard event.type == .keyDown else {
                DispatchQueue.main.async(execute: stop)
                return event
            }
            switch Int(event.keyCode) {
            case kVK_Escape: break
            case kVK_Delete: choose(nil)
            default: choose(UInt32(event.keyCode))
            }
            stop()
            return nil
        }
    }

    private func stop() {
        guard let old = monitor else { return }
        NSEvent.removeMonitor(old)
        monitor = nil
        HotKeys.isPaused = false
    }

    private struct Style: ButtonStyle {
        let isListening: Bool
        let isEmpty: Bool
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isListening: isListening, isEmpty: isEmpty) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isListening: Bool
        let isEmpty: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.fieldCorner, style: .continuous)
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle((isListening ? palette.accent : isEmpty || !isEnabled ? palette.secondary : palette.text).color)
                .opacity(isEnabled ? 1 : 0.55)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: Metrics.field.height, maxHeight: Metrics.field.height)
                .background((!isEnabled ? palette.card : configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button).color, in: shape)
                .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}

/// Gives the keys away: one key does one thing.
@MainActor
struct KeyKeeper {
    let model: AppModel
    let notices: Notices

    /// What macOS keeps for itself stays with it. From everything else of Tandem Sound the key is taken, and the window says from what.
    func set(_ key: UInt32?, for action: HotkeyAction) {
        if let key {
            let keys = model.settings.keys, combo = KeyCombo(key, keys.keyStart)
            guard !HotKeys.isTaken(combo) else { return notices.show(L("macOS keeps %@ for itself. Choose another key", combo.text), isTrouble: true) }
            if let owner = HotkeyAction.allCases.first(where: { $0 != action && keys.codes[$0.rawValue] == key }) { notices.show(L("%1$@ was taken: “%2$@”. Now it works here", combo.text, owner.title)) }
        }
        model.settings.keys.setKey(key, for: action)
    }

    /// Every shortcut has another beginning now. One of them may be a key of macOS.
    func setStart(_ start: KeyStart) {
        guard start != model.settings.keys.keyStart else { return }
        model.settings.keys.keyStart = start
        let taken = model.settings.keys.codes.values.map { KeyCombo($0, start) }.filter(HotKeys.system().contains)
        if !taken.isEmpty { notices.show(L("macOS keeps %@ for itself. Choose another key", Fmt.list(taken.map(\.text).sorted())), isTrouble: true) }
    }

    /// The beginning or the key of an action is not as it was on the first day.
    var isChanged: Bool { model.settings.keys.keyStart != .standard || model.settings.keys.codes != KeySettings.standard }

    func reset() { (model.settings.keys.keyStart, model.settings.keys.codes) = (.standard, KeySettings.standard) }
}

/// A row with the key of an action and the way back to the usual one.
struct KeyRow: View {
    let action: HotkeyAction
    @ObservedObject var model: AppModel
    let keeper: KeyKeeper

    var body: some View {
        let keys = model.settings.keys, key = keys.codes[action.rawValue]
        SettingsRow(title: action.title) {
            RowEnd(signs: [.reset(isReady: key != action.standard) { keeper.set(action.standard, for: action) }]) { KeyField(label: action.title, start: keys.keyStart, key: key) { keeper.set($0, for: action) } }
        }
    }
}

extension HotkeyAction {
    var title: String {
        switch self {
        case .talk: return L("Let's talk")
        case .toggleAll: return L("Silence for everybody")
        case .masterUp: return L("Louder for everybody")
        case .masterDown: return L("Quieter for everybody")
        case .gather: return L("Connect both")
        case .showWindow: return L("Open Window")
        }
    }
}

extension RowSign {
    /// "isReady": it is not as it was on the first day.
    static func reset(isReady: Bool, _ action: @escaping () -> Void) -> RowSign { RowSign(symbol: "arrow.counterclockwise", title: L("Default"), isReady: isReady, action: action) }
}

/// The modifiers all shortcuts begin with, each of them on or off.
struct KeyStartField: View {
    let start: KeyStart
    let choose: (KeyStart) -> Void
    /// The last two stay, and so does the last of Control and Command.
    let refuse: () -> Void

    private static let names = ["⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command"]

    var body: some View {
        HStack(spacing: Metrics.signGap) {
            ForEach(KeyStart.signs, id: \.mark) { sign in
                let isOn = start.marks & sign.mark != 0
                Button { if let new = start.turning(sign.mark) { choose(new) } else { refuse() } } label: { Text(verbatim: sign.text) }
                    .buttonStyle(Style(isOn: isOn))
                    .accessibilityLabel(Text(verbatim: Self.names[sign.text] ?? sign.text))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private struct Style: ButtonStyle {
        let isOn: Bool
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isOn: isOn) }
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @UIState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Metrics.fieldCorner, style: .continuous)
            configuration.label
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle((isOn ? palette.onText : palette.text).color)
                .frame(maxWidth: .infinity, minHeight: Metrics.sign, maxHeight: Metrics.sign)
                .background {
                    if isOn { shape.fill(palette.onFill).brightness(configuration.isPressed ? -0.07 : isHovered ? 0.035 : 0) } else { shape.fill((configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button).color) }
                }
                .overlay { if !isOn || palette.increased { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}
