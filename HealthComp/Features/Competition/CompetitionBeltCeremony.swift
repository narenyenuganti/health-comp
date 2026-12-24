import AVFoundation
import CompetitionCore
import SwiftUI

struct CompetitionBeltCeremonyScript: Equatable, Identifiable {
    let clip: String
    let headline: String
    let title: String
    var detail: String? = nil
    var defenses: Int? = nil
    var isYours = true

    var id: String { clip }

    var announcement: String {
        ([headline, title, detail].compactMap { $0 } + [defenses.map(competitionDefensesText)].compactMap { $0 })
            .joined(separator: ". ")
    }
}

func competitionBeltCeremonyScript(
    _ event: CompetitionBeltEvent?,
    opponentName name: String
) -> CompetitionBeltCeremonyScript? {
    guard name != competitionFormerCompetitorName else { return nil }
    switch event {
    case .took(.you, nil, _):
        return .init(clip: "earned", headline: "AND NEW", title: "You took the belt")
    case let .took(.you, weeks?, defenses):
        return .init(
            clip: "taken",
            headline: "AND NEW",
            title: "You took the belt from \(name)",
            detail: "\(name)’s reign: \(competitionReignText(weeks: weeks, defenses: defenses))"
        )
    case let .took(.them, weeks?, defenses):
        return .init(
            clip: "lost",
            headline: "AND NEW",
            title: "\(name) took the belt",
            detail: "Your reign: \(competitionReignText(weeks: weeks, defenses: defenses))",
            isYours: false
        )
    case let .defended(.you, _, defenses):
        return .init(
            clip: "defended",
            headline: "AND STILL",
            title: competitionTitleDefenseText(defenses),
            defenses: defenses
        )
    default:
        return nil
    }
}

struct CompetitionBeltCeremonyClip {
    private struct Beat: Decodable {
        let t: TimeInterval
        let kind: String
    }
    private struct File: Decodable { let beats: [Beat] }

    let url: URL
    let settle: TimeInterval
    let impacts: [TimeInterval]

    init?(named name: String, in bundle: Bundle = .main) {
        guard let url = bundle.url(forResource: name, withExtension: "mp4"),
              let json = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: json),
              let beats = (try? JSONDecoder().decode([Beat].self, from: data))
                ?? (try? JSONDecoder().decode(File.self, from: data).beats),
              let settle = beats.filter({ $0.kind == "settle" }).map(\.t).max()
        else { return nil }
        let impacts = beats.filter { $0.kind == "impact" }.map(\.t).sorted()
        self.url = url
        self.settle = settle
        self.impacts = name == "lost" ? Array(impacts.prefix(1)) : impacts
    }
}

private let competitionBeltCeremoniesAreOn: Bool = {
    let arguments = ProcessInfo.processInfo.arguments
    return arguments.contains("--belt-ceremonies")
        || !arguments.contains { $0.hasSuffix("-competition-test-lab") }
}()

func competitionBeltCeremonyCanPlay(_ event: CompetitionBeltEvent?, opponentName: String) -> Bool {
    competitionBeltCeremoniesAreOn && competitionBeltCeremonyScript(event, opponentName: opponentName) != nil
}

extension View {
    func competitionBeltCeremony(
        event: CompetitionBeltEvent?,
        opponentName: String,
        competition: LocalCompetitionPresentation? = nil,
        isFirstView: Bool,
        replay: Binding<Bool> = .constant(false),
        judgesReplay: Binding<Bool> = .constant(false),
        seats: PortraitSeats? = nil,
        onFinished: @escaping (_ hasShownWinner: Bool) -> Void
    ) -> some View {
        modifier(CompetitionBeltCeremony(
            event: event,
            opponentName: opponentName,
            competition: competition,
            isFirstView: isFirstView,
            replay: replay,
            judgesReplay: judgesReplay,
            seats: seats,
            onFinished: onFinished
        ))
    }
}

private struct CompetitionBeltCeremony: ViewModifier {
    let event: CompetitionBeltEvent?
    let opponentName: String
    let competition: LocalCompetitionPresentation?
    let isFirstView: Bool
    @Binding var replay: Bool
    @Binding var judgesReplay: Bool
    let seats: PortraitSeats?
    let onFinished: (_ hasShownWinner: Bool) -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage(CompetitionMotionSeen.storageKey) private var seen = CompetitionMotionSeen()
    @State private var didStart = false
    @State private var isShowing = false
    @State private var isCovered = false
    @State private var pendingAnnouncement: String?
    @State private var showsJudges = false
    @State private var hasShownWinner = false
    @State private var isReplay = false

