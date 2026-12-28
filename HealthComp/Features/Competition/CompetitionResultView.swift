import CompetitionCore
import SwiftUI

struct CompetitionResultView: View {
    let competition: LocalCompetitionPresentation
    let beltEvent: CompetitionBeltEvent?
    let source: CompetitionPublicationSource
    let rematch: CompetitionFeature.CompetitionRematchState
    let isCommandInFlight: Bool
    let send: (CompetitionFeature.Action) -> Void
    let openCompetition: (CompetitionID) -> Void
    var muteButton: CompetitionMuteButton?
    var issue: CompetitionRowIssue? = nil
    var retry: (() async -> Void)? = nil
    var reactions: CompetitionReactionControl? = nil
    var challengeSomeone: (() -> Void)? = nil
    var personalBest: String? = nil
    var recordLink: CompetitionRecordLink? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 60
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 40
    @State private var isRevealed = false
    @State private var hasShownWinner = false
    @State private var seats = PortraitSeats()
    @State private var isScrolled = false
    @State private var isTitlePast = false
    @State private var winLanded = false
    @State private var isDeleteConfirmationPresented = false
    @State private var showsShare = false
    @State private var replaysCeremony = false
    @State private var replaysJudges = false
    @AppStorage(CompetitionReactionsSeen.storageKey)
    private var reactionsSeen = CompetitionReactionsSeen()
    @AppStorage(CompetitionMotionSeen.storageKey)
    private var motionSeen = CompetitionMotionSeen()

    var body: some View {
        ScrollViewReader { page($0) }
    }

