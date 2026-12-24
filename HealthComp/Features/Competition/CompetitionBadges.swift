import CompetitionCore
import SwiftUI

enum CompetitionBadgeKind: String, CaseIterable, Identifiable, Sendable {
    case sweep, comeback, photoFinish, tripleCrown, defender, fullWeek, hotStreak, collector, rival

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sweep: "Sweep"
        case .comeback: "Comeback"
        case .photoFinish: "Photo finish"
        case .tripleCrown: "Triple crown"
        case .defender: "Defender"
        case .fullWeek: "Full week"
        case .hotStreak: "Hot streak"
        case .collector: "Collector"
        case .rival: "Rival"
        }
    }

    var rule: String {
        switch self {
        case .sweep: "Win all seven days of a week"
        case .comeback: "Win a week you trailed going into the last day"
        case .photoFinish: "Win by fewer than 10 points"
        case .tripleCrown: "Win Move, Exercise and Stand in one week"
        case .defender: "Defend one belt three weeks running"
        case .fullWeek: "Score on every day of a week"
        case .hotStreak: "Win five weeks in a row"
        case .collector: "Hold three belts at once"
        case .rival: "Play ten weeks with one person"
        }
    }

    var goal: Int? {
        switch self {
        case .defender, .collector: 3
        case .hotStreak: 5
        case .rival: 10
        case .sweep, .comeback, .photoFinish, .tripleCrown, .fullWeek: nil
        }
    }
}

struct CompetitionBadge: Equatable, Identifiable {
    let kind: CompetitionBadgeKind
    var count = 0
    var latest: CompetitionID?
    var progress = 0

    var id: String { kind.rawValue }
    var isEarned: Bool { count > 0 }

    var countText: String {
        if isEarned { return "×\(count)" }
        guard let goal = kind.goal else { return "Not yet" }
        return kind == .hotStreak ? "Best \(progress)" : "\(min(progress, goal)) of \(goal)"
    }

    var gridText: String? {
        isEarned ? (count > 1 ? countText : nil) : (kind.goal == nil ? nil : countText)
    }

    var accessibilityText: String {
        let state: String
        if isEarned {
            state = "earned \(competitionTimesText(count))"
        } else if let goal = kind.goal {
            state = kind == .hotStreak ? "not yet, best \(progress)" : "not yet, \(min(progress, goal)) of \(goal)"
        } else {
            state = "not yet"
        }
        return "\(kind.name), \(state). \(kind.rule)."
    }
}

func competitionTimesText(_ count: Int) -> String {
    switch count {
    case 1: "once"
    case 2: "twice"
    default: "\(count) times"
    }
}

struct CompetitionBadgeBook: Equatable {
    var badges: [CompetitionBadge] = []
    var byWeek: [CompetitionID: [CompetitionBadgeKind]] = [:]
}

func competitionBadgeBook(_ competitions: [LocalCompetitionPresentation]) -> CompetitionBadgeBook {
    struct Pair {
        var weeks = 0
        var youHold = false
        var defenses = 0
    }
    var found: [CompetitionBadgeKind: CompetitionBadge] = [:]
    var byWeek: [CompetitionID: [CompetitionBadgeKind]] = [:]
    func earn(_ kind: CompetitionBadgeKind, _ week: LocalCompetitionPresentation) {
        found[kind, default: CompetitionBadge(kind: kind)].count += 1
        found[kind]?.latest = week.id
        if kind != .fullWeek { byWeek[week.id, default: []].append(kind) }
    }
    func reach(_ kind: CompetitionBadgeKind, _ value: Int) {
        let best = max(found[kind]?.progress ?? 0, value)
        found[kind, default: CompetitionBadge(kind: kind)].progress = best
    }

    var streak = 0
    var held = 0
    var pairs: [String: Pair] = [:]
    for week in competitionHistoryWeeks(competitions).reversed() {
        guard let result = week.terminalResult else { continue }
        let days = week.days.sorted { $0.ordinal < $1.ordinal }
        let won = result.outcome == .win

        if days.count == 7, days.allSatisfy({ ($0.ownerAcceptedPoints ?? 0) > 0 }) {
            earn(.fullWeek, week)
        }
        if won {
            if competitionDayOutcomes(week) == Array(repeating: CompetitionOutcome.win, count: 7) {
                earn(.sweep, week)
            }
            let beforeLastDay = days.filter { $0.ordinal < 7 }.reduce(0.0) {
                $0 + ($1.ownerAcceptedPoints ?? 0) - ($1.opponentRevealedPoints ?? 0)
            }
            if days.count == 7, beforeLastDay < 0 { earn(.comeback, week) }
            if result.userPoints - result.opponentPoints < 10 { earn(.photoFinish, week) }
            if let split = competitionRingSplit(week.days), zip(split.you, split.them).allSatisfy({ $0 > $1 }) {
                earn(.tripleCrown, week)
            }
        }

        streak = won ? streak + 1 : 0
        if streak == 5 { earn(.hotStreak, week) }
        reach(.hotStreak, streak)

        var pair = pairs[week.opponentIdentity] ?? Pair()
        pair.weeks += 1
        if pair.weeks == 10 { earn(.rival, week) }
        reach(.rival, pair.weeks)
        if week.opponentDisplayName != competitionFormerCompetitorName {
            switch result.outcome {
            case .win where pair.youHold:
                pair.defenses += 1
                if pair.defenses == 3 { earn(.defender, week) }
            case .win:
                pair.youHold = true
                pair.defenses = 0
            case .loss:
                pair.youHold = false
                pair.defenses = 0
            case .tie:
                break
            }
            reach(.defender, pair.defenses)
        }
        pairs[week.opponentIdentity] = pair

        let nowHeld = pairs.values.filter(\.youHold).count
        if nowHeld >= 3, held < 3 { earn(.collector, week) }
        reach(.collector, nowHeld)
        held = nowHeld
    }

    let all = CompetitionBadgeKind.allCases.map { found[$0] ?? CompetitionBadge(kind: $0) }
    return CompetitionBadgeBook(badges: all.filter(\.isEarned) + all.filter { !$0.isEarned }, byWeek: byWeek)
}

