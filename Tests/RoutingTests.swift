// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation

private func device(_ uid: String, transport: UInt32) -> AudioDeviceInfo {
    AudioDeviceInfo(id: 1, uid: uid, name: uid, transport: transport, outputChannels: 2, inputChannels: 0)
}

private func program(_ key: String, _ ids: AudioObjectID..., playing: Bool = true) -> AudioProgram {
    AudioProgram(id: key, name: key, bundlePath: nil,
                 processes: ids.map { AudioProcessInfo(objectID: $0, pid: pid_t($0), bundleID: key, isRunningOutput: playing) }, isApp: true)
}

private let safari = program("safari", 101, 102), music = program("music", 201), chrome = program("chrome", 301)
private let own: AudioObjectID = 9, alerts: AudioObjectID = 8

private func input(_ devices: [(String, SourceSelection)], _ change: (inout RoutingInput) -> Void = { _ in }) -> RoutingInput {
    var i = RoutingInput()
    i.devices = devices.map { .init(address: $0.0, name: $0.0, outputUID: $0.0 + ":output", source: $0.1) }
    i.programs = [safari, music, chrome]
    i.ownProcess = own
    i.alertProcesses = [alerts]
    i.systemOutputUID = "speakers"
    i.builtInUID = "speakers"
    change(&i)
    return i
}

