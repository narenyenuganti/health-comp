import CompetitionCore
import SwiftUI

struct CompetitionScoreStage: View {
    let competition: LocalCompetitionPresentation
    var belt: CompetitionBelt? = nil
    var reaction: CompetitionReaction? = nil
    var isUpdating = false
    var isMuted = false
    var isProvisional = false
    var showsBeltLine = false
    var opensProfiles = false
    var daySelection: CompetitionDaySelection? = nil

    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 64
    @ScaledMetric(relativeTo: .title) private var pictureSize: CGFloat = 84
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.launchStage) private var launchStage
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        VStack(spacing: 0) {
            statusRow
            if isStacked {
                stackedSides
                    .padding(.top, 18)
            } else {
                sides
                    .padding(.top, 14)
            }
            footer
                .padding(.top, showsScores ? 8 : 16)
            if !competition.days.isEmpty {
                CompetitionWeekBars(
                    days: competition.days,
                    currentDayOrdinal: showsScores ? competition.currentDayOrdinal : nil,
                    selection: showsScores ? daySelection : nil
                )
                .padding(.top, daySelection == nil ? 20 : 12)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .stage(light: light)
    }

    private var showsScores: Bool {
        competitionShouldShowScores(competition.lifecycle)
    }

    private var isStacked: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    private var lead: CompetitionLeadSide {
        competitionLeadSide(
            userPoints: competition.userPoints, opponentPoints: competition.opponentPoints
        )
    }

    private var light: UnitPoint {
        guard showsScores else { return UnitPoint(x: 0.5, y: 0.34) }
        if isStacked { return UnitPoint(x: 0.2, y: lead == .them ? 0.56 : lead == .you ? 0.36 : 0.46) }
        return switch lead {
        case .you: UnitPoint(x: 0.25, y: 0.34)
        case .them: UnitPoint(x: 0.75, y: 0.34)
        case .square: UnitPoint(x: 0.5, y: 0.34)
        }
    }

    private var status: CompetitionStatusText {
        competitionStatusText(competition, style: .card, locale: locale, timeZone: timeZone)
    }

    private var statusRow: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            DotText([competition.metrics.shortText, status.title, isMuted ? "Muted" : nil]
                .compactMap { $0 }.joined(separator: " · "))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: isStacked ? .infinity : nil, alignment: .leading)
            if !isStacked { Spacer(minLength: 0) }
            Text(isUpdating ? "Updating…" : status.timing ?? "")
                .multilineTextAlignment(isStacked ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.secondary)
        .animation(Motion.fade, value: isUpdating)
        .animation(Motion.fade, value: isMuted)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(
            [competition.metrics.shortText, status.line, isMuted ? "Muted" : nil]
                .compactMap { $0 }.joined(separator: ". ")
        )
        .accessibilityIdentifier("competition.status")
    }

    private var sides: some View {
        HStack(alignment: .top, spacing: 0) {
            side(.you)
            SlantedBar()
                .fill(Theme.ink.opacity(0.22))
                .frame(width: 2.5, height: pictureSize * 1.05)
                .launchLanding()
                .opacity(launchStage == .waiting ? 0 : 1)
                .padding(.top, 6)
                .accessibilityHidden(true)
            side(.them)
        }
    }

    private var stackedSides: some View {
        VStack(alignment: .leading, spacing: 18) {
            stackedSide(.you)
            stackedSide(.them)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func side(_ holder: CompetitionBeltHolder) -> some View {
        VStack(spacing: 0) {
            avatar(holder, picture: pictureSize)
                .frame(height: PersonAvatar.size(aroundPicture: pictureSize))
                .modifier(CompetitionProfileTap(route: opensProfiles ? route(holder) : nil))
            Text(name(holder))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
                .afterVersusSeats()
            if showsScores {
                score(holder)
                    .padding(.top, -4)
                    .transition(Motion.appear)
                    .afterVersusSeats()
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(SideAccessibility(stage: self, holder: holder))
    }

    private func stackedSide(_ holder: CompetitionBeltHolder) -> some View {
        HStack(spacing: 14) {
            avatar(holder, picture: 64)
                .frame(width: PersonAvatar.size(aroundPicture: 64))
                .modifier(CompetitionProfileTap(route: opensProfiles ? route(holder) : nil))
            VStack(alignment: .leading, spacing: -4) {
                Text(name(holder))
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if showsScores {
                    score(holder)
                }
            }
        }
        .modifier(SideAccessibility(stage: self, holder: holder))
    }

    private func avatar(_ holder: CompetitionBeltHolder, picture: CGFloat) -> some View {
        let isYou = holder == .you
        return PersonAvatar(
            name: isYou ? competition.ownerDisplayName : competition.opponentDisplayName,
            photo: isYou ? nil : competition.opponentProfileID,
            size: isYou ? PersonAvatar.size(aroundPicture: picture) : picture,
            isYou: isYou,
            isBot: !isYou && competition.isPractice,
            holdsBelt: belt?.holder == holder,
            says: isYou || reaction == nil ? nil : reaction?.kind
        )
        .versusSeat(isYou ? "you" : "them")
        .scaleEffect(launchStage == .waiting ? 0.86 : 1)
        .moving(Motion.pop, value: launchStage)
    }

    private func score(_ holder: CompetitionBeltHolder) -> some View {
        let points = holder == .you ? competition.userPoints : competition.opponentPoints
        let shown = launchStage == .waiting ? 0 : points
        return Text(competitionPointsText(shown, locale: locale))
            .font(.score(size: scoreSize).monospacedDigit())
            .foregroundStyle(holder == .you ? Theme.youFill : Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .scoreRoll(shown, id: competition.id)
    }

    private var footer: some View {
        VStack(alignment: isStacked ? .leading : .center, spacing: 3) {
            ZStack(alignment: isStacked ? .leading : .center) {
                statement
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(showsScores ? lead : nil)
                    .transition(.opacity)
            }
            .animation(Motion.late, value: lead)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Motion.appear)
            }
        }
        .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
        .multilineTextAlignment(isStacked ? .leading : .center)
    }

    @ViewBuilder
    private var statement: some View {
        if showsScores {
            let margin = competitionDisplayedMargin(
                userPoints: competition.userPoints, opponentPoints: competition.opponentPoints
            )
            Text(competitionLeadLineText(competition, locale: locale))
                .scoreRoll(abs(margin), id: lead)
        } else {
            Text(competitionDayOneLineText(competition, locale: locale))
                .accessibilityIdentifier("competition.schedule.dates")
        }
    }

    private var detail: String? {
        if !showsScores { return "Points start at midnight" }
        guard !isProvisional, showsBeltLine, let holder = belt?.holder else { return nil }
        return holder == .you ? "You hold the belt" : "\(competition.opponentDisplayName) holds the belt"
    }

    private func name(_ holder: CompetitionBeltHolder) -> String {
        holder == .you ? "You" : competition.opponentDisplayName
    }

    private func route(_ holder: CompetitionBeltHolder) -> CompetitionHomeRoute? {
        holder == .you
            ? competitionOwnProfileRoute(for: competition) : competitionProfileRoute(for: competition)
    }

    private struct SideAccessibility: ViewModifier {
        let stage: CompetitionScoreStage
        let holder: CompetitionBeltHolder

        func body(content: Content) -> some View {
            let isYou = holder == .you
            let competition = stage.competition
            let today = competition.days.first { $0.ordinal == competition.currentDayOrdinal ?? 7 }
            let period = competitionScorePeriodLabel(competition.lifecycle)
            let total = competitionScoreTotalLabel(isProvisional: stage.isProvisional).lowercased()
            let points = isYou ? competition.userPoints : competition.opponentPoints
            let day = isYou ? today?.ownerAcceptedPoints : today?.opponentRevealedPoints
            content
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier(isYou ? "competition.scoreHeader.naren" : "competition.scoreHeader.alex")
                .accessibilityLabel(
                    stage.showsScores
                        ? "\(stage.name(holder)), \(period) \(competitionPointsAccessibilityText(day)), \(total) \(competitionPointsAccessibilityText(points))"
                        : stage.name(holder)
                )
                .modifier(CompetitionProfileAction(
                    route: stage.opensProfiles ? stage.route(holder) : nil,
                    name: isYou ? competition.ownerDisplayName : competition.opponentDisplayName
                ))
        }
    }
}

struct CompetitionCompactStage: View {
    let competition: LocalCompetitionPresentation
    var belt: CompetitionBelt? = nil
    var reaction: CompetitionReaction? = nil
    var isUpdating = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))
        layout {
            PersonAvatar(
                name: competition.opponentDisplayName,
                photo: competition.opponentProfileID,
                size: 46,
                isBot: competition.isPractice,
                holdsBelt: belt?.holder == .them,
                says: reaction?.kind
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(competition.opponentDisplayName)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(isStacked ? nil : 1)
                HStack(spacing: 7) {
                    DotText(isUpdating ? "Updating…" : status)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .contentTransition(.opacity)
                        .fixedSize(horizontal: false, vertical: true)
                    if belt?.holder == .you {
                        BeltPlate().frame(width: 20)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CompetitionScorePair(
                you: competition.userPoints, them: competition.opponentPoints, id: competition.id
            )
        }
        .animation(Motion.fade, value: isUpdating)
        .padding(.horizontal, Theme.cardInset)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stage(light: UnitPoint(x: light, y: 0.5), strength: 0.16, radius: 130)
    }

    private var light: Double {
        switch competitionLeadSide(
            userPoints: competition.userPoints, opponentPoints: competition.opponentPoints
        ) {
        case .you: 0.66
        case .them: 0.92
        case .square: 0.79
        }
    }

    private var status: String {
        let title = competitionStatusText(competition, style: .card, locale: locale, timeZone: timeZone).title
        let day = competition.isPractice ? title.replacingOccurrences(of: "Practice · ", with: "") : title
        return [competition.metrics.shortText, day].compactMap { $0 }.joined(separator: " · ")
    }
}

struct CompetitionScorePair: View {
    let you: Double
    let them: Double
    let id: CompetitionID
    var style: Font.TextStyle = .title

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .title) private var slashHeight: CGFloat = 24

    var body: some View {
        HStack(spacing: 9) {
            Text(competitionPointsText(you, locale: locale))
                .foregroundStyle(Theme.you)
                .scoreRoll(you, id: id)
            SlantedBar()
                .fill(Theme.ink.opacity(0.26))
                .frame(width: 2, height: slashHeight)
                .accessibilityHidden(true)
            Text(competitionPointsText(them, locale: locale))
                .foregroundStyle(Theme.ink)
                .scoreRoll(them, id: id)
        }
        .font(.score(style))
        .fixedSize()
    }
}

struct CompetitionScoreText: View {
    let you: Double
    let them: Double
    var digits = 0
    var style: Font.TextStyle = .title3

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 7) {
            Text(competitionPointsText(you, fractionDigits: digits, locale: locale))
                .foregroundStyle(you >= them ? Theme.ink : Theme.tertiary)
            SlantedBar()
                .fill(Theme.outline)
                .frame(width: 2, height: 17)
                .accessibilityHidden(true)
            Text(competitionPointsText(them, fractionDigits: digits, locale: locale))
                .foregroundStyle(them >= you ? Theme.ink : Theme.tertiary)
        }
        .font(.score(style))
        .fixedSize()
    }
}

