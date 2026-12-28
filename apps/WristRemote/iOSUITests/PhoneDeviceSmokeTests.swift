#if !targetEnvironment(simulator)
import XCTest

/// Never accepts a trust request or uses a production key mapping.
@MainActor
final class PhoneDeviceSmokeTests: XCTestCase {
    func testPracticeOnPhone() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["智表"].waitForExistence(timeout: 16))
        let entry = app.buttons["practice-phone"].firstMatch
        XCTAssertTrue(entry.wait(for: \.isHittable, toEqual: true, timeout: 8))
        entry.tap()
        let key = app.buttons["practice-pad"]
        let result = app.staticTexts["practice-result"]
        XCTAssertTrue(key.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(app.staticTexts["试按按键"].exists || app.navigationBars["试按按键"].exists)
        key.tap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "单击 · 第 1 次", timeout: 5))
        key.doubleTap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "双击 · 第 2 次", timeout: 5))
        key.press(forDuration: 0.88)
        XCTAssertTrue(result.wait(for: \.label, toEqual: "长按 · 第 3 次", timeout: 5))
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "physical-phone-local-practice"
        image.lifetime = .keepAlways
        add(image)
        app.buttons["practice-reset"].tap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "等待试按", timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["智表"].waitForExistence(timeout: 5))
    }

    func testExistingMacConnectionRespondsWithoutAnAction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let probe = app.buttons["phone-link-check"].firstMatch
        XCTAssertTrue(probe.wait(for: \.isHittable, toEqual: true, timeout: 24))
        probe.tap()
        let result = app.staticTexts["phone-link-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertTrue(result.label.contains("毫秒"))
    }
}
#endif
