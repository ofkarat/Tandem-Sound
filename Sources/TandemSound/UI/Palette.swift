// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// A color as numbers, so that the tests can work out the contrast.
struct Tone: Equatable {
    var hex: UInt32
    var alpha: Double

    init(_ hex: UInt32, _ alpha: Double = 1) {
        self.hex = hex
        self.alpha = alpha
    }

    var parts: [Double] { [Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255] }
    var color: Color { Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2], opacity: alpha) }
    var native: NSColor { NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: alpha) }

    /// This tone laid over an opaque one.
    func over(_ base: Tone) -> Tone {
        let mixed = zip(parts, base.parts).map { (own: Double, under: Double) -> UInt32 in
            let part: Double = own * alpha + under * (1 - alpha)
            return UInt32((part * 255).rounded())
        }
        return Tone(mixed[0] << 16 | mixed[1] << 8 | mixed[2])
    }
}

/// The colors of a theme. Every text is readable on what lies under it: at least 4.5:1.
struct Palette: Equatable {
    let look: AppTheme
    /// "Increase contrast" in the settings of macOS.
    let increased: Bool
    /// "Reduce transparency" in the settings of macOS.
    let opaque: Bool

    init(_ look: AppTheme, increased: Bool = false, opaque: Bool = false) {
        self.look = look
        self.increased = increased
        self.opaque = opaque
    }

    private func pick<T>(_ duet: T, _ light: T, _ dark: T, _ cinema: T, _ vinyl: T) -> T {
        switch look {
        case .duet: return duet
        case .light: return light
        case .dark: return dark
        case .cinema: return cinema
        case .vinyl: return vinyl
        }
    }

    // MARK: Surfaces

    /// From top to bottom.
    var window: [Tone] {
        pick([Tone(0x1A1D45), Tone(0x101230), Tone(0x07081A)], [Tone(0xFBFAFF), Tone(0xEEF1FF)], [Tone(0x1C1C1E)], [Tone(0x3A1018), Tone(0x260B12), Tone(0x14060A)],
             [Tone(0x1D3128), Tone(0x15241D), Tone(0x0D1713)])
    }
    /// The drawing behind everything: two waves, the folds of a curtain, or a record.
    var drawing: Tone? { opaque ? nil : pick(Tone(0x8FA8FF, increased ? 0.05 : 0.12), Tone(0x3D5CF5, increased ? 0.04 : 0.09), nil, Tone(0xFFB48A, increased ? 0.02 : 0.05), Tone(0xF7E3BE, increased ? 0.03 : 0.07)) }
    var card: Tone {
        pick(opaque ? Tone(0x282C5C) : Tone(0xFFFFFF, 0.075), Tone(0xFFFFFF), Tone(0x2A2A2D), opaque ? Tone(0x4A1D26) : Tone(0xFFE9DC, 0.075), opaque ? Tone(0x2A4035) : Tone(0xFFF3DC, 0.07))
    }
    var line: Tone {
        increased ? pick(Tone(0xFFFFFF, 0.6), Tone(0x000000, 0.5), Tone(0xFFFFFF, 0.55), Tone(0xFFE9DC, 0.6), Tone(0xFFF3DC, 0.6))
                  : pick(Tone(0xFFFFFF, 0.13), Tone(0x14162E, 0.10), Tone(0xFFFFFF, 0.09), Tone(0xFFE1CC, 0.14), Tone(0xFFF3DC, 0.14))
    }
    /// The menu on the side, over the window.
    var sidebar: Tone { pick(Tone(0x000000, opaque ? 0 : 0.16), Tone(0x14162E, 0.03), Tone(0xFFFFFF, 0.03), Tone(0x000000, opaque ? 0 : 0.18), Tone(0x000000, opaque ? 0 : 0.18)) }
    /// Sheets, the bar with the buttons and the plates.
    var panel: Tone { pick(Tone(0x1D2049), Tone(0xFFFFFF), Tone(0x2A2A2D), Tone(0x34101A), Tone(0x1E3229)) }

    /// What cannot be taken back: the button, what is written on it, and the card it stands on.
    var red: Tone { Tone(0xD0342C) }
    var onRed: Tone { Tone(0xFFFFFF) }
    var redCard: Tone { opaque && look.isDark ? Tone(0xD0342C, 0.3).over(panel) : Tone(0xD0342C, look.isDark ? 0.3 : 0.1) }
    var redLine: Tone { look.isDark ? Tone(0xFF7F75, increased ? 0.9 : 0.45) : Tone(0xD0342C, increased ? 0.9 : 0.35) }
    /// Lies over the tile that is chosen. A line around it would look like the mark of a click that never goes away.
    var chosen: Tone { Tone(accent.hex, look.isDark ? 0.12 : 0.14) }

    // MARK: Texts

    var text: Tone { pick(Tone(0xF6F7FF), Tone(0x14162E), Tone(0xF5F5F7), Tone(0xFFF5EC), Tone(0xFFF6E4)) }
    var secondary: Tone {
        increased ? pick(Tone(0xE2E5FA), Tone(0x363A5C), Tone(0xD4D4DA), Tone(0xF7E1D3), Tone(0xEFE5CF)) : pick(Tone(0xBFC4E8), Tone(0x555A7C), Tone(0xA9A9B0), Tone(0xE3C3B4), Tone(0xD0CDB4))
    }
    var accent: Tone { pick(Tone(0x7FE3FF), Tone(0x3148D8), Tone(0x8CCBFF), Tone(0xFFD07A), Tone(0xFFBE82)) }

