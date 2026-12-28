import CompetitionCore
import SwiftUI

struct CompetitionSegments<Selection: Hashable>: View {
    @Binding var selection: Selection
    let options: [(value: Selection, title: String)]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var thumb

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Theme.ink : Theme.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 19, style: .continuous)
                                    .fill(Theme.segment)
                                    .shadow(color: .black.opacity(0.10), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Rectangle().inset(by: -3))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .moving(Motion.settle, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct CompetitionDetailView: View {
    let competition: LocalCompetitionPresentation
    let source: CompetitionPublicationSource
    var muteButton: CompetitionMuteButton?
    var issue: CompetitionRowIssue? = nil
    var retry: (() async -> Void)? = nil
    var refresh: (@Sendable () async -> Void)?
    var cancelMatch: CompetitionCancelMatch? = nil
    var nudge: CompetitionNudge? = nil
    var reactions: CompetitionReactionControl? = nil
    var endPractice: (() -> Void)? = nil
    var reportPhoto: CompetitionReportPhoto? = nil
    var recordLink: CompetitionRecordLink? = nil
    var replayIntro: (() -> Void)? = nil
    var initialSelectedDayOrdinal: Int? = nil
    var belt: CompetitionBelt? = nil

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var selectedDayOrdinal: Int? = nil
    @State private var reactedDay: Int?
    @State private var hourlyPace: [Double] = []
    @State private var drawer: Drawer? = nil
    @State private var showsCancelConfirmation = false
    @AppStorage(CompetitionReactionsSeen.storageKey)
    private var reactionsSeen = CompetitionReactionsSeen()
    @AppStorage(CompetitionMotionSeen.storageKey)
    private var motionSeen = CompetitionMotionSeen()
    @State private var weekShown = false
    @State private var leadShown = false
    @State private var leadWaits = false
    @State private var showsEndPracticeConfirmation = false
    @State private var showsReportPhotoConfirmation = false
    @Environment(\.profilePhotos) private var photos
#if DEBUG
    @Environment(\.practiceLabAdvanceDay) private var practiceLabAdvanceDay
#endif

    private static let dayCardID = "competition.dayCard"

    private enum Drawer: Identifiable, Hashable {
        case activitySync
        case rules
        case night(Int)
        case activity(Int)

        var id: Self { self }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let issue {
                        CompetitionIssueLine(issue: issue, retry: retry, id: competition.id)
                            .padding(.horizontal, 4)
                            .transition(Motion.appear)
                    }

                    muteButton?.failureNote
                        .padding(.horizontal, 4)
                        .transition(Motion.appear)

                    SleepSetupNotice(countsSleep: competition.isSleepMatch)

                    stage

                    underStage

                    latestReaction(proxy: scrollProxy)

                    tallyPanel

                    if competitionShouldShowScores(competition.lifecycle) {
                        Group {
                            if let takes = shownTakes {
                                CompetitionWhatItTakesPanel(takes: takes)
                            }
                            dayCard
                                .id(Self.dayCardID)
                            if let ordinal = resolvedSelectedOrdinal, let reactions {
                                dayReactions(ordinal, control: reactions)
                            }
                            weekCard(proxy: scrollProxy)
                            leadCard
                        }
                        .transition(Motion.appear)
                    } else {
                        rulesCard
                            .transition(Motion.appear)
                    }
                }
                .moving(Motion.settle, value: layoutKey)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .pageEdge()
            .refreshable(refresh)
            .onAppear {
                if let initial = initialSelectedDayOrdinal,
                   competition.days.contains(where: { $0.ordinal == initial && $0.ownerLatestAvailability != .notYetOccurred }) {
                    scrollToDay(proxy: scrollProxy)
                }
            }
            .onChange(of: initialSelectedDayOrdinal) { _, newValue in
                if let newValue {
                    selectAndScroll(to: newValue, proxy: scrollProxy)
                }
            }
        }
        .task(id: selectedDay?.day) {
            await loadHourlyPace(for: selectedDay)
        }
        .onChange(of: competition.id) { _, _ in
            selectedDayOrdinal = nil
        }
        .onChange(of: competition.currentDayOrdinal) { old, _ in
            if selectedDayOrdinal == old {
                selectedDayOrdinal = nil
            }
        }
        .onDisappear { reactionsSeen = reactionsSeen.marking(competition) }
        .competitionReactionRain(
            incoming: reactions == nil ? nil : competitionReactionRainBatch(
                [competition], seen: reactionsSeen, motionSeen: motionSeen
            ),
            rained: { motionSeen = motionSeen.raining([competition]) }
        )
        .background(Theme.ground)
        .navigationTitle(competition.opponentDisplayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let recordLink {
                        Button(action: recordLink.open) {
                            Label(recordLink.title, systemImage: "chart.bar")
                        }
                        .accessibilityLabel(recordLink.accessibilityLabel)
                        .accessibilityIdentifier("competition.record-link")
                    }
                    if let replayIntro {
                        Button(action: replayIntro) {
                            Label("Replay Intro", systemImage: "arrow.counterclockwise")
                        }
                        .accessibilityIdentifier("competition.versus.replay")
                    }
                    if let muteButton {
                        muteButton
                    }
                    reportPhotoItem
                    Button {
                        drawer = .activitySync
                    } label: {
                        Label(
                            "Sync Status",
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                    }
                    Button {
                        drawer = .rules
                    } label: {
                        Label("How Scoring Works", systemImage: "list.bullet")
                    }
                    if let cancelMatch, case .scheduled = competition.lifecycle {
                        Button(role: .destructive) {
                            showsCancelConfirmation = true
                        } label: {
                            Label("Cancel Match", systemImage: "xmark.circle")
                        }
                        .disabled(cancelMatch.isInFlight)
                        .accessibilityIdentifier("competition.match.cancel")
                    }
#if DEBUG
                    if let practiceLabAdvanceDay, competition.isPractice, isLive {
                        Button {
                            practiceLabAdvanceDay()
                        } label: {
                            Label("Next Day (Test Lab)", systemImage: "forward.fill")
                        }
                        .accessibilityIdentifier("competition.practice.nextDay")
                    }
#endif
                    if endPractice != nil {
                        Button(role: .destructive) {
                            showsEndPracticeConfirmation = true
                        } label: {
                            Label("End Practice", systemImage: "xmark.circle")
                        }
                        .accessibilityIdentifier("competition.practice.end")
                    }
                } label: {
                    CompetitionMoreLabel()
                }
                .accessibilityIdentifier("competition.more")
                .confirmationDialog(
                    "Cancel your match with \(competition.opponentDisplayName)?",
                    isPresented: $showsCancelConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Cancel Match", role: .destructive) { cancelMatch?.cancel() }
                    Button("Keep Match", role: .cancel) {}
                } message: {
                    Text("It hasn’t started yet. \(competition.opponentDisplayName) will be told.")
                }
                .confirmationDialog(
                    "Report \(competition.opponentDisplayName)’s photo?",
                    isPresented: $showsReportPhotoConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Report Photo", role: .destructive) { reportPhoto?.report() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("You won’t see \(competition.opponentDisplayName)’s photo again. We’ll review it. \(competition.opponentDisplayName) isn’t notified.")
                }
                .confirmationDialog(
                    "End this practice match?",
                    isPresented: $showsEndPracticeConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("End Practice", role: .destructive) { endPractice?() }
                    Button("Keep Going", role: .cancel) {}
                } message: {
                    Text("It’s removed from this iPhone.")
                }
            }
        }
        .onChange(of: reportPhoto?.isReported == true) { old, new in
            if !old, new {
                AccessibilityNotification.Announcement(
                    "Photo reported. You’ll see \(competition.opponentDisplayName)’s initial instead."
                ).post()
            }
        }
        .sheet(item: $drawer) { item in
            switch item {
            case .activitySync:
                activitySyncDrawer
            case let .activity(ordinal):
                if let day = competition.days.first(where: { $0.ordinal == ordinal }),
                   let panel = competitionRingPanel(day, locale: locale) {
                    CompetitionDrawer(
                        title: "Your activity",
                        subtitle: competitionDayText(day.day, now: competition.evaluatedAt, locale: locale)
                    ) {
                        CompetitionActivityDetail(panel: panel, hourlyPace: hourlyPace)
                    }
                }
            case let .night(ordinal):
                CompetitionNightDrawer(
                    competition: competition,
                    ordinal: ordinal
                )
            case .rules:
                CompetitionDrawer(title: "How scoring works") { rules }
            }
        }
    }

    @ViewBuilder
    private var reportPhotoItem: some View {
        if let reportPhoto {
            if reportPhoto.isReported {
                Button {} label: {
                    Label("Photo Reported", systemImage: "checkmark.circle")
                }
                .disabled(true)
                .accessibilityIdentifier("competition.match.report-photo")
            } else if photos.photo(competition.opponentProfileID) != nil {
                Button {
                    showsReportPhotoConfirmation = true
                } label: {
                    Label(
                        "Report \(competition.opponentDisplayName)’s Photo",
                        systemImage: "exclamationmark.bubble"
                    )
                }
                .disabled(reportPhoto.isInFlight)
                .accessibilityIdentifier("competition.match.report-photo")
            }
        }
    }

    private struct LayoutKey: Equatable {
        let hasIssue: Bool
        let muteFailure: CompetitionMuteFailure?
        let cancelFailed: Bool
        let showsScores: Bool
        let isProvisional: Bool
        let nudge: CompetitionNudgeDisplay?
        let tally: String?
        let takes: String?
        let reaction: Date?
        let hasRings: Bool?
        let availability: LocalCompetitionOwnerAvailability?
        let reactionFailed: Bool
    }

    private var layoutKey: LayoutKey {
        LayoutKey(
            hasIssue: issue != nil,
            muteFailure: muteButton?.failure,
            cancelFailed: cancelMatch?.failed == true,
            showsScores: competitionShouldShowScores(competition.lifecycle),
            isProvisional: scoresAreProvisional,
            nudge: nudgeDisplay,
            tally: tallyCopy?.headline,
            takes: shownTakes?.headline,
            reaction: competitionUnseenReaction(competition, seen: reactionsSeen)?.updatedAt,
            hasRings: selectedDay.map { competitionRingPanel($0, locale: locale) != nil },
            availability: selectedDay?.ownerLatestAvailability,
            reactionFailed: resolvedSelectedOrdinal.map { reactions?.failed.contains(.day($0)) == true } ?? false
        )
    }

    private var leadSide: CompetitionLeadSide? {
        guard competitionShouldShowScores(competition.lifecycle) else { return nil }
        return competitionLeadSide(
            userPoints: competition.userPoints, opponentPoints: competition.opponentPoints
        )
    }

    private var stage: some View {
        CompetitionScoreStage(
            competition: competition,
            belt: belt,
            reaction: reactions == nil
                ? nil : competitionUnseenReaction(competition, seen: reactionsSeen),
            isMuted: muteButton?.isMuted == true,
            isProvisional: scoresAreProvisional,
            showsBeltLine: true,
            opensProfiles: true,
            daySelection: CompetitionDaySelection(
                ordinal: resolvedSelectedOrdinal,
                label: {
                    competitionDayAccessibilityLabel(
                        $0,
                        currentDayOrdinal: competition.currentDayOrdinal,
                        opponentName: competition.opponentDisplayName,
                        now: competition.evaluatedAt,
                        locale: locale
                    )
                },
                select: { selectedDayOrdinal = $0 }
            )
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: leadSide) { old, new in
            old != nil && new == .you && old != .you
        }
        .onChange(of: leadSide) { old, new in
            if old != nil, new == .you, old != .you { Sounds.play(.ahead) }
        }
    }

    @ViewBuilder
    private var underStage: some View {
        let freshness = competitionShouldShowScores(competition.lifecycle)
            ? competitionFreshnessText(competition, locale: locale, timeZone: timeZone) : nil
        let showsNudge = isLive && !areRingsPausedToday && nudgeDisplay != nil
        if freshness != nil || showsNudge || cancelMatch?.failed == true {
            VStack(spacing: 10) {
                if let freshness {
                    Text(freshness)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("competition.updated")
                }
                if showsNudge { nudgeControl(alignment: .center) }
                if cancelMatch?.failed == true {
                    Text("Couldn’t cancel the match. It may have already started.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("competition.cancel.error")
                        .transition(Motion.appear)
                }
            }
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .center)
            .frame(maxWidth: .infinity, alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .center)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .transition(Motion.appear)
        }
    }

    private var isLive: Bool {
        switch competition.lifecycle {
        case .active, .endsToday: true
        default: false
        }
    }

    private var shownTakes: CompetitionWhatItTakes? {
        resolvedSelectedOrdinal == competition.currentDayOrdinal
            ? competitionWhatItTakes(competition, locale: locale) : nil
    }

    private var rules: some View {
        CompetitionRulesCard(
            source: source,
            opponentName: competition.opponentDisplayName,
            weekText: competition.acceptedConfiguration.flatMap {
                competitionScheduleDateRangeText(
                    $0.schedule, now: competition.evaluatedAt, locale: locale
                )
            },
            metrics: competition.metrics
        )
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("How scoring works")
                .padding(.horizontal, 4)
            rules
        }
        .padding(.top, 16)
    }

    @ViewBuilder
    private func latestReaction(proxy: ScrollViewProxy) -> some View {
        if reactions != nil,
           let unseen = competitionUnseenReaction(competition, seen: reactionsSeen),
           let day = unseen.target.dayOrdinal, day != resolvedSelectedOrdinal {
            Button { selectAndScroll(to: day, proxy: proxy) } label: {
                HStack(spacing: 8) {
                    CompetitionReactionLine(
                        reaction: unseen,
                        opponentName: competition.opponentDisplayName
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    DisclosureChevron()
                }
                .padding(.horizontal, Theme.cardInset)
                .padding(.vertical, 12)
                .frame(minHeight: 56)
                .themePanel()
                .contentShape(Rectangle())
            }
            .buttonStyle(CompetitionPressButtonStyle())
            .accessibilityLabel(
                competitionReactionAccessibilityText(
                    unseen,
                    opponentName: competition.opponentDisplayName
                )
            )
            .accessibilityHint("Selects Day \(day)")
            .accessibilityIdentifier("competition.reaction.latest")
            .transition(Motion.appear)
        }
    }

    private func selectAndScroll(to ordinal: Int, proxy: ScrollViewProxy) {
        guard competition.days.contains(where: {
            $0.ordinal == ordinal && $0.ownerLatestAvailability != .notYetOccurred
        }) else { return }
        selectedDayOrdinal = ordinal
        scrollToDay(proxy: proxy)
    }

    private func scrollToDay(proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo(Self.dayCardID, anchor: .top)
        } else {
            withAnimation(Motion.scroll) {
                proxy.scrollTo(Self.dayCardID, anchor: .top)
            }
        }
    }

    private func loadHourlyPace(for day: LocalCompetitionDayPresentation?) async {
        guard let day, day.metrics.includesActivityRings else {
            hourlyPace = []
            return
        }
        let loaded = await HealthKitProvider.readLocalHourlyPace(for: day.day, timeZone: timeZone)
        if !loaded.isEmpty {
            hourlyPace = loaded
            return
        }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--multi-user-competition-test-lab"),
           let points = day.ownerAcceptedPoints, points > 0 {
            hourlyPace = CompetitionHourlyMove.testLabCurve(for: day.day)
            return
        }
#endif
        hourlyPace = []
    }

    @ViewBuilder
    private var tallyPanel: some View {
        if let copy = tallyCopy {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(copy.headline)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(copy.body)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("competition.tally")
                nudgeControl(alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .themePanel()
            .transition(Motion.appear)
        }
    }

    private var tallyCopy: CompetitionTallyCopy? {
        competition.tally.map {
            competitionTallyCopy(
                $0,
                opponentDisplayName: competition.opponentDisplayName,
                now: competition.evaluatedAt,
                locale: locale,
                timeZone: timeZone
            )
        }
    }

    private var areRingsPausedToday: Bool {
        guard let day = activityDay, let panel = competitionRingPanel(day, locale: locale) else {
            return false
        }
        return panel.isPaused
    }

    @ViewBuilder
    private func nudgeControl(alignment: HorizontalAlignment) -> some View {
        if let nudge, let display = nudgeDisplay {
            CompetitionNudgeControl(
                display: display,
                name: competition.opponentDisplayName,
                alignment: alignment,
                send: nudge.send
            )
            .transition(Motion.appear)
        }
    }

    private var nudgeDisplay: CompetitionNudgeDisplay? {
        nudge.flatMap {
            competitionNudgeDisplay(
                $0.status, competition: competition, locale: locale, timeZone: timeZone
            )
        }
    }

    private var leadGrows: Bool {
        !leadShown && !reduceMotion && !voiceOver && (leadWaits || motionSeen.weekGained(competition))
    }

    private var weekGrows: Bool {
        !weekShown && !reduceMotion && !voiceOver && motionSeen.weekGained(competition)
    }

    @ViewBuilder
    private var dayCard: some View {
        if let day = selectedDay {
            CompetitionDayCard(
                competition: competition,
                day: day,
                openNight: competition.isSleepMatch ? { drawer = .night(day.ordinal) } : nil,
                openActivity: { drawer = .activity(day.ordinal) }
            )
        } else {
            CompetitionNotice(symbol: "clock.fill", title: "Activity appears when Day 1 begins.")
                .padding(4)
                .themePanel()
        }
    }

    private var finishedDays: [LocalCompetitionDayPresentation] {
        competition.days.filter {
            $0.ownerLatestAvailability != .notYetOccurred
                && $0.ordinal < competition.currentDayOrdinal ?? .max
        }
    }

    @ViewBuilder
    private func weekCard(proxy: ScrollViewProxy) -> some View {
        let days = finishedDays
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
                SectionLabel("This week", detail: daysWonText(days))
                CompetitionWeekList(
                    days: days,
                    currentDayOrdinal: competition.currentDayOrdinal,
                    now: competition.evaluatedAt,
                    opponentName: competition.opponentDisplayName,
                    isGrown: !weekGrows,
                    selectDay: { selectAndScroll(to: $0.ordinal, proxy: proxy) },
                    reactions: weekReactions
                )
                if weekReactionFailed {
                    CompetitionReactionError(identifier: "competition.week.react.error")
                        .transition(Motion.appear)
                }
            }
            .moving(Motion.settle, value: weekReactionFailed)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
            .onReachingView {
                if weekGrows {
                    leadWaits = true
                    motionSeen = motionSeen.drawingWeek(competition)
                }
                weekShown = true
            }
        }
    }

    private func daysWonText(_ days: [LocalCompetitionDayPresentation]) -> String {
        let won = days.filter {
            competitionDayOutcome($0, currentDayOrdinal: competition.currentDayOrdinal) == .won
        }.count
        return "You won \(won) of \(days.count)"
    }

    @ViewBuilder
    private var leadCard: some View {
        if let lead = competitionLeadLine(
            competition.days, currentDayOrdinal: competition.currentDayOrdinal
        ), lead.margins.count > 2 {
            VStack(alignment: .leading, spacing: 14) {
                SectionLabel("Lead after each day", detail: competitionLeadChangesText(lead))
                CompetitionLeadLineView(
                    line: lead,
                    days: competition.days,
                    currentDayOrdinal: competition.currentDayOrdinal,
                    opponentName: competition.opponentDisplayName,
                    you: PersonAvatar(name: competition.ownerDisplayName, size: 26, isYou: true),
                    them: PersonAvatar(
                        name: competition.opponentDisplayName,
                        photo: competition.opponentProfileID,
                        size: 26,
                        isBot: competition.isPractice
                    ),
                    isDrawn: !leadGrows
                )
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
            .onReachingView { leadShown = true }
        }
    }

    private var weekReactions: CompetitionDayReactions? {
        guard let reactions, allowsDayReactions else { return nil }
        return CompetitionDayReactions(
            sent: { reactions.selection(.day($0), in: competition) },
            react: { ordinal, kind in
                reactedDay = ordinal
                reactions.react(.day(ordinal), kind)
                if let day = competition.days.first(where: { $0.ordinal == ordinal }) {
                    AccessibilityNotification.Announcement(
                        "\(kind.spokenName). You reacted to \(competition.opponentDisplayName)’s \(weekdayName(day.day, locale: locale))"
                    ).post()
                }
            }
        )
    }

    private var weekReactionFailed: Bool {
        guard let reactedDay, reactedDay != resolvedSelectedOrdinal else { return false }
        return reactions?.failed.contains(.day(reactedDay)) == true
    }

    private var allowsDayReactions: Bool {
        switch competition.lifecycle {
        case .active, .endsToday, .tallying: competitionCanReact(competition)
        default: false
        }
    }

    @ViewBuilder
    private func dayReactions(
        _ ordinal: Int,
        control: CompetitionReactionControl
    ) -> some View {
        let name = competition.opponentDisplayName
        let received = competition.receivedReaction(.day(ordinal))
        let canReact = allowsDayReactions
        if received != nil || canReact {
            VStack(alignment: .leading, spacing: 16) {
                if canReact {
                    SectionLabel("React to \(name)’s day")
                    control.picker(.day(ordinal), in: competition)
                }
                if let received {
                    CompetitionReactionLine(
                        reaction: received,
                        opponentName: name,
                        id: "competition.reaction.received"
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .themePanel()
        }
    }

    private var activitySyncDrawer: some View {
        CompetitionDrawer(title: "Sync status") {
            VStack(alignment: .leading, spacing: 8) {
                if competition.hasPendingRingUpload {
                    Text("Your rings were read on this iPhone. Some points are waiting to upload. HealthComp will retry automatically.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                }
                ForEach(
                    Array(
                        competitionRefreshTimelineText(
                            lastRefresh: competition.lastRefresh,
                            lastSuccessfulFullWindowRefreshAt: competition.lastSuccessfulFullWindowRefreshAt,
                            now: competition.evaluatedAt,
                            locale: locale,
                            timeZone: timeZone
                        ).enumerated()
                    ),
                    id: \.offset
                ) { offset, line in
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(
                            offset == 0
                                ? "competition.lastSync"
                                : "competition.lastSync.\(offset)"
                        )
                }
                if let updated = competition.opponentUpdatedAt {
                    Text("\(competition.opponentDisplayName)’s scores: updated \(competitionUpdatedText(updated, now: competition.evaluatedAt, locale: locale, timeZone: timeZone)).")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("competition.lastSync.opponent")
                }
            }
            .padding(Theme.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
        }
    }

    private var defaultSelectedOrdinal: Int? {
        if let initial = initialSelectedDayOrdinal,
           let day = competition.days.first(where: { $0.ordinal == initial }),
           day.ownerLatestAvailability != .notYetOccurred {
            return day.ordinal
        }
        return activityDay?.ordinal
    }

    private var resolvedSelectedOrdinal: Int? {
        if let selected = selectedDayOrdinal,
           let day = competition.days.first(where: { $0.ordinal == selected }),
           day.ownerLatestAvailability != .notYetOccurred {
            return day.ordinal
        }
        return defaultSelectedOrdinal
    }

    private var selectedDay: LocalCompetitionDayPresentation? {
        guard let ordinal = resolvedSelectedOrdinal else { return nil }
        return competition.days.first { $0.ordinal == ordinal }
    }

    private var todayDay: LocalCompetitionDayPresentation? {
        if let ordinal = competition.currentDayOrdinal {
            return competition.days.first { $0.ordinal == ordinal }
        }
        switch competition.lifecycle {
        case .tallying, .completed, .archived:
            return competition.days.first { $0.ordinal == 7 }
        default:
            return nil
        }
    }

    private var activityDay: LocalCompetitionDayPresentation? {
        todayDay ?? competition.days.last(where: {
            $0.ownerLatestAvailability != .notYetOccurred
        })
    }

    private var scoresAreProvisional: Bool {
        if case .tallying = competition.lifecycle { return true }
        return false
    }
}

extension View {
    @ViewBuilder
    func refreshable(_ action: (@Sendable () async -> Void)?) -> some View {
        if let action {
            refreshable(action: action)
        } else {
            self
        }
    }
}

enum CompetitionMuteFailure: Equatable, Sendable {
    case load
    case mute
    case unmute
}

struct CompetitionMuteButton: View {
    let opponentName: String
    let isMuted: Bool
    let isInFlight: Bool
    let failure: CompetitionMuteFailure?
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Label(
                isMuted ? "Unmute \(opponentName)" : "Mute \(opponentName)",
                systemImage: isMuted ? "bell.fill" : "bell.slash.fill"
            )
            Text("All your matches with \(opponentName)")
        }
        .disabled(isInFlight)
        .accessibilityIdentifier("competition.notifications.mute")
    }

    @ViewBuilder
    var failureNote: some View {
        if let failure {
            Label(
                competitionMuteFailureText(failure, opponentName: opponentName),
                systemImage: "exclamationmark.circle"
            )
            .font(.caption)
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(
                "competition.notifications.preference-error"
            )
        }
    }
}

func competitionMuteFailureText(
    _ failure: CompetitionMuteFailure,
    opponentName: String
) -> String {
    switch failure {
    case .load: "Couldn’t check whether \(opponentName) is muted."
    case .mute: "Couldn’t mute \(opponentName). Try again from the More menu."
    case .unmute: "Couldn’t unmute \(opponentName). Try again from the More menu."
    }
}

struct CompetitionReportPhoto {
    let isReported: Bool
    let isInFlight: Bool
    let report: () -> Void
}

struct CompetitionMoreLabel: View {
    var body: some View {
        if #available(iOS 26, *) {
            icon
        } else {
            icon
                .frame(width: 44, height: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
    }

    private var icon: some View {
        Image(systemName: "ellipsis")
            .foregroundStyle(Theme.ink)
            .accessibilityLabel("More")
    }
}

struct CompetitionDrawer<Content: View>: View {
    let title: String
    var subtitle: String?
    var detents: Set<PresentationDetent> = [.medium, .large]
    var fitsContent = false
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss
    @State private var headerHeight: CGFloat = 80
    @State private var contentHeight: CGFloat = 160

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            CompetitionDrawerCloseButton { dismiss() }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 20)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .pinnedHeader(height: $headerHeight) { header }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.ground)
        .presentationDetents(fitsContent ? [.height(headerHeight + contentHeight)] : detents)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.ground)
    }
}

struct CompetitionDrawerBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.footnote.weight(.bold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Theme.secondary)
                .frame(width: 30, height: 30)
                .background(Theme.control, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-7)
        .accessibilityLabel("Back")
    }
}

