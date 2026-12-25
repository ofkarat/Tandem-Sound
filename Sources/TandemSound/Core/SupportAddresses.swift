// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The developer's addresses for the "Support" page, one record for each network. They are kept here only and never loaded
/// from the network. The tests check them character by character and by their checksums.
struct SupportNetwork: Identifiable {
    /// As it stands in the list, with its standard.
    let name: String
    /// As it stands in the warning.
    let shortName: String
    let coins: [String]
    let address: String
    /// The key of one more sentence under the address.
    var note: String?
    /// Two networks may have the same address.
    var id: String { name }

    static let all = [
        SupportNetwork(name: "TRON (TRC-20)", shortName: "TRON", coins: ["USDT"], address: "TXtfWdscD8mvumh8SzhXg8zQvtg5biB7jR"),
        SupportNetwork(name: "BNB Smart Chain (BEP-20)", shortName: "BNB Smart Chain", coins: ["BNB", "USDT", "USDC"], address: "0x7377C8F47a56203Da955e5f089F87524CCDE9479"),
        SupportNetwork(name: "Ethereum (ERC-20)", shortName: "Ethereum", coins: ["ETH", "USDT", "USDC"], address: "0x7377C8F47a56203Da955e5f089F87524CCDE9479"),
        SupportNetwork(name: "Bitcoin", shortName: "Bitcoin", coins: ["BTC"], address: "bc1qpf6652uylwk0uxdnpel9dv8mfka5kmygxsgz7a"),
        SupportNetwork(name: "Solana (SPL)", shortName: "Solana", coins: ["SOL", "USDC", "USDT"], address: "BLSXYZVqeC4nM7Wr4wiaKUnCPbZqSo7PooWaiLE8pbJC"),
        SupportNetwork(name: "TON", shortName: "TON", coins: ["GRAM", "USDT"], address: "UQAh6CJCNZZ-1WiuQBYbqWzjlsU2wlkD-NPeQn6f_TdBQ2_Q",
                       note: "GRAM used to be called TON. No comment (memo) is needed."),
    ]
}
