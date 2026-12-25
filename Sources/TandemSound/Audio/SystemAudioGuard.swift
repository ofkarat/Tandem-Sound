// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation

/// What Tandem Sound changed in the system audio setup, its volume included, persisted so that the watchdog
/// (or the next launch) can put everything back even after a crash or `kill -9`.
struct SessionJournal: Codable {
    var pid: Int32
    var clean = false
    var originalOutputUID: String?
    var originalInputUID: String?
    var originalSystemOutputUID: String?
    var setOutputUID: String?
    var setInputUID: String?
    var setSystemOutputUID: String?
    /// The output whose volume is lent to the headphones, and how loud it was itself.
    var lent: Lent?
    /// The headphones that go on playing without Tandem Sound. Nil: nobody hears anything from it.
    var heir: Heir?

    struct Lent: Codable {
        let uid: String
        let own: Loudness
    }

    struct Heir: Codable, Equatable {
        let uid: String
        /// It is silent there just now, and so it stays.
        let isSilent: Bool
    }

    static var url: URL {
        let dir = AppPaths.support
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("session.json")
    }

    static func load() -> SessionJournal? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SessionJournal.self, from: d)
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { try? d.write(to: SessionJournal.url, options: .atomic) }
    }

    /// What was heard in the headphones stays there: from now on macOS plays in them itself, and nothing comes out of the Mac. Every player follows
    /// to the new output in its own time, a few tenths of a second. "isHeld": until then Tandem Sound keeps from the Mac what they play. After a crash
    /// the Mac is silent instead. "atLeast": so long some of them may still be on their way to the output before.
    @discardableResult
    mutating func handOver(isHeld: Bool, atLeast: TimeInterval = 0) -> Bool {
        let selector = kAudioHardwarePropertyDefaultOutputDevice
        guard let heir, let new = CA.deviceID(forUID: heir.uid), let old = CA.defaultDevice(selector) else { return false }
        if heir.isSilent { OutputLoudness.setSilence(new, true) }
        guard old != new else { return false }
        let isSilenced = OutputLoudness.isSilenced(old)
        if !isHeld { OutputLoudness.setSilence(old, true) }
        defer { if !isHeld { OutputLoudness.setSilence(old, isSilenced) } }
        guard CA.setDefaultDevice(selector, new) == noErr else { return false }
        // The alert sounds had gone along with the output before, so they do it again.
        if setSystemOutputUID != nil { CA.setDefaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, new) }
        (setOutputUID, setSystemOutputUID) = (nil, nil)
        let start = Date()
        while case let time = Date().timeIntervalSince(start), time < atLeast || time < 1.5 && CA.isPlayed(old) { usleep(10_000) }
        return true
    }

    /// Restores what was changed. Only touches a default device if it is still the one we set.
    func restore(log: Bool) {
        func restoreDevice(_ sel: AudioObjectPropertySelector, set: String?, original: String?, what: String) {
            guard let set, let original, set != original else { return }
            guard let cur = CA.defaultDevice(sel), CA.string(cur, CA.address(kAudioDevicePropertyDeviceUID)) == set else { return }
            guard let orig = CA.deviceID(forUID: original) else { return }
            let st = CA.setDefaultDevice(sel, orig)
            if log { journal(.info, J("Restored %@ (%@)", J(what), CA.string(orig, CA.address(kAudioObjectPropertyName)) ?? original) + (st == noErr ? "" : " – \(CA.fourCC(st))")) }
        }
        restoreVolume(log: log)
        restoreDevice(kAudioHardwarePropertyDefaultOutputDevice, set: setOutputUID, original: originalOutputUID, what: "system output")
        restoreDevice(kAudioHardwarePropertyDefaultInputDevice, set: setInputUID, original: originalInputUID, what: "system input")
        restoreDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, set: setSystemOutputUID, original: originalSystemOutputUID, what: "alert sounds output")
    }

    func restoreVolume(log: Bool) {
        guard let lent, let device = CA.deviceID(forUID: lent.uid) else { return }
        // Whoever has silenced the Mac meanwhile finds it silent.
        OutputLoudness.write(device, Loudness(volume: lent.own.volume, isMuted: lent.own.isMuted || OutputLoudness.isSilenced(device)))
        if log { journal(.info, J("The volume of the Mac is as before (%@)", CA.string(device, CA.address(kAudioObjectPropertyName)) ?? lent.uid)) }
    }
}

/// Owns every change Tandem Sound makes to the default devices of the system, and remembers the volume it has borrowed.
final class SystemAudioGuard {
    private(set) var session: SessionJournal
    private var watchdog: Process?
    /// When the output of the Mac was changed here for the last time.
    private var movedAt = Date.distantPast

    init() {
        // A previous session that did not end cleanly (and whose watchdog did not run): restore first.
        if let old = SessionJournal.load(), !old.clean, old.pid != getpid(), !SystemAudioGuard.isTandemSound(old.pid) {
            old.restore(log: true)
            journal(.info, J("Recovered system audio settings after an unexpected exit"))
        }
        session = SessionJournal(pid: getpid())
        session.originalOutputUID = SystemAudioGuard.uid(kAudioHardwarePropertyDefaultOutputDevice)
        session.originalInputUID = SystemAudioGuard.uid(kAudioHardwarePropertyDefaultInputDevice)
        session.originalSystemOutputUID = SystemAudioGuard.uid(kAudioHardwarePropertyDefaultSystemOutputDevice)
        session.save()
        startWatchdog()
    }

