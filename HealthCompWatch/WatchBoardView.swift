import SwiftUI
import WatchKit

enum WatchMatchPage: String, Hashable, CaseIterable {
    case overview
    case today
    case week
    case rivalry
}

enum WatchCornerSheet: String, Identifiable {
    case summary
    case trophies
    case ring

    var id: String { rawValue }
}

struct WatchRootView: View {
    var model: WatchSnapshotModel

    @Environment(\.scenePhase) private var scenePhase
    @State private var drawn: CompetitionWidgetSnapshot?
    @State private var selectedMatchID: UUID?
    @State private var showingList = false
    @State private var activePage: WatchMatchPage = .overview
    @State private var initialSheet: WatchCornerSheet?

    init(model: WatchSnapshotModel) {
        self.model = model
        _drawn = State(initialValue: model.snapshot)
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let page = zip(arguments, arguments.dropFirst()).first(where: { $0.0 == "--watch-page" })?.1 {
            if page == "list" {
                _showingList = State(initialValue: true)
            } else if let target = WatchMatchPage(rawValue: page) {
                _activePage = State(initialValue: target)
            }
        }
        if let sheet = zip(arguments, arguments.dropFirst()).first(where: { $0.0 == "--watch-sheet" })?.1 {
            _initialSheet = State(initialValue: WatchCornerSheet(rawValue: sheet))
        }
#endif
    }

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                rootContent(at: context.date)
            }
        }
        .environment(\.faceChanges, model.faces)
        .onChange(of: model.snapshot) { _, next in
            if scenePhase == .active { drawn = next }
        }
        .onChange(of: drawn) {
            pruneSelection(at: Date.now)
            openTappedAlert()
        }
        .onChange(of: model.tappedAlert, initial: true) { openTappedAlert() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                model.refresh()
                drawn = model.snapshot
            case .background:
                showingList = false
                activePage = .overview
                model.tappedAlert = nil
            default:
                break
            }
        }
    }

    @ViewBuilder
    private func rootContent(at date: Date) -> some View {
        let pages = drawn?.pages(at: date) ?? []
        let current = pages.first { $0.id == selectedMatchID } ?? pages.first
        ZStack {
            if showingList, pages.count > 1 {
                WatchMatchesListView(
                    model: model,
                    pages: pages,
                    date: date,
                    selectedID: current?.id
                ) { id in
                    selectedMatchID = id
                    activePage = .overview
                    showingList = false
                }
                .transition(.opacity)
            } else if let match = current {
                WatchMatchPagerView(
                    model: model,
                    match: match,
                    trophies: drawn?.trophies ?? [],
                    date: date,
                    matchCount: pages.count,
                    activePage: $activePage,
                    initialSheet: $initialSheet,
                    openList: { showingList = true }
                )
                .id(match.id)
                .transition(.opacity)
            } else if case let .empty(text) = CompetitionWidgetSnapshot.content(drawn, personID: nil, at: date) {
                WatchNothingView(text: text, hasChallenge: drawn?.hasIncomingChallenge == true)
                    .transition(.opacity)
            }
        }
        .animation(Motion.fade, value: showingList)
        .animation(Motion.fade, value: current?.id)
    }

    private func pruneSelection(at date: Date) {
        let pages = drawn?.pages(at: date) ?? []
        if pages.count <= 1 { showingList = false }
        if let id = selectedMatchID, !pages.contains(where: { $0.id == id }) {
            selectedMatchID = nil
            activePage = .overview
        }
    }

    private func openTappedAlert() {
        guard let id = model.tappedAlert else { return }
        let pages = drawn?.pages(at: Date.now) ?? []
        guard pages.contains(where: { $0.id == id }) else { return }
        model.tappedAlert = nil
        selectedMatchID = id
        showingList = false
        activePage = .overview
    }
}

private struct WatchMatchesListView: View {
    var model: WatchSnapshotModel
    let pages: [CompetitionWidgetSnapshot.Match]
    let date: Date
    let selectedID: UUID?
    let onSelect: (UUID) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(pages, id: \.id) { match in
                    let row = match.cardRow(at: date, firstSight: model.seen.isFirstSight(of: match, at: date))
                    Button { onSelect(match.id) } label: {
                        HStack(spacing: 8) {
                            Group {
                                if match.group == nil {
                                    match.face(.them, size: WatchScreen.isCompact ? 26 : 32)
                                } else {
                                    CompetitionFaceRow(
                                        people: Array(
                                            (match.group?.rows.flatMap { $0.faces } ?? [])
                                                .prefix(WatchScreen.isCompact ? 1 : 2)
                                        ),
                                        size: 24, overlap: 0.5
                                    )
                                }
                            }
                            .frame(width: WatchScreen.isCompact ? 28 : 40)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(row.name)
                                    .font(.headline)
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .privacySensitive(match.group == nil)
                                Text(row.line)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.secondary)
                                    .lineLimit(typeSize < .accessibility1 && !WatchScreen.isCompact ? 1 : 2)
                                    .minimumScaleFactor(0.7)
                                    .privacySensitive()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(row.value)
                                .font(.score(.title3))
                                .foregroundStyle(row.isYours ? Theme.youFill : Theme.ink)
                                .lineLimit(1)
                                .fixedSize()
                                .privacySensitive()
                        }
                        .watchCard()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(row.spoken)
                    .accessibilityIdentifier("watch.card.row")
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 6)
        }
        .navigationTitle("Matches")
        .watchStage(nil, for: .navigation)
        .accessibilityIdentifier("watch.card")
    }
}

