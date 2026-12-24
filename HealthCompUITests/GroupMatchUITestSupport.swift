import XCTest

extension XCUIApplication {
    static func launchGroupLab(
        _ setup: String, arguments: [String] = [], dark: Bool = false, largestText: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--multi-user-competition-test-lab",
            "--multi-user-competition-scenario", "group-matches",
            "-healthcomp.colorHintSeen", "YES",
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

    func tapCard(_ card: XCUIElement) {
        let frame = card.frame
        let hidden = (navigationBars.firstMatch.frame.maxY - frame.minY) / frame.height
        card.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: hidden < 0.4 ? 0.45 : (hidden + 1) / 2)
        ).tap()
    }

    func groupElement(_ identifier: String) -> XCUIElement {
        descendants(matching: .any)[identifier].firstMatch
    }
}
