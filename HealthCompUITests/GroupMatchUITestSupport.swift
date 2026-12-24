import XCTest

extension XCUIApplication {
    static func launchGroupLab(
        _ setup: String, arguments: [String] = [], dark: Bool = false, largestText: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--multi-user-competition-test-lab",
            "--multi-user-competition-scenario", "group-matches",
            "-groupLab", setup,
            "-UIAccessibilityReduceMotionEnabled", "YES",
        ] + arguments
        if dark { app.launchArguments += ["-AppleInterfaceStyle", "Dark"] }
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        return app
    }

    func groupElement(_ identifier: String) -> XCUIElement {
        descendants(matching: .any)[identifier].firstMatch
    }

    func reveals(_ element: XCUIElement) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let bar = navigationBars.firstMatch
        let top = bar.exists ? bar.frame.maxY : frame.minY + 40
        let bottom = frame.maxY - 40
        let target = element.frame
        guard target.minY >= top else { return false }
        return target.height < (bottom - top) * 0.7 ? target.maxY <= bottom : target.midY < bottom
    }

    func accessibilityIssues(
        for types: XCUIAccessibilityAuditType,
        ignoring isKnown: @escaping (XCUIAccessibilityAuditIssue) -> Bool
    ) throws -> [String] {
        var issues: [String] = []
        func look() throws {
            issues = []
            try performAccessibilityAudit(for: types) { issue in
                if !isKnown(issue) {
                    issues.append("\(issue.compactDescription): \(issue.element?.label ?? "no element")")
                }
                return true
            }
        }
        do { try look() } catch let error as NSError where error.code == -56 { try look() }
        if !issues.isEmpty {
            Thread.sleep(forTimeInterval: 3)
            try look()
        }
        return issues
    }

    func dismissDialog(cancel title: String) {
        let button = buttons[title].firstMatch
        if button.exists, button.isHittable {
            button.tap()
        } else {
            let popover = popovers.firstMatch
            XCTAssertTrue(popover.exists)
            XCTAssertGreaterThan(popover.frame.minX, frame.minX)
            let outside = CGVector(
                dx: (popover.frame.minX - frame.minX) / 2, dy: popover.frame.midY - frame.minY
            )
            coordinate(withNormalizedOffset: .zero).withOffset(outside).tap()
            XCTAssertTrue(popover.waitForNonExistence(timeout: 3))
        }
    }
}
