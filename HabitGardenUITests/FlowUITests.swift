import XCTest

@MainActor
final class FlowUITests: XCTestCase {
    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ demo: String) -> XCUIApplication {
        executionTimeAllowance = 900
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", demo]
        app.launch()
        return app
    }

    private func capture(_ state: String, ready: String, name: String) {
        let app = launch(state)
        let element = app.descendants(matching: .any).matching(identifier: ready).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 90), state)
        sleep(1)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        keep(app, name)
    }

    func testGarden() { capture("garden", ready: "garden.share", name: "store-01-garden") }
    func testToday() { capture("today", ready: "completeGroup", name: "store-02-today") }
    func testAdd() { capture("add", ready: "customHabit", name: "store-03-add") }
    func testDetail() { capture("detail", ready: "detail.edit", name: "store-04-detail") }
    func testStats() { capture("stats", ready: "stats.report", name: "store-05-stats") }
    func testShare() { capture("share", ready: "report.image", name: "store-06-share") }
    func testPaywall() { capture("paywall", ready: "closePaywall", name: "store-07-paywall") }

    private func localized(_ language: String, _ locale: String, _ tag: String) {
        let screens = [("garden", "garden.share", "01-garden"), ("today", "completeGroup", "02-today"),
                       ("add", "customHabit", "03-add"), ("detail", "detail.edit", "04-detail"),
                       ("stats", "stats.report", "05-stats"), ("share", "report.image", "06-share"),
                       ("paywall", "closePaywall", "07-paywall")]
        for (state, ready, page) in screens {
            executionTimeAllowance = 900
            let app = XCUIApplication()
            app.launchArguments = ["-demo", state, "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: ready).firstMatch.waitForExistence(timeout: 90), state)
            sleep(1)
            keep(app, "store-\(tag)-\(page)")
            app.terminate()
        }
    }

    func testChineseScreens() { localized("zh-Hans", "zh_CN", "zh") }
    func testJapaneseScreens() { localized("ja", "ja_JP", "ja") }

    func testUndoOnlyAppearsAfterGroupCompletionAndAllowsASecondPass() {
        let app = launch("today")
        let group = app.buttons.matching(identifier: "completeGroup").firstMatch
        let undo = app.buttons["undoGroup"]
        XCTAssertTrue(group.waitForExistence(timeout: 90))
        XCTAssertFalse(undo.exists)
        for _ in 0..<2 {
            XCTAssertTrue(group.isEnabled)
            group.tap()
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: undo)
            let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == false"), object: group)
            XCTAssertEqual(XCTWaiter.wait(for: [ready, disabled], timeout: 8), .completed)
            undo.tap()
            let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: group)
            let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: undo)
            XCTAssertEqual(XCTWaiter.wait(for: [restored, removed], timeout: 8), .completed)
        }
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testCompleteGroupAndOpenCustomEditor() {
        let app = launch("today")
        let action = app.buttons.matching(identifier: "completeGroup").firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 90))
        XCTAssertTrue(action.isEnabled)
        action.tap()
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == false"), object: action)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 8), .completed)
        app.buttons["addHabit"].tap()
        let add = app.descendants(matching: .any).matching(identifier: "customHabit").firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(app.textFields["habitName"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["saveHabit"].isEnabled)
    }

    func testRewardDoesNotRepeatAfterGroupUndo() {
        let app = launch("flowers")
        let group = app.buttons["completeGroup"].firstMatch
        let collect = app.buttons["flowers.collect"]
        XCTAssertTrue(group.waitForExistence(timeout: 90))
        group.tap()
        XCTAssertTrue(collect.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["flowers.pots"].isHittable)
        keep(app, "r3-reward")
        collect.tap()
        let undo = app.buttons["undoGroup"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        undo.tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: group)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        group.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertFalse(collect.waitForExistence(timeout: 1))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testRewardToPotPurchaseAndReopenFromDetail() {
        let app = launch("flowers")
        let group = app.buttons["completeGroup"].firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 90))
        group.tap()
        let choose = app.buttons["flowers.pots"]
        XCTAssertTrue(choose.waitForExistence(timeout: 8))
        choose.tap()
        let blue = app.buttons["pot.blue"]
        let violet = app.buttons["pot.violet"]
        let confirm = app.buttons["pot.confirm"]
        XCTAssertTrue(blue.waitForExistence(timeout: 8))
        blue.tap()
        XCTAssertTrue(blue.isSelected)
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertTrue(confirm.label.contains("1"))
        violet.tap()
        XCTAssertTrue(violet.isSelected)
        XCTAssertTrue(confirm.isEnabled)
        keep(app, "r3-pot-picker")
        confirm.tap()
        let last = app.buttons["garden.plant.2"]
        XCTAssertTrue(last.waitForExistence(timeout: 8))
        last.tap()
        let change = app.buttons["detail.pot"]
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        change.tap()
        XCTAssertTrue(violet.waitForExistence(timeout: 8))
        XCTAssertTrue(violet.isSelected)
        blue.tap()
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertTrue(confirm.label.contains("21"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
