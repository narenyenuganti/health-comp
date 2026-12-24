import SwiftUI

struct MatchActivityLockScreenView: View {
    let attributes: MatchActivityAttributes
    let state: MatchActivityAttributes.ContentState

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: isLarge ? 2 : 10) {
            if isLarge { MatchActivityHeader(state: state) }
            HStack(spacing: 0) {
                MatchActivityScoreColumn(
                    side: .you, attributes: attributes, state: state, size: 38,
                    face: isLarge ? nil : 48, namesInline: isLarge
                )
                if !isLarge {
                    SlantedBar()
                        .fill(Theme.ink.opacity(0.24))
                        .frame(width: 2, height: 46)
                        .accessibilityHidden(true)
                }
                MatchActivityScoreColumn(
                    side: .them, attributes: attributes, state: state, size: 38,
                    face: isLarge ? nil : 48, namesInline: isLarge
                )
            }
            MatchActivityBottomRows(state: state, showsTiming: !isLarge, showsFreshness: !isLarge)
        }
        .padding(isLarge ? 12 : 16)
        .background {
            if !isLarge {
                StageBackground(
                    light: matchActivityLight(state), strength: 0.34, radius: 150, base: .black
                )
            }
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.accessibilityText)
    }
}

private func matchActivityLight(_ state: MatchActivityAttributes.ContentState) -> UnitPoint {
    switch competitionLeadSide(userPoints: state.userPoints, opponentPoints: state.opponentPoints) {
    case .you: UnitPoint(x: 0.14, y: 0.3)
    case .them: UnitPoint(x: 0.86, y: 0.3)
    case .square: UnitPoint(x: 0.5, y: 0.3)
    }
}

