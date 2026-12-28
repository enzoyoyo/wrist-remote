import Foundation

/// Only advertise enabled gestures. Shortcuts, application identifiers and
/// keyboard text never need to cross WatchConnectivity for a button press.
struct WristButtonCapabilities: Codable, Equatable, Sendable {
    typealias Trigger = WristInternetRelayButtonTrigger
    let revision: Int
    private let enabled: [String: [Trigger]]

    init?(profile: WatchActionProfileWire) {
        guard let normalized = try? profile.validatedAndNormalized() else { return nil }
        revision = normalized.revision
        enabled = Dictionary(uniqueKeysWithValues: WatchRemoteCommand.allCases.map { command in
            let bindings = normalized.bindings[command.wireButtonID] ?? [:]
            return (command.wireButtonID, Trigger.allCases.filter { trigger in
                guard let binding = bindings[trigger.rawValue] else { return false }
                return binding.action != .disabled
            })
        })
    }

    func triggers(for command: WatchRemoteCommand) -> Set<Trigger> {
        Set(enabled[command.wireButtonID] ?? [])
    }

    func isValid(for revision: Int?) -> Bool {
        self.revision >= 0 && self.revision == revision
            && Set(enabled.keys) == Set(WatchActionProfileWire.buttonIDs)
            && enabled.values.allSatisfy { $0.count <= Trigger.allCases.count && Set($0).count == $0.count }
    }
}

/// Resolve gestures on the device receiving the touch. A delayed Watch
/// release can no longer turn a tap into a long press on the Mac.
struct WristButtonCommit: Codable, Equatable, Sendable {
    let id: UUID
    let command: WatchRemoteCommand
    let trigger: WristInternetRelayButtonTrigger
    let revision: Int
    let issuedAt: Int64

    func isValid(for capabilities: WristButtonCapabilities, now: Int64) -> Bool {
        issuedAt > 0 && issuedAt <= now && now - issuedAt <= 1_500
            && capabilities.isValid(for: revision)
            && capabilities.triggers(for: command).contains(trigger)
    }

    func message() throws -> [String: Any] {
        [
            WatchRemoteProtocol.Key.protocolVersion.rawValue: WatchRemoteProtocol.version,
            WatchRemoteProtocol.Key.kind.rawValue: WatchRemoteProtocol.Kind.buttonCommit.rawValue,
            WatchRemoteProtocol.Key.buttonCommit.rawValue: try JSONEncoder().encode(self),
        ]
    }

    static func decode(_ message: [String: Any]) -> Self? {
        guard WatchRemoteProtocol.kind(from: message) == .buttonCommit,
              let data = message[WatchRemoteProtocol.Key.buttonCommit.rawValue] as? Data,
              data.count <= 512 else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

/// Retain a request through the entire Mac acceptance interval, including its
/// last millisecond. Moving the clock backwards must not reopen a request.
struct WristButtonRequestHistory {
    static let capacity = 256
    private var seen: [UUID: Int64] = [:]

    mutating func insert(_ id: UUID, now: Int64) -> Bool {
        guard now > 0 else { return false }
        seen = seen.filter {
            now < $0.value || now - $0.value <= WristDirectBridgeProtocol.buttonCommitLifetimeMilliseconds
        }
        guard seen[id] == nil, seen.count < Self.capacity else { return false }
        seen[id] = now
        return true
    }
}
