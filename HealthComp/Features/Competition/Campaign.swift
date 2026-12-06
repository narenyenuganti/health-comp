import AVFoundation
import CompetitionCore
import Foundation
import Observation
import SwiftUI
import UIKit

extension CampaignBoss {
    var name: String {
        switch self {
        case .mike: "Mr Mike"
        case .jeff: "Jeff Nippahd"
        case .greg: "Coach Greg"
        }
    }

    var shortName: String {
        switch self {
        case .mike: "Mike"
        case .jeff: "Jeff"
        case .greg: "Greg"
        }
    }

    var tint: Color {
        switch self {
        case .mike: Color(hex: 0x4DA8E8)
        case .jeff: Color(hex: 0x7B6CF6)
        case .greg: Color(hex: 0xFF4D6D)
        }
    }

    var key: String { CampaignSpeaker(self).rawValue }

    var rankText: String {
        switch self {
        case .mike: "No. 3"
        case .jeff: "No. 1"
        case .greg: "Champion"
        }
    }

    var record: String {
        switch self {
        case .mike: "9–4"
        case .jeff: "14–2"
        case .greg: "41–0"
        }
    }

    var bout: String {
        switch self {
        case .mike: "WEEK 1 · PRELIMS · NO. 3 BOUT"
        case .jeff: "WEEK 2 · CO-MAIN · NO. 1 CONTENDER BOUT"
        case .greg: "WEEK 3 · MAIN EVENT · HFC TITLE"
        }
    }

    var faceOffLine: String {
        switch self {
        case .mike: "We'll see how many I get this one. Let's give it a shot."
        case .jeff: "I think as long as you're getting one to three reps shy of failure, you're good."
        case .greg: "The moment you've been waiting for, let's get right into it!"
        }
    }

    var newRank: CampaignRank {
        switch self {
        case .mike: .third
        case .jeff: .contender
        case .greg: .champion
        }
    }
}

extension CampaignSpeaker {
    var name: String { boss?.name ?? "Dana Pink" }

    var initials: String {
        switch self {
        case .mike: "MM"
        case .jeff: "JN"
        case .greg: "CG"
        case .dana: "DP"
        }
    }

    var tint: Color { boss?.tint ?? Color(hex: 0x2A2D33) }

    var avatar: UIImage? { CampaignMedia.image("avatar_\(rawValue)", "jpg") }
}

extension CampaignRing {
    var title: String { rawValue.capitalized }
}

extension CampaignRank {
    var text: String {
        switch self {
        case .unranked: "Unranked"
        case .third: "No. 3"
        case .contender: "No. 1 contender"
        case .champion: "HFC champion"
        }
    }

    var short: String {
        switch self {
        case .unranked: "NR"
        case .third: "No. 3"
        case .contender: "No. 1"
        case .champion: "C"
        }
    }
}

extension CampaignBonusKind {
    var title: String {
        switch self {
        case .exercise: "Exercise"
        case .stand: "Stand"
        case .move: "Move"
        case .allRings: "All three rings"
        case .beatYesterday: "Harder Than Last Time"
        }
    }
}

extension CampaignBonus {
    func amount(_ value: Double, movesInMinutes: Bool) -> String {
        let number = Int(value.rounded(.down)).formatted()
        return switch kind {
        case .exercise: "\(number) min"
        case .stand: "\(number) h"
        case .move: movesInMinutes ? "\(number) min" : "\(number) kcal"
        case .allRings: "\(number) of 3 rings"
        case .beatYesterday: "\(number) points"
        }
    }

    func targetText(movesInMinutes: Bool) -> String {
        kind == .allRings ? "all 3 rings" : amount(target, movesInMinutes: movesInMinutes)
    }

    func detail(movesInMinutes: Bool) -> String {
        let label = kind == .beatYesterday || kind == .allRings ? kind.title : "\(kind.title) bonus"
        return "\(label) · \(targetText(movesInMinutes: movesInMinutes)) · +\(points)"
    }

