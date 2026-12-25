// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

@MainActor func batteryTests() async {
    let clock = FakeClock(), service = BatteryService(profiler: SystemProfilerBluetooth()), pods = "aa"
    service.clock = { clock.now }
    /// What is shown now: left, right, the case, a single battery.
    func shown() -> [Int?] { service.recompute(); let b = service.merged[pods] ?? BatteryInfo(); return [b.left, b.right, b.caseLevel, b.single] }

    await test("the case reports only while it is open: closed, it keeps its last value, and the earbuds do not") {
        let here = [BatteryService.Target(address: pods, names: [], appleModel: 0x2027)]
        // Nobody asks the real headphones: they are gone again before that.
        defer { service.targets = [] }
        service.targets = here
        for (part, level) in [(.left, 90), (.right, 80), (.caseLevel, 60)] as [(BatteryService.Part, Int)] { service.record(pods, part, level, source: .ioBluetooth) }
        equal(shown(), [90, 80, 60, nil])
        // The evening goes on: the case lies on the table, one earbud has said nothing for a long time.
        for _ in 0..<200 { clock.run(30); service.record(pods, .left, 70, source: .ioBluetooth) }
        equal(shown(), [70, nil, 60, nil])
        service.record(pods, .caseLevel, 55, source: .ioBluetooth); equal(shown(), [70, nil, 55, nil])
        service.targets = []; service.targets = here; equal(shown(), [nil, nil, nil, nil], "gone and back again: nothing is left of the last time")
    }
    await test("the battery in words: every part, both earbuds as one, only the lowest of them") {
        Loc.apply(.en)
        defer { Loc.apply(.system) }
        func texts(_ battery: BatteryInfo) -> [String] { BatteryInfo.Detail.allCases.map { Fmt.list(battery.parts($0).map(\.text)) } }
        equal(texts(.init(left: 85, right: 80, caseLevel: 60)), ["L 85%, R 80%, case 60%", "80%, case 60%", "80%"])
        equal(texts(.init(left: 85)), ["L 85%", "85%", "85%"]); equal(texts(.init(single: 45)), ["45%", "45%", "45%"])
        equal(texts(.init(caseLevel: 10)), ["case 10%", "case 10%", "case 10%"]); equal(BatteryInfo(caseLevel: 100).symbol, "battery.100percent")
        equal(texts(.init()), ["", "", ""]); equal(BatteryInfo().text, nil)
        equal(BatteryInfo(left: 85, right: 15, caseLevel: 5).parts().map { $0.level <= AppModel.lowBattery }, [false, true, true])
    }
}
