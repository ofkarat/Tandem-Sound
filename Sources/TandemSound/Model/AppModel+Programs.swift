// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Who stands in the list of volumes: whoever plays, in the order in which they began. Whoever falls silent keeps the place for a while, so neither
/// a pause nor a message that rings makes the list jump.
struct HeardPrograms: Equatable {
    static let patience: TimeInterval = 300

    private struct Entry: Equatable {
        let key: String
        var silentSince: Date?
    }

    private var entries: [Entry] = []
    var keys: [String] { entries.map(\.key) }

    /// Whoever is not open any more is gone at once. Returns when the next one will have been silent for long enough.
    @discardableResult
    mutating func update(playing: [String], open: Set<String>, now: Date) -> Date? {
        for index in entries.indices {
            if playing.contains(entries[index].key) { entries[index].silentSince = nil } else if entries[index].silentSince == nil { entries[index].silentSince = now }
        }
        entries.removeAll { entry in !open.contains(entry.key) || entry.silentSince.map { now.timeIntervalSince($0) >= Self.patience } == true }
        entries += playing.filter { !keys.contains($0) }.map { Entry(key: $0) }
        return entries.compactMap(\.silentSince).min()?.addingTimeInterval(Self.patience)
    }
}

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

    /// The programs with a slider: whatever plays or did so a moment ago, and whatever is open with a volume of its own. Nobody changes places.
    var programsWithVolume: [AudioProgram] {
        let places = Dictionary(uniqueKeysWithValues: zip(heardPrograms.keys, 0...))
        return programs.enumerated().filter { places[$1.id] != nil || $1.isPlaying || settings.programs.volumes[$1.id] != nil }
            .sorted { (places[$0.element.id] ?? .max, $0.offset) < (places[$1.element.id] ?? .max, $1.offset) }.map(\.element)
    }

    func listenToPrograms() {
        var now = heardPrograms
        let next = now.update(playing: programs.filter(\.isPlaying).map(\.id), open: Set(programs.map(\.id)), now: Date())
        if now != heardPrograms { heardPrograms = now }
        forgetWork?.cancel()
        forgetWork = next.map { date in
            let work = DispatchWorkItem { [weak self] in self?.listenToPrograms() }
            DispatchQueue.main.asyncAfter(deadline: .now() + max(date.timeIntervalSinceNow, 0) + 0.1, execute: work)
            return work
        }
    }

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