struct CompetitionDrawerCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.bold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Theme.secondary)
                .frame(width: 30, height: 30)
                .background(Theme.control, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-7)
        .accessibilityLabel("Close")
    }
}

struct CompetitionDrawerMoreLabel: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.footnote.weight(.bold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(Theme.secondary)
            .frame(width: 30, height: 30)
            .background(Theme.control, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .accessibilityLabel("More")
    }
}

struct CompetitionDrawerHeader<Trailing: View>: View {
    var title: String? = nil
    let back: () -> Void
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            CompetitionDrawerBackButton(action: back)
                .accessibilityIdentifier("competition.create.back")
            if let title {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
            } else {
                Spacer(minLength: 0)
            }
            trailing
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 14)
    }
}

func competitionMuteIdentity(
    _ competition: LocalCompetitionPresentation,
    authorization: CompetitionNotificationAuthorizationState?
) -> String? {
    guard authorization?.permitsNotifications == true,
          !competition.isPractice,
          !competition.opponentIdentity.hasSuffix(":pending")
    else {
        return nil
    }
    return competition.opponentIdentity
}

func competitionDayAccessibilityLabel(
    _ day: LocalCompetitionDayPresentation,
    currentDayOrdinal: Int? = nil,
    opponentName: String,
    now: Date = Date.now,
    locale: Locale = .current
) -> String {
    let date = competitionDayText(day.day, now: now, locale: locale)
    if day.ordinal == currentDayOrdinal {
        return "Day \(day.ordinal), Today, scores so far. \(competitionDayScoresAccessibilityText(day, opponentName: opponentName, locale: locale))"
    }
    if day.ownerLatestAvailability == .notYetOccurred {
        return "Day \(day.ordinal), \(date), upcoming."
    }
    return "Day \(day.ordinal), \(date), complete. \(competitionDayScoresAccessibilityText(day, opponentName: opponentName, locale: locale))"
}

