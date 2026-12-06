import Foundation

public enum CampaignBoss: Int, Codable, CaseIterable, Sendable {
    case mike = 1
    case jeff
    case greg

    public var mode: BotMode {
        switch self {
        case .mike: .chill
        case .jeff: .pacer
        case .greg: .beast
        }
    }

    public var next: CampaignBoss? { CampaignBoss(rawValue: rawValue + 1) }
}

public enum CampaignPerk: String, Codable, CaseIterable, Sendable {
    case secondWind
    case headStart
    case scoutReport
}

public enum CampaignRing: String, Codable, CaseIterable, Sendable {
    case move
    case exercise
    case stand
}

public struct CampaignDay: Codable, Equatable, Sendable {
    public let points: Int
    public let move: Double
    public let exercise: Double
    public let stand: Double

    public init(points: Int, move: Double, exercise: Double, stand: Double) {
        self.points = points
        self.move = move
        self.exercise = exercise
        self.stand = stand
    }

    public init(_ score: ActivityScore) {
        self.init(
            points: Int(min(score.points, ActivityScore.maximumDailyPoints).rounded()),
            move: score.movePercentage,
            exercise: score.exercisePercentage,
            stand: score.standOrRollPercentage
        )
    }

    public func percentage(_ ring: CampaignRing) -> Double {
        switch ring {
        case .move: move
        case .exercise: exercise
        case .stand: stand
        }
    }
}

public struct CampaignFightScore: Equatable, Sendable {
    public let you: [Int]
    public let boss: [Int]
    public let bossMove: [Bool?]
    public let weakRing: CampaignRing?
    public let surgeDays: [Int]

    public var youTotal: Int { you.reduce(0, +) }
    public var bossTotal: Int { boss.reduce(0, +) }
    public var movesBeaten: Int { bossMove.filter { $0 == true }.count }
    public var movesSet: Int { bossMove.compactMap { $0 }.count }

    public enum Standing: String, CaseIterable, Sendable {
        case playerLeading = "player_leading"
        case close
        case playerBehind = "player_behind"
    }

    public var standing: Standing {
        let lead = youTotal - bossTotal
        if abs(lead) <= max(50, max(youTotal, bossTotal) / 20) { return .close }
        return lead > 0 ? .playerLeading : .playerBehind
    }
}

public struct CampaignResult: Codable, Equatable, Sendable {
    public let boss: CampaignBoss
    public let attempt: Int
    public let won: Bool
    public let you: Int
    public let them: Int
    public let movesBeaten: Int
    public let movesSet: Int
    public let daysWon: Int
}

public struct CampaignQuest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case moveStreak
        case exerciseDays
    }

    public let kind: Kind
    public let progress: Int
    public let goal: Int

    public var isDone: Bool { progress >= goal }
}

public struct CampaignState: Codable, Equatable, Sendable {
    public enum Phase: Codable, Equatable, Sendable {
        case fight(CampaignBoss, attempt: Int)
        case camp(next: CampaignBoss)
        case finished
    }

    public static let fightLength = 7
    public static let campLength = 4
    public static let bonus = 50

    public var fighterName: String
    public let baseline: Int
    public let seed: UInt64
    public private(set) var phase: Phase
    public private(set) var phaseStart: Int
    public private(set) var perk: CampaignPerk?
    public private(set) var results: [CampaignResult] = []
    public var seen: Set<String> = []

    public init(fighterName: String, baseline: Int, seed: UInt64) {
        self.fighterName = fighterName
        self.baseline = min(max(baseline, 100), 600)
        self.seed = seed
        self.phase = .fight(.mike, attempt: 1)
        self.phaseStart = 1
    }

    public var wins: Int { results.filter(\.won).count }
    public var losses: Int { results.count - wins }

    public var phaseLength: Int {
        switch phase {
        case .fight: Self.fightLength
        case .camp: Self.campLength
        case .finished: 0
        }
    }

    public var upcoming: [(phase: Phase, start: Int)] {
        var list: [(Phase, Int)] = [(phase, phaseStart)]
        var start = phaseStart + phaseLength
        var boss: CampaignBoss?
        switch phase {
        case let .fight(current, _): boss = current
        case let .camp(next): boss = next
        case .finished: return list
        }
        if case .camp = phase {
            guard let next = boss else { return list }
            list.append((.fight(next, attempt: 1), start))
            start += Self.fightLength
        }
        while let current = boss, let next = current.next {
            list.append((.camp(next: next), start))
            start += Self.campLength
            list.append((.fight(next, attempt: 1), start))
            start += Self.fightLength
            boss = next
        }
        list.append((.finished, start))
        return list
    }

    public var finaleDay: Int { upcoming.last?.start ?? phaseStart }

    public func plan(_ boss: CampaignBoss, attempt: Int) -> [Int] {
        BotWeek.dailyTotals(seed: planSeed(boss, attempt: attempt), mode: boss.mode, baselineDailyPoints: baseline)
    }

    public func surgeDays(_ boss: CampaignBoss, attempt: Int) -> [Int] {
        guard boss == .greg else { return [] }
        var generator = SplitMix64(seed: planSeed(boss, attempt: attempt) ^ 0x5352_4745)
        var days = [4, 5, 6]
        days.remove(at: Int(generator.next(upperBound: 3)))
        return days
    }

