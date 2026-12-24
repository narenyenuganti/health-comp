import CompetitionCore
import ComposableArchitecture
import SwiftUI

struct GroupMatchPlayer: Hashable, Sendable {
    let profileID: UUID
    let name: String

    static func candidates(
        friends: [FriendPerson], matches: [LocalCompetitionPresentation], blocked: [AuthenticatedProfile]
    ) -> [Self] {
        var seen = Set(blocked.map(\.id))
        let played = matches.compactMap { match -> Self? in
            guard let id = RemoteCompetitionOpponentIdentity.profileID(match.opponentIdentity) else { return nil }
            if match.opponentDisplayName == competitionFormerCompetitorName {
                seen.insert(id)
                return nil
            }
            if case .pending(.incoming, _, _) = match.lifecycle { return nil }
            return Self(profileID: id, name: match.opponentDisplayName)
        }
        return (friends.map { Self(profileID: $0.id, name: $0.displayName) } + played).filter {
            $0.name != competitionFormerCompetitorName && seen.insert($0.profileID).inserted
        }
    }
}

struct GroupMatchLineup: Equatable {
    enum Entry: Hashable {
        case person(GroupMatchPlayer)
        case linked(CompetitionChallengeLinkCode, name: String)
        case bot(BotMode)

        var name: String {
            switch self {
            case let .person(player): player.name
            case let .linked(_, name): name
            case let .bot(mode): mode.name
            }
        }

        var isPerson: Bool {
            if case .bot = self { false } else { true }
        }
    }

    private(set) var format: GroupMatchFormat
    private(set) var seats: [Entry?]
    var metrics: CompetitionMetrics

    init(format: GroupMatchFormat, entries: [Entry] = [], metrics: CompetitionMetrics = .threeRings) {
        self.format = format
        self.metrics = metrics.isEmpty ? .threeRings : metrics
        seats = []
        place(entries)
    }

    init(match: GroupMatchPresentation) {
        let others = match.seats
            .filter { $0.id != match.viewerSeatID }
            .sorted { ($0.team == match.viewer.team ? 0 : 1, $0.number) < ($1.team == match.viewer.team ? 0 : 1, $1.number) }
        self.init(
            format: match.format,
            entries: others.map { seat in
                switch seat.occupant {
                case let .person(profileID, _): .person(GroupMatchPlayer(profileID: profileID, name: seat.name))
                case let .bot(mode): .bot(mode)
                }
            },
            metrics: match.metrics
        )
    }

    func team(ofSeat index: Int) -> Int? {
        format == .doubles ? (index == 0 ? 1 : 2) : nil
    }

    var openTeams: [Int?] {
        var teams: [Int?] = []
        for index in seats.indices where seats[index] == nil && !teams.contains(team(ofSeat: index)) {
            teams.append(team(ofSeat: index))
        }
        return teams
    }

    func canRemoveSeat(_ index: Int) -> Bool {
        seats[index] == nil && format == .fourWay
    }

    var filledCount: Int { seats.compactMap { $0 }.count }

    var canCreate: Bool {
        !seats.contains(nil) && seats.contains { $0?.isPerson == true }
    }

    var draft: GroupMatchDraft {
        GroupMatchDraft(format: format, seats: seats.indices.compactMap { index in
            switch seats[index] {
            case let .person(player)?: .person(profileID: player.profileID, team: team(ofSeat: index))
            case let .linked(code, _)?: .challengeLink(code, team: team(ofSeat: index))
            case let .bot(mode)?: .bot(mode, team: team(ofSeat: index))
            case nil: nil
            }
        }, metrics: metrics)
    }

    mutating func add(_ entry: Entry, team: Int?) {
        guard let index = seats.indices.first(where: { seats[$0] == nil && self.team(ofSeat: $0) == team })
        else { return }
        seats[index] = entry
    }

    mutating func remove(seat index: Int) {
        if seats[index] == nil {
            guard canRemoveSeat(index) else { return }
            seats.remove(at: index)
            format = .threeWay
        } else {
            seats[index] = nil
        }
    }

    mutating func reshape(to format: GroupMatchFormat) {
        guard format != self.format else { return }
        let entries = seats.compactMap { $0 }
        self.format = format
        seats = []
        place(entries)
    }

    private mutating func place(_ entries: [Entry]) {
        seats = Array(entries.prefix(format.seatCount - 1))
        seats += Array(repeating: nil, count: format.seatCount - 1 - seats.count)
    }
}