    func progressText(_ day: CampaignDay?, movesInMinutes: Bool) -> String {
        let done = progress(day) ?? 0
        switch kind {
        case .allRings:
            return "\(Int(done)) of 3 rings closed"
        case .beatYesterday:
            return "\(Int(done).formatted()) of \(Int(target).formatted()) points · yesterday \(Int(average ?? 0).formatted())"
        case .exercise, .stand, .move:
            let unit = amount(target, movesInMinutes: movesInMinutes)
            let average = self.average.map { " · your average is \(Int($0.rounded()).formatted())" } ?? ""
            return "\(Int(done.rounded(.down)).formatted()) of \(unit)\(average)"
        }
    }
}

enum CampaignMedia {
    static let folder = "Campaign"

    static func image(_ name: String, _ type: String) -> UIImage? {
        Bundle.main.path(forResource: name, ofType: type, inDirectory: folder).flatMap(UIImage.init(contentsOfFile:))
    }

    static var arena: UIImage? { image("arena", "jpg") }
    static var belt: UIImage? { image("belt_hfc", "png") }
}

struct CampaignClip: Decodable, Identifiable, Equatable {
    let id: String
    let file: String
    let speaker: String
    let line: String
    let credit: String?
    let real: Bool

    var url: URL? {
        Bundle.main.url(forResource: file, withExtension: "mp4", subdirectory: CampaignMedia.folder)
    }

    var poster: UIImage? { CampaignMedia.image(file, "jpg") }

    static let manifest: [String: CampaignClip] = {
        guard let url = Bundle.main.url(forResource: "clips", withExtension: "json", subdirectory: CampaignMedia.folder),
              let data = try? Data(contentsOf: url),
              let clips = try? JSONDecoder().decode([CampaignClip].self, from: data)
        else { return [:] }
        return Dictionary(clips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }()

    static func pool(_ boss: CampaignBoss, _ standing: CampaignFightScore.Standing) -> [CampaignClip] {
        manifest.values.filter { $0.id.hasPrefix("\(boss.key).\(standing.rawValue).") }.sorted { $0.id < $1.id }
    }

    static func words(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: "“”\" "))
    }

    static func voice(_ text: String) -> CampaignClip? {
        let words = words(text)
        return manifest.values.first { $0.url != nil && Self.words($0.line) == words }
    }
}

struct CampaignTitle: Codable, Equatable {
    let record: String
    let date: Date

    static let storageKey = "healthcomp.campaign.title.v1"

    static var stored: CampaignTitle? {
        UserDefaults.standard.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    var monthText: String { date.formatted(.dateTime.month(.abbreviated).year()) }
}

struct CampaignDailyOpen: Equatable {
    let boss: CampaignBoss
    let attempt: Int
    let ordinal: Int
    let you: Int
    let them: Int
    let standing: CampaignFightScore.Standing
    let clip: CampaignClip?
    let lines: [CampaignLine]
}

enum CampaignStage: Equatable {
    case intro
    case faceOff
    case daily
    case fightEnd
    case match
    case rest
    case champion
}

@MainActor
@Observable
final class CampaignVoice {
    static let shared = CampaignVoice()

    private(set) var playing: String?
    private(set) var progress = 0.0
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var observer: Any?

    func toggle(_ clip: CampaignClip) {
        let wasPlaying = playing == clip.id
        stop()
        guard !wasPlaying, let url = clip.url else { return }
        let player = AVPlayer(url: url)
        player.isMuted = Sounds.isMuted || Sounds.level(.versus) == nil
        self.player = player
        playing = clip.id
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, let item = self.player?.currentItem else { return }
                let total = item.duration.seconds
                guard total.isFinite, total > 0 else { return }
                self.progress = min(time.seconds / total, 1)
                if time.seconds >= total - 0.05 { self.stop() }
            }
        }
        player.play()
#if DEBUG
        CampaignModel.cue("voice.\(clip.id)")
#endif
    }

    func stop() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        player?.pause()
        player = nil
        playing = nil
        progress = 0
    }
}

@MainActor
@Observable
final class CampaignModel {
    static let shared: CampaignModel = {
#if DEBUG
        if let step = CampaignModel.debugArgument("--campaign-step") {
            return CampaignModel(seededStep: step)
        }
#endif
        return CampaignModel()
    }()

#if DEBUG
    static let assumesReduceMotion = ProcessInfo.processInfo.arguments.contains("--campaign-reduce-motion")
#else
    static let assumesReduceMotion = false
#endif

