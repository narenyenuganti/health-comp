import XCTest

@testable import CompetitionCore

final class CampaignTests: XCTestCase {
    private func day(
        _ points: Int,
        move: Double = 100,
        exercise: Double = 100,
        stand: Double = 100,
        minutes: Double? = nil,
        hours: Double? = nil,
        kcal: Double? = nil
    ) -> CampaignDay {
        CampaignDay(
            points: points, move: move, exercise: exercise, stand: stand,
            moveValue: kcal, exerciseMinutes: minutes, standHours: hours
        )
    }

    private func week(_ points: Int) -> [CampaignDay?] {
        Array(repeating: day(points), count: 7)
    }

    private let averages = CampaignAverages(move: 480, exercise: 28, stand: 9, weakestRing: .stand)

    private func state(baseline: Int = 400) -> CampaignState {
        CampaignState(fighterName: "The Quiet Storm", baseline: baseline, seed: 7, averages: averages)
    }

    func testUnlocksAfterThreeFinishedMatches() {
        XCTAssertEqual(CampaignUnlock.progress(finished: 0), 0)
        XCTAssertEqual(CampaignUnlock.progress(finished: 2), 2)
        XCTAssertEqual(CampaignUnlock.progress(finished: 9), 3)
        XCTAssertEqual(CampaignUnlock.progress(finished: -1), 0)
        XCTAssertFalse(CampaignUnlock.isUnlocked(finished: 2))
        XCTAssertTrue(CampaignUnlock.isUnlocked(finished: 3))
    }

    func testStartsWithMikeAndRunsTwentyNineDaysWhenEveryFightIsWon() {
        var campaign = state(baseline: 100)
        XCTAssertEqual(campaign.phase, .fight(.mike, attempt: 1))
        XCTAssertEqual(campaign.rank, .unranked)
        XCTAssertFalse(campaign.advance(today: 7, days: week(600)))
        XCTAssertTrue(campaign.advance(today: 8, days: week(600)))
        XCTAssertEqual(campaign.phase, .rest(next: .jeff))
        XCTAssertEqual(campaign.rank, .third)
        XCTAssertFalse(campaign.advance(today: 11, days: []))
        XCTAssertTrue(campaign.advance(today: 12, days: []))
        XCTAssertEqual(campaign.phase, .fight(.jeff, attempt: 1))
        XCTAssertEqual(campaign.phaseStart, 12)
        campaign.advance(today: 19, days: week(600))
        XCTAssertEqual(campaign.rank, .contender)
        campaign.advance(today: 23, days: [])
        XCTAssertEqual(campaign.phase, .fight(.greg, attempt: 1))
        XCTAssertEqual(campaign.phaseStart + CampaignState.fightLength - 1, 29)
        campaign.advance(today: 30, days: week(600))
        XCTAssertEqual(campaign.phase, .finished)
        XCTAssertEqual(campaign.rank, .champion)
        XCTAssertEqual(campaign.wins, 3)
        XCTAssertFalse(campaign.advance(today: 99, days: week(600)))
    }

    func testALossAddsARematchWeekAgainstTheSameBoss() {
        var campaign = state()
        campaign.advance(today: 8, days: week(100))
        XCTAssertEqual(campaign.phase, .fight(.mike, attempt: 2))
        XCTAssertEqual(campaign.phaseStart, 8)
        XCTAssertEqual(campaign.losses, 1)
        XCTAssertNotEqual(campaign.plan(.mike, attempt: 1), campaign.plan(.mike, attempt: 2))
    }

    func testATieIsALoss() {
        var campaign = state(baseline: 600)
        let mirrored = campaign.plan(.mike, attempt: 1).map { CampaignDay?.some(day($0)) }
        let score = campaign.score(days: mirrored)
        XCTAssertEqual(score?.youTotal, score?.bossTotal)
        campaign.advance(today: 8, days: mirrored)
        XCTAssertEqual(campaign.phase, .fight(.mike, attempt: 2))
    }

    func testSkippingRestStartsTheNextFightToday() {
        var campaign = state()
        campaign.advance(today: 8, days: week(600))
        campaign.skipRest(today: 9)
        XCTAssertEqual(campaign.phase, .fight(.jeff, attempt: 1))
        XCTAssertEqual(campaign.phaseStart, 9)
        campaign.skipRest(today: 10)
        XCTAssertEqual(campaign.phaseStart, 9)
    }

