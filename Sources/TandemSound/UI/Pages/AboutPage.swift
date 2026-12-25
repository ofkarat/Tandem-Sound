// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

struct AboutPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var updates: UpdateController
    @ObservedObject var model: AppModel
    @UIState private var showsLicense = false
    @UIState private var showsNews = false
    @UIState private var asksToReset = false
    @UIState private var opensAtLogin = false
    @Environment(\.palette) private var palette

    static let developer = "Karat"
    static let version = Version.current.text

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.part) {
            HStack(spacing: 20) {
                AppIconView(icon: settings.icon, side: Metrics.aboutIcon).shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "Tandem Sound").font(.system(size: 21, weight: .bold))
                    Text(verbatim: L("Version %@", Self.version)).font(.system(size: 13)).foregroundStyle(palette.secondary.color)
                    Text(verbatim: L("Developer: %@", Self.developer)).font(.system(size: 13, weight: .semibold)).padding(.top, 4)
                }
                Spacer(minLength: 0)
                link("telegram", "Telegram", "https://t.me/ofkarat")
                link("instagram", "Instagram", "https://www.instagram.com/ofkarat/")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            Rows {
                if let new = updates.found {
                    SettingsRow(title: L("Version %@ is available", new.version.text), note: L("You have version %@", Self.version), sign: { symbol("arrow.down.circle") }) { RowEnd(L("Update")) { updates.showOffer() } }
                } else {
                    SettingsRow(title: L("Updates"), note: note, sign: { symbol("arrow.triangle.2.circlepath") }) { RowEnd(L("Check"), isReady: updates.check != .running) { Task { await updates.look(byHand: true) } } }
                }
                Divide()
                ToggleRow(title: L("Check automatically"), note: L("Once a day, through GitHub"), isOn: $updates.isAutomatic) { symbol("clock") }
                Divide()
                SettingsRow(title: L("What's New"), sign: { symbol("sparkles") }) { RowEnd(L("Show")) { showsNews = true } }
            }
            Rows {
                SettingsRow(title: L("Star on GitHub"), note: L("A star is free and makes my day"), sign: { symbol("star") }) { RowEnd(L("Open")) { updates.openPage(updates.source.page) } }
                Divide()
                SettingsRow(title: L("License"), sign: { symbol("scroll") }) { RowEnd(L("Show")) { showsLicense = true } }
                Divide()
                SettingsRow(title: L("Log"), note: L("The last 7 days, in case something went wrong"), sign: { symbol("doc.text") }) { RowEnd(L("Show")) { NSWorkspace.shared.open(EventLog.shared.prepareFile()) } }
            }
            Rows(isRed: true) { resetRow }
            Text(verbatim: L("© 2026 Karat. All rights reserved.")).font(.system(size: 12)).foregroundStyle(palette.secondary.color).frame(maxWidth: .infinity)
        }
        .onAppear {
            updates.forgetMessage()
            look()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in look() }
        .sheet(isPresented: $asksToReset) {
            Themed(settings: settings) {
                QuestionSheet(title: L("Reset everything to factory settings?"), text: L("Everything will be as on the first day, the theme and the icon too. There is no way back."), action: L("Reset"), isRed: true, close: { asksToReset = false }) {
                    FactoryReset.run(settings, updates, model)
                    look()
                }
            }
        }
        .sheet(isPresented: $showsLicense) {
            Themed(settings: settings) { LicenseView { showsLicense = false } }
        }
        .sheet(isPresented: $showsNews) {
            Themed(settings: settings) { WhatsNewView { showsNews = false } }
        }
    }

    private var note: String {
        switch updates.check {
        case .idle: return updates.isKnownLatest ? L("You have the latest version") : L("You have version %@", Self.version)
        case .running: return L("Checking…")
        case .upToDate: return L("You have the latest version")
        case .noAnswer: return L("Could not check. Try again later")
        }
    }

    private var resetRow: some View {
        let isNeeded = FactoryReset.isNeeded(settings, updates, model, opensAtLogin: opensAtLogin)
        return SettingsRow(title: L("Reset everything to factory settings"), note: isNeeded ? nil : L("Everything is as on the first day"),
                           sign: { SignTile(isRed: true) { Image(systemName: "arrow.counterclockwise").font(.system(size: 14, weight: .medium)) } }) {
            RowEnd(L("Reset"), isRed: true, isReady: isNeeded) { asksToReset = true }
        }
    }

    private func look() { opensAtLogin = LoginItem.isOn }

    private func symbol(_ name: String) -> some View {
        SignTile { Image(systemName: name).font(.system(size: 14, weight: .medium)) }
    }

    private func link(_ sign: String, _ name: String, _ address: String) -> some View {
        Button { if let url = URL(string: address) { NSWorkspace.shared.open(url) } } label: {
            Image(nsImage: AppImages.sign(sign)).resizable().frame(width: Metrics.mark, height: Metrics.mark)
        }
        .buttonStyle(RoundButtonStyle(size: Metrics.link))
        .help(name)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(.isLink)
    }
}

/// The versions from the newest to the first.
struct WhatsNewView: View {
    let close: () -> Void
    @UIState private var versions: [VersionNews] = []
    @Environment(\.palette) private var palette

    var body: some View {
        SheetFace(title: L("What's New")) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(versions) { news in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: L("Version %@", news.version)).font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.accent.color).accessibilityAddTraits(.isHeader)
                            if let story = news.story {
                                Text(verbatim: story.intro).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                                ForEach(story.points, id: \.title) { Point($0.title, $0.text) }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 10)
            }
            .frame(height: Metrics.texts)
            .onAppear { versions = VersionNews.load() }
            SheetBar(buttons: [Push(title: L("Done"), shortcut: .cancelAction, action: close)])
        }
    }
}

/// In short in the language of the interface, and the full text of LICENSE.md.
struct LicenseView: View {
    let close: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        SheetFace(title: L("License")) {
            VStack(alignment: .leading, spacing: 6) {
                Point(L("You may use the official builds of Tandem Sound for free on any Mac, including at work."))
                Point(L("You may not change, distribute or sell the app."))
                Point(L("The Tandem Sound name, logo and icons belong to Karat."))
            }
            ScrollView(.vertical) {
                Text(verbatim: Self.text)
                    .font(.system(size: 11.5))
                    .textSelection(.enabled)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: Metrics.license)
            .background(palette.field.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            // The text of the license is English in every language.
            .environment(\.layoutDirection, .leftToRight)
            .padding(.top, 14)
            SheetBar(buttons: [Push(title: L("Done"), shortcut: .cancelAction, action: close)])
        }
    }

    static let text: String = Loc.resources.url(forResource: "LICENSE", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
}
