// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// Every size of the window, the sheets, the rows and the buttons. The views take them from here,
/// so that what is alike has the same size everywhere.
enum Metrics {
    // MARK: The window

    static let window = CGSize(width: 920, height: 720), smallest = CGSize(width: 720, height: 480)
    /// The title of the page and the three buttons of the window.
    static let header: CGFloat = 52
    /// However wide the window is, a column is not wider than this.
    static let column: CGFloat = 760
    /// A page begins right under the header; the ring around its first control reaches a little over it.
    static let pageTop: CGFloat = 6, pageBottom: CGFloat = 24

    static let menuTop: CGFloat = 2

    /// What depends on the size of the window.
    struct Room: Equatable {
        var menu: CGFloat = 192, margin: CGFloat = 24
        var item: CGFloat = 34, itemGap: CGFloat = 3, divide: CGFloat = 8, foot: CGFloat = 12
        /// The sliders of the equalizer are longer where there is room for them.
        let band: CGFloat

        init(_ size: CGSize = window) {
            band = min(max(Metrics.band.lowerBound, size.height - 280), Metrics.band.upperBound)
            if size.width < 820 { (menu, margin) = (168, 20) }
            if size.height < 540 { (item, itemGap, divide, foot) = (30, 2, 5, 8) }
        }

        /// What the menu leaves for its words beside the signs.
        var word: CGFloat { menu - 62 }
        /// Where its last line ends.
        var menuEnd: CGFloat {
            let lines = CGFloat(Page.allCases.count)
            return header + menuTop + lines * item + (lines - 2) * itemGap + 2 * divide + 1
        }

        func column(in width: CGFloat) -> CGFloat { max(0, min(Metrics.column, width - 2 * margin)) }
    }

    // MARK: Cards and rows

    static let part: CGFloat = 16, heading: CGFloat = 7
    static let cardCorner: CGFloat = 16, cardMargin: CGFloat = 13, rowMargin: CGFloat = 14
    static let row: CGFloat = 48, noteRow: CGFloat = 52, rowGap: CGFloat = 12
    /// A block of the panel in the list where their order is changed.
    static let block: CGFloat = 44
    /// A list, the field of a key, a slider with its value or a button at the end of a row.
    static let field = CGSize(width: 200, height: 30), fieldCorner: CGFloat = 8
    /// A button that is only a sign, and the room before it.
    static let sign: CGFloat = 28, signGap: CGFloat = 6
    static let toggle = CGSize(width: 38, height: 22)
    static let tile: CGFloat = 30, icon: CGFloat = 28
    /// The handle of a row that can be dragged.
    static let handle = CGSize(width: 22, height: 28)
    /// A check mark or a small sign before a text, the dot of something new, a line that shows how far something is.
    static let mark: CGFloat = 18, dot: CGFloat = 8, progress: CGFloat = 6
    /// As large as in the title bar.
    static let redButton: CGFloat = 14
    static let slider: CGFloat = 24, sliderKnob: CGFloat = 20, sliderLine: CGFloat = 5, sliderValue: CGFloat = 48

    // MARK: Somebody who listens

    /// Two cards stand side by side in every window; a third one joins them where there is room.
    static let person: CGFloat = 240, personGap: CGFloat = 12, personMargin: CGFloat = 14
    static let badge: CGFloat = 40, smallBadge: CGFloat = 30, state: CGFloat = 15
    /// The tiles of the evening, and the sign on them.
    static let scene: CGFloat = 104, sceneSign: CGFloat = 24
    /// The circles with the colors.
    static let tint: CGFloat = 18, tintPlace: CGFloat = 26

    /// How much smaller the letters of the lists on a card become where their lines have no room.
    static let letters: [CGFloat] = [1, 0.9, 0.8]

    // MARK: Pictures

    /// The icon of Tandem Sound: on its page, among the others, on a sheet, in the panel.
    static let aboutIcon: CGFloat = 76, choiceIcon: CGFloat = 54, sheetIcon: CGFloat = 40, panelIcon: CGFloat = 20
    /// The icon in the Dock. On a Retina display these are the 512 dots of its picture: a larger one costs memory and shows nothing more.
    static let dockIcon: CGFloat = 256
    static let theme: CGFloat = 64, code: CGFloat = 180

    // MARK: The equalizer

    static let band: ClosedRange<CGFloat> = 190...280, bandValue: CGFloat = 16, bandWidth: CGFloat = 34

    // MARK: Pages with a text in the middle

    static let words: CGFloat = 440, bigSign: CGFloat = 72, emptySign: CGFloat = 60, link: CGFloat = 40

    // MARK: Buttons side by side

    static let gap: CGFloat = 8
    static let button: CGFloat = 30, segments: CGFloat = 38, segmentsMargin: CGFloat = 4
    /// What a button needs besides its words: for its edges, for a sign, and for air where the words set its width.
    static let buttonEdges: CGFloat = 12, buttonSign: CGFloat = 22, buttonAir: CGFloat = 16
    static let input: CGFloat = 34

    /// The bar at the lower edge of a page.
    static let bar: CGFloat = 40, barTop: CGFloat = 12, barBottom: CGFloat = 14
    static let barHeight = barTop + bar + barBottom
    /// A report over the bar.
    static let notice: CGFloat = 520, noticeGap: CGFloat = 10

    // MARK: Sheets

    static let message: CGFloat = 420, sheetMargin: CGFloat = 22
    static let sheetButton = CGSize(width: 130, height: 32)
    /// Long texts and lists, the license under its summary, what is new in a version that can be downloaded.
    static let texts: CGFloat = 330, license: CGFloat = 230, news: CGFloat = 230
    static let network: CGFloat = 46

    // MARK: The menu bar and the corner of the screen

    static let panel: CGFloat = 316, panelMargin: CGFloat = 12, panelCorner: CGFloat = 20, blockCorner: CGFloat = 14
    static let panelButton: CGFloat = 28, panelWide: CGFloat = 38, panelScene: CGFloat = 62, panelConnect: CGFloat = 104
    static let plate: CGFloat = 320, plateEdge: CGFloat = 20

    /// The picture on the page about the menu bar: its share of the column.
    static func picture(in column: CGFloat) -> CGFloat { min(max((column * 0.4).rounded(), 184), 280) }
}

private struct RoomKey: EnvironmentKey { static let defaultValue = Metrics.Room() }
private struct ColumnKey: EnvironmentKey { static let defaultValue = Metrics.column }
private struct LettersKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    var room: Metrics.Room {
        get { self[RoomKey.self] }
        set { self[RoomKey.self] = newValue }
    }
    /// How wide the page is.
    var column: CGFloat {
        get { self[ColumnKey.self] }
        set { self[ColumnKey.self] = newValue }
    }
    /// How large the letters of a list are: 1 is as usual.
    var letters: CGFloat {
        get { self[LettersKey.self] }
        set { self[LettersKey.self] = newValue }
    }
}

/// How much room a text needs, so that buttons side by side get one width and one size of letters.
enum Fit {
    static func width(_ text: String, _ size: CGFloat = 13, _ weight: NSFont.Weight = .semibold) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }

    /// By how much the letters of all these texts have to be smaller for the longest of them to fit.
    static func scale(_ widths: [CGFloat], in room: CGFloat) -> CGFloat {
        guard let longest = widths.max(), longest > room, room > 0 else { return 1 }
        return max(0.6, room / longest)
    }
}
