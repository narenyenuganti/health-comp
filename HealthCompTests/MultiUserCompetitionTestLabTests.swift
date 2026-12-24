#if DEBUG

import XCTest
@testable import HealthComp

final class MultiUserCompetitionTestLabTests: XCTestCase {
    func testMultiUserLaunchParserAcceptsEveryDeterministicScenario() {
        for scenario in MultiUserCompetitionTestLabScenario.allCases {
            XCTAssertEqual(
                MultiUserCompetitionTestLabLaunchParser.decision(
                    arguments: [
                        "HealthComp",
                        "--multi-user-competition-test-lab",
                        "--multi-user-competition-scenario",
                        scenario.rawValue,
                    ]
                ),
                .configured(.init(scenario: scenario))
            )
        }
    }

    func testMultiUserLaunchParserFailsClosedForInvalidArguments() {
        let cases = [
            [
                "--multi-user-competition-test-lab",
                "--multi-user-competition-scenario", "unknown",
            ],
            [
                "--multi-user-competition-test-lab",
                "--multi-user-competition-scenario",
            ],
        ]

        for arguments in cases {
            guard case .invalid = MultiUserCompetitionTestLabLaunchParser
                .decision(arguments: arguments)
            else {
                return XCTFail("Invalid multi-user lab arguments must fail closed")
            }
        }
    }
}

#endif
