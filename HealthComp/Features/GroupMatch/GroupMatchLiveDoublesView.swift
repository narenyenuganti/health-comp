import CompetitionCore
import ComposableArchitecture
import SwiftUI

struct GroupMatchLiveDoublesView: View {
    let match: GroupMatchPresentation
    let store: StoreOf<GroupMatchFeature>

    @Environment(\.locale) private var locale
    @State private var nudged = false

    var body: some View {
        GroupMatchLiveScreen(match: match, store: store) { openDay in
            if competitionShouldShowScores(match.lifecycle) {
                GroupMatchStage(match: match)
                GroupMatchBanter(match: match)
            }
            nudge
            if let today = match.liveDay {
                GroupMatchTodayCard(match: match, ordinal: today) { openDay(today) }
            }
            if competitionShouldShowScores(match.lifecycle) {
                VStack(alignment: .leading, spacing: 20) {
                    SectionLabel("Who’s carrying")
                    GroupMatchTeamSplit(
                        match: match, subject: match.viewerSubject,
                        points: { Double(match.projection.seatTotals[$0.id] ?? 0) / 100 },
                        percent: { match.carryPercent(seatID: $0.id) }
                    )
                    GroupMatchTeamSplit(
                        match: match, subject: match.rivalSubject,
                        points: { Double(match.projection.seatTotals[$0.id] ?? 0) / 100 },
                        percent: { match.carryPercent(seatID: $0.id) }
                    )
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .themePanel()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("competition.group.carrying")
                GroupWeekGrid(match: match, openDay: openDay)
            }
        }
    }

    private var partner: GroupMatchSeat? {
        match.members(of: match.viewerSubject).first { $0.id != match.viewerSeatID }
    }

    @ViewBuilder
    private var nudge: some View {
        if let partner, !partner.isBot, match.canNudgePartner, !match.hasLeft(partner), !match.hasLeft(match.viewer) {
            let command = GroupMatchCommand.nudge(match.id)
            let isSending = store.inFlight.contains(command)
            VStack(spacing: 6) {
                if nudged {
                    Label("Nudged \(partner.name).", systemImage: "checkmark")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("competition.group.nudge.sent")
                } else {
                    Button {
                        store.send(.commandTapped(command))
                    } label: {
                        BusyLabel("Nudge \(partner.name)", isBusy: isSending)
                    }
                    .buttonStyle(CompactButtonStyle(isProminent: false))
                    .disabled(isSending)
                    .accessibilityHint("Sends \(partner.name) a notification to open HealthComp.")
                    .accessibilityIdentifier("competition.group.nudge")
                    if let line = store.state.failureLine([command], otherwise: "Couldn’t send the nudge. Try again.") {
                        GroupMatchErrorLine(line, identifier: "competition.group.nudge.error")
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .onChange(of: isSending) { wasSending, sending in
                if wasSending, !sending, !store.failed.contains(command) {
                    nudged = true
                    Sounds.play(.sent)
                }
            }
        }
    }
}

struct GroupMatchTeamSplit: View {
    let match: GroupMatchPresentation
    let subject: MatchStandingSubject
    let points: (GroupMatchSeat) -> Double
    let percent: (GroupMatchSeat) -> Int?
    var digits = 0
    var identifier = ""

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    var body: some View {
        let members = match.members(of: subject)
        let isYours = subject == match.viewerSubject
        let share = members.first.flatMap(percent)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 10) {
            layout {
                if members.count == 2 {
                    member(members[0], isTrailing: false)
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 4) }
                    member(members[1], isTrailing: !dynamicTypeSize.isAccessibilitySize)
                }
            }
            let color = isYours ? Theme.youFill : Theme.ink
            CompetitionSplitBar(share: Double(share ?? 50) / 100, leading: color, trailing: color, gap: 5)
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(members.map(label).joined(separator: ". "))
        .modifier(CompetitionProfileAction(route: members.first.flatMap(match.profileRoute), name: members.first?.name ?? ""))
        .modifier(CompetitionProfileAction(route: members.last.flatMap(match.profileRoute), name: members.last?.name ?? ""))
        .accessibilityIdentifier(identifier)
    }

    private func member(_ seat: GroupMatchSeat, isTrailing: Bool) -> some View {
        let isYou = seat.id == match.viewerSeatID
        let avatar = PersonAvatar(
            name: seat.name, photo: seat.profileID, size: 38, isYou: isYou, isBot: seat.isBot
        )
        let text = VStack(alignment: isTrailing ? .trailing : .leading, spacing: 0) {
            GroupMatchSeatName(match: match, seat: seat)
                .font(.subheadline)
            Text(
                "\(competitionPointsText(points(seat), fractionDigits: digits, locale: locale))"
                    + (percent(seat).map { " · \($0)%" } ?? "")
            )
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        return HStack(spacing: 10) {
            if isTrailing {
                text
                avatar
            } else {
                avatar
                text
            }
        }
        .modifier(CompetitionProfileTap(route: match.profileRoute(seat)))
    }

    private func label(_ seat: GroupMatchSeat) -> String {
        [
            seat.id == match.viewerSeatID ? "You" : seat.isBot ? "\(seat.name), bot" : seat.name,
            competitionPointsAccessibilityText(points(seat), fractionDigits: digits, locale: locale),
            percent(seat).map { "\($0) percent" },
            match.hasLeft(seat) ? "left the match" : nil,
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }
}
