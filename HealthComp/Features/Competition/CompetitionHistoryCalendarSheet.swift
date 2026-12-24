import CompetitionCore
import SwiftUI

struct CompetitionCalendarDayKey: Hashable, Comparable, Identifiable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    var id: String { "\(year)-\(month)-\(day)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    init(_ day: CompetitionDay) {
        self.year = day.year
        self.month = day.month
        self.day = day.day
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }
}

struct CompetitionCalendarDayEntry: Equatable, Identifiable {
    let key: CompetitionCalendarDayKey
    let day: CompetitionDay
    let dayOrdinal: Int
    let competitionID: CompetitionID
    let ownerName: String
    let opponentName: String
    let opponentPhoto: UUID?
    let outcome: CompetitionOutcome?
    let userPoints: Double?
    let opponentPoints: Double?

    var id: CompetitionCalendarDayKey { key }
}

struct CompetitionCalendarMonth: Equatable, Identifiable {
    let year: Int
    let month: Int
    let leadingBlanks: Int
    let days: [CompetitionCalendarDayKey]

    var id: String { "\(year)-\(month)" }
}

func competitionCalendarEntries(
    _ competitions: [LocalCompetitionPresentation]
) -> [CompetitionCalendarDayKey: CompetitionCalendarDayEntry] {
    var map: [CompetitionCalendarDayKey: CompetitionCalendarDayEntry] = [:]
    let ordered = competitions.filter { !$0.isPractice }.sorted { lhs, rhs in
        let l = lhs.acceptedConfiguration?.schedule.startDay
        let r = rhs.acceptedConfiguration?.schedule.startDay
        return (l?.year ?? 0, l?.month ?? 0, l?.day ?? 0) < (r?.year ?? 0, r?.month ?? 0, r?.day ?? 0)
    }
    for competition in ordered {
        for day in competition.days where day.ownerLatestAvailability != .notYetOccurred {
            let outcome: CompetitionOutcome?
            switch competitionDayOutcome(day, currentDayOrdinal: competition.currentDayOrdinal) {
            case .won: outcome = .win
            case .lost: outcome = .loss
            case .tied: outcome = .tie
            case .today, .upcoming, .noData:
                if let u = day.ownerAcceptedPoints, let t = day.opponentRevealedPoints, u > 0 || t > 0 {
                    outcome = u > t ? .win : u < t ? .loss : .tie
                } else {
                    outcome = nil
                }
            }
            let key = CompetitionCalendarDayKey(day.day)
            map[key] = CompetitionCalendarDayEntry(
                key: key,
                day: day.day,
                dayOrdinal: day.ordinal,
                competitionID: competition.id,
                ownerName: competition.ownerDisplayName,
                opponentName: competition.opponentDisplayName,
                opponentPhoto: competition.opponentProfileID,
                outcome: outcome,
                userPoints: day.ownerAcceptedPoints,
                opponentPoints: day.opponentRevealedPoints
            )
        }
    }
    return map
}

func competitionCalendarMonths(
    from entries: [CompetitionCalendarDayKey: CompetitionCalendarDayEntry]
) -> [CompetitionCalendarMonth] {
    var gmt = Calendar(identifier: .gregorian)
    gmt.timeZone = .gmt
    let keys = Set(entries.keys.map { "\($0.year)-\($0.month)" })
    let pairs: [(Int, Int)] = keys.compactMap { raw in
        let parts = raw.split(separator: "-")
        guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return (y, m)
    }.sorted { lhs, rhs in
        lhs.0 != rhs.0 ? lhs.0 > rhs.0 : lhs.1 > rhs.1
    }
    return pairs.compactMap { year, month in
        guard let first = gmt.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = gmt.range(of: .day, in: .month, for: first)
        else { return nil }
        let weekday = gmt.component(.weekday, from: first)
        let mondayOffset = (weekday + 5) % 7
        let days = range.map { CompetitionCalendarDayKey(year: year, month: month, day: $0) }
        return CompetitionCalendarMonth(
            year: year,
            month: month,
            leadingBlanks: mondayOffset,
            days: days
        )
    }
}

