import CompetitionCore
import SwiftUI

enum CompetitionFormMetric: String, CaseIterable, Identifiable, Sendable {
    case all, move, exercise, stand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .move: "Move"
        case .exercise: "Exercise"
        case .stand: "Stand"
        }
    }

    var maximum: Double {
        self == .all ? ActivityScore.maximumDailyPoints : 200
    }

    var barColor: Color {
        switch self {
        case .all: Theme.youFill
        case .move: Theme.ringMove
        case .exercise: Theme.ringExercise
        case .stand: Theme.ringStand
        }
    }
}

struct CompetitionFormDay: Equatable, Identifiable, Sendable {
    let day: CompetitionDay
    let points: Double

    var id: CompetitionDay { day }
}

struct CompetitionFormSummary: Equatable, Sendable {
    let metric: CompetitionFormMetric
    let recentAverage: Double
    let baselineAverage: Double
    let deltaPercent: Int
    let recentDays: [CompetitionFormDay]
    let baselineDayCount: Int

    func statusText(average: String) -> String {
        let usual = "your \(baselineDayCount)-day average of \(average)"
        if abs(deltaPercent) <= 3 { return "Close to \(usual)" }
        return "\(abs(deltaPercent))% \(deltaPercent > 0 ? "above" : "below") \(usual)"
    }
}

func competitionDailyBaselineAverage(
    _ competitions: [LocalCompetitionPresentation],
    metric: CompetitionFormMetric = .all
) -> Double? {
    let series = competitionScoredDaySeries(competitions, metric: metric)
    guard series.count >= 3 else { return nil }
    let window = series.suffix(28)
    return window.reduce(0.0) { $0 + $1.points } / Double(window.count)
}

func competitionFormSummary(
    _ competitions: [LocalCompetitionPresentation],
    metric: CompetitionFormMetric
) -> CompetitionFormSummary? {
    let series = competitionScoredDaySeries(competitions, metric: metric)
    guard series.count >= 3 else { return nil }
    let baselineSlice = Array(series.suffix(28))
    let recentSlice = Array(series.suffix(7))
    let baseline = baselineSlice.reduce(0.0) { $0 + $1.points } / Double(baselineSlice.count)
    let recent = recentSlice.reduce(0.0) { $0 + $1.points } / Double(recentSlice.count)
    let delta: Int = baseline > 0
        ? Int(((recent - baseline) / baseline * 100).rounded(.toNearestOrAwayFromZero))
        : 0
    return CompetitionFormSummary(
        metric: metric,
        recentAverage: recent,
        baselineAverage: baseline,
        deltaPercent: delta,
        recentDays: recentSlice,
        baselineDayCount: baselineSlice.count
    )
}

private func competitionScoredDaySeries(
    _ competitions: [LocalCompetitionPresentation],
    metric: CompetitionFormMetric
) -> [CompetitionFormDay] {
    var byDay: [CompetitionDay: Double] = [:]
    for competition in competitions where !competition.isPractice {
        if metric == .all, !competition.metrics.isDefaultRings { continue }
        for day in competition.days {
            guard day.ownerLatestAvailability != .notYetOccurred else { continue }
            let value: Double?
            switch metric {
            case .all:
                value = day.ownerAcceptedPoints
            case .move:
                value = day.ownerRingPoints.flatMap { $0.count == 3 ? $0[0] : nil }
            case .exercise:
                value = day.ownerRingPoints.flatMap { $0.count == 3 ? $0[1] : nil }
            case .stand:
                value = day.ownerRingPoints.flatMap { $0.count == 3 ? $0[2] : nil }
            }
            guard let value, value > 0 else { continue }
            byDay[day.day] = max(byDay[day.day] ?? 0, value)
        }
    }
    return byDay.keys
        .sorted { ($0.year, $0.month, $0.day) < ($1.year, $1.month, $1.day) }
        .map { CompetitionFormDay(day: $0, points: byDay[$0] ?? 0) }
}

struct CompetitionFormCard: View {
    let competitions: [LocalCompetitionPresentation]

    @State private var metric: CompetitionFormMetric = .all
    @State private var isGrown = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var averageSize: CGFloat = 56

    private static let chartHeight: CGFloat = 112
    private static let usualWidth: CGFloat = 68

