// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import SwiftUI

extension AppModel {
    func binding<T>(_ address: String, _ path: WritableKeyPath<DeviceSettings, T>) -> Binding<T> {
        Binding(get: { self.deviceSettings(address)[keyPath: path] }, set: { new in self.update(address) { $0[keyPath: path] = new } })
    }

    func soundBinding(_ address: String) -> Binding<Bool> {
        Binding(get: { self.deviceSettings(address).soundOn }, set: { self.setSoundOn(address, $0) })
    }

    /// Known headphones that are not here, in the order of the cards.
    var absent: [DeviceSettings] {
        knownDevices.filter { device in !device.hidden && bluetooth.device(device.address)?.isConnected == false && !activeDevices.contains { $0.address == device.address } }
    }

    /// The headphones in the panel, in the order of the cards: whoever is here, and among the first five also the others. Nobody changes places
    /// when somebody joins.
    func listed(withAbsent: Bool) -> [DeviceSettings] {
        let here = Set(activeDevices.map(\.address)), known = knownDevices.filter { !$0.hidden && (here.contains($0.address) || bluetooth.device($0.address) != nil) }
        return known.enumerated().filter { here.contains($0.element.address) || withAbsent && $0.offset < 5 }.map(\.element)
    }

    /// The icon of a program, also of one that is not running.
    func programImage(_ key: String) -> NSImage { AppIcons.icon(key: key, bundlePath: programMonitor.program(key)?.bundlePath) }

    /// The same for a menu.
    func menuImage(_ key: String) -> NSImage {
        let image = (programImage(key).copy() as? NSImage) ?? NSImage()
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}