enum GroupMatchLinkLookup: Equatable, Sendable {
    case idle, resolving, invalid, notFound, unavailable, failed
    case found(name: String)

    static func resolve(_ code: CompetitionChallengeLinkCode) async -> Self {
        @Dependency(\.competitionClient) var competitionClient
        do {
            return .found(name: try await competitionClient.resolveChallengeLink(code))
        } catch CompetitionRemoteFailure.ownChallengeLink {
            return .unavailable
        } catch CompetitionRemoteFailure.recipientUnavailable, CompetitionRemoteFailure.notFound {
            return .notFound
        } catch {
            return .failed
        }
    }
}

struct GroupMatchCreateView: View {
    enum Step: Hashable {
        case lineup, bots, link
    }

    let store: StoreOf<GroupMatchFeature>
    let people: [GroupMatchPlayer]
    let requestSleepAccess: (() -> Void)?
    let onDuel: () -> Void
    let lookUpLink: @Sendable (CompetitionChallengeLinkCode) async -> GroupMatchLinkLookup
    private let prefilled: [GroupMatchPlayer]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var path: [Step]
    @State private var selection: GroupMatchFormat?
    @State private var lineup: GroupMatchLineup
    @State private var bot: BotMode = .pacer
    @State private var pendingEntry: GroupMatchLineup.Entry?
    @State private var asksTeam = false
    @State private var sent: GroupMatchCommand?
    @State private var linkText = ""
    @State private var linkCode: CompetitionChallengeLinkCode?
    @State private var link: GroupMatchLinkLookup = .idle

    init(
        store: StoreOf<GroupMatchFeature>,
        people: [GroupMatchPlayer] = [],
        lineup: GroupMatchLineup? = nil,
        opensAt path: [Step] = [],
        requestSleepAccess: (() -> Void)? = nil,
        onDuel: @escaping () -> Void = {},
        lookUpLink: @escaping @Sendable (CompetitionChallengeLinkCode) async -> GroupMatchLinkLookup = GroupMatchLinkLookup.resolve
    ) {
        self.store = store
        self.people = people
        self.requestSleepAccess = requestSleepAccess
        self.onDuel = onDuel
        self.lookUpLink = lookUpLink
        var prefilled: [GroupMatchPlayer] = []
        for case let .person(player)? in lineup?.seats ?? [] { prefilled.append(player) }
        self.prefilled = prefilled
        _path = State(initialValue: path)
        _selection = State(initialValue: lineup?.format)
        _lineup = State(initialValue: lineup ?? GroupMatchLineup(format: .fourWay))
    }

