import Foundation

/// A callback and its timeout may both be waiting when the Watch resumes.
/// Compare the original deadline even if the callback runs first.
struct WristWatchQuery: Sendable {
    enum State { case current, expired, superseded }

    let id = UUID()
    let started: ContinuousClock.Instant
    let deadline: ContinuousClock.Instant

    init(timeout: Duration, now: ContinuousClock.Instant = .now) {
        started = now
        deadline = now + timeout
    }

    func state(pendingID: UUID?, now: ContinuousClock.Instant = .now) -> State {
        guard pendingID == id else { return .superseded }
        return now >= started && now < deadline ? .current : .expired
    }
}

/// One read-only exchange between a foreground Watch and its companion.
/// The first valid Mac reply gets a single, immediate echo so a short wrist
/// raise is enough. Later requests carry the receipt at the normal cadence.
struct WristWatchDiscovery {
    struct Request: Sendable {
        let query: WristWatchQuery
        fileprivate let previous: String?

        /// A timed-out request clears the visible list. An unrelated request
        /// must not replace the current list or cancel its timeout.
        func checkedReply(_ reply: Reply, pendingID: UUID?, now: ContinuousClock.Instant = .now) -> Reply? {
            switch query.state(pendingID: pendingID, now: now) {
            case .superseded: return nil
            case .expired: return Reply([:])
            case .current: return reply
            }
        }

        var message: [String: Any] {
            var fields: [String: Any] = [
                WatchRemoteProtocol.Key.protocolVersion.rawValue: WatchRemoteProtocol.version,
                WatchRemoteProtocol.Key.kind.rawValue: WatchRemoteProtocol.Kind.controlTargetList.rawValue
            ]
            if let previous { fields["watchReceipt"] = previous }
            return fields
        }
    }

    struct Reply: Sendable {
        let targets: [WristControlTarget]
        let receipt: String?
        let confirmed: Bool
        var reachedMac: Bool { targets.contains { $0.id == "mac" && $0.kind == .mac } }

        init(_ message: [String: Any]) {
            if let data = message["targets"] as? Data, data.count <= 64 * 1024,
               let decoded = try? JSONDecoder().decode([WristControlTarget].self, from: data) {
                targets = WristControlTarget.catalog(decoded)
            } else {
                targets = []
            }
            let candidate = message["watchReceipt"] as? String
            let valid = targets.contains { $0.id == "mac" && $0.kind == .mac }
                && WristBridgeWireMessage.isValidProbeID(candidate)
            receipt = valid ? candidate : nil
            confirmed = valid && message["watchReturnConfirmed"] as? Bool == true
        }
    }

    private var pending: (value: String, time: ContinuousClock.Instant)?

    mutating func request(now: ContinuousClock.Instant = .now) -> Request {
        let query = WristWatchQuery(timeout: .milliseconds(2_800), now: now)
        defer { pending = nil }
        guard let pending, now >= pending.time,
              now - pending.time <= WristWatchReturnCheck.lifetime else {
            return Request(query: query, previous: nil)
        }
        return Request(query: query, previous: pending.value)
    }

    /// Called only after the owner has matched the in-flight query and route.
    mutating func receive(_ reply: Reply, for request: Request, now: ContinuousClock.Instant = .now) -> Bool {
        guard let receipt = reply.receipt, receipt != request.previous else {
            pending = nil
            return false
        }
        pending = (receipt, now)
        return request.previous == nil
    }
}
