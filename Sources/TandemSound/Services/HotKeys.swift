// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Carbon.HIToolbox

/// Keys that work in every program. macOS itself tells about them, so no key press is ever read here.
/// Only the main thread asks for them.
enum HotKeys {
    struct Entry {
        let keys: KeyCombo
        let action: () -> Void
    }

    /// While new keys are being chosen the old ones are ordinary keys.
    static var isPaused = false { didSet { if isPaused != oldValue { register() } } }

    private static var entries: [Entry] = []
    private static var keys: [EventHotKeyRef] = []
    private static var handler: EventHandlerRef?
    private static let signature: OSType = 0x54_53_4E_44

    static func set(_ new: [Entry]) {
        entries = new
        register()
    }

    // MARK: Taken by somebody else

    /// macOS keeps these keys for itself, or does not give them away.
    static func isTaken(_ keys: KeyCombo) -> Bool {
        if system().contains(keys) { return true }
        // What is registered here already is ours.
        guard isPaused || !entries.contains(where: { $0.keys == keys }) else { return false }
        var key: EventHotKeyRef?
        let status = RegisterEventHotKey(keys.key, keys.modifiers, EventHotKeyID(signature: signature, id: .max), GetEventDispatcherTarget(), 0, &key)
        if let key { UnregisterEventHotKey(key) }
        return status != noErr
    }

    /// The shortcuts that are switched on in System Settings, Keyboard.
    static func system() -> Set<KeyCombo> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(keys.compactMap { item -> KeyCombo? in
            guard item[kHISymbolicHotKeyEnabled] as? Bool == true, let key = item[kHISymbolicHotKeyCode] as? Int, let marks = item[kHISymbolicHotKeyModifiers] as? Int, (0..<0xFFFF).contains(key) else { return nil }
            return KeyCombo(UInt32(key), KeyStart(marks: KeyStart.signs.reduce(0) { $0 | UInt32(truncatingIfNeeded: marks) & $1.mark }))
        })
    }

    // MARK: Listening

    private static func register() {
        keys.forEach { UnregisterEventHotKey($0) }
        keys = []
        guard !isPaused, !entries.isEmpty else { return }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                let number = Int(id.id)
                if HotKeys.entries.indices.contains(number) { HotKeys.entries[number].action() }
                return noErr
            }, 1, &type, nil, &handler)
        }
        for (number, entry) in entries.enumerated() {
            var key: EventHotKeyRef?
            RegisterEventHotKey(entry.keys.key, entry.keys.modifiers, EventHotKeyID(signature: signature, id: UInt32(number)), GetEventDispatcherTarget(), 0, &key)
            if let key { keys.append(key) }
        }
    }
}
