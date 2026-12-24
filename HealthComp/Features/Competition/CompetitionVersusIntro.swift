import CompetitionCore
import SwiftUI

struct CompetitionVersusIntroContent: Equatable {
    let id: CompetitionID
    let you: String
    let them: String
    let yourTape: String?
    let theirTape: String?
    let holder: CompetitionBeltHolder?
    let headline: String?
    let dayLine: String
    var themPhoto: UUID? = nil

    var announcement: String { "You versus \(them). \(dayLine)." }
}

func competitionVersusIntroContent(
    _ competition: LocalCompetitionPresentation,
    in publication: LocalCompetitionPublication,
    locale: Locale = .current,
    isReplay: Bool = false
) -> CompetitionVersusIntroContent? {
    guard publication.source == .remoteParticipants, !competition.isPractice else { return nil }
    let dayLine: String
    switch competition.lifecycle {
    case .scheduled:
        guard let first = competition.days.first?.day
            ?? competition.acceptedConfiguration?.schedule.startDay
        else { return nil }
        dayLine = "Day 1 is \(weekdayName(first, locale: locale))"
    case .active(dayOrdinal: 1):
        dayLine = "Day 1 starts now"
    case .active, .endsToday, .tallying:
        guard isReplay else { return nil }
        dayLine = competitionStatusText(competition, style: .card, locale: locale).title
    default:
        return nil
    }

    let competitions = publication.dashboard.competitions
    let record = competitionOpponentRecords(competitions)
        .first { $0.opponentIdentity == competition.opponentIdentity }
    let waits = competitionBeltWaitsOnAnEarlierMatch(competition, in: competitions)
    let holder = waits ? nil : record?.belt.holder
    let defenses = record.map { competitionVersusDefenses($0.belt) } ?? 0
    func tape(_ text: String?, _ side: CompetitionBeltHolder) -> String? {
        guard let text, holder == side, defenses > 0 else { return text }
        return "\(text) · \(defenses) \(defenses == 1 ? "defense" : "defenses")"
    }
    let theirRecord = record.map {
        ([$0.losses, $0.wins] + ($0.ties > 0 ? [$0.ties] : []))
            .map(String.init).joined(separator: "–")
    }
    return CompetitionVersusIntroContent(
        id: competition.id,
        you: competition.ownerDisplayName,
        them: competition.opponentDisplayName,
        yourTape: tape(record?.text, .you),
        theirTape: tape(theirRecord, .them),
        holder: holder,
        headline: holder != nil ? "Title on the line"
            : record == nil && !waits ? "First match" : nil,
        dayLine: dayLine,
        themPhoto: competition.opponentProfileID
    )
}

private func competitionVersusDefenses(_ belt: CompetitionBelt) -> Int {
    belt.holder == nil ? 0 : belt.current?.defenses ?? 0
}

enum CompetitionVersusIntroGate {
    static let isEnabled: Bool = {
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--multi-user-competition-test-lab") {
            UserDefaults.standard.removeObject(forKey: CompetitionMotionSeen.storageKey)
            return arguments.contains("--versus-intro")
        }
#endif
        return true
    }()

#if DEBUG
    static let assumesVoiceOver = ProcessInfo.processInfo.arguments.contains("--versus-voiceover")
    static let announcedKey = "healthcomp.versusAnnounced"
    static let holds = ProcessInfo.processInfo.arguments.contains("--versus-hold")
    static let assumesReduceMotion = ProcessInfo.processInfo.arguments.contains("--versus-reduce-motion")
#else
    static let assumesVoiceOver = false
    static let holds = false
    static let assumesReduceMotion = false
#endif
}

extension View {
    func competitionVersusIntro(
        matchID: CompetitionID?,
        publication: LocalCompetitionPublication?,
        isPlaying: Binding<Bool>,
        replay: Binding<Bool>
    ) -> some View {
        modifier(CompetitionVersusIntroHost(
            matchID: matchID,
            publication: publication,
            isPlaying: isPlaying,
            replay: replay
        ))
    }
}