    public func score(days: [CampaignDay?], todayProgress: Int? = nil) -> CampaignFightScore? {
        guard case let .fight(boss, attempt) = phase else { return nil }
        return score(boss, attempt: attempt, perk: perk, days: days, todayProgress: todayProgress)
    }

    func score(
        _ boss: CampaignBoss,
        attempt: Int,
        perk: CampaignPerk?,
        days: [CampaignDay?],
        todayProgress: Int?
    ) -> CampaignFightScore {
        let count = min(days.count, Self.fightLength)
        let plan = plan(boss, attempt: attempt)
        let surges = surgeDays(boss, attempt: attempt)
        let closedCount = todayProgress == nil ? count : max(0, count - 1)
        let weakRing = boss == .jeff && closedCount >= 3 ? Self.weakestRing(Array(days.prefix(3))) : nil
        var you: [Int] = []
        var them: [Int] = []
        var moves: [Bool?] = []
        for index in 0..<count {
            let ordinal = index + 1
            let isClosed = index < closedCount
            var mine = days[index]?.points ?? 0
            var theirs = isClosed
                ? plan[index]
                : BotWeek.revealed(
                    seed: planSeed(boss, attempt: attempt),
                    mode: boss.mode,
                    dayOrdinal: ordinal,
                    finalPoints: plan[index],
                    progressBasisPoints: min(max(todayProgress ?? 10_000, 0), 10_000)
                )
            if surges.contains(ordinal) { theirs = min(600, theirs * 5 / 4) }
            if boss == .greg, ordinal == Self.fightLength {
                mine *= 2
                theirs *= 2
            }
            if ordinal == 1, perk == .headStart { mine += Self.bonus }
            var move: Bool?
            if isClosed, ordinal >= 4 {
                switch boss {
                case .mike:
                    move = (days[index]?.points ?? 0) >= baseline
                case .jeff:
                    move = weakRing.map { (days[index]?.percentage($0) ?? 0) >= 100 }
                case .greg:
                    move = nil
                }
            }
            if move == true, boss == .mike { mine += Self.bonus }
            if move == false { theirs += Self.bonus }
            you.append(mine)
            them.append(theirs)
            moves.append(move)
        }
        if perk == .secondWind,
           let best = (0..<closedCount).max(by: { (days[$0]?.points ?? 0) < (days[$1]?.points ?? 0) }) {
            you[best] += (days[best]?.points ?? 0) / 16
        }
        return CampaignFightScore(you: you, boss: them, bossMove: moves, weakRing: weakRing, surgeDays: surges)
    }

    @discardableResult
    public mutating func advance(today: Int, days: [CampaignDay?]) -> Bool {
        guard phase != .finished, today >= phaseStart + phaseLength else { return false }
        switch phase {
        case let .fight(boss, attempt):
            let week = (0..<Self.fightLength).map { $0 < days.count ? days[$0] : nil }
            let final = score(boss, attempt: attempt, perk: perk, days: week, todayProgress: nil)
            let won = final.youTotal > final.bossTotal
            results.append(CampaignResult(
                boss: boss,
                attempt: attempt,
                won: won,
                you: final.youTotal,
                them: final.bossTotal,
                movesBeaten: final.movesBeaten,
                movesSet: final.movesSet,
                daysWon: zip(final.you, final.boss).filter { $0 > $1 }.count
            ))
            phaseStart += Self.fightLength
            if won {
                perk = nil
                phase = boss.next.map { .camp(next: $0) } ?? .finished
            } else {
                phase = .fight(boss, attempt: attempt + 1)
            }
        case let .camp(next):
            phaseStart += Self.campLength
            phase = .fight(next, attempt: 1)
        case .finished:
            return false
        }
        return true
    }

    public mutating func skipCamp(today: Int) {
        guard case let .camp(next) = phase else { return }
        phase = .fight(next, attempt: 1)
        phaseStart = max(today, phaseStart)
    }

    public mutating func choosePerk(_ choice: CampaignPerk) {
        guard case .camp = phase else { return }
        perk = choice
    }

    static func weakestRing(_ days: [CampaignDay?]) -> CampaignRing {
        let known = days.compactMap { $0 }
        return CampaignRing.allCases.min { lhs, rhs in
            known.reduce(0) { $0 + $1.percentage(lhs) } < known.reduce(0) { $0 + $1.percentage(rhs) }
        } ?? .move
    }

    public static func sideQuests(_ days: [CampaignDay?]) -> [CampaignQuest] {
        var streak = 0
        var best = 0
        for day in days {
            streak = (day?.move ?? 0) >= 100 ? streak + 1 : 0
            best = max(best, streak)
        }
        let exercise = days.filter { ($0?.exercise ?? 0) >= 100 }.count
        return [
            CampaignQuest(kind: .moveStreak, progress: min(best, 2), goal: 2),
            CampaignQuest(kind: .exerciseDays, progress: min(exercise, 3), goal: 3),
        ]
    }

    private func planSeed(_ boss: CampaignBoss, attempt: Int) -> UInt64 {
        seed &+ UInt64(boss.rawValue) &* 1_000 &+ UInt64(max(attempt, 0))
    }
}
