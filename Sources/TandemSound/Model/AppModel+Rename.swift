// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

enum RenameStatus: Equatable {
    case working, renamed, failed
}

extension AppModel {
    /// Called when the name field is committed (Return or leaving the field). The name in Tandem Sound is
    /// already set; with "Rename in macOS too" on, the system name is tried as well.
    func deviceNameCommitted(_ address: String) {
        let name = deviceSettings(address).customName.trimmingCharacters(in: .whitespaces)
        guard settings.general.renameInMacOS, !name.isEmpty, renameStatus[address] != .working,
              bluetooth.profiler.entries[address]?.name != name else { return }
        renameStatus[address] = .working
        journal(.info, J("Renaming %@ in macOS", name))
        SystemRename.attempt(address: address, name: name) { [weak self] tried in
            // check from outside the app: only what macOS itself reports counts
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                self?.bluetooth.profiler.refresh(maxAge: 0) { [weak self] in
                    guard let self else { return }
                    let ok = self.bluetooth.profiler.entries[address]?.name == name
                    self.renameStatus[address] = ok ? .renamed : .failed
                    if ok {
                        journal(.info, J("Renamed in macOS: %@", name))
                    } else {
                        journal(.error, J("macOS did not rename the device; the name is changed in Tandem Sound only (tried: %@)",
                                                      tried.joined(separator: "; ")))
                    }
                }
            }
        }
    }
}
