import XCTest

final class WhatItTakesUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let lightDefault = ["-AppleInterfaceStyle", "Light",
                                       "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
        app = nil
    }

    func testWhatItTakesPanelForEveryRemoteState() {
        launchRemote(Self.lightDefault)
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 8))
        XCTAssertFalse(takes.exists)

        let shown: [(name: String, status: String, dayOrdinal: Int, label: String)] = [
            ("Sam", "Day 5 of 7", 5,
             "39 points to take the lead. About 240 kilocalories of Move or 12 minutes of Exercise."),
            ("Bartholomew", "Day 3 of 7", 3,
             "50 points to take the lead. About 180 kilocalories of Move and 6 minutes of Exercise."),
            ("Morgan", "Day 4 of 7", 4,
             "39 points to take the lead. About 12 minutes of Move Time or 12 minutes of Exercise."),
            ("Devon", "Day 6 of 7", 6, "1 point to take the lead. About 1 minute of Exercise."),
            ("Priya", "Last day", 7,
             "Out of reach today. Priya is 380 points ahead and you have 110 points left in Move and Exercise today."),
            ("Quinn", "Day 6 of 7", 6, "Out of reach today. All square, and you’ve reached today’s cap."),
            ("Riley", "Day 5 of 7", 5,
             "Out of reach today. Riley is 20 points ahead and Move and Exercise are at the 200% cap."),
        ]
        for match in shown {
            open(match.name)
            XCTAssertTrue(waitForStatus(match.status), match.name)
            XCTAssertTrue(takes.waitForExistence(timeout: 3), match.name)
            XCTAssertEqual(takes.label, match.label)
            XCTAssertEqual(allTakes.count, 1, "\(match.name): one panel")
            let rings = app.otherElements["competition.ownerRings"]
            XCTAssertTrue(rings.exists, match.name)
            XCTAssertLessThan(takes.frame.maxY, rings.frame.minY, "\(match.name): above the rings")
            XCTAssertNotEqual(takes.elementType, .button, "not tappable")
            let dayOne = app.buttons["competition.strip.day.1"]
            XCTAssertTrue(dayOne.waitForExistence(timeout: 3), match.name)
            dayOne.tap()
            XCTAssertFalse(takes.exists, match.name)
            let todayStrip = app.buttons["competition.strip.day.\(match.dayOrdinal)"]
            XCTAssertTrue(todayStrip.waitForExistence(timeout: 3), match.name)
            todayStrip.tap()
            XCTAssertTrue(takes.waitForExistence(timeout: 3), match.name)
            goHome()
        }

        let hidden: [(name: String, why: String)] = [
            ("Harper", "Points use an earlier reading. Your rings have changed since."),
            ("Avery", "These points haven’t synced yet."),
            ("Jordan", "You lead by"),
        ]
        for match in hidden {
            open(match.name)
            let rings = app.otherElements["competition.ownerRings"]
            XCTAssertTrue(rings.waitForExistence(timeout: 3), match.name)
            if match.name == "Jordan" {
                XCTAssertTrue(staticText(beginningWith: "You lead by").exists)
            } else {
                XCTAssertTrue(rings.label.contains(String(match.why.dropLast())), rings.label)
                XCTAssertTrue(staticText(beginningWith: "\(match.name) leads by").exists)
            }
            XCTAssertFalse(takes.exists, "\(match.name): \(match.why)")
            goHome()
        }
    }

    func testPastDayInStripNeverShowsThePanel() {
        launchRemote(Self.lightDefault)
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 8))
        open("Sam")
        XCTAssertTrue(takes.waitForExistence(timeout: 3))
        let pastDay = app.buttons["competition.strip.day.4"]
        XCTAssertTrue(pastDay.waitForExistence(timeout: 3))
        pastDay.tap()
        XCTAssertTrue(app.otherElements["competition.dayPair.you"].waitForExistence(timeout: 3))
        XCTAssertFalse(takes.exists)
        let today = app.buttons["competition.strip.day.5"]
        XCTAssertTrue(today.waitForExistence(timeout: 3))
        today.tap()
        XCTAssertTrue(app.otherElements["competition.ownerRings"].waitForExistence(timeout: 3))
        XCTAssertTrue(takes.waitForExistence(timeout: 3))
        XCTAssertEqual(allTakes.count, 1)
    }

    func testWhatItTakesScreenshotMatrix() throws {
        for appearance in ["Light", "Dark"] {
            for (size, category) in [("default", "UICTContentSizeCategoryL"),
                                     ("xs", "UICTContentSizeCategoryXS"),
                                     ("ax5", "UICTContentSizeCategoryAccessibilityXXXL")] {
                let suffix = "\(appearance.lowercased())-\(size)"
                let arguments = ["-AppleInterfaceStyle", appearance,
                                 "-UIPreferredContentSizeCategoryName", category]
                launchRemote(arguments)
                XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 8))
                for (name, screen) in [("Sam", "takes-reachable"),
                                       ("Bartholomew", "takes-split-long-name"),
                                       ("Morgan", "takes-move-time"),
                                       ("Devon", "takes-level-one-ring"),
                                       ("Priya", "takes-out-of-reach"),
                                       ("Quinn", "takes-level-at-cap"),
                                       ("Riley", "takes-rings-capped")] {
                    open(name)
                    XCTAssertTrue(takes.waitForExistence(timeout: 3), name)
                    try captureWholePanel("\(screen)-\(suffix)")
                    goHome()
                }
            }
        }
    }

    private func captureWholePanel(_ name: String) throws {
        XCTAssertTrue(bringIntoView(takes), "\(name): panel on screen under the bar")
        capture(name)
        if takes.frame.maxY > app.windows.firstMatch.frame.maxY - 40 {
            XCTAssertTrue(bringIntoView(takes, bottom: true), "\(name): panel bottom on screen")
            capture("\(name)-bottom")
        }
        try app.performAccessibilityAudit(for: [.textClipped, .contrast]) { issue in
            issue.element?.identifier != "competition.takes"
        }
    }

    private var takes: XCUIElement { app.descendants(matching: .any)["competition.takes"] }
    private var allTakes: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "competition.takes")
    }

    private func launchRemote(_ appearanceArguments: [String]) {
        relaunch(arguments: [
            "--multi-user-competition-test-lab",
            "--multi-user-competition-scenario", "what-it-takes",
        ], appearanceArguments)
    }

    private func relaunch(arguments: [String], _ appearanceArguments: [String]) {
        if app.state != .notRunning { app.terminate() }
        app = XCUIApplication()
        XCUIDevice.shared.appearance = appearanceArguments.contains("Dark") ? .dark : .light
        app.launchArguments = arguments + ["-healthcomp.colorHintSeen", "YES"] + appearanceArguments
        app.launch()
    }

    private func open(_ name: String) {
        let card = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "competition.sharing.", name)
        ).firstMatch
        scrollToElement(card)
        card.tap()
        if !app.buttons["competition.strip.day.1"].waitForExistence(timeout: 3), card.isHittable { card.tap() }
        XCTAssertTrue(app.buttons["competition.strip.day.1"].waitForExistence(timeout: 3), name)
    }

    private func goHome() {
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 3))
    }

    private func waitForStatus(_ prefix: String, timeout: TimeInterval = 5) -> Bool {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "competition.status", prefix)
        ).firstMatch.waitForExistence(timeout: timeout)
    }

    private func staticText(beginningWith prefix: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    @discardableResult
    private func bringIntoView(_ element: XCUIElement, bottom showsBottom: Bool = false) -> Bool {
        let window = app.windows.firstMatch
        let navigationBar = app.navigationBars.firstMatch
        func offset() -> CGFloat {
            let top = navigationBar.frame.maxY + 8
            let bottom = window.frame.maxY - 40
            let frame = element.frame
            if showsBottom { return frame.maxY > bottom ? frame.maxY - bottom + 20 : 0 }
            if frame.minY < top { return frame.minY - top - 20 }
            if frame.height <= bottom - top - 60 { return frame.maxY > bottom ? frame.maxY - bottom + 20 : 0 }
            return frame.minY > top + 80 ? frame.minY - top - 20 : 0
        }
        for _ in 0..<20 {
            let move = min(180, max(-180, offset()))
            if move == 0 { return true }
            let height = window.frame.height
            let start: CGFloat = move > 0 ? 0.92 : 0.7
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
                .press(
                    forDuration: 0.05,
                    thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start - move / height)),
                    withVelocity: .slow,
                    thenHoldForDuration: 0.2
                )
        }
        return offset() == 0
    }

    private func scrollToElement(_ element: XCUIElement) {
        for _ in 0..<24 {
            if element.exists, element.isHittable, app.frame.contains(element.frame) { return }
            let collectionView = app.collectionViews.firstMatch
            let scrollView = app.scrollViews.firstMatch
            let surface: XCUIElement = collectionView.exists
                ? collectionView : (scrollView.exists ? scrollView : app)
            let earlier = element.exists && element.frame != .zero && element.frame.midY < surface.frame.midY
            surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: earlier ? 0.3 : 0.7))
                .press(forDuration: 0.05,
                       thenDragTo: surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: earlier ? 0.55 : 0.45)))
        }
        XCTAssertTrue(element.exists)
        XCTAssertTrue(element.isHittable)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
