// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Carbon.HIToolbox
import Foundation

// MARK: - Choices

/// In the order new headphones get them: the first two are the waves of the logo.
enum DeviceColorTag: String, Codable, CaseIterable, Identifiable {
    case blue, pink, purple, orange, green, yellow, teal, red, mint, indigo, brown, gray
    var id: String { rawValue }
}

enum DeviceIconKind: String, Codable, CaseIterable, Identifiable {
    case overEar, inEar, airpods, speaker, other
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overEar: return "headphones"
        case .inEar: return "earbuds"
        case .airpods: return "airpods"
        case .speaker: return "hifispeaker"
        case .other: return "speaker.wave.2"
        }
    }
}

/// What a device plays right now.
enum SourceSelection: Codable, Equatable, Hashable {
    case allMac
    case nothing
    case apps([String])

    var appKeys: [String] {
        if case .apps(let k) = self { return k }
        return []
    }
}

enum BoostLimit: String, Codable, CaseIterable, Identifiable {
    case off, p150, p200
    var id: String { rawValue }
    var maxVolume: Double {
        switch self {
        case .off: return 1.0
        case .p150: return 1.5
        case .p200: return 2.0
        }
    }
}

enum BufferMode: String, Codable, CaseIterable, Identifiable {
    /// Smallest buffer each output sustains: starts at the device minimum, doubles after dropouts,
    /// remembered per output.
    case auto
    case lowLatency, balanced, stable
    var id: String { rawValue }
    /// Fixed size; nil for Auto.
    var frames: UInt32? {
        switch self {
        case .auto: return nil
        case .lowLatency: return 256
        case .balanced: return 512
        case .stable: return 2048
        }
    }
}

/// What happens to the programs nobody listens to.
enum UnroutedMode: String, Codable, CaseIterable, Identifiable {
    case builtInSpeakers, silence, dontTouch
    var id: String { rawValue }
}

// MARK: - Equalizer

/// Ten gains under a name.
struct EQPreset: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    /// One for each band, in decibels.
    var gains: [Double]

    init(id: String, name: String, gains: [Double]) {
        self.id = id
        self.name = name
        self.gains = EQ.normalized(gains)
    }

    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try saved.decode(String.self, forKey: .id), name: (try? saved.decode(String.self, forKey: .name)) ?? "", gains: (try? saved.decode([Double].self, forKey: .gains)) ?? EQ.flat)
    }
}

enum EQ {
    static let bands: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let flat = [Double](repeating: 0, count: bands.count)
    static let range = -12.0...12.0
    static let step = 0.5

    /// The presets of Apple's players with Apple's own values, in the order of the list. The first one changes nothing.
    static let builtIn = [
        EQPreset(id: "off", name: "Flat", gains: flat),
        EQPreset(id: "acoustic", name: "Acoustic", gains: [5, 4.9, 3.95, 1.05, 2.15, 1.75, 3.5, 4.1, 3.55, 2.15]),
        EQPreset(id: "classical", name: "Classical", gains: [4.75, 3.75, 3, 2.5, -1.5, -1.5, 0, 2.25, 3.25, 3.75]),
        EQPreset(id: "dance", name: "Dance", gains: [3.57, 6.55, 4.99, 0, 1.92, 3.65, 5.15, 4.54, 3.59, 0]),
        EQPreset(id: "deep", name: "Deep", gains: [4.95, 3.55, 1.75, 1, 2.85, 2.5, 1.45, -2.15, -3.55, -4.6]),
        EQPreset(id: "electronic", name: "Electronic", gains: [4.25, 3.8, 1.2, 0, -2.15, 2.25, 0.85, 1.25, 3.95, 4.8]),
        EQPreset(id: "hipHop", name: "Hip-Hop", gains: [5, 4.25, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3]),
        EQPreset(id: "bassBooster", name: "Bass Booster", gains: [5.5, 4.25, 3.5, 2.5, 1.25, 0, 0, 0, 0, 0]),
        EQPreset(id: "trebleBooster", name: "Treble Booster", gains: [0, 0, 0, 0, 0, 1.25, 2.5, 3.5, 4.25, 5.5]),
        EQPreset(id: "vocalBooster", name: "Vocal Booster", gains: [-1.5, -3, -3, 1.5, 3.75, 3.75, 3, 1.5, 0, -1.5]),
        EQPreset(id: "jazz", name: "Jazz", gains: [4, 3, 1.5, 2.25, -1.5, -1.5, 0, 1.5, 3, 3.75]),
        EQPreset(id: "latin", name: "Latin", gains: [4.5, 3, 0, 0, -1.5, -1.5, -1.5, 0, 3, 4.5]),
        EQPreset(id: "loudness", name: "Loudness", gains: [6, 4, 0, 0, -2, 0, -1, -5, 5, 1]),
        EQPreset(id: "lounge", name: "Lounge", gains: [-3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1]),
        EQPreset(id: "piano", name: "Piano", gains: [3, 2, 0, 2.5, 3, 1.5, 3.5, 4.5, 3, 3.5]),
        EQPreset(id: "pop", name: "Pop", gains: [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5]),
        EQPreset(id: "rnb", name: "R&B", gains: [2.62, 6.92, 5.65, 1.33, -2.19, -1.5, 2.32, 2.65, 3, 3.75]),
        EQPreset(id: "bassReducer", name: "Bass Reducer", gains: [-5.5, -4.25, -3.5, -2.5, -1.25, 0, 0, 0, 0, 0]),
        EQPreset(id: "trebleReducer", name: "Treble Reducer", gains: [0, 0, 0, 0, 0, -1.25, -2.5, -3.5, -4.25, -5.5]),
        EQPreset(id: "rock", name: "Rock", gains: [5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5]),
        EQPreset(id: "smallSpeakers", name: "Small Speakers", gains: [5.5, 4.25, 3.5, 2.5, 1.25, 0, -1.25, -2.5, -3.5, -4.25]),
        EQPreset(id: "spokenWord", name: "Spoken Word", gains: [-3.46, -0.47, 0, 0.69, 3.46, 4.61, 4.84, 4.28, 2.54, 0]),
    ]

