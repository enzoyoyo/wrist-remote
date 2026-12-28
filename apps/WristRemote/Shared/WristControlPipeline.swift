import Foundation

/// A short, ordered buffer for a *single* connection and destination. Only
/// unsent input can be combined. A sent command never goes back in this queue.
struct WristControlPipeline {
    struct Route: Equatable {
        let targetID: String
        let direct: Bool
    }

    enum Decision: Equatable {
        case send(WristControlCommand)
        case held
        case busy
        case expired
        case idle
        case obsolete
    }

    enum DispatchReadiness: Equatable {
        case ready
        case obsolete
        case expired
    }

    // Start the first send in the input handler's actor turn when supported.
    // The timestamp still belongs to the gesture, including on older systems.
    @MainActor
    @discardableResult
    static func dispatch(_ operation: @escaping @MainActor @Sendable () async -> Void) -> Task<Void, Never> {
        #if compiler(>=6.2)
        if #available(watchOS 26, iOS 26, macOS 26, *) {
            return Task.immediate(priority: .userInitiated) { @MainActor in await operation() }
        }
        #endif
        return Task(priority: .userInitiated) { @MainActor in await operation() }
    }

    private(set) var route: Route?
    private var sent: [UUID: WristControlCommand.Action] = [:]
    private var pending: [WristControlCommand] = []
    static let pendingLimit = 4

    mutating func reset(to newRoute: Route? = nil) {
        route = newRoute
        sent.removeAll(keepingCapacity: true)
        pending.removeAll(keepingCapacity: true)
    }

    var hasOutstandingInput: Bool { !sent.isEmpty || !pending.isEmpty }

    func owns(_ id: UUID) -> Bool { sent[id] != nil }

    /// An actor hop can outlast the command's lifetime. A stale move must
    /// never trigger the click waiting behind it, even after a delayed reply.
    mutating func prepareForDispatch(_ command: WristControlCommand, now: Int64) -> DispatchReadiness {
        guard sent[command.id] == command.action, command.targetID == route?.targetID else { return .obsolete }
        guard command.isValid(now: now) else {
            reset(to: route)
            return .expired
        }
        return .ready
    }

    mutating func submit(_ command: WristControlCommand, via route: Route) -> Decision {
        guard command.targetID == route.targetID, command.isValid(now: command.issuedAt) else { return .expired }
        if self.route != route { reset(to: route) }
        guard !owns(command.id), !pending.contains(where: { $0.id == command.id }) else { return .obsolete }
        if pending.isEmpty, maySend(command, direct: route.direct) { return start(command) }

        // Never move a later drag ahead of a click, page turn or media key.
        if let previous = pending.last, previous.action == command.action,
           command.action == .pointer || command.action == .scroll {
            var movement = WristPointerBuffer()
            let now = Date(timeIntervalSince1970: Double(command.issuedAt) / 1_000)
            movement.add(x: previous.x, y: previous.y,
                         now: Date(timeIntervalSince1970: Double(previous.issuedAt) / 1_000))
            movement.add(x: command.x, y: command.y, now: now)
            pending.removeLast()
            if let (x, y) = movement.take(now: now) {
                pending.append(.init(id: command.id, targetID: command.targetID, action: command.action,
                                     x: x, y: y, issuedAt: command.issuedAt))
            }
            return .held
        }
        guard pending.count < Self.pendingLimit else { return .busy }
        pending.append(command)
        return .held
    }

    mutating func complete(id: UUID, accepted: Bool, now: Int64) -> Decision {
        guard sent.removeValue(forKey: id) != nil, let route else { return .obsolete }
        // A missing acknowledgement or a rejected move invalidates dependent taps.
        guard accepted else { reset(to: route); return .idle }
        guard let next = pending.first else { return .idle }
        let motionOrClick = [.pointer, .scroll, .click, .secondaryClick].contains(next.action)
        guard next.isValid(now: now), now - next.issuedAt <= (motionOrClick ? 300 : 500) else {
            pending.removeAll()
            return .expired
        }
        guard maySend(next, direct: route.direct) else { return .idle }
        pending.removeFirst()
        return start(next)
    }

    private func maySend(_ command: WristControlCommand, direct: Bool) -> Bool {
        guard sent.values.allSatisfy({ $0 == .pointer }) else { return false }
        return WristControlFlightPolicy.mayStart(
            action: command.action, direct: direct, inFlight: sent.count, clickWaiting: false
        )
    }

    private mutating func start(_ command: WristControlCommand) -> Decision {
        sent[command.id] = command.action
        return .send(command)
    }
}

/// WCSession can deliver a late error after a timeout. Only the first result
/// may unblock a request. Keep the callbacks on the same actor as the caller.
@MainActor
final class WristControlReply {
    private var continuation: CheckedContinuation<WristControlReceipt, Error>?
    private var timeout: Task<Void, Never>?
    private let id: UUID

    init(id: UUID, continuation: CheckedContinuation<WristControlReceipt, Error>,
         deadline: Duration = .seconds(5)) {
        self.id = id
        self.continuation = continuation
        timeout = Task { [self] in
            do { try await Task.sleep(for: deadline) } catch { return }
            resolve(nil)
        }
    }

    func resolve(_ receipt: WristControlReceipt?) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.cancel()
        timeout = nil
        if let receipt, receipt.id == id {
            continuation.resume(returning: receipt)
        } else {
            continuation.resume(throwing: WristDirectBridgeClientError.operationUnconfirmed)
        }
    }
}
