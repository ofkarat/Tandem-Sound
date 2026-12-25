// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Device names: which strings count as a name, which of several is the right one, and Apple model names by product ID.
enum DeviceNames {
    /// A pair of headphones has two names: the one its owner gave it on this Mac, and the one it says about itself, mostly its model.
    /// Core Audio always knows the first one, but only while the headphones are connected. IOBluetooth knows it too, until they connect:
    /// from then on it repeats what they said, even after they are gone.
    /// "said": all that IOBluetooth has said while they were connected. "saved": the name of the last time.
    static func choose(coreAudio: String?, bluetooth: String?, saved: String?, system: String?, said: Set<String>, address: String) -> String? {
        let names = [bluetooth, saved, system].map { clean($0, address: address) }
        return clean(coreAudio, address: address) ?? names.compactMap { $0 }.first { !said.contains($0) } ?? names[1] ?? names[0] ?? names[2]
    }

    /// A name that is really the device address, or has no letters at all (only digits and separators),
    /// is not shown as a name.
    static func isUsable(_ name: String?, address: String) -> Bool {
        guard let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return false }
        guard n.unicodeScalars.contains(where: CharacterSet.letters.contains) else { return false }
        let hex = n.lowercased().filter { $0.isHexDigit }
        let addrHex = address.lowercased().filter { $0.isHexDigit }
        if hex.count == 12, hex == addrHex, n.count <= 17 { return false }
        if n.range(of: "^([0-9A-Fa-f]{2}[-:. ]?){5}[0-9A-Fa-f]{2}$", options: .regularExpression) != nil { return false }
        return true
    }

    /// The trimmed name, or nil when it is not usable.
    static func clean(_ name: String?, address: String) -> String? {
        isUsable(name, address: address) ? name?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    static let appleVendorID = 0x004C

    /// Apple and Beats headphones by Bluetooth product ID (the last fallback for a name).
    static func modelName(productID: Int?, vendorID: Int? = appleVendorID) -> String? {
        guard let p = productID, vendorID == nil || vendorID == appleVendorID else { return nil }
        return appleModels[p]
    }

    /// The model somebody has written into the name: "Anna's AirPods Pro".
    static func model(named name: String) -> Int? {
        let name = name.lowercased()
        return appleModels.filter { name.contains($0.value.lowercased()) }.max { ($0.value.count, -$0.key) < ($1.value.count, -$1.key) }?.key
    }

    private static let appleModels: [Int: String] = [
        0x2002: "AirPods",
        0x200F: "AirPods 2",
        0x2013: "AirPods 3",
        0x2019: "AirPods 4",
        0x201B: "AirPods 4",
        0x2030: "AirPods 5",
        0x2036: "AirPods 5",
        0x200E: "AirPods Pro",
        0x2014: "AirPods Pro 2",
        0x2024: "AirPods Pro 2",
        0x2027: "AirPods Pro 3",
        0x200A: "AirPods Max",
        0x201F: "AirPods Max",
        0x202D: "AirPods Max 2",
        0x2003: "Powerbeats3",
        0x2005: "BeatsX",
        0x2006: "Beats Solo3",
        0x2009: "Beats Studio3",
        0x200B: "Powerbeats Pro",
        0x200C: "Beats Solo Pro",
        0x200D: "Powerbeats",
        0x201D: "Powerbeats Pro 2",
        0x202F: "Powerbeats Fit",
        0x2010: "Beats Flex",
        0x2011: "Beats Studio Buds",
        0x2012: "Beats Fit Pro",
        0x2016: "Beats Studio Buds +",
        0x2017: "Beats Studio Pro",
        0x2025: "Beats Solo 4",
        0x2026: "Beats Solo Buds",
        0x2038: "Beats 360",
        0x201A: "Beats Pill",
    ]
}

/// `system_profiler SPBluetoothDataType -json`: names, product IDs and battery levels of paired devices.
/// Slow (about a second), so it runs in the background, never more often than asked, and its result is cached.
final class SystemProfilerBluetooth {
    struct Entry: Equatable {
        var name: String?
        var productID: Int?
        var vendorID: Int?
        var connected: Bool
        /// Percent values by key: "Left", "Right", "Case", "Main" (only what the device reported).
        var battery: [String: Int] = [:]
    }

    private(set) var entries: [String: Entry] = [:]
    private(set) var updatedAt: Date?
    private var running = false
    private var waiting: [() -> Void] = []

    /// Runs system_profiler unless its last result is newer than `maxAge`; `completion` runs on the main queue
    /// (also when nothing had to be done).
    func refresh(maxAge: TimeInterval, completion: (() -> Void)? = nil) {
        if let t = updatedAt, Date().timeIntervalSince(t) < maxAge { completion?(); return }
        if let completion { waiting.append(completion) }
        guard !running else { return }
        running = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let parsed = SystemProfilerBluetooth.run()
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                if let parsed {
                    self.entries = parsed
                    self.updatedAt = Date()
                }
                let w = self.waiting
                self.waiting.removeAll()
                w.forEach { $0() }
            }
        }
    }

    private static func run() -> [String: Entry]? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        guard p.terminationStatus == 0,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = (root["SPBluetoothDataType"] as? [[String: Any]])?.first else { return nil }
        var out: [String: Entry] = [:]
        for (group, connected) in [("device_connected", true), ("device_not_connected", false)] {
            for item in (items[group] as? [[String: Any]]) ?? [] {
                for (name, value) in item {
                    guard let info = value as? [String: Any], let a = info["device_address"] as? String else { continue }
                    let addr = BluetoothAddress.normalize(a)
                    var e = Entry(name: name, productID: hexInt(info["device_productID"]), vendorID: hexInt(info["device_vendorID"]),
                                  connected: connected)
                    for k in ["Left", "Right", "Case", "Main"] {
                        if let v = percent(info["device_batteryLevel" + k]) { e.battery[k] = v }
                    }
                    out[addr] = e
                }
            }
        }
        return out
    }

    private static func hexInt(_ v: Any?) -> Int? {
        guard let s = v as? String else { return nil }
        let t = s.lowercased().hasPrefix("0x") ? String(s.dropFirst(2)) : s
        return Int(t, radix: 16)
    }

    /// "92 %", "92%" → 92; anything else (missing, 0) → nil.
    private static func percent(_ v: Any?) -> Int? {
        guard let s = v as? String else { return nil }
        let digits = s.filter(\.isNumber)
        guard let n = Int(digits), n > 0, n <= 100 else { return nil }
        return n
    }
}
