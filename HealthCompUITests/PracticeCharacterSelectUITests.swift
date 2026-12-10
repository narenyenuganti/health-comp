import XCTest

final class PracticeCharacterSelectUITests: PracticeLabUITestCase {
    func testStandardFightersStartAMatchNamedBeast() {
        launchLab(setup: "starts-scheduled", coachCharactersEnabled: false)
        openSheet()
        assertRoster(chill: "Chill", pacer: "Pacer", beast: "Beast")
        XCTAssertTrue(app.buttons["competition.practice.pace.pacer"].isSelected)
        XCTAssertFalse(element("competition.practice.character.voice").exists)
        startBeastAndCheckName("Beast")
    }

    func testCoachFightersStartAMatchNamedCoachGreg() {
        launchLab(setup: "starts-scheduled", coachCharactersEnabled: true)
        openSheet()
        assertRoster(chill: "Mr Mike", pacer: "Jeff Nippahd", beast: "Coach Greg")
        startBeastAndCheckName("Coach Greg")
    }

    private func assertRoster(chill: String, pacer: String, beast: String) {
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "competition.practice.pace."))
        XCTAssertEqual(tiles.count, 4)
        for (id, name) in [("chill", chill), ("pacer", pacer), ("erratic", "Erratic"), ("beast", beast)] {
            XCTAssertEqual(app.buttons["competition.practice.pace.\(id)"].label, name)
        }
    }

    private func startBeastAndCheckName(_ name: String) {
        let beast = app.buttons["competition.practice.pace.beast"]
        scrollToElement(beast, in: sheetScroll)
        beast.tap()
        XCTAssertTrue(beast.isSelected)
        app.buttons["competition.practice.start"].tap()

        let card = sharingCard(state: "scheduled")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        scrollToElement(card)
        card.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 3))
    }
}
