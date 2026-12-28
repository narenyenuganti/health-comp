import ComposableArchitecture
import SwiftUI

struct GroupMatchLobbyView: View {
    let match: GroupMatchPresentation
    let store: StoreOf<GroupMatchFeature>
    let createNewMatch: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @State private var isConfirmingCommand = false

    var body: some View {
        Group {
            switch match.lifecycle {
            case .pending, .scheduled: waiting
            default: closed
            }
        }
        .navigationTitle(match.format.title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.group.lobby")
    }

    private var isHost: Bool { match.viewer.number == 1 }

    private var waiting: some View {
        GroupMatchPage {
            GroupMatchLineupStage(
                match: match,
                title: waitingTitle,
                detail: waitingDetail,
                identifier: "competition.group.lobby.status"
            )
            GroupMatchLineupPanels(match: match, identifier: "competition.group.lobby.seat")
            Text(waitingNote)
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        } actions: {
            failure
            if isHost {
                quietCommand("Cancel Match", .cancel(match.id), identifier: "competition.group.lobby.cancel")
            } else {
                quietCommand("Withdraw", .withdraw(match.id), identifier: "competition.group.lobby.withdraw")
            }
        }
    }

    private var isScheduled: Bool {
        if case .scheduled = match.lifecycle { true } else { false }
    }

    private var startDay: String? {
        guard let schedule = match.schedule,
              let start = try? schedule.calendar.startOfDay(schedule.startDay),
              let zone = TimeZone(identifier: schedule.calendar.timeZoneIdentifier)
        else { return nil }
        return competitionDayText(start, weekday: true, includesYear: false, locale: locale, timeZone: zone)
    }

    private var waitingTitle: String {
        isScheduled ? "Everyone’s in" : "Waiting for \(match.seats.filter { $0.invite == .invited }.count)"
    }

    private var waitingDetail: String? {
        if isScheduled { return startDay.map { "Starts \($0)" } }
        guard case let .pending(_, createdAt, expiresAt?) = match.lifecycle else { return nil }
        return "Expires \(competitionMomentText(expiresAt, now: createdAt, locale: locale, timeZone: timeZone))"
    }

    private var waitingNote: String {
        if isScheduled {
            return isHost ? "Until Day 1, you can still cancel." : "Until Day 1, you can still withdraw."
        }
        return "Starts once every seat has accepted."
            + (isHost ? " To change the players or the format, cancel this match and create a new one." : "")
    }

    private func quietCommand(_ title: String, _ command: GroupMatchCommand, identifier: String) -> some View {
        Button(role: .destructive) {
            isConfirmingCommand = true
        } label: {
            BusyLabel(title, isBusy: store.inFlight.contains(command))
        }
        .buttonStyle(QuietButtonStyle())
        .disabled(store.inFlight.contains(command))
        .accessibilityIdentifier(identifier)
        .confirmationDialog(
            command == .cancel(match.id) ? "Cancel this match?" : "Withdraw from this match?",
            isPresented: $isConfirmingCommand,
            titleVisibility: .visible
        ) {
            Button(title, role: .destructive) {
                store.send(.commandTapped(command))
            }
            Button("Keep Match", role: .cancel) {}
        } message: {
            Text("It won’t start, and everyone in it sees that.")
        }
    }

    @ViewBuilder
    private var failure: some View {
        if let line = store.state.failureLine(
            [.cancel(match.id), .withdraw(match.id)],
            otherwise: "Couldn’t complete that. Check your connection and try again."
        ) {
            GroupMatchErrorLine(line)
        }
    }

    private var closed: some View {
        GroupMatchPage {
            GroupMatchLineupStage(match: match, title: closedTitle, detail: closedDetail)
            GroupMatchLineupPanels(match: match, identifier: "competition.group.lobby.seat")
        } actions: {
            if isHost {
                SleepCheckedButton(
                    countsSleep: match.metrics.includesSleep, anyway: "Create Anyway", action: createNewMatch
                ) {
                    Text("Create a New Match")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("competition.group.lobby.new-match")
            }
            Button("Done") { dismiss() }
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("competition.group.lobby.done")
        }
    }

    private var isCancelled: Bool {
        if case .cancelled = match.lifecycle { true } else { false }
    }

    private var withdrew: [GroupMatchSeat] {
        match.seats.filter { $0.invite == .withdrew }
    }

    private var missing: [GroupMatchSeat] {
        match.closedBeforeStartSeats
    }

    private var closedTitle: String {
        guard !isCancelled else { return "Match cancelled" }
        guard (1...3).contains(missing.count) else { return "Match closed" }
        return ["One seat", "Two seats", "Three seats"][missing.count - 1] + " short"
    }

    private var closedDetail: String {
        if isCancelled {
            return isHost ? "You cancelled this match." : "\(match.seats.first(where: { $0.number == 1 })?.name ?? "The host") cancelled this match."
        }
        guard !missing.isEmpty else { return "This match didn’t start." }
        let names = missing.map { match.name(of: .seat($0.id)) }.formatted(.list(type: .and))
        let sentence = "\(names) \(withdrew.isEmpty ? "didn’t accept" : "withdrew"), so this match didn’t start."
        guard isHost else { return sentence }
        return missing.count == 1
            ? "\(sentence) Create a new one with a different player, a bot in that seat, or another format."
            : "\(sentence) Create a new one with different players, bots in those seats, or another format."
    }
}

struct GroupMatchPage<Content: View, Actions: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(@ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions) {
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                content
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) { actions }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .pageEdge()
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            if !dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { actions }
                    .frame(maxWidth: 560)
                    .pinnedFooter()
            }
        }
        .background(Theme.ground)
    }
}

