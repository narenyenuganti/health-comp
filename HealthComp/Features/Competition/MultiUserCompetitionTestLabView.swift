#if DEBUG

import CompetitionCore
import ComposableArchitecture
import Foundation
import SwiftUI
import UserNotifications

enum MultiUserCompetitionTestLabScenario:
    String,
    CaseIterable,
    Equatable,
    Sendable
{
    case sharing
    case sharingCustomScheme = "sharing-custom-scheme"
    case coldClaim = "cold-claim"
    case warmClaim = "warm-claim"
    case signedOutClaim = "signed-out-claim"
    case unavailableClaim = "unavailable-claim"
    case offlineClaim = "offline-claim"
    case challengeLink = "challenge-link"
    case account
    case welcome
    case welcomeChallenge = "welcome-challenge"
    case healthOnboarding = "health-onboarding"
    case healthOnboardingChallenge = "health-onboarding-challenge"
    case healthOnboardingClaim = "health-onboarding-claim"
    case incomingChallenge = "incoming-challenge"
    case block
    case blockedAccount = "blocked-account"
    case blockClaim = "block-claim"
    case friendsAccount = "friends-account"
    case friends
    case friendsEmpty = "friends-empty"
    case friendsNoUsername = "friends-no-username"
    case challengeFriend = "challenge-friend"
    case nudge
    case nudgeSimulated = "nudge-simulated"
    case whatItTakes = "what-it-takes"
    case reactions
    case reactionsSimulated = "reactions-simulated"
    case liveActivity = "live-activity"
    case practice
    case notificationChoices = "notification-choices"
    case belt
    case beltHero = "belt-hero"
    case beltCeremony = "belt-ceremony"
    case featureRound = "feature-round"
    case versus
    case rivalry
    case rivalryFive = "rivalry-5"
    case rivalryYears = "rivalry-years"
    case month
    case groupMatches = "group-matches"
    case sleep
    case transientRefresh = "transient-refresh"
}

struct MultiUserCompetitionTestLabConfiguration: Equatable, Sendable {
    let scenario: MultiUserCompetitionTestLabScenario
}

enum MultiUserCompetitionTestLabLaunchDecision: Equatable, Sendable {
    case disabled
    case configured(MultiUserCompetitionTestLabConfiguration)
    case invalid(String)
}

enum MultiUserCompetitionTestLabLaunchParser {
    static func decision(
        arguments: [String]
    ) -> MultiUserCompetitionTestLabLaunchDecision {
        let flag = "--multi-user-competition-test-lab"
        guard arguments.contains(flag) else { return .disabled }

        let option = "--multi-user-competition-scenario"
        let optionIndexes = arguments.indices.filter {
            arguments[$0] == option
        }
        guard optionIndexes.count == 1,
              let index = optionIndexes.first,
              arguments.indices.contains(index + 1),
              let scenario = MultiUserCompetitionTestLabScenario(
                  rawValue: arguments[index + 1]
              )
        else {
            return .invalid("Choose one valid multi-user Test Lab scenario.")
        }

        let unknown = arguments.filter {
            $0.hasPrefix("--multi-user-competition-")
                && $0 != flag
                && $0 != option
        }
        guard unknown.isEmpty else {
            return .invalid("Unknown multi-user Test Lab option.")
        }
        return .configured(.init(scenario: scenario))
    }
}

struct MultiUserCompetitionTestLabRootView: View {
    let configuration: MultiUserCompetitionTestLabConfiguration
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let resetDismissedChallenges: Void = {
        if !ProcessInfo.processInfo.arguments.contains("--keep-dismissed-challenges") {
            UserDefaults.standard.removeObject(forKey: CompetitionDismissedChallenges.storageKey)
        }
    }()

    init(configuration: MultiUserCompetitionTestLabConfiguration) {
        self.configuration = configuration
        _ = Self.resetDismissedChallenges
    }

    var body: some View {
        VStack(spacing: 0) {
            if configuration.scenario != .versus {
                Text("REMOTE UI TEST LAB")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(.thinMaterial)
                    .accessibilityIdentifier("multiuser.testlab.banner")
                    .accessibilityValue(renderedConfigurationAccessibilityValue)
            }

            scenarioView
        }
        .accessibilityIdentifier("multiuser.testlab.root")
        .environment(SleepSetup.lab)
    }

    private var renderedConfigurationAccessibilityValue: String {
        let appearance = colorScheme == .dark ? "Dark" : "Light"
        let contentSize: String = switch dynamicTypeSize {
        case .xSmall: "xSmall"
        case .small: "small"
        case .medium: "medium"
        case .large: "large"
        case .xLarge: "xLarge"
        case .xxLarge: "xxLarge"
        case .xxxLarge: "xxxLarge"
        case .accessibility1: "accessibility1"
        case .accessibility2: "accessibility2"
        case .accessibility3: "accessibility3"
        case .accessibility4: "accessibility4"
        case .accessibility5: "accessibility5"
        @unknown default: "unknown"
        }
        return "Appearance: \(appearance); Dynamic Type: \(contentSize)"
    }

    @ViewBuilder
    private var scenarioView: some View {
        switch configuration.scenario {
        case .sharing, .sharingCustomScheme, .whatItTakes, .belt, .beltHero, .beltCeremony,
             .rivalry, .rivalryFive, .rivalryYears, .month:
            MultiUserCompetitionSharingTestLabView(scenario: configuration.scenario)
        case .coldClaim, .warmClaim, .signedOutClaim,
             .unavailableClaim, .offlineClaim:
            MultiUserCompetitionClaimTestLabView(
                scenario: configuration.scenario
            )
        case .challengeLink:
            MultiUserCompetitionChallengeLinkTestLabView()
        case .account:
            MultiUserCompetitionAccountTestLabView()
        case .welcome:
            MultiUserCompetitionAccountTestLabView(mode: .signedOut)
        case .welcomeChallenge:
            MultiUserCompetitionAccountTestLabView(
                mode: .signedOut,
                hasPendingChallenge: true
            )
        case .healthOnboarding, .healthOnboardingChallenge:
            PermissionOnboardingView(
                step: .health,
                isRequesting: false,
                isForChallenge: configuration.scenario == .healthOnboardingChallenge,
                continueTapped: {},
                notNowTapped: {}
            )
        case .healthOnboardingClaim:
            MultiUserCompetitionPreHealthClaimTestLabView()
        case .incomingChallenge:
            MultiUserCompetitionIncomingChallengeTestLabView()
        case .block, .blockedAccount, .blockClaim, .friendsAccount:
            MultiUserCompetitionBlockTestLabView(scenario: configuration.scenario)
        case .friends, .friendsEmpty, .friendsNoUsername, .challengeFriend:
            MultiUserCompetitionFriendsTestLabView(scenario: configuration.scenario)
        case .nudge:
            MultiUserCompetitionNudgeTestLabView(source: .remoteParticipants)
        case .nudgeSimulated:
            MultiUserCompetitionNudgeTestLabView(source: .simulatedFixture)
        case .reactions:
            MultiUserCompetitionReactionsTestLabView(source: .remoteParticipants)
        case .reactionsSimulated:
            MultiUserCompetitionReactionsTestLabView(source: .simulatedFixture)
        case .sleep:
            MultiUserCompetitionReactionsTestLabView(source: .remoteParticipants, sleep: true)
        case .liveActivity:
            LiveActivityPreviewView()
        case .practice:
            MultiUserCompetitionPracticeTestLabView()
        case .notificationChoices:
            MultiUserCompetitionNotificationChoicesTestLabView()
        case .featureRound:
            MultiUserCompetitionFeatureRoundTestLabView()
        case .versus:
            MultiUserCompetitionVersusTestLabView()
        case .groupMatches:
            GroupMatchTestLabView()
        case .transientRefresh:
            MultiUserCompetitionTransientRefreshTestLabView()
        }
    }
}

extension SleepSetup {
    static let lab: SleepSetup? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let option = arguments.firstIndex(of: "--sleep-access"),
              arguments.indices.contains(option + 1)
        else { return nil }
        if arguments[option + 1] == "live" { return SleepSetup() }
        let answers = arguments[option + 1].split(separator: ",").map { answer -> SleepAccess in
            switch answer {
            case "new": .notRequested
            case "ready": .ready(SleepAccessNight(minutesAsleep: 432, source: .watch, wokeAt: .now))
            case "watch-only": .missing(SleepAccessGap(wanted: .oura, otherSource: .watch))
            case "no-oura": .missing(SleepAccessGap(wanted: .oura))
            case "other-app": .missing(SleepAccessGap(otherApp: "Sleep Tracker"))
            default: .missing(SleepAccessGap())
            }
        }
        let checks = LockIsolated(0)
        return SleepSetup(SleepAccessClient(
            access: {
                let index = checks.withValue { count in
                    defer { count += 1 }
                    return min(count, answers.count - 1)
                }
                return answers.indices.contains(index) ? answers[index] : nil
            },
            request: {}
        ))
    }()
}

struct MultiUserCompetitionTestLabConfigurationErrorView: View {
    let message: String

    var body: some View {
        ContentUnavailableView(
            "Multi-user Test Lab unavailable",
            systemImage: "exclamationmark.triangle.fill",
            description: Text(message)
        )
        .accessibilityIdentifier("multiuser.testlab.configuration-error")
    }
}

private struct MultiUserCompetitionSharingTestLabView: View {
    let scenario: MultiUserCompetitionTestLabScenario
    @State private var path: [CompetitionID] = []
    @State private var showsHistory = false
    @State private var historyPerson: String?
    @State private var personPlace = CompetitionPersonPlace()
    @State private var isChallengePresented = false
    @State private var challengeStatus: CompetitionFeature.ChallengeSheetStatus = .ready
    @State private var recipientCode = ""
    @State private var recipient: CompetitionFeature.InviteRecipient?
    @State private var recipientStatus: CompetitionFeature.InviteRecipientStatus = .idle
    @State private var archivedIDs: Set<CompetitionID> = []
    @State private var rematchState: CompetitionFeature.CompetitionRematchState = .available
    @State private var pastedInvitationStatus = "Not checked"
    @State private var labNudges: [CompetitionID: CompetitionFeature.NudgeStatus] = [:]
    @State private var ownReactions: [CompetitionReactionKey: CompetitionReactionKind] = [:]
    @State private var recapPeriod: CompetitionRecapPeriod?
    @State private var selectedDayOrdinals: [CompetitionID: Int] = [:]
    @State private var judgesNotificationStatus = "Loading sample photos"
    @State private var judgesPhotos = ProfilePhotoImages(ownID: MultiUserCompetitionTestLabFixtures.ownProfileID)

    private static let resetReactionsSeen: Void = {
        UserDefaults.standard.removeObject(forKey: CompetitionReactionsSeen.storageKey)
        UserDefaults.standard.removeObject(forKey: CompetitionMotionSeen.storageKey)
    }()

    init(scenario: MultiUserCompetitionTestLabScenario) {
        self.scenario = scenario
        _recapPeriod = State(initialValue: scenario == .month ? CompetitionMonthFixture.october : nil)
        _personPlace = State(initialValue: CompetitionPersonPlace(
            showsOwnProfile: ProcessInfo.processInfo.arguments.contains("--own-profile")
        ))
        _ = Self.resetReactionsSeen
    }

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack(
                path: homeStack
            ) {
                CompetitionSharingView(
                    publication: publication,
                    challengeStatus: challengeStatus,
                    senderName: "Beta Alice",
                    dismissChallenge: {
                        challengeStatus = .ready
                        recipientCode = ""
                        recipient = nil
                        recipientStatus = .idle
                    },
                    recipientCode: Binding(
                        get: { recipientCode },
                        set: {
                            guard recipientCode != $0 else { return }
                            recipientCode = $0
                            recipient = nil
                            recipientStatus = .idle
                        }
                    ),
                    recipient: recipient,
                    recipientStatus: recipientStatus,
                    findRecipient: findRecipient,
                    createInvite: createInvite,
                    isChallengePresented: $isChallengePresented,
                    selectCompetition: { path.append($0) },
                    openHistory: { showsHistory = true },
                    reinvite: {},
                    isReinviteInFlight: false,
                    challengeAgain: { _ in
                        challengeStatus = .ready
                        recipientCode = MultiUserCompetitionTestLabFixtures.expiredRecipientID
                            .uuidString.lowercased()
                        recipient = .init(AuthenticatedProfile(
                            id: MultiUserCompetitionTestLabFixtures.expiredRecipientID,
                            displayName: "Taylor"
                        ))
                        recipientStatus = .idle
                        isChallengePresented = true
                    },
                    archive: { archivedIDs.insert($0) },
                    commandIDsInFlight: [],
                    retry: {},
                    openRecap: { recapPeriod = $0 }
                )
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        CompetitionChallengeButton {
                            isChallengePresented = true
                        }
                    }
                }
                .navigationDestination(for: CompetitionHomeRoute.self) { route in
                    switch route {
                    case .history:
                        CompetitionHistoryView(
                            publication: publication,
                            openRecap: { recapPeriod = $0 },
                            openMatch: { homeStack.wrappedValue.append(.competition($0, dayOrdinal: $1)) }
                        )
                    case .friends, .profile:
                        EmptyView()
                    case .ownProfile:
                        CompetitionOwnProfileView(
                            publication: publication, name: "Beta Alice",
                            sharesCareer: nil, setSharesCareer: { _ in }, edit: {}
                        )
                    case .ownBadges:
                        CompetitionBadgesView(publication: publication) {
                            homeStack.wrappedValue.append(.competition($0))
                        }
                    case .ownRecords:
                        CompetitionOwnRecordsView(publication: publication)
                    case let .person(identity):
                        CompetitionPersonView(
                            publication: publication,
                            opponentIdentity: identity,
                            cameFrom: personPlace.depth > 0 && personPlace.depth <= path.count
                                ? path[personPlace.depth - 1] : nil,
                            challenge: { _ in isChallengePresented = true }
                        )
                    case let .records(identity):
                        CompetitionRecordsView(publication: publication, opponentIdentity: identity)
                    case let .competition(id, _):
                        destination(id)
                    }
                }
            }
            .competitionRecapDeck($recapPeriod, publication: publication) { homeStack.wrappedValue = $0 }
            if usesCustomScheme {
                HStack {
                    PasteButton(payloadType: String.self) { strings in
                        let text = strings.first ?? ""
                        let expectedLink = rematchState == .available
                            ? "healthcomp://invite/UVFRUVFRUVFRUVFRUVFRUVFRUVFRUVFRUVFRUVFRUVE"
                            : "healthcomp://invite/UlJSUlJSUlJSUlJSUlJSUlJSUlJSUlJSUlJSUlJSUlI"
                        if text.contains(expectedLink) {
                            pastedInvitationStatus = "Complete invitation link"
                        } else if text == "Open this private link to join my seven-day HealthComp competition."
                            || text == "Open this private link to join our HealthComp rematch." {
                            pastedInvitationStatus = "Message only"
                        } else {
                            pastedInvitationStatus = "Missing invitation link"
                        }
                    }
                    Text(pastedInvitationStatus)
                }
                .padding()
                .background(.regularMaterial)
            }
        }
        .overlay(alignment: .bottom) {
            if ProcessInfo.processInfo.arguments.contains("--judges-notifications") {
                Text(judgesNotificationStatus)
            }
        }
        .accessibilityIdentifier("multiuser.sharing.root")
        .environment(\.profilePhotos, judgesPhotos)
        .task {
            guard scenario == .beltCeremony, ProcessInfo.processInfo.arguments.contains("--judges-decision") else { return }
            let server = MultiUserCompetitionTestLabFixtures.judgesPhotos
            let owners = [MultiUserCompetitionTestLabFixtures.ownProfileID]
                + publication.dashboard.competitions.compactMap(\.opponentProfileID)
            guard let visible = try? await server.load(Array(Set(owners))) else { return }
            for reference in visible {
                if let jpeg = try? await server.data(reference),
                   let photo = ProfilePhoto(jpeg: jpeg, version: reference.version) {
                    judgesPhotos.photos[reference.ownerProfileID] = photo
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--judges-notifications") {
                await scheduleJudgesPhotoNotification()
            }
        }
    }

    private func scheduleJudgesPhotoNotification() async {
        guard let match = publication.dashboard.competitions.first(where: {
            $0.id.rawValue == UUID(uuidString: "a3000000-0000-4000-8000-000000000075")!
        }) else { judgesNotificationStatus = "Sample match missing"; return }
        guard let owner = match.opponentProfileID, let photo = judgesPhotos.photo(owner)
        else { judgesNotificationStatus = "Sample photo missing"; return }
        guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
        else { judgesNotificationStatus = "Notifications not allowed"; return }
        judgesNotificationStatus = "Preparing communication notification"
        let message = CompetitionNotificationMessage(
            family: .opportunistic(.result), competitionID: match.id,
            opponentDisplayName: match.opponentDisplayName,
            ownerPoints: nil, opponentPoints: nil, outcome: nil
        )
        let sender = CompetitionNotificationSender.judges(
            family: message.family, identity: match.opponentIdentity, name: match.opponentDisplayName
        )?.permitted(ownProfileID: MultiUserCompetitionTestLabFixtures.ownProfileID,
                     cachedJPEG: photo.image.jpegData(compressionQuality: 0.9), isVisible: true)
        let request = await CompetitionNotificationClient.makeRequest(CompetitionImmediateNotificationRequest(
            identifier: "judges-local-photo-demo",
            content: CompetitionNotificationPolicy.liveV1.content(message), route: .competition(match.id),
            reactionTarget: .result, recipientUserID: MultiUserCompetitionTestLabFixtures.ownProfileID,
            sender: sender
        ))
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: request.identifier, content: request.content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 12, repeats: false)
            ))
            judgesNotificationStatus = "Notification queued"
        } catch { assertionFailure("Could not queue the lab notification: \(error)") }
    }

    private var homeStack: Binding<[CompetitionHomeRoute]> {
        CompetitionHomeRoute.stack(
            path: $path,
            showsHistory: $showsHistory,
            person: $historyPerson,
            personPlace: $personPlace,
            dayOrdinals: $selectedDayOrdinals
        )
    }

    private func recordLink(_ competition: LocalCompetitionPresentation) -> CompetitionRecordLink? {
        competitionRecordLinkRecord(for: competition, in: publication.dashboard.competitions).map { record in
            CompetitionRecordLink(record: record) {
                homeStack.wrappedValue.append(.person(record.opponentIdentity))
            }
        }
    }

    @ViewBuilder
    private func destination(_ id: CompetitionID) -> some View {
        if let competition = publication.dashboard.competitions.first(
            where: { $0.id == id }
        ) {
            switch competition.lifecycle {
            case .scheduled, .active, .endsToday, .tallying:
                CompetitionDetailView(
                    competition: competition,
                    source: .remoteParticipants,
                    nudge: CompetitionNudge(status: labNudges[id], send: {
                        labNudges[id] = .sent(MultiUserCompetitionTestLabFixtures.labNow)
                    }),
                    reactions: reactionControl(id),
                    recordLink: recordLink(competition),
                    initialSelectedDayOrdinal: selectedDayOrdinals[id],
                    belt: competitionBeltGoingIn(
                        competition,
                        in: publication.dashboard.competitions,
                        records: competitionOpponentRecords(publication.dashboard.competitions)
                    )
                )
            case .completed, .archived:
                CompetitionResultView(
                    competition: competition,
                    beltEvent: competitionBeltEvent(
                        for: competition,
                        in: publication.dashboard.competitions
                    ),
                    source: .remoteParticipants,
                    rematch: rematchState,
                    isCommandInFlight: false,
                    send: handle,
                    openCompetition: { path.append($0) },
                    reactions: reactionControl(id),
                    personalBest: competitionPersonalBestText(
                        for: competition,
                        in: publication.dashboard.competitions
                    ),
                    recordLink: recordLink(competition)
                )
            case .pending:
                CompetitionInviteView(
                    competition: competition,
                    source: .remoteParticipants,
                    isCommandInFlight: false,
                    link: .ready(
                        MultiUserCompetitionTestLabFixtures.shareLink(
                            byte: 0x53,
                            usesCustomScheme: usesCustomScheme
                        ),
                        minimumRevision: 0
                    ),
                    send: handle,
                    recordLink: recordLink(competition)
                )
            case .declined, .expired, .cancelled:
                ContentUnavailableView(
                    "Invitation Closed",
                    systemImage: "person.crop.circle.badge.xmark"
                )
            }
        }
    }

    private var usesCustomScheme: Bool { scenario == .sharingCustomScheme }

    private var publication: LocalCompetitionPublication {
        switch scenario {
        case .whatItTakes: MultiUserCompetitionTestLabFixtures.whatItTakesPublication()
        case .belt: MultiUserCompetitionTestLabFixtures.beltPublication(heroOnly: false)
        case .beltHero: MultiUserCompetitionTestLabFixtures.beltPublication(heroOnly: true)
        case .beltCeremony: MultiUserCompetitionTestLabFixtures.beltPublication(heroOnly: false, ceremonies: true)
        case .rivalry: CompetitionRivalryFixture.publication(weeks: 10)
        case .rivalryFive: CompetitionRivalryFixture.publication(weeks: 5)
        case .rivalryYears: CompetitionRivalryFixture.publication(weeks: 10, lastYear: 5)
        case .month: CompetitionMonthFixture.publication()
        default: MultiUserCompetitionTestLabFixtures.publication(
            archivedIDs: archivedIDs,
            ownReactions: ownReactions
        )
        }
    }

    private func reactionControl(_ id: CompetitionID) -> CompetitionReactionControl {
        CompetitionReactionControl(pending: [:], failed: []) { target, kind in
            let key = CompetitionReactionKey(competitionID: id, target: target)
            ownReactions[key] = ownReactions[key] == kind ? nil : kind
        }
    }

    private func findRecipient() {
        let code = recipientCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if let linkCode = CompetitionFeature.challengeLinkCode(in: code) {
            switch linkCode.rawValue {
            case MultiUserCompetitionTestLabFixtures.ownLinkCode:
                recipientStatus = .ownCode
            case MultiUserCompetitionTestLabFixtures.samLinkCode:
                recipient = .init(link: linkCode, displayName: "Sam")
                recipientStatus = .idle
            default:
                recipientStatus = .notFound
            }
            return
        }
        guard let id = UUID(uuidString: code) else {
            recipientStatus = .invalidCode
            return
        }
        switch id {
        case MultiUserCompetitionTestLabFixtures.ownProfileID:
            recipientStatus = .ownCode
        case MultiUserCompetitionTestLabFixtures.pendingID.rawValue:
            recipient = .init(AuthenticatedProfile(id: id, displayName: "Sam"))
            recipientStatus = .idle
        default:
            recipientStatus = .notFound
        }
    }

    private func createInvite() {
        guard recipient != nil else { return }
        challengeStatus = .sent(
            challengeID: MultiUserCompetitionTestLabFixtures.pendingID,
            challenge: nil,
            link: MultiUserCompetitionTestLabFixtures.shareLink(
                byte: 0x51,
                usesCustomScheme: usesCustomScheme
            )
        )
    }

    private func handle(_ action: CompetitionFeature.Action) {
        switch action {
        case let .archiveTapped(id):
            archivedIDs.insert(id)
        case .cancelTapped:
            path.removeAll()
        case .rematchTapped:
            rematchState = .sent(
                challengeID: MultiUserCompetitionTestLabFixtures.pendingID,
                expiresAt: nil,
                link: .ready(
                    MultiUserCompetitionTestLabFixtures.shareLink(
                        byte: 0x52,
                        usesCustomScheme: usesCustomScheme
                    ),
                    minimumRevision: 0
                )
            )
        default:
            break
        }
    }
}