func competitionDayOutcomes(_ week: LocalCompetitionPresentation) -> [CompetitionOutcome?] {
    week.days.sorted { $0.ordinal < $1.ordinal }.map { day in
        switch competitionDayOutcome(day, currentDayOrdinal: nil) {
        case .won: .win
        case .lost: .loss
        case .tied: .tie
        case .today, .upcoming, .noData: nil
        }
    }
}

func competitionWeekVersusText(_ week: LocalCompetitionPresentation) -> String {
    switch week.terminalResult?.outcome {
    case .win: "beat \(week.opponentDisplayName)"
    case .loss: "lost to \(week.opponentDisplayName)"
    case .tie, nil: "tied with \(week.opponentDisplayName)"
    }
}

enum CompetitionWeekFilter: String, CaseIterable, Identifiable {
    case all, won, lost

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .won: "Won"
        case .lost: "Lost"
        }
    }
}

func competitionFilteredWeeks(
    _ weeks: [LocalCompetitionPresentation],
    filter: CompetitionWeekFilter,
    person: String?
) -> [LocalCompetitionPresentation] {
    weeks.filter { week in
        guard person == nil || week.opponentIdentity == person else { return false }
        switch filter {
        case .all: return true
        case .won: return week.terminalResult?.outcome == .win
        case .lost: return week.terminalResult?.outcome == .loss
        }
    }
}

struct CompetitionOwnRecord: Equatable, Identifiable {
    let label: String
    let value: String
    let detail: String
    var weekID: CompetitionID?
    var ring: Int?

    var id: String { label }
}

struct CompetitionOwnRecordSection: Equatable, Identifiable {
    let title: String
    let rows: [CompetitionOwnRecord]

    var id: String { title }
}

