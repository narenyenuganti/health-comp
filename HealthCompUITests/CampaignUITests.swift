import XCTest

final class CampaignUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testPlusSheetRowStaysLockedUntilThreeMatchesFinish() {
        launch(step: "locked")
        let row = openSheetRow()
        XCTAssertFalse(row.isEnabled)
        XCTAssertTrue(row.label.contains("Title Shot"), row.label)
        XCTAssertTrue(row.label.contains("Finish 3 matches to unlock · 1 of 3"), row.label)
    }

    func testIntroSignsWithDanaThenTheFirstMorningReplyPicksTheBonus() {
        launch(step: "home")
        let row = openSheetRow()
        XCTAssertTrue(row.isEnabled)
        XCTAssertTrue(row.label.contains("New"), row.label)
        row.tap()

        XCTAssertTrue(element("campaign.intro").waitForExistence(timeout: 8))
        XCTAssertTrue(text("Your Apple Watch activity is your score.").waitForExistence(timeout: 5))
        app.buttons["campaign.intro.next"].tap()
        XCTAssertTrue(text("Everyone wants it.").waitForExistence(timeout: 3))
        app.buttons["campaign.intro.back"].tap()
        XCTAssertTrue(text("3 fighters · 3 weeks · 1 belt").waitForExistence(timeout: 3))
        app.buttons["campaign.skip"].tap()
        XCTAssertTrue(text("Three fights. One title shot.").waitForExistence(timeout: 3))
        XCTAssertTrue(text("All characters are parodies. Not affiliated with or endorsed by any real person.").exists)
        let sign = app.buttons["campaign.intro.sign"]
        XCTAssertEqual(sign.label, "Sign with Dana")
        XCTAssertTrue(waitUntil { sign.isEnabled })
        sign.tap()

        let fight = app.buttons["campaign.faceoff.fight"]
        XCTAssertTrue(waitUntil(10) { fight.exists && fight.isHittable })
        XCTAssertTrue(text("WEEK 1 · PRELIMS · NO. 3 BOUT").exists)
        fight.tap()
        XCTAssertTrue(element("campaign.match.day").waitForExistence(timeout: 5))
        XCTAssertEqual(element("campaign.match.day").label, "STARTS TOMORROW")

        nextDay()
        let watchMe = app.buttons["campaign.reply.0"]
        XCTAssertTrue(waitUntil(10) { watchMe.exists && watchMe.isHittable })
        XCTAssertTrue(watchMe.label.contains("Exercise bonus · 43 min · +25"), watchMe.label)
        XCTAssertTrue(app.buttons["campaign.reply.2"].label.contains("No bonus today"))
        watchMe.tap()
        XCTAssertTrue(element("campaign.bonus.note").waitForExistence(timeout: 3))
        XCTAssertEqual(element("campaign.bonus.note").label, "Today’s bonus: Exercise 43 min · +25")
        app.buttons["campaign.daily.continue"].tap()

        XCTAssertTrue(waitUntil { self.element("campaign.match.day").exists && self.element("campaign.match.day").label == "DAY 1 OF 7" })
        XCTAssertTrue(element("campaign.match.bonus").label.contains("46 of 43 min · your average is 28"), element("campaign.match.bonus").label)

        app.buttons["campaign.close"].tap()
        let live = app.buttons["campaign.home.live"]
        XCTAssertTrue(live.waitForExistence(timeout: 5))
        XCTAssertTrue(live.label.contains("Fight 1 · Mr Mike"), live.label)
        XCTAssertTrue(live.label.contains("Title Shot · Day 1 of 7"), live.label)
    }

    func testFightEndRanksYouAndRestDaysCanBeSkipped() {
        launch(step: "fightend", reduceMotion: true)
        XCTAssertTrue(element("campaign.end").waitForExistence(timeout: 8))
        XCTAssertTrue(element("campaign.end.judges").label.contains("Judge 3"))
        XCTAssertTrue(waitUntil { self.element("campaign.end.rank").exists })
        XCTAssertEqual(element("campaign.end.rank").label, "New rank · No. 3")
        let reply = app.buttons["campaign.reply.0"]
        XCTAssertTrue(reply.waitForExistence(timeout: 3))
        reply.tap()
        app.buttons["campaign.end.continue"].tap()

        XCTAssertTrue(element("campaign.rest").waitForExistence(timeout: 5))
        XCTAssertTrue(text("Rest days").exists)
        element("campaign.more").tap()
        app.buttons["Skip Rest Days, Fight Now"].tap()
        XCTAssertTrue(element("campaign.faceoff").waitForExistence(timeout: 5))
        XCTAssertTrue(text("WEEK 2 · CO-MAIN · NO. 1 CONTENDER BOUT").exists)
    }

    func testDailyOpenShowsYesterdayThenTheBossTalks() {
        launch(step: "daily", reduceMotion: true)
        XCTAssertTrue(element("campaign.daily").waitForExistence(timeout: 8))
        XCTAssertTrue(text("WEEK 1 · DAY 3 · YESTERDAY").waitForExistence(timeout: 3))
        XCTAssertTrue(element("campaign.daily.stamp").exists)
        let talk = app.buttons["campaign.reply.0"]
        XCTAssertTrue(talk.waitForExistence(timeout: 3))
        talk.tap()
        let pick = app.buttons["campaign.reply.2"]
        XCTAssertTrue(pick.waitForExistence(timeout: 3))
        XCTAssertTrue(pick.label.contains("No bonus today"), pick.label)
        pick.tap()
        XCTAssertEqual(element("campaign.bonus.note").label, "No bonus today. Normal scoring as always.")
        app.buttons["campaign.daily.continue"].tap()
        XCTAssertTrue(waitUntil { self.element("campaign.match.day").exists && self.element("campaign.match.day").label == "DAY 3 OF 7" })
        XCTAssertTrue(element("campaign.match.bonus").label.contains("No bonus today"))
    }

    func testRematchAndTitleNightSetPieces() {
        launch(step: "rematch", reduceMotion: true)
        XCTAssertTrue(element("campaign.faceoff.rematch").waitForExistence(timeout: 8))
        app.terminate()

        launch(step: "title", reduceMotion: true)
        XCTAssertTrue(element("campaign.title").waitForExistence(timeout: 8))
        XCTAssertTrue(element("campaign.title.badge").waitForExistence(timeout: 5))
        XCTAssertTrue(text("HFC champion").exists)
        app.buttons["campaign.end.continue"].tap()
        XCTAssertTrue(element("campaign.champion").waitForExistence(timeout: 5))
    }

    private func launch(step: String, reduceMotion: Bool = false) {
        app = XCUIApplication()
        XCUIDevice.shared.appearance = .light
        app.launchArguments = [
            "--multi-user-competition-test-lab",
            "--multi-user-competition-scenario", "practice",
            "-healthcomp.colorHintSeen", "YES",
            "-practiceLab", "with-live-match",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "--campaign-step", step,
        ] + (reduceMotion ? ["--campaign-reduce-motion"] : [])
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 10))
    }

    private func openSheetRow() -> XCUIElement {
        let open = app.buttons["competition.create.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let duel = app.buttons["competition.group.choose-players"]
        if duel.waitForExistence(timeout: 3) { duel.tap() }
        let row = app.buttons["campaign.sheet.row"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<6 where !row.isHittable && row.isEnabled {
            app.scrollViews.firstMatch.swipeUp()
        }
        return row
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

    private func waitUntil(_ timeout: TimeInterval = 6, _ condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in condition() },
            object: nil
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }
}