private struct MultiUserCompetitionClaimTestLabView: View {
    let scenario: MultiUserCompetitionTestLabScenario
    @State private var status: MainTabFeature.InviteClaimStatus
    @State private var isSignedIn: Bool
    @State private var outcome: Outcome?

    private enum Outcome {
        case accepted
        case declined
        case dismissed
        case notNow
    }

    init(scenario: MultiUserCompetitionTestLabScenario) {
        self.scenario = scenario
        _isSignedIn = State(initialValue: scenario != .signedOutClaim)
        let initialStatus: MainTabFeature.InviteClaimStatus = switch scenario {
        case .unavailableClaim: .unavailable
        case .offlineClaim: .retryable
        case .sharing, .sharingCustomScheme, .coldClaim, .warmClaim,
             .signedOutClaim, .challengeLink, .account, .welcome, .welcomeChallenge,
             .healthOnboarding, .healthOnboardingChallenge, .healthOnboardingClaim,
             .incomingChallenge, .block, .blockedAccount, .blockClaim, .friendsAccount,
             .friends, .friendsEmpty, .friendsNoUsername, .challengeFriend,
             .nudge, .nudgeSimulated, .whatItTakes, .reactions, .reactionsSimulated,
             .liveActivity, .practice, .notificationChoices, .belt, .beltHero, .beltCeremony, .featureRound,
             .versus, .rivalry, .rivalryFive, .rivalryYears, .month, .groupMatches, .sleep, .transientRefresh:
            .ready
        }
        _status = State(initialValue: initialStatus)
    }

    var body: some View {
        Group {
            if !isSignedIn {
                signedOutClaim
            } else if let outcome {
                outcomeView(outcome)
            } else {
                ClaimCompetitionView(
                    liveStatus: status,
                    livePreview: MultiUserCompetitionTestLabFixtures.claimPreview,
                    now: MultiUserCompetitionTestLabFixtures.labNow,
                    accept: accept,
                    notNow: { outcome = .notNow },
                    decline: { outcome = .declined },
                    block: { outcome = .declined },
                    retry: { status = .ready },
                    dismiss: { outcome = .dismissed }
                )
            }
        }
        .accessibilityIdentifier("multiuser.claim.\(scenario.rawValue)")
    }

    private var signedOutClaim: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Sign in to continue", systemImage: "person.crop.circle")
            } description: {
                Text(
                    "Your private invitation is waiting on this iPhone. Sign in before deciding whether to join."
                )
            } actions: {
                Button("Continue to Invitation") {
                    isSignedIn = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("multiuser.claim.sign-in")
            }
            .navigationTitle("Competition Invitation")
        }
    }

    private func outcomeView(_ outcome: Outcome) -> some View {
        let presentation: (String, String, String) = switch outcome {
        case .accepted:
            (
                "Competition Confirmed",
                "calendar.badge.checkmark",
                "Scheduled Aug 13–Aug 19, 2026 on the creator’s America/Los_Angeles calendar."
            )
        case .declined:
            (
                "Invitation Declined",
                "person.crop.circle.badge.xmark",
                "You did not join this competition."
            )
        case .dismissed:
            (
                "Invitation Closed",
                "link.badge.plus",
                "Ask the sender for a new private invitation."
            )
        case .notNow:
            (
                "Challenge Kept",
                "clock",
                "It stays on Home until it expires."
            )
        }
        return ContentUnavailableView(
            presentation.0,
            systemImage: presentation.1,
            description: Text(presentation.2)
        )
        .accessibilityIdentifier("multiuser.claim.outcome")
    }

    private func accept() {
        status = .claiming
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            status = .waitingForCompetition
            try? await Task.sleep(for: .milliseconds(80))
            outcome = .accepted
        }
    }
}

private struct MultiUserCompetitionPreHealthClaimTestLabView: View {
    @State private var store = Store(initialState: MainTabFeature.State()) {
        MainTabFeature()
    } withDependencies: {
        let token = CompetitionInviteClaimToken(rawValue: String(repeating: "B", count: 43))!
        $0.competitionRoutingClient = CompetitionRoutingClient(
            routes: {
                AsyncStream {
                    $0.yield(CompetitionRouteEnvelope(sequence: 1, route: .claimInvite(token)))
                }
            },
            enqueue: { _ in },
            consume: { _ in }
        )
        var competition = CompetitionClient.storageUnavailable()
        competition.previewInvite = { _ in MultiUserCompetitionTestLabFixtures.claimPreview }
        $0.competitionClient = competition
        $0.permissionOnboardingClient = PermissionOnboardingClient(
            requestHealthAccess: {},
            deferNotifications: {},
            healthAccess: { .notRequested },
            notificationsDeferred: { true }
        )
        $0.date = .constant(MultiUserCompetitionTestLabFixtures.labNow)
    }

    var body: some View {
        MainTabView(store: store)
    }
}

private struct MultiUserCompetitionIncomingChallengeTestLabView: View {
    @State private var outcome: String?

    var body: some View {
        NavigationStack {
            if let outcome {
                Text(outcome)
                    .accessibilityIdentifier("multiuser.incoming.outcome")
            } else {
                CompetitionInviteView(
                    competition: SleepSetup.lab == nil
                        ? MultiUserCompetitionTestLabFixtures.incomingChallenge
                        : MultiUserCompetitionTestLabFixtures.incomingChallenge.applyingMetrics(.all),
                    source: .remoteParticipants,
                    isCommandInFlight: false,
                    link: nil,
                    send: { action in
                        switch action {
                        case .acceptTapped: outcome = "Accepted"
                        case .declineTapped: outcome = "Declined"
                        case .blockTapped: outcome = "Declined and blocked"
                        default: break
                        }
                    }
                )
            }
        }
        .accessibilityIdentifier("multiuser.incoming.root")
    }
}

private struct MultiUserCompetitionBlockTestLabView: View {
    @State private var mainStore: StoreOf<MainTabFeature>
    @State private var accountStore: StoreOf<AccountFeature>

    init(scenario: MultiUserCompetitionTestLabScenario) {
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let hub = LocalCompetitionPublicationHub()
        let server = MultiUserCompetitionBlockTestLabServer(
            hub: hub,
            seeded: scenario == .blockedAccount
        )
        var state = MainTabFeature.State()
        state.competition.ownProfile = AuthenticatedProfile(
            id: Fixtures.ownProfileID,
            displayName: "Beta Alice"
        )
        let claims = scenario == .blockClaim
        let friends = FriendSettingsTestLabServer()
        _mainStore = State(initialValue: Store(initialState: state) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    server.publish()
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { _ in server.publish() },
                accept: { _ in server.publish() },
                decline: { await server.close($0, block: false) },
                archive: { _ in server.publish() },
                rematch: { _ in server.publish() },
                reinvite: { server.publish() },
                waitUntil: { _ in },
                stop: { hub.finish() },
                block: { await server.close($0, block: true) },
                loadBlockedProfiles: { try await server.blockedProfiles() },
                unblock: { try await server.unblock($0) },
                getFriendSettings: { try await friends.settings() },
                setUsername: { try await friends.setUsername($0) },
                usernameAvailable: { try await friends.isAvailable($0) },
                updateFriendSettings: { try await friends.update($0, $1) },
                previewInvite: { _ in Fixtures.claimPreview },
                loadChallengeLinkCode: {
                    CompetitionChallengeLinkCode(rawValue: Fixtures.ownLinkCode)!
                }
            )
            $0.competitionInviteLinkClient.makeChallengeLink = {
                URL(string: "https://invites.ui.healthcomp.test/c/\($0.rawValue)")
            }
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: {
                    AsyncStream {
                        if claims {
                            let token = CompetitionInviteClaimToken(
                                rawValue: String(repeating: "B", count: 43)
                            )!
                            $0.yield(CompetitionRouteEnvelope(sequence: 1, route: .claimInvite(token)))
                        }
                    }
                },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(Fixtures.labNow)
        })
        _accountStore = State(initialValue: Store(
            initialState: AccountFeature.State(mode: .authenticated, displayName: "Beta Alice")
        ) {
            AccountFeature()
        } withDependencies: {
            $0.authenticationClient = .testValue
        })
    }

    var body: some View {
        AuthenticatedRootView(mainStore: mainStore, accountStore: accountStore)
            .accessibilityIdentifier("multiuser.block.root")
    }
}

private final class MultiUserCompetitionBlockTestLabServer: @unchecked Sendable {
    typealias Fixtures = MultiUserCompetitionTestLabFixtures
    private let hub: LocalCompetitionPublicationHub
    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var closed: Set<CompetitionID>
    private var rejected: Set<CompetitionID> = []
    private var blockCalls: [CompetitionID: Int] = [:]
    private var unblockCalls: [UUID: Int] = [:]
    private var blocked: [AuthenticatedProfile]

    init(hub: LocalCompetitionPublicationHub, seeded: Bool) {
        self.hub = hub
        closed = seeded ? [Fixtures.blockLongNameID] : []
        blocked = seeded
            ? [Fixtures.blockSender(Fixtures.blockLongNameID)!, Fixtures.blockedMorgan]
            : []
    }

    @discardableResult
    func publish() -> LocalCompetitionPublication {
        let publication = lock.withLock {
            revision += 1
            return Fixtures.blockPublication(revision: revision, closed: closed, rejected: rejected)
        }
        hub.publish(publication)
        return publication
    }

    func close(_ id: CompetitionID, block: Bool) async -> LocalCompetitionPublication {
        let call = lock.withLock {
            rejected.remove(id)
            blockCalls[id, default: 0] += block ? 1 : 0
            return blockCalls[id] ?? 0
        }
        if block, id == Fixtures.blockAlexID {
            try? await Task.sleep(for: .seconds(2))
        }
        if block, call == 1, id == Fixtures.blockSamID || id == Fixtures.blockClaimID {
            try? await Task.sleep(for: .seconds(1))
            lock.withLock { _ = rejected.insert(id) }
            return publish()
        }
        lock.withLock {
            closed.insert(id)
            if block, let sender = Fixtures.blockSender(id) {
                blocked.removeAll { $0.id == sender.id }
                blocked.insert(sender, at: 0)
            }
        }
        return publish()
    }

    func blockedProfiles() async throws -> [AuthenticatedProfile] {
        try await Task.sleep(for: .milliseconds(300))
        return lock.withLock { blocked }
    }

    func unblock(_ id: UUID) async throws {
        try await Task.sleep(for: .seconds(1.5))
        let longName = Fixtures.blockSender(Fixtures.blockLongNameID)?.id
        try lock.withLock {
            unblockCalls[id, default: 0] += 1
            if id == longName, unblockCalls[id] == 1 {
                throw CompetitionRemoteFailure.operationFailed
            }
            blocked.removeAll { $0.id == id }
        }
    }
}

private actor FriendSettingsTestLabServer {
    private var current: FriendSettings
    private var searchSaveFailed = false
    private var usernameSaveFailed = false

    init(username: String? = nil) {
        current = FriendSettings(username: username, showInSearch: true, challengePolicy: .friendsAndLink)
    }

    func settings() async throws -> FriendSettings {
        try await Task.sleep(for: .milliseconds(300))
        return current
    }

    func isAvailable(_ username: String) async throws -> Bool {
        try await Task.sleep(for: .milliseconds(300))
        return username != "taken_name"
    }

    func setUsername(_ username: String) async throws -> FriendSettings {
        try await Task.sleep(for: .milliseconds(300))
        if username == "taken_name" || username == "late_taken" {
            throw CompetitionRemoteFailure.usernameUnavailable
        }
        if username == "offline_name", !usernameSaveFailed {
            usernameSaveFailed = true
            throw CompetitionRemoteFailure.retryableTransport
        }
        current.username = username
        return current
    }

    func update(_ showInSearch: Bool, _ policy: FriendChallengePolicy) async throws -> FriendSettings {
        try await Task.sleep(for: .milliseconds(300))
        if showInSearch != current.showInSearch, !searchSaveFailed {
            searchSaveFailed = true
            throw CompetitionRemoteFailure.retryableTransport
        }
        current.showInSearch = showInSearch
        current.challengePolicy = policy
        return current
    }
}

private struct MultiUserCompetitionFriendsTestLabView: View {
    @State private var mainStore: StoreOf<MainTabFeature>
    @State private var accountStore: StoreOf<AccountFeature>

    init(scenario: MultiUserCompetitionTestLabScenario) {
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let hub = LocalCompetitionPublicationHub()
        let server = FriendsTestLabServer(
            seeded: scenario != .friendsEmpty,
            priyaIsAFriend: scenario == .challengeFriend
        )
        let basePublication = scenario == .challengeFriend
            ? Fixtures.challengeFriendPublication
            : Fixtures.friendsPublication
        let practiceLab = FriendsPracticeLabState(base: basePublication, hub: hub)
        let settings = FriendSettingsTestLabServer(
            username: scenario == .friendsNoUsername ? nil : "beta_alice"
        )
        let photos = ProfilePhotoTestLabServer(
            ownProfileID: Fixtures.ownProfileID,
            photos: [
                FriendsTestLabServer.maya.id: ProfilePhotoTestLabServer.fixtureJPEG(red: 0.2, green: 0.5, blue: 0.8),
                FriendsTestLabServer.jordan.id: ProfilePhotoTestLabServer.fixtureJPEG(red: 0.8, green: 0.4, blue: 0.3),
                FriendsTestLabServer.marcus.id: ProfilePhotoTestLabServer.fixtureJPEG(red: 0.3, green: 0.7, blue: 0.4),
            ]
        )
        if scenario == .friendsNoUsername {
            UserDefaults.standard.removeObject(forKey: FriendsView.usernamePromptKey(Fixtures.ownProfileID))
        }
        var state = MainTabFeature.State()
        state.showsTour = UserDefaults.standard.bool(forKey: "tourLab")
        state.competition.ownProfile = AuthenticatedProfile(
            id: Fixtures.ownProfileID,
            displayName: "Beta Alice"
        )
        _mainStore = State(initialValue: Store(initialState: state) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    practiceLab.publish()
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { _ in practiceLab.publish() },
                accept: { _ in practiceLab.current() },
                decline: { _ in practiceLab.current() },
                archive: { _ in practiceLab.current() },
                rematch: { _ in practiceLab.current() },
                reinvite: { practiceLab.current() },
                delete: { await practiceLab.delete($0) },
                waitUntil: { _ in },
                stop: { hub.finish() },
                createInvite: { try await server.challenge($0) },
                loadBlockedProfiles: { try await server.blockedProfiles() },
                unblock: { try await server.unblock($0) },
                getFriendSettings: { try await settings.settings() },
                setUsername: { try await settings.setUsername($0) },
                usernameAvailable: { try await settings.isAvailable($0) },
                updateFriendSettings: { try await settings.update($0, $1) },
                getCareerSummary: { $0 == FriendsTestLabServer.dev.id ? FriendsTestLabServer.devCareer : nil },
                getCareerSharing: { await server.sharesCareer },
                setCareerSharing: { await server.setSharesCareer($0) },
                listFriends: { try await server.list() },
                searchPeople: { try await server.search($0) },
                sendFriendRequest: { try await server.add($0) },
                respondToFriendRequest: { try await server.respond($0, accept: $1) },
                removeFriend: { try await server.remove($0) },
                blockProfile: { try await server.block($0) },
                reportProfile: { try await server.report($0) },
                loadChallengeLinkCode: {
                    CompetitionChallengeLinkCode(rawValue: Fixtures.ownLinkCode)!
                },
                resolveChallengeLink: { code in
                    guard code.rawValue == Fixtures.samLinkCode else {
                        throw CompetitionRemoteFailure.recipientUnavailable
                    }
                    return "Sam Okafor"
                },
                startPractice: { await practiceLab.start($0) },
                loadProfilePhotos: photos.load,
                loadOwnProfilePhoto: photos.own,
                profilePhotoData: photos.data
            )
            $0.competitionInviteLinkClient.makeChallengeLink = {
                URL(string: "https://invites.ui.healthcomp.test/c/\($0.rawValue)")
            }
            $0.competitionInviteLinkClient.canCreateShareLink = { true }
            $0.competitionInviteLinkClient.makeShareLink = { raw in
                CompetitionInviteClaimToken(rawValue: raw).flatMap {
                    CompetitionInviteShareLink(host: "invites.ui.healthcomp.test", token: $0)
                }
            }
            $0.competitionInviteLinkClient.makeIdempotencyKey = { UUID() }
            $0.competitionInviteLinkClient.currentTimeZoneIdentifier = { "America/Los_Angeles" }
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(Fixtures.labNow)
        })
        _accountStore = State(initialValue: Store(
            initialState: AccountFeature.State(mode: .authenticated, displayName: "Beta Alice")
        ) {
            AccountFeature()
        } withDependencies: {
            $0.authenticationClient = .testValue
        })
    }

    var body: some View {
        AuthenticatedRootView(mainStore: mainStore, accountStore: accountStore)
            .accessibilityIdentifier("multiuser.friends.root")
    }
}

