// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import CryptoKit
import Network
import Security

/// A web server on this Mac with made-up answers.
private final class FakeGitHub: @unchecked Sendable {
    enum Answer {
        case data(Data), status(Int)
        /// The connection breaks after this many bytes.
        case broken(Data, after: Int)
        /// Only the beginning comes, and then nothing more.
        case stuck(Data, after: Int)
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "FakeGitHub")
    private var connections: [NWConnection] = []
    private var answers: [String: Answer] = [:]
    private var asked: [String] = []
    private(set) var root = URL(string: "http://127.0.0.1/")!

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [unowned self] connection in
            self.connections.append(connection)
            connection.start(queue: self.queue)
            self.read(connection, Data())
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { [listener] state in
                guard case .ready = state else { return }
                listener.stateUpdateHandler = nil
                ready.resume()
            }
            listener.start(queue: queue)
        }
        root = URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!
    }

    func set(_ path: String, _ answer: Answer) { queue.sync { answers["/" + path] = answer } }
    var requests: [String] { queue.sync { asked } }
    func stop() { queue.sync { connections.forEach { $0.cancel() } }; listener.cancel() }

    private func read(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [unowned self] data, _, isOver, _ in
            let request = before + (data ?? Data())
            guard request.range(of: Data("\r\n\r\n".utf8)) != nil else { return isOver ? connection.cancel() : self.read(connection, request) }
            let path = String(decoding: request, as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            self.asked.append(path)
            self.answer(connection, self.answers[path] ?? .status(404))
        }
    }

    private func answer(_ connection: NWConnection, _ answer: Answer) {
        func head(_ status: Int, _ length: Int) -> Data { Data("HTTP/1.1 \(status) X\r\nContent-Length: \(length)\r\nConnection: close\r\n\r\n".utf8) }
        switch answer {
        case .data(let data): connection.send(content: head(200, data.count) + data, completion: .contentProcessed { _ in connection.cancel() })
        case .status(let status): connection.send(content: head(status, 2) + Data("{}".utf8), completion: .contentProcessed { _ in connection.cancel() })
        case .broken(let data, let count): connection.send(content: head(200, data.count) + data.prefix(count), completion: .contentProcessed { _ in connection.cancel() })
        case .stuck(let data, let count): connection.send(content: head(200, data.count) + data.prefix(count), completion: .contentProcessed { _ in })
        }
    }
}

