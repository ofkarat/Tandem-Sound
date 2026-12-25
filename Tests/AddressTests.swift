// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import CryptoKit
import SwiftUI
import Vision

@MainActor func addressTests() async {
    func address(_ network: String) -> String { SupportNetwork.all.first { $0.shortName == network }?.address ?? "" }

    await test("the six networks: names, coins, addresses character by character, and their order") {
        let expected = [
            ("TRON (TRC-20)", ["USDT"], "TXtfWdscD8mvumh8SzhXg8zQvtg5biB7jR"),
            ("BNB Smart Chain (BEP-20)", ["BNB", "USDT", "USDC"], "0x7377C8F47a56203Da955e5f089F87524CCDE9479"),
            ("Ethereum (ERC-20)", ["ETH", "USDT", "USDC"], "0x7377C8F47a56203Da955e5f089F87524CCDE9479"),
            ("Bitcoin", ["BTC"], "bc1qpf6652uylwk0uxdnpel9dv8mfka5kmygxsgz7a"),
            ("Solana (SPL)", ["SOL", "USDC", "USDT"], "BLSXYZVqeC4nM7Wr4wiaKUnCPbZqSo7PooWaiLE8pbJC"),
            ("TON", ["GRAM", "USDT"], "UQAh6CJCNZZ-1WiuQBYbqWzjlsU2wlkD-NPeQn6f_TdBQ2_Q"),
        ]
        equal(SupportNetwork.all.map(\.name), expected.map(\.0))
        equal(SupportNetwork.all.map(\.coins), expected.map(\.1))
        equal(SupportNetwork.all.map { Array($0.address.unicodeScalars) }, expected.map { Array($0.2.unicodeScalars) })
        equal(Set(SupportNetwork.all.map(\.id)).count, 6)
    }
    await test("the table in README.md is the same") {
        let readme = try String(contentsOf: repository.appendingPathComponent("README.md"), encoding: .utf8)
        let rows = readme.components(separatedBy: .newlines).filter { $0.hasPrefix("| ") }.dropFirst(2)
        equal(Array(rows), SupportNetwork.all.map { "| \($0.name) | \($0.coins.joined(separator: ", ")) | `\($0.address)` |" })
    }
    await test("Bitcoin: the Bech32 sum") {
        expect(isBech32(address("Bitcoin")))
        expect(isBech32("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"), "the example of the standard")
        // One wrong letter does not go through.
        expect(!isBech32("bc1qpf6652uylwk0uxdnpel9dv8mfka5kmygxsgz7q"))
    }
    await test("TRON: the Base58Check sum") {
        let bytes = base58(address("TRON"))
        equal(bytes?.count, 25)
        guard let bytes, bytes.count == 25 else { return }
        equal(bytes[0], 0x41)
        equal(Array(sha256(sha256(Array(bytes[..<21])))[..<4]), Array(bytes[21...]))
        // One wrong letter does not go through.
        let wrong = base58("TXtfWdscD8mvumh8SzhXg8zQvtg5biB7jS")!
        expect(Array(sha256(sha256(Array(wrong[..<21])))[..<4]) != Array(wrong[21...]))
    }
    await test("BNB Smart Chain and Ethereum: the EIP-55 sum") {
        equal(hex(keccak256([])), "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470", "Keccak itself")
        equal(eip55("0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"), "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "the example of the standard")
        for network in ["BNB Smart Chain", "Ethereum"] { equal(eip55(address(network).lowercased()), address(network), network) }
    }
    await test("Solana: exactly 32 bytes in Base58") {
        equal(base58(address("Solana"))?.count, 32)
    }
    await test("TON: base64url, the kind of the address and the CRC16 sum") {
        let text = address("TON")
        expect(!text.contains("+") && !text.contains("/") && !text.contains("="))
        let bytes = Data(base64Encoded: text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")).map(Array.init) ?? []
        equal(bytes.count, 36)
        guard bytes.count == 36 else { return }
        equal(bytes[0], 0x51); equal(bytes[1], 0x00)
        equal(crc16(Array("123456789".utf8)), 0x31C3, "the example of the standard")
        equal(crc16(Array(bytes[..<34])), UInt16(bytes[34]) << 8 | UInt16(bytes[35]))
    }
    await test("the QR code of every network is read from a picture of its sheet, in every theme") {
        let settings = Settings(defaults: UserDefaults(suiteName: "com.ofkarat.tandemsound.tests.qr")!)
        for theme in AppTheme.allCases {
            settings.theme = theme
            for network in SupportNetwork.all {
                guard let picture = picture(Themed(settings: settings) { SupportSheet(network: network) {} }) else { return expect(false, "no picture") }
                equal(try qrCodes(picture), [network.address], "\(network.name), \(theme.rawValue)")
            }
            // The page itself and the list have no code.
            for view in [AnyView(SupportPage(settings: settings).frame(width: 560)), AnyView(SupportSheet {})] {
                guard let picture = picture(Themed(settings: settings) { view }) else { return expect(false, "no picture") }
                equal(try qrCodes(picture), [], theme.rawValue)
            }
        }
    }
    await test("the sheets of the support fit on a small display in all 40 languages") {
        let settings = Settings(defaults: UserDefaults(suiteName: "com.ofkarat.tandemsound.tests.qr")!)
        defer { settings.language = .system }
        for language in AppLanguage.all {
            settings.language = language
            for network in [nil] + SupportNetwork.all.map(Optional.init) {
                let height = NSHostingView(rootView: Themed(settings: settings) { SupportSheet(network: network) {} }).fittingSize.height
                expect(height <= 600, "\(language.rawValue), \(network?.name ?? "the list"): \(height)")
            }
        }
    }
}

@MainActor private func picture<Content: View>(_ content: Content) -> CGImage? {
    let view = NSHostingView(rootView: content)
    view.frame.size = view.fittingSize
    let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: picture)
    return picture.cgImage
}

func qrCodes(_ image: CGImage) throws -> Set<String> {
    let request = VNDetectBarcodesRequest()
    request.symbologies = [.qr]
    try VNImageRequestHandler(cgImage: image).perform([request])
    return Set((request.results ?? []).compactMap(\.payloadStringValue))
}

// MARK: - Sums

private func sha256(_ bytes: [UInt8]) -> [UInt8] { Array(SHA256.hash(data: bytes)) }
/// CRC-16/XMODEM.
private func crc16(_ bytes: [UInt8]) -> UInt16 {
    bytes.reduce(0) { sum, byte in
        (0..<8).reduce(sum ^ UInt16(byte) << 8) { value, _ in value & 0x8000 != 0 ? value << 1 ^ 0x1021 : value << 1 }
    }
}
private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

/// An address of the "bc1q…" kind with a correct sum.
private func isBech32(_ text: String) -> Bool {
    let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l")
    let letters = text.dropFirst(3).compactMap { alphabet.firstIndex(of: $0) }
    guard text.hasPrefix("bc1q"), text.count == 42, letters.count == 39 else { return false }
    let turns = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3]
    // "bc", as the standard spreads it out
    let sum = ([3, 3, 0, 2, 3] + letters).reduce(1) { (sum: Int, letter: Int) -> Int in
        let top = sum >> 25
        return turns.indices.reduce((sum & 0x1ffffff) << 5 ^ letter) { top >> $1 & 1 == 1 ? $0 ^ turns[$1] : $0 }
    }
    return sum == 1
}

