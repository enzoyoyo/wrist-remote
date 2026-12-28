import Foundation

/// The list attached to a status reply may predate a change on the TV or
/// reader. Ask for a snapshot using the existing authenticated liveness wire
/// message, independently of the connection-health probe and its timeout.
@MainActor
final class WristControlTargetProbe {
    private struct Request {
        let id: String
        let generation: Int
        let watch: Bool
        let previous: String?
        let completion: CheckedContinuation<Reply, Never>
    }
    private var pending: Request?
    private var expiry: Task<Void, Never>?
    private let deadline: Duration

    init(deadline: Duration = .milliseconds(1_500)) { self.deadline = deadline }

    struct Reply {
        let targets: [WristControlTarget]
        let watchReceipt: String?
        let watchReturnConfirmed: Bool
        static let empty = Reply(targets: [], watchReceipt: nil, watchReturnConfirmed: false)
    }

    func request(generation: Int, send: (WristBridgeWireMessage) -> Void) async -> [WristControlTarget] {
        await requestReply(generation: generation, send: send).targets
    }

    func requestReply(generation: Int, watch: Bool = false, previous: String? = nil,
                      send: (WristBridgeWireMessage) -> Void) async -> Reply {
        cancel()
        let id = UUID().uuidString
        return await withCheckedContinuation { continuation in
            let echo = watch && WristBridgeWireMessage.isValidProbeID(previous) ? previous : nil
            pending = .init(id: id, generation: generation, watch: watch, previous: echo,
                            completion: continuation)
            expiry = Task { @MainActor [weak self, deadline] in
                do { try await Task.sleep(for: deadline) } catch { return }
                guard let self, self.pending?.id == id else { return }
                self.cancel()
            }
            var probe = WristBridgeWireMessage(type: "livenessProbe", probeID: id)
            if watch {
                probe.inputSource = WristBridgeWireMessage.appleWatchInputSource
                probe.requestID = echo
            }
            send(probe)
        }
    }

    func receive(_ message: WristBridgeWireMessage, generation: Int) {
        guard let pending, generation == pending.generation, message.type == "livenessAck",
              message.probeID == pending.id else { return }
        let targets = WristControlTarget.catalog(message.controlTargets ?? [])
        let valid = pending.watch && targets.contains { $0.kind == .mac && $0.id == "mac" }
            && WristBridgeWireMessage.isValidProbeID(message.requestID)
            && message.requestID != pending.previous
        let confirmed = valid && pending.previous != nil && message.watchReturnConfirmed == true
        finish(.init(targets: targets, watchReceipt: valid ? message.requestID : nil,
                     watchReturnConfirmed: confirmed))
    }

    func cancel() { finish(.empty) }

    private func finish(_ reply: Reply) {
        let active = pending
        pending = nil
        expiry?.cancel()
        expiry = nil
        active?.completion.resume(returning: reply)
    }
}
