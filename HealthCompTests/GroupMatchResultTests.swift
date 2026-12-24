#if DEBUG
import CompetitionCore
import ComposableArchitecture
import XCTest
@testable import HealthComp

@MainActor
final class GroupMatchResultTests: XCTestCase {
    func testJudgesRevealReadsEveryFormatFromTheServersPlaces() throws {
        let won = try XCTUnwrap(CompetitionJudgesBout(GroupMatchFixtures.routed(.resultFFAWon)!))
        XCTAssertEqual(won.sides.map(\.label), ["You", "Sam", "Priya", "Leo"])
        XCTAssertEqual(won.sides.map(\.place), [1, 2, 3, 4])
        XCTAssertEqual(won.sides[0].cardTotal(0) ?? 0, 1176.4, accuracy: 0.001)
        XCTAssertEqual(won.label, "Unanimous decision")
        XCTAssertEqual(won.title, "You won")
        XCTAssertEqual(won.clock.cuts.keys.sorted(), [2, 3, 4])
        XCTAssertEqual(won.clock.cuts[4] ?? 0, 0.4, accuracy: 0.001)
        XCTAssertEqual(won.clock.cuts[2] ?? 0, 1.6, accuracy: 0.001)
        XCTAssertEqual(won.clock.raise, 2.5, accuracy: 0.001)
        XCTAssertEqual(won.runningTotal(0, after: 0), 0)
        XCTAssertEqual(won.runningTotal(0, after: 1), 1176.4, accuracy: 0.001)
        XCTAssertEqual(won.runningTotal(0, after: 3), won.sides[0].total, accuracy: 0.001)
        XCTAssertEqual(won.ranking(after: 3), [0, 1, 2, 3])

        let tied = try XCTUnwrap(CompetitionJudgesBout(GroupMatchFixtures.routed(.resultFFATied)!))
        XCTAssertEqual(tied.label, "Draw")
        XCTAssertEqual(tied.title, "It’s a draw")
        XCTAssertEqual(tied.winners, [0, 1])

        let third = try XCTUnwrap(CompetitionJudgesBout(GroupMatchFixtures.routed(.resultFFATiedThird)!))
        XCTAssertEqual(third.title, "Leo won")
        XCTAssertEqual(third.clock.cuts, [3: 0.4, 2: 1])
        XCTAssertEqual(third.ranking(after: 3), [3, 1, 0, 2])

        let doubles = try XCTUnwrap(CompetitionJudgesBout(GroupMatchFixtures.routed(.resultDoubles)!))
        XCTAssertEqual(doubles.sides.map(\.label), ["You + Priya", "Sam + Leo"])
        XCTAssertEqual(doubles.fighters.map(\.name), ["You", "Priya", "Sam", "Leo"])
        XCTAssertEqual(doubles.title, "Your team won")
        XCTAssertEqual(doubles.clock, CompetitionJudgesClock())
        XCTAssertEqual(
            try XCTUnwrap(CompetitionJudgesBout(GroupMatchFixtures.routed(.resultDoublesTied)!)).title, "It’s a draw"
        )
        XCTAssertTrue(competitionJudgesAnnouncement(won).hasPrefix("You win, unanimous decision, you "))
        XCTAssertTrue(competitionJudgesAnnouncement(tied).hasPrefix("It is a draw, you "))
        XCTAssertTrue(competitionJudgesAnnouncement(third).hasPrefix("Leo wins, "))
        XCTAssertTrue(competitionJudgesAnnouncement(doubles).hasPrefix("You win, "))
        XCTAssertTrue(competitionJudgesAnnouncement(doubles).contains("you and Priya "))
        XCTAssertNil(CompetitionJudgesBout(GroupMatchFixtures.routed(.liveFFA)!))
    }

