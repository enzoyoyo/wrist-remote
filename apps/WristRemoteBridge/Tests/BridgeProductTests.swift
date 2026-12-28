import AppKit
import CryptoKit
import Foundation
import XCTest
@testable import WristRemoteBridge

@MainActor
final class BridgeProductTests: XCTestCase {
    private struct MemoryIdentities: TrustedIdentityFingerprintStoring {
        func load() -> TrustedIdentityFingerprintLoadResult { .loaded([]) }
        func save(_ fingerprints: Set<String>) -> Bool { XCTFail("No keychain writes in preview"); return false }
    }

    private func preview(server: WristRemoteServer = WristRemoteServer()) throws -> BridgeAppModel {
        let defaults = try temporaryBridgeDefaults().store
        let preferences = BridgePreferences(defaults: defaults, trustedIdentityStore: MemoryIdentities())
        return BridgeAppModel(preferences: preferences, server: server, isPresentationPreview: true,
                              audioDefaults: defaults)
    }

    func testDashboardTilePreservesTheDialAndCentrePinAtWindowScale() throws {
        let side = 80
        let context = try XCTUnwrap(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let transform = context.ctm
        WristBrandMark.drawTile(in: context, side: CGFloat(side))
        XCTAssertEqual(context.ctm, transform)
        // Read sRGB bytes before AppKit converts them through the display profile.
        let tile = try XCTUnwrap(context.makeImage()?.dataProvider?.data) as Data
        func check(_ x: Int, _ y: Int, _ rgb: Int) {
            let offset = y * context.bytesPerRow + x * 4
            let pixel = tile[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
            XCTAssertEqual(pixel, (rgb << 8) | 0xFF, "Pixel at (\(x), \(y))")
        }
        check(6, 40, 0xF2F0E8)
        check(40, 40, 0xFC521A)
        for x in [24, 56] { check(x, 40, 0x13171B) }
        for y in [14, 65] { check(40, y, 0x13171B) }
    }

    func testMenuIconsAreVisibleTemplatesWithDistinctConnectionStates() throws {
        let images = [BridgeMenuIcon.idle, BridgeMenuIcon.connected]
        let coverage = try images.map { image -> Int in
            XCTAssertTrue(image.isTemplate)
            XCTAssertEqual(image.size, .init(width: 19, height: 19))
            let pixels = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
            var filled = 0
            for y in 0..<pixels.pixelsHigh {
                for x in 0..<pixels.pixelsWide {
                    if let color = pixels.colorAt(x: x, y: y), color.alphaComponent > 0.5 { filled += 1 }
                }
            }
            XCTAssertGreaterThan(filled, pixels.pixelsWide * pixels.pixelsHigh / 6)
            XCTAssertLessThan(filled, pixels.pixelsWide * pixels.pixelsHigh * 2 / 3)
            return filled
        }
        XCTAssertGreaterThan(coverage[1], coverage[0])
    }

    func testWatchReturnTimeNeverAppearsAsADirectConnectionOrAsPhoneStatus() {
        let date = Date()
        func status(_ phone: Bool, _ names: [String]) -> String {
            BridgeDashboard.deviceDetail(isPhone: phone, names: names, lastReturn: date, fallback: "offline")
        }
        XCTAssertTrue(status(false, []).contains("手表回执"))
        XCTAssertFalse(status(false, []).contains("已直连"))
        XCTAssertEqual(status(true, []), "offline")
        XCTAssertTrue(status(false, ["Watch"]).contains("已直连"))
        XCTAssertFalse(status(true, ["Phone"]).contains("手表回执"))
        XCTAssertEqual(BridgeDashboard.deviceDetail(isPhone: false, names: [], lastReturn: nil, fallback: "offline"), "offline")
    }

    func testOfflinePairedDeviceOffersReconnectionWithoutReplacingIdentity() {
        let returning = BridgeDashboard.make(status: .ready, paused: false, clients: [],
                                               trusted: true, hasMapping: true, hasPairing: true)
        XCTAssertEqual(returning.title, "等待设备重新连接")
        XCTAssertEqual(returning.nextStep, .retryNetwork)
        XCTAssertEqual(returning.button, "检查连接")
        let firstUse = BridgeDashboard.make(status: .ready, paused: false, clients: [],
                                             trusted: true, hasMapping: true)
        XCTAssertEqual(firstUse.button, "显示配对码")
        let paused = BridgeDashboard.make(status: .ready, paused: true, clients: [],
                                           trusted: true, hasMapping: true, hasPairing: true)
        XCTAssertEqual(paused.nextStep, .resume)
    }

    func testNextStepHasOneActionAndDoesNotConfusePermissionWithConnectivity() {
        let client = WristRemoteClientSnapshot(id: "1", name: "Phone", role: "companion", transport: "TCP")
        func step(_ status: WristRemoteServer.Status, _ connected: Bool = false,
                  _ trusted: Bool = false, _ paused: Bool = false) -> BridgeDashboard.NextStep {
            BridgeDashboard.make(status: status, paused: paused, clients: connected ? [client] : [],
                                 trusted: trusted, hasMapping: false).nextStep
        }
        XCTAssertEqual(step(.loadingIdentity), .preparing)
        XCTAssertEqual(step(.starting), .preparing)
        XCTAssertEqual(step(.failed("offline")), .retryNetwork)
        XCTAssertEqual(step(.identityUnavailable("locked")), .retryIdentity)
        XCTAssertEqual(step(.ready), .pairPhone)
        XCTAssertEqual(step(.ready, false, true), .pairPhone)
        XCTAssertEqual(step(.connected("Phone"), true), .grantAccess)
        XCTAssertEqual(step(.connected("Phone"), true, true), .useRemote)
        XCTAssertEqual(step(.failed("LAN unavailable"), true, true), .useRemote)
        XCTAssertEqual(step(.connected("Phone"), true, true, true), .resume)
    }

    func testPastWatchReceiptIsOnlyHistoryAndClearsOnPauseOrAnotherPhone() throws {
        let server = WristRemoteServer()
        let model = try preview(server: server)
        let stamp = Date()
        let connected = WristRemoteClientSnapshot(id: "1", name: "Phone", role: "companion",
                                                   transport: "TCP", watchReturnAt: stamp)
        server.onClientSnapshots?([connected])
        server.onClientSnapshots?([])
        XCTAssertEqual(model.lastRelayedWatchReturn, stamp)
        XCTAssertFalse(model.hasDirectWatch)
        XCTAssertFalse(model.hasPhone)
        let history = BridgeDashboard.deviceDetail(isPhone: false, names: [], lastReturn: nil,
                                                    fallback: "offline", disconnectedReturn: stamp)
        XCTAssertTrue(history.contains("中转已断开"))
        XCTAssertFalse(history.contains("已直连"))
        server.onClientSnapshots?([.init(id: "2", name: "Another", role: "companion", transport: "TCP")])
        XCTAssertNil(model.lastRelayedWatchReturn)
        server.onClientSnapshots?([connected])
        model.setPaused(true)
        XCTAssertNil(model.lastRelayedWatchReturn)
    }

    func testPauseRejectsPendingApprovalAndPreventsStaleCallbacks() async throws {
        let server = WristRemoteServer()
        let model = try preview(server: server)
        XCTAssertTrue(model.canPause)
        XCTAssertNotNil(model.phonePairingLink)
        var results: [Bool] = []
        let request = BridgeAppModel.PairingRequest(deviceName: "Phone", pairingCode: "012345",
                                                    fingerprint: nil) { results.append($0) }
        model.pairingRequest = request
        model.resolvePairing(true, requestID: UUID())
        XCTAssertTrue(results.isEmpty)
        model.checkConnection()
        model.setPaused(true)
        XCTAssertFalse(model.checkingConnection)
        XCTAssertNil(model.pairingRequest)
        XCTAssertNil(model.phonePairingLink)
        XCTAssertNil(model.directBridgeConfiguration)
        model.resolvePairing(true, requestID: request.id)
        server.onStatus?(.connected("old"))
        server.onPhonePairingLink?(URL(string: "wristremote://pair"))
        server.onClientSnapshots?([.init(id: "stale", name: "Old", role: "companion", transport: "TCP")])
        XCTAssertEqual(results, [false])
        XCTAssertEqual(model.serverStatus, .stopped)
        XCTAssertNil(model.phonePairingLink)
        XCTAssertTrue(model.connectedClients.isEmpty)
        model.setPaused(false)
        XCTAssertEqual(model.dashboard.nextStep, .pairPhone)
        XCTAssertNotNil(model.phonePairingLink)
        model.checkConnection()
        model.checkConnection()
        try await Task.sleep(for: .milliseconds(750))
        XCTAssertFalse(model.checkingConnection)
        XCTAssertNotNil(model.checkedConnectionAt)
    }

    func testRevocationCancelsPendingPairingAndNeverResumesWithoutUserAction() async throws {
        let model = try preview()
        var results: [Bool] = []
        model.pairingRequest = .init(deviceName: "iPad", pairingCode: "472951", fingerprint: nil) {
            results.append($0)
        }
        await model.revokePairedDevices()
        XCTAssertEqual(results, [false])
        XCTAssertTrue(model.didRevokeDevices)
        XCTAssertTrue(model.isPaused)
        XCTAssertFalse(model.revokingDevices)
        XCTAssertNil(model.phonePairingLink)
        XCTAssertNil(model.activeProfile)
        model.setPaused(false)
        XCTAssertFalse(model.didRevokeDevices)
        XCTAssertNotNil(model.phonePairingLink)
    }

    func testEachPairingApprovalIsConsumedOnceAndNeverAppliesToTheNextPhone() throws {
        let model = try preview()
        var decisions: [Bool] = []
        for allowed in [true, false, true] {
            let request = BridgeAppModel.PairingRequest(deviceName: "Phone", pairingCode: "123456",
                                                        fingerprint: nil) { decisions.append($0) }
            model.pairingRequest = request
            model.resolvePairing(!allowed, requestID: UUID())
            XCTAssertEqual(model.pairingRequest?.id, request.id)
            model.resolvePairing(allowed, requestID: request.id)
            model.resolvePairing(!allowed, requestID: request.id)
            XCTAssertNil(model.pairingRequest)
        }
        XCTAssertEqual(decisions, [true, false, true])
    }

    func testPhoneLinkDoesNotRequireWatchHTTPOrAnActiveWatch() throws {
        let key = P256.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let link = try XCTUnwrap(BridgePhonePairingLink.make(host: "192.168.10.2", publicKey: key, name: "示例 Mac"))
        let parts = try XCTUnwrap(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(parts.first { $0.name == "port" }?.value, "60927")
        XCTAssertEqual(parts.first { $0.name == "identity" }?.value, key)
        XCTAssertNil(BridgePhonePairingLink.make(host: "invalid.local", publicKey: key, name: "Mac"))
        XCTAssertNil(BridgePhonePairingLink.make(host: "192.168.2.3", publicKey: key, name: "bad\nname"))
        XCTAssertNil(BridgePhonePairingLink.make(host: "192.168.2.3", publicKey: "wrong", name: "Mac"))
    }

    func testReadingSelectionReceiptCannotCrossSessionsOrRunTwice() async {
        typealias Reply = (WristControlReceipt) -> Void
        var calls: [(WristControlCommand, Reply)] = []
        let reader = BridgeReadingCoordinator { calls.append(($0, $1)) }
        let first = WristReadingSessionState(id: UUID(), title: "First", page: 0, pageCount: 2, isPlaying: false, speed: 1).target
        let second = WristReadingSessionState(id: UUID(), title: "Next", page: 0, pageCount: 2, isPlaying: false, speed: 1).target
        reader.update([.init(id: "mac", name: "Mac", kind: .mac, detail: "", actions: []), first])
        XCTAssertEqual(reader.targets, [first])
        reader.perform(.previousPage, on: first.id)
        reader.perform(.mute, on: first.id)
        reader.perform(.nextPage, on: first.id)
        reader.perform(.nextPage, on: first.id)
        XCTAssertEqual(calls.count, 1)
        reader.update([second])
        calls[0].1(.init(id: calls[0].0.id, accepted: true, detail: "late"))
        await Task.yield()
        XCTAssertTrue(reader.receipts.isEmpty)
        reader.perform(.nextPage, on: second.id)
        XCTAssertEqual(calls.count, 2)
        calls[1].1(.init(id: UUID(), accepted: true, detail: "wrong"))
        await Task.yield()
        XCTAssertEqual(reader.receipts[second.id]?.accepted, false)
        reader.perform(.sessionFaster, on: second.id)
        calls[2].1(.init(id: calls[2].0.id, accepted: true, detail: "OK"))
        calls[2].1(.init(id: calls[2].0.id, accepted: false, detail: "duplicate"))
        await Task.yield()
        XCTAssertEqual(reader.receipts[second.id]?.detail, "OK")
        XCTAssertTrue(reader.pending.isEmpty)
    }

    func testStoppedServerReturnsAReceiptInsteadOfLeavingReadingButtonsBusy() async {
        let server = WristRemoteServer()
        let command = WristControlCommand(targetID: "reading-" + UUID().uuidString, action: .nextPage)
        let result = await withCheckedContinuation { reply in
            server.sendReadingControl(command) { reply.resume(returning: $0) }
        }
        XCTAssertEqual(result.id, command.id)
        XCTAssertFalse(result.accepted)
    }

    private func profile(double: Bool, long: Bool) -> WatchActionProfileWire {
        let bindings = Dictionary(uniqueKeysWithValues: WristRemoteButton.layout.map { button in
            (button.rawValue, [
                "singleClick": WatchActionBindingWire(action: .returnKey),
                "doubleClick": WatchActionBindingWire(action: double ? .commandReturn : .disabled),
                "longPress": WatchActionBindingWire(action: long ? .playPause : .disabled)
            ])
        })
        return .init(revision: 4, bindings: bindings)
    }

    func testCatalogChangesInvalidateOnlyWhenTheCurrentMappingLosesATarget() async throws {
        let server = WristRemoteServer()
        let model = try preview(server: server)
        model.applyApplicationSelection(displayName: "First", bundleIdentifier: "dev.example.first",
                                        path: "/Applications/First.app")
        let selected = try XCTUnwrap(model.applicationProfiles.first)
        var custom = profile(double: false, long: false)
        custom.bindings["back"]?["longPress"] = .init(action: .openCustomApplication,
                                                         applicationProfileID: selected.id.uuidString)
        let result = await withCheckedContinuation { continuation in
            server.onWatchProfileUpdate?(custom) { continuation.resume(returning: $0) }
        }
        guard case .accepted = result else { return XCTFail("Failed to install the initial profile") }
        XCTAssertEqual(model.activeProfile, custom)
        let reset = expectation(description: "Only removal of the bound app can stop this profile")
        reset.expectedFulfillmentCount = 1
        reset.assertForOverFulfill = true
        server.onProfileReset = { reset.fulfill() }
        model.applyApplicationSelection(displayName: "Second", bundleIdentifier: "dev.example.second",
                                        path: "/Applications/Second.app")
        let unbound = try XCTUnwrap(model.applicationProfiles.last)
        model.removeApplication(id: unbound.id)
        model.removeApplication(id: unbound.id)
        model.applyApplicationSelection(displayName: "Renamed", bundleIdentifier: "dev.example.first",
                                        path: "/Applications/Renamed.app")
        XCTAssertEqual(model.applicationProfiles.first?.id, selected.id)
        XCTAssertEqual(model.activeProfile, custom)
        model.removeApplication(id: selected.id)
        XCTAssertNil(model.activeProfile)
        await fulfillment(of: [reset], timeout: 3)
    }

    func testOnlyConfiguredGesturesCountAndPausingDoesNotReloadMappings() async throws {
        XCTAssertEqual(profile(double: false, long: false).enabledGestureCount, 12)
        XCTAssertEqual(profile(double: true, long: false).enabledGestureCount, 24)
        XCTAssertEqual(profile(double: true, long: true).enabledGestureCount, 36)
        let server = WristRemoteServer()
        let model = try preview(server: server)
        model.setPaused(true)
        let disposition = await withCheckedContinuation { continuation in
            server.onWatchProfileUpdate?(profile(double: false, long: true)) { continuation.resume(returning: $0) }
        }
        guard case .rejected = disposition else { return XCTFail("A paused bridge accepted a profile") }
        server.onProfileReset?()
        let accepted = await withCheckedContinuation { continuation in
            server.onWatchButtonTrigger?(.back, .singleClick, 4, Int64(Date().timeIntervalSince1970 * 1_000)) {
                continuation.resume(returning: $0)
            }
        }
        XCTAssertFalse(accepted)
        XCTAssertNil(model.activeProfile)
        XCTAssertNil(model.inputReceipt)
    }

    func testAmbiguousReadingTargetsAreNotActionable() {
        let reader = BridgeReadingCoordinator { _, _ in XCTFail("Must not address an ambiguous device") }
        let target = WristReadingSessionState(id: UUID(), title: "A", page: 0, pageCount: 2,
                                             isPlaying: false, speed: 1).target
        reader.update([target, target])
        XCTAssertTrue(reader.targets.isEmpty)
        reader.perform(.nextPage, on: target.id)
        XCTAssertTrue(reader.pending.isEmpty)
        reader.update([target])
        XCTAssertEqual(reader.targets, [target])
    }

    func testRecordingCannotFollowADanglingTemporaryLink() throws {
        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fs.removeItem(at: folder) }
        try fs.createDirectory(at: folder, withIntermediateDirectories: true)
        let library = WristRecordingLibrary(directory: folder)
        let id = UUID()
        let path = folder.appendingPathComponent(".Wrist-\(id.uuidString).partial.m4a")
        let missing = folder.appendingPathComponent("not-a-recording.m4a")
        try fs.createSymbolicLink(at: path, withDestinationURL: missing)
        XCTAssertThrowsError(try library.start(id: id))
        XCTAssertFalse(fs.fileExists(atPath: missing.path))
        XCTAssertEqual(try fs.destinationOfSymbolicLink(atPath: path.path), missing.path)
    }

    func testChangingAnInProgressRecordingCannotPublishOrDeleteAReplacement() throws {
        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fs.removeItem(at: folder) }
        let library = WristRecordingLibrary(directory: folder)
        for finish in [true, false] {
            let id = UUID()
            let path = folder.appendingPathComponent(".Wrist-\(id.uuidString).partial.m4a")
            XCTAssertTrue(try library.start(id: id))
            XCTAssertTrue(library.append(Array(repeating: 128, count: 1600), id: id))
            try fs.moveItem(at: path, to: folder.appendingPathComponent(id.uuidString + ".original.m4a"))
            let replacement = Data("unrelated-file".utf8)
            try replacement.write(to: path)
            if finish { XCTAssertThrowsError(try library.finish(id: id)) }
            else { library.cancel(id: id) }
            XCTAssertEqual(try Data(contentsOf: path), replacement)
            XCTAssertTrue(try BridgeRecording.list(in: folder).isEmpty)
        }
    }

    func testAllTwelveButtonsTimesThreeGesturesReportActualDispatchResults() {
        let dispatch = WatchGestureDispatcher()
        XCTAssertEqual(Set(WristRemoteButton.layout), Set(WristRemoteButton.allCases))
        XCTAssertEqual(WristRemoteButton.layout.count, 12)
        XCTAssertTrue(dispatch.install(profile(double: true, long: true)))
        var reports: [String: Bool] = [:]
        var performed = 0
        dispatch.onBinding = { binding in
            performed += 1
            return binding.action != .commandReturn
        }
        dispatch.onResult = { button, trigger, accepted in
            let key = button.rawValue + "-" + trigger.rawValue
            XCTAssertNil(reports[key])
            reports[key] = accepted
        }
        for button in WristRemoteButton.layout {
            for trigger in WristRemoteTrigger.allCases {
                let result = dispatch.trigger(trigger, button: button)
                XCTAssertEqual(result, trigger != .doubleClick)
                XCTAssertEqual(reports[button.rawValue + "-" + trigger.rawValue], result)
            }
        }
        XCTAssertEqual(reports.count, 36)
        XCTAssertEqual(performed, 36)
        dispatch.reset()
        XCTAssertFalse(dispatch.trigger(.singleClick, button: .ok))
        XCTAssertEqual(performed, 36)
    }

    func testRejectedReleaseDuplicatePressAndLateReleaseHaveNoExtraSideEffects() async throws {
        let dispatch = WatchGestureDispatcher()
        var performed = 0
        dispatch.onBinding = { _ in performed += 1; return false }
        XCTAssertTrue(dispatch.install(profile(double: false, long: false)))
        XCTAssertTrue(dispatch.handle(.press, button: .ok))
        XCTAssertFalse(dispatch.handle(.press, button: .ok))
        XCTAssertFalse(dispatch.handle(.release, button: .ok))
        XCTAssertTrue(dispatch.handle(.release, button: .ok))
        XCTAssertEqual(performed, 1)
        XCTAssertTrue(dispatch.install(profile(double: true, long: true)))
        XCTAssertTrue(dispatch.handle(.press, button: .home))
        XCTAssertTrue(dispatch.handle(.release, button: .home))
        dispatch.cancel(.home)
        XCTAssertTrue(dispatch.handle(.press, button: .up))
        dispatch.reset()
        try await Task.sleep(for: .milliseconds(710))
        XCTAssertEqual(performed, 1)
    }

    func testOnlyCompletedNonEmptyOwnedRecordingsAppearNewestFirst() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("Recordings", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
        for i in 1...7 {
            let url = file("Wrist-20260101-00000\(i)-1234ABCD.m4a")
            try Data([72, 73]).write(to: url)
            try manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(i))], ofItemAtPath: url.path)
        }
        try Data([1]).write(to: file("private.m4a"))
        try Data().write(to: file("Wrist-20260101-000008-1234ABCD.m4a"))
        try Data([2]).write(to: file(".Wrist-session.partial.m4a"))
        try manager.createSymbolicLink(at: file("Wrist-20260101-000009-1234ABCD.m4a"), withDestinationURL: file("private.m4a"))
        let list = try BridgeRecording.list(in: folder)
        XCTAssertEqual(list.count, 5)
        let latest = try XCTUnwrap(list.first)
        XCTAssertTrue(latest.url.lastPathComponent.hasPrefix("Wrist-20260101-000007"))
        XCTAssertTrue(latest.isAvailable(in: folder))
        XCTAssertEqual(try latest.playbackData(in: folder), Data([72, 73]))
        try manager.removeItem(at: latest.url)
        try manager.createSymbolicLink(at: latest.url, withDestinationURL: file("private.m4a"))
        XCTAssertFalse(latest.isAvailable(in: folder))
        XCTAssertThrowsError(try latest.playbackData(in: folder))
        let link = root.appendingPathComponent("linked", isDirectory: true)
        try manager.createSymbolicLink(at: link, withDestinationURL: folder)
        XCTAssertThrowsError(try BridgeRecording.list(in: link))
        XCTAssertTrue(try BridgeRecording.list(in: folder, limit: 0).isEmpty)
    }

    func testTelevisionValidatesBeforeLaunchingAndAllKeysUseFixedArguments() async throws {
        for address in ["192.168.1.5:0", "192.168.1.5:+80", "192.168.1.5:0002",
                        "192.168.1.5:65536", "192.168.1.5:2 ", "192.168.1.5:2:3"] {
            XCTAssertFalse(WristTelevisionConfiguration.validAddress(address), address)
        }
        var calls: [[String]] = []
        let tv = WristTelevisionAdapter { _, arguments in
            calls.append(arguments)
            return .init(status: 0, output: arguments.last == "get-state" ? "device\n" : "ok")
        }
        let configuration = WristTelevisionConfiguration(name: "TV", address: "192.168.1.10:5555", executablePath: "/fixture/adb")
        await tv.connect(configuration)
        let target = try XCTUnwrap(tv.target)
        XCTAssertEqual(target.actions.count, 13)
        for action in target.actions {
            await tv.press(action)
            XCTAssertEqual(tv.lastInput?.accepted, true)
            let code = try XCTUnwrap(WristTVCommandPolicy.keyCode(action))
            XCTAssertEqual(calls.last, ["-s", configuration.address, "shell", "input", "keyevent", String(code)])
        }
        XCTAssertEqual(calls.count, 15)
        tv.disconnect()
        XCTAssertNil(tv.lastInput)
        XCTAssertNil(tv.target)
    }

    func testDisconnectDuringTVConnectionNeverRevivesPriorDevice() async throws {
        let started = expectation(description: "connection started")
        let tv = WristTelevisionAdapter { _, _ in
            started.fulfill()
            try await Task.sleep(for: .seconds(5))
            return .init(status: 0, output: "device")
        }
        let work = Task {
            await tv.connect(.init(name: "TV", address: "192.168.1.30:5555", executablePath: "/fixture/adb"))
        }
        await fulfillment(of: [started], timeout: 2)
        tv.disconnect()
        await work.value
        XCTAssertNil(tv.configuration)
        XCTAssertNil(tv.target)
        XCTAssertFalse(tv.isBusy)
        XCTAssertFalse(tv.isConnected)
    }

    func testBoundedProcessCollectsFinalOutputRejectsOverflowAndTimesOut() async throws {
        let ok = try await WristBoundedProcess.run(path: "/bin/echo", arguments: ["device"])
        XCTAssertEqual(ok, .init(status: 0, output: "device\n"))
        let overflow = try await WristBoundedProcess.run(path: "/usr/bin/yes", arguments: ["test"])
        XCTAssertEqual(overflow.status, -2)
        let timeout = try await WristBoundedProcess.run(path: "/bin/sleep", arguments: ["5"], timeout: .milliseconds(80))
        XCTAssertEqual(timeout.status, -1)
    }

    func testEmptyWirelessOutputCannotClaimSuccessfulDrain() async {
        let output = WristLiveAudioOutput()
        let drained = await output.drain()
        XCTAssertFalse(drained)
    }
}