func competitionOwnRecordSections(
    _ weeks: [LocalCompetitionPresentation],
    now: Date,
    locale: Locale = .current
) -> [CompetitionOwnRecordSection] {
    func points(_ value: Double) -> String { competitionPointsText(value, locale: locale) }
    func range(_ week: LocalCompetitionPresentation) -> String {
        week.acceptedConfiguration.flatMap {
            competitionScheduleDateRangeText($0.schedule, now: now, locale: locale)
        } ?? ""
    }
    func date(_ day: LocalCompetitionDayPresentation) -> String {
        competitionDayText(day.day, now: now, locale: locale)
    }
    func margin(_ week: LocalCompetitionPresentation) -> Double {
        (week.terminalResult?.userPoints ?? 0) - (week.terminalResult?.opponentPoints ?? 0)
    }
    func best<T>(_ items: [T], _ value: (T) -> Double) -> T? {
        items.reduce(T?.none) { held, item in
            held.map { value(item) >= value($0) ? item : $0 } ?? item
        }
    }
    let standardWeeks = weeks.filter(\.metrics.isDefaultRings)
    let standardDays = standardWeeks.flatMap { week in
        week.days.sorted { $0.ordinal < $1.ordinal }.map { (week: week, day: $0) }
    }
    let days = weeks.flatMap { week in
        week.days.sorted { $0.ordinal < $1.ordinal }.map { (week: week, day: $0) }
    }

    var scoring: [CompetitionOwnRecord] = []
    if let week = best(standardWeeks, \.userPoints) {
        scoring.append(.init(
            label: "Best week", value: points(week.userPoints),
            detail: "\(range(week)) · \(competitionWeekVersusText(week))", weekID: week.id
        ))
    }
    if let top = best(standardDays.filter { $0.day.ownerAcceptedPoints != nil }, { $0.day.ownerAcceptedPoints ?? 0 }) {
        scoring.append(.init(
            label: "Best day", value: points(top.day.ownerAcceptedPoints ?? 0),
            detail: date(top.day), weekID: top.week.id
        ))
    }
    let wins = weeks.filter { $0.terminalResult?.outcome == .win }
    if let week = best(wins, margin) {
        scoring.append(.init(
            label: "Biggest win", value: "+\(points(margin(week)))",
            detail: "\(range(week)) · \(competitionWeekVersusText(week))", weekID: week.id
        ))
    }
    if wins.count > 1, let week = best(wins, { -margin($0) }) {
        scoring.append(.init(
            label: "Closest win", value: "+\(points(margin(week)))",
            detail: "\(range(week)) · \(competitionWeekVersusText(week))", weekID: week.id
        ))
    }

    var streaks: [CompetitionOwnRecord] = []
    var run = 0
    var longest: (count: Int, last: Int) = (0, 0)
    for (index, week) in weeks.enumerated() {
        run = week.terminalResult?.outcome == .win ? run + 1 : 0
        if run > 0, run >= longest.count { longest = (run, index) }
    }
    if longest.count > 1 {
        let last = weeks[longest.last]
        streaks.append(.init(
            label: "Win streak", value: String(longest.count),
            detail: longest.last == weeks.count - 1 ? "Still going" : "Ended \(range(last))", weekID: last.id
        ))
    }
    run = 0
    longest = (0, 0)
    for (index, entry) in days.enumerated() {
        let you = entry.day.ownerAcceptedPoints, them = entry.day.opponentRevealedPoints
        run = (you ?? 0) > (them ?? .infinity) ? run + 1 : 0
        if run > 0, run >= longest.count { longest = (run, index) }
    }
    if longest.count > 1 {
        let last = days[longest.last]
        streaks.append(.init(
            label: "Days won in a row", value: String(longest.count),
            detail: "Ended \(date(last.day))", weekID: last.week.id
        ))
    }
    if let record = best(competitionOpponentRecords(weeks), { Double($0.belt.you.longestReign) }),
       record.belt.you.longestReign > 0 {
        streaks.append(.init(
            label: "Longest reign", value: String(record.belt.you.longestReign),
            detail: "Weeks, against \(record.opponentDisplayName)"
        ))
    }

    let ringed = days.filter { $0.day.ownerAcceptedPoints != nil && $0.day.ownerRingPoints?.count == 3 }
    let rings = ["Move", "Exercise", "Stand"].enumerated().compactMap { ring, name -> CompetitionOwnRecord? in
        guard let top = best(ringed, { $0.day.ownerRingPoints?[ring] ?? 0 }) else { return nil }
        return CompetitionOwnRecord(
            label: name, value: points(top.day.ownerRingPoints?[ring] ?? 0),
            detail: date(top.day), weekID: top.week.id, ring: ring
        )
    }

    return [
        CompetitionOwnRecordSection(title: "Scoring", rows: scoring),
        CompetitionOwnRecordSection(title: "Streaks", rows: streaks),
        CompetitionOwnRecordSection(title: "Best day by ring", rows: rings),
    ].filter { !$0.rows.isEmpty }
}

struct CompetitionBadgePlate: View {
    let kind: CompetitionBadgeKind
    let isEarned: Bool
    var size: CGFloat = 46

    var body: some View {
        CompetitionMedal(art: .badge(kind), isEarned: isEarned, size: size)
    }
}

struct CompetitionDayMarks: View {
    let outcomes: [CompetitionOutcome?]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(outcomes.indices, id: \.self) { index in
                switch outcomes[index] {
                case .win: SlantedBar().fill(Theme.youFill)
                case .loss: SlantedBar().fill(Theme.ink)
                case .tie: SlantedBar().fill(Theme.tertiary)
                case nil: HatchBar()
                }
            }
            .frame(width: 6, height: 9)
        }
        .accessibilityHidden(true)
    }
}

