// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// A vertical slider of the equalizer, filled from 0 dB to where it stands. Works with the mouse (double-click: 0 dB),
/// the keyboard (arrows, Page Up/Down, Delete: 0 dB) and VoiceOver.
struct EQSlider: NSViewRepresentable {
    let title: String
    let tone: Tone
    @Binding var value: Double
    @Environment(\.palette) private var palette

    func makeNSView(context: Context) -> EQSliderControl {
        let slider = EQSliderControl(value: value, minValue: EQ.range.lowerBound, maxValue: EQ.range.upperBound, target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        slider.isVertical = true
        slider.isContinuous = true
        slider.controlSize = .small
        slider.focusRingType = .none
        update(slider)
        return slider
    }

    func updateNSView(_ slider: EQSliderControl, context: Context) {
        context.coordinator.parent = self
        update(slider)
    }

    private func update(_ slider: EQSliderControl) {
        if abs(slider.doubleValue - value) > 0.0001 { slider.doubleValue = value; slider.needsDisplay = true }
        if slider.palette != palette || slider.tone != tone { (slider.palette, slider.tone) = (palette, tone); slider.needsDisplay = true }
        slider.setAccessibilityLabel(title)
        slider.setAccessibilityValueDescription(L("%@ dB", Fmt.decibels(value)))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var parent: EQSlider
        init(_ parent: EQSlider) { self.parent = parent }
        @objc func changed(_ slider: NSSlider) {
            let value = (slider.doubleValue / EQ.step).rounded() * EQ.step
            if value != parent.value { parent.value = value }
            slider.needsDisplay = true
        }
    }
}

final class EQSliderControl: NSSlider {
    var palette = Palette(.duet), tone = Tone(0xFFFFFF)

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 2 { set(0) } else { super.mouseDown(with: event) }
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .upArrow?, .rightArrow?: set(doubleValue + EQ.step)
        case .downArrow?, .leftArrow?: set(doubleValue - EQ.step)
        case .pageUp?: set(doubleValue + 3)
        case .pageDown?: set(doubleValue - 3)
        case .home?: set(maxValue)
        case .end?: set(minValue)
        case .delete?, .deleteForward?, .backspace?: set(0)
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool { set(doubleValue + EQ.step); return true }
    override func accessibilityPerformDecrement() -> Bool { set(doubleValue - EQ.step); return true }

    private func set(_ value: Double) {
        doubleValue = max(minValue, min(maxValue, value))
        sendAction(action, to: target)
        needsDisplay = true
    }

    // MARK: Drawing

    private static let knob: CGFloat = 16, line: CGFloat = 4
    /// The track ends so far before the edges, both of them together: the knob needs its place there.
    static let margin = knob + 4

    private func y(_ value: Double) -> CGFloat {
        let up = Self.margin / 2 + CGFloat((value - minValue) / (maxValue - minValue)) * (bounds.height - Self.margin)
        return isFlipped ? bounds.height - up : up
    }

    override func draw(_ dirtyRect: NSRect) {
        func track(_ one: CGFloat, _ other: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x: bounds.midX - Self.line / 2, y: min(one, other), width: Self.line, height: abs(one - other)), xRadius: Self.line / 2, yRadius: Self.line / 2)
        }
        let place = y(doubleValue)
        palette.switchOff.native.setFill()
        track(y(minValue), y(maxValue)).fill()
        tone.native.setFill()
        track(y(0), place).fill()

        let knob = NSBezierPath(ovalIn: NSRect(x: bounds.midX - Self.knob / 2, y: place - Self.knob / 2, width: Self.knob, height: Self.knob))
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor.white.setFill()
        knob.fill()
        NSGraphicsContext.restoreGraphicsState()
        palette.line.native.setStroke()
        knob.lineWidth = 0.5
        knob.stroke()
    }
}
