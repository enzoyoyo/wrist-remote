#if DEBUG && targetEnvironment(simulator)
import Foundation

/// The simulator sends one synthetic PCM packet plus a padded tail through
/// the real capture mailbox, encoder, acknowledgement tracker and stop logic.
/// No permission request, device connection, recording or transcript is made.
@MainActor
final class WatchVoiceFixture: WatchVoiceInput, WatchVoiceTransport {
    var onOutcome: ((WatchVoiceOutcome) -> Void)?
    var onRelease: (() -> Void)?
    var onConnectionChange: ((Bool) -> Void)?
    private var interruptPermission = ProcessInfo.processInfo.arguments.contains("--interrupt-first-permission")
    private var gate = WatchRemoteAudioStreamGate()
    private var expectedIntent: WatchVoiceIntent?
    private var rejectFirstTail = ProcessInfo.processInfo.arguments.contains("--reject-first-tail")
    private(set) var isRunning = false
    let isAvailable = true
    private let packet = Data(repeating: 0, count: WatchRemoteProtocol.audioPacketSampleCount * 2)

    func requestPermission() async -> Bool {
        if interruptPermission {
            interruptPermission = false
            onConnectionChange?(false)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                self?.onConnectionChange?(true)
            }
        }
        return true
    }

    func start(onPacket: @escaping (Data) -> Void) throws {
        guard !isRunning else { throw WatchAudioCapture.CaptureError.inputUnavailable }
        isRunning = true
        onPacket(packet)
    }

    func stop() -> Data? {
        guard isRunning else { return nil }
        isRunning = false
        return packet
    }

    func sendMessage(_ message: [String: Any], replyHandler: (([String: Any]) -> Void)?,
                     errorHandler: @escaping (Error) -> Void) {
        guard let kind = WatchRemoteProtocol.kind(from: message),
              let event = WatchRemoteProtocol.voiceEvent(from: message, kind: kind) else {
            errorHandler(CocoaError(.coderReadCorrupt))
            return
        }
        switch kind {
        case .voiceStart:
            guard [.recording, .wirelessMicrophone, .foregroundDictation].contains(event.intent),
                  expectedIntent == nil else { replyHandler?([:]); return }
            expectedIntent = event.intent
            gate.start(streamID: event.streamID, profileRevision: event.profileRevision)
            replyHandler?(WatchRemoteProtocol.voiceStartReply(accepted: true, streamID: event.streamID,
                profileRevision: event.profileRevision, intent: event.intent) ?? [:])
        case .voiceStop, .voiceCancel:
            let complete = event.finalSequence == 1 && gate.contiguousThrough == 1
            guard expectedIntent == event.intent,
                  gate.stop(streamID: event.streamID, profileRevision: event.profileRevision) else { return }
            expectedIntent = nil
            onRelease?()
            guard kind == .voiceStop else { return }
            let detail = event.intent == .recording ? "模拟录音已确认" : "模拟无线麦已结束"
            let result = WatchVoiceOutcome(sessionID: event.streamID.uuidString, intent: event.intent,
                threadID: nil, kind: complete ? .delivered : .failed, text: nil,
                detail: complete ? detail : "尾包不完整", localeIdentifier: "zh-CN")
            guard let wire = WatchRemoteProtocol.voiceOutcomeMessage(result),
                  let decoded = WatchRemoteProtocol.voiceOutcome(from: wire) else { return }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                self?.onOutcome?(decoded)
            }
        default: errorHandler(CocoaError(.coderReadCorrupt))
        }
    }

    func sendMessageData(_ data: Data, replyHandler: @escaping (Data) -> Void,
                         errorHandler: @escaping (Error) -> Void) {
        guard let packet = WatchRemoteProtocol.audioEnvelope(from: data) else {
            errorHandler(CocoaError(.coderReadCorrupt))
            return
        }
        let reject = rejectFirstTail && packet.sequence == 1
        if reject { rejectFirstTail = false }
        let accepted = !reject && gate.insert(packet).accepted
        let reply = WatchRemoteProtocol.audioAckData(streamID: packet.streamID,
            profileRevision: packet.profileRevision, sequence: packet.sequence, accepted: accepted,
            contiguousThrough: gate.contiguousThrough)
        replyHandler(reply ?? Data())
    }
}
#endif
