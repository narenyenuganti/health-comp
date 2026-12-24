import CompetitionCore
import SwiftUI

struct GroupMatchStage: View {
    let match: GroupMatchPresentation
    var isOnHome = false

    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 48
    @ScaledMetric(relativeTo: .largeTitle) private var teamScoreSize: CGFloat = 60
    @ScaledMetric(relativeTo: .title) private var rowScoreSize: CGFloat = 32
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @State private var isGrown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupMatchStatusRow(match: match, showsFormat: isOnHome)
            if match.format == .doubles {
                teams
                    .padding(.top, 14)
                statement
                    .padding(.top, 10)
                GroupMatchWeekBars(match: match)
                    .padding(.top, 20)
            } else {
                headline
                    .padding(.top, 12)
                standings
                    .padding(.top, 20)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stage(light: light)
        .onAppear { isGrown = true }
    }

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    private var light: UnitPoint {
        guard match.format == .doubles else {
            return UnitPoint(x: 0.24, y: match.seats.count == 3 ? 0.5 : 0.42)
        }
        guard !isStacked else { return UnitPoint(x: 0.5, y: 0.3) }
        return switch match.lead {
        case .ahead: UnitPoint(x: 0.25, y: 0.34)
        case .chasing: UnitPoint(x: 0.75, y: 0.34)
        case .tiedFirst, nil: UnitPoint(x: 0.5, y: 0.34)
        }
    }