private struct CompetitionVersusIntroHost: ViewModifier {
    let matchID: CompetitionID?
    let publication: LocalCompetitionPublication?
    @Binding var isPlaying: Bool
    @Binding var replay: Bool

    @AppStorage(CompetitionMotionSeen.storageKey)
    private var seen = CompetitionMotionSeen()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var playing: VersusScene?
    @State private var seats = PortraitSeats()

    private var due: VersusScene? {
        guard let matchID, !seen.hasSeen(.versus, matchID) else { return nil }
        return scene()
    }

    private func scene(isReplay: Bool = false) -> VersusScene? {
        guard CompetitionVersusIntroGate.isEnabled, playing == nil, scenePhase == .active,
              let matchID, let publication
        else { return nil }
        if let competition = publication.dashboard.competitions.first(where: { $0.id == matchID }) {
            return competitionVersusIntroContent(
                competition, in: publication, locale: locale, isReplay: isReplay
            ).map(VersusScene.init)
        }
        return publication.dashboard.groupMatches.first { $0.id == matchID }.flatMap {
            groupMatchVersusIntroContent($0, source: publication.source, locale: locale, isReplay: isReplay)
        }.map(VersusScene.init)
    }

    func body(content: Content) -> some View {
        content
            .environment(\.versusSeats, seats)
            .environment(
                \.areVersusSeatsEmpty,
                playing != nil && !reduceMotion && !CompetitionVersusIntroGate.assumesReduceMotion
            )
            .overlay {
                if let playing {
                    VersusIntroView(scene: playing, seats: seats) {
                        self.playing = nil
                        isPlaying = false
                    }
                    .transition(.opacity)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
            }
            .onChange(of: due, initial: true) { _, due in
                guard let due else { return }
                play(due)
            }
            .onChange(of: replay) { _, requested in
                guard requested else { return }
                replay = false
                if let scene = scene(isReplay: true) { play(scene) }
            }
    }

    private func play(_ scene: VersusScene) {
        seen = seen.marking(.versus, scene.id)
        if voiceOver || CompetitionVersusIntroGate.assumesVoiceOver {
            announce(scene.announcement)
        } else {
            playing = scene
            isPlaying = true
        }
    }

    private func announce(_ text: String) {
#if DEBUG
        UserDefaults.standard.set(text, forKey: CompetitionVersusIntroGate.announcedKey)
#endif
        Task {
            try? await Task.sleep(for: .seconds(0.75))
            AccessibilityNotification.Announcement(text).post()
        }
    }
}

@MainActor
final class PortraitSeats {
    static let hero = "hero"

    var frames: [String: CGRect] = [:]
}

extension EnvironmentValues {
    @Entry var versusSeats: PortraitSeats?
    @Entry var areVersusSeatsEmpty = false
}

extension View {
    func versusSeat(_ id: String) -> some View {
        modifier(VersusSeat(id: id))
    }

    func afterVersusSeats() -> some View {
        modifier(AfterVersusSeats())
    }
}

private struct AfterVersusSeats: ViewModifier {
    @Environment(\.versusSeats) private var seats
    @Environment(\.areVersusSeatsEmpty) private var isEmpty

    func body(content: Content) -> some View {
        content
            .opacity(isEmpty && seats != nil ? 0 : 1)
            .animation(Motion.fade, value: isEmpty)
    }
}

private struct VersusSeat: ViewModifier {
    let id: String
    @Environment(\.versusSeats) private var seats
    @Environment(\.areVersusSeatsEmpty) private var isEmpty

    func body(content: Content) -> some View {
        content
            .opacity(isEmpty && seats != nil ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                seats?.frames[id] = frame
            }
    }
}

struct VersusScene: Equatable {
    struct Person: Equatable, Identifiable {
        let id: String
        let name: String
        var photo: UUID? = nil
        var isYou = false
        var isBot = false
        var holdsBelt = false
    }

    struct Side: Equatable {
        let people: [Person]
        let title: String
        var record: String? = nil
    }

    let id: CompetitionID
    let sides: [Side]
    let headline: String?
    let detail: String
    var isForTheBelt = false
    let announcement: String
    let identifier: String

