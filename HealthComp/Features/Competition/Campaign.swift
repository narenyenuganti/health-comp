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

    var initials: String {
        switch self {
        case .mike: "MM"
        case .jeff: "JN"
        case .greg: "CG"
        }
    }

    var tint: Color {
        switch self {
        case .mike: Theme.stand
        case .jeff: Theme.sleep
        case .greg: Theme.move
        }
    }

    var pace: String { mode.rawValue.capitalized }

    var avatar: UIImage? {
        Bundle.main.path(forResource: "avatar_\(self)", ofType: "jpg", inDirectory: "Campaign")
            .flatMap(UIImage.init(contentsOfFile:))
    }

    var tagline: String {
        switch self {
        case .mike: "The deadpan professor"
        case .jeff: "The calm analyst"
        case .greg: "The loudest coach alive"
        }
    }

    var moveName: String {
        switch self {
        case .mike: "Homework"
        case .jeff: "Peer Review"
        case .greg: "Harder Than Last Time"
        }
    }

    var moveDetail: String {
        switch self {
        case .mike: "Each day for the rest of the week, he sets you a target. Beat it and you get +50 points. Miss it and he gets +50."
        case .jeff: "He studies your data and attacks your weakest ring for the rest of the week. Miss that ring and he gets +50."
        case .greg: "Two surge days at random. The last day counts double."
        }
    }

    var medal: String {
        switch self {
        case .mike: "The Professor’s Notes"
        case .jeff: "Peer Reviewed"
        case .greg: "Harder Than Last Time"
        }
    }

    var morningLine: String {
        switch self {
        case .mike: "Good morning. Is this your first week? It depends."
        case .jeff: "A 2026 meta-analysis of your Tuesdays shows a clear trend."
        case .greg: "HARDER THAN LAST TIME!!!"
        }
    }

    var behindLine: String {
        switch self {
        case .mike: "All I feel is rage."
        case .jeff: "New data just came in."
        case .greg: "Natty or not? I NEED TO SEE BLOOD WORK."
        }
    }

    var aheadLine: String {
        switch self {
        case .mike: "Control. The. Steps."
        case .jeff: "Whatever I say goes. Today I say: stand more."
        case .greg: "That’s GARBAGE effort that belongs in the GARBAGE."
        }
    }

    var winLine: String {
        switch self {
        case .mike: "You beat me. Science needs a minute. I need a second lunch."
        case .jeff: "I was wrong. Again."
        case .greg: "FINE. TAKE IT. I PUT KETCHUP ON IT. YOU’RE WELCOME."
        }
    }

    var loseLine: String {
        switch self {
        case .mike: "It depends. Mostly on you."
        case .jeff: "The research is clear."
        case .greg: "Come back when you work HARDER."
        }
    }

    var key: String {
        switch self {
        case .mike: "mike"
        case .jeff: "jeff"
        case .greg: "greg"
        }
    }
}

extension CampaignBoss: Identifiable {
    public var id: Int { rawValue }
}

extension CampaignRing {
    var title: String { rawValue.capitalized }
}

extension CampaignPerk {
    var title: String {
        switch self {
        case .secondWind: "Second wind"
        case .headStart: "Head start"
        case .scoutReport: "Scout report"
        }
    }

    var detail: String {
        switch self {
        case .secondWind: "2× points for 1 hour"
        case .headStart: "+50 points on day 1"
        case .scoutReport: "See his plan for 1 day"
        }
    }
}

extension CampaignQuest {
    var title: String {
        switch kind {
        case .moveStreak: "Close Move 2 days in a row"
        case .exerciseDays: "Close Exercise on 3 days"
        }
    }
}

struct CampaignClip: Decodable, Identifiable, Equatable {
    let id: String
    let file: String
    let speaker: String
    let line: String
    let credit: String?
    let real: Bool

    private static let folder = "Campaign"

    var url: URL? {
        Bundle.main.url(forResource: file, withExtension: "mp4", subdirectory: Self.folder)
    }

    var poster: UIImage? {
        Bundle.main.path(forResource: file, ofType: "jpg", inDirectory: Self.folder)
            .flatMap(UIImage.init(contentsOfFile:))
    }