    static var showsOnHome: Bool {
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains(where: { $0.hasSuffix("-competition-test-lab") }) {
            return arguments.contains("--campaign-step")
        }
#endif
        return true
    }

    private struct Saved: Codable {
        var state: CampaignState?
        var signedOn: Date
        var introSeen: Bool
    }

    private static let storageKey = "healthcomp.campaign.v2"

    private(set) var state: CampaignState?
    private(set) var signedOn = Date.now
    private(set) var introSeen = false
    private(set) var baseline: Int?
    private(set) var averages: CampaignAverages?
    var finishedMatches = 0
    var isPresented = false
    private var days: [Int: CampaignDay] = [:]
    @ObservationIgnored private var persists = true
    @ObservationIgnored private var unlockOverride: Int?
    @ObservationIgnored private var readDays: (Date) async -> [CampaignDay?]
    @ObservationIgnored private var measure: () async -> (Int, CampaignAverages)

    private init() {
        let environment = CompetitionEnvironmentClient.production()
        readDays = { start in await Self.read(environment, from: start) }
        measure = {
            let context = await environment.context()
            let reads = await PracticeMatch.readLastTwoWeeks(environment: environment, context: context)
            let snapshots = reads.flatMap(\.days).compactMap { result -> ActivitySnapshot? in
                guard case let .snapshot(_, snapshot) = result else { return nil }
                return snapshot
            }
            return (PracticeMatch.baselineDailyPoints(reads), CampaignAverages(snapshots))
        }
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            state = saved.state
            signedOn = saved.signedOn
            introSeen = saved.introSeen
        }
    }

    var unlockProgress: Int { CampaignUnlock.progress(finished: unlockOverride ?? finishedMatches) }

    var isUnlocked: Bool { state != nil || CampaignUnlock.isUnlocked(finished: unlockOverride ?? finishedMatches) }

    var isRunning: Bool {
        guard let state else { return false }
        return state.phase != .finished
    }

    var today: Int {
        let calendar = Calendar.current
        return calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: signedOn),
            to: calendar.startOfDay(for: Date.now)
        ).day ?? 0
    }

    var dayOrdinal: Int {
        guard let state else { return 0 }
        return today - state.phaseStart + 1
    }

    var boss: CampaignBoss? {
        switch state?.phase {
        case let .fight(boss, _)?: boss
        case let .rest(next)?: next
        default: nil
        }
    }

    var attempt: Int {
        if case let .fight(_, attempt)? = state?.phase { return attempt }
        return 1
    }

    var restLeft: Int {
        guard let state else { return 0 }
        return max(state.phaseStart + CampaignState.restLength - today, 0)
    }

    private var todayProgress: Int {
        guard persists else { return 10_000 }
        let elapsed = Date.now.timeIntervalSince(Calendar.current.startOfDay(for: Date.now))
        return min(10_000, max(0, Int(elapsed / 86_400 * 10_000)))
    }

    func score() -> CampaignFightScore? {
        guard let state, case .fight = state.phase else { return nil }
        let count = min(max(dayOrdinal, 0), CampaignState.fightLength)
        let week = (0..<count).map { days[state.phaseStart + $0] }
        return state.score(days: week, todayProgress: dayOrdinal <= CampaignState.fightLength ? todayProgress : nil)
    }

    var todayDay: CampaignDay? { days[today] }

    var todayPick: CampaignBonus? { state?.pick(on: today) }

    var movesInMinutes: Bool { state?.averages.movesInMinutes ?? false }

    var stage: CampaignStage {
        guard let state else { return .intro }
        if pendingResult != nil { return .fightEnd }
        switch state.phase {
        case let .fight(boss, attempt):
            if !hasSeen("faceoff.\(boss.key).\(attempt)") { return .faceOff }
            if (1...CampaignState.fightLength).contains(dayOrdinal), !hasSeen("daily.\(today)") { return .daily }
            return .match
        case .rest: return .rest
        case .finished: return .champion
        }
    }

    var pendingResult: CampaignResult? {
        guard let state, let last = state.results.last, !state.seen.contains("end.\(state.results.count)") else { return nil }
        return last
    }

    func finishResult() { markSeen("end.\(state?.results.count ?? 0)") }

    func loadBaseline() async {
        guard baseline == nil else { return }
        let measured = await measure()
        baseline = measured.0
        averages = measured.1
    }

    func refresh() async {
        for _ in 0..<12 {
            guard let state, state.phase != .finished else { return }
            let start = Calendar.current.date(byAdding: .day, value: state.phaseStart, to: Calendar.current.startOfDay(for: signedOn)) ?? signedOn
            let read = await readDays(start)
            for (offset, day) in read.enumerated() {
                days[state.phaseStart + offset] = day
            }
            var next = state
            guard next.advance(today: today, days: read) else { return }
            self.state = next
            if next.isChampion, CampaignTitle.stored == nil, persists {
                CampaignTitle(record: "\(next.wins)–\(next.losses)", date: .now).save()
            }
            save()
        }
    }

    func sign(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        state = CampaignState(
            fighterName: trimmed.isEmpty ? "The Quiet Storm" : trimmed,
            baseline: baseline ?? PracticeMatch.fallbackBaselineDailyPoints,
            seed: persists ? .random(in: .min ... .max) : 424_242,
            averages: averages ?? CampaignAverages()
        )
        signedOn = .now
        introSeen = true
        save()
    }

    func markSeen(_ key: String) {
        guard state?.seen.insert(key).inserted == true else { return }
        save()
    }

    func hasSeen(_ key: String) -> Bool { state?.seen.contains(key) == true }

    func pick(_ bonus: CampaignBonus?) {
        state?.pick(bonus, on: today)
        save()
    }

    func values(_ extra: [String: String] = [:]) -> [String: String] {
        guard let state else { return extra }
        var values = [
            "name": state.fighterName,
            "baseline": state.baseline.formatted(),
            "record": "\(state.wins)–\(state.losses)",
            "rank": state.rank.text,
        ]
        if let boss { values["next"] = boss.name }
        if let beaten = state.results.last(where: \.won)?.boss { values["beaten"] = beaten.name }
        if let score = score() { values["lead"] = abs(score.youTotal - score.bossTotal).formatted() }
        return values.merging(extra) { $1 }
    }

    private func line(_ speaker: CampaignSpeaker, _ trigger: CampaignTrigger, _ extra: [String: String] = [:]) -> CampaignLine? {
        let salt = CampaignTrigger.allCases.firstIndex(of: trigger) ?? 0
        let base = Int((state?.seed ?? 0) % 997)
        return CampaignLines.line(speaker, trigger, pick: base + today + salt * 5, values: values(extra))
    }

    private func bonusValues(_ bonus: CampaignBonus?) -> [String: String] {
        guard let bonus else { return [:] }
        return [
            "target": bonus.targetText(movesInMinutes: movesInMinutes),
            "bonus": "\(bonus.points)",
            "ring": bonus.kind.ring?.title ?? "",
            "yesterday": Int(bonus.average ?? 0).formatted(),
        ]
    }

    func dailyOpen() -> CampaignDailyOpen? {
        guard let state, case let .fight(boss, attempt) = state.phase,
              (1...CampaignState.fightLength).contains(dayOrdinal), let score = score()
        else { return nil }
        let ordinal = dayOrdinal
        let closed = Array(zip(score.you, score.boss).prefix(ordinal - 1))
        let yesterday = CampaignFightScore(you: closed.map(\.0), boss: closed.map(\.1))
        var lines: [CampaignLine] = []
        let speaker = CampaignSpeaker(boss)
        if ordinal > 1 {
            let previous = days[today - 1]
            if state.isRestDay(previous) {
                line(speaker, .restDay).map { lines.append($0) }
            } else if let bonus = state.pick(on: today - 1) {
                let won = state.bonusEarned(on: today - 1, previous) > 0
                line(speaker, won ? .bonusWon : .bonusMissed, bonusValues(bonus)).map { lines.append($0) }
            }
        }
        let plan = state.plan(boss, attempt: attempt)
        let need = max(1, yesterday.bossTotal + plan[CampaignState.fightLength - 1] - yesterday.youTotal + 1)
        let trigger: CampaignTrigger = ordinal == CampaignState.fightLength ? .lastDay : .morning(yesterday.standing)
        if let morning = line(speaker, trigger, ["need": need.formatted(), "lead": abs(yesterday.youTotal - yesterday.bossTotal).formatted()]) {
            let offers = boss.offers(state.averages, yesterday: ordinal > 1 ? days[today - 1]?.points : nil)
            let replies = (offers.map(Optional.some) + [nil]).map { bonus -> CampaignReply in
                let reply = CampaignLines.bonusReply(boss, bonus)
                return CampaignReply(reply.text, CampaignLines.fill(reply.answer, bonusValues(bonus)), bonus: bonus, picks: true)
            }
            lines.append(CampaignLine(speaker: speaker, trigger: trigger, text: morning.text, replies: replies))
        }
        return CampaignDailyOpen(
            boss: boss,
            attempt: attempt,
            ordinal: ordinal,
            you: yesterday.youTotal,
            them: yesterday.bossTotal,
            standing: yesterday.standing,
            clip: ordinal > 1 ? reactionClip(boss, yesterday.standing) : nil,
            lines: lines
        )
    }

    func finishDaily() { markSeen("daily.\(today)") }

    private func reactionClip(_ boss: CampaignBoss, _ standing: CampaignFightScore.Standing) -> CampaignClip? {
        let key = "reaction.\(today)"
        let pool = CampaignClip.pool(boss, standing)
        var fresh = pool.filter { !hasSeen("clip.\($0.id)") }
        if fresh.isEmpty {
            for clip in pool { state?.seen.remove("clip.\(clip.id)") }
            fresh = pool.filter { !hasSeen("reaction.\(today - 1).\($0.id)") }
        }
        guard let clip = fresh.randomElement() ?? pool.randomElement() else { return nil }
        markSeen("clip.\(clip.id)")
        markSeen("\(key).\(clip.id)")
        return clip
    }

    func ringside() -> CampaignLine? {
        guard let state, case let .fight(boss, _) = state.phase,
              (1...CampaignState.fightLength).contains(dayOrdinal), let score = score()
        else { return nil }
        let speaker = CampaignSpeaker(boss)
        let lead = score.youTotal - score.bossTotal
        let leader = lead > 0 ? 1 : lead < 0 ? -1 : 0
        if leader != 0, leader != state.leader {
            let changed = state.leader != 0
            self.state?.leader = leader
            save()
            if changed { return line(speaker, leader > 0 ? .youTookLead : .bossTookLead) }
        }
        if let today = todayDay {
            for ring in CampaignRing.allCases where today.isClosed(ring) && !hasSeen("ring.\(self.today).\(ring.rawValue)") {
                markSeen("ring.\(self.today).\(ring.rawValue)")
                return line(speaker, .ringClosed, ["ring": ring.title])
            }
        }
        return nil
    }

    func morningLine() -> CampaignLine? {
        guard case let .fight(boss, _)? = state?.phase, let score = score() else { return nil }
        guard let line = line(CampaignSpeaker(boss), .morning(score.standing)) else { return nil }
        return CampaignLine(speaker: line.speaker, trigger: line.trigger, text: line.text, replies: [])
    }

    func restLines() -> [CampaignLine] {
        guard case let .rest(next)? = state?.phase else { return [] }
        return [line(.dana, .restDays), line(CampaignSpeaker(next), .restDays)].compactMap { $0 }
    }

    func resultLines(_ result: CampaignResult) -> [CampaignLine] {
        let trigger: CampaignTrigger = result.won ? .win : .loss
        return [line(CampaignSpeaker(result.boss), trigger), line(.dana, trigger)].compactMap { $0 }
    }

    func rematchLine(_ boss: CampaignBoss) -> CampaignLine? { line(CampaignSpeaker(boss), .rematch) }

    func championLine() -> CampaignLine? { line(.dana, .title) }

    func skipRest() {
        state?.skipRest(today: today)
        save()
        Task { await refresh() }
    }

    func leave() {
        state = nil
        days = [:]
        save()
    }

    func open() {
        Task {
            try? await Task.sleep(for: .seconds(0.45))
            isPresented = true
        }
    }

    private func save() {
        guard persists else { return }
        let saved = Saved(state: state, signedOn: signedOn, introSeen: introSeen)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private static func read(_ environment: CompetitionEnvironmentClient, from start: Date) async -> [CampaignDay?] {
        let context = await environment.context()
        guard let calendar = try? CompetitionCalendar(timeZoneIdentifier: context.timeZoneIdentifier),
              let day = try? calendar.day(containing: start),
              let window = try? CompetitionActivityWindow(calendar: calendar, startDay: day),
              let read = try? await environment.read(window)
        else { return [] }
        return read.days.map { result in
            guard case let .snapshot(_, snapshot) = result else { return nil }
            return ActivityScoreCalculator.score(snapshot, policy: .healthKitCompatibility)
                .availableScore.map { CampaignDay($0, snapshot: snapshot) }
        }
    }

#if DEBUG
    private init(seededStep step: String) {
        persists = false
        readDays = { _ in [] }
        measure = { (412, CampaignAverages(move: 480, exercise: 28, stand: 9, weakestRing: .stand)) }
        unlockOverride = step == "locked" ? 1 : 3
        baseline = 412
        averages = CampaignAverages(move: 480, exercise: 28, stand: 9, weakestRing: .stand)
        let loses = step == "rematch"
        readDays = { [unowned self] start in
            let first = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: self.signedOn), to: start).day ?? 0
            return (first..<first + 7).map { Self.fakeDay($0, loses: loses) }
        }
        let back: [String: Int] = [
            "faceoff": 1, "daily": 3, "match": 3, "fightend": 8, "rest": 9, "rematch": 8,
            "title-faceoff": 23, "title": 30, "champion": 30,
        ]
        isPresented = !["home", "locked", "map"].contains(step)
        guard let days = back[step] else { return }
        sign(name: "The Quiet Storm")
        signedOn = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let watched = ["faceoff.mike.1", "faceoff.jeff.1", "end.1", "end.2"]
        switch step {
        case "faceoff": break
        case "daily": state?.seen = ["faceoff.mike.1", "daily.1", "daily.2"]
        case "match": state?.seen = ["faceoff.mike.1", "daily.1", "daily.2", "daily.3"]
        case "fightend": state?.seen = ["faceoff.mike.1"]
        case "rematch": state?.seen = ["faceoff.mike.1", "end.1"]
        case "title": state?.seen = Set(watched + ["faceoff.greg.1"])
        case "champion": state?.seen = Set(watched + ["faceoff.greg.1", "end.3"])
        default: state?.seen = Set(watched)
        }
        state?.pick(CampaignBonus(.exercise, averages: averages ?? CampaignAverages(), yesterday: nil), on: 2)
        Task { @MainActor in await refresh() }
    }

    func advanceDay() {
        signedOn = Calendar.current.date(byAdding: .day, value: -1, to: signedOn) ?? signedOn
        Task { await refresh() }
    }

    var isSeeded: Bool { !persists }

    private static func fakeDay(_ index: Int, loses: Bool) -> CampaignDay? {
        guard index >= 1 else { return nil }
        if loses { return CampaignDay(points: 150, move: 30, exercise: 20, stand: 40, moveValue: 150, exerciseMinutes: 8, standHours: 5) }
        let mike = [300, 320, 520, 470, 380, 500, 460]
        let points = index <= 7 ? mike[index - 1] : index <= 18 ? 560 : 600
        let exercise: Double = index % 3 == 0 ? 80 : 120
        return CampaignDay(
            points: points, move: 140, exercise: exercise, stand: 110,
            moveValue: 560, exerciseMinutes: index % 3 == 0 ? 31 : 46, standHours: 11
        )
    }

    static func debugArgument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func cue(_ id: String) {
        guard let path = debugArgument("--campaign-cue-log") else { return }
        let line = "\(id) \(Date.now.timeIntervalSince1970)\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(line.utf8))
        }
    }
#endif
}