private actor FriendsTestLabServer {
    private static func person(
        _ byte: UInt8,
        _ name: String,
        _ username: String?,
        _ relationship: FriendRelationship
    ) -> FriendPerson {
        FriendPerson(
            id: UUID(uuidString: String(format: "d1000000-0000-4000-8000-0000000000%02x", byte))!,
            displayName: name,
            username: username,
            relationship: relationship
        )
    }

    nonisolated static let jordan = person(0xa1, "Jordan Lee", "jordanlee", .incoming)
    nonisolated static let priya = person(0xa2, "Priya Shah", "priya", .incoming)
    nonisolated static let maya = person(0xb1, "Maya Chen", "mayac", .friend)
    nonisolated static let sam = person(0xb2, "Sam Okafor", "samo", .friend)
    nonisolated static let dev = person(0xb3, "Dev Patel", "devp", .friend)
    nonisolated static let kai = person(0xb4, "Kai Ito", "kaito", .friend)
    nonisolated static let marcus = person(0xc1, "Marcus Hill", "marcush", .none)
    nonisolated static let mateo = person(0xc2, "Mateo Ruiz", "mateo", .requested)
    nonisolated static let mara = person(0xc3, "Mara Lind", "maral", .none)

    nonisolated static let devCareer = CompetitionCareer(
        wins: 18, losses: 9, ties: 1, people: 7, belts: 2, winStreak: 5, bestWeek: 2_730
    )

    private(set) var sharesCareer = false

    func setSharesCareer(_ enabled: Bool) -> Bool {
        sharesCareer = enabled
        return enabled
    }

    private var people: [FriendPerson]
    private var addFailed = false
    private var blocked: [AuthenticatedProfile] = []

    init(seeded: Bool, priyaIsAFriend: Bool = false) {
        var priya = Self.priya
        if priyaIsAFriend { priya.relationship = .friend }
        people = seeded
            ? [Self.jordan, priya, Self.dev, Self.kai, Self.maya, Self.sam, Self.marcus, Self.mateo, Self.mara]
            : [Self.marcus, Self.mara]
    }

    private func wait() async throws { try await Task.sleep(for: .milliseconds(300)) }

    func list() async throws -> FriendsList {
        try await wait()
        return FriendsList(
            friends: people.filter { $0.relationship == .friend },
            incoming: people.filter { $0.relationship == .incoming },
            outgoing: people.filter { $0.relationship == .requested }
        )
    }

    func search(_ query: String) async throws -> [FriendPerson] {
        try await wait()
        if query == "ratelimit" { throw CompetitionRemoteFailure.searchRateLimited }
        let needle = query.lowercased()
        return people.filter {
            $0.displayName.lowercased().hasPrefix(needle) || $0.username?.hasPrefix(needle) == true
        }
    }

    private func set(_ id: UUID, _ relationship: FriendRelationship) -> FriendRelationship {
        if let index = people.firstIndex(where: { $0.id == id }) {
            people[index].relationship = relationship
        }
        return relationship
    }

    func add(_ id: UUID) async throws -> FriendRelationship {
        try await wait()
        if id == Self.mara.id, !addFailed {
            addFailed = true
            throw CompetitionRemoteFailure.retryableTransport
        }
        return set(id, .requested)
    }

    func respond(_ id: UUID, accept: Bool) async throws -> FriendRelationship {
        try await wait()
        return set(id, accept ? .friend : .none)
    }

    func remove(_ id: UUID) async throws -> FriendRelationship {
        try await wait()
        return set(id, .none)
    }

    func challenge(_ request: CompetitionInviteCreationRequest) async throws -> CompetitionInviteCreationOutcome {
        try await wait()
        if request.recipientProfileID == Self.kai.id {
            throw CompetitionRemoteFailure.recipientUnavailable
        }
        return CompetitionInviteCreationOutcome(
            invite: try CompetitionInvite(
                competitionID: UUID(uuidString: "D2000000-0000-4000-8000-0000000000c1")!,
                token: Data(repeating: 0x53, count: 32).base64EncodedString()
                    .replacing("+", with: "-")
                    .replacing("/", with: "_")
                    .replacing("=", with: "")
            ),
            expectedPublicationRevision: 100
        )
    }

    func block(_ id: UUID) async throws -> AuthenticatedProfile {
        try await wait()
        guard let person = people.first(where: { $0.id == id }) else {
            throw CompetitionRemoteFailure.recipientUnavailable
        }
        people.removeAll { $0.id == id }
        let profile = AuthenticatedProfile(id: id, displayName: person.displayName)
        blocked.insert(profile, at: 0)
        return profile
    }

    func report(_ id: UUID) async throws {
        try await wait()
        guard people.contains(where: { $0.id == id }) else {
            throw CompetitionRemoteFailure.recipientUnavailable
        }
    }

    func blockedProfiles() async throws -> [AuthenticatedProfile] {
        try await wait()
        return blocked
    }

    func unblock(_ id: UUID) async throws {
        try await wait()
        blocked.removeAll { $0.id == id }
    }
}

private final class FriendsPracticeLabState: @unchecked Sendable {
    private let base: LocalCompetitionPublication
    private let hub: LocalCompetitionPublicationHub
    private let lock = NSLock()
    private var revision: UInt64
    private var practice: LocalCompetitionPresentation?

    init(base: LocalCompetitionPublication, hub: LocalCompetitionPublicationHub) {
        self.base = base
        self.hub = hub
        self.revision = base.publicationRevision
    }

    func current() -> LocalCompetitionPublication {
        lock.withLock { snapshot() }
    }

    @discardableResult
    func publish() -> LocalCompetitionPublication {
        let next = lock.withLock {
            revision += 1
            return snapshot()
        }
        hub.publish(next)
        return next
    }

    func start(_ target: PracticeStartTarget) async -> LocalCompetitionPublication {
        try? await Task.sleep(for: .milliseconds(80))
        lock.withLock {
            switch target {
            case let .bot(difficulty, metrics):
                var created = MultiUserCompetitionTestLabFixtures.practiceScheduledPresentation(
                    difficulty: difficulty
                )
                created.metrics = metrics
                practice = created
            case let .shadow(rival, metrics):
                var created = MultiUserCompetitionTestLabFixtures.practiceScheduledPresentation(
                    difficulty: .shadow,
                    opponentName: rival.shadowDisplayName
                )
                created.metrics = metrics
                practice = created
            }
        }
        return publish()
    }

    func delete(_ id: CompetitionID) async -> LocalCompetitionPublication {
        try? await Task.sleep(for: .milliseconds(80))
        lock.withLock {
            if practice?.id == id { practice = nil }
        }
        return publish()
    }

    private func snapshot() -> LocalCompetitionPublication {
        let dashboard = practice.map { base.dashboard.addingPractice([$0]) } ?? base.dashboard
        return LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: dashboard,
            evaluatedAt: base.evaluatedAt,
            timeZoneIdentifier: base.timeZoneIdentifier,
            source: base.source
        )
    }
}

private struct MultiUserCompetitionNotificationChoicesTestLabView: View {
    @State private var mainStore: StoreOf<MainTabFeature>
    @State private var accountStore: StoreOf<AccountFeature>
    @State private var server: NotificationChoicesLabServer

    private static let switchesReset: Void = {
        for choice in CompetitionNotificationChoice.allCases {
            UserDefaults.standard.removeObject(forKey: choice.storageKey)
        }
    }()

    init() {
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        _ = Self.switchesReset
        let hub = LocalCompetitionPublicationHub()
        let server = NotificationChoicesLabServer()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("notification-choices-lab-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let installation = CompetitionInstallationCoordinator(
            remoteAPI: server.api,
            registration: CompetitionPushRegistrationClient(
                register: {},
                unregister: {},
                latestToken: { String(repeating: "ab", count: 32) },
                events: { AsyncStream { _ in } }
            ),
            store: CompetitionInstallationStateStore(
                directory: directory,
                fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
            ),
            environment: .sandbox,
            mutedPushKinds: { CompetitionNotificationChoice.mutedPushKinds() }
        )
        let revision = LockIsolated<UInt64>(0)
        @Sendable func publish() -> LocalCompetitionPublication {
            let publication = revision.withValue {
                $0 += 1
                return Fixtures.blockPublication(revision: $0, closed: [], rejected: [])
            }
            hub.publish(publication)
            return publication
        }
        let muted = "remote-profile:v1:\(Fixtures.blockLongNameID.rawValue.uuidString.lowercased())"
        var state = MainTabFeature.State()
        state.competition.ownProfile = AuthenticatedProfile(
            id: Fixtures.ownProfileID,
            displayName: "Beta Alice"
        )
        _server = State(initialValue: server)
        _mainStore = State(initialValue: Store(initialState: state) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    _ = publish()
                    Task { try? await installation.start() }
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { _ in
                    await installation.reconcile()
                    return publish()
                },
                accept: { _ in publish() },
                decline: { _ in publish() },
                archive: { _ in publish() },
                rematch: { _ in publish() },
                reinvite: { publish() },
                reconcileNotifications: { await installation.reconcile() },
                loadMutedOpponentIdentities: { [muted] },
                loadNotificationAuthorizationState: { .authorized },
                waitUntil: { _ in },
                stop: { hub.finish() }
            )
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(Fixtures.labNow)
        })
        _accountStore = State(initialValue: Store(
            initialState: AccountFeature.State(mode: .authenticated, displayName: "Beta Alice")
        ) {
            AccountFeature()
        } withDependencies: {
            $0.authenticationClient = .testValue
        })
    }

    var body: some View {
        AuthenticatedRootView(mainStore: mainStore, accountStore: accountStore)
            .safeAreaInset(edge: .bottom) {
                Text(server.summary)
                    .font(.caption)
            }
    }
}

@MainActor @Observable
private final class NotificationChoicesLabServer {
    private(set) var mutedPushKinds: [String]?
    private(set) var registrations = 0
    private(set) var failures = 0

    var summary: String {
        let kinds = mutedPushKinds.map { $0.isEmpty ? "none" : $0.joined(separator: ", ") }
            ?? "not registered"
        return "Muted push kinds: \(kinds). Registrations: \(registrations). Failed: \(failures)."
    }

    func register(_ request: CompetitionInstallationRequest) async throws -> CompetitionInstallation {
        try? await Task.sleep(for: .seconds(2.5))
        registrations += 1
        if request.mutedPushKinds.contains("reaction"), failures == 0 {
            failures += 1
            throw CompetitionRemoteFailure.operationFailed
        }
        mutedPushKinds = request.mutedPushKinds
        return try CompetitionInstallation(
            installationID: request.installationID,
            environment: request.environment,
            state: .active
        )
    }

    nonisolated var api: CompetitionRemoteAPI {
        let unused: @Sendable () throws -> Never = {
            throw CompetitionRemoteFailure.operationFailed
        }
        return CompetitionRemoteAPI(
            bootstrapProfile: { _ in try unused() },
            updateProfile: { _ in try unused() },
            listCompetitions: { try unused() },
            fetchCompetition: { _ in try unused() },
            createInvite: { _ in try unused() },
            claimInvite: { _ in try unused() },
            appendScoreRevision: { _ in try unused() },
            submitAttestation: { _ in try unused() },
            fetchChanges: { _, _ in try unused() },
            registerInstallation: { [self] in try await self.register($0) },
            removeInstallation: { _ in try unused() },
            requestAccountDeletion: { try unused() }
        )
    }
}

private struct MultiUserCompetitionNudgeTestLabView: View {
    @State private var store: StoreOf<MainTabFeature>

    init(source: CompetitionPublicationSource) {
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let hub = LocalCompetitionPublicationHub()
        let server = MultiUserCompetitionNudgeTestLabServer(hub: hub, source: source)
        var state = MainTabFeature.State()
        state.competition.nudges[Fixtures.nudgeKenjiID] = .sent(
            Fixtures.labNow.addingTimeInterval(-5 * 3_600)
        )
        _store = State(initialValue: Store(initialState: state) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    server.publish()
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { _ in server.publish() },
                accept: { _ in server.publish() },
                decline: { _ in server.publish() },
                archive: { _ in server.publish() },
                rematch: { _ in server.publish() },
                reinvite: { server.publish() },
                waitUntil: { _ in },
                stop: { hub.finish() },
                nudge: { try await server.nudge($0) }
            )
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(Fixtures.labNow)
        })
    }

    var body: some View {
        MainTabView(store: store)
            .accessibilityIdentifier("multiuser.nudge.root")
    }
}

private final class MultiUserCompetitionNudgeTestLabServer: @unchecked Sendable {
    private let hub: LocalCompetitionPublicationHub
    private let source: CompetitionPublicationSource
    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var calls: [CompetitionID: Int] = [:]

    init(hub: LocalCompetitionPublicationHub, source: CompetitionPublicationSource) {
        self.hub = hub
        self.source = source
    }

    @discardableResult
    func publish() -> LocalCompetitionPublication {
        let next = lock.withLock { () -> UInt64 in
            revision += 1
            return revision
        }
        let publication = MultiUserCompetitionTestLabFixtures.nudgePublication(
            revision: next,
            source: source
        )
        hub.publish(publication)
        return publication
    }

    func nudge(_ id: CompetitionID) async throws -> Date {
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let call = lock.withLock { () -> Int in
            calls[id, default: 0] += 1
            return calls[id]!
        }
        switch id {
        case Fixtures.nudgeRileyID, Fixtures.nudgeMorganID:
            try await Task.sleep(for: .seconds(4))
            return Fixtures.labNow
        case Fixtures.nudgeSamID where call == 1:
            try await Task.sleep(for: .seconds(1))
            throw CompetitionRemoteFailure.operationFailed
        case Fixtures.nudgeAveryID where call == 1:
            throw CompetitionRemoteFailure.operationFailed
        case Fixtures.nudgeCaseyID, Fixtures.nudgeAveryID:
            throw CompetitionRemoteFailure.forbidden
        case Fixtures.nudgeLongNameID:
            return Fixtures.labNow.addingTimeInterval(23 * 3_600 + 60)
        default:
            return Fixtures.labNow
        }
    }
}

private struct MultiUserCompetitionFeatureRoundTestLabView: View {
    @State private var store: StoreOf<MainTabFeature>

    private static let resetReactionsSeen: Void = {
        UserDefaults.standard.removeObject(forKey: CompetitionReactionsSeen.storageKey)
        UserDefaults.standard.removeObject(forKey: CompetitionMotionSeen.storageKey)
    }()

    init() {
        _ = Self.resetReactionsSeen
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let hub = LocalCompetitionPublicationHub()
        let server = MultiUserCompetitionFeatureRoundTestLabServer(hub: hub)
        let photos = Fixtures.featureRoundPhotos
        _store = State(initialValue: Store(initialState: MainTabFeature.State()) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    server.publish()
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { _ in server.publish() },
                accept: { _ in server.publish() },
                decline: { _ in server.publish() },
                archive: { _ in server.publish() },
                rematch: { _ in server.publish() },
                reinvite: { server.publish() },
                waitUntil: { _ in },
                stop: { hub.finish() },
                nudge: { _ in Fixtures.labNow },
                setReaction: { server.setReaction($0, $1, $2) },
                loadProfilePhotos: photos.load,
                loadOwnProfilePhoto: photos.own,
                profilePhotoData: photos.data,
                setProfilePhoto: photos.set,
                removeProfilePhoto: photos.remove,
                reportProfilePhoto: photos.report,
                isProfilePhotoReported: photos.isReported
            )
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(Fixtures.labNow)
        })
    }

    var body: some View {
        MainTabView(store: store)
            .accessibilityIdentifier("multiuser.feature-round.root")
    }
}

private final class MultiUserCompetitionFeatureRoundTestLabServer: @unchecked Sendable {
    private let hub: LocalCompetitionPublicationHub
    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var own: [CompetitionReactionKey: CompetitionReactionKind] = [:]

    init(hub: LocalCompetitionPublicationHub) {
        self.hub = hub
    }

    @discardableResult
    func publish() -> LocalCompetitionPublication {
        let (next, own) = lock.withLock { () -> (UInt64, [CompetitionReactionKey: CompetitionReactionKind]) in
            revision += 1
            return (revision, self.own)
        }
        let publication = MultiUserCompetitionTestLabFixtures.featureRoundPublication(
            revision: next,
            ownReactions: own
        )
        hub.publish(publication)
        return publication
    }

    func setReaction(
        _ id: CompetitionID,
        _ target: CompetitionReactionTarget,
        _ kind: CompetitionReactionKind?
    ) -> LocalCompetitionPublication {
        lock.withLock {
            own[CompetitionReactionKey(competitionID: id, target: target)] = kind
        }
        return publish()
    }
}

private struct MultiUserCompetitionVersusTestLabView: View {
    @State private var store: StoreOf<MainTabFeature>
    @AppStorage(CompetitionVersusIntroGate.announcedKey) private var announced = ""

    private static let resetAnnounced: Void = UserDefaults.standard
        .removeObject(forKey: CompetitionVersusIntroGate.announcedKey)

    init() {
        _ = Self.resetAnnounced
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let hub = LocalCompetitionPublicationHub()
        let server = MultiUserCompetitionVersusTestLabServer(hub: hub)
        _store = State(initialValue: Store(initialState: MainTabFeature.State()) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    server.publish()
                    Task {
                        try? await Task.sleep(for: .seconds(12))
                        _ = server.accept(Fixtures.versusID(0x02))
                    }
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { _ in server.publish() },
                accept: { server.accept($0) },
                decline: { _ in server.publish() },
                archive: { _ in server.publish() },
                rematch: { _ in server.publish() },
                reinvite: { server.publish() },
                waitUntil: { _ in },
                stop: { hub.finish() }
            )
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(Fixtures.labNow)
        })
    }

    var body: some View {
        MainTabView(store: store)
            .overlay(alignment: .bottom) {
                if !announced.isEmpty {
                    Text(announced)
                }
            }
    }
}

private final class MultiUserCompetitionVersusTestLabServer: @unchecked Sendable {
    private let hub: LocalCompetitionPublicationHub
    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var accepted: Set<CompetitionID> = []

    init(hub: LocalCompetitionPublicationHub) {
        self.hub = hub
    }

    @discardableResult
    func publish() -> LocalCompetitionPublication {
        let (next, accepted) = lock.withLock { () -> (UInt64, Set<CompetitionID>) in
            revision += 1
            return (revision, self.accepted)
        }
        let publication = MultiUserCompetitionTestLabFixtures.versusPublication(
            revision: next,
            accepted: accepted
        )
        hub.publish(publication)
        return publication
    }

    func accept(_ id: CompetitionID) -> LocalCompetitionPublication {
        lock.withLock { _ = accepted.insert(id) }
        return publish()
    }
}

private struct MultiUserCompetitionReactionsTestLabView: View {
    @State private var store: StoreOf<MainTabFeature>

    private static let resetReactionsSeen: Void = {
        UserDefaults.standard.removeObject(forKey: CompetitionReactionsSeen.storageKey)
        UserDefaults.standard.removeObject(forKey: CompetitionMotionSeen.storageKey)
    }()

    init(source: CompetitionPublicationSource, sleep: Bool = false) {
        _ = Self.resetReactionsSeen
        if sleep { UserDefaults.standard.set(true, forKey: SleepBeta.enabledKey) }
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let hub = LocalCompetitionPublicationHub()
        let server = MultiUserCompetitionReactionsTestLabServer(hub: hub, source: source, sleep: sleep)
        _store = State(initialValue: Store(initialState: MainTabFeature.State()) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    server.publish()
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { trigger in
                    if trigger == .pullToRefresh { server.jordanReactsAgain() }
                    return server.publish()
                },
                accept: { _ in server.publish() },
                decline: { _ in server.publish() },
                archive: { _ in server.publish() },
                rematch: { _ in server.publish() },
                reinvite: { server.publish() },
                waitUntil: { _ in },
                stop: { hub.finish() },
                setReaction: { try await server.setReaction($0, $1, $2) }
            )
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(Fixtures.labNow)
        })
    }

    var body: some View {
        MainTabView(store: store)
            .accessibilityIdentifier("multiuser.reactions.root")
    }
}

private final class MultiUserCompetitionReactionsTestLabServer: @unchecked Sendable {
    private let hub: LocalCompetitionPublicationHub
    private let source: CompetitionPublicationSource
    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var calls: [CompetitionID: Int] = [:]
    private var own: [CompetitionReactionKey: CompetitionReactionKind] = [
        CompetitionReactionKey(
            competitionID: MultiUserCompetitionTestLabFixtures.reactionRileyID,
            target: .day(3)
        ): .huffing,
    ]
    private var jordanReactedAgain = false
    private let sleep: Bool

    init(hub: LocalCompetitionPublicationHub, source: CompetitionPublicationSource, sleep: Bool = false) {
        self.hub = hub
        self.source = source
        self.sleep = sleep
    }

    @discardableResult
    func publish() -> LocalCompetitionPublication {
        let (next, own, again) = lock.withLock {
            () -> (UInt64, [CompetitionReactionKey: CompetitionReactionKind], Bool) in
            revision += 1
            return (revision, self.own, jordanReactedAgain)
        }
        let publication = MultiUserCompetitionTestLabFixtures.reactionsPublication(
            revision: next,
            source: source,
            ownReactions: own,
            jordanReactedAgain: again
        )
        let published = sleep ? MultiUserCompetitionTestLabFixtures.addingSleep(publication) : publication
        hub.publish(published)
        return published
    }

    func jordanReactsAgain() {
        lock.withLock { jordanReactedAgain = true }
    }

    func setReaction(
        _ id: CompetitionID,
        _ target: CompetitionReactionTarget,
        _ kind: CompetitionReactionKind?
    ) async throws -> LocalCompetitionPublication {
        typealias Fixtures = MultiUserCompetitionTestLabFixtures
        let call = lock.withLock { () -> Int in
            calls[id, default: 0] += 1
            return calls[id]!
        }
        switch id {
        case Fixtures.reactionJordanID:
            try await Task.sleep(for: .seconds(3))
        case Fixtures.reactionSamID where call == 1:
            try await Task.sleep(for: .seconds(1))
            throw CompetitionRemoteFailure.operationFailed
        case Fixtures.reactionQuinnID where call == 1:
            throw CompetitionRemoteFailure.forbidden
        default:
            break
        }
        lock.withLock {
            own[CompetitionReactionKey(competitionID: id, target: target)] = kind
        }
        return publish()
    }
}

struct PracticeLabAdvanceDayAction: Equatable {
    let id: UUID
    private let perform: () -> Void

    init(id: UUID = UUID(), perform: @escaping () -> Void) {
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
    @Entry var practiceLabAdvanceDay: PracticeLabAdvanceDayAction?
}

private struct MultiUserCompetitionPracticeTestLabView: View {
    @State private var store: StoreOf<MainTabFeature>
    @State private var accountStore: StoreOf<AccountFeature>
    @State private var advanceDayAction: PracticeLabAdvanceDayAction

