import CompetitionCore
import SwiftUI

enum GroupMatchHomeCards {
    static func shown(_ matches: [GroupMatchPresentation], now: Date) -> [GroupMatchPresentation] {
        func rank(_ match: GroupMatchPresentation) -> Int? {
            switch match.lifecycle {
            case .pending: match.viewer.invite == .invited ? 0 : 1
            case .active, .endsToday, .tallying: match.hasLeft(match.viewer) ? nil : 2
            case .scheduled: 3
            case let .completed(_, _, completedAt):
                now < (match.schedule.flatMap {
                    competitionResultLeavesHome(schedule: $0, completedAt: completedAt)?.at
                } ?? .distantFuture) ? 4 : nil
            case .declined, .expired, .cancelled:
                competitionIsRetainedOnDashboard(match.lifecycle, now: now) ? 5 : nil
            case .archived: nil
            }
        }
        return matches.enumerated()
            .compactMap { index, match in rank(match).map { ($0, index, match) } }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            .map(\.2)
    }

    static func stages(_ shown: [GroupMatchPresentation], hasLiveDuel: Bool) -> [GroupMatchPresentation] {
        let live = shown.filter(\.isLiveCard)
        guard live.isEmpty, !hasLiveDuel else { return live }
        return shown.first { if case .scheduled = $0.lifecycle { true } else { false } }.map { [$0] } ?? []
    }
}

enum GroupMatchHomeSection {
    case needsYou, live, upNext, results
}

extension GroupMatchPresentation {
    var isLiveCard: Bool { homeSection == .live }

    var homeSection: GroupMatchHomeSection {
        switch lifecycle {
        case .pending: viewer.invite == .invited ? .needsYou : .upNext
        case .active, .endsToday, .tallying: .live
        case .scheduled, .declined, .expired, .cancelled: .upNext
        case .completed, .archived: .results
        }
    }

    var isClosedBeforeStart: Bool {
        switch lifecycle {
        case .declined, .expired, .cancelled: true
        default: false
        }
    }

    var homeIdentifier: String {
        "competition.sharing.\(competitionSharingState(lifecycle)).\(id.rawValue.uuidString.lowercased())"
    }
}