private func competitionDayScoresAccessibilityText(
    _ day: LocalCompetitionDayPresentation,
    opponentName: String,
    locale: Locale
) -> String {
    let opponent = day.opponentRevealedPoints.map {
        competitionPointsAccessibilityText($0, locale: locale)
    } ?? (day.opponentReportedNoData ? "no data" : "not synced")
    return "You, \(competitionOwnerAccessibilityText(day, locale: locale)). \(opponentName), \(opponent)."
}

func competitionScheduleDateRangeText(
    _ schedule: CompetitionSchedule,
    now: Date = Date.now,
    locale: Locale = .current
) -> String? {
    guard let window = try? schedule.calendar.sevenDayWindow(
        startingOn: schedule.startDay
    ),
        let first = window.first,
        let last = window.last
    else {
        return nil
    }
    return competitionWeekText(first, last, now: now, locale: locale)
}

func competitionScheduleBoundaries(
    _ schedule: CompetitionSchedule
) -> (start: Date, end: Date)? {
    guard let days = try? schedule.calendar.sevenDayWindow(
        startingOn: schedule.startDay
    ),
        let first = days.first,
        let last = days.last,
        let firstDate = try? schedule.calendar.startOfDay(first),
        let dayAfterLast = try? schedule.calendar.day(after: last),
        let endDate = try? schedule.calendar.startOfDay(dayAfterLast)
    else {
        return nil
    }
    return (firstDate, endDate)
}