    init(_ content: CompetitionVersusIntroContent) {
        id = content.id
        sides = [
            Side(
                people: [Person(
                    id: "you", name: content.you, isYou: true, holdsBelt: content.holder == .you
                )],
                title: "You",
                record: content.yourTape
            ),
            Side(
                people: [Person(
                    id: "them", name: content.them, photo: content.themPhoto,
                    holdsBelt: content.holder == .them
                )],
                title: content.them,
                record: content.theirTape
            ),
        ]
        headline = content.headline
        detail = content.dayLine
        isForTheBelt = content.holder != nil
        announcement = content.announcement
        identifier = "competition.versus"
    }

    init(_ content: GroupMatchVersusContent) {
        id = content.id
        sides = content.panels.map { people in
            Side(
                people: people.map {
                    Person(
                        id: $0.id.uuidString, name: $0.name, photo: $0.profileID,
                        isYou: $0.isYou, isBot: $0.isBot
                    )
                },
                title: people.map(\.name).formatted(.list(type: .and))
            )
        }
        headline = content.title
        detail = content.footer
        announcement = content.announcement
        identifier = "competition.group.versus"
    }
}

enum VersusClock {
    static let slam = 0.15
    static let contact = 0.45
    static let names = 0.6
    static let footer = 1.0
    static let settled = 1.35
    static let split = 2.8
    static let composed = 2.7
    static let flight = 0.55
    static let stagger = 0.06
    static let reducedHold = 3.2

    static let slamCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.55, y: 0),
        endControlPoint: UnitPoint(x: 1, y: 0.45)
    )
    static let flightCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.45, y: 0),
        endControlPoint: UnitPoint(x: 0.15, y: 1)
    )

    static func ramp(_ t: Double, _ start: Double, _ duration: Double) -> Double {
        min(max((t - start) / duration, 0), 1)
    }

    static func ease(_ t: Double, _ start: Double, _ duration: Double) -> Double {
        UnitCurve.easeOut.value(at: ramp(t, start, duration))
    }

    static func hotLine(_ t: Double) -> Double {
        switch t {
        case contact..<(contact + 0.5): 1 - ease(t, contact, 0.5)
        case (split - 0.1)..<split: ramp(t, split - 0.1, 0.1)
        case split...: 1 - ramp(t, split + 0.2, 0.3)
        default: 0
        }
    }

    static func travel(_ t: Double, delay: Double = 0) -> CGFloat {
        CGFloat(flightCurve.value(at: ramp(t, split + delay, flight)))
    }

    static func bloom(_ t: Double) -> Double {
        t < contact ? 0 : 0.55 * (1 - ease(t, contact, 0.45))
    }

    static func punch(_ t: Double) -> Double {
        1 + 0.03 * (ease(t, contact, 0.03) - ease(t, contact + 0.03, 0.25))
    }

    static func recoil(_ t: Double, after landing: Double) -> Double {
        let elapsed = t - landing
        return elapsed < 0 ? 0 : exp(-9 * elapsed) * sin(17 * elapsed)
    }
}

private struct VersusLayout {
    static let slope = tan(12 * Double.pi / 180)

    let size: CGSize
    let insets: EdgeInsets
    let line: CGFloat
    let scene: VersusScene
    private(set) var nameSize: CGFloat = 0
    private var titleWidths: [CGFloat] = []

    init(size: CGSize, insets: EdgeInsets, line: CGFloat, scene: VersusScene) {
        self.size = size
        self.insets = insets
        self.line = line
        self.scene = scene
        func title(_ side: VersusScene.Side, _ size: CGFloat) -> CGFloat {
            let font = UIFont.systemFont(ofSize: size, weight: .heavy, width: .compressed)
            return (side.title as NSString).size(withAttributes: [.font: font]).width + 2
        }
        let full = (isPaired ? 42 : count == 2 ? 58 : 34) * k
        nameSize = full
        for (index, side) in scene.sides.enumerated() {
            let span = span(index)
            let room = span.upperBound - span.lowerBound
            for _ in 0..<4 where title(side, nameSize) > room {
                nameSize = max(nameSize * room / title(side, nameSize), full * 0.54)
            }
        }
        titleWidths = scene.sides.map { title($0, nameSize) }
    }