    // MARK: Controls

    /// What is switched on or chosen, from top to bottom, and what is written on it.
    var on: [Tone] {
        pick([Tone(0x86EDFF), Tone(0x4DB3FF)], [Tone(0x4A68F2), Tone(0x3148D8)], [Tone(0x9AD3FF), Tone(0x58A9F5)], [Tone(0xFFDE96), Tone(0xF0AC3E)], [Tone(0xFFBE7D), Tone(0xF08A3E)])
    }
    var onFill: LinearGradient { LinearGradient(colors: on.colors, startPoint: .top, endPoint: .bottom) }
    var onText: Tone { pick(Tone(0x061530), Tone(0xFFFFFF), Tone(0x071A30), Tone(0x2C1503), Tone(0x2B1304)) }
    var field: Tone { pick(opaque ? Tone(0x0C0E24) : Tone(0x04050F, 0.42), Tone(0xF0F2FC), Tone(0x3A3A3E), opaque ? Tone(0x1C080D) : Tone(0x0D0305, 0.42), opaque ? Tone(0x101C17) : Tone(0x040A07, 0.42)) }
    var button: Tone { pick(opaque ? Tone(0x343974) : Tone(0xFFFFFF, 0.1), Tone(0xE9EDFB), Tone(0x3A3A3E), opaque ? Tone(0x5A2530) : Tone(0xFFE9DC, 0.1), opaque ? Tone(0x355042) : Tone(0xFFF3DC, 0.09)) }
    var buttonHover: Tone { pick(opaque ? Tone(0x3E4488) : Tone(0xFFFFFF, 0.15), Tone(0xDDE3F8), Tone(0x434348), opaque ? Tone(0x6A2E3A) : Tone(0xFFE9DC, 0.15), opaque ? Tone(0x415F4F) : Tone(0xFFF3DC, 0.14)) }
    var buttonPressed: Tone { pick(opaque ? Tone(0x2A2E62) : Tone(0xFFFFFF, 0.05), Tone(0xD0D8F3), Tone(0x303034), opaque ? Tone(0x451923) : Tone(0xFFE9DC, 0.05), opaque ? Tone(0x2A4034) : Tone(0xFFF3DC, 0.05)) }
    var track: Tone { pick(opaque ? Tone(0x1C1F48) : Tone(0xFFFFFF, 0.08), Tone(0xE2E6F6), Tone(0x2F2F33), opaque ? Tone(0x35111A) : Tone(0xFFE9DC, 0.08), opaque ? Tone(0x1D3028) : Tone(0xFFF3DC, 0.08)) }
    var trackSelected: Tone { pick(Tone(0x4A56B8), Tone(0xFFFFFF), Tone(0x5A5A60), Tone(0x8A3A44), Tone(0x4B6E5B)) }
    /// The switch that is off.
    var switchOff: Tone { pick(opaque ? Tone(0x4A5096) : Tone(0xFFFFFF, 0.18), Tone(0xC9CFE8), Tone(0x4A4A50), opaque ? Tone(0x7A3A46) : Tone(0xFFE9DC, 0.18), opaque ? Tone(0x4D6B5B) : Tone(0xFFF3DC, 0.18)) }

    // MARK: Headphones

    /// Something needs attention.
    var warning: Tone { look == .light ? Tone(increased ? 0x833400 : 0xA84300) : Tone(0xFFB871) }

    /// The color of somebody's headphones. The first two are the waves of the logo.
    func person(_ tag: DeviceColorTag) -> Tone {
        let (dark, light): (UInt32, UInt32)
        switch tag {
        case .blue: (dark, light) = (0x62D9FF, 0x0F7FC2)
        case .pink: (dark, light) = (0xFF7FC0, 0xC93480)
        case .purple: (dark, light) = (0xB48CFF, 0x7A45E0)
        case .red: (dark, light) = (0xFF7B78, 0xC92F33)
        case .orange: (dark, light) = (0xFFA45C, 0xBF5B0A)
        case .yellow: (dark, light) = (0xFFD75E, 0x947000)
        case .green: (dark, light) = (0x7BE07F, 0x2D8A35)
        case .mint: (dark, light) = (0x7FEBC9, 0x148A6B)
        case .teal: (dark, light) = (0x5FD6D8, 0x12838A)
        case .indigo: (dark, light) = (0x9A9BFF, 0x4B4FD0)
        case .brown: (dark, light) = (0xD3A681, 0x86603D)
        case .gray: (dark, light) = (0xB6BACB, 0x656A7E)
        }
        return Tone(self.look == .light ? light : dark)
    }

    /// A sign on one of these colors.
    var onPerson: Tone { look == .light ? Tone(0xFFFFFF) : Tone(0x14162E) }
}

extension Array where Element == Tone {
    var colors: [Color] { map(\.color) }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette(.duet)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
