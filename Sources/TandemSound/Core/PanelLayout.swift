// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A part of the panel in the menu bar.
enum PanelBlock: String, Codable, CaseIterable {
    case talk, people, everybody, scenes, programs
}

/// What the panel consists of: the blocks in their order, which of them are shown, and how it looks.
struct PanelLayout: Codable, Equatable {
    /// How much of everybody is to be seen.
    enum PeopleStyle: String, Codable, CaseIterable {
        /// The name, and among several a volume of their own.
        case slim
        /// And the switch of the sound.
        case usual
        /// And what plays, how it sounds, and when it ends.
        case full
    }

    enum Scheme: CaseIterable {
        case quick, usual, full

        var blocks: [PanelBlock] {
            switch self {
            case .quick: return [.talk, .people, .everybody]
            case .usual: return [.talk, .people, .everybody, .scenes]
            case .full: return PanelBlock.allCases
            }
        }

        var showsAbsent: Bool { self != .quick }
    }

    private(set) var order = PanelBlock.allCases
    private(set) var on = Set(Scheme.usual.blocks)
    var people = PeopleStyle.usual
    /// Under the names: the earbuds and the case.
    var showsBattery = true
    /// Among everybody also those who are not connected.
    var showsAbsent = true
    /// The name of the app with "Open Window" and "Settings".
    var hasHeader = true
    /// Nil: the theme of the window.
    var theme: String?

    /// The blocks to show, from top to bottom.
    var shown: [PanelBlock] { order.filter(on.contains) }

    /// The ready-made scheme this layout is equal to; the look does not matter.
    var scheme: Scheme? { order == PanelBlock.allCases ? Scheme.allCases.first { Set($0.blocks) == on && $0.showsAbsent == showsAbsent } : nil }

    // MARK: Changes

    mutating func choose(_ scheme: Scheme) {
        order = PanelBlock.allCases
        on = Set(scheme.blocks)
        showsAbsent = scheme.showsAbsent
    }

    /// An empty panel would be of no use: the last block stays.
    func canTurnOff(_ block: PanelBlock) -> Bool { on != [block] }

    mutating func set(_ block: PanelBlock, _ isOn: Bool) {
        if isOn { on.insert(block) } else if canTurnOff(block) { on.remove(block) }
    }

    mutating func move(from: Int, to: Int) {
        guard order.indices.contains(from), order.indices.contains(to) else { return }
        order.insert(order.remove(at: from), at: to)
    }

    // MARK: Saved

    init() {}

    /// Blocks this version does not know are left out, new ones come last.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ standard: T) -> T { (try? values.decodeIfPresent(T.self, forKey: key)) ?? standard }
        var seen: Set<PanelBlock> = []
        let known = read(.order, [String]()).compactMap(PanelBlock.init).filter { seen.insert($0).inserted }
        order = known + PanelBlock.allCases.filter { !known.contains($0) }
        let kept = Set(read(.on, [String]()).compactMap(PanelBlock.init))
        if !kept.isEmpty { on = kept }
        showsAbsent = read(.showsAbsent, true)
        showsBattery = read(.showsBattery, true)
        people = read(.people, .usual)
        hasHeader = read(.hasHeader, true)
        theme = read(.theme, String?.none)
    }
}
