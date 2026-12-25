// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// The macOS 27 SDK turns "@State" into a macro whose plugin ships only with Xcode; the classic
/// property wrapper is still there, reachable through this alias (works with Command Line Tools).
typealias UIState = SwiftUI.State

/// Gives a window its theme, language and direction, and changes them on the fly.
struct Themed<Content: View>: View {
    @ObservedObject var settings: Settings
    @ViewBuilder var content: () -> Content
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let theme = settings.shownTheme
        let palette = Palette(theme, increased: contrast == .increased, opaque: reduceTransparency)
        content()
            .environment(\.palette, palette)
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
            .environment(\.locale, Loc.locale)
            .environment(\.layoutDirection, Loc.isRightToLeft ? .rightToLeft : .leftToRight)
            .foregroundStyle(palette.text.color)
            .tint(palette.accent.color)
            // Neither do the rings of macOS stay around what was pressed last.
            .focusEffectDisabled()
            .background(WindowLook(isDark: theme.isDark))
    }
}

/// The parts macOS draws itself (the title bar, menus, selected text) follow the theme. The app as a whole keeps
/// the look of the system: that is how it knows when the system changes it.
private struct WindowLook: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> Carrier { Carrier() }
    func updateNSView(_ view: Carrier, context: Context) { view.isDark = isDark }

    final class Carrier: NSView {
        var isDark = true { didSet { apply() } }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func apply() {
            let name: NSAppearance.Name = isDark ? .darkAqua : .aqua
            if let window, window.appearance?.name != name { window.appearance = NSAppearance(named: name) }
        }
    }
}

/// The background of the window: a plain color, two waves, a curtain, or the grooves of a record. It never moves, so it is drawn once.
struct ThemeBackground: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            LinearGradient(colors: palette.window.colors, startPoint: .top, endPoint: .bottom)
            if let tone = palette.drawing { Drawing(look: palette.look, tone: tone, label: palette.accent) }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private struct Drawing: View {
        let look: AppTheme
        let tone: Tone
        let label: Tone

        var body: some View {
            Canvas { context, size in
                switch look {
                case .cinema: curtain(context, size)
                case .vinyl: record(context, size)
                default: waves(context, size)
                }
            }
            .drawingGroup()
        }

        /// Two sounds that meet and part again, each as a bundle of thin lines.
        private func waves(_ context: GraphicsContext, _ size: CGSize) {
            for (start, sign) in [(0.0, 1.0), (0.35, -1.0)] {
                for line in 0..<9 {
                    let height = size.height * (0.16 - Double(line) * 0.011)
                    var path = Path()
                    for step in 0...90 {
                        let part = Double(step) / 90, y = size.height * 0.80 + sign * sin((part * 1.6 + start) * 2 * .pi) * height * (0.55 + 0.45 * sin(part * .pi))
                        let point = CGPoint(x: part * size.width, y: y)
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(tone.color.opacity(1 - Double(line) * 0.085)), lineWidth: 1.2)
                }
            }
        }

        /// Folds of velvet: light where the cloth comes forward.
        private func curtain(_ context: GraphicsContext, _ size: CGSize) {
            let width: CGFloat = 62
            for fold in 0...Int(size.width / width) {
                let x = CGFloat(fold) * width, place = CGRect(x: x, y: 0, width: width, height: size.height)
                context.fill(Path(place), with: .linearGradient(Gradient(colors: [tone.color.opacity(0), tone.color, tone.color.opacity(0.15), tone.color.opacity(0)]), startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + width, y: 0)))
            }
        }

        /// A record in the lower corner: grooves with the pauses between the songs, and the light that lies across them.
        private func record(_ context: GraphicsContext, _ size: CGSize) {
            let middle = CGPoint(x: size.width * 0.84, y: size.height * 0.93)
            func ring(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)) }
            for groove in 0..<44 where groove % 11 != 10 {
                context.stroke(ring(104 + CGFloat(groove) * 9), with: .color(tone.color.opacity(groove % 11 == 0 ? 1 : 0.62)), lineWidth: 1)
            }
            context.fill(ring(80), with: .color(label.color.opacity(tone.alpha * 1.2)))
            context.stroke(ring(80), with: .color(tone.color), lineWidth: 1.5)
            context.stroke(ring(9), with: .color(tone.color), lineWidth: 1.5)
        }
    }
}

// MARK: - Images

@MainActor
enum AppImages {
    private static var icons: [AppIcon: NSImage] = [:]

    /// The chosen icon of the app, as it stands in the Dock.
    static func icon(_ icon: AppIcon) -> NSImage {
        if let ready = icons[icon] { return ready }
        let image = Loc.resources.url(forResource: icon.fileName, withExtension: "png", subdirectory: "Icons").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
        image.size = CGSize(width: Metrics.dockIcon, height: Metrics.dockIcon)
        icons[icon] = image
        return image
    }

    /// Nothing is open: the large pictures can be read again when they are needed.
    static func forget() { icons = [:] }

    /// Signs that Apple's symbols do not have: Telegram and Instagram (Simple Icons).
    static func sign(_ name: String) -> NSImage {
        if let ready = signs[name] { return ready }
        let image = Loc.resources.url(forResource: name, withExtension: "svg", subdirectory: "ThirdParty").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
        image.isTemplate = true
        signs[name] = image
        return image
    }
    private static var signs: [String: NSImage] = [:]

    /// The logo as a monochrome template: two waves between two dots.
    static func waves(height: CGFloat) -> NSImage {
        let size = NSSize(width: (height * 1.5).rounded(), height: height)
        let image = NSImage(size: size, flipped: true) { area in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let dot = height * 0.15, left = dot, right = area.width - dot, middle = area.midY
            func wave(_ sign: CGFloat) -> CGPath {
                let path = CGMutablePath()
                for step in 0...40 {
                    let part = CGFloat(step) / 40
                    // Small, large, small: like the logo.
                    let point = CGPoint(x: left + (right - left) * part, y: middle - sign * sin(part * 3 * .pi) * height * (0.2 + 0.2 * sin(part * .pi)))
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                return path
            }
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setStrokeColor(.black)
            context.setLineWidth(height * 0.105)
            context.addPath(wave(1))
            context.addPath(wave(-1))
            context.strokePath()
            for x in [left, right] { context.fillEllipse(in: CGRect(x: x - dot, y: middle - dot, width: dot * 2, height: dot * 2)) }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The sign in the menu bar.
    static func menuBar(_ sign: MenuBarSign) -> NSImage { sign.symbol.map(symbol) ?? waves(height: 14) }

    static func symbol(_ name: String) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium)) ?? waves(height: 14)
        image.isTemplate = true
        return image
    }
}

extension AppIcon {
    var fileName: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    var title: String {
        switch self {
        case .duet: return L("Duet")
        case .paper: return L("Paper")
        case .graphite: return L("Graphite")
        case .cinema: return L("Movie Theater")
        case .vinyl: return L("Vinyl")
        }
    }
}

extension AppTheme {
    var title: String {
        switch self {
        case .duet: return L("Duet")
        case .light: return L("Light")
        case .dark: return L("Dark")
        case .cinema: return L("Movie Theater")
        case .vinyl: return L("Vinyl")
        }
    }
}

/// The app icon without the empty margin around it, so that its visible square has the given side.
struct AppIconView: View {
    let icon: AppIcon
    let side: CGFloat

    var body: some View {
        let whole = side * 1024 / 824
        Image(nsImage: AppImages.icon(icon))
            .resizable()
            .interpolation(.high)
            .frame(width: whole, height: whole)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
