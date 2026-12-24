import CompetitionCore
import ComposableArchitecture
import SwiftUI

struct GroupMatchDayView: View {
    let match: GroupMatchPresentation
    let ordinal: Int
    let store: StoreOf<GroupMatchFeature>

    @State private var reactingTo: UUID?
    @State private var sent: [UUID: CompetitionReactionKind?] = [:]
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Day \(ordinal) · \(stateText)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("competition.group.day.status")
                ForEach(standings, id: \.subject, content: section)
                if canReact {
                    Text("Tap a player to react to their day. Everyone in the match sees reactions.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .pageEdge()
        .background(Theme.ground)
        .navigationTitle(dayName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var standings: [MatchStanding] { match.dayStandings(ordinal: ordinal) }
    private var winners: [MatchStandingSubject] { match.finalDayWinners(ordinal: ordinal) }

    private var dayName: String {
        match.calendarDays.indices.contains(ordinal - 1)
            ? weekdayName(match.calendarDays[ordinal - 1], locale: locale) : "Day \(ordinal)"
    }

    private var stateText: String {
        if ordinal == match.liveDay { return "Today" }
        return winners.isEmpty ? "Not final yet" : "Final"
    }

    private var canReact: Bool {
        switch match.lifecycle {
        case .active, .endsToday, .tallying: match.seats.contains { canReact(to: $0) }
        default: false
        }
    }

    private func canReact(to seat: GroupMatchSeat) -> Bool {
        !seat.isBot && seat.id != match.viewerSeatID && !match.hasLeft(match.viewer)
            && match.dayCentipoints(seat, ordinal: ordinal) != nil
    }

    @ViewBuilder
    private func section(_ standing: MatchStanding) -> some View {
        let isTeam = match.format == .doubles
        let won = !isTeam && winners.contains(standing.subject)
        if isTeam {
            teamHeader(standing)
        }
        ForEach(match.members(of: standing.subject)) { seat in
            playerPanel(seat, won: won)
        }
    }

    private func teamHeader(_ standing: MatchStanding) -> some View {
        let name = match.name(of: standing.subject)
        let points = Double(standing.centipoints) / 100
        let won = winners.contains(standing.subject)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                if won { wonLine }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(competitionPointsText(points, locale: locale))
                .font(.score(.title))
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 4)
        .padding(.top, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel("\(name)\(won ? ", won the day" : ""), \(competitionPointsAccessibilityText(points, locale: locale))")
    }

    private var wonLine: some View {
        Text("Won the day")
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
    }

    @ViewBuilder
    private func playerPanel(_ seat: GroupMatchSeat, won: Bool) -> some View {
        let panel = playerContent(seat, won: won)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.cardInset)
            .themePanel()
        VStack(alignment: .leading, spacing: 10) {
            if canReact(to: seat) {
                Button {
                    reactingTo = reactingTo == seat.id ? nil : seat.id
                } label: {
                    panel
                }
                .buttonStyle(CompetitionPressButtonStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(playerLabel(seat, won: won))
                .accessibilityHint("Shows reactions")
                .accessibilityAddTraits(.isButton)
                .modifier(CompetitionProfileAction(route: match.profileRoute(seat), name: seat.name))
                .accessibilityIdentifier("competition.group.day.player.\(seat.number)")
                if reactingTo == seat.id {
                    picker(seat)
                }
            } else {
                panel
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(playerLabel(seat, won: won))
                    .modifier(CompetitionProfileAction(route: match.profileRoute(seat), name: seat.name))
                    .accessibilityIdentifier("competition.group.day.player.\(seat.number)")
            }
        }
    }

    private func playerContent(_ seat: GroupMatchSeat, won: Bool) -> some View {
        let isYou = seat.id == match.viewerSeatID
        let points = match.dayCentipoints(seat, ordinal: ordinal).map { Double($0) / 100 }
        let rings = match.rings.first { $0.seatID == seat.id && $0.ordinal == ordinal }
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        let received = reactions(on: seat)
        return VStack(alignment: .leading, spacing: 16) {
            layout {
                PersonAvatar(
                    name: seat.name,
                    photo: seat.profileID,
                    size: 46,
                    isYou: isYou,
                    isBot: seat.isBot
                )
                .modifier(CompetitionProfileTap(route: match.profileRoute(seat)))
                VStack(alignment: .leading, spacing: 2) {
                    GroupMatchSeatName(match: match, seat: seat)
                    if won { wonLine }
                }
                if !isStacked { Spacer(minLength: 8) }
                Text(competitionPointsText(points, locale: locale))
                    .font(.score(.largeTitle))
                    .foregroundStyle(Theme.ink)
                    .fixedSize()
            }
            if !seat.isBot {
                let sleep = match.metrics.includesSleep ? match.sleepNights[seat.id]?[ordinal] : nil
                if rings != nil || sleep != nil {
                    ringRows(rings?.centipoints, sleepCentipoints: sleep, isYou: isYou)
                }
            }
            if !received.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(received, id: \.authorSeatID) { reaction in
                        HStack(spacing: 8) {
                            CompetitionReactionEmoji(kind: reaction.kind)
                            Text("\(authorName(reaction)) reacted")
                                .font(.subheadline)
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func reactions(on seat: GroupMatchSeat) -> [GroupMatchReaction] {
        let others = match.reactions.filter {
            $0.targetSeatID == seat.id && $0.ordinal == ordinal && $0.authorSeatID != match.viewerSeatID
        }
        guard let own = ownReaction(seat) else { return others }
        return [GroupMatchReaction(authorSeatID: match.viewerSeatID, targetSeatID: seat.id, ordinal: ordinal, kind: own)] + others
    }

    private func ownReaction(_ seat: GroupMatchSeat) -> CompetitionReactionKind? {
        if !isFailed(seat), let local = sent[seat.id] { return local }
        return match.reactions.first {
            $0.authorSeatID == match.viewerSeatID && $0.targetSeatID == seat.id && $0.ordinal == ordinal
        }?.kind
    }

    private func authorName(_ reaction: GroupMatchReaction) -> String {
        reaction.authorSeatID == match.viewerSeatID
            ? "You" : match.seats.first { $0.id == reaction.authorSeatID }?.name ?? "Former competitor"
    }

    private func isTarget(_ seat: GroupMatchSeat) -> (GroupMatchCommand) -> Bool {
        { command in
            guard case let .react(id, seatID, day, _) = command else { return false }
            return id == match.id && seatID == seat.id && day == ordinal
        }
    }

    private func isFailed(_ seat: GroupMatchSeat) -> Bool {
        store.failed.contains(where: isTarget(seat))
    }

    private func ringRows(_ centipoints: [Int]?, sleepCentipoints: Int?, isYou: Bool) -> some View {
        let rows: [(metric: CompetitionMetric, percent: Int)] = match.metrics.orderedMetrics.compactMap { metric in
            if metric == .sleep {
                return sleepCentipoints.map { (.sleep, Self.percent($0)) }
            }
            guard let centipoints, centipoints.count == 3 else { return nil }
            return (metric, Self.percent(centipoints[metric == .move ? 0 : metric == .exercise ? 1 : 2]))
        }
        let isStacked = dynamicTypeSize.isAccessibilitySize
        return HStack(spacing: 18) {
            if !isStacked, let centipoints, centipoints.count == 3, match.metrics.activeActivityIndices.count == 3 {
                ActivityRingsWell(rings: zip([.move, .exercise, .stand] as [CompetitionMetric], centipoints).map {
                    CompetitionRing(color: $0.ringColor, progress: Double($1) / 10_000)
                })
                .frame(width: 86)
            }
            VStack(spacing: 11) {
                ForEach(rows, id: \.metric) { row in
                    let layout = isStacked
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        HStack(spacing: 8) {
                            SlantedBar().fill(row.metric.ringColor).frame(width: 9, height: 11)
                            Text(row.metric.title)
                                .foregroundStyle(Theme.secondary)
                        }
                        if !isStacked { Spacer(minLength: 8) }
                        Text(row.metric == .sleep ? "\(row.percent) pts" : "\(row.percent)%")
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.subheadline.monospacedDigit())
        }
    }

    private static func percent(_ centipoints: Int) -> Int { (centipoints + 50) / 100 }

    private func playerLabel(_ seat: GroupMatchSeat, won: Bool) -> String {
        let points = match.dayCentipoints(seat, ordinal: ordinal).map { Double($0) / 100 }
        var parts = [seat.id == match.viewerSeatID ? "You" : seat.name]
        if seat.isBot { parts.append("bot") }
        if match.hasLeft(seat) { parts.append("left the match") }
        if won { parts.append("won the day") }
        parts.append(competitionPointsAccessibilityText(points, locale: locale))
        if !seat.isBot, let rings = match.rings.first(where: { $0.seatID == seat.id && $0.ordinal == ordinal }) {
            parts += zip(["Move", "Exercise", "Stand"], rings.centipoints).map { "\($0) \(Self.percent($1)) percent" }
        }
        parts += reactions(on: seat).map { "\(authorName($0)) reacted \($0.kind.spokenName)" }
        return parts.joined(separator: ", ")
    }

    private func picker(_ seat: GroupMatchSeat) -> some View {
        let failed = isFailed(seat)
        let selection = failed ? nil : ownReaction(seat)
        return CompetitionReactionPicker(
            selection: selection,
            isPending: store.inFlight.contains(where: isTarget(seat)),
            failed: failed,
            select: { kind in
                let next = selection == kind ? nil : kind
                sent.updateValue(next, forKey: seat.id)
                store.send(.commandTapped(.react(match.id, seatID: seat.id, ordinal: ordinal, next)))
            }
        )
        .padding(Theme.cardInset)
        .themePanel()
    }
}
