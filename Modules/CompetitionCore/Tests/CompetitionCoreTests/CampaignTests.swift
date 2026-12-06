import XCTest

@testable import CompetitionCore

final class CampaignTests: XCTestCase {
    private func day(_ points: Int, move: Double = 100, exercise: Double = 100, stand: Double = 100) -> CampaignDay {
        CampaignDay(points: points, move: move, exercise: exercise, stand: stand)
    }

    private func week(_ points: Int) -> [CampaignDay?] {
        Array(repeating: day(points), count: 7)
    }

    private func state(baseline: Int = 400) -> CampaignState {
        CampaignState(fighterName: "The Quiet Storm", baseline: baseline, seed: 7)
    }

    func testStartsWithMikeOnDayOneAndProjectsTheMonth() {
        let campaign = state()
        XCTAssertEqual(campaign.phase, .fight(.mike, attempt: 1))
        XCTAssertEqual(campaign.phaseStart, 1)
        XCTAssertEqual(campaign.upcoming.map(\.start), [1, 8, 12, 19, 23, 30])
        XCTAssertEqual(campaign.upcoming.last?.phase, .finished)
        XCTAssertEqual(campaign.finaleDay, 30)
        XCTAssertEqual(CampaignState(fighterName: "", baseline: 50, seed: 1).baseline, 100)
    }

    func testPhaseHoldsUntilItsLastDayIsOver() {
        var campaign = state()
        XCTAssertFalse(campaign.advance(today: 7, days: week(600)))
        XCTAssertEqual(campaign.phase, .fight(.mike, attempt: 1))
    }

    func testWinningUnlocksCampThenTheNextChapter() {
        var campaign = state()
        XCTAssertTrue(campaign.advance(today: 8, days: week(600)))
        XCTAssertEqual(campaign.phase, .camp(next: .jeff))
        XCTAssertEqual(campaign.phaseStart, 8)
        XCTAssertEqual(campaign.results.map(\.won), [true])
        XCTAssertEqual(campaign.results.first?.daysWon, 7)
        XCTAssertFalse(campaign.advance(today: 11, days: []))
        XCTAssertTrue(campaign.advance(today: 12, days: []))
        XCTAssertEqual(campaign.phase, .fight(.jeff, attempt: 1))
        XCTAssertEqual(campaign.phaseStart, 12)
    }

    func testLosingGivesARematchWeekAndPushesTheFinaleBack() {
        var campaign = state()
        campaign.advance(today: 8, days: week(100))
        XCTAssertEqual(campaign.phase, .fight(.mike, attempt: 2))
        XCTAssertEqual(campaign.phaseStart, 8)
        XCTAssertEqual(campaign.losses, 1)
        XCTAssertEqual(campaign.finaleDay, 37)
        XCTAssertNotEqual(campaign.plan(.mike, attempt: 1), campaign.plan(.mike, attempt: 2))
    }

    func testATieIsALoss() {
        var campaign = state(baseline: 600)
        let plan = campaign.plan(.mike, attempt: 1)
        let mirrored = plan.enumerated().map { index, points -> CampaignDay? in
            index >= 3 ? day(points + 50) : day(points)
        }
        let score = campaign.score(days: mirrored)
        XCTAssertEqual(score?.youTotal, score?.bossTotal)
        campaign.advance(today: 8, days: mirrored)
        XCTAssertEqual(campaign.phase, .fight(.mike, attempt: 2))
    }

    func testThirdWinFinishesTheCampaign() {
        var campaign = state(baseline: 100)
        campaign.advance(today: 8, days: week(600))
        campaign.skipCamp(today: 9)
        campaign.advance(today: 16, days: week(600))
        campaign.advance(today: 20, days: [])
        XCTAssertEqual(campaign.phase, .fight(.greg, attempt: 1))
        campaign.advance(today: 27, days: week(600))
        XCTAssertEqual(campaign.phase, .finished)
        XCTAssertEqual(campaign.wins, 3)
        XCTAssertFalse(campaign.advance(today: 99, days: week(600)))
    }