    private var script: CompetitionBeltCeremonyScript? {
        competitionBeltCeremonyCanPlay(event, opponentName: opponentName)
            ? competitionBeltCeremonyScript(event, opponentName: opponentName) : nil
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if isCovered || (!didStart && isFirstView && (competitionJudgesAreOn || script != nil) && !voiceOver) {
                    Color.black.ignoresSafeArea()
                }
            }
            .fullScreenCover(isPresented: $isShowing, onDismiss: announcePending) {
                if showsJudges, let competition {
                    CompetitionJudgesReveal(
                        bout: CompetitionJudgesBout(competition),
                        seats: seats,
                        leadsToBelt: !isReplay && script != nil,
                        onFinished: { finishJudges(hasShownWinner: true) },
                        onSkip: { finishJudges() },
                        onBackground: {
                            mark(.judges)
                            finish()
                        }
                    )
                    .presentationBackground(.black)
                } else if let script {
                    CompetitionBeltCeremonyPlayer(
                        script: script,
                        onLeaving: finishBelt,
                        onGone: { present(false) }
                    )
                    .presentationBackground(.clear)
                }
            }
            .onAppear {
                guard !didStart else { return }
                didStart = true
                if competitionJudgesAreOn, let competition, !seen.hasSeen(.judges, competition.id), isFirstView {
                    playJudges()
                } else if hasPendingBelt {
                    playBelt()
                } else {
                    onFinished(false)
                }
            }
            .onChange(of: replay) { _, isOn in
                guard isOn else { return }
                replay = false
                isReplay = true
                playBelt()
            }
            .onChange(of: judgesReplay) { _, isOn in
                guard isOn else { return }
                judgesReplay = false
                isReplay = true
                playJudges()
            }
    }

    private var hasPendingBelt: Bool {
        guard script != nil else { return false }
        guard let competition else { return isFirstView }
        if case .archived = competition.lifecycle { return false }
        return !seen.hasSeen(.belt, competition.id)
            && (isFirstView || seen.hasSeen(.judges, competition.id))
    }

    private func mark(_ moment: CompetitionMotionSeen.Moment) {
        guard let competition else { return }
        seen = seen.marking(moment, competition.id)
    }

    private func playJudges() {
        guard competition != nil else { return }
        if voiceOver {
            finishJudges()
            announcePending()
            return
        }
        showsJudges = true
        cover()
    }

    private func cover() {
        isCovered = true
        guard !isReplay, !isShowing else { return present(true) }
        Task {
            try? await Task.sleep(for: .seconds(competitionCeremonyDelay))
            present(true)
        }
    }

    private func finishJudges(hasShownWinner: Bool = false) {
        mark(.judges)
        if voiceOver, let competition {
            let decision = competitionJudgesDecision(days: competition.days, you: competition.userPoints, them: competition.opponentPoints)
            let result = decision.outcome == .win ? "You win" : decision.outcome == .loss ? "\(opponentName) wins" : "It is a draw"
            let belt = !isReplay ? script.map { ", \($0.title.lowercased())" } ?? "" : ""
            pendingAnnouncement = "\(result), \(decision.label.lowercased()), \(competitionPointsText(competition.userPoints)) to \(competitionPointsText(competition.opponentPoints))\(belt)."
            if !isReplay, script != nil { mark(.belt) }
            finish()
        } else if isReplay || script == nil {
            finish(hasShownWinner: hasShownWinner)
        } else {
            self.hasShownWinner = hasShownWinner
            playBelt()
        }
    }

    private func finishBelt() {
        mark(.belt)
        verdict(hasShownWinner: hasShownWinner)
    }

    private func announcePending() {
        guard let text = pendingAnnouncement else { return }
        pendingAnnouncement = nil
        Task {
            try? await Task.sleep(for: .seconds(0.75))
            AccessibilityNotification.Announcement(text).post()
        }
    }

    private func playBelt() {
        showsJudges = false
        if let script {
            if voiceOver {
                pendingAnnouncement = script.announcement
                mark(.belt)
                if !isShowing { announcePending() }
                finish()
            } else {
                cover()
            }
        } else {
            finish()
        }
    }

    private func verdict(hasShownWinner: Bool = false) {
        isCovered = false
        if !isReplay { onFinished(hasShownWinner) }
        isReplay = false
    }

    private func finish(hasShownWinner: Bool = false) {
        verdict(hasShownWinner: hasShownWinner)
        present(false)
    }

    private func present(_ shown: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isShowing = shown }
    }
}

