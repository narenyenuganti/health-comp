import CompetitionCore
import SwiftUI

enum FriendsSortOrder: String, CaseIterable, Identifiable, Sendable {
    case name
    case todayPoints
    case margin
    case wins

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: "Name"
        case .todayPoints: "Today’s Points"
        case .margin: "Closest Match"
        case .wins: "Head-to-Head"
        }
    }
}

struct RingsideHighlight: Equatable, Identifiable, Sendable {
    let id: String
    let competitionID: CompetitionID
    let dayOrdinal: Int
    let opponentName: String
    let headline: String
    let detail: String
    var opponentPhoto: UUID? = nil
}

func ringsideHighlights(
    _ competitions: [LocalCompetitionPresentation],
    locale: Locale = .current
) -> [RingsideHighlight] {
    var items: [RingsideHighlight] = []
    for competition in competitions where !competition.isPractice {
        switch competition.lifecycle {
        case .active, .endsToday:
            guard let ordinal = competition.currentDayOrdinal,
                  let today = competition.days.first(where: { $0.ordinal == ordinal })
            else { continue }
            let themToday = today.opponentRevealedPoints ?? 0
            let margin = competitionDisplayedMargin(
                userPoints: competition.userPoints,
                opponentPoints: competition.opponentPoints
            )
            if themToday >= 350 {
                let pts = competitionPointsText(themToday, locale: locale)
                items.append(.init(
                    id: "\(competition.id.rawValue.uuidString):high:\(ordinal)",
                    competitionID: competition.id,
                    dayOrdinal: ordinal,
                    opponentName: competition.opponentDisplayName,
                    headline: "\(pts) points on Day \(ordinal)",
                    detail: competitionLeadLineText(competition, locale: locale),
                    opponentPhoto: competition.opponentProfileID
                ))
            } else if abs(margin) <= 40, competition.userPoints + competition.opponentPoints > 0 {
                items.append(.init(
                    id: "\(competition.id.rawValue.uuidString):tight:\(ordinal)",
                    competitionID: competition.id,
                    dayOrdinal: ordinal,
                    opponentName: competition.opponentDisplayName,
                    headline: "Close match on Day \(ordinal)",
                    detail: competitionLeadLineText(competition, locale: locale),
                    opponentPhoto: competition.opponentProfileID
                ))
            }
        default:
            continue
        }
    }
    return Array(items.prefix(5))
}

func friendLiveTodayPoints(
    identity: String,
    competitions: [LocalCompetitionPresentation]
) -> Double? {
    let live = competitions.first { competition in
        guard competition.opponentIdentity == identity, !competition.isPractice else { return false }
        switch competition.lifecycle {
        case .active, .endsToday: return true
        default: return false
        }
    }
    guard let live, let ordinal = live.currentDayOrdinal else { return nil }
    return live.days.first(where: { $0.ordinal == ordinal })?.opponentRevealedPoints
}

func friendLiveMargin(
    identity: String,
    competitions: [LocalCompetitionPresentation]
) -> Double? {
    let live = competitions.first { competition in
        guard competition.opponentIdentity == identity, !competition.isPractice else { return false }
        switch competition.lifecycle {
        case .active, .endsToday, .tallying: return true
        default: return false
        }
    }
    guard let live else { return nil }
    return competitionDisplayedMargin(
        userPoints: live.userPoints,
        opponentPoints: live.opponentPoints
    )
}

func sortedFriends(
    _ friends: [FriendPerson],
    by order: FriendsSortOrder,
    competitions: [LocalCompetitionPresentation]
) -> [FriendPerson] {
    let records = Dictionary(
        uniqueKeysWithValues: competitionOpponentRecords(competitions).map { ($0.opponentIdentity, $0) }
    )
    return friends.sorted { lhs, rhs in
        switch order {
        case .name:
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        case .todayPoints:
            let l = friendLiveTodayPoints(identity: lhs.identity, competitions: competitions) ?? -1
            let r = friendLiveTodayPoints(identity: rhs.identity, competitions: competitions) ?? -1
            if l != r { return l > r }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        case .margin:
            let l = friendLiveMargin(identity: lhs.identity, competitions: competitions).map(abs) ?? .infinity
            let r = friendLiveMargin(identity: rhs.identity, competitions: competitions).map(abs) ?? .infinity
            if l != r { return l < r }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        case .wins:
            let l = records[lhs.identity]?.wins ?? -1
            let r = records[rhs.identity]?.wins ?? -1
            if l != r { return l > r }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }
}

struct RingsideHighlightsStrip: View {
    let highlights: [RingsideHighlight]
    let openMatch: (CompetitionID) -> Void
    let react: (CompetitionID, Int, CompetitionReactionKind) -> Void

    @State private var sent: [String: CompetitionReactionKind] = [:]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !highlights.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Ringside", detail: "\(highlights.count) live")
                    .padding(.horizontal, 4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(highlights) { item in
                            card(item)
                                .containerRelativeFrame(.horizontal) { width, _ in
                                    highlights.count == 1 ? width : width * 0.86
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("friends.highlights")
        }
    }

    private func card(_ item: RingsideHighlight) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))
        return VStack(alignment: .leading, spacing: 16) {
            Button { openMatch(item.competitionID) } label: {
                layout {
                    PersonAvatar(
                        name: item.opponentName, photo: item.opponentPhoto, size: 58
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.opponentName)
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        Text(item.headline)
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                        Text(item.detail)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CompetitionPressButtonStyle())

            HStack(spacing: 0) {
                ForEach(CompetitionReactionKind.allCases, id: \.self) { kind in
                    if kind != .clap { Spacer(minLength: 0) }
                    let isSent = sent[item.id] == kind
                    Button {
                        sent[item.id] = kind
                        react(item.competitionID, item.dayOrdinal, kind)
                    } label: {
                        CompetitionReactionEmoji(kind: kind, size: 24)
                            .frame(width: 50, height: 50)
                            .background(Theme.ink.opacity(0.1), in: Circle())
                            .overlay {
                                Circle()
                                    .strokeBorder(Theme.youFill, lineWidth: 2.5)
                                    .opacity(isSent ? 1 : 0)
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(CompetitionPressButtonStyle())
                    .sensoryFeedback(.selection, trigger: isSent)
                    .accessibilityLabel("Send \(kind.spokenName) to \(item.opponentName)")
                    .accessibilityIdentifier("friends.highlight.react.\(kind.rawValue)")
                }
            }
        }
        .padding(Theme.cardInset)
        .stage(light: UnitPoint(x: 0.16, y: 0.3), strength: 0.26, radius: 150, cornerRadius: Theme.cardRadius)
    }
}
