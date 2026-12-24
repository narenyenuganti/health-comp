import CompetitionCore
import SwiftUI

struct CompetitionWeekList: View {
    let days: [LocalCompetitionDayPresentation]
    let currentDayOrdinal: Int?
    let now: Date
    let opponentName: String
    var isGrown = true
    var selectDay: ((LocalCompetitionDayPresentation) -> Void)? = nil
    var reactions: CompetitionDayReactions? = nil

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 18) {
            ForEach(Array(days.enumerated()), id: \.element.ordinal) { index, day in
                row(day, index: index)
                    .accessibilityIdentifier("competition.day.\(day.ordinal)")
            }
        }
    }

    @ViewBuilder
    private func row(_ day: LocalCompetitionDayPresentation, index: Int) -> some View {
        if let selectDay {
            Button { selectDay(day) } label: {
                comparison(day, index: index)
                    .contentShape(Rectangle().inset(by: -9))
            }
            .buttonStyle(CompetitionPressButtonStyle())
            .contextMenu {
                if let reactions, competitionCanReactToDay(day, currentDayOrdinal: currentDayOrdinal) {
                    Section("React to \(opponentName)’s \(weekdayName(day.day, locale: locale))") {
                        ForEach(CompetitionReactionKind.allCases, id: \.self) { kind in
                            Button("\(kind.emoji) \(kind.spokenName)") {
                                reactions.react(day.ordinal, kind)
                            }
                        }
                    }
                }
            }
            .accessibilityLabel(label(day))
            .accessibilityHint("Opens this day’s breakdown")
        } else {
            comparison(day, index: index)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label(day))
        }
    }

    private func comparison(_ day: LocalCompetitionDayPresentation, index: Int) -> some View {
        CompetitionComparisonRow(
            title: weekdayName(day.day, locale: locale),
            you: day.ownerAcceptedPoints,
            them: day.opponentRevealedPoints,
            maximum: day.dailyMaximum,
            youText: competitionOwnerCellText(competitionOwnerChartState(day)),
            themText: competitionOpponentCellText(day),
            emoji: reactions?.sent(day.ordinal)?.emoji,
            isGrown: isGrown,
            order: index,
            opponentName: opponentName
        )
    }

    private func label(_ day: LocalCompetitionDayPresentation) -> String {
        let scores = competitionDayAccessibilityLabel(
            day,
            currentDayOrdinal: currentDayOrdinal,
            opponentName: opponentName,
            now: now
        )
        guard let sent = reactions?.sent(day.ordinal) else { return scores }
        return "\(scores) You reacted with \(sent.spokenName.lowercased())."
    }
}

struct CompetitionDayReactions {
    let sent: (Int) -> CompetitionReactionKind?
    let react: (Int, CompetitionReactionKind) -> Void
}

func competitionCanReactToDay(
    _ day: LocalCompetitionDayPresentation,
    currentDayOrdinal: Int?
) -> Bool {
    day.ownerLatestAvailability != .notYetOccurred
        && day.ordinal < currentDayOrdinal ?? .max
        && day.opponentRevealedPoints != nil
}

struct CompetitionLeadLine: Equatable {
    let margins: [Double]
    let changes: [Double]
}

func competitionLeadLine(
    _ days: [LocalCompetitionDayPresentation],
    currentDayOrdinal: Int?
) -> CompetitionLeadLine? {
    var raw = 0.0
    var margins = [0.0]
    for day in days {
        guard day.ownerLatestAvailability != .notYetOccurred,
              day.ordinal < currentDayOrdinal ?? .max
        else { break }
        raw += (day.ownerAcceptedPoints ?? 0) - (day.opponentRevealedPoints ?? 0)
        margins.append(raw.rounded(.toNearestOrAwayFromZero))
    }
    guard margins.count > 1 else { return nil }
    var changes: [Double] = []
    var youLead: Bool?
    for k in 1 ..< margins.count where margins[k] != 0 {
        let a = margins[k - 1], b = margins[k]
        if let youLead, youLead != (b > 0) {
            changes.append(Double(k - 1) + (a == 0 ? 0 : abs(a) / (abs(a) + abs(b))))
        }
        youLead = b > 0
    }
    return CompetitionLeadLine(margins: margins, changes: changes)
}

