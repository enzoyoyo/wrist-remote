import Foundation
import XCTest
@testable import WristRemote

final class WristButtonCommitTests: XCTestCase {
    typealias Trigger = WristInternetRelayButtonTrigger

    @MainActor
    func testDelayedTouchDeliveryUsesHardwareTimestamps() async throws {
        var events: [Trigger] = []
        let keys = WristResolvedButtonGestures { _, action, _ in events.append(action) }
        let enabled = Set(Trigger.allCases)
        func touch(_ start: Double, _ end: Double) {
            XCTAssertTrue(keys.press(.down, revision: 3, enabled: enabled, timestamp: start))
            keys.release(.down, timestamp: end)
        }
        // Both physical edges arrive in the same run-loop pass, before any timer.
        touch(100, 100.82)
        XCTAssertEqual(events, [.longPress])
        XCTAssertTrue(keys.isIdle)
        touch(101, 101.05)
        touch(101.20, 101.26)
        XCTAssertEqual(events, [.longPress, .doubleClick])
        touch(102, 102.1)
        touch(102.5, 102.55)
        XCTAssertEqual(events.last, .singleClick)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(events, [.longPress, .doubleClick, .singleClick, .singleClick])
        XCTAssertTrue(keys.isIdle)
    }

    @MainActor
    func testHoldBoundaryTapThenHoldAndInvalidTouchTimes() async throws {
        var events: [Trigger] = []
        let keys = WristResolvedButtonGestures { _, action, _ in events.append(action) }
        let all = Set(Trigger.allCases)
        XCTAssertTrue(keys.press(.ok, revision: 9, enabled: all, timestamp: 17))
        keys.release(.ok, timestamp: 17.02)
        XCTAssertTrue(keys.press(.ok, revision: 9, enabled: all, timestamp: 17.14))
        keys.release(.ok, timestamp: 17.76)
        XCTAssertTrue(keys.isIdle)
        for end in [-1.0, 15, .nan, .infinity] {
            XCTAssertTrue(keys.press(.ok, revision: 9, enabled: all, timestamp: 100))
            keys.release(.ok, timestamp: end)
            XCTAssertTrue(keys.isIdle)
        }
        XCTAssertFalse(keys.press(.ok, revision: 9, enabled: all, timestamp: .nan))
        XCTAssertTrue(keys.press(.ok, revision: 9, enabled: [.longPress], timestamp: 110))
        keys.release(.ok, timestamp: 110.619)
        keys.release(.ok, timestamp: 111)
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(events, [.longPress])
    }

    @MainActor
    func testTimerBeforeFingerUpDoesNotCommitTwice() async throws {
        var events: [Trigger] = []
        let keys = WristResolvedButtonGestures(longDelay: .milliseconds(25)) { _, action, _ in events.append(action) }
        XCTAssertTrue(keys.press(.up, revision: 9, enabled: Set(Trigger.allCases), timestamp: 17))
        try await Task.sleep(for: .milliseconds(90))
        XCTAssertEqual(events, [.longPress])
        keys.release(.up, timestamp: 17.120)
        XCTAssertEqual(events, [.longPress])
        XCTAssertTrue(keys.isIdle)
    }

    func testContactCannotRearmAfterDriftOrAvailabilityChangeUntilFingerLifts() {
        var contact = WristButtonContact()
        XCTAssertNil(contact.update(enabled: false, travel: 0))
        XCTAssertNil(contact.update(enabled: true, travel: 0))
        XCTAssertNil(contact.end(enabled: true, travel: 0))
        XCTAssertFalse(contact.hasContact)
        for drift in [false, true] {
            XCTAssertEqual(contact.update(enabled: true, travel: 0), .pressed)
            XCTAssertNil(contact.update(enabled: true, travel: 12))
            XCTAssertEqual(contact.update(enabled: drift, travel: drift ? 24 : 0), .cancelled)
            XCTAssertFalse(contact.isPressed)
            XCTAssertTrue(contact.hasContact)
            XCTAssertNil(contact.update(enabled: true, travel: 1))
            XCTAssertNil(contact.end(enabled: true, travel: 1))
            XCTAssertFalse(contact.hasContact)
        }
        XCTAssertEqual(contact.update(enabled: true, travel: 0), .pressed)
        XCTAssertEqual(contact.end(enabled: true, travel: 26), .cancelled)
        XCTAssertNil(contact.end(enabled: true, travel: 0))
        XCTAssertNil(contact.update(enabled: true, travel: .nan))
        XCTAssertNil(contact.end(enabled: true, travel: 0))
    }

