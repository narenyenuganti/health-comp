import CompetitionCore
import SwiftUI

struct GroupMatchResultView: View {
    let match: GroupMatchPresentation
    let createNewMatch: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 60
    @State private var seats = PortraitSeats()
    @State private var isScrolled = false
    @State private var isTitlePast = false
    @State private var isShown = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                hero
                VStack(spacing: 12) {
                    if match.format == .doubles {
                        teams
                        if hasCarry { carried }
                    } else {
                        places
                    }
                }
                .verdictBeat(2, shown: isShown)
                .padding(.top, 16)
                if dynamicTypeSize.isAccessibilitySize { rematchButton }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity)
            .reportsScroll($isScrolled)
        }
        .blackPageEdge(isScrolled: isScrolled)
        .background(Theme.ground)
        .safeAreaInset(edge: .bottom) {
            if !dynamicTypeSize.isAccessibilitySize {
                rematchButton
                    .frame(maxWidth: 560)
                    .verdictBeat(3, shown: isShown)
                    .allowsHitTesting(isShown)
                    .pinnedFooter()
            }
        }
        .environment(\.colorScheme, .dark)
        .blackPageBar()
        .navigationTitle(match.format.title)
        .navigationBarTitleDisplayMode(.inline)
        .barTitle(title, isShown: isTitlePast, isOnBlack: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.group.result")
        .competitionGroupJudges(match, seats: seats) { isShown = true }
    }

    private var rematchButton: some View {
        SleepCheckedButton(
            countsSleep: match.metrics.includesSleep, anyway: "Rematch Anyway", action: createNewMatch
        ) {
            Text("Rematch Everyone")
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("competition.group.result.rematch")
    }

    private var rows: [GroupMatchStandingRow] { match.standingRows }

    private var viewerRow: GroupMatchStandingRow? {
        rows.first { $0.subject == match.viewerSubject }
    }

    private var isTied: Bool {
        rows.filter { $0.place == viewerRow?.place }.count > 1
    }

    private var isTiedFirst: Bool { isTied && viewerRow?.place == 1 }

    private var hero: some View {
        VStack(spacing: 0) {
            portraits
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    seats.frames[PortraitSeats.hero] = frame
                }
                .padding(.top, 14)
            Text(title)
                .font(.score(size: headlineSize))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("competition.group.result.title")
                .reportsPassingBar($isTitlePast)
                .padding(.top, 18)
            VStack(spacing: 4) {
                summary
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("competition.group.result.summary")
                Text(match.format.title)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            .verdictBeat(1, shown: isShown)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            WinnerLight()
                .offset(y: -250)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var portraits: some View {
        let first = rows.filter { $0.place == 1 }
        let rest = Array(rows.filter { $0.place > 1 }.prefix(2))
        if match.format == .doubles {
            if first.count > 1 {
                HStack(spacing: 18) {
                    ForEach(first) { GroupMatchPair(match: match, subject: $0.subject, size: 74).compositingGroup() }
                }
            } else if let winners = first.first {
                ZStack {
                    let losers = rest.first.map { match.members(of: $0.subject) } ?? []
                    ForEach(Array(losers.enumerated()), id: \.element.id) { side, seat in
                        PersonAvatar(
                            name: seat.name, photo: seat.profileID, size: 62,
                            isYou: seat.id == match.viewerSeatID, isBot: seat.isBot
                        )
                        .opacity(0.5)
                        .offset(x: side == 0 ? -132 : 132, y: 40)
                    }
                    GroupMatchPair(match: match, subject: winners.subject, size: 116)
                }
                .compositingGroup()
                .frame(height: 136)
            }
        } else {
            HStack(alignment: .bottom, spacing: -10) {
                if first.count == 1, let second = rest.first { portrait(second, size: 82).opacity(0.7) }
                ForEach(first) { portrait($0, size: first.count == 1 ? 142 : 104).zIndex(1) }
                if first.count == 1, rest.count > 1 { portrait(rest[1], size: 82).opacity(0.7) }
            }
            .compositingGroup()
        }
    }

    @ViewBuilder
    private func portrait(_ row: GroupMatchStandingRow, size: CGFloat) -> some View {
        if let seat = seat(row) {
            PersonAvatar(
                name: seat.name, photo: seat.profileID, size: size,
                isYou: seat.id == match.viewerSeatID, isBot: seat.isBot
            )
            .cutsOut(4, isBot: seat.isBot)
            .accessibilityHidden(true)
        }
    }

    private var title: String {
        let team = match.format == .doubles
        guard let viewerRow else { return "Final" }
        if isTied { return team ? "Tied" : "Tied for \(GroupMatchPresentation.placeText(viewerRow.place))" }
        if viewerRow.place == 1 { return team ? "Your team won" : "You won" }
        return team ? "Your team lost" : "You finished \(GroupMatchPresentation.placeText(viewerRow.place))"
    }

    private var summary: Text {
        guard let viewerRow else { return Text("") }
        let isDoubles = match.format == .doubles
        let lead: Text
        if isTiedFirst {
            let others = rows.filter { $0.place == 1 && $0.subject != match.viewerSubject }
            let names = others.map { match.name(of: $0.subject) }.formatted(.list(type: .and))
            lead = isDoubles
                ? Text("Both teams finished on \(points(viewerRow.centipoints)).")
                : Text("You and \(names) finished on \(points(viewerRow.centipoints)).")
        } else if viewerRow.place == 1, let second = rows.first(where: { $0.place > 1 }) {
            let margin = Text(GroupMatchPresentation.pointsText(viewerRow.centipoints - second.centipoints))
                .foregroundStyle(Theme.youFill)
            lead = isDoubles
                ? Text("By \(margin).")
                : Text("By \(margin) over \(match.name(of: second.subject)).")
        } else if let above = rows.last(where: { $0.place < viewerRow.place }) {
            let ahead = rows.filter { $0.place == above.place }.map { match.name(of: $0.subject) }
            let gap = Text(GroupMatchPresentation.pointsText(above.centipoints - viewerRow.centipoints))
            lead = isDoubles
                ? Text("By \(gap).")
                : Text("\(gap) behind \(ahead.formatted(.list(type: .and))).")
        } else {
            lead = Text("")
        }
        guard let daysWon = match.frozenDaysWon(by: match.viewerSubject), daysWon > 0 else { return lead }
        let days = daysWon == 1 ? "1 day" : daysWon == 7 ? "All 7 days" : "\(daysWon) days"
        return Text("\(lead) \(days) won.")
    }

    private var fractionDigits: Int {
        func digits(_ totals: [Int]) -> [Int] {
            totals.flatMap { a in
                totals.map { competitionFinalFractionDigits(userPoints: Double(a) / 100, opponentPoints: Double($0) / 100) }
            }
        }
        return (digits(rows.map(\.centipoints)) + digits(match.frozenSeatTotals.map { Array($0.values) } ?? [])).max() ?? 0
    }

    private func points(_ centipoints: Int) -> String {
        competitionPointsText(Double(centipoints) / 100, fractionDigits: fractionDigits, locale: locale)
    }

    private func spoken(_ centipoints: Int) -> String {
        competitionPointsAccessibilityText(Double(centipoints) / 100, fractionDigits: fractionDigits, locale: locale)
    }

    private func seat(_ row: GroupMatchStandingRow) -> GroupMatchSeat? {
        guard case let .seat(id) = row.subject else { return nil }
        return match.seats.first { $0.id == id }
    }

    private var places: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if let seat = seat(row) {
                    if index > 0 { CompetitionRowDivider(inset: 112) }
                    placeRow(row, seat: seat, index: index)
                }
            }
        }
        .padding(.vertical, 6)
        .themePanel()
    }

    private func placeRow(_ row: GroupMatchStandingRow, seat: GroupMatchSeat, index: Int) -> some View {
        let isYou = seat.id == match.viewerSeatID
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            HStack(spacing: 14) {
                Text("\(row.place)")
                    .font(.score(.title))
                    .foregroundStyle(isYou ? Theme.youFill : Theme.secondary)
                    .frame(minWidth: 18, alignment: .leading)
                PersonAvatar(
                    name: seat.name,
                    photo: seat.profileID,
                    size: isYou ? PersonAvatar.size(aroundPicture: 40) : 40,
                    isYou: isYou,
                    isBot: seat.isBot
                )
                .frame(width: PersonAvatar.size(aroundPicture: 40))
                GroupMatchSeatName(match: match, seat: seat)
            }
            if !isStacked { Spacer(minLength: 8) }
            Text(points(row.centipoints))
                .font(.score(.title))
                .foregroundStyle(isYou ? Theme.youFill : Theme.ink)
                .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .contentShape(Rectangle())
        .modifier(CompetitionProfileTap(route: match.profileRoute(seat)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(placeLabel(row, seat: seat))
        .modifier(CompetitionProfileAction(route: match.profileRoute(seat), name: seat.name))
        .accessibilityIdentifier("competition.group.result.row.\(index + 1)")
    }

    private func placeLabel(_ row: GroupMatchStandingRow, seat: GroupMatchSeat) -> String {
        let tied = rows.filter { $0.place == row.place }.count > 1
        return [
            GroupMatchPresentation.placeText(row.place),
            tied ? "tied" : nil,
            seat.id == match.viewerSeatID ? "You" : seat.name,
            seat.isBot ? "bot" : nil,
            spoken(row.centipoints),
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private var viewerTeam: Int { match.viewer.team ?? 1 }

    private func teamRow(_ team: Int) -> GroupMatchStandingRow? {
        rows.first { $0.subject == .team(team) }
    }

    private var teams: some View {
        let theirs = viewerTeam == 1 ? 2 : 1
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        return layout {
            teamTotal(viewerTeam)
            if !isStacked {
                SlantedBar()
                    .fill(Theme.ink.opacity(0.24))
                    .frame(width: 2.5, height: 58)
                    .accessibilityHidden(true)
            }
            teamTotal(theirs)
        }
        .padding(20)
        .themePanel()
    }

    private func teamTotal(_ team: Int) -> some View {
        let isYours = team == viewerTeam
        let row = teamRow(team)
        let isStacked = dynamicTypeSize.isAccessibilitySize
        return VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
            Text(match.name(of: .team(team)))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(points(row?.centipoints ?? 0))
                .font(.score(.largeTitle))
                .foregroundStyle(isYours ? Theme.youFill : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([
            row.map { GroupMatchPresentation.placeText($0.place) },
            isYours ? "Your team" : nil,
            match.members(of: .team(team)).map(spokenName).formatted(.list(type: .and)),
            spoken(row?.centipoints ?? 0),
        ].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("competition.group.result.team.\(isYours ? "yours" : "theirs")")
    }

    private var carried: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel("Who carried")
            carry(viewerTeam)
            carry(viewerTeam == 1 ? 2 : 1)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    private func carry(_ team: Int) -> some View {
        GroupMatchTeamSplit(
            match: match,
            subject: .team(team),
            points: { Double(total($0)) / 100 },
            percent: { match.frozenCarryPercent(seatID: $0.id) },
            digits: fractionDigits,
            identifier: "competition.group.result.carry.\(team == viewerTeam ? "yours" : "theirs")"
        )
    }

    private var hasCarry: Bool {
        guard let totals = match.frozenSeatTotals else { return false }
        return match.seats.allSatisfy { totals[$0.id] != nil }
    }

    private func total(_ seat: GroupMatchSeat) -> Int {
        match.frozenSeatTotals?[seat.id] ?? 0
    }

    private func spokenName(_ seat: GroupMatchSeat) -> String {
        seat.id == match.viewerSeatID ? "You" : seat.isBot ? "\(seat.name), bot" : seat.name
    }

}