struct CompetitionBadgesRow: View {
    let badges: [CompetitionBadge]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let earned = badges.filter(\.isEarned)
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                SectionLabel("Badges", detail: "\(earned.count) of \(badges.count)")
                DisclosureChevron()
            }
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(badges.prefix(4)) { badge in
                        VStack(spacing: 8) {
                            CompetitionBadgePlate(kind: badge.kind, isEarned: badge.isEarned, size: 66)
                            Text(badge.kind.name)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(badge.isEarned ? Theme.ink : Theme.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Badges, \(earned.count) of \(badges.count) earned")
        .accessibilityHint("Opens your badges")
    }
}

struct CompetitionRivalTrophy: Equatable, Identifiable {
    let opponentIdentity: String
    let opponentDisplayName: String
    let wins: Int
    let losses: Int
    let ties: Int
    let latestWin: CompetitionID
    let latestWeek: LocalCompetitionPresentation

    var id: String { opponentIdentity }

    var recordText: String {
        ([wins, losses] + (ties > 0 ? [ties] : [])).map(String.init).joined(separator: "–")
    }
}

func competitionRivalTrophies(
    _ competitions: [LocalCompetitionPresentation]
) -> [CompetitionRivalTrophy] {
    let records = competitionOpponentRecords(competitions)
    var trophies: [CompetitionRivalTrophy] = []
    for record in records where record.wins > 0
        && record.opponentDisplayName != competitionFormerCompetitorName {
        let wins = competitionHistoryWeeks(competitions).filter {
            $0.opponentIdentity == record.opponentIdentity && $0.terminalResult?.outcome == .win
        }
        guard let latest = wins.first else { continue }
        trophies.append(CompetitionRivalTrophy(
            opponentIdentity: record.opponentIdentity,
            opponentDisplayName: record.opponentDisplayName,
            wins: record.wins,
            losses: record.losses,
            ties: record.ties,
            latestWin: latest.id,
            latestWeek: latest
        ))
    }
    return trophies.sorted { lhs, rhs in
        if lhs.wins != rhs.wins { return lhs.wins > rhs.wins }
        return lhs.opponentDisplayName.localizedStandardCompare(rhs.opponentDisplayName) == .orderedAscending
    }
}

private struct TrophyCase: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .stage(light: UnitPoint(x: 0.5, y: 0.1), radius: 260)
    }
}

struct CompetitionBadgesView: View {
    let publication: LocalCompetitionPublication
    let openWeek: (CompetitionID) -> Void