    func testSkippingCampStartsTheNextFightToday() {
        var campaign = state()
        campaign.advance(today: 8, days: week(600))
        campaign.skipCamp(today: 9)
        XCTAssertEqual(campaign.phase, .fight(.jeff, attempt: 1))
        XCTAssertEqual(campaign.phaseStart, 9)
        XCTAssertEqual(campaign.finaleDay, 27)
        XCTAssertNil(campaign.perk)
        campaign.skipCamp(today: 10)
        XCTAssertEqual(campaign.phaseStart, 9)
    }

    func testPerkIsPickedInCampAndLastsUntilTheChapterIsWon() {
        var campaign = state()
        campaign.choosePerk(.headStart)
        XCTAssertNil(campaign.perk, "perks are picked in camp only")
        campaign.advance(today: 8, days: week(600))
        campaign.choosePerk(.headStart)
        campaign.advance(today: 12, days: [])
        XCTAssertEqual(campaign.perk, .headStart)
        let opening = campaign.score(days: [day(300)], todayProgress: 5_000)
        XCTAssertEqual(opening?.you, [350])
        campaign.advance(today: 19, days: week(0))
        XCTAssertEqual(campaign.phase, .fight(.jeff, attempt: 2))
        XCTAssertEqual(campaign.perk, .headStart, "a rematch keeps the perk")
        campaign.advance(today: 26, days: week(600))
        XCTAssertEqual(campaign.phase, .camp(next: .greg))
        XCTAssertNil(campaign.perk)
    }

    func testSecondWindAddsASixteenthOfTheBestDay() {
        var campaign = state()
        campaign.advance(today: 8, days: week(600))
        campaign.choosePerk(.secondWind)
        campaign.skipCamp(today: 8)
        let score = campaign.score(days: [day(160), day(320), day(200)])
        XCTAssertEqual(score?.you, [160, 340, 200])
    }

    func testHomeworkFromDayFourIsPlusOrMinusFifty() {
        let campaign = state()
        let plan = campaign.plan(.mike, attempt: 1)
        let days: [CampaignDay?] = [day(500), day(500), day(500), day(400), day(399), nil]
        let score = campaign.score(days: days + [day(450)], todayProgress: 10_000)!
        XCTAssertEqual(score.bossMove, [nil, nil, nil, true, false, false, nil])
        XCTAssertEqual(score.you, [500, 500, 500, 450, 399, 0, 450])
        XCTAssertEqual(Array(score.boss.prefix(3)), Array(plan.prefix(3)))
        XCTAssertEqual(score.boss[3], plan[3])
        XCTAssertEqual(score.boss[4], plan[4] + 50)
        XCTAssertEqual(score.boss[5], plan[5] + 50)
        XCTAssertEqual(score.movesBeaten, 1)
        XCTAssertEqual(score.movesSet, 3)
    }

    func testTodayRevealsTheBossLikeAPracticeBot() {
        let campaign = state()
        let half = campaign.score(days: [day(100)], todayProgress: 5_000)!
        let plan = campaign.plan(.mike, attempt: 1)
        XCTAssertEqual(half.boss, [BotWeek.revealed(seed: 7 &+ 1_000 &+ 1, mode: .chill, dayOrdinal: 1, finalPoints: plan[0], progressBasisPoints: 5_000)])
        XCTAssertLessThan(half.boss[0], plan[0])
        XCTAssertEqual(campaign.score(days: [day(100)], todayProgress: 0)?.boss, [0])
    }