    func testJudgesRevealWithoutRingsOrWithATieForSecond() {
        func bout(_ places: [Int], cards: [[Double?]]) -> CompetitionJudgesBout {
            CompetitionJudgesBout(
                format: .freeForAll,
                fighters: places.indices.map { .init(name: "P\($0)", isYou: $0 == 0, side: $0) },
                sides: places.enumerated().map { index, place in
                    .init(label: "P\(index)", isYours: index == 0, place: place, total: Double(700 - place), cards: cards)
                },
                label: ""
            )
        }
        let second = bout([1, 2, 2, 4], cards: [])
        XCTAssertEqual(second.clock.cuts, [4: 0.4, 2: 1])
        XCTAssertEqual(second.clock.raise, 1.9, accuracy: 0.001)
        XCTAssertFalse(second.isJudged)
        XCTAssertEqual(second.runningTotal(0, after: 1), second.sides[0].total)
        let shared = bout([1, 1, 1, 4], cards: [])
        XCTAssertEqual(shared.clock.cuts, [4: 0.4])
        XCTAssertEqual(shared.clock.raise, 1.3, accuracy: 0.001)
        let even = CompetitionJudgesBout.Side(
            label: "", isYours: true, place: 1, total: 0,
            cards: [[1.11, 2.22, 3.33, 4.44, 0, 0, 0], [5.55, 5.55, 0, 0, 0, 0, 0], []]
        )
        XCTAssertEqual(even.cardTotal(0), even.cardTotal(1))
        XCTAssertNil(even.cardTotal(2))
        XCTAssertEqual(competitionJudgesVerdict(winner: [3, 2, 1.0000000001], rest: [[2, 1, 1]]), "Majority decision")
        let empty = Array(repeating: [Double?](repeating: nil, count: 7), count: 3)
        XCTAssertEqual(CompetitionJudgesBout.label(bout([1, 2, 3], cards: empty).sides), "By total points")
        XCTAssertEqual(competitionJudgesVerdict(winner: [3, 2, 1], rest: [[2, 2, 0], [1, 1, 5]]), "By total points")
        XCTAssertEqual(competitionJudgesVerdict(winner: [3, 2, 6], rest: [[2, 2, 0], [1, 1, 5]]), "Majority decision")
    }

    func testDoublesCanTieOnTheServersPlaces() {
        let match = GroupMatchFixtures.routed(.resultDoublesTied)!
        XCTAssertEqual(match.standingRows.map(\.place), [1, 1])
        XCTAssertEqual(Set(match.standingRows.map(\.centipoints)), [555_100])
    }

    func testCarryAndDaysWonComeFromTheServersResult() throws {
        let match = GroupMatchFixtures.routed(.resultDoubles)!
        XCTAssertEqual(match.frozenCarryPercent(seatID: GroupMatchFixtures.Player.you.seatID), 53)
        XCTAssertEqual(match.frozenDaysWon(by: .team(1)), 7)

        let bare = try doubles(partner: .person(profileID: UUID(), invite: .accepted), won: true)
        XCTAssertNil(bare.frozenCarryPercent(seatID: GroupMatchFixtures.Player.you.seatID))
        XCTAssertNil(bare.frozenDaysWon(by: .team(1)))
    }

    func testPartnersAreKeptApartByProfileOrBotNotName() throws {
        let sam = UUID()
        let records = GroupMatchRecord.partnerRecords([
            try doubles(partner: .person(profileID: sam, invite: .accepted), name: "Sam", won: true),
            try doubles(partner: .person(profileID: UUID(), invite: .accepted), name: "Sam", won: false),
            try doubles(partner: .person(profileID: sam, invite: .accepted), name: "Samuel", won: true),
            try doubles(partner: .person(profileID: UUID(), invite: .accepted), name: "Pacer", won: true),
            try doubles(partner: .bot(.pacer), name: "Pacer", won: false),
        ])
        XCTAssertEqual(records.map { $0.name }, ["Sam", "Sam", "Pacer", "Pacer"])
        XCTAssertEqual(records.map { $0.record }, [[2, 0, 0], [0, 1, 0], [1, 0, 0], [0, 1, 0]])
    }

    func testHistoryListsOnlyFinishedGroupMatchesNewestFirst() {
        let live = GroupMatchFixtures.routed(.liveFFA)!
        let history = GroupMatchFixtures.history
        let finished = GroupMatchRecord.finished([live] + history.reversed())
        XCTAssertEqual(finished.map(\.id), history.map(\.id))
    }

    private func doubles(
        partner: GroupMatchSeat.Occupant, name: String = "Priya", won: Bool
    ) throws -> GroupMatchPresentation {
        let you = GroupMatchFixtures.Player.you.seatID
        let seats = [
            GroupMatchSeat(id: you, number: 1, name: "You",
                           occupant: .person(profileID: UUID(), invite: .accepted), team: 1),
            GroupMatchSeat(id: UUID(), number: 2, name: name, occupant: partner, team: 1),
            GroupMatchSeat(id: UUID(), number: 3, name: "Leo",
                           occupant: .person(profileID: UUID(), invite: .accepted), team: 2),
            GroupMatchSeat(id: UUID(), number: 4, name: "Maya",
                           occupant: .person(profileID: UUID(), invite: .accepted), team: 2),
        ]
        return try GroupMatchPresentation(
            id: CompetitionID(UUID()),
            lifecycle: .completed(outcome: won ? .win : .loss, basis: .stableAcrossPostBoundaryReads, completedAt: Date()),
            format: .doubles,
            seats: seats,
            viewerSeatID: you,
            days: [try MatchDayScore(seatID: you, ordinal: 1, value: .centipoints(50_000))],
            frozenStandings: [
                GroupMatchStandingRow(subject: .team(won ? 1 : 2), place: 1, centipoints: 300_000),
                GroupMatchStandingRow(subject: .team(won ? 2 : 1), place: 2, centipoints: 200_000),
            ]
        )
    }
}
#endif