    @State private var shown: CompetitionBadge?
    @State private var shownRival: CompetitionRivalTrophy?
    @State private var pendingWeek: CompetitionID?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .headline) private var medalSize: CGFloat = 80

    var body: some View {
        let competitions = publication.dashboard.competitions
        let book = competitionBadgeBook(competitions)
        let rivals = competitionRivalTrophies(competitions)
        let earned = book.badges.filter(\.isEarned)
        let notYet = book.badges.filter { !$0.isEarned }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                section("Earned", count: "\(earned.count) of \(book.badges.count)", countIdentifier: "competition.badges.count") {
                    if earned.isEmpty {
                        Text("Win a week to earn your first badge.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                            .padding(.horizontal, 4)
                    } else {
                        grid(earned) { badgeButton($0) }
                            .modifier(TrophyCase())
                    }
                }

                if !rivals.isEmpty {
                    section("Rival trophies", count: "\(rivals.count)") {
                        if rivals.count == 1, !dynamicTypeSize.isAccessibilitySize {
                            rivalButton(rivals[0]) { oneRival(rivals[0]) }
                        } else {
                            grid(rivals) { trophy in
                                rivalButton(trophy) {
                                    medalCell(
                                        art: art(trophy),
                                        isEarned: true,
                                        name: trophy.opponentDisplayName,
                                        count: trophy.wins > 1 ? "×\(trophy.wins)" : nil
                                    )
                                }
                            }
                            .modifier(TrophyCase())
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("competition.badges.rivals")
                }

                if !notYet.isEmpty {
                    section("Not yet", count: "\(notYet.count)") {
                        grid(notYet) { badgeButton($0) }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 24)
                            .themePanel()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .pageEdge()
        .background(Theme.ground)
        .navigationTitle("Badges")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("competition.badges")
        .sheet(item: $shown, onDismiss: {
            if let week = pendingWeek {
                pendingWeek = nil
                openWeek(week)
            }
        }) { badge in
            CompetitionBadgeSheet(
                badge: badge,
                week: competitions.first { $0.id == badge.latest },
                now: publication.evaluatedAt,
                open: {
                    pendingWeek = $0
                    shown = nil
                }
            )
            .presentationDetents([.large])
        }
        .sheet(item: $shownRival, onDismiss: {
            if let week = pendingWeek {
                pendingWeek = nil
                openWeek(week)
            }
        }) { trophy in
            CompetitionRivalTrophySheet(
                trophy: trophy,
                now: publication.evaluatedAt,
                open: {
                    pendingWeek = $0
                    shownRival = nil
                }
            )
            .presentationDetents([.large])
        }
    }

    private func section<Content: View>(
        _ title: String,
        count: String,
        countIdentifier: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionLabel(title)
                Spacer(minLength: 8)
                Text(count)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .accessibilityIdentifier(countIdentifier ?? "")
            }
            .padding(.horizontal, 4)
            content()
        }
    }

    private func grid<Item: Identifiable, Cell: View>(
        _ items: [Item],
        @ViewBuilder cell: @escaping (Item) -> Cell
    ) -> some View {
        let columns = dynamicTypeSize.isAccessibilitySize ? 1 : 3
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        return Grid(alignment: .top, horizontalSpacing: 8, verticalSpacing: 22) {
            ForEach(rows.indices, id: \.self) { index in
                GridRow {
                    ForEach(rows[index]) { cell($0) }
                    ForEach(rows[index].count..<columns, id: \.self) { _ in
                        Color.clear.gridCellUnsizedAxes(.vertical)
                    }
                }
            }
        }
    }

    private func art(_ trophy: CompetitionRivalTrophy) -> CompetitionMedalArt {
        .rival(name: trophy.opponentDisplayName, photo: trophy.latestWeek.opponentProfileID)
    }

    private func rivalButton<Label: View>(
        _ trophy: CompetitionRivalTrophy, @ViewBuilder label: () -> Label
    ) -> some View {
        Button { shownRival = trophy } label: { label() }
            .buttonStyle(CompetitionPressButtonStyle())
            .accessibilityLabel(
                "Victory over \(trophy.opponentDisplayName), \(competitionTimesText(trophy.wins)). Record \(trophy.recordText)."
            )
            .accessibilityIdentifier("competition.badge.rival.\(trophy.opponentIdentity)")
    }

    private func oneRival(_ trophy: CompetitionRivalTrophy) -> some View {
        HStack(spacing: 18) {
            CompetitionMedal(art: art(trophy), isEarned: true, size: 84)
            VStack(alignment: .leading, spacing: 2) {
                Text(trophy.opponentDisplayName)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text("Beaten \(competitionTimesText(trophy.wins))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            DisclosureChevron()
        }
        .padding(Theme.cardInset)
        .frame(maxWidth: .infinity)
        .stage(light: UnitPoint(x: 0.17, y: 0.5), strength: 0.36, radius: 150, cornerRadius: Theme.cardRadius)
        .contentShape(Rectangle())
    }

    private func badgeButton(_ badge: CompetitionBadge) -> some View {
        Button { shown = badge } label: {
            medalCell(art: .badge(badge.kind), isEarned: badge.isEarned, name: badge.kind.name, count: badge.gridText)
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityLabel(badge.accessibilityText)
        .accessibilityIdentifier("competition.badge.\(badge.kind.rawValue)")
    }

    private func medalCell(art: CompetitionMedalArt, isEarned: Bool, name: String, count: String?) -> some View {
        VStack(spacing: 6) {
            CompetitionMedal(art: art, isEarned: isEarned, size: min(medalSize, 104))
                .padding(.bottom, 2)
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isEarned ? Theme.ink : Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let count {
                Text(count)
                    .font(.themeLabel.monospacedDigit())
                    .foregroundStyle(isEarned ? Theme.youFill : Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .contentShape(Rectangle())
    }
}

private struct CompetitionMedalPage<Details: View>: View {
    let medal: CompetitionTurningMedal
    let title: String
    let rule: String
    let count: String
    let countIdentifier: String
    @ViewBuilder let details: Details

    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 52

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                page.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Color.black.ignoresSafeArea() }
        .overlay(alignment: .topTrailing) {
            CompetitionDrawerCloseButton { dismiss() }
                .accessibilityIdentifier("competition.badge.close")
                .padding(.trailing, 20)
                .padding(.top, 24)
        }
        .environment(\.colorScheme, .dark)
        .presentationBackground(.black)
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
    }

    private var page: some View {
        VStack(spacing: 0) {
            medal
                .background {
                    StageBackground(
                        light: .center, strength: medal.isEarned ? 0.36 : 0.18, radius: 330, base: .clear
                    )
                    .frame(width: 660, height: 660)
                }
            Text(title)
                .font(.score(size: titleSize))
                .foregroundStyle(Theme.ink)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 30)
            Text(rule)
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .padding(.top, 4)
                .padding(.horizontal, 12)
            Text(count)
                .font(.headline)
                .foregroundStyle(medal.isEarned ? Theme.youFill : Theme.secondary)
                .padding(.top, 14)
                .accessibilityIdentifier(countIdentifier)
            details
                .padding(.top, 32)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 480)
        .padding(.horizontal, 16)
        .padding(.vertical, 64)
    }
}

private struct CompetitionMedalWeekRow: View {
    let title: String
    let detail: String
    let identifier: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            CompetitionPageCard(title: title, detail: detail)
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityHint("Opens that week")
        .accessibilityIdentifier(identifier)
    }
}

struct CompetitionBadgeSheet: View {
    let badge: CompetitionBadge
    let week: LocalCompetitionPresentation?
    let now: Date
    let open: (CompetitionID) -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        CompetitionMedalPage(
            medal: CompetitionTurningMedal(
                art: .badge(badge.kind),
                title: badge.kind.name,
                subtitle: badge.isEarned ? "Earned \(badge.countText)" : badge.countText,
                engravedLines: engravedLines,
                isEarned: badge.isEarned
            ),
            title: badge.kind.name,
            rule: badge.kind.rule,
            count: badge.isEarned ? "Earned \(competitionTimesText(badge.count))" : badge.countText,
            countIdentifier: "competition.badge.earned"
        ) {
            if let week {
                CompetitionMedalWeekRow(
                    title: result(week),
                    detail: ["Latest", range(week)].compactMap { $0 }.joined(separator: " · "),
                    identifier: "competition.badge.latest"
                ) { open(week.id) }
            }
        }
        .accessibilityIdentifier("competition.badge.sheet")
    }

    private var engravedLines: [String] {
        guard let week else { return [badge.kind.name] }
        return [badge.kind.name, result(week)] + (range(week).map { [$0] } ?? [])
    }

    private func result(_ week: LocalCompetitionPresentation) -> String {
        let text = competitionWeekVersusText(week)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private func range(_ week: LocalCompetitionPresentation) -> String? {
        week.acceptedConfiguration.flatMap {
            competitionScheduleDateRangeText($0.schedule, now: now, locale: locale)
        }
    }
}

struct CompetitionRivalTrophySheet: View {
    let trophy: CompetitionRivalTrophy
    let now: Date
    let open: (CompetitionID) -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        let range = trophy.latestWeek.acceptedConfiguration.flatMap {
            competitionScheduleDateRangeText($0.schedule, now: now, locale: locale)
        }
        let score = [trophy.latestWeek.userPoints, trophy.latestWeek.opponentPoints]
            .map { competitionPointsText($0, locale: locale) }.joined(separator: " / ")
        CompetitionMedalPage(
            medal: CompetitionTurningMedal(
                art: .rival(name: trophy.opponentDisplayName, photo: trophy.latestWeek.opponentProfileID),
                title: "Rival trophy, \(trophy.opponentDisplayName)",
                subtitle: "won \(competitionTimesText(trophy.wins))",
                engravedLines: [trophy.recordText, "vs \(trophy.opponentDisplayName)"],
                isEarned: true
            ),
            title: "Beat \(trophy.opponentDisplayName)",
            rule: "One for each week you win against \(trophy.opponentDisplayName)",
            count: "Won \(competitionTimesText(trophy.wins))",
            countIdentifier: "competition.rivalTrophy.count"
        ) {
            CompetitionMedalWeekRow(
                title: score,
                detail: ["Latest win", range].compactMap { $0 }.joined(separator: " · "),
                identifier: "competition.rivalTrophy.latest"
            ) { open(trophy.latestWin) }
        }
        .accessibilityIdentifier("competition.rivalTrophy.sheet")
    }
}

struct CompetitionOwnRecordsView: View {
    let publication: LocalCompetitionPublication

    @State private var showsAllTime = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let all = Array(competitionHistoryWeeks(publication.dashboard.competitions).reversed())
        let thisYear = competitionYearWeeks(all, now: publication.evaluatedAt).flatMap {
            $0.weeks.count < all.count ? $0 : nil
        }
        let weeks = showsAllTime ? all : thisYear?.weeks ?? all
        let sections = competitionOwnRecordSections(weeks, now: publication.evaluatedAt, locale: locale)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                CompetitionFormCard(competitions: publication.dashboard.competitions)
                if let thisYear {
                    CompetitionSegments(
                        selection: $showsAllTime, options: [(false, String(thisYear.year)), (true, "All time")]
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Records from")
                    .accessibilityIdentifier("competition.ownRecords.year")
                }
                if sections.isEmpty {
                    Text("Finished matches appear here.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(section.title)
                            .padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, record in
                                if index > 0 {
                                    CompetitionRowDivider(inset: Theme.cardInset + (record.ring == nil ? 0 : 27))
                                }
                                row(record)
                            }
                        }
                        .themePanel()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                    }
                }
            }
            .moving(Motion.settle, value: showsAllTime)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .pageEdge()
        .background(Theme.ground)
        .navigationTitle("Records")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("competition.ownRecords")
    }

    @ViewBuilder
    private func row(_ record: CompetitionOwnRecord) -> some View {
        let identifier = "competition.ownRecords.\(record.label.lowercased().replacing(" ", with: "-"))"
        if let weekID = record.weekID {
            NavigationLink(value: CompetitionHomeRoute.competition(weekID)) {
                content(record, opens: true)
            }
            .buttonStyle(CompetitionRowButtonStyle())
            .accessibilityLabel("\(record.label): \(record.value). \(record.detail)")
            .accessibilityHint("Opens that week")
            .accessibilityIdentifier(identifier)
        } else {
            content(record, opens: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(record.label): \(record.value). \(record.detail)")
                .accessibilityIdentifier(identifier)
        }
    }

    private func content(_ record: CompetitionOwnRecord, opens: Bool) -> some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            if let ring = record.ring {
                SlantedBar()
                    .fill([Theme.ringMove, Theme.ringExercise, Theme.ringStand][ring])
                    .frame(width: 13, height: 18)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(record.label)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                DotText(record.detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.leading)
            if !isStacked { Spacer(minLength: 8) }
            Text(record.value)
                .font(.score(.title))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            DisclosureChevron()
                .opacity(opens ? 1 : 0)
        }
        .padding(.horizontal, Theme.cardInset)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .contentShape(Rectangle())
    }
}

