// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Carbon.HIToolbox

@MainActor func keyTests() async {
    let model = AppModel.shared, everything = KeyStart(marks: KeyStart.signs.reduce(0) { $0 | $1.mark })
    @MainActor func fresh(_ change: (inout AppSettings) -> Void = { _ in }) -> KeyKeeper {
        var settings = AppSettings()
        change(&settings)
        model.setSettingsQuietly(settings)
        return KeyKeeper(model: model, notices: Notices())
    }
    defer { model.setSettingsQuietly(AppSettings()); Loc.apply(.system) }
    @MainActor func key(_ action: HotkeyAction) -> UInt32? { model.settings.keys.codes[action.rawValue] }

    await test("the first day: five keys with one beginning, and no two are alike") {
        let keys = KeySettings()
        equal(keys.codes.count, 5); equal(Set(keys.codes.values).count, 5); equal(keys.keyStart, .standard)
        equal(keys.combo(.talk)?.text, "⌃⌥⌘T"); equal(keys.combo(.masterUp)?.text, "⌃⌥⌘↑"); expect(keys.combo(.showWindow) == nil)
        equal(KeyCombo(122, everything).text, "⌃⌥⇧⌘F1"); equal(KeyCombo.name(49), "␣")
        var broken = keys
        broken.start = UInt32(optionKey | shiftKey)
        equal(broken.keyStart, .standard, "these two are for typing")
    }
    await test("the beginning of the shortcuts: two modifiers at least, and one of them Control or Command") {
        for marks in 0..<16 {
            let signs = KeyStart.signs.enumerated().filter { marks >> $0.offset & 1 == 1 }.map(\.element.text)
            let start = KeyStart(marks: KeyStart.signs.filter { signs.contains($0.text) }.reduce(0) { $0 | $1.mark })
            equal(start.isGood, signs.count >= 2 && (signs.contains("⌃") || signs.contains("⌘")), signs.joined())
            guard start.isGood else { continue }
            for sign in KeyStart.signs { if let new = start.turning(sign.mark) { expect(new.isGood && new != start) } else { expect(signs.contains(sign.text), "one more never hurts") } }
        }
    }
    await test("the same key does only one thing: the last choice counts, and the window says from whom it was taken") {
        Loc.apply(.en)
        let keeper = fresh()
        keeper.set(HotkeyAction.talk.standard, for: .showWindow)
        equal(key(.showWindow), HotkeyAction.talk.standard); expect(key(.talk) == nil)
        equal(keeper.notices.notice?.text, "⌃⌥⌘T was taken: “Let's talk”. Now it works here"); equal(keeper.notices.notice?.isTrouble, false)
        keeper.set(HotkeyAction.talk.standard, for: .toggleAll)
        equal(keeper.notices.notice?.text, "⌃⌥⌘T was taken: “Open Window”. Now it works here"); expect(key(.showWindow) == nil)
        keeper.set(nil, for: .toggleAll); expect(key(.toggleAll) == nil)
        keeper.set(18, for: .showWindow)
        keeper.setStart(everything); equal(model.settings.keys.combo(.showWindow)?.text, "⌃⌥⇧⌘1")
        expect(keeper.isChanged)
        keeper.reset()
        expect(!keeper.isChanged, "there is nothing more to put back")
        equal(model.settings.keys, KeySettings())
    }
    await test("a key that somebody holds already, or macOS itself: the window says so, and the old one stays") {
        let rare = KeyCombo(UInt32(kVK_F19), everything), keeper = fresh { $0.keys.keyStart = everything }
        expect(!HotKeys.isTaken(rare))
        var held: EventHotKeyRef?
        equal(RegisterEventHotKey(rare.key, rare.modifiers, EventHotKeyID(signature: 1, id: 1), GetEventDispatcherTarget(), 0, &held), noErr)
        keeper.set(rare.key, for: .talk)
        equal(key(.talk), HotkeyAction.talk.standard); equal(keeper.notices.notice?.isTrouble, true); expect(keeper.notices.notice?.text.contains(rare.text) == true)
        if let held { UnregisterEventHotKey(held) }
        keeper.set(rare.key, for: .talk); equal(key(.talk), rare.key, "free again")
        // Which ones macOS keeps, is a matter of its settings.
        for taken in HotKeys.system() where KeyStart(marks: taken.modifiers).isGood {
            let keeper = fresh { $0.keys.keyStart = KeyStart(marks: taken.modifiers) }
            keeper.set(taken.key, for: .toggleAll)
            equal(key(.toggleAll), HotkeyAction.toggleAll.standard, taken.text); equal(keeper.notices.notice?.isTrouble, true)
        }
    }
}