    init() {
        let hub = LocalCompetitionPublicationHub()
        let defaults = UserDefaults.standard
        let server = MultiUserCompetitionPracticeTestLabServer(
            hub: hub,
            setup: defaults.bool(forKey: "practiceLabFinished")
                ? .won
                : MultiUserCompetitionPracticeTestLabServer.Setup(
                    rawValue: defaults.string(forKey: "practiceLab") ?? ""
                ) ?? .empty,
            failedStarts: defaults.integer(forKey: "practiceLabFailStarts"),
            failedEnds: defaults.integer(forKey: "practiceLabFailEnds"),
            startsAtDayOne: defaults.bool(forKey: "practiceLabWeek")
        )
        let asksNotifications = defaults.bool(forKey: "practiceLabNotifications")
        var state = MainTabFeature.State()
        state.competition.ownProfile = AuthenticatedProfile(
            id: MultiUserCompetitionTestLabFixtures.ownProfileID,
            displayName: "Beta Alice"
        )
        _store = State(initialValue: Store(initialState: state) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = CompetitionClient(
                start: {
                    let stream = hub.stream()
                    server.publish()
                    return stream
                },
                updates: { hub.stream() },
                reconcileAll: { _ in server.publish() },
                accept: { _ in server.publish() },
                decline: { _ in server.publish() },
                archive: { _ in server.publish() },
                rematch: { _ in server.publish() },
                reinvite: { server.publish() },
                delete: { await server.delete($0) },
                loadNotificationAuthorizationState: {
                    asksNotifications ? .notDetermined : nil
                },
                waitUntil: { _ in },
                stop: { hub.finish() },
                loadBlockedProfiles: { [] },
                getFriendSettings: {
                    FriendSettings(username: "beta_alice", showInSearch: true, challengePolicy: .friendsAndLink)
                },
                loadChallengeLinkCode: {
                    CompetitionChallengeLinkCode(rawValue: MultiUserCompetitionTestLabFixtures.ownLinkCode)!
                },
                startPractice: { await server.start($0) }
            )
            $0.competitionInviteLinkClient.makeChallengeLink = {
                URL(string: "https://invites.ui.healthcomp.test/c/\($0.rawValue)")
            }
            $0.competitionClient.readTodayActivity = {
                try ActivitySnapshot(
                    moveMode: .activeEnergyKilocalories,
                    standMode: .standHours,
                    move: ActivityRingReading(value: 384, goal: 500),
                    exercise: ActivityRingReading(value: 24, goal: 30),
                    standOrRoll: ActivityRingReading(value: 7, goal: 12),
                    pauseState: .running
                )
            }
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = asksNotifications
                ? PermissionOnboardingClient(
                    requestHealthAccess: {},
                    deferNotifications: {},
                    healthAccess: { .requested },
                    notificationsDeferred: { false }
                )
                : .inert
            $0.date = .constant(MultiUserCompetitionTestLabFixtures.labNow)
        })
        _accountStore = State(initialValue: Store(
            initialState: AccountFeature.State(mode: .authenticated, displayName: "Beta Alice")
        ) {
            AccountFeature()
        } withDependencies: {
            $0.authenticationClient = .testValue
        })
        _advanceDayAction = State(initialValue: PracticeLabAdvanceDayAction {
            server.advanceDay()
        })
    }

    var body: some View {
        AuthenticatedRootView(mainStore: store, accountStore: accountStore)
            .environment(\.practiceLabAdvanceDay, advanceDayAction)
            .accessibilityIdentifier("multiuser.practice.root")
    }
}

private final class MultiUserCompetitionPracticeTestLabServer: @unchecked Sendable {
    enum Setup: String {
        case empty = ""
        case startsScheduled = "starts-scheduled"
        case afterRecords = "after-records"
        case scheduled
        case tallying
        case won
        case lost
        case tied
        case withLiveMatch = "with-live-match"
        case withScheduledMatch = "with-scheduled-match"
        case challengeArrives = "challenge-arrives"
    }

    private typealias Fixtures = MultiUserCompetitionTestLabFixtures
    private let hub: LocalCompetitionPublicationHub
    private let setup: Setup
    private let startsAtDayOne: Bool
    private var others: [LocalCompetitionPresentation]
    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var practice: LocalCompetitionPresentation?
    private var failedStarts: Int
    private var failedEnds: Int
    private var rejected: CompetitionID?
    private var currentEvaluatedAt: Date = Fixtures.labNow

    init(
        hub: LocalCompetitionPublicationHub,
        setup: Setup,
        failedStarts: Int,
        failedEnds: Int,
        startsAtDayOne: Bool = false
    ) {
        self.hub = hub
        self.setup = setup
        self.startsAtDayOne = startsAtDayOne
        self.failedStarts = failedStarts
        self.failedEnds = failedEnds
        let real = Fixtures.publication(archivedIDs: [Fixtures.archivedID]).dashboard.competitions
        let otherIDs: Set<CompetitionID> = switch setup {
        case .afterRecords: [Fixtures.archivedID]
        case .withLiveMatch: [Fixtures.activeID]
        default: []
        }
        others = setup == .withScheduledMatch
            ? [Fixtures.scheduledTomorrowPresentation()]
            : real.filter { otherIDs.contains($0.id) }
        practice = switch setup {
        case .empty, .startsScheduled, .afterRecords, .challengeArrives: nil
        case .scheduled: Fixtures.practiceScheduledPresentation()
        case .tallying: Fixtures.practiceTallyingPresentation()
        case .won: Fixtures.practiceResultPresentation(.win)
        case .lost: Fixtures.practiceResultPresentation(.loss)
        case .tied: Fixtures.practiceResultPresentation(.tie)
        case .withLiveMatch, .withScheduledMatch: Fixtures.practicePresentation()
        }
        if setup == .challengeArrives {
            let arriving = real.filter { $0.id == Fixtures.pendingID }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard let self else { return }
                lock.withLock { others = arriving }
                publish()
            }
        }
    }

    @discardableResult
    func publish() -> LocalCompetitionPublication {
        let (next, competitions, issues, now) = lock.withLock {
            () -> (UInt64, [LocalCompetitionPresentation], [LocalCompetitionClientIssue], Date) in
            revision += 1
            return (
                revision,
                ([practice].compactMap { $0 } + others).sorted {
                    $0.id.rawValue.uuidString < $1.id.rawValue.uuidString
                },
                rejected.map { [.commandRejected($0)] } ?? [],
                currentEvaluatedAt
            )
        }
        let publication = LocalCompetitionPublication(
            publicationRevision: next,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: [],
                issues: issues,
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: now,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
        hub.publish(publication)
        return publication
    }

    func start(_ target: PracticeStartTarget) async -> LocalCompetitionPublication {
        try? await Task.sleep(for: .milliseconds(80))
        lock.withLock {
            if failedStarts > 0 {
                failedStarts -= 1
                rejected = PracticeMatch.startCommandID
            } else {
                rejected = nil
                let name: String
                switch target {
                case let .bot(difficulty, _):
                    name = PracticeMatch.opponentDisplayName(for: difficulty)
                case let .shadow(rival, _):
                    name = rival.shadowDisplayName
                }
                var created: LocalCompetitionPresentation
                if setup == .startsScheduled {
                    currentEvaluatedAt = Fixtures.labNow
                    created = Fixtures.practiceScheduledPresentation(opponentName: name)
                } else if startsAtDayOne {
                    currentEvaluatedAt = Fixtures.practiceWeekDate(day: 1)
                    created = Fixtures.practiceWeekPresentation(day: 1, opponentName: name)
                } else {
                    currentEvaluatedAt = Fixtures.labNow
                    created = Fixtures.practicePresentation(opponentName: name)
                }
                created.metrics = target.metrics
                practice = created
            }
        }
        return publish()
    }

    func advanceDay() {
        let shouldPublish = lock.withLock { () -> Bool in
            guard let current = practice else { return false }
            let currentDay: Int
            switch current.lifecycle {
            case let .active(dayOrdinal):
                currentDay = dayOrdinal
            case .endsToday:
                currentDay = 7
            default:
                return false
            }
            let name = current.opponentDisplayName
            let metrics = current.metrics
            var next: LocalCompetitionPresentation
            if currentDay < 7 {
                let nextDay = currentDay + 1
                currentEvaluatedAt = Fixtures.practiceWeekDate(day: nextDay)
                next = Fixtures.practiceWeekPresentation(day: nextDay, opponentName: name)
            } else {
                currentEvaluatedAt = Fixtures.practiceWeekCompletedDate
                next = Fixtures.practiceWeekResultPresentation(opponentName: name)
            }
            next.metrics = metrics
            practice = next
            return true
        }
        if shouldPublish {
            publish()
        }
    }

    func delete(_ id: CompetitionID) async -> LocalCompetitionPublication {
        try? await Task.sleep(for: .milliseconds(80))
        lock.withLock {
            if failedEnds > 0 {
                failedEnds -= 1
                rejected = id
            } else {
                rejected = nil
                if practice?.id == id {
                    practice = nil
                    currentEvaluatedAt = Fixtures.labNow
                }
            }
        }
        return publish()
    }
}

private struct MultiUserCompetitionChallengeLinkTestLabView: View {
    @State private var status: CompetitionFeature.ChallengeSheetStatus = .ready
    @State private var isPresented = true

    var body: some View {
        Color.clear
            .sheet(isPresented: $isPresented) {
                ChallengeFromLinkView(
                    link: MainTabFeature.ChallengeFromLink(
                        sequence: 1,
                        code: CompetitionChallengeLinkCode(
                            rawValue: MultiUserCompetitionTestLabFixtures.samLinkCode
                        )!,
                        status: .ready(displayName: "Maya")
                    ),
                    ownName: "Alice",
                    status: status,
                    send: { status = .creating },
                    retry: {},
                    openCompetition: { _ in isPresented = false },
                    close: { isPresented = false }
                )
            }
            .accessibilityIdentifier("multiuser.challenge-link.root")
    }
}

private struct MultiUserCompetitionAccountTestLabView: View {
    @State private var openedURL: URL?
    @State private var challengeURL = URL(string: "https://invites.ui.healthcomp.test/c/Xb3kP9qL2mN8vR4tY6wZ1a")
    @State private var muted = [
        AccountMutedPerson(
            id: RemoteCompetitionOpponentIdentity.identity(
                for: MultiUserCompetitionTestLabFixtures.hermesProfileID
            ),
            name: "Hermes"
        ),
    ]
    @State private var blocked = [
        AuthenticatedProfile(
            id: UUID(uuidString: "a1000000-0000-4000-8000-0000000000b1")!,
            displayName: "Alex"
        ),
    ]
    @State private var photoServer = ProfilePhotoTestLabServer(
        ownProfileID: MultiUserCompetitionTestLabFixtures.ownProfileID,
        photos: [
            MultiUserCompetitionTestLabFixtures.hermesProfileID:
                ProfilePhotoTestLabServer.fixtureJPEG(red: 0.25, green: 0.45, blue: 0.7),
            UUID(uuidString: "a1000000-0000-4000-8000-0000000000b1")!:
                ProfilePhotoTestLabServer.fixtureJPEG(red: 0.3, green: 0.6, blue: 0.35),
        ],
        hidden: [UUID(uuidString: "a1000000-0000-4000-8000-0000000000b1")!]
    )
    @State private var photos = ProfilePhotoImages(ownID: MultiUserCompetitionTestLabFixtures.ownProfileID)
    @State private var photoStatus = CompetitionFeature.OwnPhotoState.Status.idle
    let store: StoreOf<AccountFeature>
    let hasPendingChallenge: Bool

    init(
        mode: AccountFeature.State.Mode = .authenticated,
        hasPendingChallenge: Bool = false
    ) {
        self.hasPendingChallenge = hasPendingChallenge
        self.store = Store(
            initialState: AccountFeature.State(
                mode: mode,
                displayName: "Beta Alice"
            )
        ) {
            AccountFeature()
            Reduce<AccountFeature.State, AccountFeature.Action> { _, action in
                if case .delegate(.deleteAccountRequested) = action {
                    return .send(.operationFailed(.operationFailed))
                }
                return .none
            }
        } withDependencies: {
            $0.authenticationClient = .testValue
        }
    }

    var body: some View {
        NavigationStack {
            if store.mode == .signedOut {
                AccountView(store: store, hasPendingChallenge: hasPendingChallenge)
            } else {
                AccountSettingsView(
                    store: store,
                    notifications: AccountNotificationSettings(
                        authorization: .denied,
                        isRequestInFlight: false,
                        request: {},
                        mutedPeople: muted,
                        unmute: { id in muted.removeAll { $0.id == id } },
                        liveActivitiesEnabled: false
                    ),
                    health: AccountHealthSettings(
                        access: .requested,
                        isReadFailing: false,
                        connect: {}
                    ),
                    liveMatchCount: 2,
                    challengeLink: AccountChallengeLink(
                        url: challengeURL,
                        failed: false,
                        load: {},
                        isResetting: false,
                        resetFailed: false,
                        reset: {
                            challengeURL = URL(string: "https://invites.ui.healthcomp.test/c/Qm7tR2vX9pL4kN8wB3cY6z")
                        }
                    ),
                    blockedPeople: AccountBlockedPeople(
                        people: blocked,
                        unblocking: [],
                        unblockFailed: nil,
                        load: {},
                        unblock: { id in blocked.removeAll { $0.id == id } }
                    ),
                    profilePhoto: AccountProfilePhoto(
                        status: photoStatus,
                        removedByReview: false,
                        load: loadPhotos,
                        save: savePhoto,
                        remove: removePhoto,
                        cropClosed: { if photoStatus == .saveFailed { photoStatus = .idle } }
                    )
                )
            }
        }
        .environment(\.profilePhotos, photos)
        .environment(\.openURL, OpenURLAction { url in
            openedURL = url
            return .handled
        })
        .safeAreaInset(edge: .bottom) {
            if let openedURL {
                Text(openedURL.absoluteString)
            }
        }
        .accessibilityIdentifier("multiuser.account.root")
    }

    private func loadPhotos() {
        let server = photoServer
        let owners = [MultiUserCompetitionTestLabFixtures.ownProfileID, MultiUserCompetitionTestLabFixtures.hermesProfileID]
            + blocked.map(\.id)
        Task { @MainActor in
            guard let visible = try? await server.load(owners) else { return }
            for reference in visible {
                if let data = try? await server.data(reference),
                   let photo = ProfilePhoto(jpeg: data, version: reference.version) {
                    photos.photos[reference.ownerProfileID] = photo
                }
            }
        }
    }

    private func savePhoto(_ jpeg: Data) {
        let server = photoServer
        photoStatus = .saving
        Task { @MainActor in
            guard let reference = try? await server.set(jpeg),
                  let photo = ProfilePhoto(jpeg: jpeg, version: reference.version)
            else {
                photoStatus = .saveFailed
                return
            }
            photos.photos[MultiUserCompetitionTestLabFixtures.ownProfileID] = photo
            photoStatus = .idle
        }
    }

    private func removePhoto() {
        let server = photoServer
        photoStatus = .removing
        Task { @MainActor in
            try? await server.remove()
            photos.photos[MultiUserCompetitionTestLabFixtures.ownProfileID] = nil
            photoStatus = .idle
        }
    }
}