    var body: some View {
        let available = CompetitionFormMetric.allCases.filter {
            competitionFormSummary(competitions, metric: $0) != nil
        }
        if let summary = competitionFormSummary(competitions, metric: metric)
            ?? available.first.flatMap({ competitionFormSummary(competitions, metric: $0) }) {
            VStack(alignment: .leading, spacing: 18) {
                SectionLabel(
                    "Your form",
                    detail: "Last \(summary.recentDays.count) days"
                )
                if available.count > 1, !dynamicTypeSize.isAccessibilitySize {
                    CompetitionSegments(
                        selection: $metric,
                        options: available.map { (value: $0, title: $0.title) }
                    )
                    .accessibilityIdentifier("competition.form.metric")
                }
                VStack(alignment: .leading, spacing: 0) {
                    let average = Text(competitionPointsText(summary.recentAverage, locale: locale))
                        .font(.score(size: min(averageSize, 84)).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                    let unit = Text("  a day")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                    Text("\(average)\(unit)")
                        .scoreRoll(summary.recentAverage, id: summary.metric)
                    Text(summary.statusText(
                        average: competitionPointsText(summary.baselineAverage, locale: locale)
                    ))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("competition.form.status")
                }
                if !dynamicTypeSize.isAccessibilitySize {
                    bars(summary)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
            .moving(Motion.settle, value: metric)
            .onAppear { isGrown = true }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("competition.form")
        }
    }

    private func bars(_ summary: CompetitionFormSummary) -> some View {
        let ceiling = max(
            summary.baselineAverage, summary.recentDays.map(\.points).max() ?? 1, 1
        ) * 1.04
        let usual = Self.chartHeight * CGFloat(summary.baselineAverage / ceiling)
        return VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(summary.recentDays.enumerated()), id: \.element.id) { index, item in
                    let height: CGFloat = isGrown ? max(6, Self.chartHeight * CGFloat(item.points / ceiling)) : 6
                    SlantedBar()
                        .fill(summary.metric.barColor)
                        .frame(width: 20, height: height)
                        .offset(x: SlantedBar.lean(height))
                        .frame(maxWidth: .infinity)
                        .moving(Motion.grow(index, of: summary.recentDays.count), value: isGrown)
                }
            }
            .frame(height: Self.chartHeight, alignment: .bottom)
            .background(alignment: .bottom) {
                Line()
                    .stroke(Theme.ink.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .frame(height: 1.5)
                    .padding(.trailing, -16)
                    .padding(.bottom, usual)
            }
            .overlay(alignment: .bottomTrailing) {
                Text("Average")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize()
                    .frame(width: Self.usualWidth, height: 16, alignment: .trailing)
                    .offset(x: Self.usualWidth)
                    .padding(.bottom, usual - 8)
            }
            .padding(.trailing, Self.usualWidth)
            HStack(spacing: 0) {
                ForEach(summary.recentDays) { item in
                    Text(competitionWeekdayLetter(item.day, locale: locale))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.trailing, Self.usualWidth)
        }
        .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.addLines([CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)]) }
        }
    }
}

struct CompetitionRivalryTrend: Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let value: String
    let detail: String
    let isYours: Bool
    var ringColor: Color? = nil
}

func competitionRivalryTrends(
    _ weeks: [LocalCompetitionPresentation],
    locale: Locale = .current
) -> [CompetitionRivalryTrend] {
    guard weeks.count >= 3 else { return [] }
    var tiles: [CompetitionRivalryTrend] = []

    let allDays = weeks.flatMap(\.days).compactMap(\.ownerAcceptedPoints)
    let recentDays = weeks.suffix(4).flatMap(\.days).compactMap(\.ownerAcceptedPoints)
    if !allDays.isEmpty, !recentDays.isEmpty {
        let allAvg = allDays.reduce(0, +) / Double(allDays.count)
        let recentAvg = recentDays.reduce(0, +) / Double(recentDays.count)
        let diff = recentAvg - allAvg
        let arrow = diff > 5 ? "↑" : diff < -5 ? "↓" : "→"
        tiles.append(.init(
            id: "avg",
            label: "Recent average",
            value: competitionPointsText(recentAvg, locale: locale),
            detail: "\(arrow) vs \(competitionPointsText(allAvg, locale: locale)) all-time",
            isYours: diff >= 0
        ))
    }

    let day7Margins = weeks.compactMap { week -> Double? in
        guard let day7 = week.days.first(where: { $0.ordinal == 7 }),
              let you = day7.ownerAcceptedPoints,
              let them = day7.opponentRevealedPoints
        else { return nil }
        return you - them
    }
    if !day7Margins.isEmpty {
        let avg = day7Margins.reduce(0, +) / Double(day7Margins.count)
        let sign = avg > 0 ? "+" : avg < 0 ? "\u{2212}" : ""
        tiles.append(.init(
            id: "day7",
            label: "Day 7 margin",
            value: "\(sign)\(competitionPointsText(abs(avg), locale: locale))",
            detail: "Avg final-day swing",
            isYours: avg >= 0
        ))
    }

    if let records = competitionRingRecords(weeks) {
        let specs: [(name: String, color: Color)] = [
            ("Move", Theme.ringMove),
            ("Exercise", Theme.ringExercise),
            ("Stand", Theme.ringStand),
        ]
        if let best = records.enumerated().max(by: {
            ($0.element.daysYou - $0.element.daysThem) < ($1.element.daysYou - $1.element.daysThem)
        }), best.element.daysYou + best.element.daysThem > 0 {
            let spec = specs[best.offset]
            tiles.append(.init(
                id: "ring",
                label: "Strongest ring",
                value: spec.name,
                detail: "\(best.element.daysYou)–\(best.element.daysThem) days",
                isYours: best.element.daysYou >= best.element.daysThem,
                ringColor: spec.color
            ))
        }
    }

    let recentWeeks = Array(weeks.suffix(4))
    let recentWins = recentWeeks.filter { $0.terminalResult?.outcome == .win }.count
    let allWins = weeks.filter { $0.terminalResult?.outcome == .win }.count
    let recentPct = Int((Double(recentWins) / Double(recentWeeks.count) * 100).rounded())
    let allPct = Int((Double(allWins) / Double(weeks.count) * 100).rounded())
    tiles.append(.init(
        id: "winrate",
        label: "Last \(recentWeeks.count) weeks",
        value: "\(recentPct)%",
        detail: "All-time \(allPct)% win rate",
        isYours: recentPct >= allPct
    ))

    return tiles
}

struct CompetitionRivalryTrendTiles: View {
    let weeks: [LocalCompetitionPresentation]

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let tiles = competitionRivalryTrends(weeks, locale: locale)
        if !tiles.isEmpty {
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: 12),
                count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
            )
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(tiles) { tile in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tile.label)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                        HStack(spacing: 8) {
                            if let color = tile.ringColor {
                                SlantedBar().fill(color).frame(width: 12, height: 15)
                            }
                            Text(tile.value)
                                .font(.score(.title))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Text(tile.detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(Theme.cardInset)
                    .themePanel()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(tile.label): \(tile.value). \(tile.detail).")
                    .accessibilityIdentifier("competition.records.trend.\(tile.id)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("competition.records.trends")
        }
    }
}