private struct WatchMatchPagerView: View {
    var model: WatchSnapshotModel
    let match: CompetitionWidgetSnapshot.Match
    let trophies: [CompetitionWidgetSnapshot.Trophy]
    let date: Date
    let matchCount: Int
    @Binding var activePage: WatchMatchPage
    @Binding var initialSheet: WatchCornerSheet?
    let openList: () -> Void

    @State private var activeSheet: WatchCornerSheet?
    @State private var focusedRing: CompetitionWidgetSnapshot.TodayRings.Row?
    @State private var isCardShown = false

    private var showsToday: Bool {
        match.group == nil && (match.activeTodayRings(at: date) != nil || match.chase(at: date) != nil)
    }

    private var showsWeek: Bool {
        if match.group != nil {
            return match.playedDayPoints(at: date).contains { $0.you != nil || $0.them != nil }
        }
        return match.hasWeek(at: date)
    }

    private var showsRivalry: Bool {
        match.group == nil && (match.rivalry != nil || match.belt != nil)
    }

    private var hasBottomButtons: Bool { matchCount > 1 || !displayTrophies.isEmpty }

    private var availablePages: [WatchMatchPage] {
        var list: [WatchMatchPage] = [.overview]
        if showsToday { list.append(.today) }
        if showsWeek { list.append(.week) }
        if showsRivalry { list.append(.rivalry) }
        return list
    }

    private var displayTrophies: [CompetitionWidgetSnapshot.Trophy] {
        if !trophies.isEmpty { return trophies }
        if let belt = match.belt {
            let subtitle = match.beltDefensesText ?? (belt.holder == .you ? "Belt held" : "\(match.name) holds belt")
            return [CompetitionWidgetSnapshot.Trophy(
                id: "belt:\(match.id.uuidString)",
                title: "Title belt",
                subtitle: subtitle,
                engravedHeadline: belt.holder == .you ? "Your belt · vs \(match.name)" : "\(match.name)’s belt",
                engravedDetail: subtitle,
                isGold: belt.holder == .you
            )]
        }
        return []
    }

    var body: some View {
        TabView(selection: $activePage) {
            if let group = match.group {
                WatchGroupOverviewPage(match: match, group: group, date: date)
                    .tag(WatchMatchPage.overview)
            } else if match.state(at: date) == .scheduled {
                WatchScheduledPage(match: match, date: date)
                    .tag(WatchMatchPage.overview)
            } else {
                WatchOverviewPage(
                    model: model,
                    match: match,
                    date: date,
                    isCurrent: activePage == .overview,
                    hasButtons: hasBottomButtons,
                    isCardShown: $isCardShown
                )
                .tag(WatchMatchPage.overview)
            }

            if showsToday {
                WatchTodayRingsPage(match: match, date: date) { row in
                    focusedRing = row
                }
                .tag(WatchMatchPage.today)
            }

            if showsWeek {
                WatchWeekChartPage(match: match, date: date)
                    .tag(WatchMatchPage.week)
            }

            if showsRivalry {
                WatchRivalryPage(match: match, date: date)
                    .tag(WatchMatchPage.rivalry)
            }
        }
        .tabViewStyle(.verticalPage(transitionStyle: .blur))
        .onChange(of: availablePages) { _, pages in
            if !pages.contains(activePage) { activePage = .overview }
        }
        .onAppear {
            if let target = initialSheet {
                initialSheet = nil
                if target == .ring, let first = match.activeTodayRings(at: date)?.rows.first {
                    focusedRing = first
                } else {
                    activeSheet = target
                }
            }
        }
        .toolbar {
            if showsWeek {
                ToolbarItem(placement: .topBarLeading) {
                    Button { activeSheet = .summary } label: {
                        Image(systemName: "chart.bar.fill")
                    }
                    .accessibilityLabel("Weekly summary")
                    .accessibilityIdentifier("watch.summary.button")
                }
            }
            if activePage == .overview, !isCardShown, hasBottomButtons {
                ToolbarItemGroup(placement: .bottomBar) {
                    if matchCount > 1 {
                        Button(action: openList) {
                            Image(systemName: "list.bullet")
                        }
                        .accessibilityLabel("Matches")
                        .accessibilityIdentifier("watch.matches.button")
                    }
                    Spacer()
                    if !displayTrophies.isEmpty {
                        Button { activeSheet = .trophies } label: {
                            Image(systemName: "trophy.fill")
                                .foregroundStyle(Theme.youFill)
                        }
                        .accessibilityLabel("Trophies")
                        .accessibilityIdentifier("watch.trophies.button")
                    }
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .summary:
                WatchWeeklySummarySheet(match: match, date: date)
            case .trophies:
                if displayTrophies.isEmpty {
                    Text("No trophies to show")
                } else {
                    NavigationStack { WatchTrophySheet(trophies: displayTrophies) }
                }
            case .ring:
                if let first = match.activeTodayRings(at: date)?.rows.first {
                    NavigationStack { WatchFocusedRingSheet(row: first) }
                }
            }
        }
        .sheet(item: Binding(
            get: { focusedRing.map { WatchFocusedRingItem(row: $0) } },
            set: { if $0 == nil { focusedRing = nil } }
        )) { item in
            NavigationStack { WatchFocusedRingSheet(row: item.row) }
        }
    }
}

private extension View {
    func watchStage(_ light: UnitPoint?, for placement: ContainerBackgroundPlacement = .tabView) -> some View {
        containerBackground(for: placement) {
            StageBackground(light: light, strength: 0.4, radius: 120, base: .black)
        }
    }