    static let manifest: [String: CampaignClip] = {
        guard let url = Bundle.main.url(forResource: "clips", withExtension: "json", subdirectory: folder),
              let data = try? Data(contentsOf: url),
              let clips = try? JSONDecoder().decode([CampaignClip].self, from: data)
        else { return [:] }
        return Dictionary(clips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }()

    static func pool(_ boss: CampaignBoss, _ standing: CampaignFightScore.Standing) -> [CampaignClip] {
        manifest.values.filter { $0.id.hasPrefix("\(boss.key).\(standing.rawValue).") }.sorted { $0.id < $1.id }
    }
}

struct CampaignScene: Identifiable, Equatable {
    let id: String
    let chip: String
    let speaker: String
    let line: String
    let boss: CampaignBoss

    var clip: CampaignClip? { CampaignClip.manifest[id] }

    static func reaction(_ boss: CampaignBoss, _ standing: CampaignFightScore.Standing, day: Int, clip: CampaignClip?) -> Self {
        let chip = switch standing {
        case .playerLeading: "Day \(day) · You’re ahead"
        case .close: "Day \(day) · It’s close"
        case .playerBehind: "Day \(day) · You’re behind"
        }
        return Self(
            id: clip?.id ?? "\(boss.key).\(standing.rawValue)",
            chip: chip,
            speaker: boss.name,
            line: clip?.line ?? standing.fallbackLine(boss),
            boss: boss
        )
    }
}

extension CampaignFightScore.Standing {
    func fallbackLine(_ boss: CampaignBoss) -> String {
        switch self {
        case .playerLeading: "You’re ahead of \(boss.name)."
        case .close: "You and \(boss.name) are neck and neck."
        case .playerBehind: "\(boss.name) is ahead."
        }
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
        var isHidden: Bool
    }

    private static let storageKey = "healthcomp.campaign.v1"

    private(set) var state: CampaignState?
    private(set) var signedOn = Date.now
    private(set) var isHidden = false
    private(set) var baseline: Int?
    private var days: [Int: CampaignDay] = [:]
    @ObservationIgnored private var persists = true
    @ObservationIgnored private var readDays: (Date) async -> [CampaignDay?]
    @ObservationIgnored private var measureBaseline: () async -> Int

    private init() {
        let environment = CompetitionEnvironmentClient.production()
        readDays = { start in await Self.read(environment, from: start) }
        measureBaseline = {
            let context = await environment.context()
            return PracticeMatch.baselineDailyPoints(
                await PracticeMatch.readLastTwoWeeks(environment: environment, context: context)
            )
        }
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            state = saved.state
            signedOn = saved.signedOn
            isHidden = saved.isHidden
        }
    }

    var isCardShown: Bool {
        guard !isHidden else { return false }
        guard let state, state.phase == .finished else { return true }
        return !state.seen.contains("finale")
    }

