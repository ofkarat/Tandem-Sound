// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A clock the tests turn by hand.
final class FakeClock {
    var now = Date(timeIntervalSinceReferenceDate: 820_000_000)
    func run(_ seconds: TimeInterval) { now += seconds }
}

/// Waits until something becomes true, two seconds at most.
@MainActor func until(_ seconds: Int = 2, _ condition: () -> Bool) async -> Bool {
    for _ in 0..<seconds * 200 {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    return condition()
}