struct CompetitionLeadMoment: Equatable {
    let index: Int
    let day: CompetitionDay
    let isYours: Bool
    let title: String
    let points: String

    var text: String { "\(title), \(points)" }
}

func competitionLeadMoments(
    _ line: CompetitionLeadLine,
    days: [LocalCompetitionDayPresentation],
    opponentName: String
) -> [CompetitionLeadMoment] {
    let ended = Array(days.prefix(line.margins.count - 1))
    var moments: [CompetitionLeadMoment] = []
    if let low = line.margins.indices.dropFirst().min(by: { line.margins[$0] < line.margins[$1] }),
       line.margins[low] < 0 {
        moments.append(CompetitionLeadMoment(
            index: low,
            day: ended[low - 1].day,
            isYours: false,
            title: "\(opponentName)’s biggest lead",
            points: competitionPointsText(-line.margins[low])
        ))
    }
    if let best = ended.indices.filter({ (ended[$0].ownerAcceptedPoints ?? 0) > 0 })
        .max(by: { ended[$0].ownerAcceptedPoints! < ended[$1].ownerAcceptedPoints! }),
       !moments.contains(where: { $0.index == best + 1 }) {
        moments.append(CompetitionLeadMoment(
            index: best + 1,
            day: ended[best].day,
            isYours: true,
            title: "Your best day",
            points: competitionPointsText(ended[best].ownerAcceptedPoints)
        ))
    }
    return moments
}

func competitionLeadMomentY(
    at point: CGPoint,
    axis: CGFloat,
    changes: [CGFloat],
    height: CGFloat,
    radius: CGFloat = 12
) -> CGFloat {
    let reachX = 1.5 + 13 * tan(12 * CGFloat.pi / 180) + radius
    let reachY = 13 + radius
    guard abs(point.y - axis) < reachY,
          changes.contains(where: { abs($0 - point.x) < reachX })
    else { return point.y }
    let above = axis - reachY - 1, below = axis + reachY + 1
    let prefersBelow = point.y > axis
    if prefersBelow { return below <= height - radius ? below : above }
    return above >= radius ? above : below
}

struct CompetitionLeadLineView: View {
    let line: CompetitionLeadLine
    let days: [LocalCompetitionDayPresentation]
    let currentDayOrdinal: Int?
    let opponentName: String
    var you: PersonAvatar? = nil
    var them: PersonAvatar? = nil
    var isDrawn = true
    var usesBothSides = false
    var height: CGFloat? = nil

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var endLabelWidth: CGFloat = 50

    private static let minimumScale = 50.0
    private static let markerRadius: CGFloat = 13