func competitionOwnerAccessibilityText(
    _ day: LocalCompetitionDayPresentation,
    locale: Locale = .current
) -> String {
    let points = competitionPointsAccessibilityText(day.ownerAcceptedPoints, locale: locale)
    switch day.ownerLatestAvailability {
    case .notYetOccurred:
        return "upcoming"
    case .notSyncedYet:
        return "not synced yet"
    case .observed:
        return day.ownerAcceptedPoints == nil ? "synced, no score yet" : points
    case .missing:
        return "missing activity data, \(points)"
    case let .unavailable(reason):
        return "\(competitionOwnerAvailabilityText(.unavailable(reason: reason), ordinal: day.ordinal).replacing(".", with: "")), \(points)"
    }
}

func competitionOwnerAvailabilityText(
    _ availability: LocalCompetitionOwnerAvailability,
    ordinal: Int
) -> String {
    switch availability {
    case .notYetOccurred: "Day \(ordinal) has not started yet"
    case .notSyncedYet: "Today hasn’t synced yet"
    case .observed: "Day \(ordinal) synced"
    case .missing: "Day \(ordinal) is missing activity data."
    case let .unavailable(reason):
        switch reason {
        case .sourceDataUnavailable:
            "Activity source is temporarily unavailable."
        case .unsupportedActivityConfiguration:
            "This Activity configuration is not supported."
        case .invalidSourceData:
            "Activity data could not be used."
        }
    }
}