    func testPlayerPointsAreCappedAtSixHundredADay() {
        let campaign = state()
        let score = campaign.score(days: [day(900)])
        XCTAssertEqual(score?.you, [600])
    }

    func testBonusTargetsComeFromTheFourteenDayAverages() {
        XCTAssertEqual(CampaignBonus(.exercise, averages: averages, yesterday: nil)?.target, 43)
        XCTAssertEqual(CampaignBonus(.stand, averages: averages, yesterday: nil)?.target, 11)
        XCTAssertEqual(CampaignBonus(.move, averages: averages, yesterday: nil)?.target, 552)
        XCTAssertEqual(CampaignBonus(.allRings, averages: averages, yesterday: nil)?.target, 3)
        XCTAssertEqual(CampaignBonus(.beatYesterday, averages: averages, yesterday: 430)?.target, 431)
        XCTAssertNil(CampaignBonus(.beatYesterday, averages: averages, yesterday: nil))
        XCTAssertEqual(CampaignBonus(.stand, averages: CampaignAverages(stand: 15.2), yesterday: nil)?.target, 16)
        XCTAssertNil(CampaignBonus(.exercise, averages: CampaignAverages(), yesterday: nil))
    }

    func testBonusPointsNeverExceedThirty() {
        XCTAssertEqual(CampaignBonusKind.allCases.map(\.points), [25, 15, 20, 30, 20])
        for kind in CampaignBonusKind.allCases {
            let bonus = CampaignBonus(kind: kind, target: 1)
            XCTAssertLessThanOrEqual(bonus.points, CampaignBonusKind.cap)
        }
    }

    func testEachBossOffersBonusesInHisOwnStyle() {
        XCTAssertEqual(CampaignBoss.mike.offers(averages, yesterday: 400).map(\.kind), [.exercise, .move])
        XCTAssertEqual(CampaignBoss.jeff.offers(averages, yesterday: 400).map(\.kind), [.stand])
        XCTAssertEqual(CampaignBoss.greg.offers(averages, yesterday: 400).map(\.kind), [.beatYesterday, .allRings])
        XCTAssertEqual(CampaignBoss.greg.offers(averages, yesterday: nil).map(\.kind), [.allRings])
        XCTAssertEqual(CampaignBoss.mike.offers(CampaignAverages(exercise: 20), yesterday: nil).map(\.kind), [.exercise])
    }

    func testWeakestRingComesFromGoalShares() throws {
        func snapshot(move: Double, exercise: Double, stand: Double) throws -> ActivitySnapshot {
            ActivitySnapshot(
                moveMode: .activeEnergyKilocalories,
                standMode: .standHours,
                move: try ActivityRingReading(value: move, goal: 500),
                exercise: try ActivityRingReading(value: exercise, goal: 30),
                standOrRoll: try ActivityRingReading(value: stand, goal: 12),
                pauseState: .running
            )
        }
        let found = CampaignAverages([
            try snapshot(move: 500, exercise: 30, stand: 6),
            try snapshot(move: 400, exercise: 40, stand: 8),
        ])
        XCTAssertEqual(found.move, 450)
        XCTAssertEqual(found.exercise, 35)
        XCTAssertEqual(found.stand, 7)
        XCTAssertEqual(found.weakestRing, .stand)
        XCTAssertFalse(found.movesInMinutes)
    }

    func testAPickedBonusCountsOnceTheDaySettles() {
        var campaign = state()
        let exercise = CampaignBonus(.exercise, averages: averages, yesterday: nil)
        campaign.pick(exercise, on: 1)
        campaign.pick(CampaignBonus(kind: .allRings, target: 3), on: 2)
        let days: [CampaignDay?] = [day(400, minutes: 45), day(400, exercise: 90), day(400, minutes: 60)]
        let live = campaign.score(days: days, todayProgress: 5_000)!
        XCTAssertEqual(live.bonus, [25, 0, 0])
        XCTAssertEqual(live.you[0], 425)
        XCTAssertEqual(campaign.score(days: [day(400, minutes: 45)], todayProgress: 5_000)?.bonus, [0])
        XCTAssertEqual(campaign.score(days: [day(400, minutes: 42)])?.bonus, [0])
    }