private func plan(_ i: RoutingInput) -> [String: RouteSpec] {
    Dictionary(RoutingPlanner.plan(i).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
}

func routingTests() {
    check("a helper belongs to the app it lives in; a service outside an app is not an app") {
        equal(ProcessResolver.outermostApp(in: "/Applications/A.app/Contents/Frameworks/B.app/Contents/MacOS/B"), "/Applications/A.app")
        equal(ProcessResolver.outermostApp(in: "/Applications/A.app"), "/Applications/A.app")
        equal(ProcessResolver.outermostApp(in: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc/"), nil)
        equal(ProcessResolver.outermostApp(in: "/usr/libexec/x.apple/tool"), nil)
        equal(ProcessResolver.displayName(of: "/nowhere/com.apple.Thing.app"), "com.apple.Thing")
    }
    check("nothing connected, nothing to do: no routes") {
        equal(RoutingPlanner.plan(input([])).count, 0)
        equal(RoutingPlanner.plan(input([("a", .nothing)])).count, 0)
    }
    check("a program for each pair: each hears only its own") {
        let p = plan(input([("a", .apps(["safari"])), ("b", .apps(["music"]))]))
        equal(p.count, 2)
        equal(p["a"]?.taps.map(\.key), ["safari"])
        equal(p["a"]?.taps.first?.processes, [101, 102])
        equal(p["b"]?.taps.first?.processes, [201])
    }
    check("all Mac audio leaves out other devices' programs, alerts, exceptions and Tandem Sound itself") {
        let p = plan(input([("a", .allMac), ("b", .apps(["music"]))]) { $0.exceptions = ["chrome"] })
        let t = p["a"]?.taps.first
        equal(t?.isGlobal, true)
        equal(t.map { Set($0.processes) }, [own, alerts, 201, 301])
    }
    check("one program on two pairs plays on both") {
        let p = plan(input([("a", .apps(["safari"])), ("b", .apps(["safari"]))]))
        equal(p["a"]?.taps, p["b"]?.taps)
    }
    check("a program's own volume: its own tap, taken out of the rest") {
        let p = plan(input([("a", .allMac)]) { $0.programVolumes = ["music": 0.5] })
        equal(p["a"]?.taps.count, 2)
        equal(p["a"]?.taps.last?.gain, 0.5)
        expect(p["a"]?.taps.first?.processes.contains(201) == true)
        let alone = plan(input([]) { $0.programVolumes = ["music": 0.5] })
        equal(alone["system"]?.outputUID, "speakers")
        equal(alone["system"]?.taps.map(\.key), ["music"])
    }
    check("a program that is not running or is an exception gets no tap") {
        equal(plan(input([("a", .apps(["spotify"]))])).count, 0)
        equal(plan(input([("a", .apps(["safari"]))]) { $0.exceptions = ["safari"] }).count, 0)
    }
    check("test tone: a route without taps") {
        equal(plan(input([("a", .nothing)]) { $0.keepAliveDevices = ["a"] })["a"]?.taps.count, 0)
    }
    check("silence: everything unrouted is muted") {
        let p = plan(input([("a", .apps(["safari"]))]) { $0.unrouted = .silence })
        equal(p["silence"]?.discard, true)
        equal(p["silence"]?.taps.first?.isGlobal, true)
        equal(plan(input([("a", .allMac)]) { $0.unrouted = .silence })["silence"]?.id, nil, "not needed when a device plays everything")
    }
    check("Mac Equalizer: off, on speakers, on a wired output, next to cards") {
        equal(plan(input([]))["system"]?.id, nil)
        for out in ["speakers", "BuiltInHeadphoneOutputDevice", "usb-dac", "hdmi"] {
            let p = plan(input([("a", .apps(["safari"]))]) { $0.systemOutputUID = out; $0.macEQOutputUID = out })
            equal(p["system"]?.outputUID, out)
            equal(p["system"]?.taps.first?.deviceUID, out)
            equal(p["system"]?.taps.first.map { Set($0.processes) }, [own, alerts, 101, 102], "a card's program stays out")
        }
        let all = plan(input([("a", .allMac)]) { $0.macEQOutputUID = "speakers" })
        equal(all["system"]?.id, nil, "not needed when a card plays everything")
    }
    check("Mac Equalizer on an output that has a card: inside the card's route") {
        let p = plan(input([("a", .apps(["safari"]))]) { $0.unrouted = .dontTouch; $0.systemOutputUID = "a:output"; $0.macEQOutputUID = "a:output" })
        equal(p.count, 1)
        equal(p["a"]?.taps.map(\.key), [TapSpec.deviceKey, "safari"])
    }
    check("same taps: updated in place; another program: rebuilt") {
        let a = plan(input([("a", .apps(["safari"]))]))["a"], b = plan(input([("a", .apps(["safari"]))]) { $0.programs = [program("safari", 103)] })["a"]
        equal(a?.structureKey, b?.structureKey)
        expect(a != b)
        expect(a?.structureKey != plan(input([("a", .apps(["music"]))]))["a"]?.structureKey)
    }

    check("Auto buffer: the remembered size, else the smallest one from 32 frames up; fixed modes stay fixed") {
        let e = RoutingEngine()
        e.bufferMode = .auto
        equal(e.initialBufferFrames("no such device"), 32)
        e.autoBufferFrames = ["x": 128]
        equal(e.initialBufferFrames("x"), 128)
        e.bufferMode = .balanced
        equal(e.initialBufferFrames("x"), 512)
    }
    check("the system output is moved only from Bluetooth and from devices with a card") {
        let bt = device("aa-bb:output", transport: kAudioDeviceTransportTypeBluetooth)
        expect(OutputKeeper.mustLeave(bt, cards: []))
        expect(OutputKeeper.mustLeave(device("x", transport: kAudioDeviceTransportTypeBluetoothLE), cards: []))
        for t in [kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort,
                  kAudioDeviceTransportTypeAirPlay, kAudioDeviceTransportTypeAggregate] {
            expect(!OutputKeeper.mustLeave(device("wired", transport: t), cards: ["aa-bb:output"]), CA.fourCC(OSStatus(bitPattern: t)))
        }
        expect(OutputKeeper.mustLeave(device("card", transport: kAudioDeviceTransportTypeUSB), cards: ["card"]))
        expect(!OutputKeeper.mustLeave(nil, cards: []))
    }

    let usb = device("usb", transport: kAudioDeviceTransportTypeUSB), speakers = device("spk", transport: kAudioDeviceTransportTypeBuiltIn), screen = device("hdmi", transport: kAudioDeviceTransportTypeHDMI)
    let pods = device("bt", transport: kAudioDeviceTransportTypeBluetooth)
    func scene(_ outputs: [AudioDeviceInfo], isSilent: Bool = false) -> OutputKeeper.Scene {
        .init(outputs: outputs, cards: ["bt"], speakers: speakers, isSilent: isSilent, hasVolume: { $0.uid != screen.uid })
    }
    check("away from Bluetooth: back to the wired output that was in use, else to the speakers") {
        for (start, outputs, target) in [(usb, [pods, usb, speakers], "usb"), (usb, [pods, speakers], "spk"), (nil, [pods, usb, speakers], "spk"), (pods, [pods, speakers], "spk"), (screen, [pods, screen, speakers], "hdmi")] as [(AudioDeviceInfo?, [AudioDeviceInfo], String)] {
            var keeper = OutputKeeper()
            keeper.begin(start)
            equal(keeper.move(pods, scene(outputs))?.uid, target)
        }
        var keeper = OutputKeeper()
        keeper.begin(speakers); equal(keeper.move(usb, scene([usb, speakers])), nil, "a choice of the user"); equal(keeper.move(pods, scene([pods, usb, speakers]))?.uid, "usb")
    }
    check("a display has no volume for the keys: while nothing is heard from the Mac itself, the speakers stand in for it") {
        let all = [pods, screen, speakers]
        var keeper = OutputKeeper()
        keeper.begin(screen)
        equal(keeper.move(screen, scene(all)), nil, "one app only, the rest plays on the display"); equal(keeper.move(screen, scene(all, isSilent: true))?.uid, "spk")
        equal(keeper.move(speakers, scene(all, isSilent: true)), nil); equal(keeper.move(pods, scene(all, isSilent: true))?.uid, "spk", "somebody else comes")
        equal(keeper.move(speakers, scene(all))?.uid, "hdmi", "the headphones are gone"); equal(keeper.move(screen, scene(all)), nil)
        // Whoever chooses the display again, means it.
        equal(keeper.move(screen, scene(all, isSilent: true))?.uid, "spk"); equal(keeper.move(screen, scene(all, isSilent: true)), nil); equal(keeper.move(screen, scene(all, isSilent: true)), nil)
        equal(keeper.move(screen, scene(all)), nil); equal(keeper.move(screen, scene(all, isSilent: true))?.uid, "spk", "until the next time")
        // It is unplugged meanwhile.
        equal(keeper.move(speakers, scene([pods, speakers])), nil); equal(keeper.move(speakers, scene(all)), nil); equal(keeper.chosen, "spk")
        // Another one is chosen meanwhile.
        equal(keeper.move(screen, scene(all, isSilent: true))?.uid, "spk"); equal(keeper.move(usb, scene(all + [usb], isSilent: true)), nil); equal(keeper.move(usb, scene(all + [usb])), nil)
    }
    check("built-in speakers are the speakers, not the headphone jack") {
        func cc(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
        typealias B = BuiltInOutput
        equal(B.identify(uid: "BuiltInSpeakerDevice", terminals: [0x0301], sources: [cc("ispk")]), .speakers, "Apple silicon")
        equal(B.identify(uid: "BuiltInHeadphoneOutputDevice", terminals: [0x0302], sources: [cc("hdpn")]), .headphoneJack, "Apple silicon jack")
        equal(B.identify(uid: "AppleHDAEngineOutput:1B,0,1,1:0", terminals: [cc("spkr")], sources: [cc("ispk"), cc("hdpn")]), .speakers, "one device for both")
        equal(B.identify(uid: "BuiltInHeadphoneOutputDevice", terminals: [], sources: []), .headphoneJack)
        equal(B.identify(uid: "BuiltInSpeakerDevice", terminals: [0], sources: []), .speakers)
        equal(B.identify(uid: "AppleHDAEngineOutput:1F", terminals: [cc("line")], sources: [cc("line")]), .unknown)
        equal(B.speakers(among: [("jack", .headphoneJack), ("spk", .speakers)]), "spk", "the jack is listed first")
        equal(B.speakers(among: [("jack", .headphoneJack), ("line", .unknown)]), "line")
        equal(B.speakers(among: [("jack", .headphoneJack)]), nil, "a jack is never taken for speakers")
        let here = AudioDeviceMonitor()
        if let s = here.builtInSpeakers { equal(BuiltInOutput.identify(s), .speakers, "this Mac") }
    }
    check("only the equalizer of the Mac may rest while nothing plays") {
        let mac = plan(input([]) { $0.macEQOutputUID = "speakers" })["system"]
        equal(mac?.mayRest, true)
        let volume = plan(input([]) { $0.macEQOutputUID = "speakers"; $0.programVolumes = ["music": 0.5] })["system"]
        expect(volume?.mayRest != true, "an app with a volume of its own would come out as loud as before")
        for route in plan(input([("a", .allMac), ("b", .allMac)]) { $0.macEQOutputUID = "speakers" }).values where route.id != "system" { expect(!route.mayRest, route.id) }
    }
    check("dropouts: one happens to everybody, two within half a minute mean a larger buffer") {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func at(_ second: Double) -> Date { start.addingTimeInterval(second) }
        var judge = BufferJudge()
        for second in 0...5 { judge.tick(at(Double(second))) }
        expect(!judge.isTooSmall("a", at(5))); expect(!judge.isTooSmall("b", at(5.5)), "everybody for themselves")
        expect(judge.isTooSmall("a", at(20))); expect(!judge.isTooSmall("a", at(21)), "with the new size it begins anew")
        expect(!judge.isTooSmall("b", at(60)), "a long time ago")
    }
    check("the time the Mac has slept is no dropout") {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func at(_ second: Double) -> Date { start.addingTimeInterval(second) }
        var judge = BufferJudge()
        judge.tick(at(0)); judge.tick(at(1))
        // Half a night later the clock of the app goes on.
        judge.tick(at(14_000))
        for second in 14_000...14_009 { expect(!judge.isTooSmall("a", at(Double(second)))); judge.tick(at(Double(second))) }
        judge.tick(at(14_011))
        expect(!judge.isTooSmall("a", at(14_011)), "the first one after it"); expect(judge.isTooSmall("a", at(14_013)))
        judge.ignore(until: at(14_100)); judge.tick(at(14_014))
        expect(!judge.isTooSmall("a", at(14_050))); expect(!judge.isTooSmall("a", at(14_051)), "falling asleep and waking up are announced")
        judge.tick(at(20)); expect(!judge.isTooSmall("a", at(21)), "the clock was put back")
    }
}
