// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation
import TandemDSP

/// One process tap inside a route.
struct TapSpec: Equatable {
    static let globalKey = "*global*"
    static let deviceKey = "*device*"
    let key: String                  // program key, globalKey or deviceKey
    let isGlobal: Bool
    var processes: [AudioObjectID]   // included processes (program) or excluded processes (global, device)
    var gain: Float
    /// Device tap: everything that plays on this output device (its first stream, in the device's own
    /// format, so nothing is resampled) except `processes`. Used by the Mac Equalizer.
    var deviceUID: String? = nil
}

/// The desired state of a route: one output device fed by a set of taps.
struct RouteSpec: Equatable {
    let id: String                   // Bluetooth address, "system" or "silence"
    let outputUID: String
    let name: String
    var taps: [TapSpec]
    var discard = false
    var structureKey: String { outputUID + "|" + taps.map(\.key).joined(separator: ",") + (discard ? "|d" : "") }
    /// Only the equalizer of the Mac: when it stands still, the sound goes to the same speakers untouched. Any other route has to
    /// run all the time: without it the sound would come out where nobody expects it, or its beginning would be lost.
    var mayRest: Bool { id == "system" && !taps.isEmpty && taps.allSatisfy { $0.key == TapSpec.deviceKey } }
}

/// DSP parameters of a route.
struct EngineParams: Equatable {
    var gain: Float = 1
    var enabled = true
    var eqGains = [Float](repeating: 0, count: EQ.bands.count)
    var night = false
    var balance: Float = 0
    var mono = false
    var swap = false
    var delayMs: Float = 0
    var testTone: Int32 = 0
}

enum RouteError: LocalizedError {
    case tap(OSStatus, String)
    case aggregate(OSStatus)
    case ioProc(OSStatus)
    case start(OSStatus)
    case noOutput

    var errorDescription: String? {
        switch self {
        case .tap(let s, let k): return "AudioHardwareCreateProcessTap(\(k)) = \(CA.fourCC(s))"
        case .aggregate(let s): return "AudioHardwareCreateAggregateDevice = \(CA.fourCC(s))"
        case .ioProc(let s): return "AudioDeviceCreateIOProcID = \(CA.fourCC(s))"
        case .start(let s): return "AudioDeviceStart = \(CA.fourCC(s))"
        case .noOutput: return "output device not found"
        }
    }
}

/// A running route: private aggregate device (output device + taps) with the DSP IOProc.
/// Starting and stopping talk to coreaudiod and to the device and can take seconds with Bluetooth, so neither
/// happens on the main thread: `init` runs on a queue of the routing engine, `activate` hands the route over to
/// the main thread, and the teardown runs on `Route.teardownQueue`. Everything else is main thread only.
final class Route {
    private(set) var spec: RouteSpec
    private(set) var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private(set) var aggregateUID = ""
    private(set) var tapIDs: [AudioObjectID] = []
    private var tapDescriptions: [CATapDescription] = []
    private var procID: AudioDeviceIOProcID?
    let engine: OpaquePointer
    private(set) var sampleRate: Double = 48000
    private(set) var bufferFrames: UInt32 = 512
    /// Buffer sizes the aggregate accepts.
    private(set) var bufferRange: ClosedRange<UInt32> = 15...4096
    private(set) var startedAt = Date()
    /// Last time the IO timeline was disturbed on purpose (start, buffer or sample-rate change):
    /// dropouts right after it are not counted against the buffer size.
    private(set) var reconfiguredAt = Date()
    private(set) var overloads = 0
    private(set) var isRunning = false
    /// Nothing plays, and the IO stands still.
    private(set) var isResting = false
    private let listeners = CAListenerBag()
    private(set) var params = EngineParams()
    let outputDeviceID: AudioObjectID

    var id: String { spec.id }

    init(spec: RouteSpec, params: EngineParams, bufferFrames: UInt32, driftQuality: UInt32) throws {
        self.spec = spec
        guard let out = CA.deviceID(forUID: spec.outputUID) else { throw RouteError.noOutput }
        outputDeviceID = out
        engine = ts_engine_create()
        do {
            try build(bufferFrames: bufferFrames, driftQuality: driftQuality)
            setParams(params, force: true)
            try start()
        } catch {
            takeTeardownJob().run()
            throw error
        }
    }

