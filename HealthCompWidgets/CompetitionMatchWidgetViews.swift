import SwiftUI
import WidgetKit

struct CompetitionMatchWidgetView: View {
    let entry: CompetitionWidgetEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        let redacted = redactionReasons.contains(.privacy)
        Group {
            switch CompetitionWidgetSnapshot.content(
                entry.snapshot, personID: entry.personID, at: entry.date
            ) {
            case let .match(match):
                matchView(match)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(match.accessibilityLabel(
                        at: entry.date,
                        redacted: redacted,
                        circular: family == .accessoryCircular,
                        standings: family == .systemMedium
                    ))
                    .accessibilityIdentifier("widget.match")
                    .widgetURL(match.url)
            case let .empty(text):
                EmptyStateView(text: text)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        redacted && text.namesSomeone
                            ? text.redactedAccessibilityLabel : text.accessibilityLabel
                    )
                    .accessibilityIdentifier("widget.empty")
            }
        }
        .modifier(WidgetBackground(family: family, light: light))
    }

    private var light: UnitPoint {
        let isWide = family == .systemMedium
        let height = isWide ? 0.36 : 0.26
        guard case let .match(match) = CompetitionWidgetSnapshot.content(
            entry.snapshot, personID: entry.personID, at: entry.date
        ) else { return UnitPoint(x: isWide ? 0.36 : 0.27, y: height) }
        guard match.group == nil || match.group?.isDoubles == true else { return UnitPoint(x: 0.2, y: 0.3) }
        guard match.state(at: entry.date) != .scheduled else { return UnitPoint(x: 0.5, y: height) }
        return switch competitionLeadSide(userPoints: match.userPoints, opponentPoints: match.opponentPoints) {
        case .you: UnitPoint(x: isWide ? 0.14 : 0.28, y: height)
        case .them: UnitPoint(x: isWide ? 0.86 : 0.72, y: height)
        case .square: UnitPoint(x: 0.5, y: height)
        }
    }

    @ViewBuilder
    private func matchView(_ match: CompetitionWidgetSnapshot.Match) -> some View {
        switch (family, match.group) {
        case let (.systemSmall, group?): GroupSmallView(match: match, group: group, date: entry.date)
        case let (.systemMedium, group?): GroupMediumView(match: match, group: group, date: entry.date)
        default: duelView(match)
        }
    }

    @ViewBuilder
    private func duelView(_ match: CompetitionWidgetSnapshot.Match) -> some View {
        switch family {
        case .systemMedium: MediumView(match: match, date: entry.date)
        case .accessoryRectangular: RectangularView(match: match, date: entry.date)
        case .accessoryCircular: CircularView(match: match, date: entry.date)
        default: SmallView(match: match, date: entry.date)
        }
    }
}

private struct WidgetBackground: ViewModifier {
    let family: WidgetFamily
    let light: UnitPoint

    @ViewBuilder
    func body(content: Content) -> some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                content
            }
            .containerBackground(for: .widget) { Color.clear }
        case .accessoryRectangular:
            content.containerBackground(for: .widget) { Color.clear }
        default:
            content
                .environment(\.colorScheme, .dark)
                .containerBackground(for: .widget) {
                    StageBackground(light: light, strength: 0.34, radius: 120)
                }
        }
    }
}

private extension CompetitionWidgetSnapshot.Match {
    func headline(at date: Date) -> String {
        (leadLine(at: date) ?? "Tied").trimmingCharacters(in: ["."])
    }

    func smallStatus(at date: Date) -> String {
        let status = isStale(at: date) ? updatedLine(at: date) : nil
        return "\(name) · \(status ?? mediumStatus(at: date))"
    }
}

private struct WidgetSlash: View {
    let height: CGFloat

    var body: some View {
        SlantedBar()
            .fill(Theme.ink.opacity(0.24))
            .frame(width: 2, height: height)
            .accessibilityHidden(true)
    }
}

private struct WidgetScore: View {
    let text: String
    var other = ""
    let points: Double
    let size: CGFloat
    let isYou: Bool
    let id: String
    var alignment = Alignment.center

    var body: some View {
        ZStack(alignment: alignment) {
            if other.count > text.count {
                Text(other).hidden().accessibilityHidden(true)
            }
            Text(text)
                .foregroundStyle(isYou ? Theme.youFill : Theme.ink)
                .scoreRoll(points, id: id)
                .widgetAccentable(isYou)
                .privacySensitive()
        }
        .font(.score(size: size).monospacedDigit())
        .minimumScaleFactor(0.4)
        .lineLimit(1)
    }
}

