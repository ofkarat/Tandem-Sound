// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// A new version: what is in it, and the way it comes in. A sheet of the window that is open.
struct UpdateView: View {
    @ObservedObject var updates: UpdateController
    let icon: AppIcon
    /// "Later": this version does not come up by itself again.
    let close: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        SheetFace(title: L("Version %@ is available", updates.found?.version.text ?? "")) {
            HStack(spacing: 14) {
                AppIconView(icon: icon, side: Metrics.sheetIcon)
                Text(verbatim: L("You have version %@", updates.current.text)).font(.system(size: 13)).foregroundStyle(palette.secondary.color)
            }
            // What happens stands where the news stood, and the buttons under it stay in their places.
            ZStack(alignment: .topLeading) {
                description(updates.found?.news(in: Loc.code) ?? []).opacity(updates.stage == .offer ? 1 : 0).accessibilityHidden(updates.stage != .offer)
                stage
            }
            .padding(.top, 14)
            SheetBar(buttons: buttons, others: [L("Later"), L("Cancel"), L("Close"), L("Update"), L("Releases page")])
        }
    }

    @ViewBuilder private var stage: some View {
        switch updates.stage {
        case .offer: EmptyView()
        case .downloading(let part): progress(L("Downloading…"), part)
        case .installing: progress(L("Installing…"), 1)
        case .failed(let failure):
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: failure == .download ? L("The new version could not be downloaded.") : L("The new version did not pass the check and was not installed."))
                    .font(.system(size: 13, weight: .medium))
                Text(verbatim: L("Nothing has changed. You can download it yourself from the releases page.")).font(.system(size: 12.5)).foregroundStyle(palette.secondary.color)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The text comes from the release and is as long as it is.
    private func description(_ news: [String]) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(news.enumerated()), id: \.offset) { _, line in
                    if line.hasPrefix(Release.point) {
                        Point(String(line.dropFirst(Release.point.count)))
                    } else {
                        Text(verbatim: line).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
        }
        // The news may be in English while the interface goes from right to left: the text itself decides.
        .environment(\.layoutDirection, Loc.isRightToLeft(news.joined()) ? .rightToLeft : .leftToRight)
        .frame(height: Metrics.news)
        .background(palette.button.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func progress(_ title: String, _ part: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: title)
                Spacer()
                if part < 1 { Text(verbatim: Fmt.percent(Int(part * 100))).monospacedDigit().foregroundStyle(palette.secondary.color) }
            }
            .font(.system(size: 13, weight: .medium))
            Capsule().fill(palette.button.color)
                .overlay(alignment: .leading) {
                    GeometryReader { area in Capsule().fill(palette.onFill).frame(width: max(area.size.width * part, Metrics.progress)) }
                }
                .clipShape(Capsule())
                .frame(height: Metrics.progress)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: Fmt.percent(Int(part * 100))))
    }

    /// The first one leaves, the second one goes on.
    private var buttons: [Push] {
        switch updates.stage {
        // This copy cannot be changed: the page with the releases has been opened instead.
        case .offer: return [leave(L("Later"), close), Push(title: L("Update"), isMain: true, shortcut: .defaultAction) { if !updates.install() { close() } }]
        case .downloading: return [leave(L("Cancel")) { updates.cancelInstalling() }, waiting]
        case .installing: return [Push(title: L("Cancel"), isReady: false) {}, waiting]
        case .failed: return [leave(L("Close"), close), Push(title: L("Releases page")) { updates.openReleases(); close() }]
        }
    }

    private var waiting: Push { Push(title: L("Update"), isMain: true, isReady: false) {} }
    private func leave(_ title: String, _ action: @escaping () -> Void) -> Push { Push(title: title, shortcut: .cancelAction, action: action) }
}