struct GroupMatchHomeCard: View {
    let match: GroupMatchPresentation
    var isRow = false

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if isRow {
                row
            } else if match.isLiveCard {
                GroupMatchStage(match: match, isOnHome: true)
                    .competitionZoomSource(match.id)
            } else {
                GroupMatchLineupStage(match: match, title: match.format.title, detail: trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var row: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            GroupMatchFaces(match: match, seats: faces)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.joiningLastWords)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                DotText(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if isInvite {
                CompactButtonFace { Text("Review") }
                    .fixedSize()
            } else if match.isClosedBeforeStart {
                Color.clear.frame(width: 16, height: 1)
            } else {
                DisclosureChevron()
            }
        }
        .padding(.horizontal, Theme.cardInset)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var title: String {
        if case .scheduled = match.lifecycle { return names(others) }
        return (finalLine ?? headline).trimmingCharacters(in: ["."])
    }

    private var others: [GroupMatchSeat] {
        match.seats.filter { $0.id != match.viewerSeatID }
    }

    private var faces: [GroupMatchSeat] {
        let waiting = others.filter { $0.invite == .invited }
        let some: [GroupMatchSeat] = switch match.lifecycle {
        case .pending: isInvite ? match.seats.filter { $0.number == 1 } : waiting
        case .declined: match.closedBeforeStartSeats.filter { $0.id != match.viewerSeatID }
        case .expired: waiting
        case .completed, .archived:
            match.standingRows.filter { $0.place == 1 }.flatMap { match.members(of: $0.subject) }
        default: []
        }
        return some.isEmpty ? others : some
    }

    private var isInvite: Bool {
        if case .pending = match.lifecycle { return match.viewer.invite == .invited }
        return false
    }

    private var stateWord: String {
        switch match.lifecycle {
        case .pending: match.viewer.invite == .invited ? "Invite" : "Waiting"
        case .declined, .expired, .cancelled: "Didn’t start"
        case .scheduled: "Scheduled"
        case .active, .endsToday, .tallying: "Live"
        case .completed, .archived: "Final"
        }
    }

    private var subtitle: String {
        [match.format.title, isInvite ? nil : trailing].compactMap { $0 }.joined(separator: " · ")
    }

    private var trailing: String? {
        let status = competitionStatusText(
            match.lifecycle, schedule: match.schedule, opponentDisplayName: "", style: .card,
            locale: locale, timeZone: timeZone
        )
        switch match.lifecycle {
        case .active, .endsToday, .tallying: return status.title
        case .scheduled, .completed, .archived: return status.timing
        case let .pending(_, createdAt, expiresAt?):
            return "Expires \(competitionMomentText(expiresAt, now: createdAt, locale: locale, timeZone: timeZone))"
        case .pending, .declined, .expired, .cancelled: return nil
        }
    }

    private func names(_ seats: [GroupMatchSeat]) -> String {
        seats.map(\.name).formatted(.list(type: .and))
    }

    private var headline: String {
        let others = match.seats.filter { $0.id != match.viewerSeatID && !$0.isBot }
        switch match.lifecycle {
        case .pending:
            if match.viewer.invite == .invited, let host = match.seats.first(where: { $0.number == 1 }) {
                return "\(host.name) challenged you."
            }
            let waiting = others.filter { $0.invite == .invited }
            return waiting.isEmpty ? "Everyone’s in." : "Waiting for \(names(waiting))."
        case .declined:
            let withdrew = match.closedBeforeStartSeats.filter { $0.invite == .withdrew }
            if !withdrew.isEmpty { return "\(names(withdrew)) withdrew." }
            let declined = match.closedBeforeStartSeats.filter { $0.id != match.viewerSeatID }
            return declined.isEmpty ? "Someone didn’t accept." : "\(names(declined)) didn’t accept."
        case .expired:
            let waiting = others.filter { $0.invite == .invited }
            return waiting.isEmpty ? "The invite expired." : "\(names(waiting)) didn’t answer in time."
        case .cancelled:
            return "Cancelled before it started."
        case .scheduled:
            return "With \(names(match.seats.filter { $0.id != match.viewerSeatID }))."
        default:
            return "Everyone’s in."
        }
    }

    private var finalLine: String? {
        guard match.frozenStandings != nil,
              let place = match.standingRows.first(where: { $0.subject == match.viewerSubject })?.place
        else { return nil }
        let tied = match.standingRows.filter { $0.place == place }.count > 1
        if match.format == .doubles {
            return tied ? "Tied." : place == 1 ? "Your team won." : "Your team lost."
        }
        let placeText = GroupMatchPresentation.placeText(place)
        return tied ? "You tied for \(placeText)." : "You finished \(placeText)."
    }

    private var accessibilityText: String {
        var parts = ["\(match.format.title), \(stateWord)"]
        if let trailing { parts.append(trailing) }
        if competitionShouldShowScores(match.lifecycle) {
            if let line = finalLine ?? match.leadText { parts.append(line) }
            parts += match.standingRows.map { row in
                let points = competitionPointsAccessibilityText(Double(row.centipoints) / 100, locale: locale)
                return match.format == .doubles
                    ? "\(match.name(of: row.subject)), \(points)"
                    : "\(GroupMatchPresentation.placeText(row.place)), \(match.name(of: row.subject)), \(points)"
            }
        } else {
            parts.append(headline)
        }
        return parts.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }.joined(separator: ". ") + "."
    }
}

struct GroupMatchFaces: View {
    let match: GroupMatchPresentation
    let seats: [GroupMatchSeat]
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            switch seats.count {
            case 0: EmptyView()
            case 1: face(seats[0], size)
            case 2:
                PicturePair(size: size, isBot: seats[0].isBot) { face(seats[0], $0) } back: { face(seats[1], $0) }
            default:
                VStack(spacing: size * 0.04) {
                    HStack(spacing: size * 0.04) {
                        ForEach(seats.prefix(seats.count - 2)) { face($0, size * 0.48) }
                    }
                    HStack(spacing: size * 0.04) {
                        ForEach(seats.suffix(2)) { face($0, size * 0.48) }
                    }
                }
            }
        }
        .compositingGroup()
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func face(_ seat: GroupMatchSeat, _ size: CGFloat) -> some View {
        PersonAvatar(
            name: seat.name, photo: seat.profileID, size: size,
            isYou: seat.id == match.viewerSeatID, isBot: seat.isBot
        )
    }
}
