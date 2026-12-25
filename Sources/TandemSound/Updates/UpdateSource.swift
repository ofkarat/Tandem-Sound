// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Where new versions come from.
struct UpdateSource {
    /// "owner/name" on GitHub.
    static let repository = "ofkarat/Tandem-Sound"

    let latest: URL
    let page: URL
    let releases: URL
    /// The local source of the checks may keep its files anywhere, a release on GitHub only on GitHub.
    private let isLocal: Bool

    static var standard: UpdateSource { DryRun.updates.map(UpdateSource.init(local:)) ?? UpdateSource() }

    init() {
        latest = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!
        page = URL(string: "https://github.com/\(Self.repository)")!
        releases = page.appendingPathComponent("releases")
        isLocal = false
    }

    init(local: URL) {
        latest = local
        page = local.deletingLastPathComponent()
        releases = page
        isLocal = true
    }

    func trusts(_ file: URL) -> Bool { isLocal || (file.scheme == "https" && file.host == "github.com") }

    /// Nil: nothing has been published yet.
    func fetch() async throws -> Release? {
        var request = URLRequest(url: latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Tandem Sound", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 404 { return nil }
        guard status == 200 else { throw UpdateError.answer("HTTP \(status)") }
        guard let release = Release(answer: data) else { throw UpdateError.answer("not a release") }
        return release
    }
}

enum UpdateError: Error, Equatable {
    case answer(String)
    /// The file did not arrive as a whole.
    case download(String)
    /// The file is not what it has to be.
    case check(String)
    /// The app could not be exchanged.
    case replace(String)
    /// Something is being done that must not be interrupted.
    case busy

    var reason: String {
        switch self {
        case .answer(let text), .download(let text), .check(let text), .replace(let text): return text
        case .busy: return "busy"
        }
    }
}
