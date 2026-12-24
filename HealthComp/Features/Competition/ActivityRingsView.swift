import CompetitionCore
import SwiftUI

struct CompetitionRingRow: Equatable, Sendable {
    var metric: CompetitionMetric = .move
    let title: String
    let detail: String
    let spokenDetail: String
    let points: Double?
    var goalFraction: Double? = nil
    var valueText: String? = nil
    var unitText: String? = nil
    var sleepReading: CompetitionSleepReading? = nil
}

struct CompetitionRingPanel: Equatable, Sendable {
    let rows: [CompetitionRingRow]
    let isPaused: Bool
    let note: String?
    let accessibilityLabel: String
}

func competitionRingPanel(
    _ day: LocalCompetitionDayPresentation,
    locale: Locale = .current
) -> CompetitionRingPanel? {
    let metrics = day.metrics.isEmpty ? .threeRings : day.metrics
    let includesSleep = metrics.includesSleep || day.dailyMaximum > ActivityScore.maximumDailyPoints
    guard let snapshot = day.ownerAcceptedSnapshot ?? day.ownerLatestSnapshot else {
        guard !metrics.includesActivityRings, includesSleep else { return nil }
        let sleepRow = competitionSleepRow(day, locale: locale)
        let spoken = "Your sleep. \(sleepRow.title), \(sleepRow.spokenDetail)"
            + (sleepRow.points.map { ", \(competitionPointsAccessibilityText($0, locale: locale))" } ?? "")
            + "."
        return CompetitionRingPanel(
            rows: [sleepRow],
            isPaused: false,
            note: nil,
            accessibilityLabel: spoken
        )
    }
    let isAccepted = day.ownerAcceptedSnapshot != nil
    let total = isAccepted
        ? day.ownerAcceptedPoints.map { max(0, $0 - (day.ownerSleepPoints ?? 0)) }
        : ActivityScoreCalculator.score(snapshot, policy: day.scoringPolicy, metrics: metrics).availableScore?.points
    let rawShares = competitionRingShares(snapshot, perRingCap: day.scoringPolicy.perRingCap)
    let activeIndices = metrics.activeActivityIndices
    let activeShares = activeIndices.map { rawShares[$0] }
    let sum = activeShares.reduce(0, +)
    let activePoints = total.map { total in
        competitionRoundedParts(activeShares.map { sum > 0 ? total * $0 / sum : 0 }, total: total)
    }
    var pointsByIndex: [Int: Double] = [:]
    if let activePoints {
        for (offset, ringIndex) in activeIndices.enumerated() {
            pointsByIndex[ringIndex] = activePoints[offset]
        }
    }

    var rows = activityRingRows(snapshot, metrics: metrics, points: pointsByIndex, locale: locale)
    if includesSleep {
        rows.append(competitionSleepRow(day, locale: locale))
    }
    let isPaused = metrics.includesActivityRings && snapshot.pauseState == .paused

    let note: String? = if metrics.includesActivityRings, isAccepted, day.ownerLatestSnapshot != snapshot {
        "Points use an earlier reading. Your rings have changed since."
    } else if metrics.includesActivityRings, !isAccepted, total != nil {
        "These points haven’t synced yet."
    } else {
        nil
    }

    let spokenRows = rows.map { row in
        "\(row.title), \(row.spokenDetail)"
            + (row.points.map { ", \(competitionPointsAccessibilityText($0, locale: locale))" } ?? "")
    }
    let spoken = (["Your rings"] + spokenRows
        + (isPaused ? ["Activity tracking paused"] : [])
        + [note].compactMap { $0.map { String($0.dropLast()) } })
        .joined(separator: ". ") + "."

    return CompetitionRingPanel(
        rows: rows,
        isPaused: isPaused,
        note: note,
        accessibilityLabel: spoken
    )
}

