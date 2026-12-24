import CompetitionCore
import SwiftUI

struct GroupMatchVersusContent: Equatable {
    struct Person: Equatable, Identifiable {
        let id: UUID
        let name: String
        let profileID: UUID?
        let isYou: Bool
        let isBot: Bool
    }

    let id: CompetitionID
    let title: String
    let panels: [[Person]]
    let footer: String

    var announcement: String {
        let teams = panels.map { $0.map(\.name).formatted(.list(type: .and)) }
        let lineup = panels.count == 2 && panels[0].count == 2
            ? teams.joined(separator: " versus ")
            : teams.formatted(.list(type: .and))
        return "\(title). \(lineup). \(footer)"
    }
}

func groupMatchVersusIntroContent(
    _ match: GroupMatchPresentation,
    source: CompetitionPublicationSource,
    locale: Locale = .current,
    isReplay: Bool = false
) -> GroupMatchVersusContent? {
    guard source == .remoteParticipants else { return nil }
    let dayLine: String
    switch match.lifecycle {
    case .scheduled:
        guard let first = match.schedule?.startDay else { return nil }
        dayLine = "Day 1 is \(weekdayName(first, locale: locale))"
    case .active(dayOrdinal: 1):
        dayLine = "Day 1 starts now"
    case .active, .endsToday, .tallying:
        guard isReplay else { return nil }
        dayLine = competitionStatusText(
            match.lifecycle, schedule: match.schedule, opponentDisplayName: "", style: .card, locale: locale
        ).title
    default:
        return nil
    }
    func person(_ seat: GroupMatchSeat) -> GroupMatchVersusContent.Person {
        let isYou = seat.id == match.viewerSeatID
        return .init(id: seat.id, name: isYou ? "You" : seat.name, profileID: seat.profileID, isYou: isYou, isBot: seat.isBot)
    }
    let panels: [[GroupMatchVersusContent.Person]] = match.format == .doubles
        ? ([match.viewer.team] + Set(match.seats.map(\.team)).subtracting([match.viewer.team]).sorted { ($0 ?? 0) < ($1 ?? 0) })
            .compactMap { $0 }
            .map { match.members(of: .team($0)).map(person) }
        : match.members(of: match.viewerSubject).map { [person($0)] }
            + match.seats.filter { $0.id != match.viewerSeatID }.sorted { $0.number < $1.number }.map { [person($0)] }
    return GroupMatchVersusContent(id: match.id, title: match.format.title, panels: panels, footer: "\(dayLine). \(match.format.rule)")
}

struct GroupMatchReplayIntroAction: Equatable {
    let id: UUID
    private let perform: () -> Void

    init(id: UUID, perform: @escaping () -> Void) {
        self.id = id
        self.perform = perform
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }

    func callAsFunction() {
        perform()
    }
}

extension EnvironmentValues {
    @Entry var groupMatchReplayIntro: GroupMatchReplayIntroAction?
}
