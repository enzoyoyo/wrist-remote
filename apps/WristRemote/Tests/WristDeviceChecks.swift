#if (os(iOS) || os(watchOS)) && !targetEnvironment(simulator)
import XCTest
#if os(watchOS)
import WatchKit
@testable import WristRemoteWatchApp
#else
import UIKit
@testable import WristRemote
#endif

/// Hosted checks use an in-memory receiver. No pairing, keystrokes, microphone or network.
@MainActor
final class WristDeviceChecks: XCTestCase {
    typealias Trigger = WristInternetRelayButtonTrigger

    func testInstalledNameAndScreen() async throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        XCTAssertEqual(info["CFBundleDisplayName"] as? String, "智表")
        let version = try XCTUnwrap(info["CFBundleShortVersionString"] as? String)
        let build = try XCTUnwrap(info["CFBundleVersion"] as? String)
        XCTAssertEqual(WristProductVersion.current, "\(version) (\(build))")
        #if os(watchOS)
        XCTAssertGreaterThan(WKInterfaceDevice.current().screenBounds.width, 150)
        #else
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        XCTAssertGreaterThan(scene.screen.bounds.width, 300)
        #endif
    }

    func testTwelveKeysThreeActionsWithRealTimers() async throws {
        let keys = WatchRemoteCommand.allCases
        let enabled = Set(Trigger.allCases)
        var receipts: [String] = []
        let gestures = WristResolvedButtonGestures { key, trigger, revision in
            XCTAssertEqual(revision, 8)
            receipts.append(key.rawValue + "-" + trigger.rawValue)
        }
        func tap(_ key: WatchRemoteCommand) {
            XCTAssertTrue(gestures.press(key, revision: 8, enabled: enabled))
            gestures.release(key)
        }
        for key in keys { tap(key) }
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(receipts.count, 12)
        for key in keys { tap(key); tap(key) }
        XCTAssertEqual(receipts.count, 24)
        for key in keys { XCTAssertTrue(gestures.press(key, revision: 8, enabled: enabled)) }
        try await Task.sleep(for: .milliseconds(950))
        for key in keys { gestures.release(key) }
        XCTAssertTrue(gestures.isIdle)
        XCTAssertEqual(receipts.count, 36)
        let expected = keys.flatMap { key in enabled.map { key.rawValue + "-" + $0.rawValue } }
        XCTAssertEqual(Set(receipts), Set(expected))
    }

    func testDriftDisconnectAndLateReleaseDoNotDispatch() async throws {
        var contact = WristButtonContact()
        XCTAssertEqual(contact.update(enabled: true, travel: 0), .pressed)
        XCTAssertEqual(contact.update(enabled: true, travel: 24), .cancelled)
        XCTAssertNil(contact.end(enabled: true, travel: 0))
        let gestures = WristResolvedButtonGestures { _, _, _ in XCTFail("Unexpected command") }
        for key in WatchRemoteCommand.allCases {
            XCTAssertTrue(gestures.press(key, revision: 8, enabled: Set(Trigger.allCases)))
            gestures.release(key)
        }
        gestures.reset()
        for key in WatchRemoteCommand.allCases { gestures.release(key) }
        try await Task.sleep(for: .milliseconds(760))
        XCTAssertTrue(gestures.isIdle)
    }

    func testStalledRenderingKeepsTheOriginalHoldAndDropsOldContacts() async {
        var received: [Trigger] = []
        let keys = WristResolvedButtonGestures { _, trigger, _ in received.append(trigger) }
        let all = Set(Trigger.allCases)
        for key in WatchRemoteCommand.allCases {
            XCTAssertTrue(keys.press(key, revision: 4, enabled: all, timestamp: 10))
            keys.release(key, timestamp: 10.82)
            XCTAssertTrue(keys.press(key, revision: 4, enabled: all, timestamp: 11))
            keys.release(key, timestamp: 10.98)
        }
        XCTAssertEqual(received, Array(repeating: .longPress, count: 12))
        XCTAssertTrue(keys.isIdle)
    }

    func testLocalReceiptExpiresAndCannotBeReused() async {
        let start = ContinuousClock.now
        var link = WristWatchReturnCheck()
        let first = link.issue(previous: nil, now: start)
        XCTAssertFalse(first.returned)
        XCTAssertTrue(link.issue(previous: first.id, now: start + .seconds(3)).returned)
        let stale = link.issue(previous: first.id, now: start + .seconds(6))
        XCTAssertFalse(stale.returned)
        XCTAssertFalse(link.issue(previous: stale.id, now: start + .seconds(19)).returned)
    }
}
#endif

