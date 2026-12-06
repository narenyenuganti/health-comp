import XCTest

final class CampaignUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testHomeCardSignsWithSalAndWalksOutToMrMike() {
        launch(step: "home")
        openFromHome()
        let sign = app.buttons["campaign.prologue.sign"]
        XCTAssertTrue(sign.waitForExistence(timeout: 5))
        XCTAssertTrue(text("All characters are parodies. Not affiliated with or endorsed by any real person.").exists)
        XCTAssertTrue(waitUntil { sign.isEnabled })
        sign.tap()

        let primary = app.buttons["campaign.map.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 5))
        XCTAssertEqual(primary.label, "Walk Out vs Mr Mike")
        primary.tap()
        app.buttons["campaign.walkout.fight"].tap()
        XCTAssertTrue(element("campaign.match.day").waitForExistence(timeout: 5))
        XCTAssertEqual(element("campaign.match.day").label, "STARTS TOMORROW")

        nextDay()
        finishReaction("mike")
        XCTAssertTrue(waitUntil { self.element("campaign.match.day").label == "DAY 1 OF 7" })
    }

    func testCampPerkNeedsAQuestAndSkippingCampStartsJeff() {
        launch(step: "camp")
        openFromHome()
        let primary = app.buttons["campaign.map.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { primary.label == "Go to Training Camp" })
        primary.tap()

        let perk = app.buttons["campaign.camp.perk.headStart"]
        XCTAssertTrue(perk.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { perk.isEnabled })
        perk.tap()
        XCTAssertTrue(perk.isSelected)

        element("campaign.more").tap()
        app.buttons["Skip Camp, Fight Now"].tap()
        XCTAssertTrue(waitUntil { primary.exists && primary.label == "Walk Out vs Jeff Nippahd" })
        primary.tap()
        XCTAssertTrue(text("Head start").waitForExistence(timeout: 5))
    }

    private func launch(step: String) {
        app = XCUIApplication()
        XCUIDevice.shared.appearance = .light
        app.launchArguments = [
            "--multi-user-competition-test-lab",
            "--multi-user-competition-scenario", "practice",
            "-healthcomp.colorHintSeen", "YES",
            "-practiceLab", "with-live-match",
            "--campaign-step", step,
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 8))
    }

    private func openFromHome() {
        let open = app.buttons["campaign.home.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        for _ in 0..<5 where !open.isHittable {
            app.swipeUp()
        }
        open.tap()
    }

    private func finishReaction(_ boss: String) {
        let reaction = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "campaign.cutscene.\(boss).")).firstMatch
        XCTAssertTrue(reaction.waitForExistence(timeout: 5), boss)
        app.buttons["campaign.cutscene.continue"].tap()
        XCTAssertTrue(reaction.waitForNonExistence(timeout: 5), boss)
    }

    private func nextDay() {
        element("campaign.more").tap()
        app.buttons["Next Day (Test Lab)"].tap()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func text(_ label: String) -> XCUIElement {
        app.staticTexts[label].firstMatch
    }

    private func waitUntil(_ condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in condition() },
            object: nil
        )
        return XCTWaiter.wait(for: [expectation], timeout: 6) == .completed
    }
}
