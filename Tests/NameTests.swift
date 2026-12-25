// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

func nameTests() {
    let address = "00-11-22-aa-bb-cc", own = "Anna's favorites", model = "AirPods 4 (ANC)"
    func name(coreAudio: String? = nil, bluetooth: String? = nil, saved: String? = nil, system: String? = nil, said: Set<String> = []) -> String? {
        DeviceNames.choose(coreAudio: coreAudio, bluetooth: bluetooth, saved: saved, system: system, said: said, address: address)
    }

    check("headphones keep the name their owner gave them, whatever they say about themselves") {
        equal(name(bluetooth: own), own, "not connected yet")
        equal(name(bluetooth: own, saved: own, said: [own]), own, "the first moment of a connection")
        equal(name(bluetooth: model, saved: own, said: [own, model]), own, "before they are ready to play")
        equal(name(coreAudio: own, bluetooth: model, saved: model, said: [model]), own, "connected, and the old version had saved the model")
        equal(name(bluetooth: model, saved: own, said: [own, model]), own, "gone again")
        equal(name(bluetooth: model, saved: model, system: own, said: [model]), own, "the system knows it as well")
    }
    check("a new name counts at once, and headphones nobody has named have the name of their model") {
        equal(name(bluetooth: "Anna's", saved: own, said: [own, model]), "Anna's", "renamed while they were away")
        equal(name(coreAudio: "Anna's", bluetooth: model, saved: own, said: [model]), "Anna's", "renamed while they played")
        equal(name(coreAudio: model, bluetooth: model, said: [model]), model); equal(name(bluetooth: model, saved: model, said: [model]), model)
        equal(name(bluetooth: model, saved: "", said: [model]), model, "seen for the first time"); equal(name(), nil)
    }
    check("an address is not a name") {
        for text in ["00-11-22-AA-BB-CC", "00:11:22:aa:bb:cc", "001122aabbcc", "123 456", "  ", ""] { expect(!DeviceNames.isUsable(text, address: address), text) }
        equal(name(coreAudio: "00-11-22-AA-BB-CC", bluetooth: " \(own) "), own)
        equal(DeviceNames.modelName(productID: 0x2027), "AirPods Pro 3"); equal(DeviceNames.modelName(productID: 0x2027, vendorID: 0x054C), nil)
    }
}
