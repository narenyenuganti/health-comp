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

    public func offers(_ averages: CampaignAverages, yesterday: Int?) -> [CampaignBonus] {
        let kinds: [CampaignBonusKind] = switch self {
        case .mike: [.exercise, .move]
        case .jeff: [averages.weakestRing.map { CampaignBonusKind($0) } ?? .exercise]
        case .greg: [.beatYesterday, .allRings]
        }
        return kinds.compactMap { CampaignBonus($0, averages: averages, yesterday: yesterday) }
    }
}

public enum CampaignRing: String, Codable, CaseIterable, Sendable {
    case move
    case exercise
    case stand
}

public enum CampaignRank: Int, Codable, Comparable, Sendable {
    case unranked
    case third
    case contender
    case champion

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum CampaignUnlock {
    public static let matches = 3

    public static func progress(finished: Int) -> Int { min(max(finished, 0), matches) }

    public static func isUnlocked(finished: Int) -> Bool { finished >= matches }
}

public struct CampaignDay: Codable, Equatable, Sendable {
    public let points: Int
    public let move: Double
    public let exercise: Double
    public let stand: Double
    public let moveValue: Double?
    public let exerciseMinutes: Double?
    public let standHours: Double?

    public init(
        points: Int,
        move: Double,
        exercise: Double,
        stand: Double,
        moveValue: Double? = nil,
        exerciseMinutes: Double? = nil,
        standHours: Double? = nil
    ) {
        self.points = points
        self.move = move
        self.exercise = exercise
        self.stand = stand
        self.moveValue = moveValue
        self.exerciseMinutes = exerciseMinutes
        self.standHours = standHours
    }

    public init(_ score: ActivityScore, snapshot: ActivitySnapshot? = nil) {
        self.init(
            points: Int(min(score.points, ActivityScore.maximumDailyPoints).rounded()),
            move: score.movePercentage,
            exercise: score.exercisePercentage,
            stand: score.standOrRollPercentage,
            moveValue: snapshot?.move.value,
            exerciseMinutes: snapshot?.exercise.value,
            standHours: snapshot?.standOrRoll.value
        )
    }

    public func percentage(_ ring: CampaignRing) -> Double {
        switch ring {
        case .move: move
        case .exercise: exercise
        case .stand: stand
        }
    }

    public func isClosed(_ ring: CampaignRing) -> Bool { percentage(ring) >= 100 }

    public var closedRings: Int { CampaignRing.allCases.filter(isClosed).count }

    public func value(_ ring: CampaignRing) -> Double? {
        switch ring {
        case .move: moveValue
        case .exercise: exerciseMinutes
        case .stand: standHours
        }
    }
}

public struct CampaignAverages: Codable, Equatable, Sendable {
    public var move: Double?
    public var exercise: Double?
    public var stand: Double?
    public var movesInMinutes: Bool
    public var weakestRing: CampaignRing?

    public init(
        move: Double? = nil,
        exercise: Double? = nil,
        stand: Double? = nil,
        movesInMinutes: Bool = false,
        weakestRing: CampaignRing? = nil
    ) {
        self.move = move
        self.exercise = exercise
        self.stand = stand
        self.movesInMinutes = movesInMinutes
        self.weakestRing = weakestRing
    }

    public init(_ snapshots: [ActivitySnapshot]) {
        func mean(_ values: [Double?]) -> Double? {
            let known = values.compactMap { $0 }
            return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
        }
        func share(_ reading: ActivityRingReading) -> Double? {
            guard let value = reading.value, let goal = reading.goal, goal > 0 else { return nil }
            return value / goal
        }
        let byRing: [(CampaignRing, Double?)] = [
            (CampaignRing.move, mean(snapshots.map { share($0.move) })),
            (CampaignRing.exercise, mean(snapshots.map { share($0.exercise) })),
            (CampaignRing.stand, mean(snapshots.map { share($0.standOrRoll) })),
        ]
        let shares = byRing.compactMap { ring, value in value.map { (ring, $0) } }
        self.init(
            move: mean(snapshots.map(\.move.value)),
            exercise: mean(snapshots.map(\.exercise.value)),
            stand: mean(snapshots.map(\.standOrRoll.value)),
            movesInMinutes: snapshots.last?.moveMode == .moveMinutes,
            weakestRing: shares.min { $0.1 < $1.1 }?.0
        )
    }

    public func value(_ ring: CampaignRing) -> Double? {
        switch ring {
        case .move: move
        case .exercise: exercise
        case .stand: stand
        }
    }
}

public enum CampaignBonusKind: String, Codable, CaseIterable, Sendable {
    case exercise
    case stand
    case move
    case allRings
    case beatYesterday

    public static let cap = 30

    public init(_ ring: CampaignRing) {
        switch ring {
        case .move: self = .move
        case .exercise: self = .exercise
        case .stand: self = .stand
        }
    }