    private var crossesOver: Bool {
        (line.margins.max() ?? 0) > 0 && (line.margins.min() ?? 0) < 0
    }
    private var last: Double { line.margins.last ?? 0 }
    private var lastDay: Int { line.margins.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            chart
                .frame(height: height ?? (crossesOver ? 148 : 112))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText)
                .accessibilityIdentifier("competition.leadLine")
            if dynamicTypeSize < .xxLarge {
                weekdays
            }
            if !moments.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(moments.indices, id: \.self) { momentRow($0, moments[$0]) }
                }
                .padding(.top, 16)
            }
        }
    }

    private var moments: [CompetitionLeadMoment] {
        guard you != nil, them != nil else { return [] }
        return competitionLeadMoments(line, days: days, opponentName: opponentName)
    }

    @ViewBuilder
    private func momentRow(_ index: Int, _ moment: CompetitionLeadMoment) -> some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            avatar(moment)
            Text(moment.title)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !isStacked { Spacer(minLength: 0) }
            Text(weekdayName(moment.day, locale: locale))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            Text(moment.points)
                .font(.score(.title3))
                .foregroundStyle(Theme.ink)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weekdayName(moment.day)): \(moment.text)")
        .accessibilityIdentifier("competition.leadLine.moment.\(index + 1)")
    }

    private var chart: some View {
        GeometryReader { proxy in
            let high = line.margins.max() ?? 0, low = line.margins.min() ?? 0
            let endX = x(Double(lastDay), in: proxy.size.width)
            let isLabelBeside = endX + 20 + endLabelWidth <= proxy.size.width
            let labelRoom: CGFloat = isLabelBeside ? 0 : 24
            let usesTop = usesBothSides || high > 0 || low >= 0
            let usesBottom = usesBothSides || low < 0
            let topInset: CGFloat = usesTop ? Self.markerRadius + 2 + (last >= 0 ? labelRoom : 0) : 4
            let bottomInset: CGFloat = usesBottom ? Self.markerRadius + 2 + (last < 0 ? labelRoom : 0) : 4
            let plot = CGRect(
                x: 0, y: topInset,
                width: proxy.size.width,
                height: proxy.size.height - topInset - bottomInset
            )
            let top = usesTop ? max(high, Self.minimumScale) : 0
            let bottom = usesBottom ? max(-low, Self.minimumScale) : 0
            let y: (Double) -> CGFloat = { margin in
                plot.minY + plot.height * CGFloat((top - margin) / (top + bottom))
            }
            let axis = y(0)
            let points = line.margins.indices.map {
                CGPoint(x: x(Double($0), in: plot.width), y: y(line.margins[$0]))
            }
            let end = points[lastDay]
            let pictureY: (Int) -> CGFloat = { index in
                competitionLeadMomentY(
                    at: points[index],
                    axis: axis,
                    changes: line.changes.map { x($0, in: plot.width) },
                    height: proxy.size.height - (last < 0 ? labelRoom : 0),
                    radius: Self.markerRadius
                )
            }
            let endY = moments.contains { $0.index == lastDay } ? pictureY(lastDay) : end.y

            ZStack(alignment: .topLeading) {
                Path { $0.addLines([CGPoint(x: 0, y: axis), CGPoint(x: proxy.size.width, y: axis)]) }
                    .stroke(Theme.hairline, lineWidth: 1.5)
                ZStack(alignment: .topLeading) {
                    if high > 0 {
                        side(points, axis: axis, clip: CGRect(x: -8, y: -8, width: proxy.size.width + 16, height: axis + 8), color: Theme.youFill, isAbove: true)
                    }
                    if low < 0 {
                        side(points, axis: axis, clip: CGRect(x: -8, y: axis, width: proxy.size.width + 16, height: proxy.size.height), color: Theme.ink, isAbove: false)
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle()
                        .padding(-8)
                        .scaleEffect(x: isDrawn ? 1 : 0, anchor: .leading)
                }
                .moving(Motion.sweep, value: isDrawn)
                ForEach(line.changes.indices, id: \.self) { index in
                    let change = line.changes[index]
                    SlantedBar()
                        .fill(Theme.ink)
                        .frame(width: 3, height: 24)
                        .scaleEffect(y: isDrawn ? 1 : 0)
                        .moving(arrival(change), value: isDrawn)
                        .position(x: x(change, in: plot.width), y: axis)
                }
                Circle()
                    .fill(last > 0 ? Theme.youFill : last < 0 ? Theme.ink : Theme.tertiary)
                    .frame(width: 11, height: 11)
                    .padding(2.5)
                    .background(Theme.panel, in: Circle())
                    .scaleEffect(isDrawn ? 1 : 0)
                    .moving(arrival(Double(lastDay)), value: isDrawn)
                    .position(end)
                ForEach(moments.indices, id: \.self) { index in
                    let moment = moments[index]
                    avatar(moment)
                        .padding(2.5)
                        .background(Theme.panel, in: Circle())
                        .scaleEffect(isDrawn ? 1 : 0)
                        .moving(Motion.pop.delay(0.8 * Double(moment.index) / Double(max(lastDay, 1))), value: isDrawn)
                        .position(x: points[moment.index].x, y: pictureY(moment.index))
                }
                Text(competitionSignedMarginText(userPoints: last, opponentPoints: 0))
                    .font(.score(.title3))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: endLabelWidth - 6, alignment: isLabelBeside ? .leading : .center)
                    .opacity(isDrawn ? 1 : 0)
                    .animation(Motion.late, value: isDrawn)
                    .position(
                        x: isLabelBeside
                            ? end.x + (moments.contains { $0.index == lastDay } ? 20 : 13) + (endLabelWidth - 6) / 2
                            : min(end.x, proxy.size.width - endLabelWidth / 2 + 3),
                        y: isLabelBeside
                            ? min(max(endY, 12), proxy.size.height - 12)
                            : last < 0 ? min(endY + 26, proxy.size.height - 10) : max(endY - 26, 10)
                    )
            }
        }
    }

    private func side(
        _ points: [CGPoint], axis: CGFloat, clip: CGRect, color: Color, isAbove: Bool
    ) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addLines(points)
                path.addLine(to: CGPoint(x: points.last?.x ?? 0, y: axis))
                path.addLine(to: CGPoint(x: 0, y: axis))
                path.closeSubpath()
            }
            .fill(LinearGradient(
                colors: [color.opacity(isAbove ? 0.34 : 0.03), color.opacity(isAbove ? 0.04 : 0.16)],
                startPoint: .top,
                endPoint: .bottom
            ))
            Path { $0.addLines(points) }
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .butt, lineJoin: .round))
        }
        .clipShape(Rectangle().path(in: clip))
    }

    private func x(_ position: Double, in width: CGFloat) -> CGFloat {
        let step = width / CGFloat(max(days.count, 1))
        return position < 1 ? CGFloat(position) * step / 2 : (CGFloat(position) - 0.5) * step
    }

    @ViewBuilder
    private func avatar(_ moment: CompetitionLeadMoment) -> some View {
        if let person = moment.isYours ? you : them { person }
    }

    private func arrival(_ day: Double) -> Animation {
        Motion.grow(Int(day.rounded()), of: lastDay + 1)
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.ordinal) { day in
                Text(competitionWeekdayLetter(day.day, locale: locale))
                    .font(.caption.weight(day.ordinal == currentDayOrdinal ? .bold : .medium))
                    .foregroundStyle(day.ordinal == currentDayOrdinal ? Theme.ink : Theme.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var accessibilityText: String {
        let points = competitionPointsText(abs(last))
        let standing = last > 0
            ? "you led by \(points)"
            : last < 0 ? "\(opponentName) led by \(points)" : "it was all square"
        let changes = switch line.changes.count {
        case 0: "The lead never changed hands."
        case 1: "The lead changed hands once."
        default: "The lead changed hands \(line.changes.count) times."
        }
        return "The lead after each day. \(changes) After Day \(lastDay), \(standing)."
    }
}

func competitionLeadChangesText(_ line: CompetitionLeadLine) -> String? {
    switch line.changes.count {
    case 0: nil
    case 1: "1 lead change"
    default: "\(line.changes.count) lead changes"
    }
}

func competitionStandTitle(_ days: [LocalCompetitionDayPresentation]) -> String {
    days.contains { $0.ownerAcceptedSnapshot?.standMode == .rollHours } ? "Roll" : "Stand"
}

func competitionRingShares(
    _ snapshot: ActivitySnapshot,
    perRingCap: Double?
) -> [Double] {
    [snapshot.move, snapshot.exercise, snapshot.standOrRoll].map {
        reading -> Double in
        guard let value = reading.value, let goal = reading.goal,
              value.isFinite, goal.isFinite, value >= 0, goal > 0
        else { return 0 }
        let share = value / goal
        return perRingCap.map { min($0 / 100, share) } ?? share
    }
}

func competitionDayOutcome(
    _ day: LocalCompetitionDayPresentation,
    currentDayOrdinal: Int?
) -> CompetitionDayOutcome {
    competitionDayOutcome(
        ordinal: day.ordinal,
        currentDayOrdinal: currentDayOrdinal,
        hasOccurred: day.ownerLatestAvailability != .notYetOccurred,
        ownerPoints: day.ownerAcceptedPoints,
        opponentPoints: day.opponentRevealedPoints
    )
}

func competitionDayListText(_ ordinals: Set<Int>, locale: Locale = .current) -> String? {
    let sorted = ordinals.sorted()
    switch sorted.count {
    case 1: return "Day \(sorted[0])"
    case 2, 3:
        return "Days " + sorted.map(String.init).formatted(.list(type: .and).locale(locale))
    default: return nil
    }
}

private func competitionOwnerCellText(_ state: CompetitionChartState) -> String {
    switch state {
    case let .score(points), let .missingWithScore(points),
         let .unavailableWithScore(points):
        competitionPointsText(points)
    case .missing, .unavailable: "No data"
    case .unscored: "Not scored"
    case .future: "Upcoming"
    }
}

private func competitionOpponentCellText(_ day: LocalCompetitionDayPresentation) -> String {
    day.opponentRevealedPoints.map { competitionPointsText($0) }
        ?? (day.opponentReportedNoData ? "No data" : "Not synced")
}

private func competitionDayDate(_ day: CompetitionDay) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = competitionDayTimeZone
    return calendar.date(
        from: DateComponents(year: day.year, month: day.month, day: day.day)
    )
}

