// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import CoreAudio
import Darwin
import Foundation

/// One Core Audio client process.
struct AudioProcessInfo: Hashable {
    let objectID: AudioObjectID
    let pid: pid_t
    let bundleID: String?
    let isRunningOutput: Bool
}

/// A user-visible program: a main app with all its audio helper processes.
struct AudioProgram: Identifiable, Hashable {
    let id: String            // program key: main bundle ID (or executable path)
    var name: String
    var bundlePath: String?
    var processes: [AudioProcessInfo]
    var isApp: Bool           // has a regular .app bundle
    var isPlaying: Bool { processes.contains { $0.isRunningOutput } }
    var objectIDs: [AudioObjectID] { processes.map(\.objectID) }
}

/// Resolves which app a process belongs to.
enum ProcessResolver {
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    /// Not documented. Without it, helper processes are still matched to their
    /// app through the bundle path they run from.
    private static let responsibleFn: ResponsibleFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(sym, to: ResponsibleFn.self)
    }()

    static func responsiblePID(_ pid: pid_t) -> pid_t {
        guard let fn = responsibleFn else { return pid }
        let r = fn(pid)
        return r > 0 ? r : pid
    }

    static func executablePath(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        guard n > 0 else { return nil }
        return String(cString: buf)
    }

    /// Outermost `.app` bundle in a path (helpers live inside their main app).
    static func outermostApp(in path: String) -> String? {
        guard let r = path.range(of: ".app/") ?? (path.hasSuffix(".app") ? path.range(of: ".app", options: .backwards) : nil) else { return nil }
        return String(path[path.startIndex..<path.index(r.lowerBound, offsetBy: 4)])
    }

    struct Owner { let key: String; let name: String; let bundlePath: String?; let isApp: Bool }

    private static var cache: [pid_t: Owner] = [:]

    static func owner(of process: AudioProcessInfo) -> Owner {
        if let c = cache[process.pid] { return c }
        let o = resolve(process)
        cache[process.pid] = o
        return o
    }

    static func pruneCache(alive: Set<pid_t>) {
        cache = cache.filter { alive.contains($0.key) }
    }

    /// Name as in the Finder, without the extension (only the extension: "com.apple.…" stays whole).
    static func displayName(of app: String) -> String {
        let name = FileManager.default.displayName(atPath: app)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private static func resolve(_ p: AudioProcessInfo) -> Owner {
        let rpid = responsiblePID(p.pid)
        for pid in [rpid, p.pid] {
            // only real apps: background services (daemons, XPC services such as WebKit's) are handled below
            if let app = NSRunningApplication(processIdentifier: pid), let url = app.bundleURL,
               let outer = outermostApp(in: url.path + "/"),
               let bundle = Bundle(path: outer), let bid = bundle.bundleIdentifier {
                let name = displayName(of: outer)
                return Owner(key: bid, name: name, bundlePath: outer, isApp: true)
            }
            if let path = executablePath(pid), let outer = outermostApp(in: path), let bundle = Bundle(path: outer), let bid = bundle.bundleIdentifier {
                let name = displayName(of: outer)
                return Owner(key: bid, name: name, bundlePath: outer, isApp: true)
            }
        }
        // Safari plays through the shared WebKit GPU process.
        if let bid = p.bundleID, bid.hasPrefix("com.apple.WebKit") {
            let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari")?.path
            return Owner(key: "com.apple.Safari", name: "Safari", bundlePath: safari, isApp: true)
        }
        let path = executablePath(p.pid) ?? ""
        let name = path.isEmpty ? (p.bundleID ?? "PID \(p.pid)") : (path as NSString).lastPathComponent
        return Owner(key: p.bundleID?.isEmpty == false ? p.bundleID! : (path.isEmpty ? "pid.\(p.pid)" : path), name: name, bundlePath: nil, isApp: false)
    }
}

/// Watches kAudioHardwarePropertyProcessObjectList and groups processes into programs.
final class AudioProgramMonitor {
    private(set) var processes: [AudioProcessInfo] = []
    private(set) var programs: [AudioProgram] = []
    /// Process object of Tandem Sound itself (always excluded from taps).
    private(set) var ownProcessObject: AudioObjectID = kAudioObjectUnknown
    /// systemsoundserverd: plays macOS alert and UI sounds.
    private(set) var alertSoundProcesses: [AudioObjectID] = []
    var onChange: (() -> Void)?
    var onPlayingChange: (() -> Void)?

    private let listListener = CAListenerBag()
    private let processListeners = CAListenerBag()
    private var watched: Set<AudioObjectID> = []
    private var isReloadDue = false
    private var lastPlayed: [String: Date] = [:]