#if os(watchOS) && !targetEnvironment(simulator) && WRIST_LIVE_WATCH_CHECK
@preconcurrency import WatchConnectivity

private final class WatchLinkDelegate: NSObject, WCSessionDelegate {
    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {}

    // The production phone also pushes unsolicited status and context
    // updates. Receive them without applying them to the user's preferences.
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {}
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {}
}

/// Explicit integration test. Only status and target discovery travel to the
/// paired iPhone and Mac. Never log the names, payloads or receipt identifiers.
@MainActor
final class WristWatchLinkTests: XCTestCase {
    private func exchange(_ message: [String: Any], over session: WCSession) async throws -> [String: Any] {
        let done = expectation(description: "A reply from the paired iPhone")
        var response: [String: Any]?
        var errorCode: Int?
        session.sendMessage(message, replyHandler: { reply in
            Task { @MainActor in
                response = reply
                done.fulfill()
            }
        }, errorHandler: { error in
            Task { @MainActor in
                errorCode = (error as NSError).code
                done.fulfill()
            }
        })
        await fulfillment(of: [done], timeout: 15)
        XCTAssertNil(errorCode, "WCSession rejected a read-only probe")
        return try XCTUnwrap(response)
    }

    func testPairedPhoneAndMacReturnFreshReceipts() async throws {
        let session = WCSession.default
        let delegate = WatchLinkDelegate()
        session.delegate = delegate
        defer {
            session.delegate = nil
            withExtendedLifetime(delegate) {}
        }
        if session.activationState != .activated { session.activate() }
        let deadline = ContinuousClock.now + .seconds(10)
        while session.activationState != .activated || !session.isReachable {
            guard ContinuousClock.now < deadline else {
                XCTFail("The paired phone did not become reachable")
                return
            }
            try await Task.sleep(for: .milliseconds(200))
        }

        var handshake = WatchRemoteStatusHandshake()
        var ready = false
        for attempt in 0..<4 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(650)) }
            let timeout = WatchConnectivityRecoveryPolicy.statusReplyTimeout(keepingLiveRoute: false)
            let query = WristWatchQuery(timeout: timeout)
            let message = WatchRemoteProtocol.requestStatusMessage(requestID: handshake.begin(requestID: query.id))
            let reply = try await exchange(message, over: session)
            guard query.state(pendingID: handshake.pendingRequestID) == .current else {
                XCTFail("Status arrived outside the Watch's connection window")
                return
            }
            let status = try XCTUnwrap(handshake.acceptReply(reply))
            if status.isMacConnected && status.isActionProfileReady {
                ready = true
                break
            }
        }
        guard ready else {
            XCTFail("The phone has not confirmed a live Mac and an accepted action profile")
            return
        }

        var discovery = WristWatchDiscovery()
        var receipts = Set<String>()
        for round in 0..<3 {
            if round == 2 { try await Task.sleep(for: .seconds(2)) }
            let request = discovery.request()
            let message = try await exchange(request.message, over: session)
            let reply = try XCTUnwrap(request.checkedReply(.init(message), pendingID: request.query.id))
            XCTAssertTrue(reply.reachedMac)
            let receipt = try XCTUnwrap(reply.receipt)
            XCTAssertTrue(receipts.insert(receipt).inserted)
            XCTAssertEqual(reply.confirmed, round > 0, "Expected a Mac-confirmed Watch return")
            XCTAssertEqual(discovery.receive(reply, for: request), round == 0)
        }
    }
}
#endif