struct CompetitionDaySelection {
    let ordinal: Int?
    let label: (LocalCompetitionDayPresentation) -> String
    let select: (Int) -> Void
}

struct CompetitionWeekBars: View {
    let days: [LocalCompetitionDayPresentation]
    let currentDayOrdinal: Int?
    var selection: CompetitionDaySelection? = nil

    @Namespace private var marker
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.launchStage) private var launchStage
    @Environment(\.locale) private var locale

    var body: some View {
        if let selection {
            row { index, day in slot(index, day, selection) }
                .moving(Motion.settle, value: selection.ordinal)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("competition.weekStrip")
        } else {
            row { index, day in
                VStack(spacing: 8) {
                    track(index, day)
                    if dynamicTypeSize < .xxLarge {
                        letter(day, isSelected: false)
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func row<Column: View>(
        @ViewBuilder column: @escaping (Int, LocalCompetitionDayPresentation) -> Column
    ) -> some View {
        HStack(spacing: 7) {
            ForEach(Array(days.enumerated()), id: \.element.ordinal) { index, day in
                column(index, day)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder
    private func slot(
        _ index: Int,
        _ day: LocalCompetitionDayPresentation,
        _ selection: CompetitionDaySelection
    ) -> some View {
        let isSelected = day.ordinal == selection.ordinal
        let content = VStack(spacing: 6) {
            track(index, day)
            letter(day, isSelected: isSelected)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHidden(true)
                .frame(width: 30, height: 30)
                .background {
                    if isSelected {
                        Circle()
                            .fill(Theme.ink)
                            .matchedGeometryEffect(id: "day", in: marker)
                    }
                }
        }
        .padding(.top, 8)
        .contentShape(Rectangle().inset(by: -4))
        if day.ownerLatestAvailability == .notYetOccurred {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(selection.label(day))
                .accessibilityIdentifier("competition.strip.day.\(day.ordinal)")
        } else {
            Button { selection.select(day.ordinal) } label: { content }
                .buttonStyle(.plain)
                .accessibilityLabel(selection.label(day))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityHint(isSelected ? "" : "Shows this day’s breakdown")
                .accessibilityShowsLargeContentViewer { Text(selection.label(day)) }
                .accessibilityIdentifier("competition.strip.day.\(day.ordinal)")
        }
    }

    private func track(_ index: Int, _ day: LocalCompetitionDayPresentation) -> some View {
        bar(day)
            .frame(height: 8)
            .scaleEffect(x: launchStage == .waiting ? 0 : 1, anchor: .leading)
            .moving(Motion.grow(index, of: days.count), value: launchStage)
    }

    private func letter(_ day: LocalCompetitionDayPresentation, isSelected: Bool) -> some View {
        let isToday = day.ordinal == currentDayOrdinal
        return Text(competitionWeekdayLetter(day.day, locale: locale))
            .font(.caption.weight(isToday || isSelected ? .bold : .medium))
            .foregroundStyle(isSelected ? Theme.onInk : isToday ? Theme.ink : Theme.secondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private func bar(_ day: LocalCompetitionDayPresentation) -> some View {
        switch competitionDayOutcome(day, currentDayOrdinal: currentDayOrdinal) {
        case .won: SlantedBar().fill(Theme.youFill)
        case .lost: SlantedBar().fill(Theme.ink)
        case .tied: SlantedBar().fill(Theme.tertiary)
        case .upcoming: SlantedBar().fill(Theme.ink.opacity(0.15))
        case .noData: HatchBar()
        case .today:
            let you = day.ownerAcceptedPoints ?? 0
            let them = day.opponentRevealedPoints ?? 0
            if you + them > 0 {
                CompetitionSplitBar(
                    share: you / (you + them), leading: Theme.youFill, trailing: Theme.ink
                )
            } else {
                SlantedBar().fill(Theme.ink.opacity(0.34))
            }
        }
    }
}

func competitionLeadLineText(
    _ competition: LocalCompetitionPresentation,
    locale: Locale = .current
) -> String {
    let margin = competitionDisplayedMargin(
        userPoints: competition.userPoints, opponentPoints: competition.opponentPoints
    )
    guard margin != 0 else { return "All square" }
    let points = competitionPointsText(abs(margin), locale: locale)
    return margin > 0 ? "You lead by \(points)" : "\(competition.opponentDisplayName) leads by \(points)"
}

func competitionDayOneLineText(
    _ competition: LocalCompetitionPresentation,
    locale: Locale = .current
) -> String {
    guard let first = competition.days.first?.day
        ?? competition.acceptedConfiguration?.schedule.startDay
    else {
        return "Day 1 starts on the next match day"
    }
    return "Day 1 is \(weekdayName(first, locale: locale))"
}

func competitionWeekdayLetter(_ day: CompetitionDay, locale: Locale = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.locale = locale
    guard let date = calendar.date(
        from: DateComponents(year: day.year, month: day.month, day: day.day)
    ) else {
        return ""
    }
    return calendar.veryShortWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
}

private struct CompetitionZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var competitionZoomNamespace: Namespace.ID? {
        get { self[CompetitionZoomNamespaceKey.self] }
        set { self[CompetitionZoomNamespaceKey.self] = newValue }
    }
}

extension View {
    func competitionZoomSource(_ id: CompetitionID) -> some View {
        modifier(CompetitionZoomSource(id: id))
    }

    func competitionZoomDestination(
        _ id: CompetitionID, in namespace: Namespace.ID, isOn: Bool
    ) -> some View {
        modifier(CompetitionZoomDestination(id: id, namespace: namespace, isOn: isOn))
    }
}

private struct CompetitionZoomSource: ViewModifier {
    let id: CompetitionID
    @Environment(\.competitionZoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if #available(iOS 18, *), let namespace {
            content.matchedTransitionSource(id: id, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: Theme.stageRadius, style: .continuous))
            }
        } else {
            content
        }
    }
}

private struct CompetitionZoomDestination: ViewModifier {
    let id: CompetitionID
    let namespace: Namespace.ID
    @State private var zooms: Bool

    init(id: CompetitionID, namespace: Namespace.ID, isOn: Bool) {
        self.id = id
        self.namespace = namespace
        _zooms = State(initialValue: isOn && !UIAccessibility.isReduceMotionEnabled)
    }

    func body(content: Content) -> some View {
        if #available(iOS 18, *), zooms {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}