    init() {
        listListener.add(CA.system, CA.address(kAudioHardwarePropertyProcessObjectList)) { [weak self] in self?.reloadSoon() }
        reload()
    }

    func ownObject() -> AudioObjectID {
        var pid = getpid()
        var a = CA.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var obj = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(CA.system, &a, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &obj)
        return obj
    }

    /// The same news often comes with several signs at once: to look once is enough.
    private func reloadSoon() {
        guard !isReloadDue else { return }
        isReloadDue = true
        DispatchQueue.main.async { [weak self] in
            self?.isReloadDue = false
            self?.reload()
        }
    }

    func reload() {
        let ids = CA.objectIDs(CA.system, CA.address(kAudioHardwarePropertyProcessObjectList))
        // Listened to first and looked at afterwards: a player often begins in the very moment it appears, and nobody would say so again.
        watch(Set(ids))
        if ownProcessObject == kAudioObjectUnknown { ownProcessObject = ownObject() }
        let me = getpid()
        var list: [AudioProcessInfo] = []
        for id in ids {
            guard let pidRaw = CA.int32(id, CA.address(kAudioProcessPropertyPID)) else { continue }
            let pid = pid_t(pidRaw)
            if pid == me { ownProcessObject = id; continue }
            let bid = CA.string(id, CA.address(kAudioProcessPropertyBundleID))
            let out = (CA.uint32(id, CA.address(kAudioProcessPropertyIsRunningOutput)) ?? 0) != 0
            list.append(AudioProcessInfo(objectID: id, pid: pid, bundleID: bid, isRunningOutput: out))
        }
        let changedStructure = Set(list.map(\.objectID)) != Set(processes.map(\.objectID))
        let changedPlaying = Set(list.filter(\.isRunningOutput).map(\.objectID)) != Set(processes.filter(\.isRunningOutput).map(\.objectID))
        processes = list
        alertSoundProcesses = list.filter { ($0.bundleID ?? "").contains("systemsoundserver") || ProcessResolver.executablePath($0.pid)?.hasSuffix("/systemsoundserverd") == true }.map(\.objectID)
        ProcessResolver.pruneCache(alive: Set(list.map(\.pid)))
        regroup()
        if changedStructure { onChange?() }
        if changedPlaying { onPlayingChange?() }
    }

    /// macOS never says that "is running output" has changed. It says so about the outputs a process plays on, and about its running at all.
    private static let signs = [CA.address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput), CA.address(kAudioProcessPropertyIsRunning)]

    /// Whoever cannot be listened to yet is asked again the next time.
    private func watch(_ ids: Set<AudioObjectID>) {
        for gone in watched.subtracting(ids) { processListeners.remove(object: gone) }
        watched.formIntersection(ids)
        for new in ids.subtracting(watched) {
            if Self.signs.allSatisfy({ processListeners.add(new, $0) { [weak self] in self?.reloadSoon() } }) { watched.insert(new) } else { processListeners.remove(object: new) }
        }
    }

    private func regroup() {
        var byKey: [String: AudioProgram] = [:]
        var order: [String] = []
        for p in processes {
            // alert sounds are handled by the "System" settings, not as a program
            if alertSoundProcesses.contains(p.objectID) { continue }
            let o = ProcessResolver.owner(of: p)
            if byKey[o.key] == nil {
                byKey[o.key] = AudioProgram(id: o.key, name: o.name, bundlePath: o.bundlePath, processes: [], isApp: o.isApp)
                order.append(o.key)
            }
            byKey[o.key]?.processes.append(p)
        }
        let now = Date()
        for (k, prog) in byKey where prog.isPlaying { lastPlayed[k] = now }
        programs = order.compactMap { byKey[$0] }.sorted { a, b in
            if a.isPlaying != b.isPlaying { return a.isPlaying }
            let la = lastPlayed[a.id] ?? .distantPast, lb = lastPlayed[b.id] ?? .distantPast
            if la != lb { return la > lb }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    func program(_ key: String) -> AudioProgram? { programs.first { $0.id == key } }

    /// Programs shown to the user: apps that work with sound, plus anything playing right now.
    var visiblePrograms: [AudioProgram] { programs.filter { $0.isApp || $0.isPlaying } }
}

enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    static func icon(for program: AudioProgram?) -> NSImage {
        guard let p = program else { return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage() }
        return icon(key: p.id, bundlePath: p.bundlePath)
    }
    static func icon(key: String, bundlePath: String?) -> NSImage {
        if let c = cache[key] { return c }
        let path = bundlePath ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: key)?.path
        let img: NSImage
        if let path { img = NSWorkspace.shared.icon(forFile: path) } else {
            img = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil) ?? NSImage()
        }
        img.size = NSSize(width: 32, height: 32)
        cache[key] = img
        return img
    }
}
