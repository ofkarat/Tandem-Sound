// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// Where a dragged row belongs. Plain arithmetic, so that the tests can try it.
enum Reorder {
    /// "heights" are those of all the rows in the order the drag began with. The row goes past a neighbour as soon as its edge
    /// passes the neighbour's middle; "offset" is how far the row still stands from its new place.
    static func place(heights: [CGFloat], start: Int, distance: CGFloat) -> (index: Int, offset: CGFloat) {
        guard heights.indices.contains(start) else { return (start, 0) }
        func top(_ index: Int, _ list: [CGFloat]) -> CGFloat { list[..<index].reduce(0, +) }
        let edge = top(start, heights) + distance
        var index = start
        for next in heights.indices.dropFirst(start + 1) where edge + heights[start] > top(next, heights) + heights[next] / 2 { index = next }
        for next in heights.indices.prefix(start).reversed() where edge < top(next, heights) + heights[next] / 2 { index = next }
        var others = heights
        others.remove(at: start)
        return (index, edge - top(index, others))
    }
}

/// Rows that change places: by dragging their handle and through VoiceOver. A handle is never "chosen": it is taken, moved and let go.
struct ReorderRows<ID: Hashable, Row: View>: View {
    let ids: [ID]
    /// For VoiceOver.
    let name: (ID) -> String
    let move: (_ from: Int, _ to: Int) -> Void
    @ViewBuilder let row: (ID) -> Row

    @UIState private var heights: [ID: CGFloat] = [:]
    @UIState private var dragged: ID?
    @UIState private var start: (index: Int, heights: [CGFloat]) = (0, [])
    @UIState private var offset: CGFloat = 0
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ids, id: \.self) { id in line(id) }
        }
    }

    private func line(_ id: ID) -> some View {
        HStack(spacing: 6) {
            handle(id)
            row(id)
        }
        .padding(.leading, 6)
        .padding(.trailing, Metrics.rowMargin)
        .overlay(alignment: .bottom) { if id != ids.last { Divide() } }
        .background { if dragged == id { palette.buttonHover.color } }
        .background(GeometryReader { area in
            Color.clear
                .onAppear { heights[id] = area.size.height }
                .onChange(of: area.size.height) { heights[id] = area.size.height }
        })
        .contentShape(Rectangle())
        .offset(y: dragged == id ? offset : 0)
        .zIndex(dragged == id ? 1 : 0)
    }

    private func handle(_ id: ID) -> some View {
        Grip()
            .foregroundStyle(palette.secondary.color)
            .frame(width: Metrics.handle.width, height: Metrics.handle.height)
            .contentShape(Rectangle())
            .gesture(drag(id))
            .help(L("Change the order"))
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: L("Change the order") + ": " + name(id)))
            .accessibilityValue(Text(verbatim: "\((ids.firstIndex(of: id) ?? 0) + 1) / \(ids.count)"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(id, by: -1)
                case .decrement: step(id, by: 1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: Text(verbatim: L("Move up"))) { step(id, by: -1) }
            .accessibilityAction(named: Text(verbatim: L("Move down"))) { step(id, by: 1) }
    }

    private var animation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.15) }

    private func step(_ id: ID, by amount: Int) {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + amount) else { return }
        withAnimation(animation) { move(index, index + amount) }
    }

    private func drag(_ id: ID) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { change in
                guard let index = ids.firstIndex(of: id) else { return }
                if dragged != id {
                    dragged = id
                    start = (index, ids.map { heights[$0] ?? 48 })
                }
                let place = Reorder.place(heights: start.heights, start: start.index, distance: change.translation.height)
                if place.index != index { withAnimation(animation) { move(index, place.index) } }
                offset = place.offset
            }
            .onEnded { _ in
                withAnimation(animation) {
                    dragged = nil
                    offset = 0
                }
            }
    }
}

/// Six dots: the row can be dragged here.
private struct Grip: View {
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.4, height: 2.4) } }
            }
        }
    }
}
