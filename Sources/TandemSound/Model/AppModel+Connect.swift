// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Connecting Bluetooth devices: the switch in the main window and the automatic connections
/// (rules in AutoConnectPolicy).
extension AppModel {
    func setUpAutoConnector() {
        let c = autoConnector
        c.device = { [weak self] address in
            guard let self, let b = self.bluetooth.device(address) else { return nil }
            let s = self.deviceSettings(address)
            return AutoConnectPolicy.Device(family: b.family, connected: b.isConnected, hidden: s.hidden, connectsItself: s.connectsItself)
        }
        c.sighting = { [weak self] in self?.bluetooth.batteries.sightings[$0] }
        c.scan = { [weak self] in self?.bluetooth.batteries.scan(for: $0) }
        c.connect = { [weak self] in self?.bluetooth.connect($0, reason: $1) }
        c.name = { [weak self] in self?.name($0) ?? $0 }
        c.log = { journal($0, $1) }
        bluetooth.batteries.onSighting = { [weak c] in c?.seen(model: $0) }
        bluetooth.onAttemptFailed = { [weak c] in c?.attemptFailed($0, $1) }
    }

    /// Devices the user chose to connect at launch. Their maker and model decide the rule, so
    /// system_profiler is asked first when IOBluetooth alone does not tell.
    func autoConnectAtLaunch() {
        let wanted = bluetooth.devices.filter {
            !$0.isConnected && settings.devices[$0.address]?.connectsItself == true && settings.devices[$0.address]?.hidden != true
        }.map(\.address)
        guard !wanted.isEmpty else { return }
        bluetooth.profiler.refresh(maxAge: 60) { [weak self] in
            guard let self else { return }
            self.bluetooth.refresh()
            self.autoConnector.launched(wanted)
        }
    }

    /// The "Connected" switch.
    func setConnected(_ address: String, _ on: Bool) {
        if on {
            autoConnector.userConnects(address)
            bluetooth.connect(address, reason: .manual)
        } else {
            autoConnector.userDisconnects(address)
            bluetooth.disconnect(address)
        }
    }
}