struct CompetitionHistoryCalendarSheet: View {
    let competitions: [LocalCompetitionPresentation]
    let now: Date
    let openMatch: (CompetitionID, Int?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    private let weekdayHeaders = ["M", "T", "W", "T", "F", "S", "S"]
    private let pictureSize: CGFloat = 34

    var body: some View {
        let entries = competitionCalendarEntries(competitions)
        let months = competitionCalendarMonths(from: entries)

        CompetitionDrawer(
            title: "Match calendar",
            subtitle: months.isEmpty ? nil : "Each day shows who won it.",
            detents: [.large]
        ) {
            if months.isEmpty {
                Text("Played match days appear on your calendar.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            } else {
                VStack(alignment: .leading, spacing: 32) {
                    ForEach(months) { month in
                        monthSection(month, entries: entries, endsAtLastMatch: month == months.first)
                    }
                }
                .padding(.top, 8)
            }
        }
        .accessibilityIdentifier("competition.calendar.sheet")
    }

    private func monthSection(
        _ month: CompetitionCalendarMonth,
        entries: [CompetitionCalendarDayKey: CompetitionCalendarDayEntry],
        endsAtLastMatch: Bool
    ) -> some View {
        let blanks = [CompetitionCalendarDayKey?](repeating: nil, count: month.leadingBlanks)
        let cells = blanks + month.days.map(Optional.some)
        let lastPlayed = cells.lastIndex { $0.map { entries[$0] != nil } ?? false }
        let end = endsAtLastMatch ? (lastPlayed ?? cells.count - 1) + 1 : cells.count
        let weeks = stride(from: 0, to: end, by: 7).map { start in
            (start..<start + 7).map { cells.indices.contains($0) ? cells[$0] : nil }
        }

        return VStack(alignment: .leading, spacing: 10) {
            Text(monthTitle(month))
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 0) {
                ForEach(weekdayHeaders.indices, id: \.self) { index in
                    Text(weekdayHeaders[index])
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .accessibilityHidden(true)

            LazyVStack(spacing: 8) {
                ForEach(weeks, id: \.self) { week in
                    let isPlayed = week.contains { $0.map { entries[$0] != nil } ?? false }
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(week.indices, id: \.self) { index in
                            if let day = week[index] {
                                dayCell(day, entry: entries[day], showsPicture: isPlayed)
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            }
                        }
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        }
    }

    private func dayCell(
        _ day: CompetitionCalendarDayKey,
        entry: CompetitionCalendarDayEntry?,
        showsPicture: Bool
    ) -> some View {
        Button {
            guard let entry else { return }
            dismiss()
            openMatch(entry.competitionID, entry.dayOrdinal)
        } label: {
            VStack(spacing: 5) {
                Text(String(day.day))
                    .font(.caption.weight(entry != nil ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(entry != nil ? Theme.ink : Theme.tertiary)
                if showsPicture {
                    picture(entry)
                        .frame(width: pictureSize, height: pictureSize)
                }
            }
            .frame(maxWidth: .infinity, minHeight: showsPicture ? 58 : 24, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .disabled(entry == nil)
        .accessibilityLabel(dayAccessibilityLabel(day, entry: entry))
        .accessibilityIdentifier("competition.calendar.day.\(day.year)-\(day.month)-\(day.day)")
    }

    @ViewBuilder
    private func picture(_ entry: CompetitionCalendarDayEntry?) -> some View {
        switch entry?.outcome {
        case .win:
            PersonAvatar(name: entry?.ownerName ?? "", size: pictureSize, isYou: true)
        case .loss:
            PersonAvatar(
                name: entry?.opponentName ?? "", photo: entry?.opponentPhoto, size: pictureSize - 4
            )
        case .tie:
            SlantedBar().fill(Theme.tertiary).frame(width: 18, height: 7)
        case nil:
            if entry != nil {
                SlantedBar().fill(Theme.track).frame(width: 18, height: 7)
            }
        }
    }

    private func monthTitle(_ month: CompetitionCalendarMonth) -> String {
        var gmt = Calendar(identifier: .gregorian)
        gmt.timeZone = .gmt
        guard let date = gmt.date(from: DateComponents(year: month.year, month: month.month, day: 1)) else {
            return "\(month.year)-\(month.month)"
        }
        return date.formatted(Date.FormatStyle(locale: locale, calendar: gmt, timeZone: .gmt).month(.wide).year())
    }

    private func dayAccessibilityLabel(_ day: CompetitionCalendarDayKey, entry: CompetitionCalendarDayEntry?) -> String {
        guard let entry else { return "\(day.month)/\(day.day), no match" }
        let base = competitionDayText(entry.day, now: now, locale: locale)
        let result: String = switch entry.outcome {
        case .win: "you won"
        case .loss: "\(entry.opponentName) won"
        case .tie: "tied"
        case nil: "in play"
        }
        return "\(base), versus \(entry.opponentName), \(result)"
    }
}
