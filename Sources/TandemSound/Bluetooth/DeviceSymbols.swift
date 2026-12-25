// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import UniformTypeIdentifiers

/// The pictures macOS has for the models of headphones: the same ones as in its Bluetooth menu.
enum DeviceSymbols {
    /// Apple's number of the model → the names of its picture. Older versions of macOS do not have the first one yet.
    private static let models: [Int: [String]] = [
        0x2002: ["airpods"], 0x200F: ["airpods"],
        0x2013: ["airpods.gen3"],
        0x2019: ["airpods.gen4", "airpods.gen3"], 0x201B: ["airpods.gen4", "airpods.gen3"],
        0x2030: ["airpods.gen4", "airpods.gen3"], 0x2036: ["airpods.gen4", "airpods.gen3"],
        0x200E: ["airpodspro"], 0x2014: ["airpodspro"], 0x2024: ["airpodspro"],
        0x2027: ["airpods.pro.gen3", "airpodspro"],
        0x200A: ["airpodsmax"], 0x201F: ["airpodsmax"], 0x202D: ["airpodsmax"],
        0x2003: ["beats.powerbeats3", "beats.powerbeats"], 0x200D: ["beats.powerbeats"],
        0x200B: ["beats.powerbeatspro"], 0x201D: ["beats.powerbeats.pro.2", "beats.powerbeatspro"],
        0x2005: ["beats.earphones"], 0x2010: ["beats.earphones"],
        0x2006: ["beats.headphones"], 0x2009: ["beats.headphones"], 0x200C: ["beats.headphones"], 0x2017: ["beats.headphones"], 0x2025: ["beats.headphones"], 0x2038: ["beats.headphones"],
        0x2011: ["beats.studiobuds", "earbuds"], 0x2016: ["beats.studiobuds.plus", "beats.studiobudsplus", "beats.studiobuds", "earbuds"],
        0x2012: ["beats.fit.pro", "beats.fitpro", "earbuds"], 0x202F: ["beats.fit.pro", "beats.fitpro", "earbuds"],
        0x2026: ["beats.solobuds", "beats.studiobuds", "earbuds"],
        0x201A: ["beats.pill", "hifispeaker"],
    ]

    static var known: [Int] { models.keys.sorted() }
    private static var found: [Int: String?] = [:]

    /// Nil: macOS has no picture of this model.
    static func symbol(_ model: Int) -> String? {
        if let known = found[model] { return known }
        let name = models[model]?.first(where: exists) ?? fromMacOS(model)
        found[model] = name
        return name
    }

    static func exists(_ name: String) -> Bool { NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil }

    /// macOS keeps a list of all models it knows, each with its picture or that of the model it comes from. Whatever comes out after
    /// this version of Tandem Sound is found there.
    static func fromMacOS(_ model: Int) -> String? {
        guard let type = UTType(tag: "\(DeviceNames.appleVendorID):\(model)", tagClass: UTTagClass(rawValue: "public.bluetooth-vendor-product-id"), conformingTo: nil), !type.isDynamic else { return nil }
        var types = [type.identifier], seen: Set<String> = []
        while !types.isEmpty {
            let identifier = types.removeFirst()
            guard seen.insert(identifier).inserted, let declaration = declaration(identifier) else { continue }
            if let name = (declaration["UTTypeIcons"] as? [String: Any])?["UTTypeSymbolName"] as? String, exists(name) { return name }
            types += declaration["UTTypeConformsTo"] as? [String] ?? (declaration["UTTypeConformsTo"] as? String).map { [$0] } ?? []
        }
        return nil
    }

    private typealias DeclarationFn = @convention(c) (CFString) -> Unmanaged<CFDictionary>?
    /// UTType does not tell the name of the picture, only this older function does. If macOS gives it up, only new models lose their picture.
    private static let declarationFn: DeclarationFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "UTTypeCopyDeclaration").map { unsafeBitCast($0, to: DeclarationFn.self) }

    private static func declaration(_ identifier: String) -> [String: Any]? { declarationFn?(identifier as CFString)?.takeRetainedValue() as? [String: Any] }
}