enum MultiUserCompetitionTestLabFixtures {
    static let scheduledID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!
    )
    static let activeID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!
    )
    static let completedID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000003")!
    )
    static let archivedID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000004")!
    )
    static let pendingID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000005")!
    )
    static let secondActiveID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000006")!
    )
    static let expiredID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000007")!
    )
    static let ownProfileID = UUID(
        uuidString: "a1000000-0000-4000-8000-000000000099"
    )!
    static let hermesProfileID = UUID(
        uuidString: "a1000000-0000-4000-8000-0000000000c1"
    )!
    @MainActor static let judgesPhotos = ProfilePhotoTestLabServer(
        ownProfileID: ownProfileID,
        photos: [
            ownProfileID: ProfilePhotoTestLabServer.illustratedPortrait(0),
            UUID(uuidString: "c3000000-0000-4000-8000-000000000001")!: ProfilePhotoTestLabServer.illustratedPortrait(1),
            UUID(uuidString: "c3000000-0000-4000-8000-000000000009")!: ProfilePhotoTestLabServer.illustratedPortrait(2),
            UUID(uuidString: "c3000000-0000-4000-8000-00000000000c")!: ProfilePhotoTestLabServer.illustratedPortrait(3),
        ]
    )
    static let featureRoundPhotos = ProfilePhotoTestLabServer(
        ownProfileID: ownProfileID,
        photos: [
            UUID(uuidString: "c4000000-0000-4000-8000-000000000001")!:
                ProfilePhotoTestLabServer.fixtureJPEG(red: 0.25, green: 0.45, blue: 0.7),
            UUID(uuidString: "c4000000-0000-4000-8000-000000000003")!:
                ProfilePhotoTestLabServer.fixtureJPEG(red: 0.6, green: 0.3, blue: 0.5),
        ],
        reported: [UUID(uuidString: "c4000000-0000-4000-8000-000000000003")!]
    )
    static let expiredRecipientID = UUID(
        uuidString: "A1000000-0000-4000-8000-000000000008"
    )!
    static let jordanPastID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-000000000009")!
    )
    static let caseyID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-00000000000A")!
    )
    static let longNameID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-00000000000D")!
    )
    static let longName = "Maximiliana Alexandrovna Featherstonehaugh-Montgomery Wellington"
    static let nudgeJordanID = nudgeID(1)
    static let nudgeRileyID = nudgeID(2)
    static let nudgeSamID = nudgeID(3)
    static let nudgeCaseyID = nudgeID(4)
    static let nudgeMorganID = nudgeID(5)
    static let nudgeAveryID = nudgeID(6)
    static let nudgeQuinnID = nudgeID(7)
    static let nudgePriyaID = nudgeID(8)
    static let nudgeLongNameID = nudgeID(9)
    static let nudgeKenjiID = nudgeID(10)
    static func addingSleep(_ publication: LocalCompetitionPublication) -> LocalCompetitionPublication {
        let opponentID = UUID(uuidString: "00000000-0000-4000-8000-00000000BEEF")!
        func match(_ id: CompetitionID, own: [Int], theirs: [Int]) -> CompetitionSleepMatch {
            CompetitionSleepMatch(
                competitionID: id.rawValue,
                nights: own.enumerated().map {
                    CompetitionSleepNight(profileID: ownProfileID, dayOrdinal: $0.offset + 1, basisPoints: $0.element)
                } + theirs.enumerated().map {
                    CompetitionSleepNight(profileID: opponentID, dayOrdinal: $0.offset + 1, basisPoints: $0.element)
                }
            )
        }
        func reading(_ night: Int, asleep: Double, awake: Double, onset: Double, source: SleepSource) -> CompetitionSleepReading {
            let usual = 310.0
            let duration = SleepScore.durationPoints(minutesAsleep: asleep)
            let bedtime = SleepScore.bedtimePoints(onsetMinutes: onset, usualOnsetMinutes: usual)
            let interruptions = SleepScore.interruptionPoints(awakeMinutes: awake)
            return CompetitionSleepReading(
                night: SleepNight(
                    minutesAsleep: asleep, awakeMinutes: awake, onsetMinutes: onset, source: source,
                    durationPoints: duration, bedtimePoints: bedtime, interruptionPoints: interruptions,
                    basisPoints: Int(((duration + bedtime + interruptions) * 100).rounded())
                ),
                windowStart: evaluatedAt.addingTimeInterval(-7 * 3_600 - Double(3 - night) * 86_400),
                usualOnsetMinutes: usual,
                readAt: evaluatedAt
            )
        }
        let readings: [Int: CompetitionSleepReading] = [
            1: reading(1, asleep: 438, awake: 12, onset: 305, source: .oura),
            2: reading(2, asleep: 492, awake: 8, onset: 320, source: .oura),
            3: reading(3, asleep: 365, awake: 34, onset: 400, source: .watch),
        ]
        let own = (1...3).map { readings[$0]!.night.basisPoints }
        let competitions = publication.dashboard.competitions.map { item -> LocalCompetitionPresentation in
            switch item.id {
            case reactionJordanID:
                item.addingSleep(
                    match(item.id, own: own, theirs: [8_500, 9_200]),
                    viewer: ownProfileID, readings: readings
                )
            case reactionRileyID:
                item.addingSleep(
                    match(item.id, own: [9_000, 8_800, 10_000, 7_500, 9_400, 8_000, 9_600],
                          theirs: [10_000, 9_500, 9_000, 9_800, 10_000, 9_100, 9_900]),
                    viewer: ownProfileID
                )
            default:
                item
            }
        }
        let dashboard = publication.dashboard
        var next = LocalCompetitionDashboard(
            competitions: competitions,
            awards: dashboard.awards,
            issues: dashboard.issues,
            hiddenTerminalCompetitionCount: dashboard.hiddenTerminalCompetitionCount
        )
        next.groupMatches = dashboard.groupMatches
        return LocalCompetitionPublication(
            publicationRevision: publication.publicationRevision,
            dashboard: next,
            evaluatedAt: publication.evaluatedAt,
            timeZoneIdentifier: publication.timeZoneIdentifier,
            source: publication.source
        )
    }

    static let reactionJordanID = reactionID(1)
    static let reactionSamID = reactionID(2)
    static let reactionMorganID = reactionID(3)
    static let reactionCaseyID = reactionID(4)
    static let reactionFormerLiveID = reactionID(5)
    static let reactionLongNameID = reactionID(6)
    static let reactionRileyID = reactionID(7)
    static let reactionQuinnID = reactionID(8)
    static let reactionFormerResultID = reactionID(9)
    static let incomingID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-00000000000B")!
    )
    static let incomingChallenge = presentation(
        id: incomingID,
        opponentName: "Alex",
        lifecycle: .pending(
            direction: .incoming,
            createdAt: labNow,
            expiresAt: labNow.addingTimeInterval(20 * 60 * 60)
        ),
        userPoints: 0,
        opponentPoints: 0,
        days: [],
        currentDayOrdinal: nil,
        terminal: nil
    )
    static let blockAlexID = blockID(1)
    static let blockSamID = blockID(2)
    static let blockLongNameID = blockID(3)
    static let blockPriyaID = blockID(4)
    static let blockJordanID = blockID(5)
    static let blockClaimID = pendingID
    static let blockedMorgan = AuthenticatedProfile(
        id: UUID(uuidString: "c1000000-0000-4000-8000-0000000000b4")!,
        displayName: "Morgan"
    )

    static func blockSender(_ id: CompetitionID) -> AuthenticatedProfile? {
        func profile(_ suffix: String, _ name: String) -> AuthenticatedProfile {
            AuthenticatedProfile(
                id: UUID(uuidString: "c1000000-0000-4000-8000-0000000000\(suffix)")!,
                displayName: name
            )
        }
        switch id {
        case blockAlexID: return profile("b1", "Alex")
        case blockSamID: return profile("b2", "Sam")
        case blockLongNameID: return profile("b3", "Alexandria Montgomery-Featherstonehaugh")
        case blockClaimID: return claimPreview.sender
        default: return nil
        }
    }

    private static func blockID(_ n: Int) -> CompetitionID {
        CompetitionID(UUID(uuidString: String(format: "C1000000-0000-4000-8000-%012d", n))!)
    }

    static func blockPublication(
        revision: UInt64,
        closed: Set<CompetitionID>,
        rejected: Set<CompetitionID>
    ) -> LocalCompetitionPublication {
        func pending(
            _ id: CompetitionID,
            _ name: String,
            _ direction: InvitationDirection,
            sentAgo hours: Double
        ) -> LocalCompetitionPresentation {
            presentation(
                id: id,
                opponentName: name,
                lifecycle: .pending(
                    direction: direction,
                    createdAt: labNow.addingTimeInterval(-hours * 3_600),
                    expiresAt: labNow.addingTimeInterval((24 - hours) * 3_600)
                ),
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                terminal: nil
            )
        }
        let incoming = [
            pending(blockAlexID, "Alex", .incoming, sentAgo: 1),
            pending(blockSamID, "Sam", .incoming, sentAgo: 2),
            pending(blockLongNameID, "Alexandria Montgomery-Featherstonehaugh", .incoming, sentAgo: 3),
            pending(blockClaimID, "Naren", .incoming, sentAgo: 4),
        ].filter { !closed.contains($0.id) }
        let competitions = incoming + [
            pending(blockPriyaID, "Priya", .outgoing, sentAgo: 5),
            presentation(
                id: blockJordanID,
                opponentName: "Jordan",
                lifecycle: .active(dayOrdinal: 3),
                userPoints: 1_450,
                opponentPoints: 1_440,
                days: activeDays(),
                currentDayOrdinal: 3,
                terminal: nil
            ),
        ]
        return LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: [],
                issues: rejected
                    .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
                    .map { .commandRejected($0) },
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
    }

    static var challengeFriendPublication: LocalCompetitionPublication {
        let base = friendsPublication
        let toPriya = presentation(
            id: CompetitionID(UUID(uuidString: "D2000000-0000-4000-8000-000000000004")!),
            opponentName: "Priya Shah",
            lifecycle: .pending(
                direction: .outgoing,
                createdAt: labNow.addingTimeInterval(-3_600),
                expiresAt: labNow.addingTimeInterval(20 * 3_600)
            ),
            userPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            terminal: nil,
            opponentIdentity: "remote-profile:v1:d1000000-0000-4000-8000-0000000000a2"
        )
        return LocalCompetitionPublication(
            publicationRevision: base.publicationRevision,
            dashboard: LocalCompetitionDashboard(
                competitions: base.dashboard.competitions + [toPriya],
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: base.evaluatedAt,
            timeZoneIdentifier: base.timeZoneIdentifier,
            source: .remoteParticipants
        )
    }

    static var friendsPublication: LocalCompetitionPublication {
        func identity(_ byte: UInt8) -> String {
            "remote-profile:v1:" + String(format: "d1000000-0000-4000-8000-0000000000%02x", byte)
        }
        func id(_ n: Int) -> CompetitionID {
            CompetitionID(UUID(uuidString: String(format: "D2000000-0000-4000-8000-%012d", n))!)
        }
        let completedAt = labNow.addingTimeInterval(-3 * 86_400)
        let competitions = [
            presentation(
                id: id(1),
                opponentName: "Maya Chen",
                lifecycle: .active(dayOrdinal: 3),
                userPoints: 412,
                opponentPoints: 388,
                days: activeDays(),
                currentDayOrdinal: 3,
                terminal: nil,
                opponentIdentity: identity(0xb1)
            ),
            presentation(
                id: id(2),
                opponentName: "Sam Okafor",
                lifecycle: .scheduled,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                terminal: nil,
                startDay: 20,
                opponentIdentity: identity(0xb2)
            ),
            presentation(
                id: id(3),
                opponentName: "Dev Patel",
                lifecycle: .completed(
                    outcome: .win,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                ),
                userPoints: 3_050,
                opponentPoints: 2_900,
                days: completedDays(
                    startDay: 3,
                    owner: [440, 430, 410, 460, 420, 450, 440],
                    opponent: [370, 415, 340, 445, 390, 520, 420]
                ),
                currentDayOrdinal: nil,
                terminal: LocalCompetitionTerminalPresentation(
                    userPoints: 3_050,
                    opponentPoints: 2_900,
                    outcome: .win,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                ),
                startDay: 3,
                opponentIdentity: identity(0xb3)
            ),
        ]
        return LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: labNow,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
    }

    static let samLinkCode = "SamSamSamSamSamSamSam1"
    static let ownLinkCode = "OwnOwnOwnOwnOwnOwnOwn1"
    static let labNow = Date(timeIntervalSince1970: 1_786_867_200)
    static let claimPreview = CompetitionInvitePreview(
        competitionID: pendingID.rawValue,
        state: .pending,
        sender: AuthenticatedProfile(id: expiredRecipientID, displayName: "Naren"),
        timeZoneIdentifier: "America/Los_Angeles",
        expiresAt: labNow.addingTimeInterval(20 * 60 * 60)
    )

    static func publication(
        archivedIDs: Set<CompetitionID>,
        ownReactions: [CompetitionReactionKey: CompetitionReactionKind] = [:]
    ) -> LocalCompetitionPublication {
        let completedAt = Date(timeIntervalSince1970: 1_787_212_800)
        let scheduled = presentation(
            id: scheduledID,
            opponentName: "Priya",
            lifecycle: .scheduled,
            userPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            terminal: nil
        )
        let active = presentation(
            id: activeID,
            opponentName: "Jordan",
            lifecycle: .active(dayOrdinal: 3),
            userPoints: 1_450,
            opponentPoints: 1_440,
            days: activeDays(),
            currentDayOrdinal: 3,
            terminal: nil,
            refreshedAt: evaluatedAt.addingTimeInterval(-600),
            opponentUpdatedAt: evaluatedAt.addingTimeInterval(-3_600)
        )
        let secondActive = presentation(
            id: secondActiveID,
            opponentName: "Riley",
            lifecycle: .active(dayOrdinal: 2),
            userPoints: 1_020,
            opponentPoints: 990,
            days: activeDays(startDay: 14, currentDay: 2),
            currentDayOrdinal: 2,
            terminal: nil,
            startDay: 14,
            opponentUpdatedAt: evaluatedAt.addingTimeInterval(-46_800)
        )
        let expired = presentation(
            id: expiredID,
            opponentName: "Taylor",
            lifecycle: .expired(
                at: evaluatedAt.addingTimeInterval(-2 * 60 * 60),
                direction: .outgoing
            ),
            userPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            terminal: nil,
            opponentIdentity: RemoteCompetitionOpponentIdentity.identity(
                for: expiredRecipientID
            )
        )
        let completedTerminal = LocalCompetitionTerminalPresentation(
            userPoints: 3_520,
            opponentPoints: 3_410,
            outcome: .win,
            basis: .stableAcrossPostBoundaryReads,
            completedAt: completedAt
        )
        let completedLifecycle: LocalCompetitionLifecyclePresentation =
            archivedIDs.contains(completedID)
                ? .archived(
                    outcome: .win,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt,
                    archivedAt: completedAt.addingTimeInterval(86_400)
                )
                : .completed(
                    outcome: .win,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                )
        let completed = presentation(
            id: completedID,
            opponentName: "Former competitor",
            lifecycle: completedLifecycle,
            userPoints: 3_520,
            opponentPoints: 3_410,
            days: [],
            currentDayOrdinal: nil,
            terminal: completedTerminal
        )
        let archivedTerminal = LocalCompetitionTerminalPresentation(
            userPoints: 3_000,
            opponentPoints: 3_000,
            outcome: .tie,
            basis: .bestAvailable,
            completedAt: completedAt.addingTimeInterval(-604_800)
        )
        let archived = presentation(
            id: archivedID,
            opponentName: "Morgan",
            lifecycle: .archived(
                outcome: .tie,
                basis: .bestAvailable,
                completedAt: archivedTerminal.completedAt,
                archivedAt: archivedTerminal.completedAt
                    .addingTimeInterval(86_400)
            ),
            userPoints: 3_000,
            opponentPoints: 3_000,
            days: [],
            currentDayOrdinal: nil,
            terminal: archivedTerminal
        )
        let pending = presentation(
            id: pendingID,
            opponentName: "Sam",
            lifecycle: .pending(
                direction: .outgoing,
                createdAt: Date(timeIntervalSince1970: 1_786_867_200),
                expiresAt: Date(timeIntervalSince1970: 1_786_867_200 + 86_400)
            ),
            userPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            terminal: nil
        )
        let jordanPastCompletedAt = Date(timeIntervalSince1970: 1_786_302_000)
        let jordanPast = presentation(
            id: jordanPastID,
            opponentName: "Jordan",
            lifecycle: .archived(
                outcome: .loss,
                basis: .stableAcrossPostBoundaryReads,
                completedAt: jordanPastCompletedAt,
                archivedAt: jordanPastCompletedAt.addingTimeInterval(86_400)
            ),
            userPoints: 3_050,
            opponentPoints: 3_210,
            days: [],
            currentDayOrdinal: nil,
            terminal: LocalCompetitionTerminalPresentation(
                userPoints: 3_050,
                opponentPoints: 3_210,
                outcome: .loss,
                basis: .stableAcrossPostBoundaryReads,
                completedAt: jordanPastCompletedAt
            ),
            startDay: 1,
            opponentIdentity: active.opponentIdentity
        )
        let caseyTerminal = LocalCompetitionTerminalPresentation(
            userPoints: 2_692,
            opponentPoints: 2_800,
            outcome: .loss,
            basis: .stableAcrossPostBoundaryReads,
            completedAt: completedAt
        )
        let casey = presentation(
            id: caseyID,
            opponentName: "Casey",
            lifecycle: .completed(
                outcome: .loss,
                basis: .stableAcrossPostBoundaryReads,
                completedAt: completedAt
            ),
            userPoints: 2_692,
            opponentPoints: 2_800,
            days: completedDays(),
            currentDayOrdinal: nil,
            terminal: caseyTerminal
        )
        let longNameCompletedAt = completedAt.addingTimeInterval(-604_800)
        let longNameTerminal = LocalCompetitionTerminalPresentation(
            userPoints: 2_104.30,
            opponentPoints: 2_104,
            outcome: .win,
            basis: .stableAcrossPostBoundaryReads,
            completedAt: longNameCompletedAt
        )
        let longNamed = presentation(
            id: longNameID,
            opponentName: longName,
            lifecycle: .archived(
                outcome: .win,
                basis: .stableAcrossPostBoundaryReads,
                completedAt: longNameCompletedAt,
                archivedAt: longNameCompletedAt.addingTimeInterval(86_400)
            ),
            userPoints: 2_104.30,
            opponentPoints: 2_104,
            days: completedDays(
                startDay: 6,
                owner: [300, 300, 300, 330.3, 290, 290, 294],
                opponent: [330, 330, 330, 300, 300, 260, 254]
            ),
            currentDayOrdinal: nil,
            terminal: longNameTerminal,
            startDay: 6
        )
        func reactions(
            _ id: CompetitionID,
            received: CompetitionReaction
        ) -> [CompetitionReaction] {
            let own = ownReactions.filter { $0.key.competitionID == id }.map {
                CompetitionReaction(
                    target: $0.key.target,
                    kind: $0.value,
                    isFromYou: true,
                    updatedAt: evaluatedAt
                )
            }
            return ([received] + own).sorted { $0.updatedAt > $1.updatedAt }
        }
        var jordan = active
        jordan.reactions = reactions(activeID, received: CompetitionReaction(
            target: .day(2), kind: .huffing, isFromYou: false,
            updatedAt: evaluatedAt.addingTimeInterval(-1_800)
        ))
        var morgan = archived
        morgan.reactions = reactions(archivedID, received: CompetitionReaction(
            target: .result, kind: .clap, isFromYou: false,
            updatedAt: evaluatedAt.addingTimeInterval(-3_600)
        ))
        var former = completed
        former.reactions = reactions(completedID, received: CompetitionReaction(
            target: .result, kind: .salute, isFromYou: false,
            updatedAt: evaluatedAt.addingTimeInterval(-7_200)
        ))
        let competitions = [
            scheduled, jordan, former, morgan, pending, secondActive, expired,
            jordanPast, casey, longNamed,
        ]
        let awards = [
            LocalCompetitionAward(
                id: "remote-ui-lab:completed:victory",
                competitionID: completedID,
                awardedAt: completedAt,
                friendDisplayName: "Former competitor",
                opponentIdentity: completed.opponentIdentity
            ),
        ]
        return LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: awards,
                issues: [.competitionFailures([secondActiveID])],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
    }

    private static func nudgeID(_ n: Int) -> CompetitionID {
        CompetitionID(UUID(uuidString: String(format: "B1000000-0000-4000-8000-%012d", n))!)
    }

    static func nudgePublication(
        revision: UInt64,
        source: CompetitionPublicationSource
    ) -> LocalCompetitionPublication {
        let hour: TimeInterval = 3_600
        func live(
            _ id: CompetitionID,
            _ name: String,
            day: Int,
            updatedAgo: TimeInterval?,
            zone: String = "America/Los_Angeles"
        ) -> LocalCompetitionPresentation {
            let startDay = 17 - day
            return presentation(
                id: id,
                opponentName: name,
                lifecycle: day == 7 ? .endsToday : .active(dayOrdinal: day),
                userPoints: 1_020,
                opponentPoints: updatedAgo == nil ? 0 : 990,
                days: activeDays(
                    startDay: startDay,
                    currentDay: day,
                    zone: zone,
                    opponentUploaded: updatedAgo != nil
                ),
                currentDayOrdinal: day,
                terminal: nil,
                startDay: startDay,
                opponentUpdatedAt: updatedAgo.map { evaluatedAt.addingTimeInterval(-$0) },
                zone: zone
            )
        }
        func tallying(
            _ id: CompetitionID,
            _ name: String,
            _ attention: LocalCompetitionTallyAttention
        ) -> LocalCompetitionPresentation {
            presentation(
                id: id,
                opponentName: name,
                lifecycle: .tallying(startedAt: evaluatedAt.addingTimeInterval(-17 * hour)),
                userPoints: 3_400,
                opponentPoints: 3_345,
                days: activeDays(startDay: 9, currentDay: 7),
                currentDayOrdinal: nil,
                terminal: nil,
                startDay: 9,
                opponentUpdatedAt: evaluatedAt.addingTimeInterval(-20 * hour),
                tally: LocalCompetitionTallyPresentation(
                    attention: attention,
                    consecutiveStableCompleteReads: 0,
                    stabilityStart: nil,
                    bestAvailableDeadline: evaluatedAt.addingTimeInterval(31 * hour)
                )
            )
        }
        let competitions = [
            live(nudgeJordanID, "Jordan", day: 3, updatedAgo: 1 * hour),
            live(nudgeRileyID, "Riley", day: 2, updatedAgo: 13 * hour),
            live(nudgeSamID, "Sam", day: 2, updatedAgo: nil),
            live(nudgeCaseyID, "Casey", day: 7, updatedAgo: 20 * hour),
            tallying(nudgeMorganID, "Morgan", .awaitingOpponentCheck),
            tallying(nudgeAveryID, "Avery", .opponentPlanUnavailable),
            tallying(nudgeQuinnID, "Quinn", .awaitingStability),
            presentation(
                id: nudgePriyaID,
                opponentName: "Priya",
                lifecycle: .scheduled,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                terminal: nil,
                startDay: 18
            ),
            live(
                nudgeLongNameID,
                "Alexandria Montgomery-Featherstonehaugh",
                day: 2,
                updatedAgo: 15 * hour
            ),
            live(nudgeKenjiID, "Kenji", day: 2, updatedAgo: 14 * hour, zone: "Asia/Tokyo"),
        ]
        return LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: source
        )
    }

    private static func reactionID(_ n: Int) -> CompetitionID {
        CompetitionID(UUID(uuidString: String(format: "C1000000-0000-4000-8000-%012d", n))!)
    }

    static func reactionsPublication(
        revision: UInt64,
        source: CompetitionPublicationSource,
        ownReactions: [CompetitionReactionKey: CompetitionReactionKind],
        jordanReactedAgain: Bool
    ) -> LocalCompetitionPublication {
        let hour: TimeInterval = 3_600
        func received(
            _ target: CompetitionReactionTarget,
            _ kind: CompetitionReactionKind,
            ago: TimeInterval
        ) -> CompetitionReaction {
            CompetitionReaction(
                target: target,
                kind: kind,
                isFromYou: false,
                updatedAt: evaluatedAt.addingTimeInterval(-ago)
            )
        }
        func with(
            _ presentation: LocalCompetitionPresentation,
            _ incoming: [CompetitionReaction]
        ) -> LocalCompetitionPresentation {
            var presentation = presentation
            guard source == .remoteParticipants else { return presentation }
            let own = ownReactions.filter { $0.key.competitionID == presentation.id }.map {
                CompetitionReaction(
                    target: $0.key.target,
                    kind: $0.value,
                    isFromYou: true,
                    updatedAt: evaluatedAt
                )
            }
            presentation.reactions = (incoming + own).sorted { $0.updatedAt > $1.updatedAt }
            return presentation
        }
        func live(
            _ id: CompetitionID,
            _ name: String,
            day: Int
        ) -> LocalCompetitionPresentation {
            let startDay = 17 - day
            return presentation(
                id: id,
                opponentName: name,
                lifecycle: day == 7 ? .endsToday : .active(dayOrdinal: day),
                userPoints: 1_020,
                opponentPoints: 990,
                days: activeDays(startDay: startDay, currentDay: day),
                currentDayOrdinal: day,
                terminal: nil,
                startDay: startDay,
                opponentUpdatedAt: evaluatedAt.addingTimeInterval(-hour)
            )
        }
        func finished(
            _ id: CompetitionID,
            _ name: String,
            _ outcome: CompetitionOutcome,
            owner: [Double],
            other: [Double]
        ) -> LocalCompetitionPresentation {
            let user = owner.reduce(0, +)
            let opponent = other.reduce(0, +)
            let completedAt = evaluatedAt.addingTimeInterval(-20 * hour)
            return presentation(
                id: id,
                opponentName: name,
                lifecycle: .completed(
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                ),
                userPoints: user,
                opponentPoints: opponent,
                days: completedDays(startDay: 8, owner: owner, opponent: other),
                currentDayOrdinal: nil,
                terminal: LocalCompetitionTerminalPresentation(
                    userPoints: user,
                    opponentPoints: opponent,
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                ),
                startDay: 8
            )
        }
        let tallying = presentation(
            id: reactionMorganID,
            opponentName: "Morgan",
            lifecycle: .tallying(startedAt: evaluatedAt.addingTimeInterval(-17 * hour)),
            userPoints: 3_400,
            opponentPoints: 3_345,
            days: activeDays(startDay: 9, currentDay: 7),
            currentDayOrdinal: nil,
            terminal: nil,
            startDay: 9,
            opponentUpdatedAt: evaluatedAt.addingTimeInterval(-20 * hour),
            tally: LocalCompetitionTallyPresentation(
                attention: .awaitingStability,
                consecutiveStableCompleteReads: 0,
                stabilityStart: nil,
                bestAvailableDeadline: evaluatedAt.addingTimeInterval(31 * hour)
            )
        )
        let competitions = [
            with(
                live(reactionJordanID, "Jordan", day: 3),
                [received(.day(2), .huffing, ago: 0.5 * hour)]
                    + (jordanReactedAgain ? [received(.day(3), .fire, ago: 60)] : [])
            ),
            with(live(reactionSamID, "Sam", day: 2), []),
            with(live(reactionCaseyID, "Casey", day: 7), []),
            with(
                live(reactionFormerLiveID, "Former competitor", day: 4),
                [received(.day(1), .clap, ago: 2 * hour)]
            ),
            with(
                live(reactionLongNameID, "Alexandria Montgomery-Featherstonehaugh", day: 2),
                [received(.day(1), .fire, ago: 3 * hour)]
            ),
            with(tallying, [received(.day(6), .fire, ago: 4 * hour)]),
            with(
                finished(
                    reactionRileyID,
                    "Riley",
                    .win,
                    owner: [520, 500, 480, 510, 500, 520, 490],
                    other: [480, 490, 500, 470, 500, 490, 480]
                ),
                [
                    received(.result, .clap, ago: 5 * hour),
                    received(.day(5), .fire, ago: 4 * 24 * hour),
                ]
            ),
            with(
                finished(
                    reactionQuinnID,
                    "Quinn",
                    .tie,
                    owner: [430, 420, 440, 430, 420, 430, 430],
                    other: [420, 430, 430, 440, 430, 420, 430]
                ),
                []
            ),
            with(
                finished(
                    reactionFormerResultID,
                    "Former competitor",
                    .loss,
                    owner: [420, 380, 300, 512, 400, 350, 330],
                    other: [450, 400, 360, 380, 420, 390, 400]
                ),
                [received(.result, .salute, ago: 6 * hour)]
            ),
        ]
        return LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: source
        )
    }

    static let practiceID = CompetitionID(
        UUID(uuidString: "A1000000-0000-4000-8000-00000000000C")!
    )

    static let practiceWeekOwnerDaily: [Double] = [310, 490, 560, 210, 250, 360, 540]
    static let practiceWeekOpponentDaily: [Double] = [300, 340, 330, 570, 500, 370, 280]

    static func practiceWeekDate(day: Int) -> Date {
        labNow.addingTimeInterval(Double(max(1, min(7, day)) - 1) * 86_400 + 14 * 3_600)
    }

    static var practiceWeekCompletedDate: Date {
        labNow.addingTimeInterval(7 * 86_400 + 9 * 3_600)
    }

    private static func practiceWeekRingSplit(_ points: Double) -> [Double] {
        let move = min(200, (points * 0.36).rounded())
        let exercise = min(200, (points * 0.34).rounded())
        let stand = max(0, points - move - exercise)
        return [move, exercise, stand]
    }

    private static func practiceWeekSnapshot(_ points: Double) -> ActivitySnapshot {
        let rings = practiceWeekRingSplit(points)
        return ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .standHours,
            move: try! ActivityRingReading(value: (rings[0] * 5).rounded(), goal: 500),
            exercise: try! ActivityRingReading(value: (rings[1] * 0.3).rounded(), goal: 30),
            standOrRoll: try! ActivityRingReading(value: (rings[2] * 0.12).rounded(), goal: 12),
            pauseState: .running
        )
    }

    static func practiceWeekPresentation(
        day: Int,
        opponentName: String = PracticeMatch.opponentDisplayName
    ) -> LocalCompetitionPresentation {
        let clamped = max(1, min(7, day))
        let schedule = schedule(startDay: 16)
        let window = try! schedule.calendar.sevenDayWindow(startingOn: schedule.startDay)
        let days = window.enumerated().map { offset, competitionDay -> LocalCompetitionDayPresentation in
            if offset < clamped {
                let ownerPoints = practiceWeekOwnerDaily[offset]
                let opponentPoints = practiceWeekOpponentDaily[offset]
                let snap = practiceWeekSnapshot(ownerPoints)
                var row = LocalCompetitionDayPresentation(
                    day: competitionDay,
                    ordinal: offset + 1,
                    ownerAcceptedPoints: ownerPoints,
                    ownerLatestAvailability: .observed,
                    opponentRevealedPoints: opponentPoints,
                    ownerAcceptedSnapshot: snap,
                    ownerLatestSnapshot: snap,
                    scoringPolicy: .healthKitCompatibility
                )
                row.ownerRingPoints = practiceWeekRingSplit(ownerPoints)
                row.opponentRingPoints = practiceWeekRingSplit(opponentPoints)
                return row
            }
            return LocalCompetitionDayPresentation(
                day: competitionDay,
                ordinal: offset + 1,
                ownerAcceptedPoints: nil,
                ownerLatestAvailability: .notYetOccurred,
                opponentRevealedPoints: nil,
                scoringPolicy: .healthKitCompatibility
            )
        }
        let userPoints = practiceWeekOwnerDaily.prefix(clamped).reduce(0, +)
        let opponentPoints = practiceWeekOpponentDaily.prefix(clamped).reduce(0, +)
        return presentation(
            id: practiceID,
            opponentName: opponentName,
            lifecycle: clamped == 7 ? .endsToday : .active(dayOrdinal: clamped),
            userPoints: userPoints,
            opponentPoints: opponentPoints,
            days: days,
            currentDayOrdinal: clamped,
            terminal: nil,
            startDay: 16,
            opponentIdentity: PracticeMatch.opponentIdentity,
            now: practiceWeekDate(day: clamped)
        )
    }

    static func practiceWeekResultPresentation(
        opponentName: String = PracticeMatch.opponentDisplayName
    ) -> LocalCompetitionPresentation {
        let schedule = schedule(startDay: 16)
        let window = try! schedule.calendar.sevenDayWindow(startingOn: schedule.startDay)
        let days = window.enumerated().map { offset, competitionDay -> LocalCompetitionDayPresentation in
            let ownerPoints = practiceWeekOwnerDaily[offset]
            let opponentPoints = practiceWeekOpponentDaily[offset]
            let snap = practiceWeekSnapshot(ownerPoints)
            var row = LocalCompetitionDayPresentation(
                day: competitionDay,
                ordinal: offset + 1,
                ownerAcceptedPoints: ownerPoints,
                ownerLatestAvailability: .observed,
                opponentRevealedPoints: opponentPoints,
                ownerAcceptedSnapshot: snap,
                ownerLatestSnapshot: snap,
                scoringPolicy: .healthKitCompatibility
            )
            row.ownerRingPoints = practiceWeekRingSplit(ownerPoints)
            row.opponentRingPoints = practiceWeekRingSplit(opponentPoints)
            return row
        }
        let userPoints = practiceWeekOwnerDaily.reduce(0, +)
        let opponentPoints = practiceWeekOpponentDaily.reduce(0, +)
        let completedAt = practiceWeekCompletedDate
        let terminal = LocalCompetitionTerminalPresentation(
            userPoints: userPoints,
            opponentPoints: opponentPoints,
            outcome: .win,
            basis: .stableAcrossPostBoundaryReads,
            completedAt: completedAt
        )
        return presentation(
            id: practiceID,
            opponentName: opponentName,
            lifecycle: .completed(
                outcome: .win,
                basis: .stableAcrossPostBoundaryReads,
                completedAt: completedAt
            ),
            userPoints: userPoints,
            opponentPoints: opponentPoints,
            days: days,
            currentDayOrdinal: nil,
            terminal: terminal,
            startDay: 16,
            opponentIdentity: PracticeMatch.opponentIdentity,
            now: completedAt
        )
    }

    static func practicePresentation(opponentName: String = PracticeMatch.opponentDisplayName) -> LocalCompetitionPresentation {
        let schedule = schedule(startDay: 15)
        let days = try! schedule.calendar.sevenDayWindow(startingOn: schedule.startDay)
        return presentation(
            id: practiceID,
            opponentName: opponentName,
            lifecycle: .active(dayOrdinal: 2),
            userPoints: 486,
            opponentPoints: 452,
            days: days.enumerated().map { offset, day in
                LocalCompetitionDayPresentation(
                    day: day,
                    ordinal: offset + 1,
                    ownerAcceptedPoints: offset == 0 ? 486 : nil,
                    ownerLatestAvailability: offset == 0
                        ? .observed : offset == 1 ? .notSyncedYet : .notYetOccurred,
                    opponentRevealedPoints: offset == 0 ? 452 : offset == 1 ? 0 : nil
                )
            },
            currentDayOrdinal: 2,
            terminal: nil,
            startDay: 15,
            opponentIdentity: PracticeMatch.opponentIdentity
        )
    }

    static func practiceScheduledPresentation(
        difficulty: OpponentDifficulty = .pacer,
        opponentName: String? = nil
    ) -> LocalCompetitionPresentation {
        presentation(
            id: practiceID,
            opponentName: opponentName ?? PracticeMatch.opponentDisplayName(for: difficulty),
            lifecycle: .scheduled,
            userPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            terminal: nil,
            startDay: 17,
            opponentIdentity: PracticeMatch.opponentIdentity
        )
    }

    static func scheduledTomorrowPresentation() -> LocalCompetitionPresentation {
        presentation(
            id: scheduledID,
            opponentName: "Priya",
            lifecycle: .scheduled,
            userPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            terminal: nil,
            startDay: 17
        )
    }

    static func practiceTallyingPresentation() -> LocalCompetitionPresentation {
        presentation(
            id: practiceID,
            opponentName: PracticeMatch.opponentDisplayName,
            lifecycle: .tallying(startedAt: labNow.addingTimeInterval(-17 * 3_600)),
            userPoints: 2_692,
            opponentPoints: 2_550,
            days: completedDays(
                startDay: 8,
                opponent: [400, 360, 320, 450, 380, 340, 300]
            ),
            currentDayOrdinal: 7,
            terminal: nil,
            startDay: 8,
            opponentIdentity: PracticeMatch.opponentIdentity
        )
    }

    static func practiceResultPresentation(
        _ outcome: CompetitionOutcome = .win
    ) -> LocalCompetitionPresentation {
        let completedAt = labNow.addingTimeInterval(-14 * 3_600)
        let opponent: [Double] = switch outcome {
        case .win: [400, 360, 320, 450, 380, 340, 300]
        case .loss: [450, 400, 360, 380, 420, 390, 400]
        default: [420, 380, 300, 512, 400, 350, 330]
        }
        let opponentPoints = opponent.reduce(0, +)
        let terminal = LocalCompetitionTerminalPresentation(
            userPoints: 2_692,
            opponentPoints: opponentPoints,
            outcome: outcome,
            basis: .stableAcrossPostBoundaryReads,
            completedAt: completedAt
        )
        return presentation(
            id: practiceID,
            opponentName: PracticeMatch.opponentDisplayName,
            lifecycle: .completed(
                outcome: outcome,
                basis: .stableAcrossPostBoundaryReads,
                completedAt: completedAt
            ),
            userPoints: 2_692,
            opponentPoints: opponentPoints,
            days: completedDays(startDay: 8, opponent: opponent),
            currentDayOrdinal: nil,
            terminal: terminal,
            startDay: 8,
            opponentIdentity: PracticeMatch.opponentIdentity
        )
    }

    static func whatItTakesPublication() -> LocalCompetitionPublication {
        func rings(
            _ move: Double, _ moveGoal: Double, _ exercise: Double, _ stand: Double,
            exerciseGoal: Double = 30, moveMinutes: Bool = false
        ) -> ActivitySnapshot {
            ActivitySnapshot(
                moveMode: moveMinutes ? .moveMinutes : .activeEnergyKilocalories,
                standMode: .standHours,
                move: try! ActivityRingReading(value: move, goal: moveGoal),
                exercise: try! ActivityRingReading(value: exercise, goal: exerciseGoal),
                standOrRoll: try! ActivityRingReading(value: stand, goal: 12),
                pauseState: .running
            )
        }
        func match(
            _ byte: UInt8,
            _ name: String,
            day: Int,
            user: Double,
            opponent: Double,
            today: Double?,
            opponentToday: Double?,
            accepted: ActivitySnapshot?,
            latest: ActivitySnapshot?? = .none
        ) -> LocalCompetitionPresentation {
            let latest = latest ?? accepted
            let startDay = 16 - (day - 1)
            let schedule = schedule(startDay: startDay)
            let window = try! schedule.calendar.sevenDayWindow(startingOn: schedule.startDay)
            let earlier = Double(max(1, day - 1))
            let days = window.enumerated().map { offset, competitionDay in
                let ordinal = offset + 1
                let isToday = ordinal == day
                return LocalCompetitionDayPresentation(
                    day: competitionDay,
                    ordinal: ordinal,
                    ownerAcceptedPoints: isToday ? today
                        : ordinal < day ? (user - (today ?? 0)) / earlier : nil,
                    ownerLatestAvailability: isToday
                        ? (accepted == nil && latest == nil ? .notSyncedYet : .observed)
                        : ordinal < day ? .observed : .notYetOccurred,
                    opponentRevealedPoints: isToday ? opponentToday
                        : ordinal < day ? (opponent - (opponentToday ?? 0)) / earlier : nil,
                    ownerAcceptedSnapshot: isToday ? accepted : nil,
                    ownerLatestSnapshot: isToday ? latest : nil,
                    scoringPolicy: .remoteWireV1
                )
            }
            return presentation(
                id: CompetitionID(UUID(uuidString: String(
                    format: "A2000000-0000-4000-8000-0000000000%02X", byte
                ))!),
                opponentName: name,
                lifecycle: day == 7 ? .endsToday : .active(dayOrdinal: day),
                userPoints: user,
                opponentPoints: opponent,
                days: days,
                currentDayOrdinal: day,
                terminal: nil,
                startDay: startDay,
                refreshedAt: evaluatedAt.addingTimeInterval(-600),
                opponentUpdatedAt: evaluatedAt.addingTimeInterval(-900)
            )
        }
        let competitions = [
            match(1, "Sam", day: 5, user: 1_112, opponent: 1_150, today: 215,
                  opponentToday: 248, accepted: rings(410, 600, 24, 8)),
            match(2, "Bartholomew Alexander Christopherson-Montgomery of Westminster",
                  day: 3, user: 1_000, opponent: 1_049, today: 395,
                  opponentToday: 300, accepted: rings(1_020, 600, 52.5, 6)),
            match(3, "Morgan", day: 4, user: 900, opponent: 938, today: 640.0 / 3,
                  opponentToday: nil, accepted: rings(20, 30, 24, 8, moveMinutes: true)),
            match(4, "Devon", day: 6, user: 1_000, opponent: 1_000.2, today: 300,
                  opponentToday: 600, accepted: rings(1_200, 600, 15, 6)),
            match(5, "Priya", day: 7, user: 2_010, opponent: 2_390, today: 390,
                  opponentToday: 400, accepted: rings(540, 600, 60, 12)),
            match(6, "Quinn", day: 6, user: 2_390, opponent: 2_390, today: 600,
                  opponentToday: 420, accepted: rings(1_200, 600, 60, 24)),
            match(7, "Harper", day: 5, user: 1_000, opponent: 1_100, today: 215,
                  opponentToday: 300, accepted: rings(410, 600, 24, 8),
                  latest: rings(500, 600, 24, 8)),
            match(8, "Avery", day: 2, user: 400, opponent: 700, today: nil,
                  opponentToday: 300, accepted: nil, latest: rings(300, 600, 10, 4)),
            match(9, "Jordan", day: 3, user: 1_450, opponent: 1_440, today: 430,
                  opponentToday: 450, accepted: rings(900, 500, 45, 12)),
            match(10, "Riley", day: 5, user: 1_000, opponent: 1_020, today: 450,
                  opponentToday: 300, accepted: rings(1_200, 600, 60, 6)),
        ]
        return LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
    }

    static func beltPublication(heroOnly: Bool, ceremonies: Bool = false) -> LocalCompetitionPublication {
        func id(_ byte: UInt8) -> CompetitionID {
            CompetitionID(UUID(uuidString: String(format: "A3000000-0000-4000-8000-0000000000%02X", byte))!)
        }
        func person(_ byte: UInt8) -> String {
            "remote-profile:v1:c3000000-0000-4000-8000-0000000000" + String(format: "%02x", byte)
        }
        func week(
            _ byte: UInt8,
            _ name: String,
            _ identity: String,
            month: Int = 8,
            startDay: Int,
            _ outcome: CompetitionOutcome,
            completed: Bool = false
        ) -> LocalCompetitionPresentation {
            let judges = ProcessInfo.processInfo.arguments.contains("--judges-decision") && completed
            let actualStart = judges ? startDay + 2 : startDay
            var you: [[Double]] = [
                [142, 150, 138, 160, 150, 145, 147],
                [160, 170, 150, 180, 165, 155, 160],
                [100, 105, 102, 110, 108, 107, 110],
            ]
            var them: [[Double]] = [
                [120, 130, 110, 140, 125, 120, 125],
                [170, 180, 160, 190, 175, 165, 170],
                [75, 80, 78, 82, 85, 80, 80],
            ]
            if byte == 0x94 { them[1] = [140, 150, 130, 160, 145, 135, 140] }
            if outcome == .loss { swap(&you, &them) }
            if outcome == .tie {
                you = [[140, 150, 130, 160, 140, 130, 150], [140, 150, 130, 160, 140, 130, 150], [100, 100, 101, 100, 100, 100, 100]]
                them = [[125, 130, 120, 140, 130, 125, 130], [150, 160, 150, 170, 160, 150, 160], [100, 100, 101, 100, 100, 100, 100]]
            }
            let ownDays = (0..<7).map { day in you.reduce(0) { $0 + $1[day] } }
            let otherDays = (0..<7).map { day in them.reduce(0) { $0 + $1[day] } }
            let (baseUser, baseOpponent): (Double, Double) = switch outcome {
            case .win: (3_210, 3_050)
            case .loss: (2_980, 3_140)
            case .tie: (3_000, 3_000)
            }
            let user = judges ? ownDays.reduce(0, +) : baseUser
            let opponent = judges ? otherDays.reduce(0, +) : baseOpponent
            var days = judges ? completedDays(startDay: actualStart, owner: ownDays, opponent: otherDays) : []
            for index in days.indices {
                days[index].ownerRingPoints = you.map { $0[index] }
                days[index].opponentRingPoints = them.map { $0[index] }
            }
            let end = competitionScheduleBoundaries(schedule(startDay: actualStart, month: month))!.end
            let completedAt = end.addingTimeInterval(43_200)
            return presentation(
                id: id(byte),
                opponentName: name,
                lifecycle: completed
                    ? .completed(
                        outcome: outcome,
                        basis: .stableAcrossPostBoundaryReads,
                        completedAt: completedAt
                    )
                    : .archived(
                        outcome: outcome,
                        basis: .stableAcrossPostBoundaryReads,
                        completedAt: completedAt,
                        archivedAt: completedAt.addingTimeInterval(86_400)
                    ),
                userPoints: user,
                opponentPoints: opponent,
                days: days,
                currentDayOrdinal: nil,
                terminal: LocalCompetitionTerminalPresentation(
                    userPoints: user,
                    opponentPoints: opponent,
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                ),
                startDay: actualStart,
                month: month,
                opponentIdentity: identity
            )
        }
        func live(_ byte: UInt8, _ name: String, _ identity: String) -> LocalCompetitionPresentation {
            presentation(
                id: id(byte),
                opponentName: name,
                lifecycle: .active(dayOrdinal: 2),
                userPoints: 1_020,
                opponentPoints: 990,
                days: activeDays(startDay: 15, currentDay: 2),
                currentDayOrdinal: 2,
                terminal: nil,
                startDay: 15,
                opponentIdentity: identity,
                refreshedAt: evaluatedAt.addingTimeInterval(-600),
                opponentUpdatedAt: evaluatedAt.addingTimeInterval(-900)
            )
        }
        let sam = person(1), long = person(2), riley = person(3)
        let morgan = person(4), former = person(5)
        let rileyTallying = presentation(
            id: id(0x32),
            opponentName: "Riley",
            lifecycle: .tallying(startedAt: evaluatedAt.addingTimeInterval(-3_600)),
            userPoints: 3_400,
            opponentPoints: 3_345,
            days: activeDays(startDay: 8, currentDay: 7),
            currentDayOrdinal: nil,
            terminal: nil,
            startDay: 8,
            opponentIdentity: riley,
            opponentUpdatedAt: evaluatedAt.addingTimeInterval(-3_600),
            tally: LocalCompetitionTallyPresentation(
                attention: .awaitingStability,
                consecutiveStableCompleteReads: 0,
                stabilityStart: nil,
                bestAvailableDeadline: evaluatedAt.addingTimeInterval(47 * 3_600)
            )
        )
        let finished = [
            week(0x11, "Sam", sam, month: 7, startDay: 4, .win),
            week(0x12, "Sam", sam, month: 7, startDay: 11, .loss),
            week(0x13, "Sam", sam, month: 7, startDay: 18, .loss),
            week(0x14, "Sam", sam, month: 7, startDay: 25, .win),
            week(0x15, "Sam", sam, startDay: 1, .tie),
            week(0x16, "Sam", sam, startDay: 8, .win, completed: true),
            week(0x21, longName, long, month: 7, startDay: 25, .loss),
            week(0x22, longName, long, startDay: 1, .tie),
            week(0x23, longName, long, startDay: 8, .loss),
            week(0x31, "Riley", riley, startDay: 1, .win),
            week(0x41, "Morgan", morgan, startDay: 1, .tie),
            week(0x42, "Morgan", morgan, startDay: 8, .tie),
            week(0x51, competitionFormerCompetitorName, former, startDay: 8, .win),
        ]
        let otherLive = [
            live(0x24, longName, long),
            rileyTallying,
            live(0x33, "Riley", riley),
            live(0x52, competitionFormerCompetitorName, former),
        ]
        let ceremonyWeeks = [
            week(0x61, "Avery", person(6), startDay: 8, .win, completed: true),
            week(0x71, "Sam", sam, month: 7, startDay: 11, .loss),
            week(0x72, "Sam", sam, month: 7, startDay: 18, .loss),
            week(0x73, "Sam", sam, month: 7, startDay: 25, .tie),
            week(0x74, "Sam", sam, startDay: 1, .loss),
            week(0x75, "Sam", sam, startDay: 8, .win, completed: true),
            week(0x81, "Riley", riley, month: 7, startDay: 11, .win),
            week(0x82, "Riley", riley, month: 7, startDay: 18, .win),
            week(0x83, "Riley", riley, month: 7, startDay: 25, .tie),
            week(0x84, "Riley", riley, startDay: 1, .win),
            week(0x85, "Riley", riley, startDay: 8, .loss, completed: true),
            week(0x91, "Jordan", person(9), month: 7, startDay: 18, .win),
            week(0x92, "Jordan", person(9), month: 7, startDay: 25, .win),
            week(0x93, "Jordan", person(9), startDay: 1, .win),
            week(0x94, "Jordan", person(9), startDay: 8, .win, completed: true),
            week(0xA1, "Casey", person(10), startDay: 8, .loss, completed: true),
            week(0xB1, "Dana", person(11), startDay: 1, .loss),
            week(0xB2, "Dana", person(11), startDay: 8, .loss, completed: true),
            week(0xC1, "Taylor", person(12), startDay: 1, .win),
            week(0xC2, "Taylor", person(12), startDay: 8, .tie, completed: true),
        ]
        return LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: ceremonies
                    ? ceremonyWeeks
                    : [live(0x17, "Sam", sam)] + (heroOnly ? [] : otherLive) + finished,
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
    }

    static func featureRoundPublication(
        revision: UInt64,
        ownReactions: [CompetitionReactionKey: CompetitionReactionKind]
    ) -> LocalCompetitionPublication {
        let hour: TimeInterval = 3_600
        func id(_ byte: UInt8) -> CompetitionID {
            CompetitionID(UUID(uuidString: String(format: "A4000000-0000-4000-8000-0000000000%02X", byte))!)
        }
        func person(_ byte: UInt8) -> String {
            "remote-profile:v1:c4000000-0000-4000-8000-0000000000" + String(format: "%02x", byte)
        }
        func with(
            _ presentation: LocalCompetitionPresentation,
            _ incoming: [(CompetitionReactionTarget, CompetitionReactionKind, TimeInterval)]
        ) -> LocalCompetitionPresentation {
            var presentation = presentation
            let received = incoming.map {
                CompetitionReaction(
                    target: $0.0,
                    kind: $0.1,
                    isFromYou: false,
                    updatedAt: evaluatedAt.addingTimeInterval(-$0.2)
                )
            }
            let own = ownReactions.filter { $0.key.competitionID == presentation.id }.map {
                CompetitionReaction(target: $0.key.target, kind: $0.value, isFromYou: true, updatedAt: evaluatedAt)
            }
            presentation.reactions = (received + own).sorted { $0.updatedAt > $1.updatedAt }
            return presentation
        }
        func live(
            _ byte: UInt8,
            _ name: String,
            _ identity: String,
            updatedAgo: TimeInterval
        ) -> LocalCompetitionPresentation {
            presentation(
                id: id(byte),
                opponentName: name,
                lifecycle: .active(dayOrdinal: 2),
                userPoints: 1_020,
                opponentPoints: 990,
                days: activeDays(startDay: 15, currentDay: 2),
                currentDayOrdinal: 2,
                terminal: nil,
                startDay: 15,
                opponentIdentity: identity,
                opponentUpdatedAt: evaluatedAt.addingTimeInterval(-updatedAgo)
            )
        }
        let owner: [Double] = [520, 500, 480, 510, 500, 520, 490]
        let other: [Double] = [480, 490, 500, 470, 500, 490, 480]
        let completedAt = evaluatedAt.addingTimeInterval(-20 * hour)
        let samLastWeek = presentation(
            id: id(0x11),
            opponentName: "Sam",
            lifecycle: .completed(outcome: .win, basis: .stableAcrossPostBoundaryReads, completedAt: completedAt),
            userPoints: owner.reduce(0, +),
            opponentPoints: other.reduce(0, +),
            days: completedDays(startDay: 8, owner: owner, opponent: other),
            currentDayOrdinal: nil,
            terminal: LocalCompetitionTerminalPresentation(
                userPoints: owner.reduce(0, +),
                opponentPoints: other.reduce(0, +),
                outcome: .win,
                basis: .stableAcrossPostBoundaryReads,
                completedAt: completedAt
            ),
            startDay: 8,
            opponentIdentity: person(1)
        )
        let jordan = presentation(
            id: id(0x21),
            opponentName: "Jordan",
            lifecycle: .tallying(startedAt: evaluatedAt.addingTimeInterval(-17 * hour)),
            userPoints: 3_400,
            opponentPoints: 3_345,
            days: activeDays(startDay: 9, currentDay: 7),
            currentDayOrdinal: nil,
            terminal: nil,
            startDay: 9,
            opponentIdentity: person(2),
            opponentUpdatedAt: evaluatedAt.addingTimeInterval(-20 * hour),
            tally: LocalCompetitionTallyPresentation(
                attention: .awaitingOpponentCheck,
                consecutiveStableCompleteReads: 0,
                stabilityStart: nil,
                bestAvailableDeadline: evaluatedAt.addingTimeInterval(31 * hour)
            )
        )
        let competitions = [
            with(live(0x12, "Sam", person(1), updatedAgo: 13 * hour), [(.day(1), .fire, 2 * hour)]),
            with(jordan, [(.day(6), .huffing, 4 * hour)]),
            with(live(0x31, "Riley", person(3), updatedAgo: hour), []),
            practicePresentation(),
            with(samLastWeek, [(.result, .clap, 5 * hour)]),
        ]
        return LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: LocalCompetitionDashboard(
                competitions: competitions,
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
    }

    static func versusID(_ byte: UInt8) -> CompetitionID {
        CompetitionID(UUID(uuidString: String(format: "A4000000-0000-4000-8000-0000000000%02X", byte))!)
    }

    static func versusPublication(
        revision: UInt64,
        accepted: Set<CompetitionID>
    ) -> LocalCompetitionPublication {
        func person(_ byte: UInt8) -> String {
            "remote-profile:v1:c4000000-0000-4000-8000-0000000000" + String(format: "%02x", byte)
        }
        func upcoming(
            _ byte: UInt8,
            _ name: String,
            _ lifecycle: LocalCompetitionLifecyclePresentation
        ) -> LocalCompetitionPresentation {
            presentation(
                id: versusID(byte),
                opponentName: name,
                lifecycle: accepted.contains(versusID(byte)) ? .scheduled : lifecycle,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                terminal: nil,
                startDay: 17,
                opponentIdentity: person(byte)
            )
        }
        func pending(_ direction: InvitationDirection) -> LocalCompetitionLifecyclePresentation {
            .pending(
                direction: direction,
                createdAt: labNow,
                expiresAt: labNow.addingTimeInterval(20 * 60 * 60)
            )
        }
        func live(_ byte: UInt8, _ name: String, day: Int = 1) -> LocalCompetitionPresentation {
            presentation(
                id: versusID(byte),
                opponentName: name,
                lifecycle: .active(dayOrdinal: day),
                userPoints: 120,
                opponentPoints: 95,
                days: activeDays(startDay: 17 - day, currentDay: day),
                currentDayOrdinal: day,
                terminal: nil,
                startDay: 17 - day,
                opponentIdentity: person(byte)
            )
        }
        func past(
            _ byte: UInt8,
            _ name: String,
            against opponent: UInt8,
            startDay: Int,
            _ outcome: CompetitionOutcome
        ) -> LocalCompetitionPresentation {
            let end = competitionScheduleBoundaries(schedule(startDay: startDay, month: 7))!.end
            let points: (user: Double, opponent: Double) = switch outcome {
            case .win: (3_210, 3_050)
            case .loss: (2_980, 3_140)
            case .tie: (3_000, 3_000)
            }
            return presentation(
                id: versusID(byte),
                opponentName: name,
                lifecycle: .archived(
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: end,
                    archivedAt: end
                ),
                userPoints: points.user,
                opponentPoints: points.opponent,
                days: [],
                currentDayOrdinal: nil,
                terminal: LocalCompetitionTerminalPresentation(
                    userPoints: points.user,
                    opponentPoints: points.opponent,
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: end
                ),
                startDay: startDay,
                month: 7,
                opponentIdentity: person(opponent)
            )
        }
        return LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: LocalCompetitionDashboard(
                competitions: [
                    upcoming(0x01, "Alex", pending(.incoming)),
                    upcoming(0x02, "Sam", pending(.outgoing)),
                    upcoming(0x03, "Riley", .scheduled),
                    live(0x04, "Morgan"),
                    live(0x05, "Jordan"),
                    live(0x06, "Maximiliana Featherstonehaugh-Worthington"),
                    live(0x07, "Casey", day: 2),
                    practiceScheduledPresentation(),
                    past(0x41, "Morgan", against: 0x04, startDay: 1, .win),
                    past(0x42, "Morgan", against: 0x04, startDay: 8, .loss),
                    past(0x43, "Morgan", against: 0x04, startDay: 15, .loss),
                    past(0x44, "Morgan", against: 0x04, startDay: 22, .loss),
                    past(0x45, "Morgan", against: 0x04, startDay: 29, .loss),
                    past(0x51, "Jordan", against: 0x05, startDay: 1, .win),
                    past(0x52, "Jordan", against: 0x05, startDay: 8, .tie),
                    past(0x53, "Jordan", against: 0x05, startDay: 15, .win),
                ],
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: "America/Los_Angeles",
            source: .remoteParticipants
        )
    }

    static func shareLink(
        byte: UInt8,
        usesCustomScheme: Bool
    ) -> CompetitionInviteShareLink {
        let rawToken = Data(repeating: byte, count: 32)
            .base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
        let token = CompetitionInviteClaimToken(rawValue: rawToken)!
        if usesCustomScheme {
            return CompetitionInviteShareLink(fallbackToken: token)!
        }
        return CompetitionInviteShareLink(
            host: "invites.ui.healthcomp.test",
            token: token
        )!
    }

    private static func presentation(
        id: CompetitionID,
        opponentName: String,
        lifecycle: LocalCompetitionLifecyclePresentation,
        userPoints: Double,
        opponentPoints: Double,
        days: [LocalCompetitionDayPresentation],
        currentDayOrdinal: Int?,
        terminal: LocalCompetitionTerminalPresentation?,
        startDay: Int = 13,
        month: Int = 8,
        opponentIdentity: String? = nil,
        refreshedAt: Date? = nil,
        opponentUpdatedAt: Date? = nil,
        zone: String = "America/Los_Angeles",
        tally: LocalCompetitionTallyPresentation? = nil,
        now: Date? = nil
    ) -> LocalCompetitionPresentation {
        let schedule = schedule(startDay: startDay, month: month, zone: zone)
        return LocalCompetitionPresentation(
            id: id,
            ownerDisplayName: "Beta Alice",
            opponentDisplayName: opponentName,
            opponentIdentity: opponentIdentity
                ?? "remote-profile:v1:\(id.rawValue.uuidString.lowercased())",
            lifecycle: lifecycle,
            acceptedConfiguration: LocalCompetitionAcceptedPresentation(
                schedule: schedule,
                difficulty: .balanced
            ),
            userPoints: userPoints,
            opponentPoints: opponentPoints,
            days: days,
            currentDayOrdinal: currentDayOrdinal,
            lastRefresh: refreshedAt.map {
                LocalCompetitionRefreshPresentation(
                    trigger: .reconciliationProbe,
                    attemptedAt: $0,
                    readAt: $0,
                    status: .completed
                )
            },
            tally: tally,
            terminalResult: terminal,
            evaluatedAt: now ?? evaluatedAt,
            timeZoneIdentifier: zone,
            lastSuccessfulFullWindowRefreshAt: refreshedAt,
            opponentUpdatedAt: opponentUpdatedAt
        )
    }

    private static let evaluatedAt = Date(timeIntervalSince1970: 1_786_867_200)

    static func liveActivitySample(
        _ name: String
    ) -> (live: LocalCompetitionPresentation, tallying: LocalCompetitionPresentation) {
        let now = Date(timeIntervalSince1970: 1_786_928_700)
        let you = now.addingTimeInterval(-25 * 60)
        let them = now.addingTimeInterval(-3 * 60)
        let losAngeles = "America/Los_Angeles"
        let sample: (name: String, user: Double, opponent: Double, zone: String, you: Date?, them: Date?) =
            switch name {
            case "behind": ("Sam", 2_166, 2_171.2, losAngeles, you, them)
            case "square": ("Sam", 2_190.4, 2_190.2, losAngeles, nil, nil)
            case "former": ("Former competitor", 1_980, 2_015, losAngeles, you, nil)
            case "long": ("Bartholomew Alexander Christopherson-Montgomery of Westminster",
                          4_180, 4_195, "America/New_York", nil, them)
            default: ("Sam", 2_190.4, 2_171.2, losAngeles, you, them)
            }
        func make(_ lifecycle: LocalCompetitionLifecyclePresentation) -> LocalCompetitionPresentation {
            presentation(
                id: CompetitionID(UUID(uuidString: "00000000-0000-4000-8000-0000000000A7")!),
                opponentName: sample.name,
                lifecycle: lifecycle,
                userPoints: sample.user,
                opponentPoints: sample.opponent,
                days: [],
                currentDayOrdinal: 7,
                terminal: nil,
                startDay: 10,
                refreshedAt: sample.you,
                opponentUpdatedAt: sample.them,
                zone: sample.zone,
                now: now
            )
        }
        return (make(.endsToday), make(.tallying(startedAt: now)))
    }

    private static func schedule(
        startDay: Int = 13,
        month: Int = 8,
        zone: String = "America/Los_Angeles"
    ) -> CompetitionSchedule {
        let calendar = try! CompetitionCalendar(timeZoneIdentifier: zone)
        return CompetitionSchedule(
            calendar: calendar,
            startDay: try! CompetitionDay(
                era: 1,
                year: 2026,
                month: month,
                day: startDay,
                timeZoneIdentifier: calendar.timeZoneIdentifier
            )
        )
    }

    private static func completedDays(
        startDay: Int = 13,
        owner: [Double] = [420, 380, 300, 512, 400, 350, 330],
        opponent: [Double] = [450, 400, 360, 380, 420, 390, 400]
    ) -> [LocalCompetitionDayPresentation] {
        let schedule = schedule(startDay: startDay)
        let days = try! schedule.calendar.sevenDayWindow(startingOn: schedule.startDay)
        return days.enumerated().map { offset, day in
            LocalCompetitionDayPresentation(
                day: day,
                ordinal: offset + 1,
                ownerAcceptedPoints: owner[offset],
                ownerLatestAvailability: .observed,
                opponentRevealedPoints: opponent[offset],
                scoringPolicy: .remoteWireV1
            )
        }
    }

    private static func activeDays(
        startDay: Int = 13,
        currentDay: Int = 3,
        zone: String = "America/Los_Angeles",
        opponentUploaded: Bool = true
    ) -> [LocalCompetitionDayPresentation] {
        let schedule = schedule(startDay: startDay, zone: zone)
        let days = try! schedule.calendar.sevenDayWindow(
            startingOn: schedule.startDay
        )
        let owner: [Double?] = [500, 520, 430, 500, 520, 430, 500]
        let opponentRings: [[Double]] = [
            [190, 170, 120], [200, 180, 130], [180, 160, 110], [190, 180, 120],
            [195, 190, 120], [170, 150, 120], [185, 165, 120],
        ]
        let opponent: [Double?] = opponentRings.map { $0.reduce(0, +) }
        func rings(_ move: Double, _ exercise: Double, _ stand: Double, standGoal: Double) -> ActivitySnapshot {
            ActivitySnapshot(
                moveMode: .activeEnergyKilocalories,
                standMode: .standHours,
                move: try! ActivityRingReading(value: move, goal: 500),
                exercise: try! ActivityRingReading(value: exercise, goal: 30),
                standOrRoll: try! ActivityRingReading(value: stand, goal: standGoal),
                pauseState: .running
            )
        }
        let snapshots: [ActivitySnapshot?] = [
            rings(1_000, 60, 12, standGoal: 12),
            rings(1_000, 60, 12, standGoal: 10),
            rings(900, 45, 12, standGoal: 12),
            rings(1_000, 60, 12, standGoal: 12),
            rings(1_000, 60, 12, standGoal: 10),
            rings(900, 45, 12, standGoal: 12),
            rings(1_000, 60, 12, standGoal: 12),
        ]
        return days.enumerated().map { offset, day in
            var presentation = LocalCompetitionDayPresentation(
                day: day,
                ordinal: offset + 1,
                ownerAcceptedPoints: offset < currentDay ? owner[offset] : nil,
                ownerLatestAvailability: offset < currentDay
                    ? .observed
                    : .notYetOccurred,
                opponentRevealedPoints: opponentUploaded && offset < currentDay
                    ? opponent[offset] : nil,
                ownerAcceptedSnapshot: offset < currentDay ? snapshots[offset] : nil,
                ownerLatestSnapshot: offset < currentDay ? snapshots[offset] : nil,
                scoringPolicy: .remoteWireV1
            )
            if opponentUploaded, offset < currentDay {
                presentation.opponentRingPoints = opponentRings[offset]
            }
            return presentation
        }
    }
}