    var today: Int {
        let calendar = Calendar.current
        return calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: signedOn),
            to: calendar.startOfDay(for: now)
        ).day ?? 0
    }

    var dayOrdinal: Int {
        guard let state else { return 0 }
        return today - state.phaseStart + 1
    }

    private var todayProgress: Int {
        guard persists else { return 10_000 }
        let calendar = Calendar.current
        let elapsed = now.timeIntervalSince(calendar.startOfDay(for: now))
        return min(10_000, max(0, Int(elapsed / 86_400 * 10_000)))
    }

    private var now: Date { Date.now }

    func score() -> CampaignFightScore? {
        guard let state, case .fight = state.phase else { return nil }
        let count = min(max(dayOrdinal, 0), CampaignState.fightLength)
        let week = (0..<count).map { days[state.phaseStart + $0] }
        return state.score(days: week, todayProgress: dayOrdinal <= CampaignState.fightLength ? todayProgress : nil)
    }

    var todayDay: CampaignDay? { days[today] }

    var campDays: [CampaignDay?] {
        guard let state, case .camp = state.phase else { return [] }
        return (0..<min(max(dayOrdinal, 0), CampaignState.campLength)).map { days[state.phaseStart + $0] }
    }

    func loadBaseline() async {
        guard baseline == nil else { return }
        baseline = await measureBaseline()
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
            save()
        }
    }

    func sign(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        state = CampaignState(
            fighterName: trimmed.isEmpty ? "The Quiet Storm" : trimmed,
            baseline: baseline ?? PracticeMatch.fallbackBaselineDailyPoints,
            seed: persists ? .random(in: .min ... .max) : 424_242
        )
        signedOn = now
        isHidden = false
        save()
    }

    func markSeen(_ key: String) {
        guard state?.seen.insert(key).inserted == true else { return }
        save()
    }

    func hasSeen(_ key: String) -> Bool { state?.seen.contains(key) == true }

    func dailyReaction() -> CampaignScene? {
        guard case let .fight(boss, attempt)? = state?.phase,
              (1...CampaignState.fightLength).contains(dayOrdinal),
              let score = score()
        else { return nil }
        let key = "reaction.\(boss.key).\(attempt).\(dayOrdinal)"
        guard !hasSeen(key) else { return nil }
        let standing = score.standing
        let pool = CampaignClip.pool(boss, standing)
        var fresh = pool.filter { !hasSeen("clip.\($0.id)") }
        if fresh.isEmpty {
            let yesterday = "reaction.\(boss.key).\(attempt).\(dayOrdinal - 1)."
            for clip in pool { state?.seen.remove("clip.\(clip.id)") }
            fresh = pool.filter { !hasSeen(yesterday + $0.id) }
        }
        let clip = fresh.randomElement() ?? pool.randomElement()
        markSeen(key)
        if let clip {
            markSeen("clip.\(clip.id)")
            markSeen("\(key).\(clip.id)")
        }
        return .reaction(boss, standing, day: dayOrdinal, clip: clip)
    }

    func choosePerk(_ perk: CampaignPerk) {
        state?.choosePerk(perk)
        save()
    }

    func skipCamp() {
        state?.skipCamp(today: today)
        save()
        Task { await refresh() }
    }

    func leave() {
        state = nil
        isHidden = true
        save()
    }

    private func save() {
        guard persists else { return }
        let saved = Saved(state: state, signedOn: signedOn, isHidden: isHidden)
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
                .availableScore.map(CampaignDay.init)
        }
    }

#if DEBUG
    private init(seededStep step: String) {
        persists = false
        readDays = { _ in (0..<7).map { _ in nil } }
        measureBaseline = { 420 }
        readDays = { [unowned self] start in
            let first = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: self.signedOn), to: start).day ?? 0
            return (first..<first + 7).map(Self.fakeDay)
        }
        baseline = 420
        guard step != "home" else { return }
        sign(name: "The Quiet Storm")
        state?.seen = step == "map" ? ["prologue"] : ["prologue", "walkout.mike.1", "bell.1"]
        let path = ["match": [3], "camp": [9], "jeff": [8], "greg": [8, 15], "finale": [8, 15, 22]][step] ?? []
        Task { @MainActor in
            for day in path {
                signedOn = Calendar.current.date(byAdding: .day, value: -day, to: Date.now) ?? Date.now
                await refresh()
                guard step != "camp", case .camp = state?.phase else { continue }
                for count in 1...max(1, state?.results.count ?? 1) { markSeen("bell.\(count)") }
                state?.skipCamp(today: today)
            }
        }
    }

    func advanceDay() {
        signedOn = Calendar.current.date(byAdding: .day, value: -1, to: signedOn) ?? signedOn
        Task { await refresh() }
    }

    var isSeeded: Bool { !persists }

    private static func fakeDay(_ index: Int) -> CampaignDay? {
        let mike = [430, 450, 520, 470, 380, 500, 460]
        let jeff = [560, 540, 580, 560, 570, 590, 560]
        switch index {
        case 1...7:
            return CampaignDay(points: mike[index - 1], move: 140, exercise: 120, stand: 110)
        case 8...14 where index - 8 < jeff.count:
            let exercise: Double = index % 3 == 0 ? 80 : 120
            return CampaignDay(points: jeff[index - 8], move: 200, exercise: exercise, stand: 190)
        default:
            return CampaignDay(points: 600, move: 200, exercise: 200, stand: 200)
        }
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
