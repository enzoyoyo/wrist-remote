import XCTest
@testable import WristRemote

final class WristPracticeTests: XCTestCase {
    func testPracticeHistoryRecordsExactlyOneEntryPerResolvedGestureAndResets() {
        var history = WristPracticeHistory()
        XCTAssertEqual(history.summary, "等待试按")
        for action in WristPracticeHistory.Trigger.allCases {
            history.record(action)
            XCTAssertEqual(history.last, action)
        }
        XCTAssertEqual(history.count, 3)
        XCTAssertEqual(history.practiced.count, 3)
        history.record(.doubleClick)
        XCTAssertEqual(history.summary, "双击 · 第 4 次")
        XCTAssertEqual(history.practiced.count, 3)
        history = .init()
        XCTAssertTrue(history.practiced.isEmpty)
        XCTAssertEqual(history.count, 0)
        XCTAssertNil(history.last)
    }
}

final class WristWatchReturnCheckTests: XCTestCase {
    func testReceiptMustComeBackOnTheNextRequestInThisSession() {
        var a = WristWatchReturnCheck()
        var b = WristWatchReturnCheck()
        let now = ContinuousClock.now
        let first = a.issue(previous: nil, now: now)
        XCTAssertFalse(first.returned)
        XCTAssertTrue(WristBridgeWireMessage.isValidProbeID(first.id))
        XCTAssertFalse(b.issue(previous: first.id, now: now).returned)
        let second = a.issue(previous: first.id, now: now + .seconds(3))
        XCTAssertTrue(second.returned)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertFalse(a.issue(previous: first.id, now: now + .seconds(4)).returned)
    }

    func testDelayedOrInvalidReceiptsDoNotShowALiveConnection() {
        var check = WristWatchReturnCheck()
        let time = ContinuousClock.now
        let first = check.issue(previous: "bad value", now: time)
        XCTAssertFalse(first.returned)
        let second = check.issue(previous: first.id, now: time + .seconds(13))
        XCTAssertFalse(second.returned)
        XCTAssertFalse(check.issue(previous: second.id, now: time).returned)
    }

    func testRoundTripUsesMillisecondsWithNoEmptyOrNegativeDisplay() {
        XCTAssertEqual(WristLinkTiming.milliseconds(.microseconds(50)), 1)
        XCTAssertEqual(WristLinkTiming.milliseconds(.milliseconds(284)), 284)
        XCTAssertEqual(WristLinkTiming.milliseconds(.milliseconds(1289)), 1289)
        XCTAssertEqual(WristLinkTiming.milliseconds(.seconds(-1)), 1)
    }
}

final class WristWatchDiscoveryTests: XCTestCase {
    private let mac = WristControlTarget(id: "mac", name: "Mac", kind: .mac, detail: "", actions: [.click])

    private func message(_ targets: [WristControlTarget], receipt: String,
                         confirmed: Bool = false) throws -> [String: Any] {
        ["targets": try JSONEncoder().encode(targets), "watchReceipt": receipt, "watchReturnConfirmed": confirmed]
    }

    func testStatusDeadlineDoesNotDependOnWhenTheTimeoutTaskStarts() {
        let start = ContinuousClock.now
        for live in [false, true] {
            var handshake = WatchRemoteStatusHandshake()
            let interval = WatchConnectivityRecoveryPolicy.statusReplyTimeout(keepingLiveRoute: live)
            let query = WristWatchQuery(timeout: interval, now: start)
            let id = handshake.begin(requestID: query.id)
            let limit = start + (live ? Duration.seconds(6) : .seconds(13))
            XCTAssertEqual(query.deadline, limit)
            XCTAssertEqual(query.state(pendingID: id, now: start), .current)
            XCTAssertEqual(query.state(pendingID: id, now: limit - .nanoseconds(1)), .current)
            for late in [limit, limit + .milliseconds(100), start - .nanoseconds(1)] {
                XCTAssertEqual(query.state(pendingID: handshake.pendingRequestID, now: late), .expired)
            }
            let replacement = handshake.begin()
            XCTAssertEqual(query.state(pendingID: replacement, now: start), .superseded)
            XCTAssertEqual(query.state(pendingID: replacement, now: limit), .superseded)
            handshake.invalidate()
            XCTAssertEqual(query.state(pendingID: handshake.pendingRequestID, now: limit), .superseded)
        }
    }