private struct LiveActivityPreviewView: View {
    private let client = CompetitionLiveActivityClient.live
    private let attributes: MatchActivityAttributes
    @State private var live: MatchActivityAttributes.ContentState
    private let tallying: MatchActivityAttributes.ContentState

    init() {
        let defaults = UserDefaults.standard
        let sample = MultiUserCompetitionTestLabFixtures.liveActivitySample(
            defaults.string(forKey: "liveActivityPreviewSample") ?? "lead"
        )
        let locale = Locale(identifier: "en_US")
        let timeZone = TimeZone(identifier: "America/Los_Angeles")!
        _live = State(initialValue: CompetitionLiveActivityPlanner.content(sample.live, locale: locale, timeZone: timeZone)!)
        tallying = CompetitionLiveActivityPlanner.content(sample.tallying, locale: locale, timeZone: timeZone)!
        let secondsLeft = defaults.double(forKey: "liveActivityPreviewSecondsLeft")
        var attributes = CompetitionLiveActivityPlanner.attributes(sample.live)!
        attributes.endsAt = Date.now.addingTimeInterval(secondsLeft > 0 ? secondsLeft : (5 * 60 + 45) * 60)
        self.attributes = attributes
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                lockScreenCard(live, identifier: "liveActivity.preview.live")
                lockScreenCard(live.resolved(isStale: true), identifier: "liveActivity.preview.pending")
                lockScreenCard(tallying, identifier: "liveActivity.preview.tallying")
                expandedIsland
                HStack(spacing: 16) {
                    compactIsland
                    minimalIsland
                }
                Button("Start Live Activity") {
                    Task { await start() }
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("liveActivity.preview.start")
                Button("Add Points") {
                    update { $0.userPoints += 12 }
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("liveActivity.preview.update")
                Button("Flip Lead") {
                    update {
                        if $0.userPoints > $0.opponentPoints {
                            $0.opponentPoints = $0.userPoints + 5
                        } else {
                            $0.userPoints = $0.opponentPoints + 5
                        }
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("liveActivity.preview.flip")
                smallCard
            }
            .padding(16)
        }
        .background(Theme.panel)
        .task { await endSamples() }
    }

    private func lockScreenCard(
        _ state: MatchActivityAttributes.ContentState,
        identifier: String
    ) -> some View {
        MatchActivityLockScreenView(attributes: attributes, state: state)
            .accessibilityIdentifier(identifier)
            .frame(maxWidth: .infinity, maxHeight: 160)
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var expandedIsland: some View {
        VStack(spacing: 8) {
            MatchActivityIslandHeader(attributes: attributes, state: live)
            HStack(alignment: .bottom) {
                MatchActivityScoreColumn(side: .you, attributes: attributes, state: live, size: matchActivityIslandScoreSize, face: 40)
                MatchActivityScoreColumn(side: .them, attributes: attributes, state: live, size: matchActivityIslandScoreSize, face: 40)
            }
            MatchActivityIslandBottom(state: live)
        }
        .padding(20)
        .background(.black, in: RoundedRectangle(cornerRadius: 40))
        .matchActivityIsland()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("liveActivity.preview.expanded")
    }

    private var compactIsland: some View {
        HStack {
            MatchActivityCompactScore(side: .you, attributes: attributes, state: live)
            Spacer(minLength: 60)
            MatchActivityCompactScore(side: .them, attributes: attributes, state: live)
        }
        .padding(.horizontal, 16)
        .frame(height: 37)
        .background(.black, in: Capsule())
        .matchActivityIsland()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("liveActivity.preview.compact")
    }

    private var minimalIsland: some View {
        MatchActivityMinimalLead(attributes: attributes, state: live)
            .frame(width: 37, height: 37)
            .background(.black, in: Circle())
            .matchActivityIsland()
            .accessibilityIdentifier("liveActivity.preview.minimal")
    }

    private var smallCard: some View {
        MatchActivitySmallView(attributes: attributes, state: live)
            .padding(8)
            .frame(width: 162, height: 69.5)
            .background(.black, in: RoundedRectangle(cornerRadius: 16))
            .matchActivityIsland()
            .accessibilityIdentifier("liveActivity.preview.small")
    }

    private func endSamples() async {
        for activity in await client.current() where activity.matchID == attributes.matchID {
            await client.end(activity.matchID)
        }
    }

    private func start() async {
        await endSamples()
        _ = await client.start(attributes, live, attributes.endsAt)
    }

    private func update(_ change: (inout MatchActivityAttributes.ContentState) -> Void) {
        change(&live)
        let state = live
        let delay = UserDefaults.standard.double(forKey: "liveActivityPreviewUpdateDelay")
        let background = UIApplication.shared.beginBackgroundTask()
        Task {
            try? await Task.sleep(for: .seconds(delay))
            await client.update(attributes.matchID, state, attributes.endsAt)
            UIApplication.shared.endBackgroundTask(background)
        }
    }
}

enum CompetitionRivalryFixture {
    static let samIdentity = "remote-profile:v1:c5000000-0000-4000-8000-000000000001"
    private static let zone = "America/Los_Angeles"

    private static let data: [(month: Int, day: Int, you: String, sam: String)] = [
        (8, 3,
         "155,58,95 107,121,73 95,56,77 85,68,87 84,108,83 34,129,85 88,99,93",
         "117,67,103 82,131,88 111,94,103 111,108,65 111,86,95 147,64,99 68,93,83"),
        (8, 10,
         "86,177,79 73,134,83 88,94,74 52,112,89 70,124,103 83,118,88 137,91,70",
         "86,75,98 131,20,106 151,52,98 120,49,93 101,62,114 101,64,105 114,96,101"),
        (8, 17,
         "94,187,81 83,123,84 102,110,81 103,172,94 107,70,99 116,97,83 119,51,88",
         "141,40,114 120,53,88 129,20,123 109,58,93 87,20,100 101,61,107 144,102,103"),
        (8, 24,
         "121,140,104 77,79,108 86,111,88 71,122,103 118,91,102 61,83,110 115,124,87",
         "124,50,106 122,79,101 118,97,109 138,28,104 141,56,99 168,71,111 121,48,98"),
        (9, 7,
         "88,112,84 111,121,89 67,120,113 80,87,103 117,120,96 114,125,100 123,158,95",
         "114,48,95 101,38,87 120,103,109 156,80,104 135,20,104 136,32,96 103,38,99"),
        (9, 14,
         "57,89,92 68,96,91 150,135,92 117,55,70 98,31,102 85,140,95 174,74,75",
         "101,111,121 97,129,115 128,125,89 126,68,83 102,117,110 128,57,115 97,83,88"),
        (9, 21,
         "92,113,104 135,140,120 88,33,84 88,90,99 105,98,82 129,125,86 94,98,84",
         "94,79,107 115,59,105 124,48,95 139,77,96 148,79,110 122,67,113 140,85,85"),
        (10, 5,
         "78,63,95 134,87,110 71,137,83 130,25,92 81,90,81 74,72,96 71,151,93",
         "119,69,92 93,66,105 100,118,111 63,86,100 110,85,100 105,54,103 126,70,100"),
        (10, 12,
         "103,66,87 155,61,89 129,46,92 71,24,99 124,61,105 137,137,87 120,153,94",
         "149,44,115 149,20,85 133,81,115 102,138,111 115,67,102 115,20,95 118,31,97"),
        (10, 26,
         "88,52,70 105,93,97 105,138,86 79,141,76 137,140,106 108,164,80 76,173,97",
         "162,108,105 161,63,90 128,34,116 128,43,96 113,49,98 109,66,100 101,80,89"),
    ]

    static func weeks(_ count: Int, now: Date, lastYear: Int = 0) -> [LocalCompetitionPresentation] {
        let calendar = try! CompetitionCalendar(timeZoneIdentifier: zone)
        return data.prefix(count).enumerated().map { index, week in
            let schedule = CompetitionSchedule(
                calendar: calendar,
                startDay: try! CompetitionDay(
                    era: 1, year: index < lastYear ? 2025 : 2026, month: week.month, day: week.day, timeZoneIdentifier: zone
                )
            )
            func rings(_ text: String) -> [[Double]] {
                text.split(separator: " ").map { $0.split(separator: ",").map { Double($0)! } }
            }
            let you = rings(week.you), sam = rings(week.sam)
            let days = try! calendar.sevenDayWindow(startingOn: schedule.startDay).enumerated().map { offset, day in
                var presentation = LocalCompetitionDayPresentation(
                    day: day,
                    ordinal: offset + 1,
                    ownerAcceptedPoints: you[offset].reduce(0, +),
                    ownerLatestAvailability: .observed,
                    opponentRevealedPoints: sam[offset].reduce(0, +),
                    scoringPolicy: .remoteWireV1
                )
                presentation.ownerRingPoints = you[offset]
                presentation.opponentRingPoints = sam[offset]
                return presentation
            }
            let userPoints = days.compactMap(\.ownerAcceptedPoints).reduce(0, +)
            let opponentPoints = days.compactMap(\.opponentRevealedPoints).reduce(0, +)
            let outcome: CompetitionOutcome = userPoints > opponentPoints ? .win
                : userPoints < opponentPoints ? .loss : .tie
            let completedAt = competitionScheduleBoundaries(schedule)!.end.addingTimeInterval(43_200)
            return LocalCompetitionPresentation(
                id: CompetitionID(UUID(uuidString: String(format: "A5000000-0000-4000-8000-0000000000%02X", index + 1))!),
                ownerDisplayName: "Beta Alice",
                opponentDisplayName: "Sam",
                opponentIdentity: samIdentity,
                lifecycle: index == count - 1
                    ? .completed(outcome: outcome, basis: .stableAcrossPostBoundaryReads, completedAt: completedAt)
                    : .archived(
                        outcome: outcome,
                        basis: .stableAcrossPostBoundaryReads,
                        completedAt: completedAt,
                        archivedAt: completedAt.addingTimeInterval(86_400)
                    ),
                acceptedConfiguration: LocalCompetitionAcceptedPresentation(schedule: schedule, difficulty: .balanced),
                userPoints: userPoints,
                opponentPoints: opponentPoints,
                days: days,
                currentDayOrdinal: nil,
                lastRefresh: nil,
                tally: nil,
                terminalResult: LocalCompetitionTerminalPresentation(
                    userPoints: userPoints,
                    opponentPoints: opponentPoints,
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                ),
                evaluatedAt: now,
                timeZoneIdentifier: zone
            )
        }
    }

    static func now(weeks: Int) -> Date {
        Date(timeIntervalSince1970: weeks >= 10 ? 1_794_081_600 : 1_789_758_000)
    }

    static func publication(weeks count: Int, lastYear: Int = 0) -> LocalCompetitionPublication {
        let date = now(weeks: count)
        return LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: Array(weeks(count, now: date, lastYear: lastYear).reversed()),
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: date,
            timeZoneIdentifier: zone,
            source: .remoteParticipants
        )
    }
}

enum CompetitionMonthFixture {
    static let samIdentity = "remote-profile:v1:c6000000-0000-4000-8000-000000000001"
    static let alexIdentity = "remote-profile:v1:c6000000-0000-4000-8000-000000000002"
    static let october = CompetitionRecapPeriod(year: 2026, month: 10)
    static let now = Date(timeIntervalSince1970: 1_793_584_800)
    private static let zone = "America/Los_Angeles"

    private static let data: [(month: Int, day: Int, sam: Bool, you: [Double], them: [Double])] = [
        (9, 20, true, [300, 320, 310, 280, 330, 300, 290], [330, 310, 320, 300, 340, 310, 300]),
        (10, 4, true, [380, 350, 360, 340, 400, 370, 330], [350, 360, 330, 350, 360, 340, 320]),
        (10, 11, true, [360, 340, 390, 350, 420, 380, 345], [370, 330, 360, 340, 380, 350, 330]),
        (10, 18, false, [340, 350, 330, 360, 345, 348, 345], [360, 370, 350, 380, 355, 365, 350]),
        (10, 25, true, [412, 365, 301, 434, 420, 330, 350], [394, 395, 329, 400, 362, 312, 310]),
    ]

    static func weeks() -> [LocalCompetitionPresentation] {
        let calendar = try! CompetitionCalendar(timeZoneIdentifier: zone)
        return data.enumerated().map { index, week in
            let schedule = CompetitionSchedule(
                calendar: calendar,
                startDay: try! CompetitionDay(
                    era: 1, year: 2026, month: week.month, day: week.day, timeZoneIdentifier: zone
                )
            )
            func split(_ points: Double) -> [Double] {
                let move = (points * 0.38).rounded(), exercise = (points * 0.28).rounded()
                return [move, exercise, points - move - exercise]
            }
            let days = try! calendar.sevenDayWindow(startingOn: schedule.startDay).enumerated().map { offset, day in
                var presentation = LocalCompetitionDayPresentation(
                    day: day,
                    ordinal: offset + 1,
                    ownerAcceptedPoints: week.you[offset],
                    ownerLatestAvailability: .observed,
                    opponentRevealedPoints: week.them[offset],
                    scoringPolicy: .remoteWireV1
                )
                presentation.ownerRingPoints = split(week.you[offset])
                presentation.opponentRingPoints = split(week.them[offset])
                return presentation
            }
            let userPoints = week.you.reduce(0, +)
            let opponentPoints = week.them.reduce(0, +)
            let outcome: CompetitionOutcome = userPoints > opponentPoints ? .win
                : userPoints < opponentPoints ? .loss : .tie
            let completedAt = competitionScheduleBoundaries(schedule)!.end.addingTimeInterval(43_200)
            return LocalCompetitionPresentation(
                id: CompetitionID(UUID(uuidString: String(format: "A6000000-0000-4000-8000-0000000000%02X", index + 1))!),
                ownerDisplayName: "Beta Alice",
                opponentDisplayName: week.sam ? "Sam" : "Alex",
                opponentIdentity: week.sam ? samIdentity : alexIdentity,
                lifecycle: index == data.count - 1
                    ? .completed(outcome: outcome, basis: .stableAcrossPostBoundaryReads, completedAt: completedAt)
                    : .archived(
                        outcome: outcome,
                        basis: .stableAcrossPostBoundaryReads,
                        completedAt: completedAt,
                        archivedAt: completedAt.addingTimeInterval(86_400)
                    ),
                acceptedConfiguration: LocalCompetitionAcceptedPresentation(schedule: schedule, difficulty: .balanced),
                userPoints: userPoints,
                opponentPoints: opponentPoints,
                days: days,
                currentDayOrdinal: nil,
                lastRefresh: nil,
                tally: nil,
                terminalResult: LocalCompetitionTerminalPresentation(
                    userPoints: userPoints,
                    opponentPoints: opponentPoints,
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completedAt
                ),
                evaluatedAt: now,
                timeZoneIdentifier: zone
            )
        }
    }

    static func publication() -> LocalCompetitionPublication {
        LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: Array(weeks().reversed()),
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: now,
            timeZoneIdentifier: zone,
            source: .remoteParticipants
        )
    }
}

private struct MultiUserCompetitionTransientRefreshTestLabView: View {
    @State private var store: StoreOf<MainTabFeature>?