    private func page(_ scroller: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                if let issue {
                    CompetitionIssueLine(issue: issue, retry: retry, id: competition.id)
                        .transition(Motion.appear)
                }

                muteButton?.failureNote
                    .transition(Motion.appear)

                hero
                    .id(PortraitSeats.hero)

                if let text = beltText {
                    beltMoment(text)
                        .verdictBeat(2, shown: isShown)
                        .transition(Motion.appear)
                }

                VStack(spacing: 12) {
                    cards {
                        scroller.scrollTo(PortraitSeats.hero, anchor: .top)
                        replaysJudges = true
                    }
                }
                    .verdictBeat(3, shown: isShown)
                    .padding(.top, 16)

                if dynamicTypeSize.isAccessibilitySize {
                    footer
                }
            }
            .moving(Motion.settle, value: layoutKey)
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
                footer
                    .frame(maxWidth: 560)
                    .verdictBeat(4, shown: isShown)
                    .allowsHitTesting(isShown)
                    .pinnedFooter()
            }
        }
        .environment(\.colorScheme, .dark)
        .blackPageBar()
        .moving(Motion.settle, value: rematchStage)
        .onChange(of: rematch) { oldValue, newValue in
            guard oldValue == .sending, newValue != .sending,
                  let text = rematchAnnouncement(newValue)
            else { return }
            if case .sent = newValue { Sounds.play(.sent) }
            AccessibilityNotification.Announcement(text).post()
        }
        .sensoryFeedback(trigger: rematchStage) { old, new in
            guard old == .sending else { return nil }
            switch new {
            case .sent: return .success
            case .failed: return .error
            default: return nil
            }
        }
        .sensoryFeedback(.success, trigger: winLanded) { _, landed in landed }
        .navigationTitle(competition.opponentDisplayName)
        .navigationBarTitleDisplayMode(.inline)
        .barTitle(headline, isShown: isTitlePast, isOnBlack: true)
        .toolbar {
            if hasMenuActions {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        menuActions
                    } label: {
                        CompetitionMoreLabel()
                            .environment(\.colorScheme, .dark)
                    }
                    .accessibilityIdentifier("competition.more")
                    .confirmationDialog(
                        "Delete this match from this iPhone?",
                        isPresented: $isDeleteConfirmationPresented,
                        titleVisibility: .visible
                    ) {
                        Button("Delete Local Data", role: .destructive) {
                            send(.deleteTapped(competition.id))
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(
                            "This permanently removes the match and its notifications from this iPhone."
                        )
                    }
                }
            }
        }
        .sheet(isPresented: $showsShare) {
            CompetitionRecapSheet(
                competition: competition,
                belt: recapBelt,
                personalBest: personalBest
            )
        }
        .onDisappear {
            reactionsSeen = reactionsSeen.marking(competition)
            if isRevealed {
                motionSeen = motionSeen.marking(.verdict, competition.id)
            }
        }
        .competitionBeltCeremony(
            event: beltEvent,
            opponentName: opponentName,
            competition: competition,
            isFirstView: isFirstView,
            replay: $replaysCeremony,
            judgesReplay: $replaysJudges,
            seats: seats,
            onFinished: startVerdict
        )
        .competitionReactionRain()
        .task(id: isRevealed) {
            guard isRevealed, isFirstView, outcome == .win else { return }
            guard voiceOver || !competitionBeltCeremonyCanPlay(beltEvent, opponentName: opponentName),
                  !hasShownWinner
            else { return }
            if isStaged {
                guard (try? await Task.sleep(for: .seconds(0.35))) != nil else { return }
            }
            winLanded = true
        }
    }

    private func startVerdict(hasShownWinner: Bool) {
        self.hasShownWinner = hasShownWinner
        isRevealed = true
    }

    private var heroMoves: Bool { isStaged && !hasShownWinner }

    private var isFirstView: Bool {
        !isArchived && !motionSeen.hasSeen(.verdict, competition.id)
    }

    private var isStaged: Bool {
        isFirstView && !reduceMotion && !voiceOver
    }

    private var isShown: Bool {
        isRevealed || !isStaged
    }

    private var layoutKey: [Bool] {
        [
            issue != nil,
            muteButton?.failure != nil,
            beltText != nil,
            reactions?.failed.contains(.result) == true,
            competition.receivedReaction(.result) != nil,
            isArchived,
        ]
    }

    private var recapBelt: CompetitionRecapBelt? {
        competitionRecapBelt(
            beltEvent,
            outcome: outcome,
            isRetired: !competitionRecapAllowsNameChoice(competition)
        )
    }

    private var beltText: (holder: CompetitionBeltHolder, title: String, detail: String?)? {
        beltEvent.flatMap { competitionBeltResultText($0, opponentName: opponentName) }
    }

    private var hero: some View {
        VStack(spacing: 0) {
            portraits
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    seats.frames[PortraitSeats.hero] = frame
                }
                .padding(.top, 10)
            Text(headline)
                .font(.score(size: headlineSize))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(resultTitle)
                .accessibilityAddTraits(.isHeader)
                .offset(y: isShown ? 0 : 22)
                .opacity(isShown ? 1 : 0)
                .animation(heroMoves ? Motion.settle.delay(0.34) : nil, value: isShown)
                .reportsPassingBar($isTitlePast)
                .padding(.top, 20)
            finalScore
                .verdictBeat(1, shown: isShown, moves: !hasShownWinner)
                .padding(.top, 2)
            VStack(spacing: 4) {
                summaryLine
                DotText(resultKicker)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                if let personalBest {
                    Text(personalBest)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.you)
                        .accessibilityIdentifier("competition.result.personal-best")
                }
                if let disclosure = competitionFixtureDisclosure(
                    source: source,
                    opponentDisplayName: competition.opponentDisplayName
                ) {
                    Text(disclosure)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .verdictBeat(2, shown: isShown)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            if winLanded, !reduceMotion {
                CompetitionWinBurst()
                    .frame(width: 560, height: 700)
                    .offset(y: Self.winnerSize / 2 - 340)
            }
        }
        .background(alignment: .top) {
            WinnerLight()
                .offset(y: Self.winnerSize / 2 - 330)
                .opacity(isShown ? 1 : 0)
                .animation(heroMoves ? Motion.sweep : nil, value: isShown)
                .accessibilityHidden(true)
        }
    }

    static let winnerSize: CGFloat = 172

    @ViewBuilder
    private var portraits: some View {
        switch outcome {
        case .tie:
            HStack(spacing: -14) {
                portrait(.you, size: 132)
                portrait(.them, size: 124).cutsOut(4)
            }
            .compositingGroup()
            .frame(height: Self.winnerSize)
            .scaleEffect(isShown ? 1 : 0.6)
            .opacity(isShown ? 1 : 0)
            .animation(heroMoves ? Motion.pop.delay(0.1) : nil, value: isShown)
        case .win, .loss:
            let winner: CompetitionBeltHolder = outcome == .win ? .you : .them
            let size = winner == .you ? Self.winnerSize : Self.winnerSize - 14
            ZStack {
                portrait(winner == .you ? .them : .you, size: 92)
                    .opacity(isShown ? 0.55 : 0)
                    .offset(x: isShown ? 118 : 0, y: 40)
                    .animation(heroMoves ? Motion.pop.delay(0.42) : nil, value: isShown)
                portrait(winner, size: size)
                    .cutsOut(4)
                    .scaleEffect(isShown ? 1 : 0.5)
                    .opacity(isShown ? 1 : 0)
                    .animation(heroMoves ? Motion.pop.delay(0.1) : nil, value: isShown)
            }
            .compositingGroup()
            .frame(height: Self.winnerSize)
        }
    }

    private func portrait(_ holder: CompetitionBeltHolder, size: CGFloat) -> some View {
        PersonAvatar(
            name: holder == .you ? competition.ownerDisplayName : opponentName,
            photo: holder == .you ? nil : competition.opponentProfileID,
            size: size,
            isYou: holder == .you,
            isBot: holder == .them && competition.isPractice
        )
    }

    private var resultKicker: String {
        [competition.isPractice ? "Practice" : nil, "Final", weekRangeText, isMuted ? "Muted" : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var isMuted: Bool {
        muteButton?.isMuted == true
    }

    private var weekRangeText: String? {
        guard let first = competition.days.first?.day,
              let last = competition.days.last?.day
        else {
            return nil
        }
        return competitionWeekText(
            first, last, now: competition.evaluatedAt, locale: locale, timeZone: timeZone
        )
    }

    private var digits: Int {
        competitionFinalFractionDigits(
            userPoints: competition.userPoints,
            opponentPoints: competition.opponentPoints
        )
    }

    private var finalScore: some View {
        let you = isShown ? competition.userPoints : 0
        let them = isShown ? competition.opponentPoints : 0
        return HStack(spacing: 14) {
            Text(competitionPointsText(you, fractionDigits: digits, locale: locale))
                .foregroundStyle(Theme.youFill)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: you))
            SlantedBar()
                .fill(Theme.ink.opacity(0.28))
                .frame(width: 2, height: scoreSize * 0.7)
                .accessibilityHidden(true)
            Text(competitionPointsText(them, fractionDigits: digits, locale: locale))
                .foregroundStyle(Theme.ink)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: them))
        }
        .font(.score(size: scoreSize).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .animation(heroMoves ? Motion.sweep.delay(0.4) : nil, value: isShown)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("competition.result")
        .accessibilityLabel(
            "\(resultTitle). Final score. You \(competitionPointsAccessibilityText(competition.userPoints, fractionDigits: digits, locale: locale)). \(competition.opponentDisplayName) \(competitionPointsAccessibilityText(competition.opponentPoints, fractionDigits: digits, locale: locale))."
        )
    }

    @ViewBuilder
    private var summaryLine: some View {
        let margin = competitionMarginText(
            userPoints: competition.userPoints,
            opponentPoints: competition.opponentPoints,
            fractionDigits: digits,
            locale: locale
        )
        let days = competitionDaysSummaryText(competition.days)
        let text = [margin, days].compactMap { $0 }.joined(separator: " · ")
        if !text.isEmpty {
            DotText(text)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("competition.result.summary")
        }
    }

    @ViewBuilder
    private func cards(replay: @escaping () -> Void) -> some View {
        if let recordLink {
            CompetitionRecordLinkRow(link: recordLink)
        }
        if let reactions {
            reactionPanel(reactions)
        }
        if let split = competitionRingSplit(competition.days) {
            ringSplitPanel(split)
        }
        if !competition.days.isEmpty {
            weekCard
        }
        if let lead = competitionLeadLine(competition.days, currentDayOrdinal: nil),
           lead.margins.count > 2 {
            leadCard(lead)
        }
        if isBestAvailableResult {
            CompetitionNotice(
                symbol: "info.circle.fill",
                title: "Someone didn’t sync in time, so this result uses the scores that were in."
            )
        }
        Button(action: replay) {
            Label("Watch the Decision Again", systemImage: "play.circle.fill")
        }
        .buttonStyle(QuietButtonStyle(color: Theme.ink))
        .accessibilityIdentifier("competition.judges.replay")
    }

    private var weekCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel("The week", detail: weekRangeText)
            CompetitionWeekList(
                days: competition.days,
                currentDayOrdinal: nil,
                now: competition.evaluatedAt,
                opponentName: opponentName
            )
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.result.week")
    }

    private func leadCard(_ lead: CompetitionLeadLine) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("Lead after each day", detail: competitionLeadChangesText(lead))
            CompetitionLeadLineView(
                line: lead,
                days: competition.days,
                currentDayOrdinal: nil,
                opponentName: opponentName,
                you: portraitAvatar(.you),
                them: portraitAvatar(.them)
            )
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    private func portraitAvatar(_ holder: CompetitionBeltHolder) -> PersonAvatar {
        PersonAvatar(
            name: holder == .you ? competition.ownerDisplayName : opponentName,
            photo: holder == .you ? nil : competition.opponentProfileID,
            size: 26,
            isYou: holder == .you,
            isBot: holder == .them && competition.isPractice
        )
    }

    @ViewBuilder
    private func reactionPanel(_ control: CompetitionReactionControl) -> some View {
        let canReact = competitionCanReact(competition)
        let received = competition.receivedReaction(.result)
        let earlier = competitionReactionsInWeekOrder(
            competition.reactions.filter { $0.target != .result }
        )
        if canReact || received != nil || !earlier.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if canReact {
                    SectionLabel("React to the result")
                    control.picker(.result, in: competition)
                }
                if let received {
                    CompetitionReactionLine(
                        reaction: received,
                        opponentName: opponentName,
                        id: "competition.reaction.received"
                    )
                    .transition(Motion.appear)
                }
                if !earlier.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(earlier.enumerated()), id: \.offset) { _, reaction in
                            CompetitionReactionLine(reaction: reaction, opponentName: opponentName)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("competition.reactions")
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("competition.result.react")
            .transition(Motion.appear)
        }
    }

    private func ringSplitPanel(_ split: (you: [Double], them: [Double])) -> some View {
        let metrics = competition.metrics
        let standTitle = competitionStandTitle(competition.days).capitalized
        let rows: [(metric: CompetitionMetric, title: String, you: Double, them: Double)] =
            metrics.orderedMetrics.compactMap { metric in
                switch metric {
                case .move:
                    return (.move, "Move", split.you[0], split.them[0])
                case .exercise:
                    return (.exercise, "Exercise", split.you[1], split.them[1])
                case .stand:
                    return (.stand, standTitle, split.you[2], split.them[2])
                case .sleep:
                    guard let sleep = competition.sleep else { return nil }
                    return (.sleep, "Sleep", sleep.ownerTotal, sleep.opponentTotal)
                }
            }
        let headerTitle = metrics.includesSleep ? "Each metric" : "Each ring"
        return Group {
            if rows.count > 1 {
                let maximum = rows.flatMap { [$0.you, $0.them] }.max() ?? 0
                VStack(alignment: .leading, spacing: 20) {
                    SectionLabel(headerTitle)
                    VStack(spacing: 18) {
                        ForEach(Array(rows.enumerated()), id: \.element.metric) { index, row in
                            CompetitionComparisonRow(
                                title: row.title,
                                you: row.you,
                                them: row.them,
                                maximum: maximum,
                                marker: row.metric.ringColor,
                                order: index,
                                opponentName: opponentName
                            )
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .themePanel()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    ([metrics.includesSleep ? "Each metric" : "Each ring"] + rows.map {
                        "\($0.title): you \(competitionPointsText($0.you, locale: locale)), \(opponentName) \(competitionPointsText($0.them, locale: locale))"
                    })
                    .joined(separator: ". ")
                )
                .accessibilityIdentifier("competition.result.rings")
            }
        }
    }

    @ViewBuilder
    private func beltMoment(
        _ text: (holder: CompetitionBeltHolder, title: String, detail: String?)
    ) -> some View {
        if competitionBeltCeremonyCanPlay(beltEvent, opponentName: opponentName) {
            Button {
                replaysCeremony = true
            } label: {
                beltMomentContent(text)
            }
            .buttonStyle(CompetitionPressButtonStyle())
            .accessibilityHint("Plays the belt ceremony again")
        } else {
            beltMomentContent(text)
        }
    }

    private func beltMomentContent(
        _ text: (holder: CompetitionBeltHolder, title: String, detail: String?)
    ) -> some View {
        VStack(spacing: 0) {
            Color.clear
                .aspectRatio(2.6, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        CompetitionBeltArt(glints: isShown)
                            .frame(width: proxy.size.width * 1.26)
                            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    }
                }
            VStack(spacing: 3) {
                Text(text.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                if let detail = text.detail {
                    DotText(detail)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("competition.result.belt")
    }

    private var opponentName: String { competition.opponentDisplayName }

    private var footer: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
        return layout {
            rematchControl
            if source == .remoteParticipants, !competition.isPractice {
                Button {
                    showsShare = true
                } label: {
                    if isStacked {
                        Label("Share Result", systemImage: "square.and.arrow.up")
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .frame(width: 24, height: 24)
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .fixedSize(horizontal: !isStacked, vertical: false)
                .accessibilityLabel("Share Result")
                .accessibilityHint("Opens a preview of the image to share")
                .accessibilityIdentifier("competition.result.share")
            }
        }
    }

    @ViewBuilder
    private var rematchControl: some View {
        if competition.isPractice {
            if let challengeSomeone {
                Button("Challenge Someone", action: challengeSomeone)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("competition.practice.challenge")
            }
        } else {
            rematchStateControl
        }
    }

    private var rematchStage: CompetitionRematchStage { CompetitionRematchStage(rematch) }

    private var rematchStateControl: some View {
        ZStack {
            rematchStateContent
                .transition(Motion.appear)
        }
        .clipped()
    }

    @ViewBuilder
    private var rematchStateContent: some View {
        switch rematch {
        case .available, .sending:
            let isSending = rematch == .sending
            SleepCheckedButton(countsSleep: competition.isSleepMatch, anyway: "Rematch Anyway") {
                send(.rematchTapped(competition.id))
            } label: {
                BusyLabel("Rematch \(opponentName)", isBusy: isSending)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSending)
            .accessibilityValue(isSending ? "Sending" : "")
            .accessibilityIdentifier("competition.rematch.create")

        case let .sent(challengeID, expiresAt, link):
            sentRow(challengeID: challengeID, expiresAt: expiresAt, link: link)

        case let .received(challenge):
            let text = competitionReceivedRematchText(challenge, locale: locale, timeZone: timeZone)
            rematchRow(
                title: text.title,
                detail: text.detail,
                hint: "Opens the challenge",
                identifier: "competition.rematch.received"
            ) {
                openCompetition(challenge.id)
            }

        case let .next(child):
            let text = nextRowText(child)
            rematchRow(
                title: text.title,
                detail: text.detail,
                hint: "Opens the match",
                identifier: "competition.rematch.next"
            ) {
                openCompetition(child.id)
            }

        case let .alreadyChallenged(challenge):
            VStack(alignment: .leading, spacing: 10) {
                Text("You already challenged \(opponentName).")
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Challenge") { openCompetition(challenge.id) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("competition.rematch.open-existing")
            }

        case let .inMatch(match):
            VStack(alignment: .leading, spacing: 10) {
                Text("You’re already in a match with \(opponentName).")
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("View Match") { openCompetition(match.id) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("competition.rematch.view-match")
            }

        case let .challengedYou(challenge):
            VStack(alignment: .leading, spacing: 10) {
                Text("\(opponentName) already challenged you.")
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Review Challenge") { openCompetition(challenge.id) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("competition.rematch.review")
            }

        case let .failed(failure):
            VStack(alignment: .leading, spacing: 10) {
                Text(competitionInviteFailureText(failure, opponentName: opponentName))
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("competition.rematch.error")
                if failure != .recipientGone, failure != .unavailable {
                    Button("Try Again") {
                        send(.rematchTapped(competition.id))
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("competition.rematch.retry")
                }
            }
        }
    }

    @ViewBuilder
    private func sentRow(
        challengeID: CompetitionID,
        expiresAt: Date?,
        link: CompetitionFeature.InviteLinkState?
    ) -> some View {
        let isRemote = source == .remoteParticipants
        let detail: String? = isRemote
            ? "Waiting for \(opponentName)" + (expiresAt.map {
                " · expires \(competitionMomentText($0, now: competition.evaluatedAt, locale: locale, timeZone: timeZone))"
            } ?? "")
            : nil
        let row = rematchRow(
            title: isRemote ? "Rematch sent" : "Rematch ready",
            detail: detail,
            hint: "Opens the challenge",
            identifier: "competition.rematch.sent"
        ) {
            openCompetition(challengeID)
        }
        Group {
            if isRemote, link != .notOnThisPhone {
                let share = ZStack {
                    rematchShare(challengeID: challengeID, link: link)
                        .transition(Motion.appear)
                }
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        row
                        share
                    }
                } else {
                    HStack(spacing: 10) {
                        row
                        share.fixedSize()
                    }
                }
            } else {
                row
            }
        }
        .task(id: challengeID) {
            if isRemote, link == nil {
                send(.inviteLinkNeeded(challengeID))
            }
        }
    }

    @ViewBuilder
    private func rematchShare(
        challengeID: CompetitionID,
        link: CompetitionFeature.InviteLinkState?
    ) -> some View {
        switch link {
        case let .ready(shareLink, _)?:
            ShareLink(
                item: competitionShareMessage(
                    senderName: competition.ownerDisplayName,
                    link: shareLink
                ),
                subject: Text("Join my HealthComp match")
            ) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityHint(
                "Opens the system share sheet. The private link is not read aloud."
            )
            .accessibilityIdentifier("competition.rematch.share")

        case .failed?:
            Button("Try Again") { send(.inviteLinkNeeded(challengeID)) }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("competition.rematch.share-retry")

        case nil, .loading?, .notOnThisPhone?:
            Button {} label: {
                Label {
                    Text("Share")
                } icon: {
                    Image(systemName: "square.and.arrow.up")
                        .hidden()
                        .overlay { ProgressView().waitingFade() }
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(true)
            .accessibilityValue("Loading")
            .accessibilityIdentifier("competition.rematch.share")
        }
    }

    private func rematchRow(
        title: String,
        detail: String?,
        hint: String,
        identifier: String,
        open: @escaping () -> Void
    ) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    if let detail {
                        DotText(detail)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                DisclosureChevron()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionRowButtonStyle())
        .themePanel(cornerRadius: Theme.insetRadius)
        .clipShape(RoundedRectangle(cornerRadius: Theme.insetRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [title, detail?.replacing(" · ", with: ", ")]
                .compactMap { $0 }
                .joined(separator: ". ")
        )
        .accessibilityHint(hint)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }

    private func nextRowText(
        _ child: LocalCompetitionPresentation
    ) -> (title: String, detail: String?) {
        if case .scheduled = child.lifecycle,
           let schedule = child.acceptedConfiguration?.schedule {
            return (
                "Rematch starts \(weekdayText(schedule.startDay, locale: locale))",
                competitionScheduleDateRangeText(
                    schedule,
                    now: child.evaluatedAt,
                    locale: locale
                )
            )
        }
        return (
            "Rematch",
            competitionStatusText(child, style: .row, locale: locale, timeZone: timeZone).line
        )
    }

    private func rematchAnnouncement(
        _ state: CompetitionFeature.CompetitionRematchState
    ) -> String? {
        switch state {
        case .sent:
            source == .remoteParticipants ? "Rematch sent" : "Rematch ready"
        case let .failed(failure):
            competitionInviteFailureText(failure, opponentName: opponentName)
        case .available, .sending, .received, .next, .alreadyChallenged, .inMatch, .challengedYou:
            nil
        }
    }

    private var dataControl: CompetitionResultDataControl {
        competitionResultDataControl(source: source, isArchived: isArchived)
    }

    private var hasMenuActions: Bool {
        !competition.isPractice && (dataControl != .preservedHistory || muteButton != nil)
    }

    @ViewBuilder
    private var menuActions: some View {
        switch dataControl {
        case .archive:
            Button {
                send(.archiveTapped(competition.id))
            } label: {
                Label("Archive", systemImage: "archivebox")
            }
            .disabled(isCommandInFlight)

        case .deleteLocalData:
            Button(role: .destructive) {
                isDeleteConfirmationPresented = true
            } label: {
                Label("Delete Local Data", systemImage: "trash")
            }
            .disabled(isCommandInFlight)

        case .preservedHistory:
            EmptyView()
        }

        if let muteButton {
            muteButton
        }
    }

    private var outcome: CompetitionOutcome { competitionResultOutcome(competition) }

    private var resultTitle: String {
        competitionResultTitle(
            outcome: outcome,
            opponentDisplayName: competition.opponentDisplayName
        )
    }

    private var headline: String {
        competitionResultHeadline(
            outcome: outcome,
            opponentDisplayName: competition.opponentDisplayName
        )
    }

    private var isArchived: Bool {
        if case .archived = competition.lifecycle { return true }
        return false
    }

    private var isBestAvailableResult: Bool {
        competition.terminalResult?.basis == .bestAvailable
    }
}

enum CompetitionResultDataControl: Equatable {
    case archive
    case deleteLocalData
    case preservedHistory
}

func competitionResultDataControl(
    source: CompetitionPublicationSource,
    isArchived: Bool
) -> CompetitionResultDataControl {
    guard isArchived else { return .archive }
    return source == .remoteParticipants ? .preservedHistory : .deleteLocalData
}

func competitionResultOutcome(_ competition: LocalCompetitionPresentation) -> CompetitionOutcome {
    competition.terminalResult?.outcome ?? {
        if competition.userPoints > competition.opponentPoints { return .win }
        if competition.userPoints < competition.opponentPoints { return .loss }
        return .tie
    }()
}

func competitionResultTitle(
    outcome: CompetitionOutcome,
    opponentDisplayName: String
) -> String {
    switch outcome {
    case .win: "You beat \(opponentDisplayName)"
    case .loss: "\(opponentDisplayName) won"
    case .tie: "All square with \(opponentDisplayName)"
    }
}

func competitionResultHeadline(
    outcome: CompetitionOutcome,
    opponentDisplayName: String
) -> String {
    let title = competitionResultTitle(outcome: outcome, opponentDisplayName: opponentDisplayName)
    guard title.count > 44, let first = opponentDisplayName.split(separator: " ").first else { return title }
    return competitionResultTitle(outcome: outcome, opponentDisplayName: String(first))
}

func competitionRingSplit(
    _ days: [LocalCompetitionDayPresentation]
) -> (you: [Double], them: [Double])? {
    var you = [0.0, 0, 0]
    var them = [0.0, 0, 0]
    var counted = false
    for day in days {
        if day.ownerAcceptedPoints != nil {
            guard let rings = day.ownerRingPoints else { return nil }
            you = zip(you, rings).map(+)
        }
        if day.opponentRevealedPoints != nil {
            guard let rings = day.opponentRingPoints else { return nil }
            them = zip(them, rings).map(+)
        }
        counted = counted || (day.ownerAcceptedPoints != nil && day.opponentRevealedPoints != nil)
    }
    return counted ? (you, them) : nil
}

func competitionPersonalBestText(
    for competition: LocalCompetitionPresentation,
    in competitions: [LocalCompetitionPresentation],
    locale: Locale = .current
) -> String? {
    guard competition.metrics.isDefaultRings,
          let result = competition.terminalResult, result.outcome != .win
    else { return nil }
    func bounds(_ week: LocalCompetitionPresentation) -> (start: Date, end: Date)? {
        week.acceptedConfiguration.flatMap { competitionScheduleBoundaries($0.schedule) }
    }
    let weeks = competitionHistoryWeeks(competitions).filter(\.metrics.isDefaultRings)
    guard let index = weeks.firstIndex(where: { $0.id == competition.id }),
          let start = bounds(competition)?.start
    else { return nil }
    let past = weeks[(index + 1)...]
        .filter { bounds($0).map { $0.end <= start } ?? false }
        .prefix(4)
        .compactMap(\.terminalResult?.userPoints)
    guard past.count >= 3 else { return nil }
    let above = (result.userPoints - past.reduce(0, +) / Double(past.count)).rounded()
    guard above >= 1 else { return nil }
    let amount = "\(competitionPointsText(above, locale: locale)) \(above == 1 ? "point" : "points")"
    if past.allSatisfy({ result.userPoints > $0 }) {
        return "Your best week of your last \(past.count + 1), \(amount) above your average"
    }
    return "\(amount) above your average week"
}

struct CompetitionHeadline: Equatable {
    enum Kind: Equatable { case tookBelt, personalBest, allThreeRings, titleDefense, lead }
    let kind: Kind
    let text: String
    let holder: CompetitionBeltHolder?

    var isBelt: Bool { kind == .tookBelt || kind == .titleDefense }
}

func competitionHeadline(
    belt: CompetitionRecapBelt?,
    personalBest: String?,
    days: [LocalCompetitionDayPresentation],
    opponentName: String?
) -> CompetitionHeadline? {
    let beltLine = belt.map { belt -> CompetitionHeadline in
        let kind: CompetitionHeadline.Kind = switch belt {
        case .youTook, .theyTook: .tookBelt
        case .youDefended, .theyDefended: .titleDefense
        }
        return CompetitionHeadline(
            kind: kind,
            text: competitionRecapBeltText(belt, opponentName: opponentName),
            holder: belt.isYours ? .you : .them
        )
    }
    if let beltLine, beltLine.kind == .tookBelt { return beltLine }
    if let personalBest {
        return CompetitionHeadline(kind: .personalBest, text: personalBest, holder: .you)
    }
    if let split = competitionRingSplit(days),
       days.first?.metrics.isDefaultRings ?? true,
       (0..<3).allSatisfy({ split.you[$0] > split.them[$0] }) {
        return CompetitionHeadline(kind: .allThreeRings, text: "Took all three rings", holder: .you)
    }
    if let beltLine { return beltLine }
    guard let lead = competitionLeadLine(days, currentDayOrdinal: nil) else { return nil }
    let after = lead.margins.dropFirst()
    switch lead.changes.count {
    case 1:
        return CompetitionHeadline(kind: .lead, text: "The lead changed hands once", holder: nil)
    case 2:
        return CompetitionHeadline(kind: .lead, text: "The lead changed hands twice", holder: nil)
    case 3...:
        return CompetitionHeadline(
            kind: .lead, text: "The lead changed hands \(lead.changes.count) times", holder: nil
        )
    default:
        if after.allSatisfy({ $0 > 0 }) {
            return CompetitionHeadline(kind: .lead, text: "You led after every day", holder: .you)
        }
        if after.allSatisfy({ $0 < 0 }) {
            return CompetitionHeadline(
                kind: .lead, text: "\(opponentName ?? "They") led after every day", holder: .them
            )
        }
    }
    return nil
}

func competitionDaysSummaryText(_ days: [LocalCompetitionDayPresentation]) -> String? {
    let outcomes = days.map { competitionDayOutcome($0, currentDayOrdinal: nil) }
    let parts = [("won", CompetitionDayOutcome.won), ("lost", .lost), ("tied", .tied)]
        .map { verb, outcome in (verb, outcomes.filter { $0 == outcome }.count) }
        .filter { $0.1 > 0 }
    guard let first = parts.first else { return nil }
    let rest = parts.dropFirst().map { "\($0.1) \($0.0)" }
    return (["\(first.1) \(first.1 == 1 ? "day" : "days") \(first.0)"] + rest)
        .joined(separator: ", ")
}

extension View {
    func verdictBeat(_ step: Int, shown: Bool, moves: Bool = true) -> some View {
        opacity(shown ? 1 : 0)
            .animation(moves ? Motion.beat(step) : nil, value: shown)
    }
}

struct CompetitionWinBurst: View {
    private struct Shard {
        let angle = Double.random(in: 0...(2 * .pi))
        let speed = Double.random(in: 150...440)
        let size = CGFloat.random(in: 6...12)
        let turn = Double.random(in: -300...300)
        let tumble = Double.random(in: 5...13)
        let life = Double.random(in: 1.3...2.3)
        let shade = Int.random(in: 0..<3)
    }

    private static let duration = 2.4
    private static let shades = [Theme.youFill, Theme.spotlight, Color(hex: 0xC97E00)]
    @State private var shards = (0..<84).map { _ in Shard() }
    @State private var start = Date.now
    @State private var isDone = false

    var body: some View {
        TimelineView(.animation(paused: isDone)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                for shard in shards {
                    let progress = elapsed / shard.life
                    guard progress > 0, progress < 1 else { continue }
                    let reach = 60 + shard.speed * (1 - pow(1 - progress, 3)) * 0.72
                    let face = cos(elapsed * shard.tumble + shard.angle)
                    var drawing = context
                    drawing.opacity = min(1, (1 - progress) * 2.6) * (0.55 + 0.45 * abs(face))
                    drawing.translateBy(
                        x: size.width / 2 + cos(shard.angle) * reach,
                        y: size.height / 2 + sin(shard.angle) * reach + 230 * progress * progress
                    )
                    drawing.rotate(by: .degrees(shard.turn * progress))
                    drawing.scaleBy(x: 1, y: max(abs(face), 0.12))
                    let box = CGRect(
                        x: -shard.size / 2, y: -shard.size * 0.8,
                        width: shard.size, height: shard.size * 1.6
                    )
                    drawing.fill(SlantedBar().path(in: box), with: .color(Self.shades[shard.shade]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .seconds(Self.duration))
            isDone = true
        }
    }
}

enum CompetitionRematchStage: Equatable {
    case available, sending
    case sent(expiryKnown: Bool, link: CompetitionFeature.InviteLinkState?)
    case received, next, alreadyChallenged, challengedYou, inMatch
    case failed(CompetitionFeature.InviteCreationFailure)

    init(_ state: CompetitionFeature.CompetitionRematchState) {
        switch state {
        case .available: self = .available
        case .sending: self = .sending
        case let .sent(_, expiresAt, link):
            self = .sent(expiryKnown: expiresAt != nil, link: link)
        case .received: self = .received
        case .next: self = .next
        case .alreadyChallenged: self = .alreadyChallenged
        case .challengedYou: self = .challengedYou
        case .inMatch: self = .inMatch
        case let .failed(failure): self = .failed(failure)
        }
    }
}

extension CompetitionMotionSeen {
    enum Moment: String {
        case verdict
        case judges
        case belt
        case versus
    }

    func hasSeen(_ moment: Moment, _ id: CompetitionID) -> Bool {
        weekDrawn[Self.mark(moment, id)] != nil
    }

    func marking(_ moment: Moment, _ id: CompetitionID) -> Self {
        var marked = self
        marked.weekDrawn[Self.mark(moment, id)] = 1
        return marked
    }

    private static func mark(_ moment: Moment, _ id: CompetitionID) -> String {
        "\(moment.rawValue):\(id.rawValue.uuidString.lowercased())"
    }
}

func competitionReceivedRematchText(
    _ challenge: LocalCompetitionPresentation,
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> (title: String, detail: String?) {
    (
        "\(challenge.opponentDisplayName) sent a rematch",
        challenge.pendingExpiresAt.map {
            "Expires \(competitionMomentText($0, now: challenge.evaluatedAt, locale: locale, timeZone: timeZone))"
        }
    )
}