    static func builtIn(_ id: String) -> EQPreset? { byID[id] }
    private static let byID = Dictionary(uniqueKeysWithValues: builtIn.map { ($0.id, $0) })

    /// Up to version 3.1 there were fifty more. Whoever has chosen one of them gets the one that sounds most like it.
    private static let successors: [String: [String]] = [
        "acoustic": ["liveMusic", "lateNight", "movieCartoon", "gameStrategy", "devOverEar", "devBigSpeakers"],
        "dance": ["reggae", "tonePunch", "gameRacing", "gameFighting", "gameArcade", "devPortable"],
        "electronic": ["techno"], "latin": ["toneVShape"],
        "bassBooster": ["bass", "toneMegaBass", "devOpenBack"], "trebleBooster": ["bright", "toneBright", "toneClear", "devMuddy"],
        "trebleReducer": ["soft", "voiceSoftS", "devHarsh"], "smallSpeakers": ["loFi", "toneWarm"],
        "rock": ["metal", "drumBass", "blues", "cinema", "movieAction", "movieConcert", "gameExplosions", "gameHorror", "gameRPG", "devInEar"],
        "vocalBooster": ["night", "movieDialogue", "movieSports", "movieVlog", "voicePodcast", "voiceHigh", "gameVoiceChat"],
        "spokenWord": ["voice", "voiceAudiobook", "voiceCalls", "voiceLecture", "voiceRadio", "voiceLow", "movieSeries", "games", "gameShooter", "devLaptop", "devTV"],
    ]

    static func successor(of id: String) -> String { successors.first { $0.value.contains(id) }?.key ?? id }

    static func normalized(_ gains: [Double]) -> [Double] {
        let known = gains.prefix(bands.count).map { $0.isFinite ? min(max($0, range.lowerBound), range.upperBound) : 0 }
        return known + [Double](repeating: 0, count: bands.count - known.count)
    }

    static func isFlat(_ gains: [Double]) -> Bool { !gains.contains { abs($0) > 0.01 } }

    /// "32", "1k".
    static func label(_ hertz: Double) -> String { hertz >= 1000 ? "\(Int(hertz / 1000))k" : "\(Int(hertz))" }
}

/// Which sound somebody has: a preset, or the sliders as they were moved by hand.
struct EQSetting: Codable, Equatable {
    static let manualID = "custom", off = EQSetting()

    var presetID = "off"
    /// The sliders as they were moved the last time. They wait here while a preset plays.
    var manual = EQ.flat

    var isManual: Bool { presetID == Self.manualID }

    init(presetID: String = "off") { self.presetID = presetID }

    private enum CodingKeys: String, CodingKey { case presetID, manual = "customGains" }

    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        presetID = EQ.successor(of: (try? saved.decode(String.self, forKey: .presetID)) ?? "off")
        manual = EQ.normalized((try? saved.decode([Double].self, forKey: .manual)) ?? EQ.flat)
    }
}

/// The equalizer of the Mac itself, for each of its outputs: built-in, wired, USB, HDMI (the UID of the device, and its data source where it
/// has several). Headphones with a card keep the sound of their card.
struct MacEQSettings: Codable, Equatable {
    var outputs: [String: EQSetting] = [:]
    /// So that an output has its name while it is unplugged.
    var outputNames: [String: String] = [:]
}

// MARK: - Headphones

