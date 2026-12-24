import CompetitionCore
import SwiftUI

struct HomeTourView: View {
    enum Step: Int, CaseIterable {
        case rings, match, challenge, friends, history, account

        var title: String {
            switch self {
            case .rings: "The logo is a button"
            case .match: "This is a match"
            case .challenge: "Start a match"
            case .friends: "Find your friends"
            case .history: "Every result is kept"
            case .account: "This is you"
            }
        }

        var detail: String {
            switch self {
            case .rings: "It refreshes your scores and shows today’s rings."
            case .match: "Seven days, most points wins. Amber is always you. Tap a match to see each day."
            case .challenge: "Share your link, pick a friend, or practice against a bot."
            case .friends: "Search by name or username. Friends are one tap to challenge."
            case .history: "Your record against each person, and who holds the belt."
            case .account: "Your challenge link, notifications and privacy. Replay this tour here any time."
            }
        }

        var prompt: String {
            switch self {
            case .rings: "Tap the logo"
            case .match: "Tap the match"
            case .challenge: "Tap +"
            case .friends: "Tap Friends"
            case .history: "Tap History"
            case .account: "Tap your photo"
            }
        }
    }

    let name: String
    let finish: () -> Void

    @State private var step = Step.rings
    @State private var match: LocalCompetitionPresentation
    @State private var isLogoUpdating = false
    @State private var isRingsPresented = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(name: String, finish: @escaping () -> Void) {
        self.name = name
        self.finish = finish
        _match = State(initialValue: HomeTourSample.match(name: name))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Button { tapped(.match) } label: {
                        CompetitionScoreStage(competition: match)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(CompetitionPressButtonStyle())
                    .accessibilityIdentifier("tour.match")
                    .tourTarget(.match, step: step, radius: Theme.stageRadius)

                    Button { tapped(.history) } label: { historyRow }
                        .buttonStyle(CompetitionPressButtonStyle())
                        .accessibilityIdentifier("tour.history")
                        .tourTarget(.history, step: step, radius: Theme.cardRadius)

                    Text("Sample match. Yours will show here.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .pageEdge()
            .onChange(of: step) { _, step in
                withAnimation(reduceMotion ? nil : Motion.fade) {
                    proxy.scrollTo(step, anchor: step == .history ? UnitPoint(x: 0.5, y: 0.86) : .top)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { bar }
        .overlayPreferenceValue(HomeTourSpotKey.self) { spot in
            GeometryReader { proxy in
                if let spot { HomeTourSpotlight(frame: proxy[spot.bounds], radius: spot.radius) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { coach }
        .background(Theme.ground)
        .sheet(isPresented: $isRingsPresented, onDismiss: advance) {
            CompetitionTodayRingsSheet(competitions: [match], activity: nil, loadActivity: {})
        }
        .sensoryFeedback(.selection, trigger: step)
        .environment(\.openCompetitionProfile, nil)
        .interactiveDismissDisabled()
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: isGlass ? 10 : 3) {
            HStack(spacing: 0) {
                Button { tapped(.rings) } label: {
                    BrandMark(spins: isLogoUpdating)
                        .frame(height: 26)
                        .frame(width: 52, height: 44)
                        .contentShape(Capsule())
                }
                .accessibilityLabel("Today’s rings")
                .accessibilityIdentifier("tour.logo")
                .tourTarget(.rings, step: step, radius: 22)
                .background(barFill, in: Capsule())
                Spacer()
                HStack(spacing: isGlass ? 0 : 12) {
                    CompetitionChallengeButton { tapped(.challenge) }
                        .frame(width: 48, height: 44)
                        .accessibilityIdentifier("tour.challenge")
                        .tourTarget(.challenge, step: step, radius: 22)
                    FriendsToolbarButton(requestCount: 0) { tapped(.friends) }
                        .frame(width: 52, height: 44)
                        .accessibilityIdentifier("tour.friends")
                        .tourTarget(.friends, step: step, radius: 22)
                    Button { tapped(.account) } label: {
                        PersonAvatar(name: name, size: 34, isYou: true)
                            .frame(width: 48, height: 44)
                            .contentShape(Capsule())
                    }
                    .accessibilityLabel("Account")
                    .accessibilityIdentifier("tour.account")
                    .tourTarget(.account, step: step, radius: 22)
                }
                .font(.title3)
                .background(barFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.leading, isGlass ? 0 : -10)
            .padding(.trailing, isGlass ? 0 : -7)
            if !dynamicTypeSize.isAccessibilitySize {
                Text("Home")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.ink)
                    .accessibilityHidden(true)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 16)
        .padding(.top, isGlass ? 6 : 0)
        .padding(.bottom, isGlass ? 10 : 12)
        .background(Theme.ground)
    }

    private var isGlass: Bool {
        if #available(iOS 26, *) { true } else { false }
    }

    private var barFill: Color { isGlass ? Theme.panel : .clear }

    private var historyRow: some View {
        HStack(spacing: 14) {
            PersonAvatar(name: "Alex", size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text("History")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text("Alex \(Text(verbatim: "2–1").fontWeight(.semibold))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 8)
            DisclosureChevron()
        }
        .padding(.horizontal, Theme.cardInset)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
        .themePanel()
        .contentShape(Rectangle())
    }

    private var coach: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Tour · \(step.rawValue + 1) of \(Step.allCases.count)")
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Button("Skip", action: finish)
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
                    .padding(.vertical, -12)
                    .accessibilityIdentifier("tour.skip")
            }
            .foregroundStyle(Theme.secondary)
            Text(step.title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("tour.title")
            Text(step.detail)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { tapped(step) } label: {
                Label(step.prompt, systemImage: "hand.tap.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .padding(.bottom, -12)
            .accessibilityIdentifier("tour.next")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .foregroundStyle(Theme.ink)
        .buttonStyle(.plain)
        .padding(20)
        .frame(maxWidth: 480, alignment: .leading)
        .stage(light: UnitPoint(x: 0.12, y: 0.2), strength: 0.22, radius: 200)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            Theme.ground
                .overlay(.black.opacity(0.5))
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: 24)
                        Color.black
                    }
                }
                .padding(.top, -24)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
        .moving(Motion.fade, value: step)
    }

    private func tapped(_ target: Step) {
        guard target == step else { return }
        guard target == .rings else { return advance() }
        guard !isLogoUpdating else { return }
        isLogoUpdating = true
        Task {
            try? await Task.sleep(for: .seconds(0.75))
            isLogoUpdating = false
            isRingsPresented = true
        }
    }

    private func advance() {
        if let next = Step(rawValue: step.rawValue + 1) {
            step = next
        } else {
            finish()
        }
    }
}

private struct HomeTourSpot {
    let bounds: Anchor<CGRect>
    let radius: CGFloat
}

private struct HomeTourSpotKey: PreferenceKey {
    static let defaultValue: HomeTourSpot? = nil

    static func reduce(value: inout HomeTourSpot?, nextValue: () -> HomeTourSpot?) {
        value = value ?? nextValue()
    }
}

private struct HomeTourSpotlight: View {
    private static let gap: CGFloat = 5

    let frame: CGRect
    let radius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFaded = false

    var body: some View {
        let spot = frame.insetBy(dx: -Self.gap, dy: -Self.gap)
        ZStack {
            HomeTourShade(spot: spot, radius: radius + Self.gap)
                .fill(.black.opacity(0.5), style: FillStyle(eoFill: true))
            HomeTourShade(spot: spot, radius: radius + Self.gap, isEdge: true)
                .stroke(.white, lineWidth: 2.5)
                .opacity(isFaded ? 0.35 : 1)
        }
        .moving(Motion.settle, value: spot)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever()) { isFaded = true }
        }
    }
}

private struct HomeTourShade: Shape {
    var spot: CGRect
    var radius: CGFloat
    var isEdge = false

    var animatableData: AnimatablePair<CGRect.AnimatableData, CGFloat> {
        get { AnimatablePair(spot.animatableData, radius) }
        set {
            spot.animatableData = newValue.first
            radius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = isEdge ? Path() : Path(rect.insetBy(dx: -400, dy: -400))
        path.addRoundedRect(
            in: spot, cornerSize: CGSize(width: radius, height: radius), style: .continuous
        )
        return path
    }
}

private extension View {
    func tourTarget(_ target: HomeTourView.Step, step: HomeTourView.Step, radius: CGFloat) -> some View {
        anchorPreference(key: HomeTourSpotKey.self, value: .bounds) { bounds in
            target == step ? HomeTourSpot(bounds: bounds, radius: radius) : nil
        }
        .id(target)
    }
}

enum HomeTourSample {
    static func match(name: String, now: Date = .now) -> LocalCompetitionPresentation {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let zone = calendar.timeZone.identifier
        let scores: [(you: Double, them: Double)] = [(412, 430), (455, 401), (380, 350), (199, 172)]
        let days = (0..<7).compactMap { index -> LocalCompetitionDayPresentation? in
            guard let date = calendar.date(byAdding: .day, value: index - 3, to: now) else { return nil }
            let parts = calendar.dateComponents([.era, .year, .month, .day], from: date)
            guard let era = parts.era, let year = parts.year, let month = parts.month, let day = parts.day,
                  let competitionDay = try? CompetitionDay(
                      era: era, year: year, month: month, day: day, timeZoneIdentifier: zone
                  )
            else { return nil }
            let score = index < scores.count ? scores[index] : nil
            return LocalCompetitionDayPresentation(
                day: competitionDay,
                ordinal: index + 1,
                ownerAcceptedPoints: score?.you,
                ownerLatestAvailability: score == nil ? .notYetOccurred : .observed,
                opponentRevealedPoints: score?.them,
                ownerAcceptedSnapshot: index == 3 ? todaySnapshot : nil,
                ownerLatestSnapshot: index == 3 ? todaySnapshot : nil
            )
        }
        return LocalCompetitionPresentation(
            id: CompetitionID(UUID()),
            ownerDisplayName: name,
            opponentDisplayName: "Alex",
            opponentIdentity: "tour:alex",
            lifecycle: .active(dayOrdinal: 4),
            acceptedConfiguration: nil,
            userPoints: scores.map(\.you).reduce(0, +),
            opponentPoints: scores.map(\.them).reduce(0, +),
            days: days,
            currentDayOrdinal: 4,
            lastRefresh: nil,
            tally: nil,
            terminalResult: nil,
            evaluatedAt: now,
            timeZoneIdentifier: zone,
            lastSuccessfulFullWindowRefreshAt: now
        )
    }

    private static var todaySnapshot: ActivitySnapshot? {
        guard let move = try? ActivityRingReading(value: 310, goal: 500),
              let exercise = try? ActivityRingReading(value: 21, goal: 30),
              let stand = try? ActivityRingReading(value: 8, goal: 12)
        else { return nil }
        return ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .standHours,
            move: move,
            exercise: exercise,
            standOrRoll: stand,
            pauseState: .running
        )
    }
}
