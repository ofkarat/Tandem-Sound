// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation

/// Everything the routing plan depends on.
struct RoutingInput {
    struct Device {
        let address: String
        let name: String
        let outputUID: String
        let source: SourceSelection
    }
    var devices: [Device] = []
    var programs: [AudioProgram] = []
    var exceptions: Set<String> = []
    var programVolumes: [String: Double] = [:]
    var ownProcess = AudioObjectID(kAudioObjectUnknown)
    var alertProcesses: [AudioObjectID] = []
    var unrouted: UnroutedMode = .builtInSpeakers
    var systemOutputUID: String?
    var builtInUID: String?
    var keepAliveDevices: Set<String> = []   // devices that need a route even without sources (test tone)
    /// Output whose whole sound goes through the equalizer ("Mac Equalizer"); nil when it is off or flat.
    var macEQOutputUID: String?
}

enum RoutingPlanner {
    /// Computes the desired routes. Rules:
    /// - a program selected for a device plays only on the devices that selected it;
    /// - "All Mac audio" = everything except programs selected for other devices, exceptions and Tandem Sound itself;
    /// - programs with their own volume get their own tap so the volume can be applied;
    /// - unrouted sound follows the "System" setting;
    /// - Mac Equalizer: a device tap takes everything that plays on the system output (except what is
    ///   routed elsewhere) through the equalizer of that output, or of its device card.
    static func plan(_ i: RoutingInput) -> [RouteSpec] {
        let byKey = Dictionary(i.programs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func volume(_ k: String) -> Float { Float(max(0, min(2, i.programVolumes[k] ?? 1))) }
        let customVolume = Set(i.programs.map(\.id).filter { abs(volume($0) - 1) > 0.001 && !i.exceptions.contains($0) })
        let own: [AudioObjectID] = i.ownProcess == kAudioObjectUnknown ? [] : [i.ownProcess]
        let exceptionProcs = i.programs.filter { i.exceptions.contains($0.id) }.flatMap(\.objectIDs)

        var selectedBy: [String: Set<String>] = [:]
        for d in i.devices { for k in d.source.appKeys { selectedBy[k, default: []].insert(d.address) } }
        let selectedAnywhere = Set(selectedBy.keys)

        let anyAllMac = i.devices.contains { $0.source == .allMac }
        var deviceTapExcluded = Set(own + exceptionProcs + i.alertProcesses)
        for k in selectedAnywhere.union(customVolume) { deviceTapExcluded.formUnion(byKey[k]?.objectIDs ?? []) }
        let macEQ = anyAllMac || i.unrouted == .silence ? nil : i.macEQOutputUID
        func deviceTap(_ uid: String) -> TapSpec {
            TapSpec(key: TapSpec.deviceKey, isGlobal: false, processes: deviceTapExcluded.sorted(), gain: 1, deviceUID: uid)
        }

        var specs: [RouteSpec] = []
        for d in i.devices {
            var taps: [TapSpec] = []
            switch d.source {
            case .nothing:
                break
            case .apps(let keys):
                for k in keys where !i.exceptions.contains(k) {
                    guard let p = byKey[k], !p.processes.isEmpty else { continue }
                    taps.append(TapSpec(key: k, isGlobal: false, processes: p.objectIDs.sorted(), gain: volume(k)))
                }
            case .allMac:
                var excluded = Set(own + exceptionProcs + i.alertProcesses)
                for k in selectedAnywhere.union(customVolume) { excluded.formUnion(byKey[k]?.objectIDs ?? []) }
                taps.append(TapSpec(key: TapSpec.globalKey, isGlobal: true, processes: excluded.sorted(), gain: 1))
                for k in customVolume.subtracting(selectedAnywhere).sorted() {
                    guard let p = byKey[k], !p.processes.isEmpty else { continue }
                    taps.append(TapSpec(key: k, isGlobal: false, processes: p.objectIDs.sorted(), gain: volume(k)))
                }
            }
            if d.outputUID == macEQ { taps.insert(deviceTap(d.outputUID), at: 0) }
            if taps.isEmpty && !i.keepAliveDevices.contains(d.address) { continue }
            specs.append(RouteSpec(id: d.address, outputUID: d.outputUID, name: d.name, taps: taps))
        }

        if !anyAllMac {
            switch i.unrouted {
            case .silence:
                if let b = i.builtInUID {
                    let excluded = Set(own + exceptionProcs + i.alertProcesses).sorted()
                    specs.append(RouteSpec(id: "silence", outputUID: b, name: "Silence",
                                           taps: [TapSpec(key: TapSpec.globalKey, isGlobal: true, processes: excluded, gain: 0)],
                                           discard: true))
                }
            case .builtInSpeakers, .dontTouch:
                let routedOutputs = Set(i.devices.map(\.outputUID))
                if let out = i.systemOutputUID, !routedOutputs.contains(out) {
                    var taps: [TapSpec] = out == macEQ ? [deviceTap(out)] : []
                    for k in customVolume.subtracting(selectedAnywhere).sorted() {
                        guard let p = byKey[k], !p.processes.isEmpty else { continue }
                        taps.append(TapSpec(key: k, isGlobal: false, processes: p.objectIDs.sorted(), gain: volume(k)))
                    }
                    if !taps.isEmpty { specs.append(RouteSpec(id: "system", outputUID: out, name: "Mac", taps: taps)) }
                }
            }
        }
        return specs
    }
}

/// Creates, updates and removes routes so that they match the plan.
final class RoutingEngine {
    private(set) var routes: [String: Route] = [:]
    var bufferMode: BufferMode = .auto
    /// Auto mode: buffer size each output settled on (by output UID).
    var autoBufferFrames: [String: UInt32] = [:]
    /// Auto mode grew the buffer of an output (UID, new size): remember it.
    var onAutoBufferChange: ((String, UInt32) -> Void)?
    /// While routes run: how late the sound is may have changed.
    var onTick: (() -> Void)?
    var onFailure: ((RouteSpec, Error) -> Void)?
    var onStarted: ((RouteSpec) -> Void)?
    private var wanted: [String: RouteSpec] = [:]
    private var params: [String: EngineParams] = [:]