    var body: some View {
        NavigationStack(path: $path) {
            formatScreen
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .lineup: lineupScreen
                    case .bots: botScreen
                    case .link: linkScreen
                    }
                }
        }
        .tint(Theme.ink)
        .confirmationDialog(
            "Add \(pendingEntry?.name ?? "")",
            isPresented: $asksTeam,
            titleVisibility: .visible,
            presenting: pendingEntry
        ) { entry in
            Button("Your Team") { place(entry, team: 1) }
            Button("Their Team") { place(entry, team: 2) }
        }
        .onChange(of: sent.map { store.inFlight.contains($0) }) { _, isSending in
            if isSending == false, let sent, !store.failed.contains(sent) { dismiss() }
        }
    }

    private static let formats: [(format: GroupMatchFormat?, title: String, detail: String, teams: [Int])] = [
        (nil, "Duel", "One on one", [1, 1]),
        (.threeWay, "Three-Way", "Three players, solo", [3]),
        (.fourWay, "Four-Way", "Four players, solo", [4]),
        (.doubles, "Doubles", "Two teams of two", [2, 2]),
    ]

    private var formatScreen: some View {
        GroupMatchPage {
            GroupMatchHeading("Pick a format", detail: "Seven days. \(selection?.rule ?? "Most points wins.")")
            ForEach(Self.formats.filter { $0.format == nil || GroupMatchRollout.showsFormatPicker }, id: \.title) { option in
                GroupMatchOptionCard(
                    title: option.title,
                    detail: option.detail,
                    isSelected: selection == option.format,
                    identifier: "competition.group.format.\(option.format?.rawValue ?? "duel")"
                ) {
                    GroupMatchSampleLineup(teams: option.teams, people: people)
                } action: {
                    selection = option.format
                }
            }
            .sensoryFeedback(.selection, trigger: selection)
        } actions: {
            Button("Choose Players") {
                guard let selection else { return onDuel() }
                lineup.reshape(to: selection)
                path.append(.lineup)
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("competition.group.choose-players")
        }
        .navigationTitle("New match")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
    }

    private var lineupScreen: some View {
        GroupMatchPage {
            seatStage
            if let hint {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
            }
            if !candidates.isEmpty {
                SectionLabel("People you’ve played")
                    .padding(.horizontal, 4)
                    .padding(.top, 16)
                GroupMatchPanel {
                    ForEach(candidates, id: \.self) { player in
                        if player != candidates.first { GroupMatchPanelDivider() }
                        GroupMatchSeatRow(name: player.name, photo: player.profileID) {
                            Button("Add") { add(.person(player)) }
                                .buttonStyle(CompactButtonStyle(isProminent: false))
                                .disabled(lineup.openTeams.isEmpty)
                                .accessibilityLabel("Add \(player.name)")
                                .accessibilityIdentifier(
                                    "competition.group.person.\(player.profileID.uuidString.lowercased()).add"
                                )
                        }
                    }
                }
            }
            GroupMatchPanel {
                stepLink("Add a bot", symbol: "cpu.fill", step: .bots)
                    .accessibilityIdentifier("competition.group.add-bot")
                GroupMatchPanelDivider()
                stepLink("Paste a challenge link", symbol: "link", step: .link)
                    .accessibilityIdentifier("competition.group.paste-link")
            }
            CompetitionMetricPicker(
                selection: $lineup.metrics,
                requestSleepAccess: requestSleepAccess
            )
            .padding(.top, 16)
        } actions: {
            if let sent, let line = store.state.failureLine(
                [sent],
                otherwise: "Couldn’t create the match. Check your connection and try again.",
                name: { id in (people + prefilled).first { $0.profileID == id }?.name }
            ) {
                GroupMatchErrorLine(line)
            }
            Button {
                let command = GroupMatchCommand.create(lineup.draft)
                sent = command
                store.send(.commandTapped(command))
            } label: {
                BusyLabel("Create Match", isBusy: isCreating)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!lineup.canCreate || isCreating)
            .accessibilityIdentifier("competition.group.create")
        }
        .moving(Motion.settle, value: lineup)
        .navigationTitle(lineup.format.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stepLink(_ title: String, symbol: String, step: Step) -> some View {
        NavigationLink(value: step) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 46, height: 46)
                    .background(Theme.control, in: Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DisclosureChevron()
            }
            .frame(minHeight: 66)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .disabled(lineup.openTeams.isEmpty)
        .opacity(lineup.openTeams.isEmpty ? 0.45 : 1)
    }

    private var seatStage: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        return VStack(spacing: 18) {
            layout {
                if lineup.format == .doubles, isStacked { GroupMatchTeamLabel(isYours: true) }
                hostSeat
                ForEach(Array(lineup.seats.enumerated()), id: \.offset) { index, _ in
                    if lineup.format == .doubles, index == 1, isStacked { GroupMatchTeamLabel(isYours: false) }
                    if lineup.format == .doubles, index == 1, !isStacked {
                        SlantedBar()
                            .fill(Theme.ink.opacity(0.22))
                            .frame(width: 2.5, height: 64)
                            .padding(.horizontal, 2)
                            .accessibilityHidden(true)
                    }
                    seat(index)
                }
            }
            Text("\(lineup.filledCount + 1) of \(lineup.format.seatCount) players")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .stage(light: UnitPoint(x: 0.5, y: 0.3))
    }

    private var hostSeat: some View {
        seatFace(name: "You", note: nil) {
            PersonAvatar(name: "You", size: PersonAvatar.size(aroundPicture: 60), isYou: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("competition.group.seat.1")
    }

    @ViewBuilder
    private func seat(_ index: Int) -> some View {
        let number = index + 2
        let entry = lineup.seats[index]
        ZStack(alignment: .top) {
            Group {
                switch entry {
                case let .person(player)?:
                    seatFace(name: player.name, note: nil) {
                        PersonAvatar(name: player.name, photo: player.profileID, size: 60)
                    }
                case let .linked(_, name)?:
                    seatFace(name: name, note: nil) { PersonAvatar(name: name, size: 60) }
                case let .bot(mode)?:
                    seatFace(name: mode.name, note: "Bot") {
                        PersonAvatar(name: mode.name, size: 60, isBot: true)
                    }
                case nil:
                    seatFace(name: "Empty seat", note: nil) {
                        Circle()
                            .strokeBorder(
                                Theme.ink.opacity(0.36), style: StrokeStyle(lineWidth: 2, dash: [5, 5])
                            )
                            .frame(width: 60, height: 60)
                    }
                }
            }
            .id(entry)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityValue(
                lineup.format == .doubles ? (lineup.team(ofSeat: index) == 1 ? "Your team" : "Their team") : ""
            )
            .accessibilityIdentifier("competition.group.seat.\(number)")
            if entry != nil || lineup.canRemoveSeat(index) {
                Circle()
                    .frame(width: 29, height: 29)
                    .frame(width: 44, height: 44)
                    .offset(x: 25, y: -12)
                    .blendMode(.destinationOut)
                Button {
                    lineup.remove(seat: index)
                    selection = lineup.format
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Theme.onInk)
                        .frame(width: 24, height: 24)
                        .background(Theme.ink, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: 25, y: -12)
                .accessibilityLabel(entry.map { "Remove \($0.name)" } ?? "Remove this seat")
                .accessibilityIdentifier("competition.group.seat.\(number).remove")
            }
        }
        .compositingGroup()
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? nil : .infinity)
    }

    private func seatFace<Face: View>(
        name: String, note: String?, @ViewBuilder face: () -> Face
    ) -> some View {
        VStack(spacing: 8) {
            face()
                .frame(height: PersonAvatar.size(aroundPicture: 60))
            Text(name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(name == "Empty seat" ? Theme.secondary : Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .padding(.top, -6)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var candidates: [GroupMatchPlayer] {
        var players = people
        for player in prefilled where !players.contains(player) { players.append(player) }
        return players.filter { !lineup.seats.contains(.person($0)) }
    }

    private var hint: String? {
        if lineup.seats.contains(nil) { return "Fill every seat with a person or a bot." }
        if !lineup.canCreate { return "Add at least one other person. Against bots alone, start a practice match." }
        return nil
    }

    private var isCreating: Bool {
        sent.map { store.inFlight.contains($0) } ?? false
    }

    private func add(_ entry: GroupMatchLineup.Entry) {
        let teams = lineup.openTeams
        if teams.count > 1 {
            pendingEntry = entry
            asksTeam = true
        } else if let team = teams.first {
            place(entry, team: team)
        }
    }

    private func place(_ entry: GroupMatchLineup.Entry, team: Int?) {
        lineup.add(entry, team: team)
        if path.last == .bots || path.last == .link { path.removeLast() }
    }

    private var linkScreen: some View {
        GroupMatchPage {
            GroupMatchHeading("Their challenge link", detail: "Paste the link they shared. It adds them, and only them.")
            TextField("Challenge link", text: $linkText, axis: .vertical)
                .onChange(of: linkText) { _, newValue in
                    let clean = newValue.filter { !$0.isNewline }
                    if clean != newValue {
                        linkText = clean
                        findLink()
                        return
                    }
                    link = .idle
                    linkCode = nil
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
                .lineLimit(3, reservesSpace: true)
                .submitLabel(.search)
                .padding(Theme.cardInset)
                .themePanel()
                .accessibilityIdentifier("competition.group.link.field")
            if case let .found(name) = link {
                GroupMatchPanel {
                    GroupMatchSeatRow(name: name) {
                        Text("Found").font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("competition.group.link.found")
                }
            } else if let message = linkMessage {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("competition.group.link.message")
            }
        } actions: {
            if case let .found(name) = link, let linkCode {
                Button("Add \(name)") { add(.linked(linkCode, name: name)) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(lineup.openTeams.isEmpty || lineup.seats.contains { if case .linked(linkCode, _)? = $0 { true } else { false } })
                    .accessibilityIdentifier("competition.group.link.add")
            } else {
                Button(action: findLink) {
                    BusyLabel("Find", isBusy: link == .resolving)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(link == .resolving || linkText.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("competition.group.link.find")
            }
        }
        .onAppear { linkText = ""; link = .idle; linkCode = nil }
        .navigationTitle("Challenge link")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var linkMessage: String? {
        switch link {
        case .invalid: "That isn’t a full challenge link. Ask them to share it again."
        case .notFound: "No account has this link. Check it and try again."
        case .unavailable: "You can’t add this person to a match."
        case .failed: "Couldn’t check that link. Check your connection and try again."
        case .idle, .resolving, .found: nil
        }
    }

    private func findLink() {
        guard link != .resolving else { return }
        guard let code = CompetitionFeature.challengeLinkCode(in: linkText.trimmingCharacters(in: .whitespaces)) else {
            link = .invalid
            return
        }
        linkCode = code
        link = .resolving
        Task {
            let result = await lookUpLink(code)
            if linkCode == code, link == .resolving { link = result }
        }
    }

    private static let bots: [(BotMode, String, [CGFloat])] = [
        (.chill, "A little under the usual. Starts slow.", [8, 9, 10, 11, 12, 13, 14]),
        (.pacer, "The usual week, steady every day.", [18, 19, 18, 19, 18, 19, 18]),
        (.erratic, "Huge days and off days. Hard to read.", [26, 6, 24, 10, 28, 5, 20]),
        (.beast, "Well above the usual, every day.", [24, 25, 26, 26, 27, 28, 28]),
    ]

    private var botScreen: some View {
        GroupMatchPage {
            GroupMatchHeading("Pick a bot", detail: "Each one is scaled to the group’s usual week.")
            VStack(spacing: 12) {
                ForEach(Self.bots, id: \.0) { mode in
                    GroupMatchOptionCard(
                        title: mode.0.name,
                        detail: mode.1,
                        isSelected: bot == mode.0,
                        identifier: "competition.group.bot.\(mode.0.rawValue)"
                    ) {
                        PracticePaceBars(heights: mode.2)
                    } leading: {
                        PersonAvatar(name: mode.0.name, size: 46, isBot: true)
                    } action: {
                        bot = mode.0
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: bot)
            Text("A bot’s week is fixed before Day 1. It never reacts to the scores.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        } actions: {
            Button("Add \(bot.name)") { add(.bot(bot)) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(lineup.openTeams.isEmpty)
                .accessibilityIdentifier("competition.group.bot.add")
        }
        .navigationTitle("Add a bot")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GroupMatchOptionCard<Glyph: View, Leading: View>: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let identifier: String
    @ViewBuilder let glyph: Glyph
    @ViewBuilder var leading: Leading
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 14))
        Button(action: action) {
            layout {
                leading.accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(detail).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                glyph.accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
            .environment(\.colorScheme, isSelected ? .dark : colorScheme)
            .background {
                ZStack {
                    Theme.panel
                    StageBackground(light: UnitPoint(x: 0.78, y: 0.4), strength: 0.24, radius: 180)
                        .opacity(isSelected ? 1 : 0)
                }
            }
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(Theme.ink, lineWidth: 2)
                    .opacity(isSelected && colorScheme == .dark ? 1 : 0)
            }
            .contentShape(shape)
            .animation(Motion.fade, value: isSelected)
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }
}

extension GroupMatchOptionCard where Leading == EmptyView {
    init(
        title: String,
        detail: String,
        isSelected: Bool,
        identifier: String,
        @ViewBuilder glyph: () -> Glyph,
        action: @escaping () -> Void
    ) {
        self.init(
            title: title, detail: detail, isSelected: isSelected, identifier: identifier,
            glyph: glyph, leading: { EmptyView() }, action: action
        )
    }
}

private struct GroupMatchSampleLineup: View {
    let teams: [Int]
    let people: [GroupMatchPlayer]

    var body: some View {
        HStack(spacing: 9) {
            ForEach(teams.indices, id: \.self) { team in
                if team > 0 {
                    SlantedBar()
                        .fill(Theme.ink.opacity(0.26))
                        .frame(width: 2.5, height: 34)
                }
                HStack(spacing: -14) {
                    ForEach(0..<teams[team], id: \.self) { seat in
                        face(teams[..<team].reduce(0, +) + seat).cutsOut()
                    }
                }
                .compositingGroup()
            }
        }
    }

    @ViewBuilder
    private func face(_ index: Int) -> some View {
        if index == 0 {
            PersonAvatar(name: "You", size: 46, isYou: true)
        } else {
            let person = people.indices.contains(index - 1) ? people[index - 1] : nil
            PersonAvatar(name: person?.name ?? "", photo: person?.profileID, size: 42)
        }
    }
}
