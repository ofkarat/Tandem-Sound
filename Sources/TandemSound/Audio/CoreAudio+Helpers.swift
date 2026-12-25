// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation

/// Small, typed helpers around the Core Audio HAL property API.
enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func has(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var a = address
        return AudioObjectHasProperty(object, &a)
    }

    static func isSettable(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var a = address
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(object, &a) else { return false }
        return AudioObjectIsPropertySettable(object, &a, &settable) == noErr && settable.boolValue
    }

    static func uint32(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> UInt32? {
        var a = address
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    static func int32(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Int32? {
        var a = address
        var value: Int32 = 0
        var size = UInt32(MemoryLayout<Int32>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    static func float32(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Float32? {
        var a = address
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    static func float64(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Float64? {
        var a = address
        var value: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    static func string(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> String? {
        var a = address
        var value: Unmanaged<CFString>? = nil
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr, let v = value else { return nil }
        return v.takeRetainedValue() as String
    }

    static func objectIDs(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var a = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func streamFormat(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> AudioStreamBasicDescription? {
        var a = address
        var value = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    @discardableResult
    static func setUInt32(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: UInt32) -> OSStatus {
        var a = address
        var v = value
        return AudioObjectSetPropertyData(object, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }

    @discardableResult
    static func setFloat32(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: Float32) -> OSStatus {
        var a = address
        var v = value
        return AudioObjectSetPropertyData(object, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
    }

    /// Sets a property whose value is an Objective-C object pointer (e.g. kAudioTapPropertyDescription).
    @discardableResult
    static func setObject(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: AnyObject) -> OSStatus {
        var a = address
        var raw = Unmanaged.passUnretained(value).toOpaque()
        return withExtendedLifetime(value) {
            AudioObjectSetPropertyData(object, &a, 0, nil, UInt32(MemoryLayout<UnsafeMutableRawPointer>.size), &raw)
        }
    }

    // MARK: - Common queries

    static var allDeviceIDs: [AudioObjectID] {
        objectIDs(system, address(kAudioHardwarePropertyDevices))
    }

    static func bufferFrameRange(_ device: AudioObjectID) -> ClosedRange<UInt32>? {
        var a = address(kAudioDevicePropertyBufferFrameSizeRange)
        var r = AudioValueRange()
        var size = UInt32(MemoryLayout<AudioValueRange>.size)
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &r) == noErr, r.mMaximum >= r.mMinimum, r.mMinimum >= 1 else { return nil }
        return UInt32(r.mMinimum)...UInt32(r.mMaximum)
    }

    static func deviceID(forUID uid: String) -> AudioObjectID? {
        for id in allDeviceIDs where string(id, address(kAudioDevicePropertyDeviceUID)) == uid { return id }
        return nil
    }

    static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        guard let id = uint32(system, address(selector)), id != kAudioObjectUnknown else { return nil }
        return id
    }

    @discardableResult
    static func setDefaultDevice(_ selector: AudioObjectPropertySelector, _ device: AudioObjectID) -> OSStatus {
        setUInt32(system, address(selector), device)
    }

    /// Another process than this one plays on the device.
    static func isPlayed(_ device: AudioObjectID) -> Bool {
        let own = getpid()
        return objectIDs(system, address(kAudioHardwarePropertyProcessObjectList)).contains { process in
            uint32(process, address(kAudioProcessPropertyIsRunningOutput)) == 1 && objectIDs(process, address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput)).contains(device)
                && int32(process, address(kAudioProcessPropertyPID)) != own
        }
    }

    static func channelCount(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        var a = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func fourCC(_ status: OSStatus) -> String {
        let n = UInt32(bitPattern: status)
        let chars = [24, 16, 8, 0].map { Character(UnicodeScalar(UInt8((n >> $0) & 0xFF))) }
        if chars.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " " || $0 == "!" || $0 == "?") }) {
            return "'\(String(chars))' (\(status))"
        }
        return "\(status)"
    }
}

/// Keeps Core Audio property listener blocks so they can be removed again.
final class CAListenerBag {
    private struct Entry {
        let object: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }
    private var entries: [Entry] = []

    /// False: the object does not tell about this.
    @discardableResult
    func add(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ handler: @escaping () -> Void) -> Bool {
        var a = address
        let block: AudioObjectPropertyListenerBlock = { _, _ in handler() }
        guard AudioObjectAddPropertyListenerBlock(object, &a, DispatchQueue.main, block) == noErr else { return false }
        entries.append(Entry(object: object, address: address, block: block))
        return true
    }

    func removeAll() {
        for var e in entries {
            AudioObjectRemovePropertyListenerBlock(e.object, &e.address, DispatchQueue.main, e.block)
        }
        entries.removeAll()
    }

    func remove(object: AudioObjectID) {
        for var e in entries where e.object == object {
            AudioObjectRemovePropertyListenerBlock(e.object, &e.address, DispatchQueue.main, e.block)
        }
        entries.removeAll { $0.object == object }
    }

    deinit { removeAll() }
}