    public var points: Int {
        switch self {
        case .exercise: 25
        case .stand: 15
        case .move: 20
        case .allRings: 30
        case .beatYesterday: 20
        }
    }

    public var ring: CampaignRing? {
        switch self {
        case .exercise: .exercise
        case .stand: .stand
        case .move: .move
        case .allRings, .beatYesterday: nil
        }
    }
}

public struct CampaignBonus: Codable, Equatable, Sendable {
    public let kind: CampaignBonusKind
    public let target: Double
    public let average: Double?

    public init(kind: CampaignBonusKind, target: Double, average: Double? = nil) {
        self.kind = kind
        self.target = target
        self.average = average
    }

    public init?(_ kind: CampaignBonusKind, averages: CampaignAverages, yesterday: Int?) {
        switch kind {
        case .exercise:
            guard let average = averages.exercise else { return nil }
            self.init(kind: kind, target: (average + 15).rounded(.up), average: average)
        case .stand:
            guard let average = averages.stand else { return nil }
            self.init(kind: kind, target: min((average + 2).rounded(.up), 16), average: average)
        case .move:
            guard let average = averages.move else { return nil }
            self.init(kind: kind, target: (average * 1.15).rounded(.up), average: average)
        case .allRings:
            self.init(kind: kind, target: 3)
        case .beatYesterday:
            guard let yesterday else { return nil }
            self.init(kind: kind, target: Double(yesterday + 1), average: Double(yesterday))
        }
    }

    public var points: Int { min(kind.points, CampaignBonusKind.cap) }

    public func progress(_ day: CampaignDay?) -> Double? {
        guard let day else { return nil }
        switch kind {
        case .exercise, .stand, .move: return kind.ring.flatMap(day.value)
        case .allRings: return Double(day.closedRings)
        case .beatYesterday: return Double(day.points)
        }
    }

    public func isMet(_ day: CampaignDay?) -> Bool { (progress(day) ?? 0) >= target }
}

public struct CampaignFightScore: Equatable, Sendable {
    public let you: [Int]
    public let boss: [Int]
    public let bonus: [Int]

    public init(you: [Int], boss: [Int], bonus: [Int] = []) {
        self.you = you
        self.boss = boss
        self.bonus = bonus
    }

    public var youTotal: Int { you.reduce(0, +) }
    public var bossTotal: Int { boss.reduce(0, +) }
    public var bonusTotal: Int { bonus.reduce(0, +) }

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

public struct CampaignJudgeCard: Equatable, Sendable {
    public let you: Int
    public let them: Int
}

public struct CampaignResult: Codable, Equatable, Sendable {
    public let boss: CampaignBoss
    public let attempt: Int
    public let won: Bool
    public let youDays: [Int]
    public let bossDays: [Int]
    public let bonusDays: [Int]

    public var you: Int { youDays.reduce(0, +) }
    public var them: Int { bossDays.reduce(0, +) }
    public var bonus: Int { bonusDays.reduce(0, +) }

    public var judges: [CampaignJudgeCard] {
        func rounds(_ mine: [Int]) -> CampaignJudgeCard {
            CampaignJudgeCard(
                you: zip(mine, bossDays).filter { $0 > $1 }.count,
                them: zip(mine, bossDays).filter { $0 < $1 }.count
            )
        }
        return [
            rounds(youDays),
            rounds(zip(youDays, bonusDays).map { $0 - $1 }),
            CampaignJudgeCard(you: you, them: them),
        ]
    }

    public var decision: String {
        let cards = judges
        let agree = cards.filter { won ? $0.you > $0.them : $0.them > $0.you }.count
        let even = cards.filter { $0.you == $0.them }.count
        switch agree {
        case 3: return "Unanimous decision"
        case 2: return even == 1 ? "Majority decision" : "Split decision"
        default: return "Decision on points"
        }
    }
}

public struct CampaignState: Codable, Equatable, Sendable {
    public enum Phase: Codable, Equatable, Sendable {
        case fight(CampaignBoss, attempt: Int)
        case rest(next: CampaignBoss)
        case finished
    }

    public static let fightLength = 7
    public static let restLength = 4
    public static let restDayPercent = 30
    public static let gregCapPercent = 115

    public var fighterName: String
    public let baseline: Int
    public let seed: UInt64
    public var averages: CampaignAverages
    public private(set) var phase: Phase
    public private(set) var phaseStart: Int
    public private(set) var results: [CampaignResult] = []
    public private(set) var picks: [Int: CampaignBonus] = [:]
    public var leader = 0
    public var seen: Set<String> = []