    func testLateDeviceListCannotRestoreTargetsOrEchoItsReceipt() throws {
        let start = ContinuousClock.now
        var watch = WristWatchDiscovery()
        let request = watch.request(now: start)
        let reply = try WristWatchDiscovery.Reply(message([mac], receipt: UUID().uuidString, confirmed: true))
        let id = request.query.id
        let deadline = start + .milliseconds(2_800)
        let valid = try XCTUnwrap(request.checkedReply(reply, pendingID: id, now: deadline - .milliseconds(1)))
        XCTAssertEqual(valid.targets, [mac])
        XCTAssertTrue(valid.confirmed)
        for now in [deadline, deadline + .seconds(2)] {
            let expired = try XCTUnwrap(request.checkedReply(reply, pendingID: id, now: now))
            XCTAssertTrue(expired.targets.isEmpty)
            XCTAssertFalse(expired.confirmed)
            XCTAssertNil(expired.receipt)
            XCTAssertFalse(watch.receive(expired, for: request, now: now))
            XCTAssertNil(watch.request(now: now).message["watchReceipt"])
        }
        let current = watch.request(now: deadline)
        XCTAssertNil(request.checkedReply(reply, pendingID: current.query.id, now: deadline))
        XCTAssertNil(request.checkedReply(reply, pendingID: nil, now: start))
        XCTAssertEqual(current.checkedReply(reply, pendingID: current.query.id, now: deadline)?.targets, [mac])
    }

    func testShortWakeEchoesExactlyOnceAndSendsNoInput() throws {
        var bridge = WristWatchReturnCheck()
        var watch = WristWatchDiscovery()
        let start = ContinuousClock.now
        for round in 0..<5 {
            let now = start + .milliseconds(100 * round)
            let request = watch.request(now: now)
            let fields = request.message
            XCTAssertEqual(WatchRemoteProtocol.kind(from: fields), .controlTargetList)
            XCTAssertEqual(fields.count, round == 0 ? 2 : 3)
            let issued = bridge.issue(previous: fields["watchReceipt"] as? String, now: now)
            XCTAssertEqual(issued.returned, round > 0)
            let reply = try WristWatchDiscovery.Reply(message([mac], receipt: issued.id, confirmed: issued.returned))
            XCTAssertEqual(reply.confirmed, round > 0)
            XCTAssertEqual(watch.receive(reply, for: request, now: now), round == 0)
        }
    }

    func testMalformedOversizedAndAmbiguousRepliesNeverProduceEchoOrConfirmation() throws {
        let valid = UUID().uuidString
        let messages: [[String: Any]] = [
            [:], ["targets": Data(repeating: 32, count: 65_537), "watchReceipt": valid],
            ["targets": Data("bad".utf8), "watchReceipt": valid],
            try message([], receipt: valid, confirmed: true),
            try message([mac, mac], receipt: valid, confirmed: true),
            try message([mac], receipt: "invalid", confirmed: true)
        ]
        var watch = WristWatchDiscovery()
        for fields in messages {
            let request = watch.request()
            let reply = WristWatchDiscovery.Reply(fields)
            XCTAssertFalse(reply.confirmed)
            XCTAssertFalse(watch.receive(reply, for: request))
            XCTAssertNil(watch.request().message["watchReceipt"])
        }
    }

    func testConsumedOrStaleReceiptNeverReturnsAfterRouteChange() throws {
        var watch = WristWatchDiscovery()
        let id = UUID().uuidString
        let reply = try WristWatchDiscovery.Reply(message([mac], receipt: id))
        let now = ContinuousClock.now
        let first = watch.request(now: now)
        XCTAssertTrue(watch.receive(reply, for: first, now: now))
        let second = watch.request(now: now + .seconds(1))
        XCTAssertEqual(second.message["watchReceipt"] as? String, id)
        XCTAssertFalse(watch.receive(reply, for: second))
        XCTAssertNil(watch.request().message["watchReceipt"])
        for invalid in [now - .seconds(1), now + .seconds(13)] {
            XCTAssertTrue(watch.receive(reply, for: first, now: now))
            XCTAssertNil(watch.request(now: invalid).message["watchReceipt"])
        }
        XCTAssertTrue(watch.receive(reply, for: first, now: now))
        watch = WristWatchDiscovery()
        XCTAssertNil(watch.request().message["watchReceipt"])
    }

    func testOlderBridgeStillOffersTargetsWithoutFabricatingConfirmation() throws {
        let old: [String: Any] = ["targets": try JSONEncoder().encode([mac])]
        let reply = WristWatchDiscovery.Reply(old)
        var watch = WristWatchDiscovery()
        let request = watch.request()
        XCTAssertEqual(reply.targets, [mac])
        XCTAssertNil(reply.receipt)
        XCTAssertFalse(reply.confirmed)
        XCTAssertFalse(watch.receive(reply, for: request))
    }
}