private func activityRingRows(
    _ snapshot: ActivitySnapshot,
    metrics: CompetitionMetrics,
    points: [Int: Double] = [:],
    locale: Locale
) -> [CompetitionRingRow] {
    func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).locale(locale))
    }
    func row(
        _ metric: CompetitionMetric,
        _ index: Int,
        _ title: String,
        _ reading: ActivityRingReading,
        _ unit: String,
        _ spokenUnit: String
    ) -> CompetitionRingRow {
        guard let value = reading.value else {
            return CompetitionRingRow(
                metric: metric, title: title, detail: "No data", spokenDetail: "no data", points: points[index]
            )
        }
        guard let goal = reading.goal, goal > 0 else {
            return CompetitionRingRow(
                metric: metric, title: title, detail: "\(number(value)) \(unit)",
                spokenDetail: "\(number(value)) \(spokenUnit)", points: points[index],
                valueText: number(value), unitText: unit
            )
        }
        return CompetitionRingRow(
            metric: metric,
            title: title,
            detail: "\(number(value))/\(number(goal)) \(unit)",
            spokenDetail: "\(number(value)) of \(number(goal)) \(spokenUnit)",
            points: points[index],
            goalFraction: value / goal,
            valueText: "\(number(value))/\(number(goal))",
            unitText: unit
        )
    }

    let minutes = snapshot.moveMode == .moveMinutes
    let standTitle = switch snapshot.standMode {
    case .standHours: "Stand"
    case .rollHours: "Roll"
    case .unknown: "Stand or Roll"
    }
    var rows: [CompetitionRingRow] = []
    if metrics.contains(.move) {
        rows.append(row(
            .move, 0, minutes ? "Move Time" : "Move", snapshot.move,
            minutes ? "min" : "kcal", minutes ? "minutes" : "kilocalories"
        ))
    }
    if metrics.contains(.exercise) {
        rows.append(row(.exercise, 1, "Exercise", snapshot.exercise, "min", "minutes"))
    }
    if metrics.contains(.stand) {
        rows.append(row(.stand, 2, standTitle, snapshot.standOrRoll, "hr", "hours"))
    }
    return rows
}

struct CompetitionDayRingStacks: Equatable {
    let owner: [CompetitionRing]
    let opponent: [CompetitionRing]
}

func competitionDayRings(
    _ day: LocalCompetitionDayPresentation,
    metrics: CompetitionMetrics? = nil
) -> CompetitionDayRingStacks {
    let base = metrics ?? day.metrics
    var effective = base.isEmpty ? .threeRings : base
    if !effective.includesSleep && day.dailyMaximum > ActivityScore.maximumDailyPoints {
        effective.insert(.sleep)
    }
    let ordered = effective.orderedMetrics
    guard day.ownerLatestAvailability != .notYetOccurred else {
        let empty = ordered.map { CompetitionRing(color: $0.color, progress: 0) }
        return CompetitionDayRingStacks(owner: empty, opponent: empty)
    }

    let snapshot = day.ownerAcceptedSnapshot ?? day.ownerLatestSnapshot
    let activeActivityCount = Double(max(effective.activeActivityIndices.count, 1))

    func ownerProgress(_ metric: CompetitionMetric) -> Double {
        switch metric {
        case .sleep:
            let points = day.ownerSleepPoints ?? day.ownerSleepReading?.points ?? 0
            return max(0, points / 100)
        case .move, .exercise, .stand:
            let index = metric == .move ? 0 : metric == .exercise ? 1 : 2
            if let snapshot {
                let reading = index == 0 ? snapshot.move : index == 1 ? snapshot.exercise : snapshot.standOrRoll
                if let value = reading.value, let goal = reading.goal,
                   value.isFinite, goal.isFinite, goal > 0 {
                    return max(0, value / goal)
                }
                return 0
            }
            if let ringPoints = day.ownerRingPoints, ringPoints.count == 3 {
                return max(0, ringPoints[index] / 100)
            }
            if let accepted = day.ownerAcceptedPoints {
                let activity = max(0, accepted - (day.ownerSleepPoints ?? 0))
                return max(0, (activity / activeActivityCount) / 100)
            }
            return 0
        }
    }

    func opponentProgress(_ metric: CompetitionMetric) -> Double {
        switch metric {
        case .sleep:
            let points = day.opponentSleepPoints ?? 0
            return max(0, points / 100)
        case .move, .exercise, .stand:
            let index = metric == .move ? 0 : metric == .exercise ? 1 : 2
            if let ringPoints = day.opponentRingPoints, ringPoints.count == 3 {
                return max(0, ringPoints[index] / 100)
            }
            if let revealed = day.opponentRevealedPoints {
                let activity = max(0, revealed - (day.opponentSleepPoints ?? 0))
                return max(0, (activity / activeActivityCount) / 100)
            }
            return 0
        }
    }

    return CompetitionDayRingStacks(
        owner: ordered.map { CompetitionRing(color: $0.color, progress: ownerProgress($0)) },
        opponent: ordered.map { CompetitionRing(color: $0.color, progress: opponentProgress($0)) }
    )
}