struct CompetitionTallyCopy: Equatable {
    let headline: String
    let body: String
}

func competitionTallyCopy(
    _ tally: LocalCompetitionTallyPresentation,
    opponentDisplayName name: String,
    now: Date,
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> CompetitionTallyCopy {
    guard now < tally.bestAvailableDeadline else {
        return CompetitionTallyCopy(
            headline: "Finishing the result",
            body: "The deadline passed, so the result uses what’s in. It appears here shortly."
        )
    }
    let deadline = competitionDeadlineText(
        tally.bestAvailableDeadline, now: now, locale: locale, timeZone: timeZone
    )
    let nothingToDo = "Nothing for you to do. If it isn’t done by \(deadline), the result uses what’s in."
    let openAgain = "Open HealthComp again before \(deadline), or the result uses what’s in."
    switch tally.attention {
    case .opponentPlanUnavailable:
        return CompetitionTallyCopy(
            headline: "Waiting for \(name) to sync",
            body: "If \(name) doesn’t sync by \(deadline), the result uses what’s in."
        )
    case .awaitingOpponentCheck:
        return CompetitionTallyCopy(
            headline: "Waiting for \(name)’s last check",
            body: "If \(name) doesn’t open HealthComp by \(deadline), the result uses what’s in."
        )
    case let .incomplete(missing, unavailable) where unavailable.isEmpty:
        let days = competitionDayListText(missing, locale: locale)
        let verb = missing.count == 1 ? "hasn’t" : "haven’t"
        return CompetitionTallyCopy(
            headline: "Waiting for your \(days ?? "Activity")",
            body: "\(days ?? "\(missing.count) days") \(verb) synced from this iPhone. \(openAgain)"
        )
    case let .incomplete(missing, unavailable):
        let all = missing.union(unavailable)
        let days = competitionDayListText(all, locale: locale)
        return CompetitionTallyCopy(
            headline: "Waiting for your \(days ?? "Activity")",
            body: "HealthComp couldn’t read \(days ?? "\(all.count) days") on this iPhone. \(openAgain)"
        )
    case let .unacceptedScores(ordinals):
        return CompetitionTallyCopy(
            headline: "Scoring your \(competitionDayListText(ordinals, locale: locale) ?? "Activity")",
            body: nothingToDo
        )
    case .noRead:
        return CompetitionTallyCopy(
            headline: "Checking Activity on this iPhone",
            body: nothingToDo
        )
    case .awaitingStability, nil:
        return CompetitionTallyCopy(
            headline: "Checking the last scores",
            body: "Nothing for you to do. The result is final by \(deadline) at the latest."
        )
    }
}

func competitionRefreshStatusText(_ status: ActivityRefreshReadStatus) -> String {
    switch status {
    case .completed:
        "Activity data updated."
    case let .failed(reason):
        switch reason {
        case .protectedDataUnavailable:
            "Health data is locked — unlock this iPhone to update."
        case .healthDataUnavailable:
            "Health data is unavailable on this device."
        case .queryCancelled:
            "Activity update was interrupted. HealthComp will try again."
        case .transientFailure, .unknown:
            "Activity couldn’t be updated. HealthComp will try again."
        case .invalidResponse:
            "Activity data couldn’t be read. HealthComp will try again."
        }
    }
}

func competitionRefreshTimelineText(
    lastRefresh: LocalCompetitionRefreshPresentation?,
    lastSuccessfulFullWindowRefreshAt: Date?,
    now: Date = Date.now,
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> [String] {
    var lines: [String] = []
    if let lastRefresh {
        lines.append(
            "Latest Activity check \(competitionMomentText(lastRefresh.readAt, now: now, locale: locale, timeZone: timeZone)): \(competitionRefreshStatusText(lastRefresh.status))"
        )
    }
    if let lastSuccessfulFullWindowRefreshAt {
        lines.append(
            "Last complete Activity read \(competitionMomentText(lastSuccessfulFullWindowRefreshAt, now: now, locale: locale, timeZone: timeZone))."
        )
    } else if lastRefresh == nil {
        lines.append("No Activity check yet.")
    }
    return lines
}

private extension LocalCompetitionPresentation {
    var hasPendingRingUpload: Bool {
        metrics.includesActivityRings && days.contains(where: \.hasPendingRingUpload)
    }
}

func competitionFreshnessText(
    _ competition: LocalCompetitionPresentation,
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> String? {
    func time(_ date: Date) -> String {
        competitionUpdatedText(date, now: competition.evaluatedAt, locale: locale, timeZone: timeZone)
    }
    if competition.hasPendingRingUpload { return "Your points are waiting to sync" }
    switch (competition.lastSuccessfulFullWindowRefreshAt, competition.opponentUpdatedAt) {
    case let (you?, them?): return "Updated \(time(min(you, them)))"
    case let (you?, nil): return "Updated \(time(you))"
    case let (nil, them?): return "\(competition.opponentDisplayName): updated \(time(them))"
    case (nil, nil): return nil
    }
}

func competitionScoreTotalLabel(isProvisional: Bool) -> String {
    isProvisional ? "Provisional total" : "Total"
}

func competitionScorePeriodLabel(
    _ lifecycle: LocalCompetitionLifecyclePresentation
) -> String {
    if case .tallying = lifecycle { return "Day 7" }
    return "Today"
}

enum CompetitionChartState: Equatable {
    case score(Double)
    case future
    case missing
    case missingWithScore(Double)
    case unavailable
    case unavailableWithScore(Double)
    case unscored
}

func competitionOwnerChartState(
    _ day: LocalCompetitionDayPresentation
) -> CompetitionChartState {
    switch day.ownerLatestAvailability {
    case .notYetOccurred:
        .future
    case .notSyncedYet:
        .unscored
    case .missing:
        day.ownerAcceptedPoints.map(CompetitionChartState.missingWithScore)
            ?? .missing
    case .unavailable:
        day.ownerAcceptedPoints.map(
            CompetitionChartState.unavailableWithScore
        ) ?? .unavailable
    case .observed:
        day.ownerAcceptedPoints.map(CompetitionChartState.score) ?? .unscored
    }
}

struct CompetitionCancelMatch {
    let isInFlight: Bool
    let failed: Bool
    let cancel: () -> Void
}

struct CompetitionNudge {
    let status: CompetitionFeature.NudgeStatus?
    let send: () -> Void
}

let competitionNudgeStaleInterval: TimeInterval = 12 * 60 * 60

func competitionCanNudge(_ competition: LocalCompetitionPresentation) -> Bool {
    let now = competition.evaluatedAt
    switch competition.lifecycle {
    case .tallying:
        guard let tally = competition.tally, now < tally.bestAvailableDeadline else {
            return false
        }
        switch tally.attention {
        case .awaitingOpponentCheck?, .opponentPlanUnavailable?: return true
        default: return false
        }
    case .active, .endsToday:
        guard let since = competition.opponentUpdatedAt ?? competition.acceptedConfiguration
            .flatMap({ try? $0.schedule.calendar.startOfDay($0.schedule.startDay) })
        else { return false }
        return now.timeIntervalSince(since) > competitionNudgeStaleInterval
    default:
        return false
    }
}

enum CompetitionNudgeDisplay: Equatable {
    case button(error: String?, isSending: Bool)
    case sent(String)
    case notNeeded(String)
}

func competitionNudgeDisplay(
    _ status: CompetitionFeature.NudgeStatus?,
    competition: LocalCompetitionPresentation,
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> CompetitionNudgeDisplay? {
    guard competitionCanNudge(competition) else { return nil }
    var matchCalendar = Calendar(identifier: .gregorian)
    matchCalendar.timeZone = TimeZone(identifier: competition.timeZoneIdentifier) ?? timeZone
    func isToday(_ date: Date) -> Bool {
        date > competition.evaluatedAt
            || matchCalendar.isDate(date, inSameDayAs: competition.evaluatedAt)
    }
    switch status {
    case let .sent(date)? where isToday(date):
        let time = competitionUpdatedText(
            date, now: max(date, competition.evaluatedAt), locale: locale, timeZone: timeZone
        )
        return .sent("Nudged at \(time). You can nudge again tomorrow.")
    case let .notNeeded(date)? where isToday(date):
        return .notNeeded("\(competition.opponentDisplayName) doesn’t need a nudge right now.")
    case .sending?:
        return .button(error: nil, isSending: true)
    case .failed?:
        return .button(error: "Couldn’t send the nudge. Try again.", isSending: false)
    default:
        return .button(error: nil, isSending: false)
    }
}

private struct CompetitionNudgeControl: View {
    let display: CompetitionNudgeDisplay
    let name: String
    let alignment: HorizontalAlignment
    let send: () -> Void

    var body: some View {
        let edge = Alignment(horizontal: alignment, vertical: .top)
        ZStack(alignment: edge) {
            content
                .transition(Motion.appear)
        }
        .frame(maxWidth: .infinity, alignment: edge)
        .onChange(of: display) { old, new in
            guard case .button(_, isSending: true) = old else { return }
            switch new {
            case let .sent(text):
                Sounds.play(.sent)
                AccessibilityNotification.Announcement(text).post()
            case let .button(.some(text), _), let .notNeeded(text):
                AccessibilityNotification.Announcement(text).post()
            case .button(.none, _):
                break
            }
        }
        .sensoryFeedback(trigger: display) { old, new in
            guard case .button(_, isSending: true) = old else { return nil }
            switch new {
            case .sent: return .success
            case .button(.some, _): return .error
            default: return nil
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch display {
        case let .button(error, isSending):
            VStack(alignment: alignment, spacing: 8) {
                Button("Nudge \(name)", action: send)
                    .buttonStyle(CompactButtonStyle())
                    .disabled(isSending)
                    .accessibilityHint("Sends \(name) a notification to open HealthComp.")
                    .accessibilityIdentifier("competition.nudge")
                if let error {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("competition.nudge.error")
                        .transition(Motion.appear)
                }
            }
        case let .sent(text):
            Label(text, systemImage: "checkmark")
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("competition.nudge.sent")
        case let .notNeeded(text):
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("competition.nudge.error")
        }
    }
}