    @MainActor
    func testTwoTapsInOneRenderPassCannotBecomeALongPress() {
        var sent: [Trigger] = []
        var contact = WristButtonContact()
        let gestures = WristResolvedButtonGestures { _, trigger, _ in sent.append(trigger) }
        func react(_ event: WristButtonContact.Event?) {
            switch event {
            case .pressed:
                XCTAssertTrue(gestures.press(.up, revision: 1, enabled: Set(Trigger.allCases)))
            case .released: gestures.release(.up)
            case .cancelled: gestures.cancel(.up)
            case nil: break
            }
        }
        // No asynchronous work or view update between these four edges.
        react(contact.update(enabled: true, travel: 0))
        let first = contact.generation
        react(contact.end(enabled: true, travel: 0))
        react(contact.update(enabled: true, travel: 0))
        react(contact.interrupt(generation: first))
        XCTAssertTrue(contact.isPressed)
        react(contact.end(enabled: true, travel: 1))
        XCTAssertEqual(sent, [.doubleClick])
        XCTAssertTrue(gestures.isIdle)
        react(contact.update(enabled: true, travel: 0))
        react(contact.interrupt(generation: contact.generation))
        react(contact.end(enabled: true, travel: 0))
        XCTAssertFalse(contact.hasContact)
        XCTAssertTrue(gestures.isIdle)
        XCTAssertEqual(sent, [.doubleClick])
    }

    func testAppLabelsNormalizeAliasesAndOmitAmbiguousOrMalformedEntries() {
        let same = "AAAAAAAA-1111-2222-3333-444444444444"
        let other = "BBBBBBBB-1111-2222-3333-444444444444"
        let sanitized = WatchActionProfileWire.applicationTitles([
            same: " Text Editor ", same.lowercased(): "Text Editor",
            other: "Notes", other.lowercased(): "Photos",
            UUID().uuidString: "two\nlines", "bad": "Unknown",
            UUID().uuidString: String(repeating: "字", count: 81)
        ])
        XCTAssertEqual(sanitized, [same: "Text Editor"])
    }

    private func profile(revision: Int = 7) -> WatchActionProfileWire {
        let bindings = Dictionary(uniqueKeysWithValues: WatchActionProfileWire.buttonIDs.map { key in
            (key, Dictionary(uniqueKeysWithValues: WatchActionProfileWire.triggerIDs.map {
                ($0, WatchActionBindingWire(action: .escape))
            }))
        })
        return .init(revision: revision, bindings: bindings)
    }