/// Small apps on disk images, signed with certificates made for these tests only.
private struct Factory {
    static let identifier = "com.ofkarat.tandemsound.updatetest"
    let folder: URL
    private let binary: URL

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) throws -> String {
        let result = CommandLineTool.run(tool, arguments)
        guard result.status == 0 else { throw UpdateError.answer("\(tool) \(arguments.first ?? ""): \(result.output)") }
        return result.output
    }

    init(_ folder: URL) throws {
        self.folder = folder
        binary = folder.appendingPathComponent("program")
        let source = folder.appendingPathComponent("program.c")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "int main(void) { return 0; }\n".write(to: source, atomically: true, encoding: .utf8)
        try Self.run("/usr/bin/xcrun", ["clang", "-arch", "arm64", "-arch", "x86_64", source.path, "-o", binary.path])
        for name in ["own", "foreign"] { try certificate(name) }
    }

    private func keychain(_ name: String) -> String { folder.appendingPathComponent(name + ".keychain-db").path }

    private func certificate(_ name: String) throws {
        let config = folder.appendingPathComponent(name + ".conf"), key = folder.appendingPathComponent(name + ".key").path
        let certificate = folder.appendingPathComponent(name + ".pem").path, both = folder.appendingPathComponent(name + ".p12").path
        try """
        [req]
        distinguished_name = dn
        x509_extensions = ext
        prompt = no
        [dn]
        CN = Tandem Sound test \(name)
        [ext]
        basicConstraints = critical, CA:false
        keyUsage = critical, digitalSignature
        extendedKeyUsage = critical, codeSigning
        """.write(to: config, atomically: true, encoding: .utf8)
        try Self.run("/usr/bin/openssl", ["req", "-x509", "-newkey", "rsa:2048", "-sha256", "-nodes", "-days", "2", "-config", config.path, "-keyout", key, "-out", certificate])
        try Self.run("/usr/bin/openssl", ["pkcs12", "-export", "-inkey", key, "-in", certificate, "-out", both, "-passout", "pass:test"])
        try Self.run("/usr/bin/security", ["create-keychain", "-p", "test", keychain(name)])
        try Self.run("/usr/bin/security", ["unlock-keychain", "-p", "test", keychain(name)])
        try Self.run("/usr/bin/security", ["import", both, "-k", keychain(name), "-P", "test", "-T", "/usr/bin/codesign"])
        try Self.run("/usr/bin/security", ["set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", "test", keychain(name)])
    }

    func remove() {
        for name in ["own", "foreign"] { _ = CommandLineTool.run("/usr/bin/security", ["delete-keychain", keychain(name)]) }
        try? FileManager.default.removeItem(at: folder)
    }

    @discardableResult
    func app(_ version: String, in place: URL, signed: String? = "own", identifier: String = Factory.identifier, weight: Int = 0) throws -> URL {
        let app = place.appendingPathComponent("Tandem Sound.app"), contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: binary, to: contents.appendingPathComponent("MacOS/Tandem Sound"))
        try Data("text of \(version)".utf8).write(to: contents.appendingPathComponent("Resources/text.txt"))
        // Nothing that could be compressed.
        try Data((0..<weight).map { _ in UInt8.random(in: 0...255) }).write(to: contents.appendingPathComponent("Resources/noise"))
        let info: [String: Any] = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "CFBundleExecutable": "Tandem Sound", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        if let signed {
            let list = try Self.run("/usr/bin/security", ["find-identity", "-p", "codesigning", keychain(signed)])
            let hash = list.split(whereSeparator: \.isWhitespace).first { $0.count == 40 }.map(String.init) ?? ""
            try Self.run("/usr/bin/codesign", ["--force", "--timestamp=none", "--options", "runtime", "--keychain", keychain(signed), "--sign", hash, app.path])
        } else {
            try Self.run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        }
        return app
    }

    /// "change" spoils the app after it was signed.
    func image(_ version: String, signed: String? = "own", identifier: String = Factory.identifier, weight: Int = 0, change: (URL) throws -> Void = { _ in }) throws -> Data {
        let place = folder.appendingPathComponent(UUID().uuidString), file = folder.appendingPathComponent(UUID().uuidString + ".dmg")
        try change(app(version, in: place, signed: signed, identifier: identifier, weight: weight))
        try Self.run("/usr/bin/hdiutil", ["create", "-quiet", "-srcfolder", place.path, "-volname", "Tandem Sound test", "-format", "UDZO", file.path])
        return try Data(contentsOf: file)
    }
}

/// The way GitHub answers.
private func answer(_ tag: String, file: URL? = nil, data: Data = Data(), digest: String? = nil, notes: String = "## New\n- **One**\n- [Two](https://example.com)") -> Data {
    var assets: [[String: Any]] = [["name": "Source.zip", "browser_download_url": "https://github.com/x.zip", "size": 5, "digest": "sha256:" + String(repeating: "0", count: 64)]]
    if let file {
        let sum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        assets.append(["name": "Tandem-Sound-\(tag).dmg", "browser_download_url": file.absoluteString, "size": data.count, "digest": digest ?? "sha256:" + sum])
    }
    return try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "name": "Tandem Sound \(tag)", "body": notes, "assets": assets, "draft": false] as [String: Any])
}

