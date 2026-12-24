import XCTest

final class PracticePaceSelectUITests: PracticeLabUITestCase {
    func testSelectingBeastStartsAMatchNamedBeast() {
        launchLab(setup: "starts-scheduled")
        openSheet()
        XCTAssertTrue(app.buttons["competition.practice.pace.pacer"].isSelected)
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "competition.practice.pace."))
        XCTAssertEqual(tiles.count, 4)
        for name in ["Chill", "Pacer", "Erratic", "Beast"] {
            let label = app.buttons["competition.practice.pace.\(name.lowercased())"].label
            XCTAssertTrue(label.hasPrefix("\(name), "), label)
        }

        let beast = app.buttons["competition.practice.pace.beast"]
        scrollToElement(beast, in: sheetScroll)
        beast.tap()
        XCTAssertTrue(beast.isSelected)
        app.buttons["competition.practice.start"].tap()

        let card = sharingCard(state: "scheduled")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        scrollToElement(card)
        card.tap()
        XCTAssertTrue(app.navigationBars["Beast"].waitForExistence(timeout: 3))
    }
}