    func testStatusRoundTripAdvertisesGesturesWithoutExposingActions() throws {
        var profile = profile()
        profile.bindings["volume_up"]?["singleClick"] = .init(action: .disabled)
        let capabilities = try XCTUnwrap(WristButtonCapabilities(profile: profile))
        let old = WatchRemoteStatus(isMacConnected: true, macName: "Sandbox", voiceOwner: .none, detail: nil,
                                    buttonTitles: [:], isActionProfileReady: true, profileRevision: 7)
        var status = old
        status.buttonCapabilities = capabilities
        let message = WatchRemoteProtocol.statusMessage(status)
        let data = try XCTUnwrap(message["buttonCapabilities"] as? Data)
        XCTAssertLessThan(data.count, 2_048)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("escape"))
        XCTAssertEqual(capabilities.triggers(for: .volumeUp), [.doubleClick, .longPress])
        XCTAssertEqual(WatchRemoteProtocol.status(from: message), status)
        XCTAssertEqual(WatchRemoteProtocol.status(from: WatchRemoteProtocol.statusMessage(old)), old)
        XCTAssertTrue(status.requiresInteractionReset(from: old))
        XCTAssertFalse(status.requiresInteractionReset(from: status))
        var invalid = message
        invalid["buttonCapabilities"] = Data(repeating: 1, count: 2_049)
        XCTAssertNil(WatchRemoteProtocol.status(from: invalid))
        invalid["buttonCapabilities"] = "bad"
        XCTAssertNil(WatchRemoteProtocol.status(from: invalid))
        invalid["buttonCapabilities"] = data
        invalid["profileRevision"] = 8
        XCTAssertNil(WatchRemoteProtocol.status(from: invalid))
        invalid["profileRevision"] = 7
        invalid["macConnected"] = false
        XCTAssertNil(WatchRemoteProtocol.status(from: invalid))
    }

    func testAllCommandsSerializeWithoutLosingIdentityOrFreshness() throws {
        let capabilities = try XCTUnwrap(WristButtonCapabilities(profile: profile()))
        for key in WatchRemoteCommand.allCases {
            XCTAssertEqual(capabilities.triggers(for: key), Set(Trigger.allCases))
            for trigger in Trigger.allCases {
                let commit = WristButtonCommit(id: UUID(), command: key, trigger: trigger, revision: 7, issuedAt: 8_000)
                var message = try commit.message()
                XCTAssertEqual(WristButtonCommit.decode(message), commit)
                XCTAssertTrue(commit.isValid(for: capabilities, now: 9_500))
                XCTAssertFalse(commit.isValid(for: capabilities, now: 9_501))
                XCTAssertFalse(commit.isValid(for: capabilities, now: 7_999))
                message["kind"] = "buttonEvent"
                XCTAssertNil(WristButtonCommit.decode(message))
                message["kind"] = "buttonCommit"
                message["buttonCommit"] = Data(repeating: 0, count: 513)
                XCTAssertNil(WristButtonCommit.decode(message))
            }
        }
    }

    func testDisabledOrRemappedKeysCannotCommit() throws {
        var current = profile()
        current.bindings["ok"]?["longPress"] = .init(action: .disabled)
        let commit = WristButtonCommit(id: UUID(), command: .ok, trigger: .longPress, revision: 7, issuedAt: 1000)
        XCTAssertFalse(commit.isValid(for: try XCTUnwrap(.init(profile: current)), now: 1000))
        XCTAssertFalse(commit.isValid(for: try XCTUnwrap(.init(profile: profile(revision: 8))), now: 1000))
        current.bindings["up"] = nil
        XCTAssertNil(WristButtonCapabilities(profile: current))
        let extreme = WristButtonCommit(id: UUID(), command: .up, trigger: .doubleClick,
                                        revision: 7, issuedAt: .min)
        XCTAssertFalse(extreme.isValid(for: try XCTUnwrap(.init(profile: profile())), now: .max))
    }

    func testReplayCapacityAndClockRollbackNeverRemoveLiveRequests() {
        var history = WristButtonRequestHistory()
        let first = UUID()
        XCTAssertTrue(history.insert(first, now: 10_000))
        XCTAssertFalse(history.insert(first, now: 10_000))
        XCTAssertFalse(history.insert(first, now: 9_000))
        for _ in 1..<WristButtonRequestHistory.capacity { XCTAssertTrue(history.insert(UUID(), now: 10_000)) }
        XCTAssertFalse(history.insert(UUID(), now: 15_000))
        XCTAssertFalse(history.insert(first, now: 15_000))
        XCTAssertTrue(history.insert(UUID(), now: 15_001))
    }

    @MainActor
    func testConcurrentKeysLongPressDoubleClickAndCancellation() async throws {
        var received: [String] = []
        let gestures = WristResolvedButtonGestures(singleDelay: .milliseconds(15), longDelay: .milliseconds(22)) {
            received.append("\($0.rawValue)-\($1.rawValue)-\($2)")
        }
        let all = Set(Trigger.allCases)
        for key in WatchRemoteCommand.allCases {
            XCTAssertTrue(gestures.press(key, revision: 8, enabled: all))
            XCTAssertFalse(gestures.press(key, revision: 8, enabled: all))
            gestures.release(key)
            gestures.release(key)
            XCTAssertTrue(gestures.owns(key))
            XCTAssertTrue(gestures.press(key, revision: 8, enabled: all))
            gestures.release(key)
            XCTAssertEqual(received.last, "\(key.rawValue)-doubleClick-8")
        }
        XCTAssertTrue(gestures.isIdle)
        XCTAssertEqual(received.count, 12)
        received.removeAll()
        for key in WatchRemoteCommand.allCases { gestures.press(key, revision: 8, enabled: all) }
        try await Task.sleep(for: .milliseconds(130))
        for key in WatchRemoteCommand.allCases { gestures.release(key) }
        XCTAssertEqual(received.count, 12)
        XCTAssertEqual(Set(received), Set(WatchRemoteCommand.allCases.map { "\($0.rawValue)-longPress-8" }))
        received.removeAll()
        for key in WatchRemoteCommand.allCases {
            gestures.press(key, revision: 8, enabled: all)
            gestures.release(key)
        }
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertEqual(received.count, 12)
        XCTAssertEqual(Set(received), Set(WatchRemoteCommand.allCases.map { "\($0.rawValue)-singleClick-8" }))
        XCTAssertTrue(gestures.isIdle)
    }

    @MainActor
    func testNavigationDisabledSingleAndRevisionChangeNeverCommit() async throws {
        var count = 0
        let gestures = WristResolvedButtonGestures(singleDelay: .milliseconds(10), longDelay: .milliseconds(15)) { _, _, _ in count += 1 }
        XCTAssertFalse(gestures.press(.up, revision: 2, enabled: []))
        XCTAssertTrue(gestures.press(.ok, revision: 2, enabled: [.longPress]))
        gestures.release(.ok)
        XCTAssertTrue(gestures.press(.down, revision: 2, enabled: [.doubleClick]))
        gestures.release(.down)
        XCTAssertTrue(gestures.press(.left, revision: 2, enabled: [.singleClick, .longPress]))
        gestures.cancel(.left)
        gestures.release(.left)
        let enabled = Set(Trigger.allCases)
        gestures.press(.back, revision: 2, enabled: enabled)
        gestures.release(.back)
        XCTAssertFalse(gestures.press(.back, revision: 3, enabled: enabled))
        try await Task.sleep(for: .milliseconds(90))
        XCTAssertTrue(gestures.isIdle)
        gestures.press(.ok, revision: 3, enabled: enabled)
        gestures.release(.ok)
        gestures.press(.home, revision: 3, enabled: enabled)
        gestures.reset()
        try await Task.sleep(for: .milliseconds(90))
        XCTAssertTrue(gestures.isIdle)
        XCTAssertEqual(count, 0)
    }

    #if os(iOS) && DEBUG
    @MainActor
    func testPhoneRelayKeepsOriginalIDAndRejectsRepeatedOrStaleInput() async throws {
        let mac = WristBridgeConnection(networkingEnabled: false)
        mac.installRemoteFixture(revision: 7)
        let map = try XCTUnwrap(WristButtonCapabilities(profile: profile()))
        let now = WristBridgeConnection.currentEpochMilliseconds()
        let commit = WristButtonCommit(id: UUID(), command: .volumeDown, trigger: .doubleClick,
                                       revision: 7, issuedAt: now)
        let result = await mac.sendCompanionButtonTrigger(commit, capabilities: map)
        XCTAssertEqual(result.id, commit.id)
        XCTAssertTrue(result.accepted)
        let repeated = await mac.sendCompanionButtonTrigger(commit, capabilities: map)
        XCTAssertFalse(repeated.accepted)
        let stale = WristButtonCommit(id: UUID(), command: .home, trigger: .singleClick,
                                      revision: 7, issuedAt: now - 2_000)
        let rejected = await mac.sendCompanionButtonTrigger(stale, capabilities: map)
        XCTAssertFalse(rejected.accepted)
        mac.installRemoteFixture(revision: 8)
        let changed = WristButtonCommit(id: UUID(), command: .ok, trigger: .singleClick,
                                        revision: 7, issuedAt: now)
        let obsolete = await mac.sendCompanionButtonTrigger(changed, capabilities: map)
        XCTAssertFalse(obsolete.accepted)
    }
    #endif
}