    func watchCard() -> some View {
        padding(.horizontal, WatchScreen.isCompact ? 10 : 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    func watchPage() -> some View {
        padding(.leading, 4)
            .padding(.trailing, 10)
            .padding(.bottom, 6)
    }
}

private enum WatchScreen {
    static var isCompact: Bool { WKInterfaceDevice.current().screenBounds.width < 175 }
}

private extension CompetitionWidgetSnapshot.Match {
    func face(_ side: Side, size: CGFloat) -> CompetitionFace {
        CompetitionFace(
            name: side == .you ? "You" : name,
            photoID: photoID,
            size: size,
            isYou: side == .you,
            holdsBelt: belt?.holder == (side == .you ? .you : .them)
        )
    }

    var light: UnitPoint {
        switch side {
        case .you: UnitPoint(x: 0.26, y: 0.3)
        case .them: UnitPoint(x: 0.74, y: 0.3)
        case .square: UnitPoint(x: 0.5, y: 0.3)
        }
    }
}

private struct WatchSlash: View {
    let height: CGFloat

    var body: some View {
        SlantedBar()
            .fill(Theme.ink.opacity(0.26))
            .frame(width: 2, height: height)
            .accessibilityHidden(true)
    }
}

private struct WatchBelt: View {
    var body: some View {
        Image("BeltHero")
            .resizable()
            .scaledToFit()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.12),
                        .init(color: .black, location: 0.88),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
    }
}

private struct WatchVersusRow: View {
    let title: String
    let you: Double?
    let them: Double?
    let maximum: Double
    var marker: Color? = nil
    var isStrong = false

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                value(you, leads: (you ?? -1) >= (them ?? 0))
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 5) {
                    if let marker { SlantedBar().fill(marker).frame(width: 7, height: 9) }
                    Text(title)
                        .font(.footnote.weight(isStrong ? .bold : .medium))
                        .foregroundStyle(isStrong ? Theme.ink : Theme.secondary)
                }
                .layoutPriority(1)
                value(them, leads: (them ?? -1) >= (you ?? 0))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            GeometryReader { proxy in
                let half = max(0, (proxy.size.width - 4) / 2)
                HStack(spacing: 4) {
                    bar(you, half, Theme.youFill, alignment: .trailing)
                    bar(them, half, Theme.ink, alignment: .leading)
                }
            }
            .frame(height: 5)
        }
    }

    private func value(_ points: Double?, leads: Bool) -> some View {
        Text(points.map { competitionPointsText($0) } ?? "–")
            .font(.score(.body))
            .foregroundStyle(points != nil && leads ? Theme.ink : Theme.secondary)
            .privacySensitive()
    }

    private func bar(_ points: Double?, _ width: CGFloat, _ color: Color, alignment: Alignment) -> some View {
        ZStack(alignment: alignment) {
            SlantedBar().fill(Theme.ink.opacity(0.14))
            if let points, points > 0, maximum > 0 {
                SlantedBar().fill(color).frame(width: max(4, width * min(points / maximum, 1)))
            }
        }
        .frame(width: width)
    }
}

private struct WatchOverviewPage: View {
    var model: WatchSnapshotModel
    let match: CompetitionWidgetSnapshot.Match
    let date: Date
    let isCurrent: Bool
    let hasButtons: Bool
    @Binding var isCardShown: Bool

    private enum Stage: Comparable { case done, verdictHeld, cardLeaving, card }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var stage = Stage.done
    @State private var cardRuns = false
    @State private var wins = 0
    @State private var losses = 0

    private var isCompact: Bool { WatchScreen.isCompact }
    private var isLooking: Bool { isCurrent && scenePhase == .active }
    private var isFinal: Bool { if case .final = match.state(at: date) { true } else { false } }
    private var isFirstSight: Bool { model.seen.isFirstSight(of: match, at: date) }
    private var cardText: (headline: String, line: String, detail: [String])? {
        voiceOver ? nil : match.beltCardText
    }
    private var spokenCard: String? {
        guard voiceOver, let card = match.beltCardText else { return nil }
        return ([card.line] + card.detail).map { $0 + "." }.joined(separator: " ")
    }

    private var numberRests: Bool { isFirstSight || stage >= .cardLeaving }
    private var verdictRests: Bool { isFirstSight || stage > .done }
    private var barsRest: Bool { numberRests && !reduceMotion }
    private var cardIsUp: Bool { cardText != nil && (isFirstSight || stage == .card) }
    private var hidesScore: Bool { cardIsUp || stage == .cardLeaving }