struct GroupMatchHeading: View {
    let title: String
    let detail: String

    init(_ title: String, detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .foregroundStyle(Theme.secondary)
                .contentTransition(.opacity)
                .animation(Motion.fade, value: detail)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }
}

struct GroupMatchPanelDivider: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        CompetitionRowDivider(inset: dynamicTypeSize.isAccessibilitySize ? 0 : Theme.rowInset - Theme.cardInset)
            .padding(.trailing, -Theme.cardInset)
    }
}

struct GroupMatchPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, Theme.cardInset)
            .padding(.vertical, 6)
            .themePanel()
    }
}

struct GroupMatchTeamLabel: View {
    let isYours: Bool

    var body: some View {
        SectionLabel(isYours ? "Your team" : "Their team")
            .padding(.horizontal, 4)
            .padding(.top, 16)
    }
}

enum GroupMatchSeatKind { case you, partner, them, bot, empty }

struct GroupMatchSeatRow<Trailing: View>: View {
    let name: String
    var photo: UUID? = nil
    var kind: GroupMatchSeatKind = .them
    @ViewBuilder let trailing: Trailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 14) {
            avatar.dynamicTypeSize(...DynamicTypeSize.xLarge)
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(kind == .empty ? Theme.secondary : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
        }
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 0)
        .frame(minHeight: 66)
    }

    @ViewBuilder
    private var avatar: some View {
        switch kind {
        case .empty:
            Circle()
                .strokeBorder(Theme.outline, style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
                .frame(width: 46, height: 46)
                .accessibilityHidden(true)
        default:
            PersonAvatar(name: name, photo: photo, size: 46, isYou: kind == .you, isBot: kind == .bot)
        }
    }
}

struct GroupMatchLineupPanels: View {
    let match: GroupMatchPresentation
    let identifier: String
    var title: String? = nil

    var body: some View {
        if match.format == .doubles, let team = match.viewer.team {
            GroupMatchTeamLabel(isYours: true)
            panel(match.seats.filter { $0.team == team }.sorted { ($0.id == match.viewerSeatID ? 0 : 1) < ($1.id == match.viewerSeatID ? 0 : 1) })
            GroupMatchTeamLabel(isYours: false)
            panel(match.seats.filter { $0.team != team })
        } else {
            if let title {
                SectionLabel(title)
                    .padding(.horizontal, 4)
                    .padding(.top, 16)
            }
            panel(match.seats)
        }
    }

    private func panel(_ seats: [GroupMatchSeat]) -> some View {
        GroupMatchPanel {
            ForEach(seats) { seat in
                if seat.id != seats.first?.id { GroupMatchPanelDivider() }
                let label = status(of: seat)
                let name = seat.id == match.viewerSeatID ? "You" : seat.name
                GroupMatchSeatRow(
                    name: name,
                    photo: seat.profileID,
                    kind: kind(of: seat)
                ) {
                    Text(label)
                        .font(.subheadline.weight(label == "In" ? .semibold : .regular))
                        .foregroundStyle(label == "In" ? Theme.ink : Theme.secondary)
                }
                .modifier(CompetitionProfileTap(route: match.profileRoute(seat)))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(name), \(label)")
                .modifier(CompetitionProfileAction(route: match.profileRoute(seat), name: seat.name))
                .accessibilityIdentifier("\(identifier).\(seat.number)")
            }
        }
    }

    private func kind(of seat: GroupMatchSeat) -> GroupMatchSeatKind {
        if seat.id == match.viewerSeatID { return .you }
        if seat.isBot { return .bot }
        return match.format == .doubles && seat.team == match.viewer.team ? .partner : .them
    }

    func status(of seat: GroupMatchSeat) -> String {
        let isInvite = match.screen == .invite
        switch seat.invite {
        case nil: return "In"
        case .accepted?: return isInvite && seat.number == 1 ? "Host" : "In"
        case .declined?: return "Declined"
        case .withdrew?: return "Withdrew"
        case .invited?:
            if isInvite && seat.id == match.viewerSeatID { return "Your seat" }
            if case .pending = match.lifecycle { return "Invited" }
            return "No answer"
        }
    }
}

extension GroupMatchPresentation {
    func profileRoute(_ seat: GroupMatchSeat) -> CompetitionHomeRoute? {
        guard seat.id != viewerSeatID, let id = seat.profileID, seat.name != competitionFormerCompetitorName
        else { return nil }
        return .profile(RemoteCompetitionOpponentIdentity.identity(for: id))
    }
}

struct GroupMatchErrorLine: View {
    let text: String
    var identifier = "competition.group.error"

    init(_ text: String, identifier: String = "competition.group.error") {
        self.text = text
        self.identifier = identifier
    }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
            .onAppear { AccessibilityNotification.Announcement(text).post() }
            .onChange(of: text) { _, text in AccessibilityNotification.Announcement(text).post() }
    }
}