    var k: CGFloat { min(size.width / 393, size.height / 852) }
    var count: Int { scene.sides.count }
    var isPaired: Bool { scene.sides.contains { $0.people.count > 1 } }
    var picture: CGFloat { (isPaired ? 104 : count == 2 ? 170 : count == 3 ? 118 : 102) * k }
    var gap: CGFloat { 18 * k }
    var footerTop: CGFloat {
        size.height - max(insets.bottom, 14) - (scene.isForTheBelt ? 92 : 24) * k
            - line * (count == 2 && !isPaired ? 2.6 : 3.6)
    }
    var block: CGFloat { picture + (count == 2 ? 100 : 56) * k }
    var step: CGFloat {
        min((footerTop - insets.top - block) / CGFloat(max(count - 1, 1)), block * 1.05)
    }
    var firstFace: CGFloat {
        let used = step * CGFloat(count - 1) + block
        return insets.top + (footerTop - insets.top - used) / 2 + picture / 2
    }
    var centre: CGPoint {
        CGPoint(x: size.width / 2, y: firstFace + step * CGFloat(count - 1) / 2)
    }

    func slashX(_ y: CGFloat) -> CGFloat { centre.x + (centre.y - y) * Self.slope }
    func isLeading(_ side: Int) -> Bool { side.isMultiple(of: 2) }
    func direction(_ side: Int) -> CGFloat { isLeading(side) ? -1 : 1 }

    func landing(_ side: Int) -> Double {
        VersusClock.contact + (count == 2 ? 0 : 0.13 * Double(side))
    }

    func delay(_ side: Int) -> Double {
        count > 2 ? VersusClock.stagger * Double(side) : 0
    }

    func size(_ person: VersusScene.Person) -> CGFloat {
        person.isYou ? PersonAvatar.size(aroundPicture: picture) : picture
    }

    private var stride: CGFloat { picture * 0.78 }

    func width(_ side: Int) -> CGFloat {
        let people = scene.sides[side].people
        return (people.map(size).max() ?? picture) + stride * CGFloat(people.count - 1)
    }

    func middle(_ side: Int) -> CGPoint {
        let y = firstFace + step * CGFloat(side)
        let half = width(side) / 2
        let x = slashX(y) + direction(side) * (gap + half) * 1.022
        return CGPoint(x: min(max(x, half + 16), size.width - half - 16), y: y)
    }

    func face(_ side: Int, _ seat: Int) -> CGPoint {
        let middle = middle(side)
        let people = CGFloat(scene.sides[side].people.count)
        return CGPoint(x: middle.x + (CGFloat(seat) - (people - 1) / 2) * stride, y: middle.y)
    }

    private func wordsTop(_ side: Int) -> CGFloat {
        let people = scene.sides[side].people
        let tallest = people.map(size).max() ?? picture
        let plate = people.contains(where: \.holdsBelt) ? tallest * 0.12 : 0
        return middle(side).y + tallest / 2 + plate + 8 * k
    }

    private func span(_ side: Int) -> ClosedRange<CGFloat> {
        let top = wordsTop(side)
        guard isLeading(side) else {
            return min(slashX(top + 10 * k) + 10, size.width - 15)...(size.width - 14)
        }
        return 14...max(slashX(top + (count == 2 && !isPaired ? 96 : 48) * k) - 10, 15)
    }

    func words(_ side: Int) -> CGRect {
        let span = span(side)
        let text = min(titleWidths[side], span.upperBound - span.lowerBound)
        let x = min(max(middle(side).x, span.lowerBound + text / 2), span.upperBound - text / 2)
        let half = min(x - span.lowerBound, span.upperBound - x)
        return CGRect(x: x - half, y: wordsTop(side), width: half * 2, height: 160 * k)
    }
}

