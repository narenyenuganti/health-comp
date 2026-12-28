import CompetitionCore
import SwiftUI

struct CompetitionInviteView: View {
    let competition: LocalCompetitionPresentation
    let source: CompetitionPublicationSource
    let isCommandInFlight: Bool
    let link: CompetitionFeature.InviteLinkState?
    let send: (CompetitionFeature.Action) -> Void
    var commandFailed = false
    var recordLink: CompetitionRecordLink? = nil
    @State private var showsDeclineConfirmation = false
    @State private var showsCancelConfirmation = false
    @State private var showsBlockConfirmation = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                invitation
                if direction == .incoming, let recordLink {
                    CompetitionRecordLinkRow(link: recordLink)
                }
                CompetitionMetricTagStrip(metrics: competition.metrics)
                CompetitionRulesCard(
                    source: source,
                    opponentName: competition.opponentDisplayName,
                    metrics: competition.metrics,
                    startsWithSharing: true
                )
                if dynamicTypeSize.isAccessibilitySize { controls }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .pageEdge()
        .background(Theme.ground)
        .safeAreaInset(edge: .bottom) {
            if !dynamicTypeSize.isAccessibilitySize {
                controls
                    .frame(maxWidth: 560)
                    .pinnedFooter()
            }
        }
        .moving(Motion.settle, value: commandFailed)
        .moving(Motion.settle, value: linkIsShareable)
        .sensoryFeedback(.error, trigger: commandFailed) { _, new in new }
        .task(id: competition.id) {
            if isRemoteOutgoing, link == nil {
                send(.inviteLinkNeeded(competition.id))
            }
        }
        .navigationTitle(competition.opponentDisplayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isRemoteIncoming {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            showsBlockConfirmation = true
                        } label: {
                            Label("Block \(competition.opponentDisplayName)", systemImage: "hand.raised")
                        }
                        .disabled(isCommandInFlight)
                        .accessibilityIdentifier("competition.invite.block")
                    } label: {
                        CompetitionMoreLabel()
                    }
                    .accessibilityIdentifier("competition.more")
                }
            }
        }
        .alert(
            "Decline challenge from \(competition.opponentDisplayName)?",
            isPresented: declineBinding(remote: false)
        ) {
            Button("Keep Challenge", role: .cancel) {}
            Button("Decline Challenge", role: .destructive) {
                send(.declineTapped(competition.id))
            }
        } message: {
            Text("This closes the challenge without starting a match.")
        }
        .confirmationDialog(
            "Decline challenge from \(competition.opponentDisplayName)?",
            isPresented: declineBinding(remote: true),
            titleVisibility: .visible
        ) {
            Button("Decline Challenge", role: .destructive) {
                send(.declineTapped(competition.id))
            }
            .accessibilityIdentifier("competition.invite.decline.confirm")
            Button("Decline and Block \(competition.opponentDisplayName)", role: .destructive) {
                send(.blockTapped(competition.id))
            }
            .accessibilityIdentifier("competition.invite.decline-block")
            Button("Keep Challenge", role: .cancel) {}
        } message: {
            Text("\(competition.opponentDisplayName) will see a decline either way. If you block them, they can’t challenge you again.")
        }
        .confirmationDialog(
            "Block \(competition.opponentDisplayName)?",
            isPresented: $showsBlockConfirmation,
            titleVisibility: .visible
        ) {
            Button("Block \(competition.opponentDisplayName)", role: .destructive) {
                send(.blockTapped(competition.id))
            }
            .accessibilityIdentifier("competition.invite.block.confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This declines the challenge. \(competition.opponentDisplayName) will see a decline and can’t challenge you again.")
        }
        .confirmationDialog(
            "Cancel your challenge to \(competition.opponentDisplayName)?",
            isPresented: $showsCancelConfirmation,
            titleVisibility: .visible
        ) {
            Button("Cancel Challenge", role: .destructive) {
                send(.cancelTapped(competition.id))
            }
            Button("Keep Challenge", role: .cancel) {}
        } message: {
            Text("\(competition.opponentDisplayName) won’t be able to accept it.")
        }
    }

    @ViewBuilder
    private var controls: some View {
        if isRemoteOutgoing {
            outgoingControls
        } else {
            actionControls
        }
    }

    private var outgoingControls: some View {
        VStack(spacing: 6) {
            ZStack {
                shareControl
                    .id(linkIsShareable)
                    .transition(Motion.appear)
            }
            Button(role: .destructive) {
                showsCancelConfirmation = true
            } label: {
                Text("Cancel Challenge")
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(isCommandInFlight)
            .accessibilityIdentifier("competition.invite.cancel")
            if commandFailed {
                errorLine("Couldn’t cancel the challenge. Check your connection and try again.")
            }
        }
    }

    private var linkIsShareable: Bool {
        switch link {
        case nil, .loading?, .ready?: true
        case .failed?, .notOnThisPhone?: false
        }
    }

    private func errorLine(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .transition(Motion.appear)
            .accessibilityIdentifier("competition.invite.error")
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 12) {
            CompetitionChallengeStage(
                ownName: competition.ownerDisplayName,
                opponentName: competition.opponentDisplayName,
                opponentPhoto: competition.opponentProfileID,
                title: directionTitle,
                detail: directionBody,
                isAnswered: direction == .incoming,
                detailIdentifier: isRemoteOutgoing ? "competition.invite.expiry" : ""
            )
            if let disclosure = competitionFixtureDisclosure(
                source: source,
                opponentDisplayName: competition.opponentDisplayName
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(disclosure)
                        .foregroundStyle(Theme.ink)
                    if direction == .outgoing {
                        Text(
                            "Starting simulates \(competition.opponentDisplayName) accepting this local challenge."
                        )
                        .foregroundStyle(Theme.secondary)
                    }
                }
                .font(.footnote)
                .padding(.horizontal, 20)
            }
        }
    }

    @ViewBuilder
    private var actionControls: some View {
        if case let .pending(direction, _, _) = competition.lifecycle {
            if source == .remoteParticipants {
                if direction == .incoming {
                    VStack(spacing: 6) {
                        incomingButtons
                        if commandFailed {
                            errorLine("Couldn’t complete that. Check your connection and try again.")
                        }
                    }
                }
            } else {
                switch direction {
                case .outgoing:
                    Button {
                        send(.acceptTapped(competition.id))
                    } label: {
                        commandLabel(
                            "Start with \(competition.opponentDisplayName)"
                        )
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isCommandInFlight)
                    .accessibilityValue(
                        isCommandInFlight ? "Action in progress" : ""
                    )
                    .accessibilityHint("Accepts the local simulated match")

                case .incoming:
                    VStack(spacing: 6) { incomingButtons }
                }
            }
        }
    }

    @ViewBuilder
    private var incomingButtons: some View {
        SleepCheckedButton(countsSleep: competition.isSleepMatch, anyway: "Accept Anyway") {
            send(.acceptTapped(competition.id))
        } label: {
            commandLabel("Accept")
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(isCommandInFlight)
        .accessibilityLabel(
            "Accept challenge from \(competition.opponentDisplayName)"
        )
        .accessibilityHint("Starts on the next match calendar day.")
        .accessibilityIdentifier("competition.invite.accept")

        Button(role: .destructive) {
            showsDeclineConfirmation = true
        } label: {
            Text("Decline")
        }
        .buttonStyle(QuietButtonStyle())
        .disabled(isCommandInFlight)
        .accessibilityLabel(
            "Decline challenge from \(competition.opponentDisplayName)"
        )
        .accessibilityHint("Closes this challenge without starting.")
        .accessibilityValue(
            isCommandInFlight ? "Action in progress" : ""
        )
        .accessibilityIdentifier("competition.invite.decline")
    }

    private func commandLabel(_ title: String) -> some View {
        BusyLabel(title, isBusy: isCommandInFlight)
            .frame(maxWidth: .infinity)
    }

    private var direction: InvitationDirection {
        guard case let .pending(direction, _, _) = competition.lifecycle else {
            return .outgoing
        }
        return direction
    }

    private var isRemoteOutgoing: Bool {
        source == .remoteParticipants && direction == .outgoing
    }

    private var isRemoteIncoming: Bool {
        source == .remoteParticipants && direction == .incoming
    }

    private func declineBinding(remote: Bool) -> Binding<Bool> {
        Binding(
            get: { showsDeclineConfirmation && (source == .remoteParticipants) == remote },
            set: { showsDeclineConfirmation = $0 }
        )
    }

    private var directionTitle: String {
        if isRemoteOutgoing {
            return "Waiting for \(competition.opponentDisplayName)"
        }
        return competitionInviteTitle(
            direction: direction,
            opponentDisplayName: competition.opponentDisplayName
        )
    }

    private var directionBody: String {
        let name = competition.opponentDisplayName
        if direction == .incoming {
            guard source == .remoteParticipants,
                  let expiresAt = competition.pendingExpiresAt
            else { return "Seven days. Most points wins." }
            let moment = competitionMomentText(
                expiresAt, now: competition.evaluatedAt, locale: locale, timeZone: timeZone
            )
            return "Answer by \(moment)"
        }
        guard source == .remoteParticipants else {
            return "Start when you are ready. Day 1 begins on the next match calendar day."
        }
        let dayOne = "If \(name) accepts, Day 1 is the next day."
        guard let expiresAt = competition.pendingExpiresAt else { return dayOne }
        let moment = competitionMomentText(
            expiresAt,
            now: competition.evaluatedAt,
            locale: locale,
            timeZone: timeZone
        )
        return "Expires \(moment). \(dayOne)"
    }

    @ViewBuilder
    private var shareControl: some View {
        switch link {
        case let .ready(shareLink, _)?:
            ShareLink(
                item: competitionShareMessage(
                    senderName: competition.ownerDisplayName,
                    link: shareLink
                ),
                subject: Text("Join my HealthComp match")
            ) {
                Label("Share Link Again", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityHint(
                "Opens the system share sheet. The private link is not read aloud."
            )
            .accessibilityIdentifier("competition.invite.share")

        case .failed?:
            VStack(alignment: .leading, spacing: 10) {
                Text("Couldn’t load the link. Check your connection and try again.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") { send(.inviteLinkNeeded(competition.id)) }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("competition.invite.share-retry")
            }

        case .notOnThisPhone?:
            Text("The link isn’t on this iPhone. \(competition.opponentDisplayName) can still accept it in HealthComp.")
                .font(.caption)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("competition.invite.link-missing")

        case nil, .loading?:
            Button {} label: {
                Label {
                    BusyLabel("Share Link Again", isBusy: true)
                } icon: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(true)
            .accessibilityValue("Loading")
            .accessibilityIdentifier("competition.invite.share")
        }
    }
}

struct CompetitionChallengeStage: View {
    let ownName: String
    let opponentName: String
    var opponentPhoto: UUID? = nil
    let title: String
    var detail: String? = nil
    var isAnswered = true
    var titleIdentifier = ""
    var detailIdentifier = ""
    var detailAccessibilityLabel: String?

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 42

    var body: some View {
        VStack(spacing: 0) {
            CompetitionInvitationFaceOff(
                ownName: ownName,
                opponentDisplayName: opponentName,
                opponentPhoto: opponentPhoto,
                isAnswered: isAnswered
            )
            Text(title.joiningLastWords)
                .font(.score(size: min(titleSize, 84)))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(titleIdentifier)
                .contentTransition(.opacity)
                .padding(.top, 16)
            if let detail {
                DotText(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(detailAccessibilityLabel ?? detail)
                    .accessibilityIdentifier(detailIdentifier)
                    .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .stage(light: UnitPoint(x: 0.5, y: 0.24))
    }
}

struct CompetitionInvitationFaceOff: View {
    var ownName = ""
    let opponentDisplayName: String
    var opponentPhoto: UUID? = nil
    var isAnswered = true

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            seat(name: "You") {
                PersonAvatar(name: ownName, size: PersonAvatar.size(aroundPicture: 84), isYou: true)
            }
            SlantedBar()
                .fill(Theme.ink.opacity(0.24))
                .frame(width: 2.5, height: 84)
                .padding(.top, 6)
            seat(name: opponentDisplayName) {
                PersonAvatar(name: opponentDisplayName, photo: opponentPhoto, size: 84)
                    .opacity(isAnswered ? 1 : 0.5)
                    .scaleEffect(isAnswered ? 1 : 0.92)
                    .moving(Motion.pop, value: isAnswered)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func seat<Face: View>(name: String, @ViewBuilder face: () -> Face) -> some View {
        VStack(spacing: 10) {
            face()
                .frame(height: PersonAvatar.size(aroundPicture: 84))
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

struct CompetitionRuleRow: View {
    enum Icon {
        case symbol(String)
        case rings
        case metrics([CompetitionMetric])
    }

    let icon: Icon
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            iconView
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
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
        .padding(.vertical, 15)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case let .symbol(name):
            Image(systemName: name)
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Theme.ink)
        case .rings:
            metricBars([.move, .exercise, .stand])
        case let .metrics(items):
            metricBars(items)
        }
    }

    private func metricBars(_ items: [CompetitionMetric]) -> some View {
        let widths: [CGFloat] = [20, 14, 17]
        return VStack(alignment: .leading, spacing: 2.5) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, metric in
                SlantedBar()
                    .fill(metric.ringColor)
                    .frame(width: widths[index % widths.count], height: 4.5)
                    .padding(.leading, index == 1 ? 3 : 0)
            }
        }
        .alignmentGuide(.firstTextBaseline) { $0.height / 2 + 6 }
    }
}

struct CompetitionRuleDivider: View {
    var body: some View {
        CompetitionRowDivider(inset: 40).padding(.trailing, -Theme.cardInset)
    }
}

struct CompetitionRulesCard: View {
    let source: CompetitionPublicationSource
    var opponentName: String? = nil
    var weekText: String? = nil
    var metrics: CompetitionMetrics = .threeRings
    var startsWithSharing = false

    init(
        source: CompetitionPublicationSource,
        opponentName: String? = nil,
        weekText: String? = nil,
        metrics: CompetitionMetrics = .threeRings,
        startsWithSharing: Bool = false
    ) {
        self.source = source
        self.opponentName = opponentName
        self.weekText = weekText
        self.metrics = metrics.isEmpty ? .threeRings : metrics
        self.startsWithSharing = startsWithSharing
    }

    init(
        source: CompetitionPublicationSource,
        opponentName: String? = nil,
        weekText: String? = nil,
        withSleep: Bool
    ) {
        self.init(
            source: source,
            opponentName: opponentName,
            weekText: weekText,
            metrics: withSleep ? .all : .threeRings
        )
    }

    private var activeRings: [CompetitionMetric] {
        metrics.orderedMetrics.filter(\.isActivityRing)
    }

    private var ringRuleTitle: String {
        if activeRings.count == 3 {
            return "1 point per 1% of each ring"
        }
        let ringSet = CompetitionMetrics(
            move: metrics.contains(.move),
            exercise: metrics.contains(.exercise),
            stand: metrics.contains(.stand),
            sleep: false
        )
        return "1 point per 1% of \(ringSet.listText)"
    }

    var body: some View {
        let ringMax = Int(metrics.activityDailyMaximum)
        let dailyMax = Int(metrics.dailyMaximum)
        VStack(spacing: 0) {
            if startsWithSharing {
                sharing
                CompetitionRuleDivider()
            }
            CompetitionRuleRow(
                icon: .symbol("calendar"),
                title: "Seven days",
                detail: weekText ?? "Day 1 is the day after the challenge is accepted."
            )
            CompetitionRuleDivider()
            if !activeRings.isEmpty {
                CompetitionRuleRow(
                    icon: .metrics(activeRings),
                    title: ringRuleTitle,
                    detail: metrics.includesSleep
                        ? "Up to \(ringMax) points a day from rings"
                        : "Up to \(ringMax) points a day"
                )
                CompetitionRuleDivider()
            }
            if metrics.includesSleep {
                CompetitionRuleRow(
                    icon: .symbol("bed.double"),
                    title: "Up to 100 points a night",
                    detail: activeRings.isEmpty
                        ? "Time asleep 50, steady bedtime 30, few wake-ups 20. Beta."
                        : "Time asleep 50, steady bedtime 30, few wake-ups 20. So \(dailyMax) a day. Beta."
                )
                CompetitionRuleDivider()
            }
            CompetitionRuleRow(
                icon: .symbol("trophy"),
                title: "Most points after 7 days wins",
                detail: "Equal totals tie. A day with no data scores 0."
            )
            if !startsWithSharing {
                CompetitionRuleDivider()
                sharing
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .themePanel()
    }

    @ViewBuilder
    private var sharing: some View {
        if source == .simulatedFixture {
            CompetitionRuleRow(
                icon: .symbol("lock.iphone"),
                title: "Nothing leaves this iPhone",
                detail: opponentName.map { "\($0) is simulated." }
            )
        } else {
            CompetitionRuleRow(
                icon: .symbol("lock.iphone"),
                title: activeRings.isEmpty
                    ? "\(opponentName ?? "The other person") sees only your nightly Sleep points"
                    : "\(opponentName ?? "The other person") sees your daily points and rounded ring percentages",
                detail: activeRings.isEmpty
                    ? "Your Sleep data stays on your iPhone."
                    : "Also whether you use Move Time or Roll, why a day has no data, and when your iPhone last updated your scores. Your Health data stays on your iPhone."
            )
        }
    }
}

func competitionFixtureDisclosure(
    source: CompetitionPublicationSource,
    opponentDisplayName: String
) -> String? {
    guard source == .simulatedFixture else { return nil }
    return "\(opponentDisplayName) is simulated on this iPhone."
}

func competitionInviteTitle(
    direction: InvitationDirection,
    opponentDisplayName: String
) -> String {
    direction == .incoming
        ? "\(opponentDisplayName) challenged you"
        : "Challenge to \(opponentDisplayName)"
}