@MainActor func updateTests() async {
    await test("versions are compared as numbers") {
        func v(_ text: String) -> Version { Version(text)! }
        expect(v("2.10") > v("2.9")); expect(v("2.1") > v("2.0.9")); expect(v("10.0") > v("9.9.9")); expect(v("v2.2") > v("2.1"))
        expect(v("2.1") == v("2.1.0")); expect(!(v("2.1") > v("2.1.0"))); expect(v("2.0") < v("2.1"))
        for text in ["", "2.", ".1", "2.x", "beta", "2.1-beta", "-1", "1.2.3.4.5", "٢.١"] { expect(Version(text) == nil, text) }
        equal(v("v2.2").text, "2.2")
    }
    await test("the answer of GitHub") {
        let release = Release(answer: answer("v2.2", file: URL(string: "https://github.com/ofkarat/Tandem-Sound/releases/download/v2.2/Tandem-Sound-2.2.dmg")!, data: Data("abc".utf8)))
        equal(release?.version.text, "2.2"); equal(release?.notes, ["New", "• One", "• Two"])
        equal(release?.file?.sha256, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"); equal(release?.file?.size, 3)
        expect(Release(answer: answer("2.2"))?.file == nil, "no disk image"); expect(Release(answer: answer("latest")) == nil)
        expect(Release(answer: answer("2.2", file: URL(string: "https://github.com/a.dmg")!, digest: "md5:1"))?.file == nil, "no SHA-256")
        expect(Release(answer: Data("<html>".utf8)) == nil)
    }
    await test("of the description only the news, in the language of the app") {
        func news(_ text: String, _ language: String) -> [String]? { Release(answer: answer("2.4", notes: text))?.news(in: language) }
        let text = "Hello\n### What's new in 2.4\nThree ways.\n\n- **One.** Two\n### Что нового в 2.4\nТри способа.\n### Що нового у 2.4\nТри способи.\n### Install\nOpen the file."
        equal(news(text, "en"), ["Three ways.", "• One. Two"])
        equal(news(text, "ru"), ["Три способа."]); equal(news(text, "uk"), ["Три способи."])
        equal(news(text, "de"), ["Three ways.", "• One. Two"], "no German: English")
        equal(news("## WHAT’S NEW\r\nOne\r\n## Install\r\nTwo", "ru"), ["One"], "no Russian: English, any case and any apostrophe")
        equal(news("## Что нового\nОдин", "de"), ["Что нового", "Один"], "neither German nor English: everything")
        equal(news("What's new\nOne\n## What's newest\nTwo", "en"), ["What's new", "One", "What's newest", "Two"], "no such heading: everything")
        equal(news("", "en"), [])
        let folded = "\(text)\n<details><summary>More</summary>\n\n### Deutsch (de)\n\nDrei Wege.\n\n- **Eins.** Zwei\n\n### Español (Latinoamérica) (es-419)\n\nTres.\n\n</details>\nThe end."
        equal(news(folded, "de"), ["Drei Wege.", "• Eins. Zwei"], "by the code in the heading"); equal(news(folded, "es-419"), ["Tres."], "up to the end of the block")
        equal(news(folded, "es"), ["Three ways.", "• One. Two"], "another Spanish: English"); equal(news(folded, "ru"), ["Три способа."])
    }
    await test("the description from Scripts/release_notes.py: the news in each of the 40 languages") {
        let script = CommandLineTool.run("/usr/bin/python3", [repository.appendingPathComponent("Scripts/release_notes.py").path])
        equal(script.status, 0)
        let newest = VersionNews.load().first, stories = newest?.stories ?? [:], release = Release(answer: answer(newest?.version ?? "", notes: script.output))
        equal(stories.count, 40)
        for (language, story) in stories {
            equal(release?.news(in: language), [story.intro] + story.points.map { "• \($0.title) \($0.text)" }, language)
        }
        for language in AppLanguage.all { expect(["en", "ru", "uk"].contains(language.rawValue) || script.output.contains("\n### \(language.ownName) (\(language.rawValue))\n"), language.rawValue) }
    }
    await test("the one address the app asks, and only files from GitHub") {
        let source = UpdateSource()
        equal(source.latest.absoluteString, "https://api.github.com/repos/ofkarat/Tandem-Sound/releases/latest")
        equal(source.page.absoluteString, "https://github.com/ofkarat/Tandem-Sound"); equal(source.releases.absoluteString, "https://github.com/ofkarat/Tandem-Sound/releases")
        expect(source.trusts(URL(string: "https://github.com/ofkarat/Tandem-Sound/releases/download/v2.2/a.dmg")!))
        for bad in ["http://github.com/a.dmg", "https://example.com/a.dmg", "https://github.com.example.com/a.dmg", "file:///a.dmg"] { expect(!source.trusts(URL(string: bad)!), bad) }
    }

    let name = "com.ofkarat.tandemsound.tests.updates.\(getpid())"
    let defaults = UserDefaults(suiteName: name)!
    let web: FakeGitHub, factory: Factory
    do { web = try await FakeGitHub(); factory = try Factory(testRoot.appendingPathComponent("updates")) } catch { return expect(false, "the tests of the updates could not begin: \(error)") }
    defer { web.stop(); factory.remove(); defaults.removePersistentDomain(forName: name) }
    let latest = web.root.appendingPathComponent("latest"), file = web.root.appendingPathComponent("Tandem-Sound.dmg")
    let clock = FakeClock(), fm = FileManager.default

    /// A folder with version 2.1 in it, and the updates of this copy.
    @MainActor final class Rig {
        let folder: URL, app: URL, controller: UpdateController
        var offers: [Bool] = [], pages: [URL] = [], installed = 0, trash: [String] = []
        init(_ factory: Factory, _ defaults: UserDefaults, _ latest: URL, _ clock: FakeClock, _ name: String, version: String = "2.1") throws {
            defaults.removePersistentDomain(forName: name)
            folder = factory.folder.appendingPathComponent("Applications " + UUID().uuidString)
            app = try factory.app(version, in: folder)
            var code: SecStaticCode?
            SecStaticCodeCreateWithPath(app as CFURL, [], &code)
            var installer = UpdateInstaller(app: app, current: Version(version)!, requirement: UpdateInstaller.requirement(of: code!)!, identifier: Factory.identifier)
            let bin = factory.folder.appendingPathComponent("Trash " + UUID().uuidString)
            installer.discard = { old in
                try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: old, to: bin.appendingPathComponent(old.lastPathComponent))
            }
            self.bin = bin
            controller = UpdateController(defaults: defaults, source: UpdateSource(local: latest), current: Version(version)!, installer: installer, now: { clock.now })
            controller.onFound = { [unowned self] in self.offers.append($0) }
            controller.openPage = { [unowned self] in self.pages.append($0) }
            controller.onInstalled = { [unowned self] in self.installed += 1 }
        }
        private let bin: URL
        func version(_ folder: URL) -> String? {
            let info = NSDictionary(contentsOf: folder.appendingPathComponent("Tandem Sound.app/Contents/Info.plist"))
            return info?["CFBundleShortVersionString"] as? String
        }
        var shown: String? { version(folder) }
        var thrownAway: String? { version(bin) }
        /// Nothing was changed: the same version, alone in its folder, with a valid signature.
        func isUntouched() -> Bool {
            shown == "2.1" && thrownAway == nil && installed == 0 && (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["Tandem Sound.app"]
                && CommandLineTool.run("/usr/bin/codesign", ["--verify", "--strict", app.path]).status == 0
        }
        func install() async {
            controller.install()
            _ = await until(12) { [.offer, .failed(.check), .failed(.download)].contains(self.controller.stage) || self.installed > 0 }
        }
    }
    @MainActor func rig() throws -> Rig { try Rig(factory, defaults, latest, clock, name) }

    await test("a new version is found, offered, downloaded, checked and put in the place of the old one") {
        let r = try rig(), data = try factory.image("2.2")
        web.set("latest", .data(answer("v2.2", file: file, data: data))); web.set("Tandem-Sound.dmg", .data(data))
        await r.controller.look(byHand: false)
        equal(r.offers, [false]); equal(r.controller.found?.version.text, "2.2"); expect(r.controller.isFresh); equal(r.controller.check, .idle)
        await r.install()
        equal(r.installed, 1); equal(r.shown, "2.2"); equal(r.thrownAway, "2.1", "the old one is in the Trash"); expect(r.controller.found == nil)
        equal(CommandLineTool.run("/usr/bin/codesign", ["--verify", "--strict", r.app.path]).status, 0)
        equal(try fm.contentsOfDirectory(atPath: r.folder.path), ["Tandem Sound.app"])
    }
    await test("the same version, an older one and none at all: nothing to offer, a calm answer by hand") {
        for answer in [FakeGitHub.Answer.data(answer("2.1", file: file)), .data(answer("v2.1.0", file: file)), .data(answer("2.0.9", file: file)), .status(404)] {
            let r = try rig()
            web.set("latest", answer)
            await r.controller.look(byHand: false)
            equal(r.controller.check, .idle, "silent"); expect(r.offers.isEmpty && r.controller.found == nil)
            await r.controller.look(byHand: true)
            equal(r.controller.check, .upToDate); expect(r.offers.isEmpty && r.controller.found == nil)
            r.controller.forgetMessage()
            equal(r.controller.check, .idle)
        }
    }
    await test("no answer or a wrong one: silent by itself, short by hand") {
        let r = try rig()
        for answer in [FakeGitHub.Answer.status(500), .status(403), .data(Data("<html>".utf8)), .broken(answer("2.2"), after: 20)] {
            web.set("latest", answer)
            clock.run(90_000)
            await r.controller.look(byHand: false)
            equal(r.controller.check, .idle)
            await r.controller.look(byHand: true)
            equal(r.controller.check, .noAnswer)
            r.controller.forgetMessage()
        }
        let nobody = UpdateController(defaults: defaults, source: UpdateSource(local: URL(string: "http://127.0.0.1:9/latest")!), current: Version("2.1")!, installer: nil, now: { clock.now })
        await nobody.look(byHand: true)
        equal(nobody.check, .noAnswer); expect(nobody.found == nil && r.offers.isEmpty)
    }
    await test("once a day, and at any time by hand; switched off it asks only by hand") {
        let r = try rig()
        web.set("latest", .status(404))
        let before = web.requests.count
        await r.controller.look(byHand: false); await r.controller.look(byHand: false)
        clock.run(86_000); await r.controller.look(byHand: false)
        equal(web.requests.count - before, 1)
        await r.controller.look(byHand: true)
        equal(web.requests.count - before, 2)
        clock.run(86_401); await r.controller.look(byHand: false)
        equal(web.requests.count - before, 3)
        r.controller.isAutomatic = false
        expect(!UpdateController(defaults: defaults, source: UpdateSource(local: latest), current: Version("2.1")!, installer: nil).isAutomatic)
    }
    await test("\"Later\": this version does not come up again, the next one does, also after a launch") {
        let r = try rig()
        web.set("latest", .data(answer("2.2")))
        await r.controller.look(byHand: false)
        expect(r.controller.isFresh)
        r.controller.postpone()
        expect(!r.controller.isFresh && r.controller.found != nil)
        let again = UpdateController(defaults: defaults, source: UpdateSource(local: latest), current: Version("2.1")!, installer: nil, now: { clock.now })
        equal(again.found?.version.text, "2.2"); expect(!again.isFresh, "the next launch")
        web.set("latest", .data(answer("2.3")))
        await again.look(byHand: true)
        equal(again.found?.version.text, "2.3"); expect(again.isFresh)
        let updated = UpdateController(defaults: defaults, source: UpdateSource(local: latest), current: Version("2.3")!, installer: nil, now: { clock.now })
        expect(updated.found == nil, "already installed")
    }

    // Everything that must not be installed.
    let good = (try? factory.image("2.2", weight: 1_000_000)) ?? Data()
    @MainActor func refused(_ what: String, _ stage: UpdateController.Stage, tag: String = "2.2", _ data: Data, sent: FakeGitHub.Answer? = nil, digest: String? = nil) async {
        await test(what + ": nothing changes") {
            let r = try rig()
            web.set("latest", .data(answer(tag, file: file, data: data, digest: digest))); web.set("Tandem-Sound.dmg", sent ?? .data(data))
            await r.controller.look(byHand: true)
            equal(r.controller.found?.version.text, tag)
            await r.install()
            equal(r.controller.stage, stage)
            expect(r.isUntouched())
            expect(r.pages.isEmpty)
            r.controller.openReleases()
            equal(r.pages, [web.root], "the page with the releases")
        }
    }
    do {
        await refused("a file with another checksum", .failed(.check), good, sent: .data(Data(good.dropLast() + [good.last! ^ 1])))
        await refused("a broken disk image", .failed(.check), Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }))
        await refused("signed by somebody else", .failed(.check), try factory.image("2.2", signed: "foreign"))
        await refused("signed without a certificate", .failed(.check), try factory.image("2.2", signed: nil))
        await refused("changed after it was signed", .failed(.check), try factory.image("2.2") { try Data("other".utf8).write(to: $0.appendingPathComponent("Contents/Resources/text.txt")) })
        await refused("another app of the same developer", .failed(.check), try factory.image("2.2", identifier: "com.ofkarat.other"))
        await refused("an older app under a new number", .failed(.check), try factory.image("2.0.9"))
        await refused("not the version that was promised", .failed(.check), try factory.image("2.3"))
        await refused("the connection breaks", .failed(.download), good, sent: .broken(good, after: good.count / 2))
        await refused("the file is not there", .failed(.download), good, sent: .status(404))
        await refused("a larger file than promised", .failed(.check), Data(good.prefix(1000)), sent: .data(good))
        await refused("no SHA-256 in the answer", .failed(.check), good, digest: "sha1:abc")
    } catch { expect(false, "\(error)") }

    await test("cancelled in the middle: nothing changes, and it can begin anew") {
        let r = try rig()
        web.set("latest", .data(answer("2.2", file: file, data: good))); web.set("Tandem-Sound.dmg", .stuck(good, after: good.count / 2))
        await r.controller.look(byHand: true)
        r.controller.install()
        let began = await until(5) { if case .downloading(let part) = r.controller.stage { return part > 0 } else { return false } }
        expect(began, "\(r.controller.stage)")
        r.controller.cancelInstalling()
        let stopped = await until(5) { r.controller.stage == .offer }
        expect(stopped && r.isUntouched())
        web.set("Tandem-Sound.dmg", .data(good))
        await r.install()
        equal(r.shown, "2.2"); equal(r.installed, 1)
    }
    await test("something else is being done meanwhile: the app is not replaced") {
        let r = try rig()
        web.set("latest", .data(answer("2.2", file: file, data: good))); web.set("Tandem-Sound.dmg", .data(good))
        await r.controller.look(byHand: true)
        r.controller.mayReplace = { false }
        await r.install()
        equal(r.controller.stage, .offer); expect(r.isUntouched())
    }
    await test("no right to change the folder: the page with the releases opens") {
        let r = try rig()
        web.set("latest", .data(answer("2.2", file: file, data: good)))
        await r.controller.look(byHand: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: r.folder.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: r.folder.path) }
        expect(!r.controller.install())
        equal(r.pages, [web.root]); equal(r.controller.stage, .offer); expect(r.isUntouched())
    }
    await test("the Trash does not take the old version: the new one is in its place all the same") {
        let r = try rig()
        var installer = UpdateInstaller(app: r.app, current: Version("2.1")!, requirement: UpdateInstaller.requirement(of: try code(r.app))!, identifier: Factory.identifier)
        installer.discard = { _ in throw UpdateError.replace("no Trash") }
        web.set("Tandem-Sound.dmg", .data(good))
        try await installer.install(Release(answer: answer("2.2", file: file, data: good))!, progress: { _ in }, downloaded: {}, mayReplace: { true })
        equal(r.shown, "2.2")
    }
    await test("nothing is left behind: no disk images, no temporary folders") {
        let mounted = CommandLineTool.run("/usr/bin/hdiutil", ["info"]).output
        expect(!mounted.contains("TandemSoundUpdate-"))
        let left = try fm.contentsOfDirectory(atPath: fm.temporaryDirectory.path).filter { $0.hasPrefix("TandemSoundUpdate-") }
        equal(left, [])
    }
}

private func code(_ app: URL) throws -> SecStaticCode {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { throw UpdateError.check("no signature") }
    return code
}