    var body: some View {
        ZStack {
            scoreboard
                .opacity(hidesScore ? 0 : 1)
                .animation(Motion.fade, value: hidesScore)
            if cardIsUp, let cardText {
                WatchBeltCard(match: match, text: cardText, runs: cardRuns, reduceMotion: reduceMotion)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .watchStage(match.light)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [match.accessibilityLabel(at: date, redacted: false, standings: true), match.chase(at: date)?.spoken,
             spokenCard, match.beltAccessibilityText, match.customMetricsAccessibilityText]
                .compactMap { $0 }.joined(separator: " ")
        )
        .accessibilityIdentifier("watch.match")
        .onChange(of: hidesScore, initial: true) { _, hides in isCardShown = hides }
        .onChange(of: isFirstSight && isLooking, initial: true) { _, plays in
            if plays { Task { await reveal() } }
        }
        .sensoryFeedback(.success, trigger: wins)
        .sensoryFeedback(.impact(weight: .heavy), trigger: losses)
        .sensoryFeedback(trigger: match.side) { old, new in
            new == .you && old != .you && isLooking && !isFinal ? .increase : nil
        }
    }

    private var scoreboard: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                side(.you)
                    .opacity(numberRests ? Motion.pendingOpacity : 1)
                    .animation(numberAnimation, value: numberRests)
                WatchSlash(height: faceSize)
                    .padding(.top, 3)
                side(.them)
            }
            Spacer(minLength: 2)
            verdict
                .opacity(verdictRests && isFinal ? Motion.pendingOpacity : 1)
                .animation(Motion.late, value: verdictRests)
            ViewThatFits(in: .horizontal) {
                ForEach(Array(statusLines.enumerated()), id: \.offset) { _, line in Text(line) }
            }
            .font(.caption2)
            .foregroundStyle(Theme.secondary)
            .lineLimit(typeSize < .accessibility1 ? 1 : 2)
            .truncationMode(.middle)
            .minimumScaleFactor(0.7)
            .privacySensitive()
            if typeSize < .accessibility1 {
                week.padding(.top, isCompact ? 5 : 8)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .padding(.top, isCompact ? 0 : 4)
        .padding(.bottom, hasButtons ? (isCompact ? 4 : 8) : 0)
        .watchPage()
    }

    private var faceSize: CGFloat {
        if typeSize >= .accessibility1 { return 28 }
        return isCompact ? (hasButtons ? 34 : 38) : (hasButtons ? 42 : 50)
    }

    private var statusLines: [String] {
        let day = "\(match.name) · \(match.status(at: date, compact: isFinal))"
        guard match.isStale(at: date), let updated = match.updatedLine(at: date) else { return [day] }
        let short = "\(match.name) · \(match.status(at: date, compact: true))"
        return [day, short].map { "\($0) · \(updated)" } + [short + updated.replacing("Updated", with: " ·")]
    }

    private func side(_ side: CompetitionWidgetSnapshot.Match.Side) -> some View {
        let isYou = side == .you
        let points = isYou ? match.userPoints : match.opponentPoints
        let size = min(
            competitionWatchScoreSize(
                you: match.userPointsText(), them: match.opponentPointsText(),
                width: WKInterfaceDevice.current().screenBounds.width - 42
            ),
            isCompact ? 31 : 38
        )
        return VStack(spacing: 0) {
            match.face(side, size: faceSize)
            Text(isYou ? match.userPointsText() : match.opponentPointsText())
                .font(.score(size: size))
                .foregroundStyle(isYou ? Theme.youFill : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .privacySensitive()
                .scoreRoll(points, id: match.id)
                .padding(.top, match.belt == nil ? 0 : faceSize * 0.08)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var verdict: some View {
        if let chase = match.chase(at: date) {
            VStack(spacing: 4) {
                Text(chase.lead.map { "\($0) to lead" } ?? chase.line)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .scoreRoll(match.chase?.points, id: match.id)
                if chase.lead != nil, typeSize < .accessibility1, !hasButtons {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            SlantedBar().fill(Theme.ink.opacity(0.16))
                            SlantedBar().fill(Theme.youFill)
                                .frame(width: max(5, proxy.size.width * CGFloat(chase.fill)))
                                .moving(Motion.settle, value: chase.fill)
                        }
                    }
                    .frame(width: 96, height: 5)
                }
            }
            .privacySensitive()
        } else {
            Text((match.leadLine(at: date) ?? "Tied").trimmingCharacters(in: ["."]))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(typeSize < .accessibility1 ? 1 : 2)
                .minimumScaleFactor(0.7)
                .contentTransition(.opacity)
                .animation(Motion.late, value: match.side)
                .privacySensitive()
        }
    }

    private var week: some View {
        CompetitionMatchStrip(match: match, date: date, height: 6, spacing: 4) { index, outcome, bar in
            bar
                .scaleEffect(x: outcome == .won && barsRest ? 0 : 1, anchor: .leading)
                .moving(Motion.grow(index, of: 7), value: barsRest)
        }
    }

    private var numberAnimation: Animation? {
        numberRests ? nil : reduceMotion ? Motion.fade : Motion.beat(1)
    }

    @MainActor
    private func reveal() async {
        guard stage == .done else { return }
        let card = match.belt?.card
        let showsCard = cardText != nil
        stage = showsCard ? .card : .verdictHeld
        try? await Task.sleep(for: .milliseconds(50))
        model.markSeen(match.id)
        if showsCard {
            cardRuns = true
            let firstBeat = reduceMotion ? 0 : 0.25
            try? await Task.sleep(for: .seconds(firstBeat))
            if case .lost = card { losses += 1 } else { wins += 1 }
            try? await Task.sleep(for: .seconds(WatchBeltCard.onScreen(reduceMotion: reduceMotion) - firstBeat))
            withAnimation(Motion.fade) { stage = .cardLeaving }
            try? await Task.sleep(for: .seconds(0.2))
            stage = .verdictHeld
            try? await Task.sleep(for: .milliseconds(50))
        }
        let won = match.state(at: date) == .final(.win)
        if reduceMotion, won, !showsCard { wins += 1 }
        withAnimation(reduceMotion ? Motion.fade : Motion.beat(0)) {
            stage = .done
        } completion: {
            if won, !showsCard, !reduceMotion { wins += 1 }
        }
    }
}

private extension CompetitionWidgetSnapshot.TodayRings.RingKind {
    static let order: [Self] = [.move, .exercise, .stand, .sleep]

