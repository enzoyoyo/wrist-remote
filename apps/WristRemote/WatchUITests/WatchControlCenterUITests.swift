import XCTest

@MainActor
final class WatchControlCenterUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--presentation-fixture"]
        if name.contains("testConnectedActionsUseOnlyTheSelectedDevice") {
            app.launchArguments.append("--control-actions-fixture")
        }
        if name.contains("testConnectingWatch") {
            app.launchArguments.append("--connecting-fixture")
        }
        if name.contains("testAudioModes") {
            app.launchArguments += ["--voice-packets-fixture", "--interrupt-first-permission", "--reject-first-tail"]
        }
        app.launch()
    }
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name; image.lifetime = .keepAlways; add(image)
    }
    private func openMode(_ title: String) {
        app.buttons["control-mode-picker"].tap()
        let button = app.buttons["mode-choice-" + title]
        for _ in 0..<12 where !button.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.54))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        if !button.isHittable { capture("unreachable-mode-\(title)") }
        XCTAssertTrue(button.isHittable, "Mode must remain reachable: \(title)")
        button.tap()
        // The sheet may still cover the destination after its label changes.
        let picker = app.buttons["control-mode-picker"]
        XCTAssertTrue(picker.wait(for: \.label, toEqual: "控制模式：\(title)", timeout: 8),
                      "Mode selection did not reach \(title)")
        guard picker.wait(for: \.isHittable, toEqual: true, timeout: 8) else {
            capture("blocked-mode-picker-\(title)")
            XCTFail("The picker is still obscured after opening \(title)")
            return
        }
    }
    func testLocalPracticePadAcceptsAllThreeGesturesWhileOffline() {
        XCTAssertTrue(app.buttons["control-more"].waitForExistence(timeout: 8))
        app.buttons["control-more"].tap()
        let entry = app.buttons["practice-watch"]
        for _ in 0..<3 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.wait(for: \.isHittable, toEqual: true, timeout: 5))
        entry.tap()
        let pad = app.buttons["在这里试按"].firstMatch
        let result = app.staticTexts["practice-result"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(pad.frame.height, 44)
        XCTAssertTrue(app.frame.contains(pad.frame))
        pad.tap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "单击 · 第 1 次", timeout: 4))
        pad.doubleTap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "双击 · 第 2 次", timeout: 4))
        pad.press(forDuration: 0.85)
        XCTAssertTrue(result.wait(for: \.label, toEqual: "长按 · 第 3 次", timeout: 4))
        capture("watch-practice")
    }

    func testConnectingWatchDoesNotEnableCommandsBeforeDiscovery() {
        let status = app.staticTexts["control-connection-state"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertEqual(status.label, "正在连接 Mac")
        let secondary = app.buttons["右键"].firstMatch
        XCTAssertTrue(secondary.exists)
        XCTAssertFalse(secondary.isEnabled)
        capture("watch-waiting-for-phone")
        app.buttons["control-touchpad"].firstMatch.tap()
        XCTAssertTrue(app.buttons["watch-find-again"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 4))
        XCTAssertEqual(status.label, "正在连接 Mac")
    }

    func testHomeOfflineStateAndDeviceEscape() {
        XCTAssertTrue(app.buttons["control-mode-picker"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["control-device-picker"].firstMatch.isHittable)
        XCTAssertTrue(app.staticTexts["control-connection-state"].label.contains("未连接"))
        capture("40mm-control-home-offline")
        for index in 0..<3 {
            if index == 1 {
                XCTAssertEqual(app.buttons.matching(identifier: "control-touchpad").count, 1)
                app.buttons["control-touchpad"].tap()
            } else {
                app.buttons["control-device-picker"].firstMatch.tap()
            }
            let empty = app.staticTexts["还没有连接的设备"]
            XCTAssertTrue(empty.waitForExistence(timeout: 5))
            if index == 0 {
                let retry = app.buttons["watch-find-again"].firstMatch
                XCTAssertTrue(retry.waitForExistence(timeout: 5))
                capture("device-picker-offline")
                assertToolbarGlyphIsVisible(app.buttons["关闭"].firstMatch)
                if !retry.isHittable { app.swipeUp() }
                XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 4))
                retry.tap()
                XCTAssertTrue(app.buttons["关闭"].firstMatch.waitForExistence(timeout: 4))
            }
            app.buttons["关闭"].tap()
            XCTAssertTrue(empty.waitForNonExistence(timeout: 4))
            let picker = app.buttons["control-mode-picker"]
            XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 4))
            picker.tap()
            XCTAssertTrue(app.buttons["mode-choice-触控板"].waitForExistence(timeout: 4))
            if index == 0 {
                capture("mode-picker-controls")
                assertToolbarGlyphIsVisible(app.buttons["关闭"].firstMatch)
                app.buttons["关闭"].tap()
            } else {
                app.buttons["mode-choice-触控板"].tap()
            }
            XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 4))
        }
        capture("device-picker-returned-home")
    }
    /// The first screen must show whole controls, not ones hidden under the mode row.
    private func assertAboveBottomRow(_ element: XCUIElement, _ name: String) {
        XCTAssertTrue(element.exists, "Missing control: \(name)")
        let bottomRow = app.buttons["control-more"]
        if bottomRow.exists {
            XCTAssertLessThanOrEqual(element.frame.maxY, bottomRow.frame.minY + 1, "Control overlaps the bottom row: \(name)")
        }
        XCTAssertTrue(app.frame.contains(element.frame), "Control clipped: \(name)")
    }

    func testAllModesAreReachableAndDisconnectedActionsStayDisabled() {
        for mode in ["媒体", "语音输入", "保存录音", "无线麦", "Codex 会话", "演示", "电视", "提词与阅读"] {
            openMode(mode)
            capture("mode-\(mode)")
            if mode == "Codex 会话" {
                XCTAssertTrue(app.buttons["control-open-conversations"].isHittable)
            }
            if mode == "电视" {
                for title in ["上", "左", "确认", "右", "下", "返回", "电视主页", "播放或暂停", "静音"] {
                    let button = app.buttons[title]
                    XCTAssertTrue(button.exists, "Missing television control: \(title)")
                    XCTAssertTrue(app.frame.contains(button.frame), "Television control clipped: \(title)")
                }
            }
            if mode == "媒体" {
                for title in ["上一首", "播放或暂停", "下一首", "静音"] {
                    let button = app.buttons[title]
                    XCTAssertTrue(button.exists, "Missing media control: \(title)")
                    XCTAssertTrue(app.frame.contains(button.frame), "Media control clipped: \(title)")
                }
            }
            if mode == "提词与阅读" {
                for title in ["上一段", "播放或暂停", "下一段"] {
                    let button = app.buttons[title]
                    XCTAssertTrue(button.exists, "Missing reading control: \(title)")
                    XCTAssertTrue(app.frame.contains(button.frame), "Reading control clipped: \(title)")
                }
            }
            if mode == "演示" {
                for title in ["上一页", "下一页", "开始 Keynote", "退出演示"] {
                    assertAboveBottomRow(app.buttons[title], title)
                }
            }
            if ["语音输入", "保存录音", "无线麦"].contains(mode) {
                assertAboveBottomRow(app.buttons["control-voice-toggle"], "voice toggle")
                assertAboveBottomRow(app.staticTexts["control-audio-status"], "audio status")
                XCTAssertLessThanOrEqual(app.buttons["control-voice-toggle"].frame.maxY,
                                         app.staticTexts["control-audio-status"].frame.minY + 1, "Voice status overlaps its button")
                XCTAssertFalse(app.buttons["control-voice-toggle"].isEnabled)
                XCTAssertEqual(app.staticTexts["control-connection-state"].label, "语音链路未就绪")
                XCTAssertTrue(app.staticTexts["control-audio-status"].label.contains("iPhone 中继"))
            }
            XCTAssertTrue(app.buttons["control-mode-picker"].isHittable)
        }
    }
    func testLargestTypeKeepsNavigationAndVoiceAccessible() {
        app.terminate()
        app.launchArguments = ["--presentation-fixture", "--largest-type-fixture"]
        app.launch()
        XCTAssertTrue(app.buttons["control-mode-picker"].waitForExistence(timeout: 8))
        capture("largest-type-home")
        openMode("保存录音")
        XCTAssertTrue(app.buttons["control-mode-picker"].isHittable)
        XCTAssertTrue(app.buttons["control-voice-toggle"].isHittable)
        let voiceFrame = app.buttons["control-voice-toggle"].frame
        let navigationFrame = app.buttons["control-mode-picker"].frame
        XCTAssertGreaterThanOrEqual(voiceFrame.minY, navigationFrame.maxY - 1, "The recording control must not cover the mode navigation")
        XCTAssertTrue(app.frame.contains(voiceFrame), "The complete recording control must stay on screen")
        capture("largest-type-recording")
        app.buttons["control-device-picker"].firstMatch.tap()
        XCTAssertTrue(app.buttons["关闭"].waitForExistence(timeout: 5))
        app.buttons["关闭"].tap()
        for (mode, titles) in [("媒体", ["上一首", "播放或暂停", "下一首", "静音"]),
                               ("电视", ["上", "左", "确认", "右", "下", "返回", "电视主页", "播放或暂停", "静音"]),
                               ("提词与阅读", ["上一段", "播放或暂停", "下一段"])] {
            openMode(mode)
            capture("largest-type-\(mode)")
            XCTAssertTrue(app.buttons["control-mode-picker"].isHittable)
            for title in titles {
                let button = app.buttons[title]
                XCTAssertTrue(button.exists, "Missing \(mode) control: \(title)")
                XCTAssertTrue(app.frame.contains(button.frame), "Clipped \(mode) control: \(title)")
            }
        }
        // On a small display the last mode must also have a usable way out.
        app.buttons["control-mode-picker"].tap()
        let close = app.buttons["关闭"].firstMatch
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 6))
        close.tap()
        XCTAssertTrue(app.buttons["control-mode-picker"].wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(app.staticTexts["reading-watch-progress"].exists)
        capture("largest-type-reading-return")
    }
    func testConnectedActionsUseOnlyTheSelectedDevice() {
        let status = app.staticTexts["control-connection-state"]
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        XCTAssertEqual(status.label, "模拟控制")
        var lastSequence = 0
        func check(_ target: String, _ action: String) {
            // A drag sends several pointer deltas. Every other gesture must
            // advance the receiver by exactly one, even on repeated page turns.
            let suffix = " \(target) \(action) taps=1"
            let predicate = action == "pointer"
                ? NSPredicate(format: "value ENDSWITH %@", suffix)
                : NSPredicate(format: "value == %@", "模拟 \(lastSequence + 1)\(suffix)")
            let finished = XCTNSPredicateExpectation(predicate: predicate, object: status)
            let result = XCTWaiter.wait(for: [finished], timeout: 12)
            guard let value = status.value as? String, value.hasSuffix(suffix),
                  let sequence = Int(value.dropFirst("模拟 ".count).prefix(while: { $0.isNumber })) else {
                XCTFail("Expected \(suffix), received \(String(describing: status.value))")
                return
            }
            XCTAssertEqual(result, .completed, "Timed out waiting for \(suffix). Last reply was \(value)")
            if action == "pointer" { XCTAssertGreaterThan(sequence, lastSequence) }
            else { XCTAssertEqual(sequence, lastSequence + 1) }
            lastSequence = sequence
        }
        func tap(_ title: String, _ target: String, _ action: String) {
            let button = app.buttons[title].firstMatch
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5), title)
            XCTAssertTrue(button.isEnabled, title)
            XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(button.frame), title)
            button.tap()
            check(target, action)
        }

        capture("watch-connected-touchpad")
        tap("control-touchpad", "mac", "click")
        let pad = app.buttons["control-touchpad"]
        let start = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.45))
        let end = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: 0.64))
        start.press(forDuration: 0.12, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.12)
        check("mac", "pointer")
        tap("右键", "mac", "secondaryClick")
        openMode("媒体")
        for (key, action) in [("上一首","previousTrack"), ("播放或暂停","playPause"),
                              ("下一首","nextTrack"), ("静音","mute")] { tap(key, "mac", action) }
        openMode("演示")
        for (key, action) in [("上一页","previousPage"), ("下一页","nextPage"),
                              ("开始 Keynote","presentationStart"), ("退出演示","presentationStop")] {
            tap(key, "mac", action)
        }
        openMode("电视")
        capture("watch-connected-tv")
        var frames: [CGRect] = []
        for (key, action) in [("返回","back"), ("上","up"), ("电视主页","home"), ("左","left"),
                              ("确认","select"), ("右","right"), ("静音","mute"), ("下","down"), ("播放或暂停","playPause")] {
            let frame = app.buttons[key].firstMatch.frame
            XCTAssertGreaterThanOrEqual(frame.height, 30, key)
            XCTAssertFalse(frames.contains(where: { $0.intersects(frame.insetBy(dx: 1, dy: 1)) }), key)
            frames.append(frame)
            tap(key, "television", action)
        }
        openMode("提词与阅读")
        XCTAssertFalse(app.buttons["上一段"].isEnabled)
        tap("下一段", "readingSession", "nextPage")
        let progress = app.staticTexts["reading-watch-progress"]
        XCTAssertTrue(progress.label.contains("2 / 3"))
        capture("watch-connected-reading")
        tap("上一段", "readingSession", "previousPage")
        tap("播放或暂停", "readingSession", "sessionPlayPause")
        tap("暂停", "readingSession", "sessionPlayPause")
        tap("下一段", "readingSession", "nextPage")
        tap("下一段", "readingSession", "nextPage")
        XCTAssertFalse(app.buttons["下一段"].isEnabled)
        tap("从头播放", "readingSession", "sessionPlayPause")
        XCTAssertTrue(progress.label.contains("1 / 3"))
        openMode("媒体")
        tap("下一首", "mac", "nextTrack")
    }

    func testAudioModesRequireTheFinalPacketAndAllowRetry() {
        XCTAssertTrue(app.buttons["control-mode-picker"].waitForExistence(timeout: 12))
        let toggle = app.buttons["control-voice-toggle"]
        let message = app.descendants(matching: .any).matching(identifier: "control-audio-status").firstMatch
        func expectStatus(_ value: String) {
            let result = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", value),
                                                    object: message)
            XCTAssertEqual(XCTWaiter.wait(for: [result], timeout: 6), .completed, "缺少 \(value)，得到 \(message.label)")
            XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 4))
            XCTAssertTrue(app.buttons["control-mode-picker"].isEnabled)
        }
        func record(_ name: String) {
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 5))
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "停止", timeout: 5))
            capture(name)
            XCTAssertFalse(app.buttons["control-device-picker"].exists)
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "control-device-locked").firstMatch.exists)
            XCTAssertFalse(app.buttons["control-mode-picker"].isEnabled)
            XCTAssertTrue(toggle.isHittable)
            XCTAssertTrue(app.frame.contains(toggle.frame))
            toggle.tap()
        }
        openMode("保存录音")
        toggle.tap()
        expectStatus("连接或目标已变化")
        record("watch-capturing-audio")
        expectStatus("拒绝了语音包")
        capture("watch-voice-rejected-tail")
        record("watch-retrying-audio")
        expectStatus("模拟录音已确认")
        capture("watch-voice-confirmed")
        openMode("无线麦")
        record("watch-microphone-active")
        expectStatus("模拟无线麦已结束")
        openMode("语音输入")
        record("watch-dictation-active")
        expectStatus("文字已输入 Mac")
    }

    func testCodexModeActuallyOpensConversations() {
        openMode("Codex 会话")
        app.buttons["control-open-conversations"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "codex-destination-entry").firstMatch.waitForExistence(timeout: 8))
        capture("codex-mode-conversation-picker")
    }

    func testMoreRetainsCustomRemoteAndCodex() {
        app.buttons["control-more"].tap()
        XCTAssertTrue(app.buttons["自定义遥控"].waitForExistence(timeout: 5))
        let codex = app.buttons.matching(identifier: "control-codex-entry").firstMatch
        XCTAssertTrue(codex.exists)
        capture("more-actions")
        codex.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "codex-destination-entry").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(identifier: "remote-deck-entry").firstMatch.waitForExistence(timeout: 5))
        capture("codex-from-control-center")
    }
}