enum CompetitionMedalFamily: String, Equatable {
    case weekly, reign, rival
}

enum CompetitionMedalArt: Equatable {
    case badge(CompetitionBadgeKind)
    case rival(name: String, photo: UUID?)

    var family: CompetitionMedalFamily {
        switch self {
        case .badge(let kind): kind.medalFamily
        case .rival: .rival
        }
    }
}

extension CompetitionBadgeKind {
    var medalFamily: CompetitionMedalFamily {
        CompetitionMedalFamily(rawValue: MedalPicture.outline(ofBadge: rawValue)) ?? .weekly
    }
}

struct CompetitionMedal: View {
    let art: CompetitionMedalArt
    let isEarned: Bool
    var size: CGFloat = 80

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            switch art {
            case .badge(let kind):
                MedalPicture(
                    name: kind.rawValue + (isEarned ? "" : "-locked"), outline: kind.medalFamily.rawValue
                )
                .colorMultiply(isEarned || colorScheme == .light ? .white : Color(white: 0.5))
            case .rival(let name, let photo):
                PersonAvatar(name: name, photo: photo, size: size * 0.82)
                    .scaleEffect(1.06)
                    .clipShape(MedalHexagon().scale(0.96))
                MedalPicture(name: "bezel", outline: "bezel")
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct MedalHexagon: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        return Path { path in
            path.addLines((0..<6).map { corner in
                let angle = Double(corner) * .pi / 3 - .pi / 2
                return CGPoint(x: rect.midX + cos(angle) * radius, y: rect.midY + sin(angle) * radius)
            })
            path.closeSubpath()
        }
    }
}

