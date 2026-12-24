import CompetitionCore
import SwiftUI

let competitionJudgesAreOn: Bool = {
    #if DEBUG
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains(where: { $0.hasSuffix("-competition-test-lab") }) {
        return arguments.contains("--judges-decision")
    }
    #endif
    return true
}()

let competitionCeremonyDelay = 0.4

@MainActor
var competitionHidesStatusBar: Bool {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    return (scene?.keyWindow?.safeAreaInsets.top ?? 0) > 24
}

struct CompetitionJudgesBout: Equatable {
    struct Fighter: Equatable {
        let name: String
        var photo: UUID? = nil
        var isYou = false
        var isBot = false
        let side: Int
    }

    struct Side: Equatable {
        let label: String
        let isYours: Bool
        let place: Int
        let total: Double
        let cards: [[Double?]]

        func cardTotal(_ ring: Int) -> Double? {
            guard cards.indices.contains(ring), cards[ring].count == 7, cards[ring].allSatisfy({ $0 != nil })
            else { return nil }
            return (cards[ring].compactMap { $0 }.reduce(0, +) * 100).rounded() / 100
        }
    }

    enum Format: Equatable { case duel, freeForAll, doubles }

    let format: Format
    let fighters: [Fighter]
    let sides: [Side]
    let label: String

    var winners: [Int] { sides.indices.filter { sides[$0].place == 1 } }
    var isDraw: Bool { winners.count != 1 }
    var yoursWon: Bool { !isDraw && sides[winners[0]].isYours }

    var title: String {
        guard format != .duel else {
            return competitionResultHeadline(
                outcome: isDraw ? .tie : yoursWon ? .win : .loss,
                opponentDisplayName: sides.first { !$0.isYours }?.label ?? ""
            )
        }
        guard !isDraw, let winner = winners.first else { return "It’s a draw" }
        guard sides[winner].isYours else { return "\(sides[winner].label) won" }
        return format == .doubles ? "Your team won" : "You won"
    }
}

func competitionJudgesVerdict(winner: [Double], rest: [[Double]]) -> String {
    var wins = 0, even = 0
    for ring in 0..<3 {
        let best = rest.map { $0[ring] }.max() ?? -.infinity
        if winner[ring] > best + 0.001 { wins += 1 } else if winner[ring] > best - 0.001 { even += 1 }
    }
    if wins == 3 { return "Unanimous decision" }
    if wins == 2 { return even == 1 ? "Majority decision" : "Split decision" }
    return "By total points"
}

extension CompetitionJudgesBout {
    init(_ competition: LocalCompetitionPresentation) {
        let decision = competitionJudgesDecision(
            days: competition.days, you: competition.userPoints, them: competition.opponentPoints
        )
        self.init(
            format: .duel,
            fighters: [
                Fighter(name: competition.ownerDisplayName, isYou: true, side: 0),
                Fighter(
                    name: competition.opponentDisplayName, photo: competition.opponentProfileID,
                    isBot: competition.isPractice, side: 1
                ),
            ],
            sides: [
                Side(label: "You", isYours: true, place: decision.outcome == .loss ? 2 : 1,
                     total: competition.userPoints, cards: decision.cards.map(\.you)),
                Side(label: competition.opponentDisplayName, isYours: false,
                     place: decision.outcome == .win ? 2 : 1,
                     total: competition.opponentPoints, cards: decision.cards.map(\.them)),
            ],
            label: decision.label
        )
    }

