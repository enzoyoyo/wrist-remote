import Foundation
import WatchConnectivity

/// Capture and the private audio channel are separate dependencies. The
/// session controller still owns start, packet ordering and finalization.
@MainActor
protocol WatchVoiceInput: AnyObject {
    var isRunning: Bool { get }
    func requestPermission() async -> Bool
    func start(onPacket: @escaping (Data) -> Void) throws
    func stop() -> Data?
}

extension WatchAudioCapture: WatchVoiceInput {}

@MainActor
protocol WatchVoiceTransport: AnyObject {
    var isAvailable: Bool { get }
    func sendMessage(_ message: [String: Any], replyHandler: (([String: Any]) -> Void)?,
                     errorHandler: @escaping (Error) -> Void)
    func sendMessageData(_ data: Data, replyHandler: @escaping (Data) -> Void,
                         errorHandler: @escaping (Error) -> Void)
}

@MainActor
final class WatchPhoneVoiceTransport: WatchVoiceTransport {
    private let session: WCSession

    init(session: WCSession) { self.session = session }

    var isAvailable: Bool { session.activationState == .activated && session.isReachable }

    func sendMessage(_ message: [String: Any], replyHandler: (([String: Any]) -> Void)?,
                     errorHandler: @escaping (Error) -> Void) {
        session.sendMessage(message, replyHandler: replyHandler, errorHandler: errorHandler)
    }

    func sendMessageData(_ data: Data, replyHandler: @escaping (Data) -> Void,
                         errorHandler: @escaping (Error) -> Void) {
        session.sendMessageData(data, replyHandler: replyHandler, errorHandler: errorHandler)
    }
}