    private static let competitionUUID = UUID(uuidString: "82000000-0000-4000-8000-00000000000E")!

    var body: some View {
        Group {
            if let store {
                MainTabView(store: store)
            } else {
                ProgressView()
            }
        }
        .task {
            guard store == nil else { return }
            store = try? await Self.makeStore()
        }
        .accessibilityIdentifier("multiuser.transient-refresh.root")
    }

    @MainActor
    private static func makeStore() async throws -> StoreOf<MainTabFeature> {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("transient-refresh-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let opponentID = UUID(uuidString: "81000000-0000-4000-8000-000000000002")!
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let calendar = try CompetitionCalendar(timeZoneIdentifier: "America/Los_Angeles")
        let realNow = Date.now
        let startInstant = realNow.addingTimeInterval(-3 * 86_400)
        var laCalendar = Calendar(identifier: .gregorian)
        laCalendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let comps = laCalendar.dateComponents([.era, .year, .month, .day], from: startInstant)
        let startDay = try CompetitionDay(
            era: comps.era ?? 1,
            year: comps.year!,
            month: comps.month!,
            day: comps.day!,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let startDayString = String(format: "%04d-%02d-%02d", startDay.year, startDay.month, startDay.day)
        let days = try calendar.sevenDayWindow(startingOn: startDay)
        let createdAt = try calendar.startOfDay(startDay).addingTimeInterval(-86_400)
        let acceptedAt = createdAt.addingTimeInterval(3_600)
        let deadline = try calendar.startOfDay(days[6]).addingTimeInterval(36 * 3_600)

        let server = TransientRefreshLabServer(
            competitionID: competitionUUID,
            ownerID: profile.id,
            opponentID: opponentID,
            startDayString: startDayString,
            createdAt: createdAt,
            acceptedAt: acceptedAt,
            deadline: deadline
        )
        let env = CompetitionEnvironmentClient.accelerated(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: realNow,
                    monotonic: MonotonicInstant(epochID: "transient-refresh-lab", nanoseconds: 1)
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: days.map { .missing(day: $0) },
                changes: []
            )
        )
        var client = CompetitionClient.remote(
            remoteAPI: server.api,
            environment: env,
            realtimeClient: server.realtimeClient,
            notificationPreferencesFactory: { _ in .constant(mutedOpponentIdentities: []) }
        )
        let reconcileAll = client.reconcileAll
        client.reconcileAll = { trigger in
            if trigger == .pullToRefresh { await server.recordPull() }
            return await reconcileAll(trigger)
        }
        try await client.mountAuthenticatedProfile(profile, paths)
        var initial = MainTabFeature.State()
        initial.competition.ownProfile = profile
        return Store(initialState: initial) {
            MainTabFeature()
        } withDependencies: {
            $0.competitionClient = client
            $0.competitionRoutingClient = CompetitionRoutingClient(
                routes: { AsyncStream { _ in } },
                enqueue: { _ in },
                consume: { _ in }
            )
            $0.permissionOnboardingClient = .inert
            $0.date = .constant(realNow)
        }
    }
}

private actor TransientRefreshLabServer {
    private let competitionID: UUID
    private let ownerID: UUID
    private let opponentID: UUID
    private let startDayString: String
    private let createdAt: Date
    private let acceptedAt: Date
    private let deadline: Date
    private let wakeStream: AsyncStream<CompetitionRealtimeWakeUp>
    private let wakeContinuation: AsyncStream<CompetitionRealtimeWakeUp>.Continuation
    private var pullCount = 0
    private var transientFailuresRemaining = 2
    private var scheduledWakeup = false

    init(
        competitionID: UUID,
        ownerID: UUID,
        opponentID: UUID,
        startDayString: String,
        createdAt: Date,
        acceptedAt: Date,
        deadline: Date
    ) {
        self.competitionID = competitionID
        self.ownerID = ownerID
        self.opponentID = opponentID
        self.startDayString = startDayString
        self.createdAt = createdAt
        self.acceptedAt = acceptedAt
        self.deadline = deadline
        let (stream, continuation) = AsyncStream<CompetitionRealtimeWakeUp>.makeStream()
        self.wakeStream = stream
        self.wakeContinuation = continuation
    }

    nonisolated var realtimeClient: CompetitionRealtimeClient {
        CompetitionRealtimeClient(
            wakeUps: { [wakeStream] _ in wakeStream },
            stop: { [wakeContinuation] in wakeContinuation.finish() }
        )
    }

    nonisolated var api: CompetitionRemoteAPI {
        let unused: @Sendable () throws -> Never = {
            throw CompetitionRemoteFailure.operationFailed
        }
        return CompetitionRemoteAPI(
            bootstrapProfile: { _ in try unused() },
            updateProfile: { _ in try unused() },
            listCompetitions: { [self] in try await self.listCompetitions() },
            fetchCompetition: { _ in try unused() },
            createInvite: { _ in try unused() },
            claimInvite: { _ in try unused() },
            appendScoreRevision: { _ in try unused() },
            submitAttestation: { _ in try unused() },
            fetchChanges: { [self] cursor, _ in try await self.fetchChanges(cursor: cursor) },
            registerInstallation: { _ in try unused() },
            removeInstallation: { _ in try unused() },
            requestAccountDeletion: { try unused() }
        )
    }

    private func descriptor(nextServerSequence: Int64) throws -> CompetitionDescriptor {
        try CompetitionDescriptor(
            competitionID: competitionID,
            creatorProfileID: ownerID,
            timeZoneIdentifier: "America/Los_Angeles",
            startDay: startDayString,
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: .active,
            invitationExpiresAt: createdAt.addingTimeInterval(48 * 3_600),
            bestAvailableDeadline: deadline,
            rematchParentID: nil,
            nextServerSequence: nextServerSequence,
            participants: [
                try CompetitionParticipantDescriptor(
                    profileID: ownerID,
                    role: .creator,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(id: ownerID, displayName: "Beta Alice")
                ),
                try CompetitionParticipantDescriptor(
                    profileID: opponentID,
                    role: .invitee,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(id: opponentID, displayName: "Andy")
                ),
            ]
        )
    }

    func recordPull() {
        pullCount += 1
    }

    private func listCompetitions() throws -> [CompetitionDescriptor] {
        [try descriptor(nextServerSequence: Int64(4 + min(pullCount, 2)))]
    }

    private func fetchChanges(cursor: CompetitionSynchronizationCursor) async throws -> CompetitionChangePage {
        if cursor.lastSeenServerSequence == 0 {
            return try CompetitionChangePage(
                competitionID: competitionID,
                afterServerSequence: 0,
                snapshotServerSequence: 3,
                nextServerSequence: 3,
                hasMore: false,
                changes: [
                    try CompetitionChange(
                        serverSequence: 1,
                        kind: .participantAdded,
                        entityID: ownerID,
                        occurredAt: createdAt,
                        payload: .participant(
                            try CompetitionParticipantChange(profileID: ownerID, role: .creator, state: .accepted)
                        )
                    ),
                    try CompetitionChange(
                        serverSequence: 2,
                        kind: .participantAdded,
                        entityID: opponentID,
                        occurredAt: acceptedAt,
                        payload: .participant(
                            try CompetitionParticipantChange(profileID: opponentID, role: .invitee, state: .accepted)
                        )
                    ),
                    try CompetitionChange(
                        serverSequence: 3,
                        kind: .competitionLifecycleChanged,
                        entityID: competitionID,
                        occurredAt: acceptedAt,
                        payload: .lifecycle(
                            try CompetitionLifecycleChange(
                                lifecycle: .scheduled,
                                timeZoneIdentifier: "America/Los_Angeles",
                                startDay: startDayString,
                                bestAvailableDeadline: deadline,
                                scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity
                            )
                        )
                    ),
                ]
            )
        }

        if cursor.lastSeenServerSequence == 3 && transientFailuresRemaining > 0 {
            transientFailuresRemaining -= 1
            if !scheduledWakeup {
                scheduledWakeup = true
                let wakeContinuation = self.wakeContinuation
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    wakeContinuation.yield(CompetitionRealtimeWakeUp(reason: .subscribed, serverCursorHint: 4))
                }
            }
            throw CompetitionRemoteFailure.unauthenticated
        }

        if cursor.lastSeenServerSequence == 3 {
            return try CompetitionChangePage(
                competitionID: competitionID,
                afterServerSequence: 3,
                snapshotServerSequence: 4,
                nextServerSequence: 4,
                hasMore: false,
                changes: [
                    try CompetitionChange(
                        serverSequence: 4,
                        kind: .profilePresentationChanged,
                        entityID: opponentID,
                        occurredAt: acceptedAt.addingTimeInterval(60),
                        payload: .profilePresentation(
                            try CompetitionProfilePresentationChange(profileID: opponentID, displayName: "Andy")
                        )
                    ),
                ]
            )
        }

        throw CompetitionRemoteFailure.operationFailed
    }
}

#endif