    var color: Color {
        switch self {
        case .move: Theme.ringMove
        case .exercise: Theme.ringExercise
        case .stand: Theme.ringStand
        case .sleep: Theme.sleep
        }
    }

    var cap: Double { self == .sleep ? 100 : 200 }
}

private struct WatchTodayRingsPage: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date
    var selectRing: ((CompetitionWidgetSnapshot.TodayRings.Row) -> Void)? = nil

    private var rows: [CompetitionWidgetSnapshot.TodayRings.Row] {
        let active = match.activeTodayRings(at: date)?.rows ?? []
        return CompetitionWidgetSnapshot.TodayRings.RingKind.order.compactMap { kind in
            active.first { $0.kind == kind && match.customMetrics?.contains(kind) != false }
        }
    }

    var body: some View {
        let today = match.todayScores(at: date)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    side(.you, points: today.you)
                    WatchSlash(height: 26)
                    side(.them, points: today.them)
                }
                .padding(.top, 2)
                if let chase = match.chase(at: date) {
                    chaseCard(chase)
                }
                if !rows.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(rows, id: \.kind) { row in
                            Button { selectRing?(row) } label: {
                                WatchVersusRow(
                                    title: row.title,
                                    you: row.points,
                                    them: opponentPoints(row),
                                    maximum: row.kind.cap,
                                    marker: row.kind.color
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(spoken(row))
                        }
                    }
                    .watchCard()
                }
            }
            .watchPage()
        }
        .scrollIndicators(.hidden)
        .watchStage(match.light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch.today")
    }

    private func side(_ side: CompetitionWidgetSnapshot.Match.Side, points: Double?) -> some View {
        let isYou = side == .you
        let owner = isYou ? "You" : match.name
        let face = match.face(side, size: WatchScreen.isCompact ? 24 : 30)
        return HStack(spacing: 5) {
            if isYou { face }
            Text(points.map { competitionPointsText($0) } ?? "–")
                .font(.score(WatchScreen.isCompact ? .title3 : .title2))
                .foregroundStyle(isYou ? Theme.youFill : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .privacySensitive()
                .scoreRoll(points, id: "\(match.id)/\(owner)")
            if !isYou { face }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(owner) \(points.map { competitionPointsAccessibilityText($0) } ?? "no points").")
    }

    private func chaseCard(_ chase: CompetitionWatchChase) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(chase.lead.map { "\($0) to lead" } ?? chase.line)
                .font(.headline)
                .foregroundStyle(Theme.ink)
            if chase.lead != nil {
                Text(chase.suggestion ?? chase.line)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .privacySensitive()
        .watchCard()
        .accessibilityElement(children: .combine)
    }

    private func opponentPoints(_ row: CompetitionWidgetSnapshot.TodayRings.Row) -> Double? {
        row.opponentProgress.map { min($0 * 100, row.kind.cap) }
    }

    private func spoken(_ row: CompetitionWidgetSnapshot.TodayRings.Row) -> String {
        let yours = row.points.map { ", \(competitionPointsAccessibilityText($0))" } ?? ""
        let theirs = opponentPoints(row).map { " \(match.name) \(competitionPointsAccessibilityText($0))." } ?? ""
        return "\(row.title), \(row.detail)\(yours).\(theirs)"
    }
}

private struct WatchWeekChartPage: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    var body: some View {
        let days = match.playedDayPoints(at: date)
        let maximum = max((days.compactMap(\.you) + days.compactMap(\.them)).max() ?? 0, 1)
        let tally = match.roundTally(at: date)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(match.weekHeaderTitle(at: date))
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 6)
                    HStack(spacing: 5) {
                        Text("\(tally.won)").foregroundStyle(Theme.youFill)
                        WatchSlash(height: 14)
                        Text("\(tally.lost)").foregroundStyle(Theme.ink)
                    }
                    .font(.score(.title3))
                    .privacySensitive()
                }
                .padding(.horizontal, 4)
                VStack(spacing: 9) {
                    ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                        WatchVersusRow(
                            title: String(day.spoken.prefix(3)),
                            you: day.you, them: day.them, maximum: maximum, isStrong: day.isToday
                        )
                        .opacity(day.isUpcoming ? 0.45 : 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(spoken(day))
                    }
                }
                .watchCard()
            }
            .watchPage()
        }
        .scrollIndicators(.hidden)
        .watchStage(match.light)
        .accessibilityIdentifier("watch.week")
    }

    private func spoken(_ day: CompetitionWatchPlayedDay) -> String {
        guard day.you != nil || day.them != nil else { return "\(day.spoken). No points." }
        let you = day.you.map { competitionPointsText($0) } ?? "no points"
        let them = day.them.map { competitionPointsText($0) } ?? "no points"
        return "\(day.spoken). You \(you). \(match.name) \(them)."
    }
}

