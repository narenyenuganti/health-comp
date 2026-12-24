import CompetitionCore
import SwiftUI

extension GroupMatchPresentation {
    var liveDay: Int? {
        switch lifecycle {
        case let .active(dayOrdinal): dayOrdinal
        case .endsToday: 7
        default: nil
        }
    }

    var banter: String? {
        guard let liveDay else { return nil }
        var bots: [UUID: String] = [:]
        for seat in seats { if case let .bot(mode) = seat.occupant { bots[seat.id] = mode.rawValue } }
        guard let line = try? MatchBanter.line(
            matchID: id.rawValue, configuration: configuration, dayOrdinal: liveDay, days: days, botModes: bots
        ) else { return nil }
        return MatchBanter.render(
            line, names: Dictionary(uniqueKeysWithValues: seats.map { ($0.id, $0.name) }), viewerSeatID: viewerSeatID,
            formatPoints: { competitionPointsText(Double($0)) }
        )
    }

    var lastPlayedDay: Int {
        switch lifecycle {
        case let .active(dayOrdinal): dayOrdinal
        case .endsToday, .tallying, .completed, .archived: 7
        case .pending, .declined, .expired, .cancelled, .scheduled: 0
        }
    }

    var canLeave: Bool { liveDay != nil && !hasLeft(viewer) }

    func hasLeft(_ seat: GroupMatchSeat) -> Bool {
        configuration.leaveCutoffs[seat.id] != nil
    }

    func members(of subject: MatchStandingSubject) -> [GroupMatchSeat] {
        let members = switch subject {
        case let .seat(id): seats.filter { $0.id == id }
        case let .team(team): seats.filter { $0.team == team }
        }
        return members.sorted { ($0.id == viewerSeatID ? 0 : $0.number) < ($1.id == viewerSeatID ? 0 : $1.number) }
    }

    func dayCentipoints(_ seat: GroupMatchSeat, ordinal: Int) -> Int? {
        guard let value = days.first(where: { $0.seatID == seat.id && $0.ordinal == ordinal })?.value,
              case let .centipoints(points) = value
        else { return nil }
        return points
    }

    func dayStandings(ordinal: Int) -> [MatchStanding] {
        (try? MatchScoring.standings(
            configuration: configuration, days: days.filter { $0.ordinal == ordinal }, throughDay: ordinal
        ).standings) ?? []
    }

    func finalDayWinners(ordinal: Int) -> [MatchStandingSubject] {
        guard ordinal < liveDay ?? 8, case let .winners(subjects) = dayWinners(ordinal: ordinal) else { return [] }
        return subjects
    }

    var calendarDays: [CompetitionDay] {
        schedule.flatMap { try? $0.calendar.sevenDayWindow(startingOn: $0.startDay) } ?? []
    }
}

struct GroupWeekGrid: View {
    let match: GroupMatchPresentation
    let openDay: (Int) -> Void

    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 34
    @Environment(\.locale) private var locale

    var body: some View {
        let subjects = match.standingRows.map(\.subject)
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("This week")
            HStack(spacing: 2) {
                VStack(spacing: 6) {
                    Color.clear.frame(width: 1, height: 20)
                    ForEach(subjects, id: \.self) { subject in
                        picture(subject)
                            .frame(height: rowHeight)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 6)
                .accessibilityHidden(true)
                ForEach(1...7, id: \.self) { ordinal in
                    dayColumn(ordinal, subjects: subjects)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.group.week")
    }

    private func picture(_ subject: MatchStandingSubject) -> some View {
        HStack(spacing: -9) {
            ForEach(match.members(of: subject)) { seat in
                PersonAvatar(
                    name: seat.name, photo: seat.profileID, size: match.format == .doubles ? 26 : 30,
                    isYou: seat.id == match.viewerSeatID, isBot: seat.isBot
                )
                .cutsOut(1.5, isBot: seat.isBot)
            }
        }
        .compositingGroup()
    }

    private func dayColumn(_ ordinal: Int, subjects: [MatchStandingSubject]) -> some View {
        let played = ordinal <= match.lastPlayedDay
        let winners = match.finalDayWinners(ordinal: ordinal)
        let totals = Dictionary(
            match.dayStandings(ordinal: ordinal).map { ($0.subject, $0.centipoints) }, uniquingKeysWith: { $1 }
        )
        return Button { openDay(ordinal) } label: {
            VStack(spacing: 6) {
                Text(letter(ordinal))
                    .font(.caption.weight(ordinal == match.liveDay ? .bold : .medium))
                    .foregroundStyle(ordinal == match.liveDay ? Theme.ink : Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 20)
                ForEach(subjects, id: \.self) { subject in
                    cell(
                        played && hasScore(subject, ordinal) ? totals[subject] : nil,
                        won: winners.contains(subject),
                        isYou: subject == match.viewerSubject
                    )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!played)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dayLabel(ordinal, subjects: subjects, totals: totals, winners: winners))
        .accessibilityAddTraits(played ? .isButton : [])
        .accessibilityIdentifier("competition.group.week.\(ordinal)")
    }

    private func cell(_ centipoints: Int?, won: Bool, isYou: Bool) -> some View {
        let text = centipoints.map { competitionPointsText(Double($0) / 100, locale: locale) } ?? "–"
        let color: Color = if won { isYou ? Theme.onYouFill : Theme.onInk } else {
            centipoints == nil ? Theme.faint : Theme.secondary
        }
        let fill: Color = won ? (isYou ? Theme.youFill : Theme.ink) : .clear
        return Text(text)
            .font(.footnote.weight(won ? .bold : .medium).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: rowHeight)
            .background(fill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func hasScore(_ subject: MatchStandingSubject, _ ordinal: Int) -> Bool {
        match.members(of: subject).contains { match.dayCentipoints($0, ordinal: ordinal) != nil }
    }

    private func letter(_ ordinal: Int) -> String {
        guard match.calendarDays.indices.contains(ordinal - 1) else { return "\(ordinal)" }
        return competitionWeekdayLetter(match.calendarDays[ordinal - 1], locale: locale)
    }

    private func dayLabel(
        _ ordinal: Int,
        subjects: [MatchStandingSubject],
        totals: [MatchStandingSubject: Int],
        winners: [MatchStandingSubject]
    ) -> String {
        let weekday = match.calendarDays.indices.contains(ordinal - 1)
            ? ", \(weekdayName(match.calendarDays[ordinal - 1], locale: locale))" : ""
        guard ordinal <= match.lastPlayedDay else { return "Day \(ordinal)\(weekday). Not played yet." }
        let scores = subjects.map { subject in
            let points = hasScore(subject, ordinal) ? totals[subject].map { Double($0) / 100 } : nil
            return "\(match.name(of: subject)) \(competitionPointsAccessibilityText(points, locale: locale))"
                + (winners.contains(subject) ? ", won the day" : "")
        }
        return (["Day \(ordinal)\(weekday)"] + scores).joined(separator: ". ") + "."
    }
}
