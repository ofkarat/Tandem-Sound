// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

/// The pages of the window: first what is done every evening, then the settings.
enum Page: String, CaseIterable {
    case together, equalizer, devices, general, menu, support, about

    /// The first page of the settings: every way into them leads there, wherever they were left the last time.
    static let settings = Page.general

    var title: String {
        switch self {
        case .together: return L("Together")
        case .equalizer: return L("Equalizer")
        case .devices: return L("Headphones")
        case .menu: return L("Menu bar")
        case .general: return L("General")
        case .support: return L("Support")
        case .about: return L("About")
        }
    }

    var symbol: String {
        switch self {
        case .together: return "person.2"
        case .equalizer: return "slider.vertical.3"
        case .devices: return "headphones"
        case .menu: return "menubar.rectangle"
        case .general: return "slider.horizontal.3"
        case .support: return "cup.and.saucer"
        case .about: return "info.circle"
        }
    }
}

/// Which page is open; the menus choose it too.
@MainActor
final class Navigation: ObservableObject {
    @Published var page: Page
    init(_ page: Page = .together) { self.page = page }

    /// The equalizer of these headphones or of this output.
    func equalizer(_ target: EQTarget, _ model: AppModel) {
        model.eqTarget = target
        page = .equalizer
    }
}

/// The only window: everything the app does and all its settings.
struct MainView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var navigation: Navigation
    @ObservedObject var updates: UpdateController
    let model: AppModel
    let notices: Notices

    var body: some View {
        Themed(settings: settings) {
            GeometryReader { area in
                let room = Metrics.Room(area.size)
                HStack(spacing: 0) {
                    Sidebar(navigation: navigation, hasNews: updates.found != nil)
                        .padding(.top, Metrics.header)
                        .frame(width: room.menu)
                    VStack(spacing: 0) {
                        Text(verbatim: navigation.page.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: Metrics.column, minHeight: Metrics.header, maxHeight: Metrics.header, alignment: .leading)
                            .padding(.horizontal, room.margin)
                        content
                            // Every page begins at its top.
                            .id(navigation.page)
                            .padding(.top, -Metrics.pageTop)
                        if navigation.page == .together { TogetherBar(model: model) }
                    }
                    .overlay(alignment: .bottom) { NoticeView(notices: notices).padding(.bottom, navigation.page == .together ? Metrics.barHeight + Metrics.noticeGap : 2 * Metrics.noticeGap) }
                }
                .environment(\.room, room)
            }
            .background(ThemeBackground())
        }
    }

    @ViewBuilder private var content: some View {
        // This page scrolls only one of its halves.
        if navigation.page == .menu { MenuPage(settings: settings, model: model) } else { PageScroll { page } }
    }

    @ViewBuilder private var page: some View {
        switch navigation.page {
        case .together: TogetherPage(navigation: navigation, model: model, bluetooth: model.bluetooth)
        case .equalizer: EqualizerPage(settings: settings, model: model)
        case .devices: DevicesPage(navigation: navigation, model: model, bluetooth: model.bluetooth)
        case .general: GeneralPage(settings: settings, model: model, notices: notices)
        case .support: SupportPage(settings: settings)
        case .about: AboutPage(settings: settings, updates: updates, model: model)
        case .menu: EmptyView()
        }
    }
}

/// The part of a page that scrolls. "width" and "margin": those of the column, if it does not stand in the middle.
struct PageScroll<Content: View>: View {
    var width: CGFloat?
    var margin: CGFloat?
    @ViewBuilder let content: () -> Content
    @Environment(\.room) private var room

    var body: some View {
        GeometryReader { area in
            let column = width ?? room.column(in: area.size.width), edge = margin ?? ((area.size.width - column) / 2).rounded()
            // A place is counted from the left, a shift from the side where the lines begin.
            let isMirrored = Loc.isRightToLeft, whole = area.size.width
            ScrollView(.vertical) {
                content()
                    .environment(\.column, column)
                    .frame(width: column)
                    .padding(.top, Metrics.pageTop)
                    .padding(.bottom, Metrics.pageBottom)
                    // A scroll bar that is always there stands in the margin and does not move the column, on whichever side it is.
                    .visualEffect { view, place in
                        let now = place.frame(in: .named("page"))
                        return view.offset(x: edge - (isMirrored ? whole - now.maxX : now.minX))
                    }
                    .frame(maxWidth: .infinity)
            }
            .coordinateSpace(.named("page"))
        }
    }
}

/// Something new waits on a page.
private struct NewsDot: View {
    @Environment(\.palette) private var palette
    var body: some View { Circle().fill(palette.accent.color).frame(width: Metrics.dot, height: Metrics.dot).accessibilityHidden(true) }
}

private struct Sidebar: View {
    @ObservedObject var navigation: Navigation
    let hasNews: Bool
    @Environment(\.palette) private var palette
    @Environment(\.room) private var room

    var body: some View {
        // The longest word sets the size of the letters for all.
        let scale = Fit.scale(Page.allCases.map { Fit.width($0.title, 13, .medium) }, in: room.word)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Page.allCases, id: \.self) { page in
                if page == .settings { Divide().padding(.vertical, room.divide).padding(.horizontal, 10) } else if page != Page.allCases.first { Color.clear.frame(height: room.itemGap) }
                Button { navigation.page = page } label: {
                    HStack(spacing: 8) {
                        Image(systemName: page.symbol)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle((navigation.page == page ? palette.onText : palette.accent).color)
                            .frame(width: Metrics.mark)
                        Text(verbatim: page.title).font(.system(size: 13 * scale, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
                        if page == .about, hasNews, navigation.page != page { NewsDot() }
                    }
                }
                .buttonStyle(ItemStyle(isSelected: navigation.page == page, height: room.item))
                .accessibilityLabel(Text(verbatim: page.title))
                .accessibilityAddTraits(navigation.page == page ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Text(verbatim: "Tandem Sound " + AboutPage.version)
                .font(.system(size: 12))
                .foregroundStyle(palette.secondary.color)
                .padding(.leading, 10)
                .padding(.bottom, room.foot)
        }
        .padding(.horizontal, 10)
        .padding(.top, Metrics.menuTop)
        .frame(maxHeight: .infinity)
        .background { palette.sidebar.color.padding(.top, -60).accessibilityHidden(true) }
        .overlay(alignment: .trailing) { palette.line.color.frame(width: 1).padding(.top, -60).accessibilityHidden(true) }
        .accessibilityElement(children: .contain)
    }

    private struct ItemStyle: ButtonStyle {
        let isSelected: Bool
        let height: CGFloat
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isSelected: isSelected, height: height) }

        private struct Face: View {
            let configuration: Configuration
            let isSelected: Bool
            let height: CGFloat
            @Environment(\.palette) private var palette
            @UIState private var isHovered = false

            var body: some View {
                let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                configuration.label
                    .foregroundStyle((isSelected ? palette.onText : palette.text).color)
                    .padding(.leading, 10)
                    .padding(.trailing, 6)
                    .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                    .background {
                        if isSelected { shape.fill(palette.onFill) } else if isHovered || configuration.isPressed { shape.fill((configuration.isPressed ? palette.buttonPressed : palette.button).color) }
                    }
                    .contentShape(shape)
                    .onHover { isHovered = $0 }
            }
        }
    }
}
