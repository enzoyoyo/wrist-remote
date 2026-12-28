import XCTest
@testable import WristRemote

#if !SWIFT_PACKAGE
@MainActor
final class WristReadingControllerTests: XCTestCase {
    func testDisconnectedSessionDoesNotPublishOrAcceptCommands() {
        var publications = 0
        let reader = WristReadingController(dependencies: .init(isConnected: { false },
            publish: { _ in publications += 1 }, setReceiver: { _ in XCTFail("No receiver before connection") }))
        reader.start()
        XCTAssertNil(reader.state)
        XCTAssertEqual(publications, 0)
    }

    func testRealControllerAcknowledgesOnlyCurrentFreshNonDuplicateCommands() throws {
        var published: [WristReadingSessionState?] = []
        var receiver: ((WristControlCommand) -> WristControlReceipt)?
        let reader = WristReadingController(dependencies: .init(isConnected: { true },
            publish: { published.append($0) }, setReceiver: { receiver = $0 }))
        reader.text = "First\n\nSecond\n\nThird"
        reader.start()
        let target = try XCTUnwrap(reader.state?.targetID)
        let command = WristControlCommand(targetID: target, action: .nextPage)
        XCTAssertEqual(receiver?(command).accepted, true)
        XCTAssertEqual(reader.state?.page, 1)
        XCTAssertEqual(receiver?(command).accepted, false)
        XCTAssertEqual(reader.state?.page, 1)
        XCTAssertEqual(receiver?(.init(targetID: "reading-other", action: .nextPage)).accepted, false)
        XCTAssertEqual(receiver?(.init(targetID: target, action: .nextPage, issuedAt: 1)).accepted, false)
        XCTAssertEqual(receiver?(.init(targetID: target, action: .sessionPlayPause)).accepted, true)
        XCTAssertEqual(reader.state?.isPlaying, true)
        reader.stop()
        XCTAssertNil(receiver); XCTAssertNil(reader.state)
        XCTAssertNil(published.last!)
    }

    func testWindowsAndLegacyLineEndingsSplitIntoParagraphs() {
        let reader = WristReadingController(dependencies: .init(isConnected: { true }, publish: { _ in }, setReceiver: { _ in }))
        reader.text = "First\r\n\r\nSecond\r\rThird"
        reader.start()
        XCTAssertEqual(reader.pages, ["First", "Second", "Third"])
        reader.stop()
    }

    func testWhitespaceSeparatorsKeepMeaningfulLineBreaksAndDoNotStartTwice() throws {
        var publishes = 0
        let reader = WristReadingController(dependencies: .init(isConnected: { true },
            publish: { _ in publishes += 1 }, setReceiver: { _ in }))
        reader.text = "第一行\n第二行\n \t\n第二段\r\n\r\n第三段\n\n"
        reader.start()
        let original = try XCTUnwrap(reader.state?.id)
        reader.start()
        XCTAssertEqual(reader.pages, ["第一行\n第二行", "第二段", "第三段"])
        XCTAssertEqual(reader.state?.id, original)
        XCTAssertEqual(publishes, 1)
        reader.stop()
        reader.stop()
        XCTAssertEqual(publishes, 2)
        XCTAssertTrue(reader.pages.isEmpty)
    }

    func testDisconnectedGestureCannotAcknowledgeAnOldPage() throws {
        var online = true
        var receiver: ((WristControlCommand) -> WristControlReceipt)?
        let reader = WristReadingController(dependencies: .init(isConnected: { online },
            publish: { _ in }, setReceiver: { receiver = $0 }))
        reader.start()
        let id = try XCTUnwrap(reader.state?.targetID)
        online = false
        let reply = receiver?(.init(targetID: id, action: .nextPage))
        XCTAssertEqual(reply?.accepted, false)
        XCTAssertNil(reader.state)
        XCTAssertNil(receiver)
    }

    func testImportPreservesDraftOnFailureAndAcceptsUTF8WithBOM() throws {
        let reader = WristReadingController(dependencies: .init(isConnected: { true },
            publish: { _ in }, setReceiver: { _ in }))
        reader.text = "旧稿"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        defer { try? FileManager.default.removeItem(at: file) }
        for bad in [Data([0xff, 0xfe]), Data(repeating: 65, count: 200_001), Data("  \n \n".utf8),
                    Data("二进制\0".utf8)] {
            try bad.write(to: file)
            reader.importText(file)
            XCTAssertNotNil(reader.detail)
            XCTAssertEqual(reader.text, "旧稿")
        }
        try Data("\u{FEFF}新稿\n\n另一段".utf8).write(to: file)
        reader.importText(file)
        XCTAssertEqual(reader.text, "新稿\n\n另一段")
        XCTAssertNil(reader.detail)
        reader.start()
        XCTAssertEqual(reader.pages, ["新稿", "另一段"])
        reader.stop()
    }

    func testPreviewDisallowsMutatingPrivatePairingAndNetwork() {
        let connection = WristBridgeConnection(networkingEnabled: false)
        XCTAssertFalse(connection.canRestartDiscovery)
        XCTAssertFalse(connection.forgetTrustedMacIdentity())
        XCTAssertFalse(connection.resetInstallationIdentity())
        XCTAssertEqual(connection.updatePrivateNetwork(isEnabled: false, host: ""), .storageFailed)
        XCTAssertFalse(connection.isConnected)
        XCTAssertNil(connection.trustedMacIdentitySummary)
    }

    func testConnectionLossEndsSessionAndRemovesReceiver() async throws {
        var connected = true
        var receiver: ((WristControlCommand) -> WristControlReceipt)?
        let reader = WristReadingController(dependencies: .init(isConnected: { connected },
            publish: { _ in }, setReceiver: { receiver = $0 }))
        reader.start()
        XCTAssertNotNil(reader.state)
        connected = false
        try await Task.sleep(for: .milliseconds(1_200))
        XCTAssertNil(reader.state); XCTAssertNil(receiver)
        XCTAssertEqual(reader.detail, "Mac 连接中断，会话已停止")
    }
}
#endif