struct DeviceSettings: Codable, Equatable, Identifiable {
    var id: String { address }
    var address: String
    /// As macOS calls them.
    var lastKnownName = ""
    /// The name given here.
    var customName = ""
    var color = DeviceColorTag.blue
    /// Apple's number of the model. Nil: they are of another make, or nobody knows yet.
    var model: Int?
    /// What Bluetooth says about them.
    var kind = DeviceIconKind.overEar
    /// The picture chosen here. Nil: the one macOS has for them.
    var icon: DeviceIconKind?
    var order = 0
    var hidden = false
    /// They are called at the launch and after a broken connection.
    var connectsItself = false
    /// The volume a new connection begins with. Nil: the last one.
    var startVolume: Double?
    /// The highest one.
    var maxVolume = 1.0
    var balance = 0.0
    var mono = false
    var swapChannels = false
    var delayMs = 0.0
    var eq = EQSetting()
    var nightMode = false
    // What is turned while listening.
    var soundOn = true
    /// Next to others the volume of everybody does not reach them.
    var hasOwnVolume = false
    /// Their own volume, or the one they have heard the last time.
    var volume = 0.5
    var source = SourceSelection.allMac

    init(address: String) { self.address = address }

    /// The name given here, else that of macOS; never the address.
    var displayName: String { customName.trimmingCharacters(in: .whitespaces).isEmpty ? deviceName : customName }
    var deviceName: String { DeviceNames.isUsable(lastKnownName, address: address) ? lastKnownName : L("Bluetooth Device") }
    /// The picture of these very headphones, as in the Bluetooth menu of macOS, or else of their kind.
    var symbol: String { icon?.symbol ?? (model ?? DeviceNames.model(named: lastKnownName)).flatMap(DeviceSymbols.symbol) ?? kind.symbol }

    /// Whatever is missing or cannot be read stays as usual.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init(address: try saved.decode(String.self, forKey: .address))
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) { if let known = try? saved.decode(T.self, forKey: key) { value = known } }
        read(.lastKnownName, &lastKnownName)
        read(.customName, &customName)
        read(.color, &color)
        model = try? saved.decode(Int.self, forKey: .model)
        read(.kind, &kind)
        icon = try? saved.decode(DeviceIconKind.self, forKey: .icon)
        read(.order, &order)
        read(.hidden, &hidden)
        read(.connectsItself, &connectsItself)
        startVolume = try? saved.decode(Double.self, forKey: .startVolume)
        read(.maxVolume, &maxVolume)
        read(.balance, &balance)
        read(.mono, &mono)
        read(.swapChannels, &swapChannels)
        read(.delayMs, &delayMs)
        read(.eq, &eq)
        read(.nightMode, &nightMode)
        read(.soundOn, &soundOn)
        read(.hasOwnVolume, &hasOwnVolume)
        read(.volume, &volume)
        read(.source, &source)
    }
}

// MARK: - Keys

struct ProgramRef: Codable, Identifiable, Equatable, Hashable {
    var id: String { key }
    var key: String
    var name: String
}

/// What has a key of its own.
enum HotkeyAction: String, CaseIterable, Identifiable {
    case talk, toggleAll, masterUp, masterDown, gather, showWindow
    var id: String { rawValue }

    /// Nil: no key until the user chooses one.
    var standard: UInt32? {
        switch self {
        case .talk: return UInt32(kVK_ANSI_T)
        case .toggleAll: return UInt32(kVK_ANSI_M)
        case .masterUp: return UInt32(kVK_UpArrow)
        case .masterDown: return UInt32(kVK_DownArrow)
        case .gather: return UInt32(kVK_ANSI_C)
        case .showWindow: return nil
        }
    }
}

struct KeySettings: Codable, Equatable {
    static let standard = Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.compactMap { action in action.standard.map { (action.rawValue, $0) } })

    var isOn = true
    /// The modifiers all shortcuts begin with, as Carbon counts them.
    var start = KeyStart.standard.marks
    /// The keys of the actions. Without an entry there is none.
    var codes = KeySettings.standard

    var keyStart: KeyStart {
        get { let saved = KeyStart(marks: start); return saved.isGood ? saved : .standard }
        set { start = newValue.marks }
    }

    /// The whole shortcut of an action.
    func combo(_ action: HotkeyAction) -> KeyCombo? { codes[action.rawValue].map { KeyCombo($0, keyStart) } }

    /// One key does one thing: the last choice counts.
    mutating func setKey(_ new: UInt32?, for action: HotkeyAction) {
        if let new { codes = codes.filter { $0.value != new } }
        codes[action.rawValue] = new
    }
}

// MARK: - Sections

struct GeneralSettings: Codable, Equatable {
    var notifyDisconnected = true
    var notifyLowBattery = true
    /// A name given in Tandem Sound is also given to the device in macOS, where the model allows it.
    var renameInMacOS = false
}

