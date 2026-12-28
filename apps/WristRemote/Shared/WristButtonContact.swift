import Foundation

/// Captures physical contact edges, independently of a button's animation or
/// rendering cadence. The gesture resolver owns all timing and mapping decisions.
struct WristButtonContact {
    enum Event: Equatable { case pressed, released, cancelled }
    private enum Phase { case idle, pressed, ignored }

    private var phase: Phase = .idle
    private(set) var generation: UInt64 = 0
    var isPressed: Bool { phase == .pressed }
    var hasContact: Bool { phase != .idle }

    /// The smallest button is 43 points wide. Sliding out cancels the key
    /// for the rest of that contact, even if the finger comes back.
    private func valid(_ enabled: Bool, _ travel: Double) -> Bool {
        enabled && travel.isFinite && (0...20).contains(travel)
    }

    mutating func update(enabled: Bool, travel: Double) -> Event? {
        if phase == .idle {
            generation &+= 1
            phase = valid(enabled, travel) ? .pressed : .ignored
            return isPressed ? .pressed : nil
        }
        guard isPressed, !valid(enabled, travel) else { return nil }
        phase = .ignored
        return .cancelled
    }

    mutating func end(enabled: Bool, travel: Double) -> Event? {
        defer { phase = .idle }
        guard isPressed else { return nil }
        return valid(enabled, travel) ? .released : .cancelled
    }

    /// A deferred recognizer cancellation must never clear the next tap.
    mutating func interrupt(generation expected: UInt64) -> Event? {
        guard generation == expected else { return nil }
        return end(enabled: false, travel: 0)
    }
}
