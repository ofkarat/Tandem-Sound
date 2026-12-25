// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation
import IOBluetooth
import IOKit.ps

/// Undocumented IOBluetooth properties and methods.
/// Every call checks respondsToSelector first, so a macOS update that removes one of them
/// only switches the matching feature off; it never crashes the app.
enum BTPrivate {
    static func isAudioSink(_ d: IOBluetoothDevice) -> Bool {
        (d.value(forKeySafe: "isA2DPSink") as? Bool) == true || (d.value(forKeySafe: "isAudioSink") as? Bool) == true
    }

    static func isApple(_ d: IOBluetoothDevice) -> Bool? { d.value(forKeySafe: "isAppleDevice") as? Bool }

    static func productID(_ d: IOBluetoothDevice) -> Int? {
        guard let v = d.value(forKeySafe: "productID") as? Int, v > 0 else { return nil }
        return v
    }

    /// Battery levels bluetoothd keeps for the device (0 = not reported).
    static func battery(_ d: IOBluetoothDevice) -> BatteryInfo? {
        func pct(_ key: String) -> Int? {
            guard let v = d.value(forKeySafe: key) as? Int, v > 0, v <= 100 else { return nil }
            return v
        }
        var b = BatteryInfo(single: pct("batteryPercentSingle"), left: pct("batteryPercentLeft"),
                            right: pct("batteryPercentRight"), caseLevel: pct("batteryPercentCase"))
        if b.single == nil && b.left == nil && b.right == nil {
            b.single = pct("batteryPercentCombined") ?? pct("headsetBattery")
        }
        return b.isEmpty ? nil : b
    }

    struct AccessoryBattery {
        let name: String
        let productID: Int?
        /// "Left", "Right", "Case"; nil for a device with one battery.
        let part: String?
        let group: String?
        let level: Int
        let charging: Bool
    }

    private typealias PowerSourcesByTypeFn = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    private static let powerSourcesByType: PowerSourcesByTypeFn? = {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let s = dlsym(h, "IOPSCopyPowerSourcesByType") else { return nil }
        return unsafeBitCast(s, to: PowerSourcesByTypeFn.self)
    }()

    /// Accessory batteries from IOKit power sources (what `pmset -g accps` lists): only
    /// IOPSCopyPowerSourcesByType reaches them; IOPSCopyPowerSourcesInfo has the Mac's own battery only.
    static func accessoryBatteries() -> [AccessoryBattery] {
        guard let fn = powerSourcesByType, let info = fn(4)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        var out: [AccessoryBattery] = []
        func add(_ d: [String: Any]) {
            guard (d["Type"] as? String) == "Accessory Source", let name = d["Name"] as? String else { return }
            let part = d["Part Identifier"] as? String
            if part == "Combined", let parts = d["Combined Parts"] as? [[String: Any]], !parts.isEmpty {
                parts.forEach(add)
                return
            }
            guard (d["Is Present"] as? Bool) != false, let cur = d["Current Capacity"] as? Int,
                  let max = d["Max Capacity"] as? Int, max > 0 else { return }
            out.append(AccessoryBattery(name: name, productID: d["Product ID"] as? Int, part: part == "Combined" ? nil : part, group: d["Group Identifier"] as? String,
                                        level: Int((Double(cur) * 100 / Double(max)).rounded()), charging: (d["Is Charging"] as? Bool) ?? false))
        }
        for ps in list {
            if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] { add(d) }
        }
        return out
    }
}

/// Renaming a paired device for the whole system. macOS reserves this for its own Bluetooth settings
/// (bluetoothd only accepts it from clients with Apple's Bluetooth entitlements), so every attempt here may
/// quietly do nothing: the caller checks the result out of process (system_profiler) and falls back to the
/// name in Tandem Sound. Every method is looked up at run time first; a missing one is skipped.
enum SystemRename {
    /// Runs the attempts; `completion` (main queue) gets a short description of what was tried.
    static func attempt(address: String, name: String, completion: @escaping ([String]) -> Void) {
        var tried: [String] = []
        if let d = IOBluetoothDevice(addressString: address) {
            for selName in ["rename:", "setDisplayName:"] {
                let sel = NSSelectorFromString(selName)
                guard d.responds(to: sel) else { continue }
                _ = d.perform(sel, with: name)
                tried.append("IOBluetoothDevice -\(selName)")
            }
        }
        MobileBluetooth.setUserName(address: address, name: name) { result in
            tried.append("BTDeviceSetUserName: " + result)
            completion(tried)
        }
    }
}