private struct WatchRivalryPage: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let rivalry = match.rivalry { series(rivalry) }
                if let belt = match.belt { beltCard(belt) }
                if let edge = match.rivalry?.edgeRing, let record = match.rivalry?.edgeRecord {
                    HStack(spacing: 7) {
                        SlantedBar().fill(edge.color).frame(width: 9, height: 11)
                        Text(edge.displayName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 4)
                        Text(record)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize()
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive()
                    .watchCard()
                }
            }
            .watchPage()
        }
        .scrollIndicators(.hidden)
        .watchStage(light)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [match.rivalry?.accessibilityLabel(opponentName: match.name), match.beltAccessibilityText]
                .compactMap { $0 }.joined(separator: " ")
        )
        .accessibilityIdentifier("watch.rivalry")
    }

    private var light: UnitPoint {
        guard let rivalry = match.rivalry, rivalry.wins != rivalry.losses else { return UnitPoint(x: 0.5, y: 0.22) }
        return UnitPoint(x: rivalry.wins > rivalry.losses ? 0.18 : 0.82, y: 0.22)
    }

    private func series(_ rivalry: CompetitionWidgetSnapshot.Rivalry) -> some View {
        let face: CGFloat = WatchScreen.isCompact ? 32 : 42
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                match.face(.you, size: face)
                HStack(spacing: 6) {
                    Text("\(rivalry.wins)").foregroundStyle(Theme.youFill)
                    WatchSlash(height: 24)
                    Text("\(rivalry.losses)").foregroundStyle(Theme.ink)
                }
                .font(.score(.largeTitle))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                match.face(.them, size: face)
            }
            if !rivalry.recent.isEmpty {
                HStack(spacing: 4) {
                    ForEach(Array(rivalry.recent.enumerated()), id: \.offset) { _, outcome in
                        SlantedBar()
                            .fill(outcome == .win ? Theme.youFill : outcome == .tie ? Theme.tertiary : Theme.ink)
                            .frame(height: 6)
                    }
                }
            }
            let ties = rivalry.ties == 0 ? nil : rivalry.ties == 1 ? "1 tie" : "\(rivalry.ties) ties"
            let form = [rivalry.formLine, ties].compactMap { $0 }
            if !form.isEmpty {
                Text(form.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .privacySensitive()
        .padding(.top, 2)
    }

    private func beltCard(_ belt: CompetitionWidgetSnapshot.Belt) -> some View {
        let detail = [
            match.beltDefensesText,
            match.rivalry?.reignWeeks.map { "\($0) \($0 == 1 ? "week" : "weeks")" },
        ].compactMap { $0 }.joined(separator: " · ")
        return VStack(spacing: 4) {
            WatchBelt()
                .padding(.horizontal, -12)
            Text(belt.holder == .you ? "You hold the belt" : "\(match.name) holds the belt")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .privacySensitive(belt.holder == .them)
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .watchCard()
    }
}

private struct WatchGroupOverviewPage: View {
    let match: CompetitionWidgetSnapshot.Match
    let group: CompetitionWidgetSnapshot.Group
    let date: Date

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let top = max(group.rows.map(\.points).max() ?? 1, 1)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    let headline = match.groupHeadline
                    if let title = headline.title {
                        Text(title)
                            .font(.score(.title2))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                    }
                    DotText([headline.line, match.boardStatus(at: date)].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(Theme.secondary)
                        .privacySensitive()
                }
                .lineLimit(typeSize < .accessibility1 && !WatchScreen.isCompact ? 1 : 2)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
                VStack(spacing: 9) {
                    ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in
                        standing(row, share: row.points / top)
                    }
                }
                .watchCard()
            }
            .watchPage()
        }
        .scrollIndicators(.hidden)
        .watchStage(UnitPoint(x: 0.2, y: 0.2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [match.accessibilityLabel(at: date, redacted: false, standings: true), match.customMetricsAccessibilityText]
                .compactMap { $0 }.joined(separator: " ")
        )
        .accessibilityIdentifier("watch.match")
    }

    private func standing(_ row: CompetitionWidgetSnapshot.Group.Row, share: Double) -> some View {
        HStack(spacing: 7) {
            CompetitionFaceRow(people: row.faces, size: group.isDoubles ? 26 : 24)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if row.faces.count == 1 || !WatchScreen.isCompact {
                        Text(row.name)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .minimumScaleFactor(0.7)
                            .privacySensitive(row.namesSomeone)
                    }
                    Spacer(minLength: 4)
                    Text(competitionPointsText(row.points))
                        .fixedSize()
                        .font(.score(.body))
                        .foregroundStyle(row.isYou ? Theme.youFill : Theme.ink)
                        .scoreRoll(row.points, id: "\(match.id)/\(row.name)")
                        .privacySensitive()
                }
                .lineLimit(1)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        SlantedBar().fill(Theme.ink.opacity(0.14))
                        if row.points > 0 {
                            SlantedBar()
                                .fill(row.isYou ? Theme.youFill : Theme.ink)
                                .frame(width: max(5, proxy.size.width * CGFloat(min(share, 1))))
                        }
                    }
                }
                .frame(height: 5)
            }
        }
    }
}