    /// Main thread, once, when the route is running: from here on the main thread owns it.
    func activate() {
        guard !freed else { return }
        let agg = aggregateID
        listeners.add(agg, CA.address(kAudioDevicePropertyNominalSampleRate)) { [weak self] in
            self?.readFormat()
            self?.reconfiguredAt = Date()
        }
        listeners.add(agg, CA.address(kAudioDevicePropertyBufferFrameSize)) { [weak self] in
            self?.readFormat()
            self?.reconfiguredAt = Date()
        }
        listeners.add(agg, CA.address(kAudioDeviceProcessorOverload)) { [weak self] in
            self?.overloads += 1
        }
        readFormat()   // changes between the start and now
    }

    private func readFormat() {
        guard aggregateID != kAudioObjectUnknown else { return }
        bufferFrames = CA.uint32(aggregateID, CA.address(kAudioDevicePropertyBufferFrameSize)) ?? bufferFrames
        let sr = CA.float64(aggregateID, CA.address(kAudioDevicePropertyNominalSampleRate)) ?? sampleRate
        if sr != sampleRate {
            sampleRate = sr
            ts_engine_set_sample_rate(engine, sr)
        }
    }

    // MARK: - Build

    private static func makeDescription(_ t: TapSpec, routeName: String) -> CATapDescription {
        let d: CATapDescription
        if let uid = t.deviceUID {
            d = CATapDescription(excludingProcesses: t.processes, deviceUID: uid, stream: 0)
            d.isMixdown = true
            d.isMono = false
        } else if t.isGlobal {
            d = CATapDescription(stereoGlobalTapButExcludeProcesses: t.processes)
        } else {
            d = CATapDescription(stereoMixdownOfProcesses: t.processes)
        }
        d.uuid = UUID()
        d.name = "Tandem Sound – \(routeName) – \(t.deviceUID != nil ? "device" : t.isGlobal ? "all" : t.key)"
        d.isPrivate = true
        d.muteBehavior = .mutedWhenTapped
        return d
    }

