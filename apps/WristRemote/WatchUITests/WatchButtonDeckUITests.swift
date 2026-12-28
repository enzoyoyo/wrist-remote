import XCTest

/// The fixture enables only the local gesture resolver. No WCSession,
/// microphone, keychain, Mac actions or application messages are used.
@MainActor
final class WatchButtonDeckUITests: XCTestCase {
    func testAllCustomKeysHaveUnambiguousGestures() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--presentation-fixture", "--empty-catalog-fixture", "--button-deck-fixture"]
        app.launch()
        let more = app.buttons.matching(identifier: "control-more").firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        more.tap()
        let remote = app.buttons["自定义遥控"].firstMatch
        XCTAssertTrue(remote.waitForExistence(timeout: 6))
        remote.tap()
        let picker = app.buttons.matching(identifier: "remote-page-picker").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 6))
        assertToolbarGlyphIsVisible(picker)

        let direction = [("确定键", "ok"), ("上键", "up"), ("左键", "left"), ("右键", "right"), ("下键", "down")]
        let functions = [("电源键", "power"), ("返回键", "back"), ("主页键", "home"), ("菜单键", "menu"),
                         ("TV 键", "tv"), ("音量减键", "volumeDown"), ("音量加键", "volumeUp")]
        // Slide off a live key. Neither the original key nor the crossed
        // neighbour may emit a receipt; the following first tap must be #1.
        let origin = app.buttons["确定键"].firstMatch
        let neighbour = app.buttons["右键"].firstMatch
        XCTAssertTrue(origin.wait(for: \.isHittable, toEqual: true, timeout: 6))
        let center = CGVector(dx: 0.5, dy: 0.5)
        origin.coordinate(withNormalizedOffset: center)
            .press(forDuration: 0.08, thenDragTo: neighbour.coordinate(withNormalizedOffset: center),
                   withVelocity: .fast, thenHoldForDuration: 0.1)
        var count = 0
        for (page, keys) in [("方向", direction), ("功能", functions)] {
            if page == "功能" {
                app.buttons.matching(identifier: "remote-page-picker").firstMatch.tap()
                app.buttons["功能页"].firstMatch.tap()
            }
            XCTAssertTrue(app.buttons[keys[0].0].firstMatch.waitForExistence(timeout: 6))
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "watch-button-deck-" + page
            image.lifetime = .keepAlways
            add(image)
            for (label, key) in keys {
                let button = app.buttons[label].firstMatch
                XCTAssertTrue(button.isHittable, label)
                XCTAssertTrue(button.isEnabled)
                XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(button.frame), label)
                XCTAssertFalse(button.frame.intersects(picker.frame), "\(label) \(button.frame), menu \(picker.frame)")
                XCTAssertGreaterThanOrEqual(button.frame.height, 43, label)
                // A view that leaks into the top safe area can place the
                // synthesized activation point above its visible key face.
                XCTAssertLessThanOrEqual(button.frame.height, 59, "\(label) \(button.frame)")
                XCTAssertGreaterThanOrEqual(button.frame.minY, picker.frame.maxY - 1, label)
                XCTAssertGreaterThanOrEqual(button.frame.width, 43, label)
                XCTAssertFalse(app.buttons.matching(identifier: "remote-connection-settings").firstMatch.exists)
                for trigger in ["singleClick", "doubleClick", "longPress"] {
                    switch trigger {
                    case "singleClick": button.tap()
                    case "doubleClick": button.doubleTap()
                    default: button.press(forDuration: 0.9)
                    }
                    count += 1
                    let expected = "模拟回执 \(count)，\(key)，\(trigger)"
                    let check = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected),
                                                          object: button)
                    XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 4), .completed,
                                   "Expected \(expected), observed \(String(describing: button.value))")
                }
            }
        }
        XCTAssertEqual(count, 36)
    }
}