struct CompetitionMedalBack: View {
    let family: CompetitionMedalFamily
    let lines: [String]
    var size: CGFloat = 176

    var body: some View {
        ZStack(alignment: .top) {
            MedalPicture(name: "back-\(family.rawValue)", outline: family.rawValue)
            VStack(spacing: size * 0.018) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .font(index == 0
                            ? .score(size: size * 0.13) : .system(size: size * 0.058, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x57360A))
                        .shadow(color: Color(hex: 0xFFEFC4).opacity(0.75), radius: 0, y: size * 0.005)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: size * (family == .reign ? 0.52 : 0.6))
            .padding(.top, size * (family == .reign ? 0.27 : 0.32))
        }
        .frame(width: size, height: size)
    }
}

struct CompetitionTurningMedal: View {
    private static let thickness: CGFloat = 9

    let art: CompetitionMedalArt
    let title: String
    let subtitle: String
    let engravedLines: [String]
    let isEarned: Bool
    var size: CGFloat = 236

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = 0.0
    @State private var dragStart: Double?
    @State private var turns = 0
    @State private var hasArrived = false

    var body: some View {
        ZStack {
            if reduceMotion {
                front.opacity(isShowingBack ? 0 : 1)
                back.opacity(isShowingBack ? 1 : 0)
            } else {
                MedalTurn(
                    angle: hasArrived || !isEarned ? angle : -200,
                    thickness: isEarned ? Self.thickness : 0,
                    front: front,
                    edge: edge,
                    back: back
                )
                .scaleEffect(hasArrived || !isEarned ? 1 : 0.4)
                .opacity(hasArrived || !isEarned ? 1 : 0)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isEarned else { return }
            turn(to: angle + 180)
        }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard isEarned, !reduceMotion else { return }
                    let base = dragStart ?? angle
                    dragStart = base
                    angle = base + Double(value.translation.width) * 0.8
                }
                .onEnded { value in
                    guard isEarned, !reduceMotion else { return }
                    let base = dragStart ?? angle
                    dragStart = nil
                    turn(to: ((base + Double(value.predictedEndTranslation.width) * 0.8) / 180).rounded() * 180)
                }
        )
        .sensoryFeedback(.impact(weight: .light), trigger: turns)
        .task {
            guard !hasArrived else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 1.1, bounce: 0.22)) { hasArrived = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(isEarned ? .isButton : .isImage)
        .accessibilityLabel(
            isShowingBack
                ? "\(title), back: \(engravedLines.joined(separator: ", "))."
                : "\(title), \(subtitle)."
        )
        .accessibilityHint(isEarned ? "Turns the medal over" : "")
        .accessibilityAction { if isEarned { turn(to: angle + 180) } }
        .accessibilityIdentifier("competition.plate.3d")
    }

    private var isShowingBack: Bool { MedalTurn<AnyView, AnyView, AnyView>.showsBack(angle) }

    private func turn(to target: Double) {
        withAnimation(reduceMotion ? Motion.fade : .spring(duration: 0.7, bounce: 0.2)) { angle = target }
        turns += 1
    }

    private var front: some View {
        CompetitionMedal(art: art, isEarned: isEarned, size: size)
    }

    private var edge: some View {
        MedalPicture(name: "back-\(art.family.rawValue)", outline: art.family.rawValue)
            .brightness(-0.22)
            .frame(width: size, height: size)
    }

    private var back: some View {
        CompetitionMedalBack(family: art.family, lines: engravedLines, size: size)
    }
}