    func testARestDayEarnsNoBonusAndNoPenalty() {
        var campaign = state(baseline: 400)
        campaign.pick(CampaignBonus(kind: .allRings, target: 3), on: 1)
        XCTAssertTrue(campaign.isRestDay(day(119)))
        XCTAssertFalse(campaign.isRestDay(day(120)))
        XCTAssertEqual(campaign.score(days: [day(119)])?.you, [119])
        XCTAssertEqual(campaign.score(days: [day(120)])?.you, [150])
    }

    func testBossesNeverGetBonuses() {
        var campaign = state()
        let plan = campaign.plan(.mike, attempt: 1)
        campaign.pick(CampaignBonus(kind: .allRings, target: 3), on: 1)
        XCTAssertEqual(campaign.score(days: [day(0)])?.boss, [plan[0]])
        XCTAssertEqual(campaign.score(days: [day(500)])?.boss, [plan[0]])
    }

    func testGregIsCappedNearOneHundredFifteenPercentOfTheBaseline() {
        for baseline in [100, 250, 412, 520, 600] {
            let campaign = state(baseline: baseline)
            let cap = CampaignState.gregCap(baseline: baseline)
            XCTAssertEqual(cap, min(600, (baseline * 115 + 50) / 100))
            for attempt in 1...3 {
                let plan = campaign.plan(.greg, attempt: attempt)
                XCTAssertTrue(plan.allSatisfy { $0 <= cap }, "\(baseline) \(plan)")
                XCTAssertGreaterThan(plan.reduce(0, +), campaign.plan(.mike, attempt: attempt).reduce(0, +))
            }
        }
        XCTAssertTrue(BotWeek.dailyTotals(seed: 1, mode: .beast, baselineDailyPoints: 400).allSatisfy { $0 >= 500 })
    }

    func testMikeAndJeffKeepTheirBotPace() {
        let campaign = state()
        XCTAssertTrue(campaign.plan(.mike, attempt: 1).allSatisfy { (300...360).contains($0) })
        XCTAssertTrue(campaign.plan(.jeff, attempt: 1).allSatisfy { (360...440).contains($0) })
    }

    func testTodayRevealsTheBossLikeAPracticeBot() {
        let campaign = state()
        let half = campaign.score(days: [day(100)], todayProgress: 5_000)!
        let plan = campaign.plan(.mike, attempt: 1)
        XCTAssertEqual(half.boss, [BotWeek.revealed(seed: 7 &+ 1_000 &+ 1, mode: .chill, dayOrdinal: 1, finalPoints: plan[0], progressBasisPoints: 5_000)])
        XCTAssertLessThan(half.boss[0], plan[0])
    }

    func testJudgesScoreRoundsWithAndWithoutBonusesAndTotalPoints() {
        let result = CampaignResult(
            boss: .greg, attempt: 1, won: true,
            youDays: [430, 430, 430, 400, 400, 400, 410],
            bossDays: [420, 420, 420, 410, 410, 410, 410],
            bonusDays: [20, 20, 20, 0, 0, 0, 0]
        )
        XCTAssertEqual(result.judges[0], CampaignJudgeCard(you: 3, them: 3))
        XCTAssertEqual(result.judges[1], CampaignJudgeCard(you: 0, them: 6))
        XCTAssertEqual(result.judges[2], CampaignJudgeCard(you: 2900, them: 2900))
        let clear = CampaignResult(boss: .mike, attempt: 1, won: true, youDays: [500, 500], bossDays: [300, 300], bonusDays: [0, 0])
        XCTAssertEqual(clear.decision, "Unanimous decision")
        let split = CampaignResult(boss: .mike, attempt: 1, won: true, youDays: [320, 320, 290], bossDays: [300, 300, 300], bonusDays: [30, 30, 0])
        XCTAssertEqual(split.judges.map { $0.you > $0.them }, [true, false, true])
        XCTAssertEqual(split.decision, "Split decision")
    }