    private func build(bufferFrames: UInt32, driftQuality: UInt32) throws {
        var tapList: [[String: Any]] = []
        for t in spec.taps {
            let desc = Route.makeDescription(t, routeName: spec.name)
            var tapID = AudioObjectID(kAudioObjectUnknown)
            let st = AudioHardwareCreateProcessTap(desc, &tapID)
            guard st == noErr, tapID != kAudioObjectUnknown else { throw RouteError.tap(st, t.key) }
            tapIDs.append(tapID)
            tapDescriptions.append(desc)
            tapList.append([
                kAudioSubTapUIDKey: desc.uuid.uuidString,
                // a device tap runs on the output's own clock: no drift, so no compensation (no resampling)
                kAudioSubTapDriftCompensationKey: t.deviceUID != spec.outputUID,
                kAudioSubTapDriftCompensationQualityKey: Int(driftQuality),
            ])
        }
        aggregateUID = "com.ofkarat.tandemsound.route.\(UUID().uuidString)"
        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Tandem Sound – \(spec.name)",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey: spec.outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceSubDeviceListKey: [[
                kAudioSubDeviceUIDKey: spec.outputUID,
                kAudioSubDeviceDriftCompensationKey: false,
            ]],
            kAudioAggregateDeviceTapListKey: tapList,
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        let st = AudioHardwareCreateAggregateDevice(composition as CFDictionary, &agg)
        guard st == noErr, agg != kAudioObjectUnknown else { throw RouteError.aggregate(st) }
        aggregateID = agg
        journal(.route, J("Aggregate device created: %@ (taps: %d)", spec.name, tapIDs.count))

        if let r = CA.bufferFrameRange(agg) { bufferRange = r }
        CA.setUInt32(agg, CA.address(kAudioDevicePropertyBufferFrameSize), min(max(bufferFrames, bufferRange.lowerBound), bufferRange.upperBound))
        self.bufferFrames = CA.uint32(agg, CA.address(kAudioDevicePropertyBufferFrameSize)) ?? bufferFrames
        if self.bufferFrames != bufferFrames {
            // the driver has the last word: Apple's Bluetooth driver answers 256 to anything smaller (A2DP)
            journal(.route, J("Buffer: asked for %d frames, the driver of %@ gave %d", Int(bufferFrames), spec.name, Int(self.bufferFrames)))
        }
        sampleRate = CA.float64(agg, CA.address(kAudioDevicePropertyNominalSampleRate)) ?? 48000
        ts_engine_set_sample_rate(engine, sampleRate)
        ts_engine_set_input_count(engine, Int32(spec.taps.count))
        for (i, t) in spec.taps.enumerated() { ts_engine_set_input_gain(engine, Int32(i), t.gain) }
        ts_engine_set_discard(engine, spec.discard)

        for (i, t) in tapIDs.enumerated() {
            if let f = CA.streamFormat(t, CA.address(kAudioTapPropertyFormat)) {
                journal(.route, J("Tap %d format: %.0f Hz, %d ch, %d bit", i + 1, f.mSampleRate, Int(f.mChannelsPerFrame), Int(f.mBitsPerChannel)))
            }
        }
        // the IOProc joins the device's IO workgroup on its first cycle
        ts_engine_attach_workgroup(engine, agg)
        var pid: AudioDeviceIOProcID?
        let ps = ts_engine_install(agg, engine, &pid)
        guard ps == noErr, let pid else { throw RouteError.ioProc(ps) }
        procID = pid
        // only the taps are read: the output device's own inputs (a headset microphone) stay closed
        let closed = ts_disable_device_inputs(agg, pid, Int32(tapIDs.count))
        if closed > 0 { journal(.route, J("Device microphone streams left closed: %d (%@)", Int(closed), spec.name)) }
    }

    private func start() throws {
        guard let procID else { return }
        let st = AudioDeviceStart(aggregateID, procID)
        guard st == noErr else { throw RouteError.start(st) }
        isRunning = true
        startedAt = Date()
        reconfiguredAt = startedAt
    }

    /// Changes the IO buffer of the running route (no rebuild). Returns the size the device took.
    @discardableResult
    func setBufferFrames(_ frames: UInt32) -> UInt32 {
        let f = min(max(frames, bufferRange.lowerBound), bufferRange.upperBound)
        CA.setUInt32(aggregateID, CA.address(kAudioDevicePropertyBufferFrameSize), f)
        bufferFrames = CA.uint32(aggregateID, CA.address(kAudioDevicePropertyBufferFrameSize)) ?? f
        reconfiguredAt = Date()
        return bufferFrames
    }

    /// The driver did not take a larger buffer: do not ask again.
    func bufferIsAtMaximum() { bufferRange = min(bufferRange.lowerBound, bufferFrames)...bufferFrames }

    // MARK: - Rest

    /// Nothing plays: the IO stops and the Mac spends nothing on silence. The taps stay; whatever begins to play is heard as it is
    /// until the IO runs again, some hundredths of a second later.
    func rest() {
        guard isRunning, !isResting, let procID else { return }
        isResting = true
        let aggregate = aggregateID, engine = engine
        Route.teardownQueue.async {
            Route.leaveWorkgroup(engine)
            AudioDeviceStop(aggregate, procID)
        }
    }

    /// "failed": the device did not start, so the route has to be built anew.
    func wake(failed: @escaping (OSStatus) -> Void) {
        guard isResting, let procID else { return }
        isResting = false
        reconfiguredAt = Date()
        let aggregate = aggregateID, engine = engine
        Route.teardownQueue.async { [weak self] in
            ts_engine_workgroup_again(engine)
            let status = AudioDeviceStart(aggregate, procID)
            guard status != noErr else { return }
            DispatchQueue.main.async { if self?.isRunning == true { failed(status) } }
        }
    }

    // MARK: - Live updates

    /// Same output and same taps (by key): processes and gains can change without rebuilding.
    func canUpdateInPlace(_ new: RouteSpec) -> Bool { new.structureKey == spec.structureKey }

    /// Updates tap membership and per-program gains in place. Returns false if a tap could not be updated.
    @discardableResult
    func update(_ new: RouteSpec) -> Bool {
        var ok = true
        for (i, t) in new.taps.enumerated() where i < tapIDs.count {
            if t.processes != spec.taps[i].processes {
                let desc = tapDescriptions[i]
                desc.processes = t.processes
                let st = CA.setObject(tapIDs[i], CA.address(kAudioTapPropertyDescription), desc)
                if st != noErr {
                    journal(.error, J("Tap update failed: %@", CA.fourCC(st)))
                    ok = false
                }
            }
            ts_engine_set_input_gain(engine, Int32(i), t.gain)
        }
        if ok { spec = new }
        return ok
    }

    func setParams(_ p: EngineParams, force: Bool = false) {
        let old = params
        params = p
        if force || p.gain != old.gain { ts_engine_set_gain(engine, p.gain) }
        if force || p.enabled != old.enabled { ts_engine_set_enabled(engine, p.enabled) }
        if force || p.eqGains != old.eqGains { ts_engine_set_eq(engine, p.eqGains) }
        if force || p.night != old.night { ts_engine_set_night(engine, p.night, -28, 3, 6) }
        if force || p.balance != old.balance { ts_engine_set_balance(engine, p.balance) }
        if force || p.mono != old.mono { ts_engine_set_mono(engine, p.mono) }
        if force || p.swap != old.swap { ts_engine_set_swap(engine, p.swap) }
        if force || p.delayMs != old.delayMs { ts_engine_set_delay_ms(engine, p.delayMs) }
        if force || p.testTone != old.testTone { ts_engine_set_test_tone(engine, p.testTone) }
    }

    // MARK: - Teardown

    /// Fades out in a quarter of a second, then tears everything down.
    func fadeOutAndStop(completion: @escaping () -> Void) {
        guard isRunning else { teardownAndFree(); completion(); return }
        ts_engine_set_enabled(engine, false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [self] in
            teardownAndFree()
            completion()
        }
    }

    /// Immediate teardown (device gone, app quitting).
    func stopNow() { teardownAndFree() }

    static let teardownQueue = DispatchQueue(label: "com.ofkarat.tandemsound.route-teardown", qos: .userInitiated)

    private var freed = false
    private func teardownAndFree() {
        guard !freed else { return }
        let job = takeTeardownJob()
        Route.teardownQueue.async { job.run() }
    }

    /// Takes everything there is to destroy out of the route.
    private func takeTeardownJob() -> TeardownJob {
        freed = true
        listeners.removeAll()
        let job = TeardownJob(name: spec.name, aggregate: aggregateID, proc: procID, running: isRunning && !isResting, taps: tapIDs, engine: engine)
        procID = nil
        isRunning = false
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapIDs.removeAll()
        tapDescriptions.removeAll()
        return job
    }

    private struct TeardownJob {
        let name: String
        let aggregate: AudioObjectID
        let proc: AudioDeviceIOProcID?
        let running: Bool
        let taps: [AudioObjectID]
        let engine: OpaquePointer

        func run() {
            if aggregate != kAudioObjectUnknown {
                if let proc {
                    if running {
                        Route.leaveWorkgroup(engine)
                        AudioDeviceStop(aggregate, proc)
                    }
                    AudioDeviceDestroyIOProcID(aggregate, proc)
                }
                AudioHardwareDestroyAggregateDevice(aggregate)
                journal(.route, J("Aggregate device removed: %@", name))
            }
            for t in taps { AudioHardwareDestroyProcessTap(t) }
            if !taps.isEmpty { journal(.route, J("Taps removed: %d (%@)", taps.count, name)) }
            // The IOProc is destroyed synchronously above; free the engine a little later anyway.
            let e = engine
            Route.teardownQueue.asyncAfter(deadline: .now() + 1.0) { ts_engine_destroy(e) }
        }
    }

    /// A workgroup the IOProc joined itself must be left on the IO thread before the device stops.
    private static func leaveWorkgroup(_ engine: OpaquePointer) {
        guard ts_engine_workgroup_state(engine) == Int32(TSWorkgroupJoined.rawValue) else { return }
        ts_engine_workgroup_leave(engine)
        let deadline = Date().addingTimeInterval(0.1)
        while ts_engine_workgroup_state(engine) == Int32(TSWorkgroupJoined.rawValue), Date() < deadline { usleep(2000) }
    }

    // MARK: - Statistics

    /// From a program's sound to the ear, in milliseconds: the route's own path (measured from the IO time stamps: tap input → output,
    /// both buffers and the safety offsets included) and the output device's latency (for Bluetooth, the wireless link).
    var latency: Double {
        let scope = kAudioObjectPropertyScopeOutput
        let device = CA.uint32(outputDeviceID, CA.address(kAudioDevicePropertyLatency, scope)) ?? 0
        let safety = CA.uint32(outputDeviceID, CA.address(kAudioDevicePropertySafetyOffset, scope)) ?? 0
        let stream = CA.objectIDs(outputDeviceID, CA.address(kAudioDevicePropertyStreams, scope)).first.flatMap { CA.uint32($0, CA.address(kAudioStreamPropertyLatency)) } ?? 0
        let span = ts_engine_io_span_frames(engine)
        // until the first cycle has run: two buffers and the safety offset
        let route = span > 0 && span < 1_000_000 ? span : Double(2 * bufferFrames + safety)
        return (route + Double(device + stream)) / max(sampleRate, 1) * 1000
    }

    var dropouts: UInt64 { ts_engine_dropouts(engine) }
}