private struct CompetitionBeltCeremonyPlayer: View {
    private var hold: Duration { .seconds(script.detail != nil || script.defenses != nil ? 2 : 1.2) }

    let script: CompetitionBeltCeremonyScript
    let onLeaving: () -> Void
    let onGone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var poster: UIImage?
    @State private var isLit = false
    @State private var showsWords = false
    @State private var thuds = 0
    @State private var isLeaving = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
                .ignoresSafeArea()
            if let player {
                CompetitionBeltCeremonyVideo(player: player, clip: script.clip)
                    .opacity(isLit ? 1 : 0)
                    .ignoresSafeArea()
            }
            if let poster {
                Color.clear
                    .overlay {
                        Image(uiImage: poster)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .ignoresSafeArea()
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityIdentifier("competition.belt.ceremony.poster.\(script.clip)")
                    .transition(Motion.appear)
            }
            if showsWords {
                CompetitionBeltCeremonyWords(script: script, rolls: !reduceMotion)
                    .transition(Motion.appear)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .statusBarHidden(competitionHidesStatusBar)
        .opacity(isLeaving ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { skip() }
        .accessibilityIdentifier("competition.belt.ceremony")
        .sensoryFeedback(.impact(weight: .heavy), trigger: thuds)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                Sounds.stop()
                leave(animated: false)
            }
        }
        .task {
            if reduceMotion {
                await showPoster()
            } else {
                await playClip()
            }
            leave()
        }
    }

#if DEBUG
    private static let assumesReduceMotion = ProcessInfo.processInfo.arguments.contains("--belt-reduce-motion")
#else
    private static let assumesReduceMotion = false
#endif

    private var reduceMotion: Bool { systemReduceMotion || Self.assumesReduceMotion }

    private func showPoster() async {
        guard let image = UIImage(named: "\(script.clip)-final.jpg") else { return }
        thuds += 1
        if script.isYours {
            Sounds.play(.slam)
            Sounds.play(.crowd, in: 0.2)
        }
        withAnimation(Motion.fade) {
            poster = image
            showsWords = true
        }
        try? await Task.sleep(for: .seconds(2.8))
    }

    private func playClip() async {
        guard let clip = CompetitionBeltCeremonyClip(named: script.clip) else { return }
        let item = AVPlayerItem(url: clip.url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.allowsExternalPlayback = false
        self.player = player

        var polls = 0
        while item.status == .unknown, polls < 40, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            polls += 1
        }
        guard item.status == .readyToPlay else { return }
        player.play()
        withAnimation(Motion.fade) { isLit = true }

        func wait(until time: TimeInterval) async -> Bool {
            let remaining = time - player.currentTime().seconds
            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            return !Task.isCancelled && !isLeaving && item.status != .failed
        }
        var sounds: [TimeInterval: SoundEffect] = [:]
        if script.isYours {
            if script.clip == "taken", let tear = clip.impacts.first { sounds[tear] = .slash }
            let slam = ["earned": 2, "defended": 0, "taken": 1][script.clip] ?? 0
            if clip.impacts.indices.contains(slam) { sounds[clip.impacts[slam]] = .slam }
            sounds[clip.settle] = .crowd
        }
        let beats = clip.impacts.map { ($0, false) } + [(clip.settle, true)]
        for (time, isSettle) in beats.sorted(by: { $0.0 < $1.0 }) {
            if let sound = sounds[time] {
                guard await wait(until: time - 0.3) else { return }
                Sounds.play(sound, in: time - player.currentTime().seconds)
            }
            guard await wait(until: time) else { return }
            if isSettle {
                withAnimation(Motion.fade) { showsWords = true }
            } else {
                thuds += 1
            }
        }
        guard await wait(until: item.duration.seconds) else { return }
        try? await Task.sleep(for: hold)
    }

    private func skip() {
        Sounds.stop()
        leave()
    }

    private func leave(animated: Bool = true) {
        guard !isLeaving else { return }
        player?.pause()
        onLeaving()
        guard animated else {
            isLeaving = true
            onGone()
            return
        }
        withAnimation(Motion.fade, completionCriteria: .logicallyComplete) {
            isLeaving = true
        } completion: {
            onGone()
        }
    }
}

