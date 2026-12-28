#if !targetEnvironment(simulator)
import XCTest

/// Physical checks. Only tap local practice and navigation controls, never an action.
@MainActor
final class WatchDeviceSmokeTests: XCTestCase {
    func testPracticeOnWatch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let more = app.buttons["control-more"]
        XCTAssertTrue(more.wait(for: \.isHittable, toEqual: true, timeout: 18))
        more.tap()
        let entry = app.buttons["practice-watch"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        for _ in 0..<3 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        let pad = app.buttons["在这里试按"].firstMatch
        let result = app.staticTexts["practice-result"]
        XCTAssertTrue(pad.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(app.staticTexts["不会控制 Mac"].exists)
        XCTAssertTrue(app.frame.contains(pad.frame))
        pad.tap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "单击 · 第 1 次", timeout: 5))
        pad.doubleTap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "双击 · 第 2 次", timeout: 5))
        pad.press(forDuration: 0.88)
        XCTAssertTrue(result.wait(for: \.label, toEqual: "长按 · 第 3 次", timeout: 5))
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "physical-watch-local-practice"
        image.lifetime = .keepAlways
        add(image)
    }

    #if WRIST_LIVE_WATCH_CHECK
    func testLiveHomeAndModeSwitchesWithoutSendingCommands() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let status = app.staticTexts["control-connection-state"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        let connected = NSPredicate(format: "label == %@ OR label == %@", "经 iPhone", "直连 Mac")
        let ready = XCTNSPredicateExpectation(predicate: connected, object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 32), .completed)
        XCTAssertTrue(app.buttons["control-touchpad"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["右键"].firstMatch.isEnabled)

        for (mode, control) in [("媒体", "播放或暂停"), ("触控板", "control-touchpad")] {
            let picker = app.buttons["control-mode-picker"].firstMatch
            XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 6))
            picker.tap()
            let choice = app.buttons["mode-choice-" + mode].firstMatch
            XCTAssertTrue(choice.wait(for: \.isHittable, toEqual: true, timeout: 6))
            choice.tap()
            let button = app.buttons[control].firstMatch
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertTrue(button.isEnabled)
        }
        XCTAssertTrue(connected.evaluate(with: status))
    }
    #endif
}
#endif