private struct FittedScores<Scores: View>: View {
    @ViewBuilder let scores: (CGFloat) -> Scores

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([1, 0.92, 0.84, 0.76, 0.68, 0.6, 0.5], id: \.self) { scores($0) }
        }
    }
}

private struct SmallView: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    @ScaledMetric(relativeTo: .title) private var scoreSize: CGFloat = 30

    private var isScheduled: Bool { match.state(at: date) == .scheduled }

    var body: some View {
        ViewThatFits(in: .vertical) {
            layout(face: 44, showsStatus: true, showsWeek: true)
            layout(face: 38, showsStatus: false, showsWeek: true)
            layout(face: 34, showsStatus: false, showsWeek: false)
        }
    }

    private func layout(face: CGFloat, showsStatus: Bool, showsWeek: Bool) -> some View {
        VStack(spacing: 0) {
            FittedScores { scale in
                HStack(alignment: .top, spacing: 0) {
                    side(isYou: true, face: face, score: scoreSize * scale)
                    WidgetSlash(height: face)
                        .padding(.top, 3)
                    side(isYou: false, face: face, score: scoreSize * scale)
                }
            }
            Spacer(minLength: 4)
            Text(isScheduled ? match.name : match.headline(at: date))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .privacySensitive()
            if showsStatus || isScheduled {
                Text(isScheduled ? match.status(at: date) : match.smallStatus(at: date))
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
                    .privacySensitive(!isScheduled)
            }
            if showsWeek, !isScheduled {
                CompetitionMatchStrip(match: match, date: date, height: 6, spacing: 3) { _, outcome, bar in
                    bar.widgetAccentable(outcome == .won)
                }
                .padding(.top, 7)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func side(isYou: Bool, face: CGFloat, score: CGFloat) -> some View {
        VStack(spacing: 4) {
            CompetitionFace(
                name: isYou ? "You" : match.name,
                photoID: match.photoID,
                size: isScheduled ? face * 1.2 : face,
                isYou: isYou,
                holdsBelt: match.belt?.holder == (isYou ? .you : .them)
            )
            if !isScheduled {
                WidgetScore(
                    text: isYou ? match.userPointsText() : match.opponentPointsText(),
                    other: isYou ? match.opponentPointsText() : match.userPointsText(),
                    points: isYou ? match.userPoints : match.opponentPoints,
                    size: score, isYou: isYou, id: "\(match.id)"
                )
            }
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
    }
}

private struct MediumView: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 38

    private var isScheduled: Bool { match.state(at: date) == .scheduled }

    var body: some View {
        ViewThatFits(in: .vertical) {
            layout(face: 60, showsWeek: true)
            layout(face: 48, showsWeek: true)
            layout(face: 40, showsWeek: false)
        }
    }

    private func layout(face: CGFloat, showsWeek: Bool) -> some View {
        VStack(spacing: 0) {
            FittedScores { scale in
                HStack(spacing: 0) {
                    side(isYou: true, face: face, score: scoreSize * scale)
                    WidgetSlash(height: face)
                    side(isYou: false, face: face, score: scoreSize * scale)
                }
            }
            Spacer(minLength: 6)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(isScheduled ? match.status(at: date) : match.headline(at: date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .privacySensitive(!isScheduled)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if !isScheduled {
                    ViewThatFits(in: .horizontal) {
                        Text([match.mediumStatus(at: date), match.updatedLine(at: date)]
                            .compactMap { $0 }.joined(separator: " · "))
                        Text(match.mediumStatus(at: date))
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if showsWeek {
                CompetitionMatchStrip(match: match, date: date, height: 7, spacing: 5) { _, outcome, bar in
                    bar.widgetAccentable(outcome == .won)
                }
                .padding(.top, 9)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func side(isYou: Bool, face: CGFloat, score: CGFloat) -> some View {
        let portrait = CompetitionFace(
            name: isYou ? "You" : match.name,
            photoID: match.photoID,
            size: face,
            isYou: isYou,
            holdsBelt: match.belt?.holder == (isYou ? .you : .them)
        )
        let words = VStack(alignment: isYou ? .leading : .trailing, spacing: -1) {
            Text(isYou ? "You" : match.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isScheduled ? Theme.ink : Theme.secondary)
                .lineLimit(isScheduled ? 2 : 1)
                .minimumScaleFactor(0.7)
                .privacySensitive(!isYou)
                .frame(idealWidth: 0, maxWidth: .infinity, alignment: isYou ? .leading : .trailing)
            if !isScheduled {
                WidgetScore(
                    text: isYou ? match.userPointsText() : match.opponentPointsText(),
                    other: isYou ? match.opponentPointsText() : match.userPointsText(),
                    points: isYou ? match.userPoints : match.opponentPoints,
                    size: score, isYou: isYou, id: "\(match.id)",
                    alignment: isYou ? .leading : .trailing
                )
            }
        }
        return HStack(spacing: 8) {
            if isYou {
                portrait
                words
            } else {
                words
                portrait
            }
        }
        .offset(x: isYou ? 0 : (CompetitionFace.frame(face) - face) / 2)
        .padding(isYou ? .trailing : .leading, 10)
        .frame(maxWidth: .infinity, alignment: isYou ? .leading : .trailing)
    }
}

private struct GroupSmallView: View {
    let match: CompetitionWidgetSnapshot.Match
    let group: CompetitionWidgetSnapshot.Group
    let date: Date

    @ScaledMetric(relativeTo: .largeTitle) private var placeSize: CGFloat = 50
    @ScaledMetric(relativeTo: .title) private var teamSize: CGFloat = 30

    private var teams: [CompetitionWidgetSnapshot.Group.Row] {
        group.rows.sorted { $0.isYou && !$1.isYou }
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            layout(showsStatus: true)
            layout(showsStatus: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: group.isDoubles ? .center : .topLeading)
    }

    private func layout(showsStatus: Bool) -> some View {
        VStack(alignment: group.isDoubles ? .center : .leading, spacing: 0) {
            if group.isDoubles {
                FittedScores { scale in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(teams.enumerated()), id: \.offset) { index, team in
                            if index > 0 { WidgetSlash(height: 34).padding(.top, 2) }
                            VStack(spacing: 2) {
                                CompetitionFaceRow(people: team.faces, size: 32)
                                WidgetScore(
                                    text: competitionPointsText(team.points),
                                    other: competitionPointsText(teams[teams.count - 1 - index].points),
                                    points: team.points,
                                    size: teamSize * scale, isYou: team.isYou,
                                    id: "\(match.id)/\(team.isYou)"
                                )
                            }
                            .padding(.horizontal, 5)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            } else {
                CompetitionFaceRow(people: group.rows.flatMap { $0.faces }, size: 30)
                if let place = match.groupPlaceText {
                    Text(place)
                        .font(.score(size: placeSize))
                        .foregroundStyle(Theme.youFill)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .widgetAccentable()
                        .privacySensitive()
                }
            }
            Spacer(minLength: 2)
            if let lead = group.lead {
                ViewThatFits(in: .horizontal) {
                    Text(lead)
                    if group.isDoubles { Text(match.teamMargin()) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .privacySensitive()
            }
            if showsStatus {
                Text(match.groupHeader(at: date) ?? group.title)
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private struct GroupMediumView: View {
    let match: CompetitionWidgetSnapshot.Match
    let group: CompetitionWidgetSnapshot.Group
    let date: Date

    @ScaledMetric(relativeTo: .title3) private var rowSize: CGFloat = 20
    @ScaledMetric(relativeTo: .largeTitle) private var teamSize: CGFloat = 42

    var body: some View {
        if group.isDoubles {
            doubles
        } else {
            let you = group.rows.firstIndex(where: \.isYou) ?? 0
            let start = max(0, min(you - 1, group.rows.count - 2))
            ViewThatFits(in: .vertical) {
                standings(group.rows)
                standings(Array(group.rows[start..<min(start + 2, group.rows.count)]))
            }
        }
    }

    private var status: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let lead = group.lead {
                Text(lead)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .privacySensitive()
                    .layoutPriority(1)
            }
            Spacer(minLength: 0)
            Text(match.groupHeader(at: date) ?? group.title)
                .font(.caption)
                .foregroundStyle(Theme.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var doubles: some View {
        let teams = group.rows.sorted { $0.isYou && !$1.isYou }
        return VStack(spacing: 0) {
            FittedScores { scale in
                HStack(spacing: 0) {
                    ForEach(Array(teams.enumerated()), id: \.offset) { index, team in
                        if index > 0 { WidgetSlash(height: 52) }
                        let faces = CompetitionFaceRow(people: team.faces, size: 42)
                        let score = WidgetScore(
                            text: competitionPointsText(team.points),
                            other: competitionPointsText(teams[teams.count - 1 - index].points),
                            points: team.points,
                            size: teamSize * scale, isYou: team.isYou, id: "\(match.id)/\(team.isYou)",
                            alignment: index == 0 ? .leading : .trailing
                        )
                        HStack(spacing: 8) {
                            if index == 0 { faces; score } else { score; faces }
                        }
                        .padding(index == 0 ? .trailing : .leading, 14)
                        .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .trailing)
                    }
                }
            }
            Spacer(minLength: 6)
            status
            CompetitionMatchStrip(match: match, date: date, height: 7, spacing: 5) { _, outcome, bar in
                bar.widgetAccentable(outcome == .won)
            }
            .padding(.top, 9)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func standings(_ rows: [CompetitionWidgetSnapshot.Group.Row]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            status
            Spacer(minLength: 0)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 9) {
                    Text("\(row.place)")
                        .font(.score(size: rowSize))
                        .foregroundStyle(row.isYou ? Theme.youFill : Theme.secondary)
                        .frame(minWidth: 11, alignment: .leading)
                    CompetitionFaceRow(people: row.faces, size: 20)
                    Text(row.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .privacySensitive(row.namesSomeone)
                    Spacer(minLength: 4)
                    WidgetScore(
                        text: competitionPointsText(row.points), points: row.points,
                        size: rowSize, isYou: row.isYou, id: "\(match.id)/\(row.name)"
                    )
                }
                .widgetAccentable(row.isYou)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RectangularView: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    @ScaledMetric(relativeTo: .title2) private var scoreSize: CGFloat = 25

    var body: some View {
        let lines = match.rectangularLines(at: date)
        if match.group == nil, match.state(at: date) != .scheduled {
            ViewThatFits(in: .vertical) {
                scoreboard(lines)
                text(Array(lines.prefix(2)))
            }
        } else {
            text(lines)
        }
    }

    private func scoreboard(_ lines: [[String]]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            choices(lines[0])
                .font(.headline)
                .privacySensitive()
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(match.userPointsText())
                    .scoreRoll(match.userPoints, id: match.id)
                    .widgetAccentable()
                SlantedBar()
                    .fill(.secondary)
                    .frame(width: 2, height: scoreSize * 0.66)
                Text(match.opponentPointsText())
                    .scoreRoll(match.opponentPoints, id: match.id)
            }
            .font(.score(size: scoreSize).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .privacySensitive()
            if match.isStale(at: date), let updated = match.updatedLine(at: date) {
                Text(updated)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                CompetitionMatchStrip(match: match, date: date, height: 5, spacing: 3) { _, outcome, bar in
                    bar.widgetAccentable(outcome == .won)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func text(_ lines: [[String]]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                choices(line)
                    .font(index == 0 ? .headline : .body)
                    .privacySensitive(index < 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choices(_ texts: [String]) -> some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(texts.enumerated()), id: \.offset) { _, choice in
                Text(choice).lineLimit(1)
            }
        }
    }
}

private struct CircularView: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date

    var body: some View {
        let circular = match.circular(at: date)
        let margin = competitionDisplayedMargin(
            userPoints: match.userPoints, opponentPoints: match.opponentPoints
        )
        VStack(spacing: 0) {
            Text(circular.caption)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
            Text(circular.value)
                .font(.score(.title2))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .scoreRoll(margin, id: "\(match.id)/\(match.state(at: date) == .scheduled)")
                .privacySensitive()
        }
        .padding(4)
    }
}

private struct EmptyStateView: View {
    let text: CompetitionWidgetEmptyText

    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(text.compact.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .font(index == 0 ? .headline : .body)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .privacySensitive(text.namesSomeone)
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            let isMedium = family == .systemMedium
            let size: CGFloat = isMedium ? 60 : 44
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    CompetitionFace(name: "You", size: size, isYou: true)
                    WidgetSlash(height: size)
                    Circle()
                        .strokeBorder(
                            Theme.ink.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])
                        )
                        .frame(width: size, height: size)
                        .overlay {
                            Image(systemName: "plus")
                                .font(.headline)
                                .foregroundStyle(Theme.ink)
                        }
                        .frame(width: CompetitionFace.frame(size))
                }
                Spacer(minLength: 6)
                    .frame(maxHeight: isMedium ? 10 : nil)
                Text(text.title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .privacySensitive(text.namesSomeone)
                if let line = text.line {
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

#Preview(as: .systemSmall) {
    CompetitionMatchWidget()
} timeline: {
    CompetitionWidgetEntry.sample(.now)
}

#Preview(as: .systemMedium) {
    CompetitionMatchWidget()
} timeline: {
    CompetitionWidgetEntry.sample(.now)
}
