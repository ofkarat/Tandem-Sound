// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import Combine

/// Looks for a new version once a day and on demand, and brings it in when the user agrees.
@MainActor
final class UpdateController: ObservableObject {
    enum Check: Equatable { case idle, running, upToDate, noAnswer }

    enum Stage: Equatable {
        case offer
        case downloading(Double)
        case installing
        case failed(Failure)
    }

    enum Failure { case download, check }

    let source: UpdateSource
    let current: Version
    @Published private(set) var found: Release?
    @Published private(set) var check = Check.idle
    @Published private(set) var stage = Stage.offer
    @Published var isAutomatic: Bool {
        didSet {
            defaults.set(isAutomatic, forKey: "checksForUpdates")
            schedule()
        }
    }

    /// There is something to show. True: the user has asked for it.
    var onFound: ((Bool) -> Void)?
    /// Nothing is being done that the new version would interrupt.
    var mayReplace: () -> Bool = { true }
    /// The new version is in its place and has to be opened.
    var onInstalled: (() -> Void)?
    var openPage: (URL) -> Void = { NSWorkspace.shared.open($0) }

    private let defaults: UserDefaults
    private let installer: UpdateInstaller?
    private let now: () -> Date
    private var ticker: Timer?
    private var task: Task<Void, Never>?
    private static let day: TimeInterval = 86_400

    init(defaults: UserDefaults, source: UpdateSource = .standard, current: Version = .current, installer: UpdateInstaller? = .forThisApp(), now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.source = source
        self.current = current
        self.installer = installer
        self.now = now
        isAutomatic = defaults.object(forKey: "checksForUpdates") as? Bool ?? true
        // What was found the last time is still there after a launch.
        if let data = defaults.data(forKey: "foundUpdate"), let release = try? JSONDecoder().decode(Release.self, from: data) {
            if release.version > current { found = release } else { defaults.removeObject(forKey: "foundUpdate") }
        }
    }

    // MARK: Looking

    /// When the next look is due; at once when it has never happened or the clock was moved back.
    private(set) var nextLook: Date {
        get {
            guard let date = defaults.object(forKey: "nextUpdateCheck") as? Date, date.timeIntervalSince(now()) <= Self.day else { return now() }
            return date
        }
        set { defaults.set(newValue, forKey: "nextUpdateCheck") }
    }

    /// Called at launch and after waking up: the network needs a moment.
    func schedule() {
        ticker?.invalidate()
        ticker = nil
        guard isAutomatic else { return }
        let next = Timer(timeInterval: max(nextLook.timeIntervalSince(now()), 10), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.look(byHand: false) } }
        }
        next.tolerance = 60
        RunLoop.main.add(next, forMode: .common)
        ticker = next
    }

    func look(byHand: Bool) async {
        guard check != .running, byHand || nextLook <= now() else { return }
        if byHand { check = .running }
        do {
            let release = try await source.fetch()
            nextLook = now().addingTimeInterval(Self.day)
            defaults.set(now(), forKey: "lastUpdateAnswer")
            let newer = release.flatMap { $0.version > current ? $0 : nil }
            keep(newer)
            if byHand { check = newer == nil ? .upToDate : .idle }
            if let newer {
                journal(J("Update: version %@ is available", newer.version.text))
                onFound?(byHand)
            }
        } catch {
            // Without a network nothing has been asked yet: another try in an hour.
            let isOffline = [.notConnectedToInternet, .cannotFindHost, .networkConnectionLost, .timedOut].contains((error as? URLError)?.code)
            nextLook = now().addingTimeInterval(isOffline ? 3600 : Self.day)
            if byHand { check = .noAnswer }
            journal(J("Update: no answer: %@", (error as? UpdateError)?.reason ?? error.localizedDescription))
        }
        schedule()
    }

    /// GitHub has answered lately, and nothing was newer.
    var isKnownLatest: Bool {
        guard found == nil, let last = defaults.object(forKey: "lastUpdateAnswer") as? Date else { return false }
        return abs(last.timeIntervalSince(now())) < 2 * Self.day
    }

    /// The page is opened anew: the last short message is no longer needed.
    func forgetMessage() { if check != .running { check = .idle } }

    private func keep(_ release: Release?) {
        if found != release { found = release }
        defaults.set(release.flatMap { try? JSONEncoder().encode($0) }, forKey: "foundUpdate")
    }

    // MARK: The offer

    func showOffer() { onFound?(true) }

    /// Not postponed yet: the offer may show itself.
    var isFresh: Bool { found.map { $0.version.text != defaults.string(forKey: "postponedUpdate") } ?? false }

    func postpone() {
        if let found { defaults.set(found.version.text, forKey: "postponedUpdate") }
        stage = .offer
    }

    /// The offer begins from the beginning.
    func prepareOffer() { if task == nil { stage = .offer } }

    // MARK: Installing

    /// False: this copy cannot be changed, the page with the releases was opened instead.
    @discardableResult
    func install() -> Bool {
        guard let release = found, task == nil else { return true }
        guard let installer, installer.isWritable else {
            journal(J("Update: this copy of the app cannot be changed, the page with the releases is opened"))
            openPage(source.releases)
            return false
        }
        stage = .downloading(0)
        journal(J("Update: downloading version %@", release.version.text))
        task = Task { @MainActor in
            defer { task = nil }
            do {
                if let file = release.file, !source.trusts(file.url) { throw UpdateError.check("the file is not on GitHub") }
                try await installer.install(release, progress: { part in
                    Task { @MainActor in self.show(part) }
                }, downloaded: {
                    Task { @MainActor in if case .downloading = self.stage { self.stage = .installing } }
                }, mayReplace: { await MainActor.run { self.mayReplace() } })
                keep(nil)
                journal(J("Update: version %@ is installed, the previous one is in the Trash", release.version.text))
                onInstalled?()
            } catch is CancellationError {
                stage = .offer
            } catch UpdateError.busy {
                stage = .offer
            } catch {
                let failure = error as? UpdateError
                journal(J("Update: not installed: %@", failure?.reason ?? error.localizedDescription))
                if case .download = failure { stage = .failed(.download) } else { stage = .failed(.check) }
            }
        }
        return true
    }

    func cancelInstalling() { task?.cancel() }
    func openReleases() { openPage(source.releases) }

    private func show(_ part: Double) {
        guard case .downloading(let shown) = stage, part - shown >= 0.01 || part == 1 else { return }
        stage = .downloading(part)
    }
}