    /// Routes that are starting right now. A start can take seconds (Bluetooth), so it runs on a queue of its
    /// own per route; the plan may change meanwhile and is looked at again when the start ends.
    private final class Start {
        private let lock = NSLock()
        private var cancelled = false
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
        func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    }
    private var starting: [String: Start] = [:]
    private var queues: [String: DispatchQueue] = [:]
    private let startGroup = DispatchGroup()
    /// Routes that are fading out.
    private var closing: [ObjectIdentifier: Route] = [:]

    private func close(_ r: Route) {
        let key = ObjectIdentifier(r)
        closing[key] = r
        r.fadeOutAndStop { [weak self] in self?.closing[key] = nil }
    }

    func apply(_ specs: [RouteSpec], params: [String: EngineParams]) {
        wanted = Dictionary(specs.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        self.params = params
        for (id, r) in routes where wanted[id] == nil {
            routes[id] = nil
            if CA.deviceID(forUID: r.spec.outputUID) == nil {
                r.stopNow()
            } else {
                close(r)
            }
            journal(.route, J("Route removed: %@", r.spec.name))
        }
        for spec in specs { bring(spec) }
    }

    /// Makes one route match its spec: in place when only programs or gains changed, else with a new route.
    private func bring(_ spec: RouteSpec) {
        guard starting[spec.id] == nil else { return }   // looked at again when that start ends
        if let r = routes[spec.id], r.canUpdateInPlace(spec), r.spec == spec || r.update(spec) {
            r.setParams(params[spec.id] ?? EngineParams())
        } else {
            start(spec)
        }
    }

    private func start(_ spec: RouteSpec) {
        let token = Start()
        starting[spec.id] = token
        let p = params[spec.id] ?? EngineParams(), frames = initialBufferFrames(spec.outputUID), quality = driftQuality
        let queue = queues[spec.id] ?? DispatchQueue(label: "com.ofkarat.tandemsound.route-start", qos: .userInitiated)
        queues[spec.id] = queue
        queue.async(group: startGroup) { [weak self] in
            guard !token.isCancelled else { return }
            let result = Result { try Route(spec: spec, params: p, bufferFrames: frames, driftQuality: quality) }
            if token.isCancelled {
                if case .success(let r) = result { r.stopNow() }
                return
            }
            DispatchQueue.main.async {
                guard let self, !token.isCancelled else {
                    if case .success(let r) = result { r.stopNow() }
                    return
                }
                self.starting[spec.id] = nil
                self.startEnded(spec, result)
            }
        }
    }

    private func startEnded(_ spec: RouteSpec, _ result: Result<Route, Error>) {
        let old = routes[spec.id]
        guard let want = wanted[spec.id] else {   // not needed any more
            if case .success(let r) = result { r.stopNow() }
            return
        }
        switch result {
        case .success(let r):
            routes[spec.id] = r
            r.activate()
            journal(.route, J("Route started: %@ – %d tap(s), %.0f Hz, buffer %d", spec.name, spec.taps.count, r.sampleRate, Int(r.bufferFrames)))
            startMonitor()
            onStarted?(spec)
            // crossfade: the old route keeps its taps (programs stay muted) until the new one runs
            if let old { close(old) }
            bring(want)   // whatever changed meanwhile
        case .failure(let error):
            if let old, old.spec.outputUID != spec.outputUID {
                old.stopNow()
                routes[spec.id] = nil
            }
            guard want == spec else { bring(want); return }
            journal(.error, J("Route failed: %@ – %@", spec.name, error.localizedDescription))
            onFailure?(spec, error)
        }
    }

    func setParams(_ id: String, _ p: EngineParams) {
        guard wanted[id] != nil else { return }
        params[id] = p
        routes[id]?.setParams(p)
    }

    /// The plan has this route (it may still be starting).
    func wants(_ id: String) -> Bool { wanted[id] != nil }

    /// Builds every route anew: the size of the buffer has changed, or the Mac has slept. What plays goes on until its successor does, so that nothing
    /// comes out of the Mac in between.
    func rebuildAll() {
        starting.values.forEach { $0.cancel() }
        starting.removeAll()
        for spec in wanted.values { start(spec) }
    }

    func stopAll() {
        starting.values.forEach { $0.cancel() }
        starting.removeAll()
        routes.values.forEach { $0.stopNow() }
        closing.values.forEach { $0.stopNow() }
        routes.removeAll()
        closing.removeAll()
        wanted.removeAll()
    }

    /// Stops everything and waits until coreaudiod has let go of it (quitting). A start that hangs is not
    /// waited for longer: its private aggregate and taps go away with the process.
    func shutdown() {
        stopAll()
        _ = startGroup.wait(timeout: .now() + 1.5)
        let done = DispatchSemaphore(value: 0)
        Route.teardownQueue.async { done.signal() }
        _ = done.wait(timeout: .now() + 3)
    }

    func route(_ id: String) -> Route? { routes[id] }

    // MARK: - Rest

    private(set) var isResting = false

    /// Nothing plays any more, or something does again. Only the equalizer of the Mac may rest.
    func rest(_ on: Bool) {
        isResting = on
        for route in routes.values where route.spec.mayRest && route.isResting != on {
            guard !on else { route.rest(); continue }
            route.wake { [weak self] status in
                journal(.error, J("The route did not wake up: %@ (%@)", route.spec.name, CA.fourCC(status)))
                self?.rebuildAll()
            }
        }
        if !routes.isEmpty, routes.values.allSatisfy(\.isResting) {
            monitor?.invalidate()
            monitor = nil
        } else if !routes.isEmpty { startMonitor() }
    }

    // MARK: - Buffer size

    /// Drift compensation resamples the taps that run on another clock; a shorter (medium quality)
    /// resampling filter adds less latency, so the low-latency modes use it.
    private var driftQuality: UInt32 {
        switch bufferMode {
        case .auto, .lowLatency: return UInt32(kAudioAggregateDriftCompensationMediumQuality)
        case .balanced, .stable: return UInt32(kAudioAggregateDriftCompensationHighQuality)
        }
    }

    /// Auto starts at the smallest buffer the output takes (not below 32 frames, about 0.7 ms, where the
    /// per-cycle overhead starts to dominate), or at the size remembered for this output.
    static let autoFloor: UInt32 = 32
    static let autoCeiling: UInt32 = 2048

    func initialBufferFrames(_ outputUID: String) -> UInt32 {
        if let f = bufferMode.frames { return f }
        if let f = autoBufferFrames[outputUID] { return f }
        return RoutingEngine.autoStartFrames(outputUID)
    }

    static func autoStartFrames(_ outputUID: String) -> UInt32 {
        let minimum = CA.deviceID(forUID: outputUID).flatMap(CA.bufferFrameRange)?.lowerBound ?? autoFloor
        return max(minimum, autoFloor)
    }

    private var monitor: Timer?
    private var baseline: [ObjectIdentifier: (dropouts: UInt64, overloads: Int)] = [:]
    private var judge = BufferJudge()
    private var ticks = 0

    /// The Mac falls asleep or has just woken up: for a while dropouts say nothing about the buffer.
    func ignoreDropouts(for seconds: TimeInterval) { judge.ignore(until: Date().addingTimeInterval(seconds)) }

    private func startMonitor() {
        guard monitor == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        monitor = t
    }

    private func tick() {
        if routes.isEmpty {
            monitor?.invalidate()
            monitor = nil
            baseline.removeAll()
            onTick?()
            return
        }
        let live = Set(routes.values.map(ObjectIdentifier.init))
        baseline = baseline.filter { live.contains($0.key) }
        judge.tick(Date())
        for r in routes.values where r.isRunning && !r.isResting {
            let key = ObjectIdentifier(r)
            let now = (dropouts: r.dropouts, overloads: r.overloads)
            defer { baseline[key] = now }
            // the first two seconds after a start or a reconfiguration do not count
            guard bufferMode == .auto, let before = baseline[key], Date().timeIntervalSince(r.reconfiguredAt) > 2 else { continue }
            guard now.dropouts > before.dropouts || now.overloads > before.overloads, judge.isTooSmall(r.spec.outputUID, Date()) else { continue }
            let ceiling = min(r.bufferRange.upperBound, RoutingEngine.autoCeiling)
            guard r.bufferFrames < ceiling else { continue }
            let old = r.bufferFrames
            let new = r.setBufferFrames(min(old * 2, ceiling))
            guard new > old else { r.bufferIsAtMaximum(); continue }
            autoBufferFrames[r.spec.outputUID] = new
            journal(.route, J("Dropouts on %@: buffer %d → %d frames", r.spec.name, Int(old), Int(new)))
            onAutoBufferChange?(r.spec.outputUID, new)
        }
        // At the beginning every second, later now and then.
        ticks += 1
        if ticks % 5 == 0 || routes.values.contains(where: { Date().timeIntervalSince($0.reconfiguredAt) < 10 }) { onTick?() }
    }
}

/// Decides when dropouts mean that the buffer is too small. One of them happens to every Mac; and the time it has slept is no dropout.
struct BufferJudge {
    private var deaf = Date.distantPast
    private var last: Date?
    private var bad: [String: Date] = [:]

    mutating func ignore(until date: Date) { deaf = max(deaf, date) }

    /// Called once a second. A second that lasted much longer: the Mac slept or stood still.
    mutating func tick(_ now: Date) {
        if let last, now.timeIntervalSince(last) > 3 || now < last { ignore(until: now.addingTimeInterval(10)) }
        last = now
        if now < deaf { bad = [:] }
    }

    /// Something was lost in this second. True when it is not the first time within half a minute.
    mutating func isTooSmall(_ output: String, _ now: Date) -> Bool {
        guard now >= deaf else { return false }
        if let before = bad[output], now.timeIntervalSince(before) < 30 {
            bad[output] = nil
            return true
        }
        bad[output] = now
        return false
    }
}
