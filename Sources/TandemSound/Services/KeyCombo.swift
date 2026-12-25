// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Carbon.HIToolbox

/// What every shortcut begins with: at least two of the four modifiers, and one of them Control or Command. So it never gets in the way of typing.
struct KeyStart: Equatable {
    /// The modifiers as Carbon counts them.
    let marks: UInt32

    static let signs: [(text: String, mark: UInt32)] = [("⌃", UInt32(controlKey)), ("⌥", UInt32(optionKey)), ("⇧", UInt32(shiftKey)), ("⌘", UInt32(cmdKey))]
    static let standard = KeyStart(marks: UInt32(controlKey | optionKey | cmdKey))

    var isGood: Bool { Self.signs.filter { marks & $0.mark != 0 }.count >= 2 && marks & UInt32(controlKey | cmdKey) != 0 }
    var text: String { Self.signs.filter { marks & $0.mark != 0 }.map(\.text).joined() }

    /// Nil: without this one there would be too few.
    func turning(_ mark: UInt32) -> KeyStart? {
        let new = KeyStart(marks: marks ^ mark)
        return new.isGood ? new : nil
    }
}

/// The beginning of all shortcuts and one key.
struct KeyCombo: Codable, Hashable {
    /// The number of the key and the marks of the modifiers, as Carbon counts them.
    var key: UInt32
    var modifiers: UInt32

    init(_ key: UInt32, _ start: KeyStart) { (self.key, modifiers) = (key, start.marks) }

    /// "⌃⌥⌘H".
    var text: String { KeyStart(marks: modifiers).text + Self.name(key) }

    private static let function = Dictionary(uniqueKeysWithValues: [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20].enumerated().map { ($1, "F\($0 + 1)") })
    private static let signs = [kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "␣", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                                kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟"]

    /// What is written on the key, in Latin letters whatever language is being typed in.
    static func name(_ key: UInt32) -> String {
        if let sign = function[Int(key)] ?? signs[Int(key)] { return sign }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let place = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let layout = Unmanaged<CFData>.fromOpaque(place).takeUnretainedValue() as Data
        var dead: UInt32 = 0, letters = [UniChar](repeating: 0, count: 4), count = 0
        let status = layout.withUnsafeBytes { bytes -> OSStatus in
            guard let start = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(start, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &count, &letters)
        }
        return status == noErr && count > 0 ? String(utf16CodeUnits: letters, count: count).uppercased() : "?"
    }
}