    /// Whether the session's process still runs. Its number alone is not enough: macOS reuses them.
    private static func isTandemSound(_ pid: pid_t) -> Bool {
        guard kill(pid, 0) == 0, let path = ProcessResolver.executablePath(pid), let own = Bundle.main.executableURL else { return false }
        return (path as NSString).lastPathComponent == own.lastPathComponent
    }

    static func uid(_ sel: AudioObjectPropertySelector) -> String? {
        CA.defaultDevice(sel).flatMap { CA.string($0, CA.address(kAudioDevicePropertyDeviceUID)) }
    }

    private func startWatchdog() {
        guard let exe = Bundle.main.executableURL else { return }
        let p = Process()
        p.executableURL = exe
        p.arguments = [Watchdog.flag, String(getpid())]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            watchdog = p
        } catch {
            journal(.error, J("Watchdog: %@", error.localizedDescription))
        }
    }

    // MARK: - Changes

    func setDefaultOutput(_ device: AudioDeviceInfo) {
        guard SystemAudioGuard.uid(kAudioHardwarePropertyDefaultOutputDevice) != device.uid else { return }
        let st = CA.setDefaultDevice(kAudioHardwarePropertyDefaultOutputDevice, device.id)
        if st == noErr {
            movedAt = Date()
            session.setOutputUID = device.uid
            session.save()
            journal(.info, J("System output set to %@", device.name))
        }
    }

    func setDefaultInput(_ device: AudioDeviceInfo) {
        guard SystemAudioGuard.uid(kAudioHardwarePropertyDefaultInputDevice) != device.uid else { return }
        let st = CA.setDefaultDevice(kAudioHardwarePropertyDefaultInputDevice, device.id)
        if st == noErr {
            session.setInputUID = device.uid
            session.save()
            journal(.info, J("System input set to %@", device.name))
        }
    }

    func setSystemOutput(_ device: AudioDeviceInfo) {
        guard SystemAudioGuard.uid(kAudioHardwarePropertyDefaultSystemOutputDevice) != device.uid else { return }
        let st = CA.setDefaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, device.id)
        if st == noErr {
            session.setSystemOutputUID = device.uid
            session.save()
            journal(.info, J("Alert sounds output set to %@", device.name))
        }
    }

    /// The user has chosen another output meanwhile: that is where the Mac plays afterwards.
    func outputChosen(_ uid: String) {
        guard uid != session.setOutputUID, uid != session.originalOutputUID || session.setOutputUID != nil else { return }
        (session.originalOutputUID, session.setOutputUID) = (uid, nil)
        session.save()
    }

    /// The volume of an output is lent to the headphones, or it has it back.
    func lend(_ uid: String, _ own: Loudness?) {
        session.lent = own.map { .init(uid: uid, own: $0) }
        session.save()
    }

    /// Who listens now and goes on listening when Tandem Sound is gone.
    func name(heir: SessionJournal.Heir?) {
        guard session.heir != heir else { return }
        session.heir = heir
        session.save()
    }

    /// Puts back what this session changed (only where the user didn't change it since).
    func restoreSystemOutput() {
        var j = session
        j.setInputUID = nil; j.setSystemOutputUID = nil; j.lent = nil
        j.restore(log: true)
        session.setOutputUID = nil
        session.save()
    }

    func restoreInput() {
        var j = session
        j.setOutputUID = nil; j.setSystemOutputUID = nil; j.lent = nil
        j.restore(log: true)
        session.setInputUID = nil
        session.save()
    }

    /// The app quits. "isHeld": the headphones play on until all of this is done, so nobody hears how the Mac changes its output.
    func restoreAll(isHeld: Bool) {
        if session.handOver(isHeld: isHeld, atLeast: 0.5 - Date().timeIntervalSince(movedAt)), let heir = session.heir, let device = CA.deviceID(forUID: heir.uid) {
            journal(.info, J("The sound stays in %@: macOS plays there itself now", CA.string(device, CA.address(kAudioObjectPropertyName)) ?? heir.uid))
        }
        session.restore(log: true)
        session.setOutputUID = nil
        session.setInputUID = nil
        session.setSystemOutputUID = nil
        session.lent = nil
        session.heir = nil
        session.clean = true
        session.save()
    }
}

/// Second instance of the app binary that waits for the main process to exit and, if it did not
/// exit cleanly, restores the system audio settings from the session journal.
enum Watchdog {
    static let flag = "--tandem-watchdog"

    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count, let parent = Int32(args[i + 1]) else { return }
        run(parent: parent)
    }

    private static func run(parent: pid_t) -> Never {
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        signal(SIGHUP, SIG_IGN)
        let kq = kqueue()
        var ev = kevent(ident: UInt(parent), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT),
                        fflags: NOTE_EXIT, data: 0, udata: nil)
        if kevent(kq, &ev, 1, nil, 0, nil) == 0 {
            var out = kevent()
            while kill(parent, 0) == 0 {
                var timeout = timespec(tv_sec: 5, tv_nsec: 0)
                if kevent(kq, nil, 0, &out, 1, &timeout) > 0 { break }
            }
        } else {
            while kill(parent, 0) == 0 { sleep(1) }
        }
        // The sound comes out of the Mac again at once: first of all it goes back into the headphones, and the Mac gets its volume.
        if var j = SessionJournal.load(), j.pid == parent, !j.clean {
            j.handOver(isHeld: false)
            j.restoreVolume(log: false)
            usleep(200_000)
            j.restore(log: false)
            j.clean = true
            j.save()
        }
        exit(0)
    }
}