    public init(fighterName: String, baseline: Int, seed: UInt64, averages: CampaignAverages = CampaignAverages()) {
        self.fighterName = fighterName
        self.baseline = min(max(baseline, 100), 600)
        self.seed = seed
        self.averages = averages
        self.phase = .fight(.mike, attempt: 1)
        self.phaseStart = 1
    }

    public var wins: Int { results.filter(\.won).count }
    public var losses: Int { results.count - wins }

    public var rank: CampaignRank {
        let beaten = Set(results.filter(\.won).map(\.boss))
        if beaten.contains(.greg) { return .champion }
        if beaten.contains(.jeff) { return .contender }
        if beaten.contains(.mike) { return .third }
        return .unranked
    }

    public var isChampion: Bool { rank == .champion }

    public var phaseLength: Int {
        switch phase {
        case .fight: Self.fightLength
        case .rest: Self.restLength
        case .finished: 0
        }
    }

    public static func gregCap(baseline: Int) -> Int {
        min(600, (baseline * gregCapPercent + 50) / 100)
    }

    public func plan(_ boss: CampaignBoss, attempt: Int) -> [Int] {
        let seed = planSeed(boss, attempt: attempt)
        guard boss == .greg else {
            return BotWeek.dailyTotals(seed: seed, mode: boss.mode, baselineDailyPoints: baseline)
        }
        let cap = Self.gregCap(baseline: baseline)
        return BotWeek.dailyTotals(seed: seed, mode: .pacer, baselineDailyPoints: min(600, baseline * 105 / 100))
            .map { min($0, cap) }
    }

    public func isRestDay(_ day: CampaignDay?) -> Bool {
        (day?.points ?? 0) * 100 < baseline * Self.restDayPercent
    }

    public func pick(on day: Int) -> CampaignBonus? { picks[day] }

    public mutating func pick(_ bonus: CampaignBonus?, on day: Int) {
        picks[day] = bonus
    }

    public func bonusEarned(on day: Int, _ activity: CampaignDay?) -> Int {
        guard let bonus = picks[day], !isRestDay(activity), bonus.isMet(activity) else { return 0 }
        return bonus.points
    }

    public func score(days: [CampaignDay?], todayProgress: Int? = nil) -> CampaignFightScore? {
        guard case let .fight(boss, attempt) = phase else { return nil }
        return score(boss, attempt: attempt, days: days, todayProgress: todayProgress)
    }

    func score(_ boss: CampaignBoss, attempt: Int, days: [CampaignDay?], todayProgress: Int?) -> CampaignFightScore {
        let count = min(days.count, Self.fightLength)
        let plan = plan(boss, attempt: attempt)
        let closedCount = todayProgress == nil ? count : max(0, count - 1)
        var you: [Int] = []
        var them: [Int] = []
        var bonus: [Int] = []
        for index in 0..<count {
            let isClosed = index < closedCount
            let earned = isClosed ? bonusEarned(on: phaseStart + index, days[index]) : 0
            you.append(min(days[index]?.points ?? 0, Int(ActivityScore.maximumDailyPoints)) + earned)
            bonus.append(earned)
            them.append(isClosed
                ? plan[index]
                : BotWeek.revealed(
                    seed: planSeed(boss, attempt: attempt),
                    mode: boss.mode,
                    dayOrdinal: index + 1,
                    finalPoints: plan[index],
                    progressBasisPoints: min(max(todayProgress ?? 10_000, 0), 10_000)
                ))
        }
        return CampaignFightScore(you: you, boss: them, bonus: bonus)
    }

    @discardableResult
    public mutating func advance(today: Int, days: [CampaignDay?]) -> Bool {
        guard phase != .finished, today >= phaseStart + phaseLength else { return false }
        switch phase {
        case let .fight(boss, attempt):
            let week = (0..<Self.fightLength).map { $0 < days.count ? days[$0] : nil }
            let final = score(boss, attempt: attempt, days: week, todayProgress: nil)
            let won = final.youTotal > final.bossTotal
            results.append(CampaignResult(
                boss: boss,
                attempt: attempt,
                won: won,
                youDays: final.you,
                bossDays: final.boss,
                bonusDays: final.bonus
            ))
            phaseStart += Self.fightLength
            leader = 0
            if won {
                phase = boss.next.map { .rest(next: $0) } ?? .finished
            } else {
                phase = .fight(boss, attempt: attempt + 1)
            }
        case let .rest(next):
            phaseStart += Self.restLength
            phase = .fight(next, attempt: 1)
        case .finished:
            return false
        }
        return true
    }

    public mutating func skipRest(today: Int) {
        guard case let .rest(next) = phase else { return }
        phase = .fight(next, attempt: 1)
        phaseStart = max(today, phaseStart)
    }

    private func planSeed(_ boss: CampaignBoss, attempt: Int) -> UInt64 {
        seed &+ UInt64(boss.rawValue) &* 1_000 &+ UInt64(max(attempt, 0))
    }
}