private struct WatchScheduledPage: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    var body: some View {
        let face: CGFloat = WatchScreen.isCompact ? 46 : 60
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                match.face(.you, size: face)
                WatchSlash(height: face)
                match.face(.them, size: face)
            }
            Text(match.name)
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .privacySensitive()
                .padding(.top, 10)
            Text(match.boardStatus(at: date))
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .watchPage()
        .watchStage(UnitPoint(x: 0.5, y: 0.38))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [match.accessibilityLabel(at: date, redacted: false, standings: true), match.customMetricsAccessibilityText]
                .compactMap { $0 }.joined(separator: " ")
        )
        .accessibilityIdentifier("watch.match")
    }
}

private struct WatchBeltCard: View {
    let match: CompetitionWidgetSnapshot.Match
    let text: (headline: String, line: String, detail: [String])
    let runs: Bool
    let reduceMotion: Bool

    static func onScreen(reduceMotion: Bool) -> Double {
        (reduceMotion ? 0.2 : 0.75) + 1.2
    }

    private var isMine: Bool {
        if case .lost = match.belt?.card { false } else { true }
    }

    private func beat(_ step: Int) -> Animation {
        reduceMotion ? Motion.fade : Motion.beat(step)
    }

    var body: some View {
        VStack(spacing: 0) {
            WatchBelt()
                .padding(.horizontal, -18)
                .scaleEffect(runs || reduceMotion ? 1 : 1.35)
                .opacity(runs ? (isMine ? 1 : 0.4) : 0)
                .animation(reduceMotion ? Motion.fade : Motion.pop, value: runs)
            Text(text.headline)
                .font(.score(size: WatchScreen.isCompact ? 38 : 48))
                .foregroundStyle(isMine ? Theme.youFill : Theme.ink)
                .minimumScaleFactor(0.5)
                .opacity(runs ? 1 : 0)
                .animation(beat(1), value: runs)
            VStack(spacing: 2) {
                Text(text.line)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                if !text.detail.isEmpty {
                    DotText(text.detail.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(2)
                        .privacySensitive()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .minimumScaleFactor(0.7)
            .opacity(runs ? 1 : 0)
            .animation(beat(2), value: runs)
        }
        .lineLimit(1)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            StageBackground(light: UnitPoint(x: 0.5, y: 0.3), strength: 0.4, radius: 120, base: .black)
                .ignoresSafeArea()
        }
    }
}

private struct WatchNothingView: View {
    let text: CompetitionWidgetEmptyText
    let hasChallenge: Bool

    var body: some View {
        let face: CGFloat = WatchScreen.isCompact ? 42 : 54
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                CompetitionFace(name: "You", size: face, isYou: true)
                WatchSlash(height: face)
                Circle()
                    .strokeBorder(Theme.ink.opacity(0.42), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .frame(width: face, height: face)
                    .overlay {
                        if hasChallenge {
                            Image(systemName: "exclamationmark")
                                .font(.headline)
                                .foregroundStyle(Theme.youFill)
                        }
                    }
                    .frame(width: CompetitionFace.frame(face))
            }
            Text(text.title)
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .padding(.top, 10)
            if let line = text.line {
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(hasChallenge ? Theme.youFill : Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .lineLimit(3)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 6)
        .watchStage(UnitPoint(x: 0.5, y: 0.36), for: .navigation)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.accessibilityLabel)
        .accessibilityIdentifier("watch.empty")
    }
}

private struct WatchFocusedRingItem: Identifiable {
    let row: CompetitionWidgetSnapshot.TodayRings.Row
    var id: String { row.kind.rawValue }
}

private struct WatchFocusedRingSheet: View {
    let row: CompetitionWidgetSnapshot.TodayRings.Row

    var body: some View {
        let points = row.points ?? 0
        let remaining = max(0, row.kind.cap - points)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                SlantedBar().fill(row.kind.color).frame(width: 10, height: 13)
                Text(row.title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(competitionPointsText(points))
                    .font(.score(.largeTitle))
                    .foregroundStyle(Theme.youFill)
                Text("of \(competitionPointsText(row.kind.cap))")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            .privacySensitive()
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    SlantedBar().fill(Theme.ink.opacity(0.16))
                    if points > 0 {
                        SlantedBar().fill(Theme.youFill)
                            .frame(width: max(6, proxy.size.width * CGFloat(min(points / row.kind.cap, 1))))
                    }
                }
            }
            .frame(height: 7)
            Text(row.detail)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .privacySensitive()
                .padding(.top, 10)
            Text(remaining > 0 ? "\(competitionPointsText(remaining)) \(remaining == 1 ? "point" : "points") left" : "No more points today")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .watchStage(UnitPoint(x: 0.25, y: 0.3), for: .navigation)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("watch.focusedRing")
    }
}

private struct WatchWeeklySummarySheet: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    var body: some View {
        let days = match.playedDayPoints(at: date)
        let played = days.compactMap(\.you)
        let average = played.isEmpty ? 0 : played.reduce(0, +) / Double(played.count)
        let ceiling = max((played + [match.baselineDailyAverage ?? 0]).max() ?? 0, 1)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(headline(average))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                            SlantedBar()
                                .fill(day.you == nil ? Theme.ink.opacity(0.14) : Theme.youFill)
                                .frame(maxWidth: .infinity)
                                .frame(height: day.you.map { max(6, 52 * min($0 / ceiling, 1)) } ?? 5)
                        }
                    }
                    .frame(height: 52, alignment: .bottom)
                    .padding(.horizontal, SlantedBar.lean(52))
                    .watchCard()
                    .accessibilityHidden(true)
                    VStack(spacing: 8) {
                        stat("Daily average", played.isEmpty ? nil : average)
                        if let baseline = match.baselineDailyAverage { stat("28-day average", baseline) }
                        stat("Best day", played.max())
                        stat("This week", match.userPoints, text: match.userPointsText())
                    }
                    .watchCard()
                }
                .watchPage()
            }
            .navigationTitle("Your week")
            .navigationBarTitleDisplayMode(.inline)
            .watchStage(UnitPoint(x: 0.5, y: 0.2), for: .navigation)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("watch.weeklySummary")
        }
    }

    private func headline(_ average: Double) -> String {
        guard let baseline = match.baselineDailyAverage, baseline > 0 else {
            return match.leadLine(at: date) ?? "Your pace this week"
        }
        let change = Int(((average - baseline) / baseline * 100).rounded(.toNearestOrAwayFromZero))
        if abs(change) <= 3 { return "On your usual pace" }
        return change > 0 ? "\(change)% above your usual pace" : "\(-change)% below your usual pace"
    }

    private func stat(_ label: String, _ points: Double?, text: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            Spacer(minLength: 4)
            Text(text ?? points.map { competitionPointsText($0) } ?? "–")
                .font(.score(.title3))
                .foregroundStyle(Theme.ink)
                .privacySensitive()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            points.map { "\(label), \(competitionPointsAccessibilityText($0))." } ?? "\(label), no data."
        )
    }
}