private struct CompetitionBeltCeremonyWords: View {
    let script: CompetitionBeltCeremonyScript
    let rolls: Bool

    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 96
    @ScaledMetric(relativeTo: .title) private var countSize: CGFloat = 30
    @State private var rolled = 0
    @State private var hasLanded = false

    private var isUp: Bool { hasLanded || !rolls }

    var body: some View {
        VStack(spacing: 8) {
            Text(script.headline)
                .font(.score(size: headlineSize))
                .foregroundStyle(script.isYours ? Theme.youFill : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .scaleEffect(isUp ? 1 : 1.4)
                .animation(rolls ? Motion.pop : nil, value: isUp)
            VStack(spacing: 4) {
                Text(script.title)
                    .font(.title2.bold())
                    .foregroundStyle(Theme.ink)
                    .minimumScaleFactor(0.6)
                if let detail = script.detail {
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .offset(y: isUp ? 0 : 14)
            .opacity(isUp ? 1 : 0)
            .animation(rolls ? Motion.beat(0) : nil, value: isUp)
            if let defenses = script.defenses {
                HStack(spacing: 10) {
                    CompetitionDefensePips(count: defenses, lit: rolled, color: Theme.youFill)
                    Text(String(rolled))
                        .font(.score(size: countSize).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                    Text(rolled == 1 ? "defense" : "defenses")
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.top, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(competitionDefensesText(rolled))
                .accessibilityIdentifier("competition.belt.ceremony.count")
                .task {
                    guard rolls else {
                        rolled = defenses
                        return
                    }
                    let step = min(0.18, 1 / Double(max(defenses, 1)))
                    for count in 1...max(defenses, 1) {
                        try? await Task.sleep(for: .seconds(step))
                        rolled = count
                    }
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .onAppear { hasLanded = true }
        .containerRelativeFrame(.vertical, alignment: .top) { height, _ in height * 0.325 }
    }
}

private struct CompetitionBeltCeremonyVideo: UIViewRepresentable {
    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    let player: AVPlayer
    let clip: String

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.backgroundColor = .black
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "competition.belt.ceremony.clip.\(clip)"
        if let layer = view.layer as? AVPlayerLayer {
            layer.player = player
            layer.videoGravity = .resizeAspectFill
        }
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {}
}

struct CompetitionJudgeCard: Equatable {
    let you: [Double?]
    let them: [Double?]
    var yourTotal: Double? { total(you) }
    var theirTotal: Double? { total(them) }
    private func total(_ points: [Double?]) -> Double? {
        points.count == 7 && points.allSatisfy { $0 != nil } ? points.compactMap { $0 }.reduce(0, +) : nil
    }
}

struct CompetitionJudgesDecision: Equatable {
    let cards: [CompetitionJudgeCard]
    let outcome: CompetitionOutcome
    let label: String
}

func competitionJudgesDecision(
    days: [LocalCompetitionDayPresentation], you: Double, them: Double
) -> CompetitionJudgesDecision {
    let ordered = days.sorted { $0.ordinal < $1.ordinal }
    func points(_ day: LocalCompetitionDayPresentation, own: Bool, ring: Int) -> Double? {
        let rings = own ? day.ownerRingPoints : day.opponentRingPoints
        let score = own ? day.ownerAcceptedPoints : day.opponentRevealedPoints
        guard let rings, rings.count == 3, rings.allSatisfy({ $0.isFinite && $0 >= 0 }),
              let score, abs(rings.reduce(0, +) - score) < 0.001 else { return nil }
        return rings[ring]
    }
    let cards = (0..<3).map { ring in
        CompetitionJudgeCard(
            you: ordered.map { points($0, own: true, ring: ring) },
            them: ordered.map { points($0, own: false, ring: ring) }
        )
    }
    let outcome: CompetitionOutcome = you == them ? .tie : you > them ? .win : .loss
    var label = outcome == .tie ? "Draw" : "By total points"
    let complete = Set(ordered.map(\.ordinal)) == Set(1...7) && ordered.count == 7
        && cards.allSatisfy { $0.yourTotal != nil && $0.theirTotal != nil }
    if complete, outcome != .tie {
        let own = cards.compactMap(\.yourTotal), other = cards.compactMap(\.theirTotal)
        if abs(own.reduce(0, +) - you) < 0.001 && abs(other.reduce(0, +) - them) < 0.001 {
            label = outcome == .win
                ? competitionJudgesVerdict(winner: own, rest: [other])
                : competitionJudgesVerdict(winner: other, rest: [own])
        }
    }
    return .init(cards: cards, outcome: outcome, label: label)
}