    init?(_ match: GroupMatchPresentation) {
        guard let rows = match.frozenStandings else { return nil }
        let isDoubles = match.format == .doubles
        let viewerTeam = match.viewer.team
        func rank(_ seat: GroupMatchSeat) -> Int {
            seat.id == match.viewerSeatID ? 0 : isDoubles && seat.team == viewerTeam ? 1 : seat.number + 1
        }
        let seats = match.seats.sorted { rank($0) < rank($1) }
        func subject(_ seat: GroupMatchSeat) -> MatchStandingSubject {
            isDoubles ? .team(seat.team ?? 0) : .seat(seat.id)
        }
        var subjects: [MatchStandingSubject] = []
        for seat in seats where !subjects.contains(subject(seat)) { subjects.append(subject(seat)) }
        func members(_ of: MatchStandingSubject) -> [GroupMatchSeat] {
            seats.filter { subject($0) == of }
        }
        func points(_ side: MatchStandingSubject, ring: Int, ordinal: Int) -> Double? {
            var sum = 0
            for seat in members(side) {
                if let cutoff = match.configuration.leaveCutoffs[seat.id], ordinal > cutoff { continue }
                guard let rings = match.rings.first(where: { $0.seatID == seat.id && $0.ordinal == ordinal }),
                      rings.centipoints.count == 3 else { return nil }
                sum += rings.centipoints[ring]
            }
            return Double(sum) / 100
        }
        var sides: [Side] = []
        for side in subjects {
            guard let row = rows.first(where: { $0.subject == side }) else { return nil }
            sides.append(Side(
                label: match.name(of: side),
                isYours: side == match.viewerSubject,
                place: row.place,
                total: Double(row.centipoints) / 100,
                cards: (0..<3).map { ring in (1...7).map { points(side, ring: ring, ordinal: $0) } }
            ))
        }
        self.init(
            format: isDoubles ? .doubles : .freeForAll,
            fighters: seats.map { seat in
                Fighter(
                    name: seat.name, photo: seat.profileID, isYou: seat.id == match.viewerSeatID, isBot: seat.isBot,
                    side: subjects.firstIndex(of: subject(seat)) ?? 0
                )
            },
            sides: sides,
            label: Self.label(sides)
        )
    }

    static func label(_ sides: [Side]) -> String {
        let first = sides.indices.filter { sides[$0].place == 1 }
        guard first.count == 1, let winner = first.first else { return "Draw" }
        let totals = sides.map { side in (0..<3).compactMap { side.cardTotal($0) } }
        for (side, cards) in zip(sides, totals) {
            guard cards.count == 3, abs(cards.reduce(0, +) - side.total) < 0.001 else { return "By total points" }
        }
        var rest = totals
        rest.remove(at: winner)
        return competitionJudgesVerdict(winner: totals[winner], rest: rest)
    }
}

struct CompetitionJudgesClock: Equatable {
    var cuts: [Int: Double] = [:]
    var raise = 0.8
}

extension CompetitionJudgesBout {
    var clock: CompetitionJudgesClock {
        guard format == .freeForAll else { return CompetitionJudgesClock() }
        var clock = CompetitionJudgesClock()
        for (step, place) in Set(sides.map(\.place)).filter({ $0 > 1 }).sorted(by: >).enumerated() {
            clock.cuts[place] = 0.4 + 0.6 * Double(step)
        }
        clock.raise = (clock.cuts.values.max() ?? 0) + 0.9
        return clock
    }

    var isJudged: Bool {
        (0..<3).allSatisfy { ring in sides.allSatisfy { $0.cardTotal(ring) != nil } }
    }

    func runningTotal(_ side: Int, after cards: Int) -> Double {
        guard cards > 0 else { return 0 }
        guard isJudged, cards < 3 else { return sides[side].total }
        return (0..<cards).compactMap { sides[side].cardTotal($0) }.reduce(0, +)
    }

    func ranking(after cards: Int) -> [Int] {
        guard cards < (isJudged ? 3 : 1) else {
            return sides.indices.sorted { (sides[$0].place, $0) < (sides[$1].place, $1) }
        }
        return sides.indices.sorted {
            (-runningTotal($0, after: cards), $0) < (-runningTotal($1, after: cards), $1)
        }
    }
}

private struct StampHit: ViewModifier {
    let trigger: Bool
    let isOn: Bool
    var squeeze = 0.0
    var shift: CGFloat = 0

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, hit in
            view
                .scaleEffect(isOn ? 1 - squeeze * hit : 1)
                .offset(y: isOn ? shift * CGFloat(hit) : 0)
        } keyframes: { _ in
            LinearKeyframe(0, duration: VersusClock.slam)
            MoveKeyframe(1)
            SpringKeyframe(0, duration: 0.4, spring: .init(duration: 0.3, bounce: 0.4))
        }
    }
}

private struct Arrival: ViewModifier {
    let hasArrived: Bool
    let step: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: hasArrived || reduceMotion ? 0 : 14)
            .opacity(hasArrived ? 1 : 0)
            .animation(Motion.beat(step), value: hasArrived)
    }
}

private struct SlashLine: Shape {
    func path(in rect: CGRect) -> Path {
        let lean = rect.height * tan(12 * .pi / 180) / 2
        return Path {
            $0.addLines([
                CGPoint(x: rect.midX + lean, y: rect.minY), CGPoint(x: rect.midX - lean, y: rect.maxY),
            ])
        }
    }
}

