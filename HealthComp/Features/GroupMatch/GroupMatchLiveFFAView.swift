import CompetitionCore
import ComposableArchitecture
import SwiftUI

struct GroupMatchLiveFFAView: View {
    let match: GroupMatchPresentation
    let store: StoreOf<GroupMatchFeature>

    var body: some View {
        GroupMatchLiveScreen(match: match, store: store) { openDay in
            if competitionShouldShowScores(match.lifecycle) {
                GroupMatchStage(match: match)
                if match.whatItTakes == nil { GroupMatchBanter(match: match) }
            }
            if let takes = match.whatItTakes {
                VStack(alignment: .leading, spacing: 4) {
                    Text(takes.title)
                        .font(.title3.bold())
                        .foregroundStyle(Theme.ink)
                    if let chaser = takes.chaser {
                        Text(chaser)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                    if let banter = match.banter {
                        DotText(sentences: banter)
                            .font(.footnote)
                            .foregroundStyle(Theme.tertiary)
                            .padding(.top, 4)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .themePanel()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([takes.target, takes.chaser, match.banter].compactMap { $0 }.joined(separator: " "))
                .accessibilityIdentifier("competition.group.what-it-takes")
            }
            if let today = match.liveDay {
                GroupMatchTodayCard(match: match, ordinal: today) { openDay(today) }
            }
            if competitionShouldShowScores(match.lifecycle) {
                GroupWeekGrid(match: match, openDay: openDay)
                if let bot = match.seats.first(where: \.isBot) {
                    Text("\(bot.name)’s week was set before Day 1. Bots can’t be nudged and don’t get reactions.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }
        }
    }
}

struct GroupMatchBanter: View {
    let match: GroupMatchPresentation

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLeading = dynamicTypeSize.isAccessibilitySize
        if let banter = match.banter {
            DotText(sentences: banter)
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(isLeading ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: isLeading ? .leading : .center)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .accessibilityIdentifier("competition.group.banter")
        }
    }
}

struct GroupMatchTodayCard: View {
    let match: GroupMatchPresentation
    let ordinal: Int
    let open: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let seats = match.seats.sorted {
            (match.dayCentipoints($0, ordinal: ordinal) ?? -1, -$0.number)
                > (match.dayCentipoints($1, ordinal: ordinal) ?? -1, -$1.number)
        }
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    SectionLabel("Today")
                    Spacer(minLength: 8)
                    DisclosureChevron()
                }
                .padding(.bottom, 8)
                ForEach(seats) { seat in
                    if seat.id != seats.first?.id {
                        GroupMatchPanelDivider()
                    }
                    row(seat)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 10)
            .themePanel()
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (["Today"] + seats.map {
                "\($0.id == match.viewerSeatID ? "You" : $0.name), \(competitionPointsAccessibilityText(points($0), locale: locale))"
            }).joined(separator: ". ")
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens today’s rings")
        .accessibilityIdentifier("competition.group.today")
    }

    private func row(_ seat: GroupMatchSeat) -> some View {
        let isYou = seat.id == match.viewerSeatID
        return HStack(spacing: 14) {
            if !dynamicTypeSize.isAccessibilitySize {
                PersonAvatar(
                    name: seat.name, photo: seat.profileID, size: 46, isYou: isYou, isBot: seat.isBot
                )
            }
            GroupMatchSeatName(match: match, seat: seat)
            Spacer(minLength: 8)
            Text(points(seat).map { competitionPointsText($0, locale: locale) } ?? "–")
                .font(.score(.title2))
                .foregroundStyle(Theme.ink)
                .fixedSize()
                .scoreRoll(points(seat), id: seat.id)
        }
        .frame(minHeight: 66)
    }

    private func points(_ seat: GroupMatchSeat) -> Double? {
        match.dayCentipoints(seat, ordinal: ordinal).map { Double($0) / 100 }
    }
}

extension GroupMatchPresentation {
    var whatItTakes: (title: String, target: String, chaser: String?)? {
        guard liveDay != nil, !hasLeft(viewer), case let .chasing(_, gap, behind) = lead,
              let place = standingRows.first(where: { behind.contains($0.subject) })?.place
        else { return nil }
        let points = Self.pointsText(gap / 100 * 100 + 100)
        let names = behind.map(name(of:)).formatted(.list(type: .and))
        let standings = projection.standings
        let chasers = standings.compactMap { standing -> (MatchStandingSubject, Int)? in
            guard let next = MatchScoring.nextPlaceUp(for: standing.subject, in: standings),
                  next.subjects.contains(viewerSubject)
            else { return nil }
            return (standing.subject, next.centipointsToTie)
        }
        let chaser = chasers.first.map { first in
            let names = chasers.map { name(of: $0.0) }.formatted(.list(type: .and))
            return "\(names) \(chasers.count == 1 ? "is" : "are") \(Self.pointsText(first.1)) behind you."
        }
        return (
            "\(points) to take \(Self.placeText(place))",
            "Outscore \(names) by \(points) from here to take \(Self.placeText(place)).",
            chaser
        )
    }
}

struct GroupMatchLiveScreen<Content: View>: View {
    let match: GroupMatchPresentation
    let store: StoreOf<GroupMatchFeature>
    @ViewBuilder let content: (_ openDay: @escaping (Int) -> Void) -> Content

    @State private var day: Int?
    @State private var confirmsLeave = false
    @Environment(\.groupMatchReplayIntro) private var replayIntro

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let line = store.state.failureLine(
                    [.leave(match.id)], otherwise: "Couldn’t leave the match. Check your connection and try again."
                ) {
                    GroupMatchErrorLine(line, identifier: "competition.group.leave.error")
                }
                SleepSetupNotice(countsSleep: match.metrics.includesSleep && !match.hasLeft(match.viewer))
                content { day = $0 }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .pageEdge()
        .background(Theme.ground)
        .navigationTitle(match.format.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if match.canLeave || replayIntro != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let replayIntro {
                            Button {
                                replayIntro()
                            } label: {
                                Label("Replay Intro", systemImage: "arrow.counterclockwise")
                            }
                            .accessibilityIdentifier("competition.versus.replay")
                        }
                        if match.canLeave {
                            Button(role: .destructive) {
                                confirmsLeave = true
                            } label: {
                                Label("Leave Match", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                            .disabled(store.inFlight.contains(.leave(match.id)))
                            .accessibilityIdentifier("competition.group.leave")
                        }
                    } label: {
                        CompetitionMoreLabel()
                    }
                    .accessibilityIdentifier("competition.more")
                    .confirmationDialog("Leave the match?", isPresented: $confirmsLeave, titleVisibility: .visible) {
                        Button("Leave Match", role: .destructive) { store.send(.commandTapped(.leave(match.id))) }
                        Button("Keep Playing", role: .cancel) {}
                    } message: {
                        Text(leaveMessage)
                    }
                }
            }
        }
        .navigationDestination(item: $day) { ordinal in
            GroupMatchDayView(match: match, ordinal: ordinal, store: store)
        }
    }

    private var leaveMessage: String {
        let partner = match.seats.first {
            $0.team != nil && $0.team == match.viewer.team && $0.id != match.viewerSeatID && !match.hasLeft($0)
        }
        return "Your synced points stay in. Points not sent yet won’t count."
            + (partner.map { " \($0.name) plays on." } ?? "")
    }
}

struct GroupMatchStatusRow: View {
    let match: GroupMatchPresentation
    var showsFormat = false

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let status = competitionStatusText(
            match.lifecycle, schedule: match.schedule, opponentDisplayName: "", style: .card,
            locale: locale, timeZone: timeZone
        )
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            DotText([showsFormat ? match.format.title : nil, match.metrics.shortText, status.title]
                .compactMap { $0 }.joined(separator: " · "))
                .fixedSize(horizontal: false, vertical: true)
            if !isStacked { Spacer(minLength: 0) }
            if let timing = status.timing {
                Text(timing)
                    .multilineTextAlignment(isStacked ? .leading : .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(
            [match.liveDay == nil ? nil : "Live", match.metrics.shortText, status.line]
                .compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityIdentifier("competition.group.status")
    }
}