private struct WatchTrophySheet: View {
    let trophies: [CompetitionWidgetSnapshot.Trophy]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = 0.0
    @State private var index = 0

    private var current: CompetitionWidgetSnapshot.Trophy {
        trophies[min(index, max(0, trophies.count - 1))]
    }

    private var badge: String? {
        current.id.hasPrefix("badge:") ? String(current.id.dropFirst("badge:".count)) : nil
    }

    private var showsBack: Bool { cos(angle * .pi / 180) < 0 }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                front.opacity(showsBack ? 0 : 1)
                back
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                    .opacity(showsBack ? 1 : 0)
            }
            .rotation3DEffect(.degrees(reduceMotion ? 0 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .frame(maxWidth: .infinity)
            .frame(height: WatchScreen.isCompact ? 92 : 122)
            .focusable()
            .digitalCrownRotation(
                $angle, from: -720, through: 720, by: 15,
                sensitivity: .medium, isContinuous: true, isHapticFeedbackEnabled: true
            )
            .onTapGesture { angle += 180 }
            .moving(Motion.settle, value: angle)
            Text(current.title)
                .font(.headline)
                .foregroundStyle(Theme.ink)
            Text(current.subtitle)
                .font(.footnote)
                .foregroundStyle(Theme.youFill)
            if trophies.count > 1 {
                HStack(spacing: 0) {
                    ForEach(trophies.indices, id: \.self) { item in
                        Button {
                            index = item
                            angle = 0
                        } label: {
                            Circle()
                                .fill(item == index ? Theme.ink : Theme.ink.opacity(0.3))
                                .frame(width: 6, height: 6)
                                .frame(width: 14, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .watchStage(UnitPoint(x: 0.5, y: 0.38), for: .navigation)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(current.title), \(current.subtitle). \(current.engravedHeadline). \(current.engravedDetail).")
        .accessibilityIdentifier("watch.trophies")
    }

    private var outline: String { badge.map(MedalPicture.outline(ofBadge:)) ?? "reign" }

    @ViewBuilder
    private var front: some View {
        if let badge {
            MedalPicture(name: badge, outline: outline)
        } else {
            WatchBelt()
        }
    }

    private var back: some View {
        let lines = VStack(spacing: 2) {
            Text(current.engravedHeadline)
                .font(.caption.weight(.bold))
            Text(current.engravedDetail)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(Color(hex: 0x57360A))
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        return MedalPicture(name: "back-\(outline)", outline: outline)
            .overlay { lines.padding(24) }
    }
}
