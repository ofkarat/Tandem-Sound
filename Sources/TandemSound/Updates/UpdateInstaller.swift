// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import CryptoKit
import Security

/// Downloads a new version, checks it and puts it in the place of the old one. Until every check is passed nothing changes,
/// and the exchange itself is one step: there is a working app in the folder at any moment.
struct UpdateInstaller {
    let app: URL
    let current: Version
    /// The identifier and the certificate of the running app: a new version must be signed with the same.
    let requirement: SecRequirement
    let identifier: String
    /// What happens to the old version.
    var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// Nil: macOS does not tell how the running app is signed.
    static func forThisApp() -> UpdateInstaller? {
        var code: SecCode?, file: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              let requirement = requirement(of: file), let identifier = Bundle.main.bundleIdentifier else { return nil }
        return UpdateInstaller(app: Bundle.main.bundleURL, current: .current, requirement: requirement, identifier: identifier)
    }

    static func requirement(of code: SecStaticCode) -> SecRequirement? {
        var requirement: SecRequirement?
        return SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess ? requirement : nil
    }

    /// The folder and the app may be changed by this user.
    var isWritable: Bool {
        let fm = FileManager.default
        return !ApplicationsMover.runsFromDiskImage(app) && fm.isWritableFile(atPath: app.deletingLastPathComponent().path)
            && fm.isWritableFile(atPath: app.path) && fm.isDeletableFile(atPath: app.path)
    }

    // MARK: The way

    /// "mayReplace" is asked right before the exchange.
    func install(_ release: Release, progress: @escaping @Sendable (Double) -> Void, downloaded: @escaping @Sendable () -> Void, mayReplace: @Sendable () async -> Bool) async throws {
        guard let file = release.file else { throw UpdateError.check("no disk image with a checksum in the release") }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("TandemSoundUpdate-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }

        let image = folder.appendingPathComponent("Tandem-Sound.dmg")
        try await Downloader(limit: file.size, progress: progress).download(file.url, to: image)
        downloaded()
        guard try Self.sha256(image) == file.sha256 else { throw UpdateError.check("the checksum is different") }
        try Task.checkCancellation()

        // On the same volume as the app, so that the exchange is a mere renaming.
        guard let stage = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else {
            throw UpdateError.replace("no place for the new version")
        }
        defer { try? fm.removeItem(at: stage) }
        let new = stage.appendingPathComponent(app.lastPathComponent, isDirectory: true)
        try await Task.detached { try Self.takeApp(from: image, mount: folder.appendingPathComponent("disk", isDirectory: true), to: new) }.value
        // What is checked is the copy that will be used, not the one on the disk image.
        try check(new, expected: release.version)
        try Task.checkCancellation()
        guard await mayReplace() else { throw UpdateError.busy }
        try exchange(with: new, expected: release.version)
    }

    // MARK: The file

    static func sha256(_ file: URL) throws -> String {
        guard let handle = try? FileHandle(forReadingFrom: file) else { throw UpdateError.download("the file is gone") }
        defer { try? handle.close() }
        var sum = SHA256()
        while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty { sum.update(data: part) }
        return sum.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func takeApp(from image: URL, mount: URL, to target: URL) throws {
        let fm = FileManager.default
        try? fm.createDirectory(at: mount, withIntermediateDirectories: true)
        let attached = CommandLineTool.run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path])
        guard attached.status == 0 else { throw UpdateError.check("the disk image does not open") }
        defer {
            if CommandLineTool.run("/usr/bin/hdiutil", ["detach", mount.path]).status != 0 { _ = CommandLineTool.run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }
        }
        let source = mount.appendingPathComponent("Tandem Sound.app", isDirectory: true)
        // A link could lead anywhere.
        guard (try? source.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])).map({ $0.isDirectory == true && $0.isSymbolicLink != true }) == true else {
            throw UpdateError.check("there is no app on the disk image")
        }
        do { try fm.copyItem(at: source, to: target) } catch { throw UpdateError.replace(error.localizedDescription) }
    }

    // MARK: Checks

    /// The same app, newer, whole and signed with the same certificate.
    func check(_ new: URL, expected: Version) throws {
        // Read from the file: Bundle remembers what it has seen under a path.
        let info = (try? Data(contentsOf: new.appendingPathComponent("Contents/Info.plist"))).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        guard let info, info["CFBundleIdentifier"] as? String == identifier else { throw UpdateError.check("another app") }
        guard let version = (info["CFBundleShortVersionString"] as? String).flatMap(Version.init) else { throw UpdateError.check("no version") }
        guard version > current, version == expected else { throw UpdateError.check("version \(version.text)") }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code else { throw UpdateError.check("no signature") }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        let status = SecStaticCodeCheckValidity(code, flags, requirement)
        guard status == errSecSuccess else {
            throw UpdateError.check("signature: " + ((SecCopyErrorMessageString(status, nil) as String?) ?? String(status)))
        }
    }

    // MARK: The exchange

    private func exchange(with new: URL, expected: Version) throws {
        guard renamex_np(new.path, app.path, UInt32(RENAME_SWAP)) == 0 else {
            throw UpdateError.replace(String(cString: strerror(errno)))
        }
        // The old version lies where the new one was.
        do { try check(app, expected: expected) } catch {
            _ = renamex_np(new.path, app.path, UInt32(RENAME_SWAP))
            throw error
        }
        do { try discard(new) } catch {
            journal(J("Update: the previous version could not be moved to the Trash: %@", error.localizedDescription))
        }
    }
}

/// One file, with its progress. It stops when the file turns out larger than promised.
private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let limit: Int
    private let progress: @Sendable (Double) -> Void
    private var target = URL(fileURLWithPath: "/dev/null")
    private var continuation: CheckedContinuation<Void, Error>?
    private var failure: UpdateError?

    init(limit: Int, progress: @escaping @Sendable (Double) -> Void) {
        self.limit = limit
        self.progress = progress
    }

    func download(_ url: URL, to target: URL) async throws {
        self.target = target
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 1800
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.downloadTask(with: url)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                self.continuation = continuation
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > Int64(limit) {
            failure = .check("the file is larger than promised")
            return downloadTask.cancel()
        }
        progress(min(Double(totalBytesWritten) / Double(max(limit, 1)), 1))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status != 200 { return failure = .download("HTTP \(status)") }
        // macOS removes the file when this function returns.
        do { try FileManager.default.moveItem(at: location, to: target) } catch { failure = .download(error.localizedDescription) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let result: Result<Void, Error>
        if let failure { result = .failure(failure) }
        else if let error { result = .failure((error as? URLError)?.code == .cancelled ? CancellationError() : UpdateError.download(error.localizedDescription)) }
        else { result = .success(()) }
        continuation?.resume(with: result)
        continuation = nil
    }
}
