// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// Small plates in the corner of the screen: somebody's headphones are gone, a battery is low, the icon has left the Dock.
/// They never take the keyboard focus.
@MainActor
final class Plates {
    private let settings: Settings
    /// From top to bottom, the oldest first.
    private var panels: [NSPanel] = []
    private static let most = 3

    init(settings: Settings) { self.settings = settings }

    /// The app has just left the Dock, and macOS has put everything of it away.
    func stay() { panels.forEach { $0.orderFrontRegardless() } }

    /// A click opens what the plate is about. Without a text it is one line, and a click only puts it away.
    func show(_ title: String, _ text: String? = nil, for seconds: Double = 8, open: @escaping () -> Void = {}) {
        guard NSScreen.main ?? NSScreen.screens.first != nil else { return }
        if panels.count == Self.most { hide(panels[0]) }
        let panel = QuietPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.title = "Tandem Sound"
        let put = { [weak self, weak panel] in if let panel { self?.hide(panel) } }
        let view = FirstClickHostingView(rootView: Themed(settings: settings) {
            PlateView(title: title, text: text) {
                put()
                open()
            }
        })
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        panels.append(panel)
        arrange()
        panel.orderFrontRegardless()
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            put()
        }
    }

    private func hide(_ panel: NSPanel) {
        guard let index = panels.firstIndex(where: { $0 === panel }) else { return }
        panels.remove(at: index).orderOut(nil)
        arrange()
    }

    private func arrange() {
        guard let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        var top = area.maxY - Metrics.plateEdge
        for panel in panels {
            panel.setFrameTopLeftPoint(NSPoint(x: Loc.isRightToLeft ? area.minX + Metrics.plateEdge : area.maxX - panel.frame.width - Metrics.plateEdge, y: top))
            top = panel.frame.minY - Metrics.gap
        }
    }
}

private final class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The plate works with the first click, although its panel never becomes key.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The waves, a title and a text.
struct PlateView: View {
    let title: String
    var text: String?
    let open: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: open) {
            HStack(alignment: .top, spacing: 11) {
                Image(nsImage: AppImages.waves(height: 17)).foregroundStyle(palette.accent.color).padding(.top, 1).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    if let text { Text(verbatim: text).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color).lineLimit(4) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: text == nil, vertical: true)
                if text != nil { Spacer(minLength: 0) }
            }
            .padding(15)
            .frame(width: text == nil ? nil : Metrics.plate)
            .background(palette.panel.color, in: shape)
            .overlay(shape.strokeBorder(palette.line.color, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}