    func testPeerReviewTargetsTheWeakestRingFromDayFour() {
        var campaign = state()
        campaign.advance(today: 8, days: week(600))
        campaign.skipCamp(today: 8)
        let first = Array(repeating: CampaignDay?.some(day(400, move: 120, exercise: 40, stand: 110)), count: 3)
        let early = campaign.score(days: Array(first.prefix(2)))!
        XCTAssertNil(early.weakRing)
        let later = first + [day(400, exercise: 100), day(400, exercise: 80)]
        let score = campaign.score(days: later)!
        XCTAssertEqual(score.weakRing, .exercise)
        XCTAssertEqual(score.bossMove, [nil, nil, nil, true, false])
        let plan = campaign.plan(.jeff, attempt: 1)
        XCTAssertEqual(score.boss[3], plan[3])
        XCTAssertEqual(score.boss[4], plan[4] + 50)
        XCTAssertEqual(score.you[4], 400, "peer review only ever scores for the boss")
    }

    func testGregSurgesTwiceAfterDayFourAndTheLastDayCountsDouble() {
        var campaign = state()
        campaign.advance(today: 8, days: week(600))
        campaign.skipCamp(today: 8)
        campaign.advance(today: 15, days: week(600))
        campaign.skipCamp(today: 15)
        XCTAssertEqual(campaign.phase, .fight(.greg, attempt: 1))
        let surges = campaign.surgeDays(.greg, attempt: 1)
        XCTAssertEqual(surges.count, 2)
        XCTAssertTrue(surges.allSatisfy { (4...6).contains($0) })
        XCTAssertEqual(surges, campaign.surgeDays(.greg, attempt: 1))
        XCTAssertEqual(campaign.surgeDays(.mike, attempt: 1), [])
        let plan = campaign.plan(.greg, attempt: 1)
        let score = campaign.score(days: week(300))!
        for ordinal in 1...7 {
            var expected = plan[ordinal - 1]
            if surges.contains(ordinal) { expected = min(600, expected * 5 / 4) }
            if ordinal == 7 { expected *= 2 }
            XCTAssertEqual(score.boss[ordinal - 1], expected, "day \(ordinal)")
        }
        XCTAssertEqual(score.you, [300, 300, 300, 300, 300, 300, 600])
        XCTAssertEqual(score.bossMove, Array(repeating: nil, count: 7))
    }

    func testBossesScaleToTheBaselineWithTheirBotPace() {
        let campaign = state()
        XCTAssertTrue(campaign.plan(.mike, attempt: 1).allSatisfy { (300...360).contains($0) })
        XCTAssertTrue(campaign.plan(.jeff, attempt: 1).allSatisfy { (360...440).contains($0) })
        XCTAssertTrue(campaign.plan(.greg, attempt: 1).allSatisfy { (500...600).contains($0) })
    }

    func testSideQuestsCountAMoveStreakAndExerciseDays() {
        let quests = CampaignState.sideQuests([
            day(0, move: 100, exercise: 0), day(0, move: 50, exercise: 100),
            day(0, move: 100, exercise: 100), nil,
        ])
        XCTAssertEqual(quests.map(\.progress), [1, 2])
        XCTAssertFalse(quests.contains(where: \.isDone))
        let done = CampaignState.sideQuests([day(0), day(0), day(0)])
        XCTAssertEqual(done.map(\.isDone), [true, true])
    }

    func testStateRoundTripsThroughJSON() throws {
        var campaign = state()
        campaign.advance(today: 8, days: week(600))
        campaign.choosePerk(.scoutReport)
        campaign.seen.insert("walkout.mike.1")
        let data = try JSONEncoder().encode(campaign)
        XCTAssertEqual(try JSONDecoder().decode(CampaignState.self, from: data), campaign)
    }

    func testStandingIsCloseWithinFiftyPointsOrFivePercent() {
        func standing(_ you: Int, _ boss: Int) -> CampaignFightScore.Standing {
            CampaignFightScore(you: [you], boss: [boss], bossMove: [], weakRing: nil, surgeDays: []).standing
        }
        XCTAssertEqual(standing(0, 0), .close)
        XCTAssertEqual(standing(450, 400), .close)
        XCTAssertEqual(standing(451, 400), .playerLeading)
        XCTAssertEqual(standing(400, 451), .playerBehind)
        XCTAssertEqual(standing(3000, 2860), .close)
        XCTAssertEqual(standing(3000, 2840), .playerLeading)
    }
}
