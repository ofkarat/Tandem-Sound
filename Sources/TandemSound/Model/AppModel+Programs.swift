// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Which program is heard where, and how loud.
extension AppModel {
    // MARK: Who hears what

    func setSource(_ address: String, _ source: SourceSelection) {
        update(address) { $0.source = source }
        journal(.route, J("%@ now plays: %@", name(address), sourceDescription(source)))
    }

    func toggleProgram(_ key: String, for address: String) {
        var keys = deviceSettings(address).source.appKeys
        if let i = keys.firstIndex(of: key) { keys.remove(at: i) } else { keys.append(key) }
        setSource(address, keys.isEmpty ? .nothing : .apps(keys))
        rememberName(key)
    }

    func sourceDescription(_ source: SourceSelection) -> String {
        switch source {
        case .allMac: return L("All Mac Audio")
        case .nothing: return L("Nothing")
        case .apps(let keys): return keys.map(programName).joined(separator: ", ")
        }
    }

    // MARK: Volumes

    /// The programs with a slider: whatever plays, and whatever is open with a volume of its own.
    var programsWithVolume: [AudioProgram] { programs.filter { $0.isPlaying || settings.programs.volumes[$0.id] != nil } }

    func programVolume(_ key: String) -> Double { settings.programs.volumes[key] ?? 1 }

    func setProgramVolume(_ key: String, _ volume: Double) {
        // The usual volume is easy to find again.
        settings.programs.volumes[key] = abs(volume - 1) < 0.03 ? nil : min(max(volume, 0), 2)
        rememberName(key)
    }

    // MARK: Names

    func programName(_ key: String) -> String { programMonitor.program(key)?.name ?? settings.programs.knownNames[key] ?? key }

    private func rememberName(_ key: String) {
        if let program = programMonitor.program(key), settings.programs.knownNames[key] != program.name { settings.programs.knownNames[key] = program.name }
    }

    // MARK: Left alone

    /// Programs to choose from: the open ones, then those that were open once.
    var programChoices: [ProgramRef] {
        func sorted(_ list: [ProgramRef]) -> [ProgramRef] { list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
        let open = programMonitor.programs.filter { $0.isApp || $0.isPlaying }.map { ProgramRef(key: $0.id, name: $0.name) }, keys = Set(open.map(\.key))
        return sorted(open) + sorted(settings.programs.knownNames.filter { !keys.contains($0.key) }.map { ProgramRef(key: $0.key, name: $0.value) })
    }

    func addException(_ program: ProgramRef) {
        guard !settings.programs.exceptions.contains(where: { $0.key == program.key }) else { return }
        settings.programs.exceptions.append(program)
        settings.programs.knownNames[program.key] = program.name
    }

    func removeException(_ key: String) { settings.programs.exceptions.removeAll { $0.key == key } }
}