extension MatchActivityAttributes.ContentState {
    var accessibilityText: String {
        [
            "\(title) · \(opponentName)",
            timing,
            MatchActivitySide.you.accessibilityLabel(self),
            MatchActivitySide.them.accessibilityLabel(self),
            leadAccessibilityText,
            freshness,
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    var leadAccessibilityText: String {
        let lead = competitionLeadSentence(
            userPoints: userPoints, opponentPoints: opponentPoints, opponentDisplayName: opponentName
        )
        return phase == .pending ? "\(lead) Not final yet." : lead
    }
}

struct MatchActivityHeader: View {
    let state: MatchActivityAttributes.ContentState

    @ScaledMetric(relativeTo: .footnote) private var dotSize: CGFloat = 6

    var body: some View {
        HStack(spacing: 6) {
            if state.phase == .live {
                Circle()
                    .fill(Theme.ink)
                    .frame(width: dotSize, height: dotSize)
                    .accessibilityHidden(true)
            }
            Text("\(state.title) · \(state.opponentName)")
                .foregroundStyle(Theme.ink)
                .minimumScaleFactor(0.8)
        }
        .themeLabel()
        .lineLimit(1)
    }
}

enum MatchActivitySide {
    case you, them

    func name(_ state: MatchActivityAttributes.ContentState) -> String {
        self == .you ? "You" : state.opponentName
    }

    func points(_ state: MatchActivityAttributes.ContentState) -> Double {
        self == .you ? state.userPoints : state.opponentPoints
    }

    var color: Color { self == .you ? Theme.youFill : Theme.ink }

    func face(
        _ state: MatchActivityAttributes.ContentState, _ attributes: MatchActivityAttributes, size: CGFloat
    ) -> CompetitionFace {
        CompetitionFace(
            name: name(state), photoID: attributes.opponentPhotoID, size: size, isYou: self == .you
        )
    }

    func accessibilityLabel(_ state: MatchActivityAttributes.ContentState) -> String {
        "\(name(state)) \(competitionPointsAccessibilityText(points(state)))"
    }
}

struct MatchActivityScoreColumn: View {
    let side: MatchActivitySide
    let attributes: MatchActivityAttributes
    let state: MatchActivityAttributes.ContentState
    let size: CGFloat
    var face: CGFloat? = nil
    var namesInline = false

    var body: some View {
        Group {
            if namesInline {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if side == .you { name; score } else { score; name }
                }
            } else {
                HStack(spacing: 9) {
                    if side == .you { portrait; words } else { words; portrait }
                }
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: side == .you ? .leading : .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(side.accessibilityLabel(state))
    }

    @ViewBuilder
    private var portrait: some View {
        if let face {
            side.face(state, attributes, size: face)
                .padding(.trailing, side == .them ? (face - CompetitionFace.frame(face)) / 2 : 0)
        }
    }

    private var words: some View {
        VStack(alignment: side == .you ? .leading : .trailing, spacing: -1) { name; score }
    }

    private var name: some View {
        Text(side.name(state))
            .themeLabel()
            .foregroundStyle(namesInline ? side.color : Theme.secondary)
            .minimumScaleFactor(0.8)
    }

    private var score: some View {
        Text(competitionPointsText(side.points(state)))
            .font(.score(size: size).monospacedDigit())
            .foregroundStyle(side.color)
            .minimumScaleFactor(0.5)
            .scoreRoll(side.points(state), id: attributes.matchID)
            .layoutPriority(1)
    }
}

struct MatchActivityBottomRows: View {
    let state: MatchActivityAttributes.ContentState
    var showsTiming = false
    var showsFreshness = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                lead
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(isLarge ? 2 : 1)
                    .minimumScaleFactor(isLarge ? 0.5 : 0.75)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                    .accessibilityLabel(state.leadAccessibilityText)
                if showsTiming {
                    Spacer(minLength: 0)
                    Text(state.timing ?? state.title)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            if showsFreshness, let freshness = state.freshness {
                Text(freshness)
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lead: Text {
        competitionLeadText(
            userPoints: state.userPoints,
            opponentPoints: state.opponentPoints,
            opponentDisplayName: state.opponentName
        )
    }
}

struct MatchActivityIslandBottom: View {
    let state: MatchActivityAttributes.ContentState

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        MatchActivityBottomRows(state: state, showsFreshness: dynamicTypeSize <= .large)
    }
}

struct MatchActivityCompactScore: View {
    let side: MatchActivitySide
    let attributes: MatchActivityAttributes
    let state: MatchActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 3) {
            if side == .you { face; score } else { score; face }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(side.accessibilityLabel(state))
    }

    private var face: some View { side.face(state, attributes, size: 18) }

    private var score: some View {
        let text = competitionPointsText(side.points(state))
        return Text(text)
            .font(.score(size: text.count > 5 ? 14 : 17))
            .foregroundStyle(side.color)
            .lineLimit(1)
            .fixedSize()
            .scoreRoll(side.points(state), id: attributes.matchID)
    }
}

struct MatchActivityMinimalLead: View {
    let attributes: MatchActivityAttributes
    let state: MatchActivityAttributes.ContentState

    var body: some View {
        let margin = competitionDisplayedMargin(
            userPoints: state.userPoints, opponentPoints: state.opponentPoints
        )
        Text(competitionSignedMarginText(
            userPoints: state.userPoints, opponentPoints: state.opponentPoints
        ))
        .font(.score(.headline))
        .foregroundStyle(margin > 0 ? Theme.youFill : margin < 0 ? Theme.ink : Theme.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .scoreRoll(margin, id: attributes.matchID)
        .accessibilityLabel(competitionLeadSentence(
            userPoints: state.userPoints,
            opponentPoints: state.opponentPoints,
            opponentDisplayName: state.opponentName
        ))
    }
}

struct MatchActivitySmallView: View {
    let attributes: MatchActivityAttributes
    let state: MatchActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.title)
                .themeLabel()
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .bottom, spacing: 8) {
                MatchActivityScoreColumn(side: .you, attributes: attributes, state: state, size: 28)
                MatchActivityScoreColumn(side: .them, attributes: attributes, state: state, size: 28)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

let matchActivityIslandScoreSize: CGFloat = 29

struct MatchActivityIslandHeader: View {
    let attributes: MatchActivityAttributes
    let state: MatchActivityAttributes.ContentState

    @Environment(\.locale) private var locale

    var body: some View {
        let title = Text(state.title)
            .foregroundStyle(Theme.ink)
        let countdown = Text("\(Text(attributes.endsAt, style: .relative)) left")
        let shownCountdown = countdown.font(.footnote).foregroundStyle(Theme.secondary)
        Group {
            if state.phase == .live {
                Text("\(title)  \(shownCountdown)")
            } else {
                title
            }
        }
        .font(.themeLabel)
        .multilineTextAlignment(.center)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityLabel(state.phase == .live ? Text("\(state.title), \(countdown)") : Text(state.title))
    }
}

extension View {
    func matchActivityIsland() -> some View {
        environment(\.colorScheme, .dark)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