private let competitionDayTimeZone = TimeZone(identifier: "UTC")!

func weekdayText(_ day: CompetitionDay, locale: Locale = .current) -> String {
    guard let date = competitionDayDate(day) else {
        return "\(day.month)/\(day.day)"
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = competitionDayTimeZone
    calendar.locale = locale
    let index = calendar.component(.weekday, from: date) - 1
    return calendar.shortWeekdaySymbols[index]
}

func weekdayName(_ day: CompetitionDay, locale: Locale = .current) -> String {
    guard let date = competitionDayDate(day) else {
        return "\(day.month)/\(day.day)"
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = competitionDayTimeZone
    calendar.locale = locale
    let index = calendar.component(.weekday, from: date) - 1
    return calendar.weekdaySymbols[index]
}

func competitionDayText(
    _ day: CompetitionDay,
    weekday: Bool = true,
    now: Date = Date.now,
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> String {
    guard let date = competitionDayDate(day) else {
        return "\(day.month)/\(day.day)"
    }
    return competitionDayText(
        date,
        weekday: weekday,
        includesYear: day.year != competitionYear(of: now, timeZone: timeZone),
        locale: locale,
        timeZone: competitionDayTimeZone
    )
}

func competitionWeekText(
    _ first: CompetitionDay,
    _ last: CompetitionDay,
    includesYear: Bool? = nil,
    now: Date = Date.now,
    locale: Locale = .current,
    timeZone: TimeZone = .current
) -> String {
    guard let firstDate = competitionDayDate(first),
          let lastDate = competitionDayDate(last)
    else {
        return "\(first.month)/\(first.day) – \(last.month)/\(last.day)"
    }
    return competitionWeekText(
        firstDate,
        lastDate,
        includesYear: includesYear ?? (last.year != competitionYear(of: now, timeZone: timeZone)),
        locale: locale,
        timeZone: competitionDayTimeZone
    )
}