private func base58(_ text: String) -> [UInt8]? {
    let alphabet = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz")
    var bytes: [UInt8] = []
    for letter in text {
        guard var carry = alphabet.firstIndex(of: letter) else { return nil }
        for index in bytes.indices.reversed() {
            carry += Int(bytes[index]) * 58
            bytes[index] = UInt8(carry & 255)
            carry >>= 8
        }
        while carry > 0 { bytes.insert(UInt8(carry & 255), at: 0); carry >>= 8 }
    }
    return Array(repeating: 0, count: text.prefix { $0 == "1" }.count) + bytes
}

/// A letter of the address is a capital when the same place of its hash is 8 or more.
private func eip55(_ address: String) -> String {
    let letters = Array(address.lowercased().dropFirst(2))
    let hash = Array(hex(keccak256(Array(String(letters).utf8))))
    return "0x" + String(zip(letters, hash).map { $1.hexDigitValue! >= 8 ? Character($0.uppercased()) : $0 })
}

/// Keccak-256 as Ethereum uses it (the padding differs from SHA-3).
private func keccak256(_ message: [UInt8]) -> [UInt8] {
    let rate = 136
    var state = [UInt64](repeating: 0, count: 25)
    var input = message + [0x01]
    while input.count % rate != 0 { input.append(0) }
    input[input.count - 1] |= 0x80
    for start in stride(from: 0, to: input.count, by: rate) {
        for word in 0..<rate / 8 {
            for byte in 0..<8 { state[word] ^= UInt64(input[start + word * 8 + byte]) << UInt64(8 * byte) }
        }
        permute(&state)
    }
    return (0..<32).map { UInt8(truncatingIfNeeded: state[$0 / 8] >> UInt64(8 * ($0 % 8))) }
}

private func permute(_ a: inout [UInt64]) {
    func turn(_ x: UInt64, _ n: Int) -> UInt64 { n == 0 ? x : x << UInt64(n) | x >> UInt64(64 - n) }
    var register: UInt8 = 1
    for _ in 0..<24 {
        let column = (0..<5).map { (x: Int) -> UInt64 in stride(from: x, to: 25, by: 5).reduce(0) { $0 ^ a[$1] } }
        for x in 0..<5 {
            let mix = column[(x + 4) % 5] ^ turn(column[(x + 1) % 5], 1)
            for y in 0..<5 { a[x + 5 * y] ^= mix }
        }
        var x = 1, y = 0, moving = a[1]
        for step in 0..<24 {
            (x, y) = (y, (2 * x + 3 * y) % 5)
            let next = a[x + 5 * y]
            a[x + 5 * y] = turn(moving, (step + 1) * (step + 2) / 2 % 64)
            moving = next
        }
        for y in 0..<5 {
            let row = (0..<5).map { a[$0 + 5 * y] }
            for x in 0..<5 { a[x + 5 * y] = row[x] ^ (~row[(x + 1) % 5] & row[(x + 2) % 5]) }
        }
        // The round constants come from a shift register.
        for bit in 0..<7 {
            if register & 1 == 1 { a[0] ^= 1 << UInt64((1 << bit) - 1) }
            register = register & 0x80 != 0 ? register << 1 ^ 0x71 : register << 1
        }
    }
}