private struct VersusSlash: Shape {
    let layout: VersusLayout

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: layout.slashX(-20), y: -20))
            path.addLine(to: CGPoint(x: layout.slashX(rect.maxY + 20), y: rect.maxY + 20))
        }
    }
}

private struct VersusHalf: Shape {
    let layout: VersusLayout
    let isLeading: Bool

    func path(in rect: CGRect) -> Path {
        let overlap: CGFloat = isLeading ? 1 : -1
        let edge = isLeading ? rect.minX - 40 : rect.maxX + 40
        return Path { path in
            path.addLines([
                CGPoint(x: edge, y: rect.minY),
                CGPoint(x: layout.slashX(rect.minY) + overlap, y: rect.minY),
                CGPoint(x: layout.slashX(rect.maxY) + overlap, y: rect.maxY),
                CGPoint(x: edge, y: rect.maxY),
            ])
            path.closeSubpath()
        }
    }
}

struct VersusIntroView: View {
    let scene: VersusScene
    let seats: PortraitSeats
    let finished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 20
    @State private var start = Date.now
    @State private var isSkipped = false
    @State private var isShown = false
    @State private var isOpening = false
    @State private var hits = 0
    @State private var taps = 0

    private var reduceMotion: Bool { systemReduceMotion || CompetitionVersusIntroGate.assumesReduceMotion }
    private var isHeld: Bool { CompetitionVersusIntroGate.holds && !isSkipped }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let layout = VersusLayout(
                size: CGSize(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom
                ),
                insets: insets,
                line: line,
                scene: scene
            )
            TimelineView(.animation(paused: reduceMotion || isHeld)) { timeline in
                frame(
                    layout,
                    at: reduceMotion || isHeld
                        ? VersusClock.composed
                        : timeline.date.timeIntervalSince(start)
                )
            }
            .frame(width: layout.size.width, height: layout.size.height)
            .contentShape(Rectangle())
            .onTapGesture(perform: skip)
            .opacity(reduceMotion && !isShown ? 0 : 1)
            .environment(\.colorScheme, .dark)
            .statusBarHidden(insets.top > 24 && !isOpening)
            .position(
                x: layout.size.width / 2 - insets.leading,
                y: layout.size.height / 2 - insets.top
            )
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: hits)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .onAppear { start = Date.now }
        .task(id: isSkipped) {
            let people = scene.sides.count > 2 ? scene.sides.count - 1 : 0
            await play(until: VersusClock.split + VersusClock.flight + VersusClock.stagger * Double(people))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scene.announcement)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { skip() }
        .accessibilityIdentifier(scene.identifier)
    }

    private func sleep(until t: Double) async throws {
        try await Task.sleep(for: .seconds(max(t - Date.now.timeIntervalSince(start), 0)))
    }

    private func play(until end: Double) async {
        do {
            if isHeld {
                isShown = true
                try await Task.sleep(for: .seconds(3_600))
            }
            if reduceMotion {
                if !isSkipped {
                    withAnimation(Motion.fade) { isShown = true }
                    try await Task.sleep(for: .seconds(0.2))
                    taps += 1
                    Sounds.play(.versus)
                    try await Task.sleep(for: .seconds(VersusClock.reducedHold))
                }
                withAnimation(Motion.fade) { isShown = false }
                try await Task.sleep(for: .seconds(0.2))
            } else {
                if !isSkipped {
                    Sounds.play(.versus, in: VersusClock.contact - Date.now.timeIntervalSince(start))
                    try await sleep(until: VersusClock.contact)
                    hits += 1
                    for side in scene.sides.indices.dropFirst(scene.sides.count == 2 ? 2 : 1) {
                        try await sleep(until: VersusClock.contact + 0.13 * Double(side))
                        taps += 1
                    }
                    if scene.sides.count == 2 {
                        try await sleep(until: VersusClock.names)
                        taps += 1
                    }
                }
                try await sleep(until: VersusClock.split)
                isOpening = true
                try await sleep(until: end)
            }
            finished()
        } catch {
            Sounds.stop()
        }
    }

    private func skip() {
        let elapsed = Date.now.timeIntervalSince(start)
        guard isHeld || !isSkipped && elapsed < VersusClock.split else { return }
        if !isHeld, !reduceMotion, elapsed < VersusClock.settled {
            Sounds.stop()
            withAnimation(Motion.fade) { finished() }
            return
        }
        start = Date.now.addingTimeInterval(-VersusClock.split)
        isSkipped = true
    }

    private func frame(_ layout: VersusLayout, at t: Double) -> some View {
        let clear = max(
            layout.slashX(0), layout.size.width - layout.slashX(layout.size.height)
        ) + 30
        let open = clear * VersusClock.travel(t)
        return ZStack {
            half(layout, isLeading: true, at: t).offset(x: -open)
            half(layout, isLeading: false, at: t).offset(x: open)
            RadialGradient(
                colors: [.white, Theme.spotlight.opacity(0.5), Theme.spotlight.opacity(0)],
                center: UnitPoint(
                    x: layout.centre.x / layout.size.width, y: layout.centre.y / layout.size.height
                ),
                startRadius: 0,
                endRadius: layout.size.width * 0.9
            )
            .opacity(VersusClock.bloom(t))
            .blendMode(.plusLighter)
            let faces = ZStack {
                ForEach(Array(scene.sides.enumerated()), id: \.offset) { side, group in
                    ForEach(Array(group.people.enumerated()), id: \.element.id) { seat, person in
                        face(person, layout: layout, side: side, seat: seat, open: open, at: t)
                    }
                }
            }
            if layout.isPaired { faces.compositingGroup() } else { faces }
        }
        .scaleEffect(VersusClock.punch(t))
    }

    private func half(_ layout: VersusLayout, isLeading: Bool, at t: Double) -> some View {
        ZStack {
            backdrop(layout, at: t)
            VersusSlash(layout: layout)
                .stroke(.white, lineWidth: 4)
                .shadow(color: .white, radius: 5)
                .shadow(color: Theme.spotlight, radius: 22)
                .opacity(VersusClock.hotLine(t))
        }
        .clipShape(VersusHalf(layout: layout, isLeading: isLeading))
    }

    private func backdrop(_ layout: VersusLayout, at t: Double) -> some View {
        ZStack {
            Color.black
                .opacity(VersusClock.ramp(t, 0, VersusClock.slam))
            ForEach(scene.sides.indices, id: \.self) { side in
                spotlight(layout, side: side, at: t)
            }
            VersusSlash(layout: layout)
                .trim(
                    from: 0.5 - 0.5 * VersusClock.ease(t, VersusClock.contact, 0.18),
                    to: 0.5 + 0.5 * VersusClock.ease(t, VersusClock.contact, 0.18)
                )
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: Theme.ink.opacity(0), location: 0.02),
                            .init(color: Theme.ink.opacity(0.34), location: 0.2),
                            .init(color: Theme.ink.opacity(0.34), location: 0.56),
                            .init(color: Theme.ink.opacity(0), location: 0.8),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 2.5
                )
            Group {
                ForEach(Array(scene.sides.enumerated()), id: \.offset) { index, side in
                    words(side, layout: layout, index: index, at: t)
                }
                footer(layout, at: t)
            }
            .opacity(1 - VersusClock.ramp(t, VersusClock.split, 0.14))
        }
    }

    private func spotlight(_ layout: VersusLayout, side: Int, at t: Double) -> some View {
        let radius = layout.picture * (layout.isPaired ? 1.75 : 1.2) + 20 * layout.k
        let lit = VersusClock.ease(t, layout.landing(side), 0.5)
        let hold = VersusClock.ramp(t, VersusClock.contact, VersusClock.split - VersusClock.contact)
        return RadialGradient(
            stops: [
                .init(color: Theme.spotlight.opacity(0.44), location: 0),
                .init(color: Theme.spotlight.opacity(0.19), location: 0.45),
                .init(color: Theme.spotlight.opacity(0), location: 1),
            ],
            center: .center,
            startRadius: 0,
            endRadius: radius
        )
        .frame(width: radius * 2, height: radius * 2)
        .scaleEffect(0.7 + 0.3 * lit + 0.1 * hold)
        .opacity(lit)
        .position(layout.middle(side))
    }

    private func face(
        _ person: VersusScene.Person, layout: VersusLayout, side: Int, seat: Int, open: CGFloat, at t: Double
    ) -> some View {
        let size = layout.size(person)
        let landing = layout.landing(side)
        let away = CGFloat(
            1 - VersusClock.slamCurve.value(at: VersusClock.ramp(t, landing - 0.3, 0.3))
        )
        let hold = CGFloat(VersusClock.ramp(t, landing, VersusClock.split - landing))
        let recoil = CGFloat(VersusClock.recoil(t, after: landing))
        let flight = VersusClock.travel(t, delay: layout.delay(side))
        let rest = layout.face(side, seat)
        let middle = layout.middle(side).x
        let edge = layout.isLeading(side) ? middle : layout.size.width - middle
        let run = edge + layout.width(side) / 2
        let reach: CGFloat = away * run + (26 * recoil - 5 * hold) * layout.k
        var scale: CGFloat = 1 + 0.03 * hold
        var place = CGPoint(x: rest.x + layout.direction(side) * reach, y: rest.y)
        if let seat = seats.frames[person.id], seat.minY >= 0 {
            scale += (seat.width / size - scale) * flight
            place.x += (seat.midX - place.x) * flight
            place.y += (seat.midY - place.y) * flight
        } else {
            place.x += layout.direction(side) * open
        }
        return PersonAvatar(
            name: person.name,
            photo: person.photo,
            size: size,
            isYou: person.isYou,
            isBot: person.isBot,
            holdsBelt: person.holdsBelt
        )
        .cutsOut(layout.isPaired ? 4 * layout.k : nil, isBot: person.isBot)
        .scaleEffect(scale)
        .position(place)
        .opacity(t < landing - 0.3 ? 0 : 1)
    }

    private func words(
        _ side: VersusScene.Side, layout: VersusLayout, index: Int, at t: Double
    ) -> some View {
        let box = layout.words(index)
        let words = side.title.replacing("-", with: "-\n").replacing(" ", with: "\n")
        let start = max(VersusClock.names, layout.landing(index) + 0.15)
        let landed = VersusClock.ease(t, start, 0.28)
        let record = VersusClock.ease(t, start + 0.14, 0.28)
        return VStack(spacing: 2 * layout.k) {
            ViewThatFits(in: .horizontal) {
                Text(side.title)
                    .font(.score(size: layout.nameSize))
                    .lineLimit(1)
                Text(words)
                    .font(.score(size: min(layout.nameSize, 28 * layout.k)))
                    .lineLimit(words.split(separator: "\n").count)
                    .minimumScaleFactor(0.4)
            }
            .foregroundStyle(Theme.ink)
            .opacity(landed)
            .offset(y: 16 * (1 - landed))
            if let text = side.record {
                DotText(text)
                    .font(.headline)
                    .foregroundStyle(Theme.secondary)
                    .minimumScaleFactor(0.6)
                    .opacity(record)
                    .offset(y: 10 * (1 - record))
            }
        }
        .multilineTextAlignment(.center)
        .frame(width: max(box.width, 0), height: box.height, alignment: .top)
        .position(x: box.midX, y: box.midY)
    }

    private func footer(_ layout: VersusLayout, at t: Double) -> some View {
        let landed = VersusClock.ease(t, VersusClock.footer, 0.35)
        return VStack(spacing: 4) {
            if scene.isForTheBelt {
                CompetitionBeltArt(glints: !isHeld && t > VersusClock.settled)
                    .frame(width: 236 * layout.k)
                    .padding(.bottom, 2)
            }
            if let headline = scene.headline {
                Text(headline)
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
            }
            Text(scene.detail)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
        }
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 24)
        .padding(.bottom, max(layout.insets.bottom, 14) + 4)
        .frame(width: layout.size.width, height: layout.size.height, alignment: .bottom)
        .opacity(landed)
        .offset(y: 14 * (1 - landed))
    }
}
