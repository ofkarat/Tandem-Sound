// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A short report at the lower edge of the window and in the panel of the menu bar.
@MainActor
final class Notices: ObservableObject {
    struct Notice: Equatable, Identifiable {
        let id = UUID()
        let text: String
        var isTrouble = false
    }

    @Published private(set) var notice: Notice?
    private var forget: Task<Void, Never>?

    func show(_ text: String, isTrouble: Bool = false) {
        notice = Notice(text: text, isTrouble: isTrouble)
        forget?.cancel()
        forget = Task {
            try? await Task.sleep(nanoseconds: isTrouble ? 9_000_000_000 : 5_000_000_000)
            if !Task.isCancelled { notice = nil }
        }
    }

    func hide() {
        forget?.cancel()
        notice = nil
    }
}
