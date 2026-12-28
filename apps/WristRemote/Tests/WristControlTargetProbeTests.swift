#if os(iOS)
import XCTest
@testable import WristRemote

@MainActor
final class WristControlTargetProbeTests: XCTestCase {
    private let target = WristControlTarget(id: "mac", name: "Mac", kind: .mac, detail: "", actions: [.click])

    func testWatchEchoTravelsOnlyWithItsOwnValidMacReply() async {
        let probe = WristControlTargetProbe()
        let previous = UUID().uuidString
        let next = UUID().uuidString
        let result = await probe.requestReply(generation: 1, watch: true, previous: previous) { message in
            XCTAssertEqual(message.inputSource, WristBridgeWireMessage.appleWatchInputSource)
            XCTAssertEqual(message.requestID, previous)
            XCTAssertNil(message.command)
            XCTAssertNil(message.controlCommand)
            probe.receive(.init(type: "livenessAck", requestID: next, probeID: message.probeID,
                                controlTargets: [target]), generation: 1)
        }
        XCTAssertEqual(result.watchReceipt, next)
        XCTAssertEqual(result.targets, [target])
        let invalid = await probe.requestReply(generation: 2, watch: true, previous: "bad") { message in
            XCTAssertNil(message.requestID)
            probe.receive(.init(type: "livenessAck", requestID: next, probeID: message.probeID,
                                controlTargets: []), generation: 2)
        }
        XCTAssertNil(invalid.watchReceipt)
    }

    func testOnlyTheBridgeCanConfirmANewReturnForThisWatchRequest() async {
        let probe = WristControlTargetProbe()
        let previous = UUID().uuidString
        let fresh = UUID().uuidString
        for (watch, echo, receipt, ack, expected) in [
            (true, previous as String?, fresh, true as Bool?, true),
            (false, previous, fresh, true, false),
            (true, nil, fresh, true, false),
            (true, "bad", fresh, true, false),
            (true, previous, previous, true, false),
            (true, previous, "bad", true, false),
            (true, previous, fresh, nil, false),
            (true, previous, fresh, false, false)
        ] {
            let reply = await probe.requestReply(generation: 3, watch: watch, previous: echo) { request in
                probe.receive(.init(type: "livenessAck", requestID: receipt, probeID: request.probeID,
                                    controlTargets: [target], watchReturnConfirmed: ack), generation: 3)
            }
            XCTAssertEqual(reply.watchReturnConfirmed, expected)
            XCTAssertEqual(reply.targets, [target])
            if !watch || receipt == previous { XCTAssertNil(reply.watchReceipt) }
        }
    }

    func testPhoneProbeDoesNotCancelOrClaimAWatchRequest() async {
        let phone = WristControlTargetProbe()
        let watch = WristControlTargetProbe()
        let started = expectation(description: "active watch")
        var ticket: String?
        let task = Task { @MainActor in
            await watch.requestReply(generation: 1, watch: true) { msg in
                ticket = msg.probeID
                started.fulfill()
            }
        }
        await fulfillment(of: [started], timeout: 1)
        let result = await phone.request(generation: 1) { msg in
            XCTAssertNil(msg.inputSource)
            XCTAssertNil(msg.requestID)
            let receipt = WristBridgeWireMessage(type: "livenessAck", probeID: msg.probeID, controlTargets: [target])
            watch.receive(receipt, generation: 1)
            phone.receive(receipt, generation: 1)
        }
        XCTAssertEqual(result, [target])
        let nonce = UUID().uuidString
        watch.receive(.init(type: "livenessAck", requestID: nonce, probeID: ticket, controlTargets: [target]),
                      generation: 1)
        let reply = await task.value
        XCTAssertEqual(reply.watchReceipt, nonce)
    }

    func testOnlyMatchingMessageAndConnectionMayCompleteARequest() async {
        let probe = WristControlTargetProbe()
        let targets = await probe.request(generation: 4) { message in
            XCTAssertEqual(message.type, "livenessProbe")
            XCTAssertTrue(WristBridgeWireMessage.isValidProbeID(message.probeID))
            probe.receive(.init(type: "livenessAck", probeID: UUID().uuidString), generation: 4)
            probe.receive(.init(type: "controlResult", probeID: message.probeID), generation: 4)
            probe.receive(.init(type: "livenessAck", probeID: message.probeID), generation: 3)
            probe.receive(.init(type: "livenessAck", probeID: message.probeID, controlTargets: [target]), generation: 4)
            probe.receive(.init(type: "livenessAck", probeID: message.probeID), generation: 4)
        }
        XCTAssertEqual(targets, [target])
    }

    func testNoReplyCancellationAndAmbiguousDestinationsClearOldButtons() async {
        let probe = WristControlTargetProbe(deadline: .milliseconds(25))
        let timedOut = await probe.request(generation: 1) { _ in }
        XCTAssertEqual(timedOut, [])
        let cancelled = await probe.request(generation: 1) { _ in probe.cancel() }
        XCTAssertEqual(cancelled, [])
        let invalid = await probe.request(generation: 2) { request in
            probe.receive(.init(type: "livenessAck", probeID: request.probeID,
                                controlTargets: [target, target]), generation: 2)
        }
        XCTAssertTrue(invalid.isEmpty)
    }

    func testNewRequestSupersedesOldOneWithoutReusingALateReply() async {
        let probe = WristControlTargetProbe()
        let started = expectation(description: "first request")
        var oldID: String?
        let first = Task { @MainActor in
            await probe.request(generation: 2) {
                oldID = $0.probeID
                started.fulfill()
            }
        }
        await fulfillment(of: [started], timeout: 1)
        let current = await probe.request(generation: 2) { message in
            probe.receive(.init(type: "livenessAck", probeID: oldID), generation: 2)
            probe.receive(.init(type: "livenessAck", probeID: message.probeID,
                                controlTargets: [target]), generation: 2)
        }
        let stale = await first.value
        XCTAssertTrue(stale.isEmpty)
        XCTAssertEqual(current, [target])
    }
}
#endif