    private var headline: some View {
        let text = match.stageHeadline
        return VStack(alignment: .leading, spacing: 0) {
            Text(text.title)
                .font(.score(size: headlineSize))
                .foregroundStyle(Theme.ink)
                .lineLimit(isStacked ? nil : 1)
                .minimumScaleFactor(0.6)
            if let detail = text.detail {
                Text(detail)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.stageLabel)
        .accessibilityIdentifier("competition.group.lead")
    }

    private var statement: some View {
        Text(match.stageHeadline.title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(isStacked ? .leading : .center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
            .accessibilityLabel(match.stageLabel)
            .accessibilityIdentifier("competition.group.lead")
    }

    private var standings: some View {
        let rows = match.standingRows
        let top = Double(max(rows.map(\.centipoints).max() ?? 0, 1))
        return VStack(spacing: isOnHome ? 12 : 14) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if case let .seat(id) = row.subject, let seat = match.seats.first(where: { $0.id == id }) {
                    standingRow(row, seat: seat, share: Double(row.centipoints) / top, index: index)
                }
            }
        }
        .moving(Motion.settle, value: rows.map(\.id))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.group.standings")
    }

    private func standingRow(
        _ row: GroupMatchStandingRow, seat: GroupMatchSeat, share: Double, index: Int
    ) -> some View {
        let isYou = seat.id == match.viewerSeatID
        let picture: CGFloat = isOnHome ? 40 : 50
        let points = Double(row.centipoints) / 100
        let place = Text("\(row.place)")
            .font(.score(.title2))
            .foregroundStyle(isYou ? Theme.youFill : Theme.secondary)
            .frame(minWidth: 15, alignment: .leading)
        let avatar = PersonAvatar(
            name: seat.name,
            photo: seat.profileID,
            size: isYou ? PersonAvatar.size(aroundPicture: picture) : picture,
            isYou: isYou,
            isBot: seat.isBot
        )
        .versusSeat(seat.id.uuidString)
        .frame(width: PersonAvatar.size(aroundPicture: picture))
        .opacity(match.hasLeft(seat) ? 0.45 : 1)
        let name = GroupMatchSeatName(match: match, seat: seat)
        let total = Text(competitionPointsText(points, locale: locale))
            .font(.score(size: isOnHome ? rowScoreSize * 0.82 : rowScoreSize).monospacedDigit())
            .foregroundStyle(isYou ? Theme.youFill : Theme.ink)
            .fixedSize()
            .scoreRoll(points, id: seat.id)
        let bar = GeometryReader { proxy in
            ZStack(alignment: .leading) {
                SlantedBar().fill(Theme.ink.opacity(0.13))
                SlantedBar()
                    .fill(isYou ? Theme.youFill : Theme.ink)
                    .frame(width: isGrown ? max(proxy.size.width * CGFloat(share), points > 0 ? 4 : 0) : 0)
                    .opacity(points > 0 ? 1 : 0)
                    .moving(Motion.grow(index, of: match.seats.count), value: isGrown)
                    .moving(Motion.settle, value: share)
            }
        }
        .frame(height: 7)
        return Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        place
                        avatar
                        name
                    }
                    total
                    bar
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 13) {
                    place
                    avatar
                    VStack(alignment: .leading, spacing: 7) {
                        name
                        bar
                    }
                    total
                }
            }
        }
        .contentShape(Rectangle())
        .modifier(CompetitionProfileTap(route: isOnHome ? nil : match.profileRoute(seat)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(standingLabel(row, seat: seat, isYou: isYou))
        .modifier(CompetitionProfileAction(route: match.profileRoute(seat), name: seat.name))
        .accessibilityIdentifier("competition.group.standing.\(row.place)")
    }

    private func standingLabel(
        _ row: GroupMatchStandingRow, seat: GroupMatchSeat, isYou: Bool
    ) -> String {
        [
            GroupMatchPresentation.placeText(row.place),
            isYou ? "You" : seat.name,
            seat.isBot ? "bot" : nil,
            match.hasLeft(seat) ? "left the match" : nil,
            competitionPointsAccessibilityText(Double(row.centipoints) / 100, locale: locale),
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private var teams: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        return layout {
            team(match.viewerSubject, isYours: true, identifier: "competition.group.team.you")
            if !isStacked {
                SlantedBar()
                    .fill(Theme.ink.opacity(0.22))
                    .frame(width: 2.5, height: 78)
                    .accessibilityHidden(true)
            }
            team(match.rivalSubject, isYours: false, identifier: "competition.group.team.them")
        }
    }

    private func team(
        _ subject: MatchStandingSubject, isYours: Bool, identifier: String
    ) -> some View {
        let total = Double(match.standingRows.first { $0.subject == subject }?.centipoints ?? 0) / 100
        let name = match.name(of: subject)
        return VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
            GroupMatchPair(match: match, subject: subject, size: 70, opensProfiles: !isOnHome)
                .compositingGroup()
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(isStacked ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            Text(competitionPointsText(total, locale: locale))
                .font(.score(size: teamScoreSize).monospacedDigit())
                .foregroundStyle(isYours ? Theme.youFill : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .scoreRoll(total, id: subject)
                .padding(.top, -3)
        }
        .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(competitionPointsAccessibilityText(total, locale: locale))")
        .accessibilityIdentifier(identifier)
    }
}

struct GroupMatchSeatName: View {
    let match: GroupMatchPresentation
    let seat: GroupMatchSeat

    var body: some View {
        let note = [seat.isBot ? "Bot" : nil, match.hasLeft(seat) ? "Left" : nil].compactMap { $0 }
        let name = Text(seat.id == match.viewerSeatID ? "You" : seat.name)
            .font(.headline)
            .foregroundStyle(Theme.ink)
        let tail = Text(note.isEmpty ? "" : "  \(note.joined(separator: " · "))")
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
        Text("\(name)\(tail)")
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct GroupMatchPair: View {
    let match: GroupMatchPresentation
    let subject: MatchStandingSubject
    let size: CGFloat
    var opensProfiles = true

    var body: some View {
        HStack(spacing: -size * 0.24) {
            ForEach(match.members(of: subject)) { seat in
                let isYou = seat.id == match.viewerSeatID
                PersonAvatar(
                    name: seat.name,
                    photo: seat.profileID,
                    size: isYou ? PersonAvatar.size(aroundPicture: size) : size,
                    isYou: isYou,
                    isBot: seat.isBot
                )
                .versusSeat(seat.id.uuidString)
                .opacity(match.hasLeft(seat) ? 0.45 : 1)
                .cutsOut(3, isBot: seat.isBot)
                .modifier(CompetitionProfileTap(route: opensProfiles ? match.profileRoute(seat) : nil))
            }
        }
        .frame(height: PersonAvatar.size(aroundPicture: size))
        .accessibilityHidden(true)
    }
}

struct GroupMatchWeekBars: View {
    let match: GroupMatchPresentation

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 7) {
            ForEach(1...7, id: \.self) { ordinal in
                VStack(spacing: 8) {
                    bar(ordinal).frame(height: 8)
                    if dynamicTypeSize < .xxLarge, match.calendarDays.indices.contains(ordinal - 1) {
                        Text(competitionWeekdayLetter(match.calendarDays[ordinal - 1], locale: locale))
                            .font(.caption.weight(ordinal == match.liveDay ? .bold : .medium))
                            .foregroundStyle(ordinal == match.liveDay ? Theme.ink : Theme.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 2)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func bar(_ ordinal: Int) -> some View {
        let winners = match.finalDayWinners(ordinal: ordinal)
        if winners.count > 1 {
            SlantedBar().fill(Theme.tertiary)
        } else if let winner = winners.first {
            SlantedBar().fill(winner == match.viewerSubject ? Theme.youFill : Theme.ink)
        } else if ordinal <= match.lastPlayedDay, let share {
            CompetitionSplitBar(share: share(ordinal), leading: Theme.youFill, trailing: Theme.ink)
        } else {
            SlantedBar().fill(Theme.ink.opacity(0.15))
        }
    }

    private var share: ((Int) -> Double)? {
        guard match.lastPlayedDay > 0 else { return nil }
        return { ordinal in
            let totals = match.dayStandings(ordinal: ordinal)
            let all = Double(totals.map(\.centipoints).reduce(0, +))
            let yours = Double(totals.first { $0.subject == match.viewerSubject }?.centipoints ?? 0)
            return all > 0 ? yours / all : 0.5
        }
    }
}

struct GroupMatchLineupStage: View {
    let match: GroupMatchPresentation
    let title: String
    var detail: String? = nil
    var identifier = ""

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                if match.format == .doubles, let team = match.viewer.team {
                    ForEach(match.members(of: .team(team))) { seat($0) }
                    SlantedBar()
                        .fill(Theme.ink.opacity(0.22))
                        .frame(width: 2.5, height: 64)
                        .padding(.horizontal, 2)
                    ForEach(match.members(of: match.rivalSubject)) { seat($0) }
                } else {
                    ForEach(match.seats.sorted {
                        ($0.id == match.viewerSeatID ? 0 : $0.number) < ($1.id == match.viewerSeatID ? 0 : $1.number)
                    }) { seat($0) }
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text(title.joiningLastWords)
                    .font(.score(size: titleSize))
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(.isHeader)
                if let detail {
                    DotText(detail)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
            .padding(.top, 18)
            .afterVersusSeats()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .stage(light: UnitPoint(x: 0.5, y: 0.2))
    }

    private func seat(_ seat: GroupMatchSeat) -> some View {
        let isYou = seat.id == match.viewerSeatID
        let isIn = seat.invite == nil || seat.invite == .accepted
        return VStack(spacing: 8) {
            PersonAvatar(
                name: seat.name,
                photo: seat.profileID,
                size: isYou ? PersonAvatar.size(aroundPicture: 60) : 60,
                isYou: isYou,
                isBot: seat.isBot
            )
            .versusSeat(seat.id.uuidString)
            .frame(height: PersonAvatar.size(aroundPicture: 60))
            .opacity(isIn ? 1 : 0.4)
            if !dynamicTypeSize.isAccessibilitySize {
                Text(isYou ? "You" : seat.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isIn ? Theme.ink : Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .afterVersusSeats()
            }
        }
        .frame(maxWidth: .infinity)
    }
}

extension GroupMatchPresentation {
    var rivalSubject: MatchStandingSubject {
        if let team = viewer.team { return .team(team == 1 ? 2 : 1) }
        return standingRows.map(\.subject).first { $0 != viewerSubject } ?? viewerSubject
    }

    var stageHeadline: (title: String, detail: String?) {
        let isDoubles = format == .doubles
        if let day = configuration.leaveCutoffs[viewerSeatID] {
            let points = Self.pointsText(projection.seatTotals[viewerSeatID] ?? 0)
            return ("You left on Day \(day)", "Your \(points) \(isDoubles ? "stays with your team" : "stays in")")
        }
        func names(_ subjects: [MatchStandingSubject]) -> String {
            subjects.map(name(of:)).formatted(.list(type: .and))
        }
        switch lead {
        case let .chasing(place, gap, behind):
            return isDoubles
                ? ("Your team is \(Self.pointsText(gap)) behind", nil)
                : ("You are \(Self.placeText(place))", "\(Self.pointsText(gap)) behind \(names(behind))")
        case let .ahead(margin):
            return isDoubles
                ? ("Your team leads by \(Self.pointsText(margin))", nil)
                : ("You are 1st", "You lead by \(Self.pointsText(margin))")
        case let .tiedFirst(others):
            return isDoubles ? ("All square", nil) : ("You are 1st", "Tied with \(names(others))")
        case nil:
            return ("Final score pending", nil)
        }
    }

    var stageLabel: String {
        guard let day = configuration.leaveCutoffs[viewerSeatID] else { return leadText ?? stageHeadline.title }
        let points = Self.pointsText(projection.seatTotals[viewerSeatID] ?? 0)
        return "You left on Day \(day). Your \(points) \(format == .doubles ? "stays with your team" : "stays in")."
    }
}
