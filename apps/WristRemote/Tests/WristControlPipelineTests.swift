import Foundation
import XCTest
@testable import WristRemote

final class WristControlPipelineTests: XCTestCase {
    typealias Action = WristControlCommand.Action
    private let direct = WristControlPipeline.Route(targetID: "mac", direct: true)
    private let phone = WristControlPipeline.Route(targetID: "mac", direct: false)

    private func input(_ action: Action, x: Double = 0, y: Double = 0, time: Int64 = 10_000) -> WristControlCommand {
        WristControlCommand(action: action, x: x, y: y, issuedAt: time)
    }

    @MainActor
    func testDispatchStartsInInputTurnWhenSupportedAndRunsExactlyOnce() async {
        var starts = 0
        let task = WristControlPipeline.dispatch {
            starts += 1
            await Task.yield()
        }
        #if compiler(>=6.2)
        if #available(watchOS 26, iOS 26, macOS 26, *) {
            XCTAssertEqual(starts, 1)
        }
        #endif
        await task.value
        XCTAssertEqual(starts, 1)
    }

    func testStalledDispatchExpiresAtTheOriginalDeadlineAndDropsDependentInput() {
        for route in [direct, phone] {
            for action in [Action.pointer, .playPause, .nextPage] {
                for timestamp: Int64 in [9_999, 11_501, 80_000] {
                    var flow = WristControlPipeline()
                    let first = input(action)
                    let waiting = input(.click)
                    XCTAssertEqual(flow.submit(first, via: route), .send(first))
                    XCTAssertEqual(flow.submit(waiting, via: route), .held)
                    XCTAssertEqual(flow.prepareForDispatch(first, now: timestamp), .expired)
                    XCTAssertFalse(flow.hasOutstandingInput)
                    XCTAssertEqual(flow.complete(id: first.id, accepted: true, now: 10_001), .obsolete)
                    XCTAssertEqual(flow.prepareForDispatch(waiting, now: 10_001), .obsolete)
                    let next = input(.playPause, time: 100_000)
                    XCTAssertEqual(flow.submit(next, via: route), .send(next))
                    XCTAssertEqual(flow.prepareForDispatch(next, now: 101_500), .ready)
                }
            }
        }
    }

    func testLateDispatchFromPreviousRouteCannotClearCurrentCommand() {
        var flow = WristControlPipeline()
        let old = input(.nextPage)
        let current = input(.previousPage, time: 12_000)
        XCTAssertEqual(flow.submit(old, via: phone), .send(old))
        XCTAssertEqual(flow.submit(current, via: direct), .send(current))
        XCTAssertEqual(flow.prepareForDispatch(old, now: 12_005), .obsolete)
        XCTAssertEqual(flow.prepareForDispatch(current, now: 12_005), .ready)
        XCTAssertEqual(flow.complete(id: current.id, accepted: true, now: 12_010), .idle)
        XCTAssertFalse(flow.hasOutstandingInput)
    }

    func testNoDiscreteActionDisappearsBehindMovement() {
        for route in [direct, phone] {
            for action in Action.allCases where action != .pointer {
                var flow = WristControlPipeline()
                let move = input(.pointer, x: 8)
                let action = input(action)
                XCTAssertEqual(flow.submit(move, via: route), .send(move))
                XCTAssertEqual(flow.submit(action, via: route), .held)
                XCTAssertEqual(flow.complete(id: move.id, accepted: true, now: 10_100), .send(action))
                XCTAssertEqual(flow.complete(id: move.id, accepted: true, now: 10_105), .obsolete)
                XCTAssertEqual(flow.complete(id: action.id, accepted: true, now: 10_110), .idle)
            }
        }
    }

    func testCoalescedMovementCannotJumpAcrossAClick() {
        var flow = WristControlPipeline()
        let first = input(.pointer, x: 5)
        let second = input(.pointer, x: 20)
        let third = input(.pointer, x: 380, y: 9)
        let click = input(.secondaryClick)
        let last = input(.pointer, x: 50)
        XCTAssertEqual(flow.submit(first, via: direct), .send(first))
        for command in [second, third, click, last] { XCTAssertEqual(flow.submit(command, via: direct), .held) }
        guard case let .send(merged) = flow.complete(id: first.id, accepted: true, now: 10_005) else { return XCTFail() }
        XCTAssertEqual(merged.x, 400)
        XCTAssertEqual(merged.y, 9)
        XCTAssertEqual(flow.complete(id: merged.id, accepted: true, now: 10_010), .send(click))
        XCTAssertEqual(flow.complete(id: click.id, accepted: true, now: 10_015), .send(last))
    }

    func testParallelPhoneGesturesWaitForAllMovesBeforeClick() {
        var flow = WristControlPipeline()
        let commands = (1...3).map { input(.pointer, x: Double($0)) }
        for command in commands { XCTAssertEqual(flow.submit(command, via: phone), .send(command)) }
        let tap = input(.click)
        XCTAssertEqual(flow.submit(tap, via: phone), .held)
        XCTAssertEqual(flow.complete(id: commands[2].id, accepted: true, now: 10_020), .idle)
        XCTAssertEqual(flow.complete(id: commands[0].id, accepted: true, now: 10_030), .idle)
        XCTAssertEqual(flow.complete(id: commands[1].id, accepted: true, now: 10_040), .send(tap))
    }

    func testExpiredUnconfirmedAndDisconnectedActionsNeverDrain() {
        for action in [Action.click, .secondaryClick, .nextPage, .scroll, .playPause] {
            for delay: Int64 in [-1, 501] {
                var flow = WristControlPipeline()
                let active = input(.pointer)
                _ = flow.submit(active, via: direct)
                XCTAssertEqual(flow.submit(input(action), via: direct), .held)
                XCTAssertEqual(flow.complete(id: active.id, accepted: true, now: 10_000 + delay), .expired)
                XCTAssertEqual(flow.complete(id: active.id, accepted: true, now: 10_001), .obsolete)
            }
            var flow = WristControlPipeline()
            let active = input(.pointer)
            _ = flow.submit(active, via: direct)
            _ = flow.submit(input(action), via: direct)
            XCTAssertEqual(flow.complete(id: active.id, accepted: false, now: 10_010), .idle)
            let fresh = input(.mute)
            XCTAssertEqual(flow.submit(fresh, via: direct), .send(fresh))
            flow.reset()
            XCTAssertEqual(flow.complete(id: fresh.id, accepted: true, now: 10_100), .obsolete)
        }
    }

    func testChangingTransportDoesNotPoisonNextInteraction() {
        var flow = WristControlPipeline()
        let old = input(.click)
        _ = flow.submit(old, via: phone)
        _ = flow.submit(input(.nextPage), via: phone)
        let new = input(.previousPage)
        XCTAssertEqual(flow.submit(new, via: direct), .send(new))
        XCTAssertEqual(flow.complete(id: old.id, accepted: false, now: 10_001), .obsolete)
        XCTAssertTrue(flow.owns(new.id))
        XCTAssertEqual(flow.complete(id: new.id, accepted: true, now: 10_050), .idle)
    }

    func testOverflowAndDuplicateHaveExplicitOutcomes() {
        var flow = WristControlPipeline()
        let first = input(.volumeDown)
        _ = flow.submit(first, via: direct)
        XCTAssertEqual(flow.submit(first, via: direct), .obsolete)
        for _ in 0..<WristControlPipeline.pendingLimit {
            XCTAssertEqual(flow.submit(input(.volumeUp), via: direct), .held)
        }
        XCTAssertEqual(flow.submit(input(.volumeUp), via: direct), .busy)
    }

    @MainActor
    func testCompanionReplySettlesOnceAndRejectsOtherRequests() async throws {
        let id = UUID()
        let receipt = WristControlReceipt(id: id, accepted: true, detail: "OK")
        let result = try await withCheckedThrowingContinuation { continuation in
            let reply = WristControlReply(id: id, continuation: continuation)
            reply.resolve(receipt)
            reply.resolve(nil)
        }
        XCTAssertEqual(result, receipt)
        do {
            _ = try await withCheckedThrowingContinuation { continuation in
                let reply = WristControlReply(id: UUID(), continuation: continuation)
                reply.resolve(receipt)
            }
            XCTFail("Wrong receipt accepted")
        } catch { XCTAssertEqual(error as? WristDirectBridgeClientError, .operationUnconfirmed) }
    }

    @MainActor
    func testMissingCompanionReplyTimesOutAndIgnoresLateSuccess() async {
        let id = UUID()
        var lateReply: WristControlReply?
        do {
            _ = try await withCheckedThrowingContinuation { continuation in
                lateReply = WristControlReply(id: id, continuation: continuation, deadline: .milliseconds(10))
            }
            XCTFail("Missing acknowledgement accepted")
        } catch { XCTAssertEqual(error as? WristDirectBridgeClientError, .operationUnconfirmed) }
        lateReply?.resolve(.init(id: id, accepted: true, detail: "late"))
    }
}