struct CompetitionDayCard: View {
    let competition: LocalCompetitionPresentation
    let day: LocalCompetitionDayPresentation
    var openNight: (() -> Void)? = nil
    var openActivity: (() -> Void)? = nil

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isGrown = false

    var body: some View {
        let panel = competitionRingPanel(day, locale: locale)
        VStack(alignment: .leading, spacing: 20) {
            header
            if panel?.isPaused == true {
                CompetitionNotice(
                    symbol: "pause.circle.fill",
                    title: "Rings paused in Apple Fitness",
                    detail: "Resume ring tracking in Apple Fitness."
                )
                .accessibilityIdentifier("competition.paused.banner")
            }
            sides
            if panel != nil || day.opponentRingPoints != nil {
                rows(panel)
            }
            if let note = panel?.note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if panel == nil {
                availability
            } else if day.metrics.includesActivityRings || day.metrics.isEmpty, let openActivity {
                CompetitionCardLink("Your activity", action: openActivity)
                    .accessibilityIdentifier("competition.day.activity")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
        .onAppear { isGrown = true }
    }

    private var isToday: Bool { day.ordinal == competition.currentDayOrdinal }
    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    private var metrics: CompetitionMetrics {
        competition.metrics.isEmpty ? .threeRings : competition.metrics
    }

    private var showsRings: Bool {
        metrics.activeActivityIndices.count == 3
            && (day.opponentRevealedPoints == nil || day.opponentRingPoints != nil)
    }

    private var header: some View {
        let headline = competitionDayCardHeadline(
            day,
            currentDayOrdinal: competition.currentDayOrdinal,
            opponentName: competition.opponentDisplayName,
            locale: locale
        )
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Text(headline.title)
                .font(.title3.bold())
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !isStacked { Spacer(minLength: 0) }
            Text(headline.detail)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(isStacked ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day \(day.ordinal), \(headline.title), \(headline.detail)")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("competition.selectedDay.header")
    }

    private var sides: some View {
        let stacks = competitionDayRings(day, metrics: metrics)
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return layout {
            side(
                .you,
                rings: stacks.owner,
                points: day.ownerAcceptedPoints,
                spoken: "You, \(competitionOwnerAccessibilityText(day, locale: locale))"
            )
            .accessibilityIdentifier("competition.dayPair.you")
            side(
                .them,
                rings: stacks.opponent,
                points: day.opponentRevealedPoints,
                spoken: "\(competition.opponentDisplayName), \(opponentSpoken)"
            )
            .accessibilityIdentifier("competition.dayPair.opponent")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.dayPair")
    }

    private func side(
        _ holder: CompetitionBeltHolder,
        rings: [CompetitionRing],
        points: Double?,
        spoken: String
    ) -> some View {
        let isYou = holder == .you
        return VStack(alignment: isStacked ? .leading : .center, spacing: 14) {
            if showsRings {
                ActivityRingsWell(rings: rings)
                    .frame(maxWidth: 132)
            }
            HStack(spacing: 9) {
                PersonAvatar(
                    name: isYou ? competition.ownerDisplayName : competition.opponentDisplayName,
                    photo: isYou ? nil : competition.opponentProfileID,
                    size: isYou ? 34 : 28,
                    isYou: isYou,
                    isBot: !isYou && competition.isPractice
                )
                Text(competitionPointsText(points, locale: locale))
                    .font(.score(.title))
                    .foregroundStyle(Theme.ink)
                    .fixedSize()
                    .scoreRoll(points, id: holder)
            }
            .frame(minHeight: 34)
        }
        .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var opponentSpoken: String {
        day.opponentRevealedPoints.map {
            competitionPointsAccessibilityText($0, locale: locale)
        } ?? (day.opponentReportedNoData ? "no data" : "not synced")
    }

    private func rows(_ panel: CompetitionRingPanel?) -> some View {
        let ordered = metrics.orderedMetrics
        return VStack(spacing: 18) {
            VStack(spacing: 18) {
                ForEach(Array(ordered.filter(\.isActivityRing).enumerated()), id: \.element) { index, metric in
                    row(metric, index: index, panel: panel)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenRings(panel))
            .accessibilityIdentifier(panel == nil ? "competition.opponentRings" : "competition.ownerRings")
            if metrics.includesSleep {
                let sleep = row(.sleep, index: ordered.count - 1, panel: panel)
                if let openNight {
                    Button(action: openNight) { sleep.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            "Sleep, \(isToday ? "last night" : "the night before \(weekdayName(day.day, locale: locale))")"
                        )
                        .accessibilityIdentifier("competition.sleep.row")
                } else {
                    sleep
                }
            }
        }
    }

    private func spokenRings(_ panel: CompetitionRingPanel?) -> String {
        let name = competition.opponentDisplayName
        let theirs = metrics.orderedMetrics.filter(\.isActivityRing).compactMap { metric in
            opponentPoints(metric).map {
                "\(metric.title) \(competitionPointsAccessibilityText($0, locale: locale))"
            }
        }
        guard !theirs.isEmpty else { return panel?.accessibilityLabel ?? "\(name)’s rings" }
        let them = "\(name)’s rings: \(theirs.joined(separator: ", "))"
        return [panel?.accessibilityLabel, them].compactMap { $0 }.joined(separator: ". ")
    }

    private func row(
        _ metric: CompetitionMetric, index: Int, panel: CompetitionRingPanel?
    ) -> some View {
        let mine = panel?.rows.first { $0.metric == metric }
        return CompetitionComparisonRow(
            title: mine?.title ?? metric.title,
            you: mine?.points,
            them: opponentPoints(metric),
            maximum: metric.maximumDailyPoints,
            marker: metric.ringColor,
            opens: metric == .sleep && openNight != nil,
            isGrown: isGrown,
            order: index,
            opponentName: competition.opponentDisplayName
        )
    }

    private func opponentPoints(_ metric: CompetitionMetric) -> Double? {
        switch metric {
        case .sleep: day.opponentSleepPoints
        case .move, .exercise, .stand:
            day.opponentRingPoints.flatMap { points in
                points.count == 3 ? points[metric == .move ? 0 : metric == .exercise ? 1 : 2] : nil
            }
        }
    }

    @ViewBuilder
    private var availability: some View {
        if day.ownerLatestAvailability == .notSyncedYet {
            CompetitionNotice(
                symbol: "arrow.triangle.2.circlepath",
                title: competitionOwnerAvailabilityText(.notSyncedYet, ordinal: day.ordinal),
                detail: isToday ? "Your rings update as you move. Pull down to check now." : nil
            )
            .accessibilityIdentifier("competition.notSynced")
        } else if day.ownerLatestAvailability != .observed {
            CompetitionNotice(
                symbol: day.ownerLatestAvailability == .missing
                    ? "questionmark.circle.fill" : "exclamationmark.triangle.fill",
                title: competitionOwnerAvailabilityText(day.ownerLatestAvailability, ordinal: day.ordinal)
            )
        }
    }
}

struct CompetitionNotice: View {
    let symbol: String
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Theme.ground, in: RoundedRectangle(cornerRadius: Theme.insetRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct CompetitionCardLink: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
            Button(action: action) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    DisclosureChevron()
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(CompetitionPressButtonStyle())
        }
        .padding(.bottom, -14)
    }
}

func competitionDayCardHeadline(
    _ day: LocalCompetitionDayPresentation,
    currentDayOrdinal: Int?,
    opponentName: String,
    locale: Locale = .current
) -> (title: String, detail: String) {
    let isToday = day.ordinal == currentDayOrdinal
    let title = isToday ? "Today" : weekdayName(day.day, locale: locale)
    guard let you = day.ownerAcceptedPoints, let them = day.opponentRevealedPoints else {
        return (title, isToday ? "In progress" : "Day \(day.ordinal)")
    }
    let margin = competitionDisplayedMargin(userPoints: you, opponentPoints: them)
    guard margin != 0 else { return (title, isToday ? "All square" : "Tied") }
    let points = competitionPointsText(abs(margin), locale: locale)
    if isToday {
        return (title, margin > 0 ? "You lead by \(points)" : "\(opponentName) leads by \(points)")
    }
    return (title, margin > 0 ? "You won by \(points)" : "\(opponentName) won by \(points)")
}

struct CompetitionActivityDetail: View {
    let panel: CompetitionRingPanel
    var hourlyPace: [Double] = []

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var rows: [CompetitionRingRow] { panel.rows.filter(\.metric.isActivityRing) }
    private var sleep: CompetitionRingRow? { panel.rows.first { $0.metric == .sleep } }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if rows.count == 3 {
                ActivityRings(
                    move: progress(.move), exercise: progress(.exercise), stand: progress(.stand)
                )
                .frame(width: 196, height: 196)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityHidden(true)
            }
            let layout = dynamicTypeSize.isAccessibilitySize || rows.count < 3
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            if !rows.isEmpty {
                layout {
                    ForEach(rows, id: \.metric) { row in
                        reading(row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let sleep { reading(sleep) }
            if !hourlyPace.isEmpty, !panel.isPaused, !dynamicTypeSize.isAccessibilitySize,
               rows.contains(where: { $0.metric == .move }) {
                CompetitionHourlyMove(values: hourlyPace)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .dark)
        .background(.black, in: RoundedRectangle(cornerRadius: Theme.stageRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func reading(_ row: CompetitionRingRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.title)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
            let value = Text(row.valueText ?? row.detail)
                .font(.score(.title2))
            let unit = Text(row.unitText.map { " \($0)" } ?? "")
                .font(.footnote.weight(.semibold))
            Text("\(value)\(unit)")
                .foregroundStyle(row.metric.ringColor)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.6)
            if let points = row.points {
                Text("\(competitionPointsText(points, locale: locale)) points")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(row.title), \(row.spokenDetail)"
                + (row.points.map { ", \(competitionPointsAccessibilityText($0, locale: locale))" } ?? "")
        )
    }

    private func progress(_ metric: CompetitionMetric) -> Double {
        rows.first { $0.metric == metric }?.goalFraction ?? 0
    }
}

struct CompetitionHourlyMove: View {
    let values: [Double]

    @Environment(\.locale) private var locale
    @State private var isGrown = false

    var body: some View {
        let peak = values.enumerated().max { $0.element < $1.element }?.offset ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Move by hour")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text("Peak \(hour(peak))")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(values.indices, id: \.self) { index in
                    Capsule()
                        .fill(values[index] > 0.02 ? Theme.ringMove : Theme.ringMove.opacity(0.28))
                        .frame(maxWidth: .infinity)
                        .frame(height: isGrown ? max(4, 56 * CGFloat(min(max(values[index], 0), 1))) : 4)
                        .moving(Motion.grow(index, of: values.count), value: isGrown)
                }
            }
            .frame(height: 56, alignment: .bottom)
            HStack {
                ForEach([0, 6, 12, 18], id: \.self) { mark in
                    Text(hour(mark))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(Theme.tertiary)
            Text("Hourly Move stays on this iPhone.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        }
        .onAppear { isGrown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Move by hour, peak around \(hour(peak)). Hourly Move stays on this iPhone.")
        .accessibilityIdentifier("competition.hourlyPace")
    }

    private func hour(_ hour: Int) -> String {
        guard let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) else {
            return "\(hour)"
        }
        return date.formatted(.dateTime.hour().locale(locale))
    }

#if DEBUG
    static func testLabCurve(for day: CompetitionDay) -> [Double] {
        let base: [Double] = [
            0.05, 0.02, 0.02, 0.02, 0.02, 0.03,
            0.10, 0.28, 0.34, 0.16, 0.14, 0.22,
            0.52, 0.32, 0.14, 0.16, 0.24, 0.62,
            0.98, 0.84, 0.36, 0.18, 0.08, 0.03,
        ]
        let shift = abs(day.day) % 3
        return base.indices.map { base[($0 + shift) % base.count] }
    }
#endif
}

extension CompetitionMetric {
    var ringColor: Color {
        switch self {
        case .move: Theme.ringMove
        case .exercise: Theme.ringExercise
        case .stand: Theme.ringStand
        case .sleep: Theme.sleep
        }
    }
}

struct CompetitionWhatItTakes: Equatable, Sendable {
    let dayOrdinal: Int
    let points: Double?
    let headline: String
    let suggestion: String
    let accessibilityLabel: String
}

func competitionWhatItTakes(
    _ competition: LocalCompetitionPresentation,
    locale: Locale = .current
) -> CompetitionWhatItTakes? {
    switch competition.lifecycle {
    case .active, .endsToday: break
    default: return nil
    }
    guard let ordinal = competition.currentDayOrdinal,
          let day = competition.days.first(where: { $0.ordinal == ordinal }),
          let snapshot = day.ownerAcceptedSnapshot,
          let today = day.ownerAcceptedPoints,
          day.ownerLatestSnapshot == nil || day.ownerLatestSnapshot == snapshot
    else { return nil }
    let margin = competitionDisplayedMargin(
        userPoints: competition.userPoints, opponentPoints: competition.opponentPoints
    )
    guard margin <= 0 else { return nil }
    let metrics = competition.metrics
    let hasMove = metrics.contains(.move)
    let hasExercise = metrics.contains(.exercise)
    guard hasMove || hasExercise else { return nil }
    let need = 1 - margin
    let left = max(0, metrics.activityDailyMaximum - (today - (day.ownerSleepPoints ?? 0)))
    let cap = day.scoringPolicy.perRingCap
    let shares = competitionRingShares(snapshot, perRingCap: cap)

    struct Ring {
        let title: String
        let unit: String
        let spokenUnit: String
        let goal: Double
        let step: Double
        let room: Double
    }
    func ring(_ index: Int, _ reading: ActivityRingReading, _ title: String, minutes: Bool) -> Ring {
        let goal = reading.goal ?? 0
        let usable = reading.value != nil && goal > 0
        let room = !usable ? 0 : cap.map { min(left, max(0, $0 - shares[index] * 100)) } ?? left
        return Ring(
            title: title,
            unit: minutes ? "min" : "kcal",
            spokenUnit: minutes ? "minutes" : "kilocalories",
            goal: goal,
            step: minutes ? 1 : 10,
            room: room
        )
    }
    let moveMinutes = snapshot.moveMode == .moveMinutes
    let move = hasMove ? ring(0, snapshot.move, moveMinutes ? "Move Time" : "Move", minutes: moveMinutes) : nil
    let exercise = hasExercise ? ring(1, snapshot.exercise, "Exercise", minutes: true) : nil
    let activeRings = [move, exercise].compactMap { $0 }
    let reach = min(left, activeRings.reduce(0) { $0 + $1.room }).rounded(.down)

    func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).locale(locale))
    }
    let name = competition.opponentDisplayName
    let activeRingNames = activeRings.map(\.title).joined(separator: " and ")

    guard need <= reach else {
        let level = margin == 0
        let gap = competitionPointsText(-margin, locale: locale)
        let spokenGap = competitionPointsAccessibilityText(-margin, locale: locale)
        func sentence(_ gap: String) -> String {
            let lead = level ? "All square, and" : "\(name) is \(gap) ahead and"
            if reach >= 1 {
                return "\(lead) you have \(competitionPointsAccessibilityText(reach, locale: locale)) left in \(activeRingNames) today."
            }
            return left.rounded(.down) == 0
                ? "\(lead) you’ve reached today’s cap."
                : "\(lead) \(activeRingNames) \(activeRings.count == 1 ? "is" : "are") at the 200% cap."
        }
        let text = sentence(gap)
        return CompetitionWhatItTakes(
            dayOrdinal: ordinal,
            points: nil,
            headline: "Out of reach today",
            suggestion: text,
            accessibilityLabel: "Out of reach today. \(sentence(spokenGap))"
        )
    }

    func amount(_ ring: Ring, _ points: Double) -> Double {
        max(ring.step, ((points / 100 * ring.goal) / ring.step - 1e-9).rounded(.up) * ring.step)
    }
    func part(_ ring: Ring, _ points: Double) -> (text: String, spoken: String) {
        let value = amount(ring, points)
        let spokenUnit = value == 1 ? String(ring.spokenUnit.dropLast()) : ring.spokenUnit
        return (
            "\(number(value)) \(ring.unit) of \(ring.title)",
            "\(number(value)) \(spokenUnit) of \(ring.title)"
        )
    }
    let rings = activeRings.sorted { $0.room > $1.room }.filter { $0.room > 0 }
    let singles = rings.filter { $0.room >= need }
    let parts = singles.isEmpty && rings.count >= 2
        ? [part(rings[0], rings[0].room), part(rings[1], need - rings[0].room)]
        : singles.map { part($0, need) }
    let joiner = singles.isEmpty ? " and " : " or "
    let suggestion = "About \(parts.map(\.text).joined(separator: joiner))."
    let spokenSuggestion = "About \(parts.map(\.spoken).joined(separator: joiner))."
    return CompetitionWhatItTakes(
        dayOrdinal: ordinal,
        points: need,
        headline: "\(competitionPointsText(need, locale: locale)) to take the lead",
        suggestion: suggestion,
        accessibilityLabel: "\(competitionPointsAccessibilityText(need, locale: locale)) to take the lead. \(spokenSuggestion)"
    )
}

struct CompetitionWhatItTakesPanel: View {
    let takes: CompetitionWhatItTakes

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .leading) {
                Text(takes.headline)
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .scoreRoll(takes.points, id: headlineID)
            }
            .animation(Motion.fade, value: headlineID)
            Text(takes.suggestion)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .themePanel()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(takes.accessibilityLabel)
        .accessibilityIdentifier("competition.takes")
    }

    private var headlineID: String {
        "\(takes.dayOrdinal)-\(takes.points == nil)"
    }
}

struct CompetitionTodayRings: Equatable, Sendable {
    let panel: CompetitionRingPanel
    let points: Double?
    let maximum: Double
    let updated: String?
}

func competitionTodayRings(
    _ competitions: [LocalCompetitionPresentation],
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> CompetitionTodayRings? {
    for competition in competitions {
        switch competition.lifecycle {
        case .active, .endsToday: break
        default: continue
        }
        guard let ordinal = competition.currentDayOrdinal,
              let day = competition.days.first(where: { $0.ordinal == ordinal }),
              let panel = competitionRingPanel(day, locale: locale)
        else { continue }
        let points = panel.rows.compactMap(\.points)
        return CompetitionTodayRings(
            panel: panel,
            points: points.count == panel.rows.count ? points.reduce(0, +) : nil,
            maximum: day.dailyMaximum,
            updated: competition.lastSuccessfulFullWindowRefreshAt.map {
                "Updated \(competitionUpdatedText($0, now: competition.evaluatedAt, locale: locale, timeZone: timeZone))"
            }
        )
    }
    return nil
}

struct CompetitionTodayRingsSheet: View {
    let competitions: [LocalCompetitionPresentation]
    let activity: MainTabFeature.TodayActivity?
    let loadActivity: () async -> Void

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let today = competitionTodayRings(competitions, locale: locale, timeZone: timeZone)
        CompetitionDrawer(title: "Your rings today", subtitle: today?.updated, fitsContent: true) {
            if let today {
                scored(today)
            } else {
                personalActivity
                    .task { await loadActivity() }
            }
        }
    }

    @ViewBuilder
    private var personalActivity: some View {
        switch activity {
        case .reading(let snapshot):
            let rows = activityRingRows(snapshot, metrics: .threeRings, locale: locale)
            CompetitionActivityDetail(panel: CompetitionRingPanel(
                rows: rows,
                isPaused: snapshot.isPaused == true,
                note: nil,
                accessibilityLabel: ""
            ))
            if snapshot.isPaused == true { paused }
        case .empty:
            Text("No activity rings are available from Apple Health today.")
                .foregroundStyle(Theme.secondary)
        case .unavailable:
            Text("Couldn’t read today’s rings from Apple Health. Try again in a moment.")
                .foregroundStyle(Theme.secondary)
        case nil:
            ProgressView("Reading today’s rings…")
        }
    }

    private var paused: some View {
        Text("Activity tracking paused")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
    }

    private func scored(_ today: CompetitionTodayRings) -> some View {
        let maximum = Int(today.maximum)
        return VStack(alignment: .leading, spacing: 14) {
            CompetitionActivityDetail(panel: today.panel)
            if let points = today.points {
                let shown = Text(competitionPointsText(points, locale: locale))
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.ink)
                Text("\(shown) of \(maximum) points today")
            } else {
                Text("No points yet today")
            }
            if today.panel.isPaused { paused }
            if let note = today.panel.note {
                Text(note)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            today.panel.accessibilityLabel + " " + (today.points.map {
                "\(competitionPointsAccessibilityText($0, locale: locale)) of \(maximum) today."
            } ?? "No points yet today.")
        )
        .accessibilityIdentifier("home.todayRings")
    }
}
