import XCTest

@MainActor
final class WristPhoneUITests: XCTestCase {
    private let keys = ["power", "up", "menu", "left", "ok", "right",
                        "back", "down", "home", "volumeDown", "tv", "volumeUp"]

    override func setUp() { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where !element.exists || !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "Unreachable control \(element)")
    }

    func testLastWatchRoundTripIsHistoryEvenWhenTheWatchSleeps() {
        let app = launch("--wristremote-ui-preview", "--watch-return-fixture", "--sleeping-watch")
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "请解锁手表", "上次与 Mac 往返")
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["phone-link-check"].isHittable)
        capture(app, "phone-return-as-history")
        app.terminate()
        let awake = launch("--wristremote-ui-preview", "--watch-return-fixture")
        let connected = awake.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "已连接", "上次与 Mac 往返")
        ).firstMatch
        XCTAssertTrue(connected.waitForExistence(timeout: 12))
        capture(awake, "phone-watch-return")
    }

    func testPracticeUsesAllGesturesOfflineAndDoesNotEnableTheRemote() {
        let app = launch("--wristremote-ui-preview")
        XCTAssertTrue(app.navigationBars["智表"].waitForExistence(timeout: 12))
        let practice = app.buttons["practice-phone"].firstMatch
        XCTAssertTrue(practice.wait(for: \.isHittable, toEqual: true, timeout: 5))
        practice.tap()
        let pad = app.buttons["practice-pad"]
        let result = app.staticTexts["practice-result"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        pad.tap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "单击 · 第 1 次", timeout: 4))
        pad.doubleTap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "双击 · 第 2 次", timeout: 4))
        pad.press(forDuration: 0.82)
        XCTAssertTrue(result.wait(for: \.label, toEqual: "长按 · 第 3 次", timeout: 4))
        capture(app, "phone-practice")
        app.buttons["practice-reset"].tap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "等待试按", timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()
        let remote = app.buttons["open-phone-remote"]
        XCTAssertTrue(remote.waitForExistence(timeout: 3))
        remote.tap()
        XCTAssertTrue(app.buttons["phone-remote-power"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["phone-remote-power"].isEnabled)
        XCTAssertTrue(app.buttons["remote-practice"].isHittable)
    }

    func testDragOutsidePracticeKeyCancelsBeforeTheNextTap() {
        let app = launch("--wristremote-ui-preview")
        let entry = app.buttons["practice-phone"]
        XCTAssertTrue(entry.wait(for: \.isHittable, toEqual: true, timeout: 8))
        entry.tap()
        let pad = app.buttons["practice-pad"]
        let result = app.staticTexts["practice-result"]
        XCTAssertTrue(pad.wait(for: \.isHittable, toEqual: true, timeout: 6))
        let origin = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let edge = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        origin.press(forDuration: 0.05, thenDragTo: edge)
        let action = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "等待试按"),
                                               object: result)
        action.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [action], timeout: 1.3), .completed)
        pad.tap()
        XCTAssertTrue(result.wait(for: \.label, toEqual: "单击 · 第 1 次", timeout: 5))
    }

    func testOfflineRemoteNeverSendsAndInvalidPairingLinkStaysOnScreen() {
        let app = launch("--wristremote-ui-preview")
        let remote = app.buttons["open-phone-remote"]
        XCTAssertTrue(remote.waitForExistence(timeout: 12))
        capture(app, "phone-home-offline")
        remote.tap()
        let first = app.buttons["phone-remote-power"]
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        for key in keys {
            let button = app.buttons["phone-remote-" + key]
            if !button.exists { app.swipeUp() }
            XCTAssertTrue(button.exists, key)
            XCTAssertFalse(button.isEnabled, key)
        }
        capture(app, "phone-remote-offline")
        let pair = app.buttons["remote-pair"]
        if !pair.isHittable { app.swipeDown() }
        pair.tap()
        let input = app.textFields["pairing-link-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let menu = app.staticTexts["pairing-mac-menu"]
        XCTAssertTrue(menu.label.contains("配对 iPhone 或 iPad…"))
        XCTAssertTrue(app.frame.contains(menu.frame))
        let submit = app.buttons["pairing-link-connect"]
        XCTAssertFalse(submit.isEnabled)
        let clear = app.buttons["pairing-link-clear"]
        XCTAssertFalse(clear.exists)
        input.tap()
        app.typeText("wristremote://pair?version=8")
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 4))
        let endEditing = app.buttons["pairing-end-editing"]
        XCTAssertTrue(endEditing.wait(for: \.isHittable, toEqual: true, timeout: 4))
        endEditing.tap()
        XCTAssertTrue(endEditing.waitForNonExistence(timeout: 4))
        submit.tap()
        let error = app.staticTexts["link-validation-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "wristremote://pair?version=8")
        XCTAssertTrue(clear.isHittable)
        XCTAssertGreaterThanOrEqual(clear.frame.width, 44)
        XCTAssertGreaterThanOrEqual(clear.frame.height, 44)
        capture(app, "phone-invalid-link")
        clear.tap()
        XCTAssertTrue(error.waitForNonExistence(timeout: 4))
        XCTAssertTrue(clear.waitForNonExistence(timeout: 4))
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: false, timeout: 4))
        XCTAssertTrue(endEditing.wait(for: \.isHittable, toEqual: true, timeout: 4))
        app.typeText("invalid")
        XCTAssertEqual(input.value as? String, "invalid")
        endEditing.tap()
        XCTAssertTrue(endEditing.waitForNonExistence(timeout: 4))
        XCTAssertTrue(submit.isEnabled)
        submit.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(input.isHittable)
        XCTAssertTrue(app.navigationBars["连接 Mac"].exists)
    }

    func testPairingHelpAndClearRemainReachableWithLargeText() {
        let app = launch("--wristremote-ui-preview", "-UIPreferredContentSizeCategoryName",
                         "UICTContentSizeCategoryAccessibilityXL")
        XCTAssertTrue(app.navigationBars["智表"].waitForExistence(timeout: 12))
        click("open-pairing", in: app)
        let menu = app.staticTexts["pairing-mac-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 6))
        XCTAssertTrue(menu.label.contains("配对 iPhone 或 iPad…"))
        XCTAssertTrue(app.frame.contains(menu.frame))
        capture(app, "phone-pairing-large-type")
        let input = app.textFields["pairing-link-input"]
        reveal(input, in: app)
        input.tap()
        app.typeText("short")
        let done = app.buttons["pairing-end-editing"]
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        let clear = app.buttons["pairing-link-clear"]
        reveal(clear, in: app)
        XCTAssertFalse(clear.frame.intersects(input.frame))
        XCTAssertTrue(app.frame.contains(clear.frame))
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 5))
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
        done.tap()
        let submit = app.buttons["pairing-link-connect"]
        if !submit.exists { app.swipeUp() }
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        XCTAssertFalse(submit.isEnabled)
    }

    func testEachKeySendsExactlyOneReceiptForEachGesture() {
        let app = launch("--wristremote-ui-preview-remote", "--simulated-receipts")
        let receipt = app.staticTexts["phone-remote-receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 12))
        var count = 0
        for key in keys {
            let button = app.buttons["phone-remote-" + key]
            reveal(button, in: app)
            XCTAssertTrue(button.isEnabled)
            for gesture in ["单击", "双击", "长按"] {
                switch gesture {
                case "双击": button.doubleTap()
                case "长按": button.press(forDuration: 0.82)
                default: button.tap()
                }
                count += 1
                let predicate = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                            gesture + "已执行", "模拟回执 \(count)，")
                let result = XCTNSPredicateExpectation(predicate: predicate, object: receipt)
                XCTAssertEqual(XCTWaiter.wait(for: [result], timeout: 8), .completed,
                               "\(key) / \(gesture), expected receipt \(count), found \(receipt.label)")
                XCTAssertTrue(app.frame.contains(receipt.frame))
                if key == "ok" && gesture == "双击" { capture(app, "phone-remote-confirmed") }
            }
        }
        XCTAssertEqual(count, 36)
    }

    func testPhoneReaderBoundariesSpeedReplayAndStop() {
        let app = launch("--reading-session-preview")
        XCTAssertTrue(app.staticTexts["1 / 3"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["reading-previous"].isEnabled)
        app.buttons["reading-faster"].tap()
        XCTAssertEqual(app.staticTexts["reading-speed"].label, "1.1×")
        app.buttons["reading-slower"].tap()
        XCTAssertEqual(app.staticTexts["reading-speed"].label, "1.0×")
        app.buttons["reading-next"].tap()
        app.buttons["reading-next"].tap()
        XCTAssertFalse(app.buttons["reading-next"].isEnabled)
        XCTAssertEqual(app.buttons["reading-play"].label, "从头播放")
        capture(app, "phone-reader-at-end")
        app.buttons["reading-play"].tap()
        XCTAssertTrue(app.staticTexts["1 / 3"].exists)
        XCTAssertEqual(app.buttons["reading-play"].label, "暂停")
        app.buttons["reading-play"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let finish = app.buttons["结束会话"]
        XCTAssertTrue(finish.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(app.buttons["reading-play"].isHittable)
        XCTAssertTrue(app.frame.width > app.frame.height)
        let mirror = app.buttons["reading-mirror"]
        XCTAssertTrue(mirror.isHittable)
        mirror.tap()
        XCTAssertTrue(mirror.wait(for: \.isSelected, toEqual: true, timeout: 4))
        let screen = XCUIScreen.main.screenshot()
        let image = XCTAttachment(screenshot: screen)
        image.name = "phone-reader-landscape"
        image.lifetime = .keepAlways
        add(image)
        let bounds = app.frame.insetBy(dx: -1, dy: -1)
        for control in [finish, mirror, app.buttons["reading-play"], app.buttons["reading-faster"],
                        app.buttons["reading-slower"], app.buttons["reading-next"], app.buttons["reading-previous"]] {
            XCTAssertTrue(bounds.contains(control.frame), "横屏按钮越界 \(control.label) \(control.frame) / \(bounds)")
        }
        XCTAssertFalse(mirror.frame.intersects(app.buttons["reading-play"].frame))
        mirror.tap()
        XCTAssertTrue(mirror.wait(for: \.isSelected, toEqual: false, timeout: 4))
        app.buttons["reading-next"].tap()
        XCTAssertTrue(app.staticTexts["2 / 3"].exists)
        finish.tap()
        XCTAssertTrue(app.buttons["reading-start"].waitForExistence(timeout: 5))
    }

    private func openMappings(rejectFirstEdit: Bool = false) -> XCUIApplication {
        let app = rejectFirstEdit
            ? launch("--wristremote-ui-preview", "--mapping-fixture", "--reject-profile-once")
            : launch("--wristremote-ui-preview", "--mapping-fixture")
        XCTAssertTrue(app.navigationBars["智表"].waitForExistence(timeout: 12))
        let customize = app.buttons["open-customization"]
        if name.contains("testActionSearch") { capture(app, "phone-home-ready") }
        XCTAssertTrue(customize.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.frame.insetBy(dx: 0, dy: 16).contains(customize.frame))
        customize.tap()
        XCTAssertTrue(app.navigationBars["按键与手感"].waitForExistence(timeout: 8))
        return app
    }

    private func click(_ id: String, in app: XCUIApplication) {
        let button = app.buttons[id]
        if !button.waitForExistence(timeout: 2) || !button.isHittable {
            reveal(button, in: app)
        }
        button.tap()
    }

    func testMappingDraftRequiresExplicitApplicationAndKeepsCancelledChangesOut() {
        let app = openMappings()
        click("mapping-power", in: app)
        let single = app.buttons["edit-action-singleClick"]
        XCTAssertTrue(single.waitForExistence(timeout: 5))
        let original = single.label
        single.tap()
        click("choose-action-openCustomApplication", in: app)
        let save = app.buttons["binding-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        click("choose-app-AAAA0000-1111-2222-3333-444444444444", in: app)
        XCTAssertTrue(save.isEnabled)
        click("binding-cancel", in: app)
        XCTAssertTrue(app.navigationBars["单击"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(single.waitForExistence(timeout: 5))
        XCTAssertEqual(single.label, original)
        XCTAssertFalse(app.buttons["edit-value-singleClick"].exists)
        single.tap()
        click("choose-action-openCustomApplication", in: app)
        click("choose-app-BBBB0000-1111-2222-3333-444444444444", in: app)
        capture(app, "phone-binding-explicit-selection")
        click("binding-save", in: app)
        let value = app.buttons["edit-value-singleClick"]
        XCTAssertTrue(value.waitForExistence(timeout: 6))
        XCTAssertTrue(value.label.contains("Beta Slides"), value.label)
        value.tap()
        click("choose-app-AAAA0000-1111-2222-3333-444444444444", in: app)
        click("binding-cancel", in: app)
        XCTAssertTrue(value.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(value.label.contains("Beta Slides"), value.label)
        capture(app, "phone-binding-committed")
    }

    func testFailedMappingCanRetryWithoutRepeatingTheAction() {
        let app = openMappings(rejectFirstEdit: true)
        click("mapping-power", in: app)
        click("edit-action-singleClick", in: app)
        click("choose-action-commandReturn", in: app)
        XCTAssertTrue(app.buttons["edit-action-singleClick"].waitForExistence(timeout: 6))
        app.navigationBars.buttons.firstMatch.tap()
        let retry = app.buttons["retry-profile"]
        XCTAssertTrue(retry.waitForExistence(timeout: 7))
        if !retry.isHittable { app.swipeDown() }
        capture(app, "phone-profile-retry")
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 6))
        let ready = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "已同步")).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["mapping-power"].label.contains("⌘Return"))
        capture(app, "phone-profile-recovered")
    }

    func testPrivateNetworkRowAndSwitchStayInSyncAndClearStaleErrors() {
        let app = launch("--wristremote-ui-preview")
        XCTAssertTrue(app.navigationBars["智表"].waitForExistence(timeout: 12))
        // A sliver under the home indicator can still report isHittable.
        // Bring the whole settings row into view before the single tap.
        let row = app.buttons["open-private-network"]
        if !row.exists || row.frame.maxY > app.frame.maxY - 34 { app.swipeUp() }
        click("open-private-network", in: app)
        let toggle = app.descendants(matching: .any).matching(identifier: "private-path-toggle").firstMatch
        let field = app.textFields["private-network-host"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        XCTAssertTrue(field.exists)
        XCTAssertFalse(field.isEnabled)
        toggle.tap()
        XCTAssertTrue(field.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        click("private-network-save", in: app)
        let error = app.staticTexts["private-network-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 4))
        capture(app, "phone-private-network-required")
        field.tap()
        field.typeText("invalid\n")
        XCTAssertTrue(error.waitForNonExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "invalid")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        click("private-network-save", in: app)
        XCTAssertTrue(error.waitForExistence(timeout: 4))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(field.wait(for: \.isEnabled, toEqual: false, timeout: 5))
        XCTAssertTrue(error.waitForNonExistence(timeout: 4))
    }

    func testActionSearchLeavesCustomControlsAndLastRowTappable() {
        let app = openMappings()
        click("mapping-power", in: app)
        click("edit-action-longPress", in: app)
        let search = app.searchFields["搜索动作或快捷键"]
        let shortcut = app.buttons["choose-action-customShortcut"]
        let application = app.buttons["choose-action-openCustomApplication"]
        XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(shortcut.isHittable)
        XCTAssertTrue(application.isHittable)
        capture(app, "phone-actions")
        XCTAssertLessThanOrEqual(search.frame.maxY, shortcut.frame.minY)
        let last = app.buttons["choose-action-nextCommandRight"]
        reveal(last, in: app)
        capture(app, "phone-last-action")
        if search.exists { XCTAssertFalse(search.frame.intersects(last.frame)) }
        last.tap()
        let action = app.buttons["edit-action-longPress"]
        XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(action.label.contains("Command-Right"), action.label)
        action.tap()
        XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 6))
        search.tap()
        app.typeText("tab")
        let result = app.buttons["choose-action-appSwitcher"]
        XCTAssertTrue(result.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertFalse(shortcut.exists)
        result.tap()
        XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(action.label.contains("Command-Tab"), action.label)
    }

    func testSearchForF12PreservesTheDraftModifier() {
        let app = openMappings()
        click("mapping-power", in: app)
        click("edit-action-longPress", in: app)
        click("choose-action-customShortcut", in: app)
        let shift = app.descendants(matching: .any).matching(identifier: "shortcut-modifier-131072").firstMatch
        XCTAssertTrue(shift.wait(for: \.isHittable, toEqual: true, timeout: 6))
        shift.tap()
        click("shortcut-key", in: app)
        // The presenting action list still has a search field behind the editor.
        let search = app.searchFields["搜索按键，如 F12、回车、方向键"]
        XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 6))
        search.tap()
        app.typeText("f12")
        let f12 = app.buttons["shortcut-option-111"]
        XCTAssertTrue(f12.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertFalse(app.buttons["shortcut-option-36"].exists)
        capture(app, "phone-find-f12")
        f12.tap()
        click("binding-save", in: app)
        let value = app.buttons["edit-value-longPress"]
        XCTAssertTrue(value.waitForExistence(timeout: 6))
        XCTAssertTrue(value.label.contains("⇧F12"), value.label)
    }

    func testFavoritesSwapAndShortcutDraftCommitsOnce() {
        let app = openMappings()
        let feedback = app.descendants(matching: .any).matching(identifier: "phone-feedback").firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 6))
        let original = feedback.value as? String
        XCTAssertNotNil(original)
        feedback.tap()
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", original ?? ""), object: feedback
        )
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 4), .completed)
        click("favorite-slot-0", in: app)
        click("favorite-choice-home", in: app)
        XCTAssertTrue(app.buttons["favorite-slot-0"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["favorite-slot-0"].label.contains("主页"))
        XCTAssertTrue(app.buttons["favorite-slot-1"].label.contains("返回"))
        click("mapping-power", in: app)
        click("edit-action-singleClick", in: app)
        click("choose-action-disabled", in: app)
        click("edit-action-longPress", in: app)
        click("choose-action-customShortcut", in: app)
        click("shortcut-key", in: app)
        click("shortcut-option-48", in: app)
        let command = app.descendants(matching: .any).matching(identifier: "shortcut-modifier-1048576").firstMatch
        XCTAssertTrue(command.waitForExistence(timeout: 6))
        command.tap()
        capture(app, "phone-shortcut-draft")
        click("binding-save", in: app)
        let value = app.buttons["edit-value-longPress"]
        XCTAssertTrue(value.waitForExistence(timeout: 6))
        XCTAssertTrue(value.label.contains("⌘Tab"), value.label)
        value.tap()
        XCTAssertTrue(command.waitForExistence(timeout: 6))
        command.tap()
        click("binding-cancel", in: app)
        XCTAssertTrue(value.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(value.label.contains("⌘Tab"), value.label)
        app.navigationBars.buttons.firstMatch.tap()
        let power = app.buttons["mapping-power"]
        XCTAssertTrue(power.waitForExistence(timeout: 6))
        XCTAssertTrue(power.label.contains("长按 · ⌘Tab"), power.label)
        capture(app, "phone-favorites-and-fallback")
    }

    func testPhoneHomeReadingAndCustomizationRemainAccessibleAtLargeType() {
        let app = launch("--wristremote-ui-preview", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL")
        let reader = app.buttons["open-reader"]
        XCTAssertTrue(app.navigationBars["智表"].waitForExistence(timeout: 12))
        reveal(reader, in: app)
        reader.tap()
        let start = app.buttons["reading-start"]
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 8))
        start.tap()
        capture(app, "phone-reader-started-large-type")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-detail").firstMatch.waitForExistence(timeout: 5))
        capture(app, "phone-reader-needs-mac")
        app.navigationBars.buttons.firstMatch.tap()
        let customize = app.buttons["open-customization"]
        reveal(customize, in: app)
        customize.tap()
        XCTAssertTrue(app.navigationBars["按键与手感"].waitForExistence(timeout: 5))
        capture(app, "phone-customization-large-type")
    }
}