private struct JudgesSeats: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]

    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct CompetitionJudgesReveal: View {
    private enum Stage: Int { case seal, cards, lightsOut, winner }

    private static let picture: CGFloat = 152
    private static let stamp = 3
    private static let handover = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.18)),
        removal: .opacity.animation(.easeOut(duration: 0.14))
    )
    private static let judges = [
        ("Move", Theme.ringMove), ("Exercise", Theme.ringExercise), ("Stand", Theme.ringStand),
    ]

    let bout: CompetitionJudgesBout
    var seats: PortraitSeats? = nil
    var leadsToBelt = false
    let onFinished: () -> Void
    let onSkip: () -> Void
    let onBackground: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 60
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 64
    @ScaledMetric(relativeTo: .largeTitle) private var finalSize: CGFloat = 40
    @State private var stage = Stage.seal
    @State private var hasArrived = false
    @State private var charge = 0.0
    @State private var isPressing = false
    @State private var isOpen = false
    @State private var tapOpens = false
    @State private var landed = 0
    @State private var isStamped = false
    @State private var cut = Int.max
    @State private var hasBurst = false
    @State private var isLeaving = false
    @State private var ticks = 0
    @State private var thuds = 0

    var body: some View {
        ZStack {
            if stage == .seal { seal.transition(Self.handover) }
            if stage == .cards || stage == .lightsOut { cards.transition(Self.handover) }
            if stage == .winner { hero.transition(Self.handover) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) {
            if hasBurst, bout.yoursWon, !reduceMotion { burst }
        }
        .backgroundPreferenceValue(JudgesSeats.self) {
            light($0)
                .opacity(hasArrived ? 1 : 0)
                .animation(Motion.sweep, value: hasArrived)
        }
        .overlayPreferenceValue(JudgesSeats.self) {
            faces($0)
                .scaleEffect(hasArrived || reduceMotion ? 1 : 0.86)
                .opacity(hasArrived ? 1 : 0)
                .animation(reduceMotion ? Motion.fade : Motion.pop, value: hasArrived)
        }
        .overlay { flash }
        .overlay(alignment: .topTrailing) { skipButton }
        .opacity(isLeaving && leadsToBelt ? 0 : 1)
        .background { Color.black.ignoresSafeArea() }
        .contentShape(Rectangle())
        .onTapGesture { if stage != .seal { skip() } }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(competitionHidesStatusBar)
        .onAppear { hasArrived = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.judges.reveal")
        .sensoryFeedback(.impact(weight: .light), trigger: ticks)
        .sensoryFeedback(.impact(weight: .heavy), trigger: thuds)
        .task {
            guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            tapOpens = true
        }
        .task(id: isPressing) {
            guard isPressing else { return }
            for _ in 0..<3 {
                guard (try? await Task.sleep(for: .seconds(0.26))) != nil else { return }
                ticks += 1
            }
        }
        .task(id: isOpen) {
            guard isOpen, (try? await run()) != nil else { return }
            onFinished()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                Sounds.stop()
                onBackground()
            }
        }
    }

    private func run() async throws {
        func pause(_ seconds: Double) async throws {
            try await Task.sleep(for: .seconds(seconds))
        }
        try await pause(0.08)
        thuds += 1
        try await pause(0.04)
        withAnimation(reduceMotion ? Motion.fade : .smooth(duration: 0.65)) { stage = .cards }
        try await pause(0.7)
        for card in 1...(bout.isJudged ? 3 : 1) {
            withAnimation(reduceMotion ? nil : Motion.sweep) { landed = card }
            Sounds.play(.total, in: 0.2)
            try await pause(0.2)
            ticks += 1
            try await pause(0.75)
        }
        withAnimation(
            reduceMotion ? Motion.fade : .timingCurve(VersusClock.slamCurve, duration: VersusClock.slam)
        ) {
            isStamped = true
        }
        Sounds.play(.stamp, in: reduceMotion ? 0 : VersusClock.slam)
        try await pause(VersusClock.slam)
        thuds += 1
        try await pause(1.1)

        let clock = bout.clock
        Sounds.play(.clear)
        if bout.yoursWon { Sounds.play(.cheer, in: clock.raise + 0.28) }
        withAnimation(Motion.fade) { stage = .lightsOut }
        var now = 0.0
        for (place, beat) in clock.cuts.sorted(by: { $0.value < $1.value }) {
            try await pause(beat - now)
            now = beat
            withAnimation(Motion.fade) { cut = place }
            thuds += 1
        }
        try await pause(clock.raise - now)
        withAnimation(reduceMotion ? Motion.fade : .spring(duration: 0.6, bounce: 0.24)) { stage = .winner }
        try await pause(0.28)
        thuds += 1
        hasBurst = true
        try await pause(1.82)
        let leave = leadsToBelt ? 0.35 : 0.2
        withAnimation(leadsToBelt ? .easeIn(duration: leave) : Motion.fade) { isLeaving = true }
        try await pause(leave)
    }

    private func open() {
        guard stage == .seal, !isOpen else { return }
        isOpen = true
        withAnimation(Motion.press) { charge = 1 }
        Sounds.play(.final, in: 0.08)
    }

    private func press(_ pressing: Bool) {
        guard !isOpen else { return }
        isPressing = pressing
        withAnimation(pressing ? .linear(duration: 0.9) : Motion.settle) { charge = pressing ? 1 : 0 }
    }

    private func skip() {
        Sounds.stop()
        if stage == .winner { onFinished() } else { onSkip() }
    }

    private var skipButton: some View {
        Button(action: skip) {
            Text("Skip")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .padding(.trailing, 20)
        .padding(.top, 4)
        .opacity(stage == .winner ? 0 : 1)
        .accessibilityLabel("Skip reveal")
        .accessibilityIdentifier("competition.judges.skip")
    }

    private var isPaired: Bool { bout.format == .doubles }
    private var isRace: Bool { bout.sides.count > 2 }

    private func members(_ side: Int) -> [Int] {
        bout.fighters.indices.filter { bout.fighters[$0].side == side }
    }

    private func seat(_ fighter: Int, size: CGFloat) -> some View {
        Color.clear
            .frame(width: size, height: size)
            .anchorPreference(key: JudgesSeats.self, value: .bounds) { [fighter: $0] }
    }

    private func seat(_ fighter: Int, picture: CGFloat) -> some View {
        seat(fighter, size: bout.fighters[fighter].isYou ? PersonAvatar.size(aroundPicture: picture) : picture)
    }

    private func group(_ side: Int, picture: CGFloat) -> some View {
        HStack(spacing: -picture * 0.24) {
            ForEach(members(side), id: \.self) { seat($0, picture: picture) }
        }
        .frame(height: PersonAvatar.size(aroundPicture: picture))
    }

    private func slash(height: CGFloat, opacity: Double) -> some View {
        SlantedBar()
            .fill(Theme.ink.opacity(opacity))
            .frame(width: 2.5, height: height)
    }

    @ViewBuilder
    private var seal: some View {
        if dynamicTypeSize.isAccessibilitySize {
            GeometryReader { proxy in
                ScrollView {
                    sealPage.frame(minHeight: proxy.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        } else {
            sealPage
        }
    }

    private var sealPage: some View {
        let hold = Text(tapOpens ? "Hold or Tap to Open" : "Hold to Open")
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 56)
        return VStack(spacing: 0) {
            Spacer(minLength: 56)
            sealed
            VStack(spacing: 6) {
                Text("The decision is in")
                    .font(.score(size: headlineSize * 0.9))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text("Three rings. Three judges.")
                    .font(.title3)
                    .foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 36)
            .modifier(Arrival(hasArrived: hasArrived, step: 0))
            Spacer(minLength: 24)
            hold
                .foregroundStyle(Theme.ink)
                .background(Theme.control)
                .overlay {
                    hold
                        .foregroundStyle(Theme.onInk)
                        .background(Theme.ink)
                        .mask(alignment: .leading) {
                            GeometryReader { proxy in
                                let width = proxy.size.width + 80
                                SlantedBar()
                                    .frame(width: width)
                                    .offset(x: charge * (width - 30) - width - 10)
                            }
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .scaleEffect(isPressing && !reduceMotion ? 0.98 : 1)
                .animation(Motion.press, value: isPressing)
                .modifier(Arrival(hasArrived: hasArrived, step: 2))
        }
        .padding(.horizontal, 16)
        .bottomRoom()
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.9, maximumDistance: 60, perform: open, onPressingChanged: press)
        .onTapGesture { if tapOpens || voiceOver { open() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hold to Open")
        .accessibilityHint("Opens the judges’ decision")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityIdentifier("competition.judges.seal")
    }

    private var sealed: some View {
        let picture: CGFloat = isRace ? 92 : isPaired ? 82 : 128
        let height: CGFloat = isRace ? 268 : 220
        return HStack(spacing: 0) {
            Group {
                if isRace {
                    column([0, 2], picture: picture)
                } else {
                    group(0, picture: picture).offset(y: -18)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            slash(height: height, opacity: 0.28)
                .overlay {
                    SlashLine()
                        .trim(from: 0.5 - charge / 2, to: 0.5 + charge / 2)
                        .stroke(.white, lineWidth: 4)
                        .shadow(color: .white, radius: 4)
                        .shadow(color: Theme.spotlight, radius: 16)
                        .shadow(color: Theme.spotlight, radius: 26)
                }
                .modifier(Arrival(hasArrived: hasArrived, step: 0))
                .padding(.horizontal, 24)
            Group {
                if isRace {
                    column([1, 3], picture: picture)
                } else {
                    group(1, picture: picture).offset(y: 18)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func column(_ fighters: [Int], picture: CGFloat) -> some View {
        let isLeading = fighters[0] == 0
        return VStack(spacing: 26) {
            ForEach(Array(fighters.filter(bout.fighters.indices.contains).enumerated()), id: \.element) { row, fighter in
                seat(fighter, picture: picture)
                    .offset(x: (row == 0 ? 1 : -1) * 12)
            }
        }
        .offset(y: isLeading ? -16 : 16)
    }

    private var flash: some View {
        let isStill = reduceMotion
        return RadialGradient(
            colors: [.white, Theme.spotlight.opacity(0.5), Theme.spotlight.opacity(0)],
            center: .center, startRadius: 0, endRadius: 330
        )
        .blendMode(.plusLighter)
        .keyframeAnimator(initialValue: 0.0, trigger: isOpen) { glow, amount in
            glow.opacity(isStill ? 0 : amount)
        } keyframes: { _ in
            CubicKeyframe(0.55, duration: 0.08)
            CubicKeyframe(0, duration: 0.5)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var cards: some View {
        GeometryReader { proxy in
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: 0) {
                        if isRace {
                            race
                        } else {
                            scoreboard
                            scorecards
                                .opacity(stage == .lightsOut ? 0 : 1)
                                .modifier(StampHit(trigger: isStamped, isOn: !reduceMotion, shift: 4))
                                .padding(.top, 28)
                        }
                        ZStack {
                            if isStamped {
                                Text(bout.label)
                                    .font(.score(size: headlineSize * 0.86))
                                    .foregroundStyle(Theme.ink)
                                    .multilineTextAlignment(.center)
                                    .minimumScaleFactor(0.6)
                                    .transition(
                                        reduceMotion
                                            ? .opacity
                                            : .scale(scale: 1.7)
                                                .combined(with: .opacity.animation(.easeOut(duration: 0.06)))
                                    )
                                    .accessibilityIdentifier("competition.judges.stamp")
                            }
                        }
                        .modifier(StampHit(trigger: isStamped, isOn: !reduceMotion, squeeze: 0.06))
                        .id(Self.stamp)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .padding(.top, 28)
                        .opacity(stage == .lightsOut ? 0 : 1)
                    }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 52)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: landed) { _, card in follow(card - 1, in: scroller) }
                .onChange(of: isStamped) { follow(Self.stamp, in: scroller) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(stage == .lightsOut ? "competition.judges.stage" : "competition.judges.cards")
    }

    private func follow(_ id: Int, in scroller: ScrollViewProxy) {
        guard dynamicTypeSize.isAccessibilitySize else { return }
        withAnimation(reduceMotion ? nil : Motion.settle) { scroller.scrollTo(id, anchor: .bottom) }
    }

    private var scoreboard: some View {
        HStack(alignment: .top, spacing: 0) {
            corner(0)
            slash(height: 88, opacity: 0.22)
                .padding(.top, 6)
            corner(1)
        }
    }

    private func corner(_ index: Int) -> some View {
        let side = bout.sides[index]
        let total = bout.runningTotal(index, after: landed)
        return VStack(spacing: 0) {
            group(index, picture: isPaired ? 70 : 84)
            Text(side.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
            Text(competitionPointsText(total, locale: locale))
                .font(.score(size: totalSize).monospacedDigit())
                .foregroundStyle(side.isYours ? Theme.youFill : Theme.ink)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: total))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, -4)
        }
        .frame(maxWidth: .infinity)
        .opacity(stage == .lightsOut ? 0.4 : 1)
        .accessibilityElement(children: .combine)
    }

    private var scorecards: some View {
        let totals = (0..<3).map { ring in bout.sides.map { $0.cardTotal(ring) } }
        let maximum = totals.flatMap { $0 }.compactMap { $0 }.max() ?? 0
        return VStack(alignment: .leading, spacing: 24) {
            if bout.isJudged {
                ForEach(0..<3, id: \.self) { ring in
                    let isLanded = landed > ring
                    CompetitionComparisonRow(
                        title: "Judge \(Self.judges[ring].0)",
                        you: isLanded ? totals[ring][0] : nil,
                        them: isLanded ? totals[ring][1] : nil,
                        maximum: maximum,
                        youText: isLanded ? nil : " ",
                        themText: isLanded ? nil : " ",
                        marker: Self.judges[ring].1,
                        isGrown: isLanded,
                        isStrong: isLanded,
                        opponentName: bout.sides[1].label
                    )
                    .id(ring)
                }
            } else {
                Text("Ring breakdown unavailable")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .themePanel()
    }

    private var race: some View {
        let order = bout.ranking(after: landed)
        let top = max(bout.sides.map(\.total).max() ?? 0, 1)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { ring in
                    HStack(spacing: 7) {
                        SlantedBar().fill(Self.judges[ring].1).frame(width: 9, height: 11)
                        Text(Self.judges[ring].0)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityLabel("Judge \(Self.judges[ring].0)")
                    }
                    .opacity(landed > ring || !bout.isJudged ? 1 : 0.32)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 18)
            .opacity(stage == .lightsOut ? 0 : 1)
            ForEach(order, id: \.self) { index in
                lane(index, place: (order.firstIndex(of: index) ?? 0) + 1, top: top)
            }
        }
    }

    private func lane(_ index: Int, place: Int, top: Double) -> some View {
        let side = bout.sides[index]
        let total = bout.runningTotal(index, after: landed)
        let isOut = side.place >= cut
        return HStack(spacing: 14) {
            Text("\(landed == (bout.isJudged ? 3 : 1) ? side.place : place)")
                .font(.score(.title2))
                .foregroundStyle(side.isYours ? Theme.youFill : Theme.secondary)
                .frame(minWidth: 16, alignment: .leading)
                .opacity(landed > 0 ? 1 : 0)
            seat(members(index).first ?? index, picture: 52)
                .frame(width: PersonAvatar.size(aroundPicture: 52))
            VStack(alignment: .leading, spacing: 8) {
                Text(side.label)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        SlantedBar().fill(Theme.ink.opacity(0.13))
                        SlantedBar()
                            .fill(side.isYours ? Theme.youFill : Theme.ink)
                            .frame(width: proxy.size.width * CGFloat(total / top))
                            .opacity(total > 0 ? 1 : 0)
                    }
                }
                .frame(height: 7)
            }
            Text(competitionPointsText(total, locale: locale))
                .font(.score(size: totalSize * 0.55).monospacedDigit())
                .foregroundStyle(side.isYours ? Theme.youFill : Theme.ink)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: total))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(minWidth: 70, alignment: .trailing)
        }
        .frame(minHeight: 84)
        .opacity(isOut ? 0.14 : 1)
        .accessibilityElement(children: .combine)
    }

    private var hero: some View {
        VStack(spacing: 0) {
            portraits
            Text(bout.title)
                .font(.score(size: headlineSize))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .padding(.top, bout.format == .duel ? 20 : 18)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("competition.judges.winner")
                .opacity(isLeaving && bout.format != .duel && !bout.yoursWon ? 0 : 1)
            if bout.format == .duel {
                finalScore
                    .padding(.top, 2)
            }
            Text(bout.label)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .padding(.top, bout.format == .duel ? 8 : 0)
                .opacity(isLeaving ? 0 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, heroTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.judges.payoff")
    }

    @ViewBuilder
    private var portraits: some View {
        let order = bout.ranking(after: 3)
        let winners = bout.winners
        switch bout.format {
        case .duel where bout.isDraw:
            HStack(spacing: -14) {
                seat(0, size: 132)
                seat(1, size: 124)
            }
            .frame(height: CompetitionResultView.winnerSize)
        case .duel:
            let winner = winners.first ?? 0
            ZStack {
                seat(1 - winner, size: 92).offset(x: 118, y: 40)
                seat(winner, size: CompetitionResultView.winnerSize - (winner == 0 ? 0 : 14))
            }
            .frame(height: CompetitionResultView.winnerSize)
        case .doubles where bout.isDraw:
            HStack(spacing: 18) {
                group(0, picture: 74)
                group(1, picture: 74)
            }
        case .doubles:
            let winner = winners.first ?? 0
            ZStack {
                ForEach(Array(members(1 - winner).enumerated()), id: \.element) { side, fighter in
                    seat(fighter, size: 62).offset(x: side == 0 ? -132 : 132, y: 40)
                }
                group(winner, picture: 116)
            }
            .frame(height: 136)
        case .freeForAll:
            let rest = Array(order.filter { !winners.contains($0) }.prefix(winners.count == 1 ? 2 : 0))
            HStack(alignment: .bottom, spacing: -10) {
                if let second = rest.first { seat(second, size: 82) }
                ForEach(winners, id: \.self) { seat($0, size: winners.count == 1 ? 142 : 104) }
                if rest.count > 1 { seat(rest[1], size: 82) }
            }
        }
    }

    private var finalScore: some View {
        let digits = competitionFinalFractionDigits(
            userPoints: bout.sides[0].total, opponentPoints: bout.sides[1].total
        )
        return HStack(spacing: 14) {
            Text(competitionPointsText(bout.sides[0].total, fractionDigits: digits, locale: locale))
                .foregroundStyle(Theme.youFill)
            SlantedBar()
                .fill(Theme.ink.opacity(0.28))
                .frame(width: 2, height: finalSize * 0.7)
                .accessibilityHidden(true)
            Text(competitionPointsText(bout.sides[1].total, fractionDigits: digits, locale: locale))
                .foregroundStyle(Theme.ink)
        }
        .font(.score(size: finalSize).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .combine)
    }

    private var heroTop: CGFloat {
        guard let top = seats?.frames[PortraitSeats.hero]?.minY, top >= 0 else { return 124 }
        return top
    }

    private var burst: some View {
        CompetitionWinBurst()
            .frame(width: 560, height: 700)
            .offset(y: heroTop + CompetitionResultView.winnerSize / 2 - 350)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
    }

    private func opacity(_ fighter: Int) -> Double {
        let place = bout.sides[bout.fighters[fighter].side].place
        switch stage {
        case .seal, .cards: return 1
        case .lightsOut: return isRace ? (place >= cut ? 0.14 : 1) : 0.4
        case .winner:
            if place == 1 { return 1 }
            guard !bout.isDraw || isRace else { return 1 }
            return switch bout.format {
            case .duel: 0.55
            case .doubles: 0.5
            case .freeForAll: 0.7
            }
        }
    }

    private func faces(_ seats: [Int: Anchor<CGRect>]) -> some View {
        GeometryReader { proxy in
            ForEach(bout.fighters.indices, id: \.self) { index in
                if let seat = seats[index] {
                    face(index, in: proxy[seat])
                }
            }
        }
        .compositingGroup()
        .id(reduceMotion ? stage.rawValue : 0)
        .transition(.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func face(_ index: Int, in frame: CGRect) -> some View {
        let fighter = bout.fighters[index]
        let size = fighter.isYou ? PersonAvatar.size(aroundPicture: Self.picture) : Self.picture
        let scale = max(frame.width / size, 0.01)
        return PersonAvatar(
            name: fighter.name, photo: fighter.photo, size: size,
            isYou: fighter.isYou, isBot: fighter.isBot
        )
        .opacity(opacity(index))
        .cutsOut(4 / scale, isBot: fighter.isBot)
        .scaleEffect(scale)
        .position(x: frame.midX, y: frame.midY)
        .zIndex(bout.sides[fighter.side].place == 1 ? 1 : 0)
        .transition(.opacity)
    }

    private func light(_ seats: [Int: Anchor<CGRect>]) -> some View {
        GeometryReader { proxy in
            let spot = spotlight(seats.mapValues { proxy[$0] }, in: proxy.size)
            WinnerLight()
                .scaleEffect(spot.scale)
                .opacity(spot.strength)
                .position(spot.centre)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func spotlight(
        _ frames: [Int: CGRect], in size: CGSize
    ) -> (centre: CGPoint, scale: Double, strength: Double) {
        let lit: [Int]
        let look: (scale: Double, strength: Double)
        switch stage {
        case .seal:
            lit = Array(frames.keys)
            look = (0.72 + 0.12 * charge, 0.7 + 0.5 * charge)
        case .cards, .lightsOut:
            let best = bout.sides.indices.map { bout.runningTotal($0, after: landed) }.max() ?? 0
            let leaders = bout.sides.indices.filter { bout.runningTotal($0, after: landed) == best }
            lit = leaders.flatMap(members)
            look = (0.6, stage == .cards ? 1 : 0)
        case .winner:
            lit = bout.winners.flatMap(members)
            look = (1, 1)
        }
        let centres = lit.compactMap { frames[$0] }
        guard !centres.isEmpty else {
            return (CGPoint(x: size.width / 2, y: size.height * 0.3), look.scale, 0)
        }
        let count = CGFloat(centres.count)
        return (
            CGPoint(
                x: centres.map(\.midX).reduce(0, +) / count, y: centres.map(\.midY).reduce(0, +) / count
            ),
            look.scale, look.strength
        )
    }
}

func competitionJudgesAnnouncement(_ bout: CompetitionJudgesBout) -> String {
    func names(_ side: Int) -> String {
        bout.fighters.filter { $0.side == side }.map { $0.isYou ? "you" : $0.name }.joined(separator: " and ")
    }
    let result: String
    if bout.isDraw {
        result = "It is a draw"
    } else if bout.yoursWon {
        result = "You win, \(bout.label.lowercased())"
    } else {
        let winner = bout.winners[0]
        let plural = bout.fighters.filter { $0.side == winner }.count > 1
        result = "\(names(winner)) \(plural ? "win" : "wins"), \(bout.label.lowercased())"
    }
    let scores = bout.sides.indices.map { "\(names($0)) \(competitionPointsText(bout.sides[$0].total))" }
    return "\(result), \(scores.joined(separator: ", "))."
}

extension View {
    func competitionGroupJudges(
        _ match: GroupMatchPresentation, seats: PortraitSeats, onFinished: @escaping () -> Void
    ) -> some View {
        modifier(CompetitionGroupJudges(match: match, seats: seats, onFinished: onFinished))
    }
}

private struct CompetitionGroupJudges: ViewModifier {
    let match: GroupMatchPresentation
    let seats: PortraitSeats
    let onFinished: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage(CompetitionMotionSeen.storageKey) private var seen = CompetitionMotionSeen()
    @State private var didStart = false
    @State private var isCovered = false
    @State private var isShowing = false
    @State private var playing: CompetitionJudgesBout?

    private var bout: CompetitionJudgesBout? {
        guard competitionJudgesAreOn, case .completed = match.lifecycle, !seen.hasSeen(.judges, match.id)
        else { return nil }
        return CompetitionJudgesBout(match)
    }

    func body(content: Content) -> some View {
        content
            .overlay { if isCovered || (!didStart && bout != nil && !voiceOver) { Color.black.ignoresSafeArea() } }
            .fullScreenCover(isPresented: $isShowing) {
                if let playing {
                    CompetitionJudgesReveal(
                        bout: playing, seats: seats, onFinished: finish, onSkip: finish, onBackground: finish
                    )
                    .presentationBackground(.black)
                }
            }
            .onAppear {
                guard !didStart else { return }
                didStart = true
                playing = bout
                if voiceOver || playing == nil {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { onFinished() }
                }
                guard let playing else { return }
                if voiceOver {
                    seen = seen.marking(.judges, match.id)
                    let text = competitionJudgesAnnouncement(playing)
                    Task {
                        try? await Task.sleep(for: .seconds(0.75))
                        AccessibilityNotification.Announcement(text).post()
                    }
                } else {
                    isCovered = true
                    Task {
                        try? await Task.sleep(for: .seconds(competitionCeremonyDelay))
                        present(true)
                    }
                }
            }
    }

    private func finish() {
        seen = seen.marking(.judges, match.id)
        isCovered = false
        present(false)
        onFinished()
    }

    private func present(_ shown: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isShowing = shown }
    }
}