struct SoundSettings: Codable, Equatable {
    var customPresets: [EQPreset] = []
    var boost: BoostLimit = .off
    var bufferMode: BufferMode = .auto
    /// Auto buffer mode: the size each output settled on (output UID → frames).
    var autoBufferFrames: [String: UInt32] = [:]
}

struct ProgramSettings: Codable, Equatable {
    var volumes: [String: Double] = [:]
    /// They always play where the Mac itself plays.
    var exceptions: [ProgramRef] = []
    var knownNames: [String: String] = [:]
}

struct SystemSettings: Codable, Equatable {
    var unrouted: UnroutedMode = .builtInSpeakers
    var keepBuiltInMic = true
}

/// What a scene changes about a pair of headphones, as it was before.
struct BeforeScene: Codable, Equatable {
    var source: SourceSelection
    var eq: EQSetting
    var nightMode: Bool
}

/// For two people at one Mac.
struct TogetherSettings: Codable, Equatable {
    /// The faster headphones wait for the slower ones.
    var inSync = true
    /// The headphones that were connected together the last time: one button calls them all.
    var usual: [String] = []
    var scene: TogetherScene?
    var before: [String: BeforeScene] = [:]
}

struct AppSettings: Codable, Equatable {
    /// 7: one volume for everybody, that of the Mac.
    static let currentVersion = 7
    var version = AppSettings.currentVersion
    var macEQ = MacEQSettings()
    var general = GeneralSettings()
    var devices: [String: DeviceSettings] = [:]
    var sound = SoundSettings()
    var programs = ProgramSettings()
    var keys = KeySettings()
    var system = SystemSettings()
    /// The volume of everybody who has none of their own. While they listen, it is that of the Mac.
    var masterVolume = 0.5
    /// Silence for everybody.
    var masterMuted = false
    var together = TogetherSettings()
}

// MARK: - Tolerant decoding: missing keys fall back to defaults

enum SettingsCoding {
    static func encode(_ s: AppSettings) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        return try enc.encode(s)
    }

    static func decode(_ data: Data) throws -> AppSettings {
        guard let saved = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        let usual = try JSONSerialization.jsonObject(with: encode(AppSettings())) as? [String: Any] ?? [:]
        var s = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: merge(usual, saved)))
        let version = saved["version"] as? Int ?? 0
        if version < 6 { simplify(&s, saved) }
        if version < 7 { unite(&s, saved) }
        s.version = AppSettings.currentVersion
        return s
    }

    /// What several choices of version 3.1 and earlier have become.
    private static func simplify(_ s: inout AppSettings, _ saved: [String: Any]) {
        func section(_ name: String) -> [String: Any] { saved[name] as? [String: Any] ?? [:] }
        for (address, old) in section("devices") {
            guard let old = old as? [String: Any] else { continue }
            s.devices[address]?.connectsItself = ["autoConnectOnLaunch", "autoReconnect"].contains { old[$0] as? Bool == true }
            if old["volumeOnConnect"] as? String == "fixed" { s.devices[address]?.startVolume = old["fixedVolume"] as? Double }
        }
        // The equalizer of the Mac had a switch of its own.
        if section("macEQ")["enabled"] as? Bool != true { for output in s.macEQ.outputs.keys { s.macEQ.outputs[output]?.presetID = EQSetting.off.presetID } }
        s.keys.codes = s.keys.codes.filter { HotkeyAction(rawValue: $0.key) != nil }
    }

    /// Up to version 3.2 everybody had a volume of their own, and the one of everybody was a share of it. The picture was saved as a kind.
    private static func unite(_ s: inout AppSettings, _ saved: [String: Any]) {
        let share = saved["masterVolume"] as? Double ?? 1
        for address in s.devices.keys {
            s.devices[address]!.volume *= share
            (s.devices[address]!.kind, s.devices[address]!.icon) = (s.devices[address]!.icon ?? .overEar, nil)
        }
        s.masterVolume = s.devices.values.map(\.volume).min() ?? AppSettings().masterVolume
    }

    /// Recursively overlays `over` onto `base` for the fixed-shape sections.
    private static func merge(_ base: [String: Any], _ over: [String: Any]) -> [String: Any] {
        var out = base
        for (k, v) in over {
            if let b = base[k] as? [String: Any], let o = v as? [String: Any], !dynamicKeys.contains(k) {
                out[k] = merge(b, o)
            } else {
                out[k] = v
            }
        }
        return out
    }

    /// Dictionaries whose keys are data (device addresses, program keys), not schema.
    private static let dynamicKeys: Set<String> = ["devices", "volumes", "codes", "knownNames", "outputs", "outputNames", "autoBufferFrames", "before"]
}