    func testStateRoundTripsThroughJSON() throws {
        var campaign = state()
        campaign.pick(CampaignBonus(.exercise, averages: averages, yesterday: nil), on: 3)
        campaign.advance(today: 8, days: week(600))
        campaign.seen.insert("faceoff.mike.1")
        campaign.leader = 1
        let data = try JSONEncoder().encode(campaign)
        XCTAssertEqual(try JSONDecoder().decode(CampaignState.self, from: data), campaign)
    }

    func testStandingIsCloseWithinFiftyPointsOrFivePercent() {
        func standing(_ you: Int, _ boss: Int) -> CampaignFightScore.Standing {
            CampaignFightScore(you: [you], boss: [boss]).standing
        }
        XCTAssertEqual(standing(0, 0), .close)
        XCTAssertEqual(standing(450, 400), .close)
        XCTAssertEqual(standing(451, 400), .playerLeading)
        XCTAssertEqual(standing(400, 451), .playerBehind)
        XCTAssertEqual(standing(3000, 2860), .close)
    }

    func testEveryTriggerHasLinesForEveryBossAndDana() {
        for boss in CampaignBoss.allCases {
            let speaker = CampaignSpeaker(boss)
            for trigger in CampaignLines.triggers(for: speaker) {
                XCTAssertGreaterThanOrEqual(CampaignLines.texts(speaker, trigger).count, 3, "\(boss) \(trigger)")
            }
            XCTAssertGreaterThanOrEqual(CampaignLines.count(speaker), 70, "\(boss)")
            for trigger in [CampaignTrigger.aheadMorning, .closeMorning, .behindMorning, .bonusWon, .bonusMissed,
                            .youTookLead, .bossTookLead, .ringClosed, .restDay, .lastDay, .win, .loss, .rematch] {
                XCTAssertTrue(CampaignLines.triggers(for: speaker).contains(trigger), "\(boss) \(trigger)")
            }
        }
        XCTAssertTrue(CampaignLines.triggers(for: .jeff).contains(.restDays))
        XCTAssertTrue(CampaignLines.triggers(for: .greg).contains(.restDays))
        XCTAssertGreaterThanOrEqual(CampaignLines.count(.dana), 60)
        for trigger in CampaignLines.triggers(for: .dana) {
            XCTAssertFalse(CampaignLines.texts(.dana, trigger).isEmpty, "dana \(trigger)")
        }
    }

    func testEveryTalkLineHasTwoOrThreeReplies() {
        for speaker in CampaignSpeaker.allCases {
            for trigger in CampaignLines.triggers(for: speaker) where !trigger.picksBonus {
                XCTAssertTrue((2...3).contains(CampaignLines.replies(speaker, trigger).count), "\(speaker) \(trigger)")
            }
        }
    }

    func testMorningRepliesPickTheBonusAndAlwaysOfferNone() {
        for boss in CampaignBoss.allCases {
            let offers = boss.offers(averages, yesterday: 400)
            let replies = (offers.map(Optional.some) + [nil]).map { CampaignLines.bonusReply(boss, $0) }
            XCTAssertTrue((2...3).contains(replies.count))
            XCTAssertTrue(replies.allSatisfy(\.picks))
            XCTAssertEqual(replies.last?.bonus, nil)
            XCTAssertEqual(Set(replies.map(\.text)).count, replies.count, "\(boss)")
        }
    }

    func testLinesFillLiveNumbersAndNeverRepeatOnConsecutiveDays() {
        let line = CampaignLines.line(.mike, .lastDay, pick: 0, values: ["need": "512"])
        XCTAssertEqual(line?.text, "Last day. You need 512 to catch me. It depends. On 512.")
        XCTAssertTrue(line?.replies.isEmpty == true)
        for speaker in CampaignSpeaker.allCases {
            for trigger in CampaignLines.triggers(for: speaker) where CampaignLines.texts(speaker, trigger).count > 1 {
                for pick in 0..<10 {
                    XCTAssertNotEqual(
                        CampaignLines.line(speaker, trigger, pick: pick)?.text,
                        CampaignLines.line(speaker, trigger, pick: pick + 1)?.text
                    )
                }
            }
        }
        XCTAssertNotNil(CampaignLines.line(.greg, .youTookLead, pick: -3))
    }
}