private struct MedalTurn<Front: View, Edge: View, Back: View>: View, Animatable {
    var angle: Double
    let thickness: CGFloat
    let front: Front
    let edge: Edge
    let back: Back

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    static func showsBack(_ angle: Double) -> Bool { cos(angle * .pi / 180) < 0 }

    var body: some View {
        let showsBack = Self.showsBack(angle)
        ZStack {
            ForEach(0..<(thickness > 0 ? 8 : 0), id: \.self) { layer in
                let depth = CGFloat(layer) / 7 - 0.5
                edge.modifier(turned(anchor: (showsBack ? depth : -depth) * thickness))
            }
            Group {
                if showsBack {
                    back
                        .overlay { glare }
                        .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                } else {
                    front.overlay { glare }
                }
            }
            .modifier(turned(anchor: (showsBack ? 0.5 : -0.5) * thickness))
        }
    }

    private var glare: some View {
        GeometryReader { proxy in
            LinearGradient(
                colors: [.clear, .white.opacity(0.42), .clear], startPoint: .leading, endPoint: .trailing
            )
            .frame(width: proxy.size.width * 0.34)
            .rotationEffect(.degrees(12))
            .scaleEffect(y: 1.4)
            .position(
                x: proxy.size.width * CGFloat(0.5 + 1.5 * sin(angle * .pi / 180)), y: proxy.size.height / 2
            )
        }
        .opacity(min(abs(sin(angle * .pi / 180)) * 3, 1))
        .mask { edge }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }

    private func turned(anchor: CGFloat) -> MedalRotation {
        MedalRotation(angle: angle, anchor: anchor)
    }
}

private struct MedalRotation: ViewModifier {
    let angle: Double
    let anchor: CGFloat

    func body(content: Content) -> some View {
        content.rotation3DEffect(
            .degrees(angle), axis: (x: 0, y: 1, z: 0), anchorZ: anchor, perspective: 0.45
        )
    }
}