/// MobileBluetooth.framework (the C API behind the system's own Bluetooth settings).
private enum MobileBluetooth {
    private typealias SessionEventFn = @convention(c) (UnsafeMutableRawPointer?, Int32, Int32, UnsafeMutableRawPointer?) -> Void
    private typealias AttachFn = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer) -> Int32
    private typealias AddressFromStringFn = @convention(c) (UnsafePointer<CChar>, UnsafeMutablePointer<UInt8>) -> Int32
    private typealias DeviceFromAddressFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
    private typealias SetUserNameFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>) -> Int32

    private struct Symbols {
        let attach: AttachFn
        let addressFromString: AddressFromStringFn
        let deviceFromAddress: DeviceFromAddressFn
        let setUserName: SetUserNameFn
    }

    private static let symbols: Symbols? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/MobileBluetooth.framework/MobileBluetooth", RTLD_NOW),
              let a = dlsym(h, "BTSessionAttachWithQueue"), let s = dlsym(h, "BTDeviceAddressFromString"),
              let d = dlsym(h, "BTDeviceFromAddress"), let n = dlsym(h, "BTDeviceSetUserName") else { return nil }
        return Symbols(attach: unsafeBitCast(a, to: AttachFn.self), addressFromString: unsafeBitCast(s, to: AddressFromStringFn.self),
                       deviceFromAddress: unsafeBitCast(d, to: DeviceFromAddressFn.self), setUserName: unsafeBitCast(n, to: SetUserNameFn.self))
    }()

    /// The callback table handed to the session (kept for the life of the app; unused entries are NULL).
    nonisolated(unsafe) private static var callbacks: UnsafeMutableRawPointer?
    nonisolated(unsafe) private static var job: (address: String, name: String, done: (String) -> Void)?

    static func setUserName(address: String, name: String, done: @escaping (String) -> Void) {
        guard let sym = symbols else { done("not available"); return }
        guard job == nil else { done("busy"); return }
        job = (address, name, done)
        if callbacks == nil {
            let cb = UnsafeMutableRawPointer.allocate(byteCount: 32 * 8, alignment: 8)
            cb.initializeMemory(as: UInt8.self, repeating: 0, count: 32 * 8)
            let fn: SessionEventFn = { session, event, result, _ in MobileBluetooth.sessionEvent(session, event, result) }
            cb.storeBytes(of: fn, as: SessionEventFn.self)
            callbacks = cb
        }
        let queue = Unmanaged.passUnretained(DispatchQueue.main).toOpaque()
        let r = sym.attach("TandemSound", callbacks!, nil, queue)
        if r != 0 { finish("session error \(r)"); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { finish("no answer from bluetoothd") }
    }

    private static func sessionEvent(_ session: UnsafeMutableRawPointer?, _ event: Int32, _ result: Int32) {
        guard let j = job, let sym = symbols else { return }
        guard event == 0, result == 0, session != nil else { finish("session refused (\(result))"); return }
        var addr = [UInt8](repeating: 0, count: 6)
        let a = j.address.replacingOccurrences(of: "-", with: ":")
        guard sym.addressFromString(a, &addr) == 0 else { finish("bad address"); return }
        var device: UnsafeMutableRawPointer?
        guard sym.deviceFromAddress(session, addr, &device) == 0, device != nil else { finish("device not found"); return }
        finish("result \(sym.setUserName(device, j.name))")
    }

    private static func finish(_ result: String) {
        guard let j = job else { return }
        job = nil
        j.done(result)
    }
}

extension NSObject {
    /// KVC read that never throws for unknown keys (private IOBluetooth properties may not exist).
    func value(forKeySafe key: String) -> Any? {
        guard responds(to: NSSelectorFromString(key)) else { return nil }
        return value(forKey: key)
    }
}
