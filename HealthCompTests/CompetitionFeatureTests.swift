import CompetitionCore
import ComposableArchitecture
import XCTest
@testable import HealthComp

final class CompetitionFeatureTests: XCTestCase {
    @MainActor
    func testPublicationAcceptsOnlyStrictlyNewerRevisions() async {
        let revisionTwo = publication(revision: 2)
        let revisionOne = publication(revision: 1)
        let duplicateRevisionTwo = publication(revision: 2)
        let revisionThree = publication(revision: 3)
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        }

        await store.send(.publication(revisionTwo)) {
            $0.publication = revisionTwo
        }
        await store.send(.publication(revisionOne))
        await store.send(.publication(duplicateRevisionTwo))
        await store.send(.publication(revisionThree)) {
            $0.publication = revisionThree
        }
    }

    @MainActor
    func testRepeatedTaskKeepsOneActiveReducerSubscription() async {
        let harness = CompetitionReducerStreamHarness()
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = harness.client
        }

        await store.send(.task)
        await harness.waitForActiveSubscriberCount(1)
        XCTAssertEqual(harness.startCount, 1)

        await store.send(.task)
        await harness.waitForStartCount(2)
        await harness.waitForActiveSubscriberCount(1)

        await store.send(.stop)
        await harness.waitForActiveSubscriberCount(0)
        await store.finish()

        XCTAssertEqual(harness.stopCount, 1)
        XCTAssertEqual(
            harness.events,
            [
                .streamStarted,
                .streamCancelled,
                .streamStarted,
                .streamCancelled,
                .clientStopped,
            ]
        )
    }

    @MainActor
    func testTaskConsumesCanonicalStartStream() async {
        let harness = CompetitionReducerStreamHarness()
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = harness.client
        }
        let first = publication(revision: 1)
        let second = publication(revision: 2)

        await store.send(.task)
        await harness.waitForActiveSubscriberCount(1)
        harness.publish(first)
        await store.receive(.publication(first)) {
            $0.publication = first
        }
        harness.publish(second)
        await store.receive(.publication(second)) {
            $0.publication = second
        }

        await store.send(.stop)
        await store.finish()
    }

    @MainActor
    func testTaskLoadsPersistedMutedOpponentIdentities() async {
        let identity = LocalCompetitionIdentity.opponentIdentity
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.loadMutedOpponentIdentities = { [identity] in [identity] }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.task)
        await store.receive(.mutePreferencesLoaded([identity])) {
            $0.mutedOpponentIdentities = [identity]
        }
        await store.finish()
    }

    @MainActor
    func testMuteOptimisticallyUpdatesAndGuardsStableOpponentIdentity()
        async {
        let identity = LocalCompetitionIdentity.opponentIdentity
        let gate = CompetitionMutePreferenceGate()
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.setNotificationMuted = { identity, isMuted in
            try await gate.setMuted(identity, isMuted)
        }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.muteTapped(identity)) {
            $0.mutedOpponentIdentities.insert(identity)
            $0.muteOpponentIdentitiesInFlight.insert(identity)
        }
        await gate.waitForCallCount(1)
        await store.send(.muteTapped(identity))
        let callCount = await gate.callCount
        XCTAssertEqual(callCount, 1)
        await gate.release()
        await store.receive(
            .muteFinished(identity, isMuted: true, succeeded: true)
        ) {
            $0.muteOpponentIdentitiesInFlight.remove(identity)
        }
        await store.finish()
    }

    @MainActor
    func testAnEarlierMuteReadKeepsTheChangeStillSaving() async {
        let store = TestStore(initialState: CompetitionFeature.State(
            mutedOpponentIdentities: ["sam"],
            muteOpponentIdentitiesInFlight: ["sam"]
        )) {
            CompetitionFeature()
        }
        await store.send(.mutePreferencesLoaded(["jo"])) {
            $0.mutedOpponentIdentities = ["jo", "sam"]
        }
    }

    @MainActor
    func testMutePersistenceFailureRollsBackOptimisticState() async {
        let identity = LocalCompetitionIdentity.opponentIdentity
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.setNotificationMuted = { _, _ in
            throw CompetitionFeatureFixtureError.preferenceWriteFailed
        }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.muteTapped(identity)) {
            $0.mutedOpponentIdentities.insert(identity)
            $0.muteOpponentIdentitiesInFlight.insert(identity)
        }
        await store.receive(
            .muteFinished(identity, isMuted: true, succeeded: false)
        ) {
            $0.mutedOpponentIdentities.remove(identity)
            $0.muteOpponentIdentitiesInFlight.remove(identity)
            $0.muteSaveFailures[identity] = true
        }
        await store.finish()
    }

    @MainActor
    func testMuteLoadFailureIsSeparateAndClearsOnNextEqualLoad() async {
        let fails = LockIsolated(true)
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.loadMutedOpponentIdentities = {
            if fails.value {
                throw CompetitionFeatureFixtureError.preferenceWriteFailed
            }
            return []
        }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.task)
        await store.receive(.mutePreferencesLoaded(nil)) {
            $0.mutePreferencesLoadFailed = true
        }
        await store.finish()

        fails.setValue(false)
        await store.send(.task)
        await store.receive(.mutePreferencesLoaded([])) {
            $0.mutePreferencesLoadFailed = false
        }
        await store.finish()
    }

    @MainActor
    func testNotificationChoicesChangedReconcilesNotifications() async {
        let reconciles = LockIsolated(0)
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.reconcileNotifications = {
            reconciles.withValue { $0 += 1 }
        }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.notificationChoicesChanged)
        await store.finish()
        XCTAssertEqual(reconciles.value, 1)
    }

    @MainActor
    func testSuccessfulMuteAfterLoadFailureClearsTheLoadFailure() async {
        let identity = LocalCompetitionIdentity.opponentIdentity
        let stored = LockIsolated<Set<String>?>(nil)
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.loadMutedOpponentIdentities = {
            guard let value = stored.value else {
                throw CompetitionFeatureFixtureError.preferenceWriteFailed
            }
            return value
        }
        client.setNotificationMuted = { identity, isMuted in
            stored.setValue(isMuted ? [identity] : [])
        }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.task)
        await store.receive(.mutePreferencesLoaded(nil)) {
            $0.mutePreferencesLoadFailed = true
        }
        await store.finish()

        await store.send(.muteTapped(identity)) {
            $0.mutedOpponentIdentities.insert(identity)
            $0.muteOpponentIdentitiesInFlight.insert(identity)
        }
        await store.receive(.muteFinished(identity, isMuted: true, succeeded: true)) {
            $0.muteOpponentIdentitiesInFlight.remove(identity)
        }
        await store.receive(.mutePreferencesLoaded([identity])) {
            $0.mutePreferencesLoadFailed = false
        }
        await store.finish()
    }

    @MainActor
    func testSceneBecomingActiveRetriesAFailedMuteLoad() async {
        let fails = LockIsolated(true)
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.loadMutedOpponentIdentities = {
            if fails.value {
                throw CompetitionFeatureFixtureError.preferenceWriteFailed
            }
            return []
        }
        let store = TestStore(
            initialState: CompetitionFeature.State(mutePreferencesLoadFailed: true)
        ) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        fails.setValue(false)
        await store.send(.sceneBecameActive)
        await store.receive(.mutePreferencesLoaded([])) {
            $0.mutePreferencesLoadFailed = false
        }
        await store.finish()
    }

    @MainActor
    func testRetappingClearsOnlyThatPersonsSaveFailure() async {
        let client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        let store = TestStore(
            initialState: CompetitionFeature.State(
                muteSaveFailures: ["a": true, "b": false]
            )
        ) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.muteTapped("a")) {
            $0.mutedOpponentIdentities.insert("a")
            $0.muteOpponentIdentitiesInFlight.insert("a")
            $0.muteSaveFailures = ["b": false]
        }
        await store.receive(.muteFinished("a", isMuted: true, succeeded: true)) {
            $0.muteOpponentIdentitiesInFlight.remove("a")
        }
        await store.finish()
    }

    @MainActor
    func testDeleteUsesPerIDGuardUntilCanonicalRevisionAcknowledgesIt()
        async {
        let id = CompetitionID(
            UUID(uuidString: "EAD172F8-531D-4327-823D-E82A4F69602A")!
        )
        let current = publication(revision: 1)
        let returned = publication(revision: 2)
        let recorder = CompetitionDeleteRecorder(returning: returned)
        var client = CompetitionReducerClientRecorder().client(
            returning: returned
        )
        client.delete = { id in await recorder.delete(id) }
        let store = TestStore(
            initialState: CompetitionFeature.State(publication: current)
        ) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.deleteTapped(id)) {
            $0.commandIDsInFlight.insert(id)
        }
        await store.receive(.commandFinished(id, expectedRevision: 2)) {
            $0.commandExpectedPublicationRevisions[id] = 2
        }
        await store.send(.deleteTapped(id))
        let deletedIDs = await recorder.deletedIDs
        XCTAssertEqual(deletedIDs, [id])
        await store.send(.publication(returned)) {
            $0.publication = returned
            $0.commandIDsInFlight.remove(id)
            $0.commandExpectedPublicationRevisions[id] = nil
        }
        await store.finish()
    }

    @MainActor
    func testNotificationAuthorizationIsRequestedOnlyByExplicitIntent()
        async {
        let recorder = CompetitionAuthorizationRecorder()
        var client = CompetitionReducerClientRecorder().client(
            returning: publication(revision: 1)
        )
        client.requestNotificationAuthorization = {
            await recorder.request()
            return .authorized
        }
        let store = TestStore(
            initialState: CompetitionFeature.State(
                notificationAuthorizationState: .notDetermined
            )
        ) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        let initialRequestCount = await recorder.requestCount
        XCTAssertEqual(initialRequestCount, 0)
        await store.send(.enableNotificationsTapped) {
            $0.notificationAuthorizationRequestIsInFlight = true
        }
        await store.receive(
            .notificationAuthorizationRequestFinished(.authorized)
        ) {
            $0.notificationAuthorizationState = .authorized
            $0.notificationAuthorizationRequestIsInFlight = false
        }
        let finalRequestCount = await recorder.requestCount
        XCTAssertEqual(finalRequestCount, 1)
        await store.finish()
    }

    @MainActor
    func testCommandsCallClientAndIgnoreReturnedPublications() async {
        let recorder = CompetitionReducerClientRecorder()
        let returned = publication(revision: 99)
        let client = recorder.client(returning: returned)
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }
        let id = CompetitionID(
            UUID(uuidString: "EAD172F8-531D-4327-823D-E82A4F696026")!
        )

        await store.send(.acceptTapped(id)) {
            $0.commandIDsInFlight.insert(id)
        }
        await store.receive(.commandFinished(id, expectedRevision: 99)) {
            $0.commandExpectedPublicationRevisions[id] = 99
        }
        await store.send(.publication(returned)) {
            $0.publication = returned
            $0.commandIDsInFlight.remove(id)
            $0.commandExpectedPublicationRevisions[id] = nil
        }
        await store.send(.declineTapped(id)) {
            $0.commandIDsInFlight.insert(id)
        }
        await store.receive(.commandFinished(id, expectedRevision: 99)) {
            $0.commandIDsInFlight.remove(id)
        }
        await store.send(.archiveTapped(id)) {
            $0.commandIDsInFlight.insert(id)
        }
        await store.receive(.commandFinished(id, expectedRevision: 99)) {
            $0.commandIDsInFlight.remove(id)
        }
        await store.send(.rematchTapped(id)) {
            $0.commandIDsInFlight.insert(id)
        }
        await store.receive(.commandFinished(id, expectedRevision: 99)) {
            $0.commandIDsInFlight.remove(id)
        }
        let reinviteID = LocalCompetitionIdentity.bootstrapCompetitionID
        await store.send(.reinviteTapped) {
            $0.commandIDsInFlight.insert(reinviteID)
        }
        await store.receive(
            .commandFinished(reinviteID, expectedRevision: 99)
        ) {
            $0.commandIDsInFlight.remove(reinviteID)
        }
        await store.finish()

        XCTAssertEqual(store.state.publication, returned)
        XCTAssertEqual(
            recorder.invocations,
            [.accept(id), .decline(id), .archive(id), .rematch(id), .reinvite]
        )
    }

    @MainActor
    func testPerIDCommandGuardSuppressesDoubleTapUntilCommandFinishes() async {
        let returned = publication(revision: 99)
        let gate = CompetitionBlockingCommandGate()
        let recorder = CompetitionReducerClientRecorder()
        var client = recorder.client(returning: returned)
        client.accept = { id in
            await gate.run(id: id, returning: returned)
        }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }
        let firstID = CompetitionID(
            UUID(uuidString: "EAD172F8-531D-4327-823D-E82A4F696027")!
        )
        let secondID = CompetitionID(
            UUID(uuidString: "EAD172F8-531D-4327-823D-E82A4F696028")!
        )

        await store.send(.acceptTapped(firstID)) {
            $0.commandIDsInFlight = [firstID]
        }
        await gate.waitForCallCount(1)
        await store.send(.rematchTapped(firstID))
        let blockedCallCount = await gate.callCount
        XCTAssertEqual(blockedCallCount, 1)

        await store.send(.declineTapped(secondID)) {
            $0.commandIDsInFlight.insert(secondID)
        }
        await store.receive(
            .commandFinished(secondID, expectedRevision: 99)
        ) {
            $0.commandExpectedPublicationRevisions[secondID] = 99
        }
        await store.send(.publication(returned)) {
            $0.publication = returned
            $0.commandIDsInFlight.remove(secondID)
            $0.commandExpectedPublicationRevisions[secondID] = nil
        }
        XCTAssertEqual(recorder.invocations, [.decline(secondID)])

        await gate.release()
        await store.receive(
            .commandFinished(firstID, expectedRevision: 99)
        ) {
            $0.commandIDsInFlight.remove(firstID)
        }
        await store.finish()
    }

    @MainActor
    func testCommandStaysGuardedUntilReturnedRevisionArrivesOnCanonicalStream() async {
        let id = CompetitionID(
            UUID(uuidString: "EAD172F8-531D-4327-823D-E82A4F696029")!
        )
        let recorder = CompetitionReducerClientRecorder()
        let current = publication(revision: 1)
        let next = publication(revision: 2)
        let store = TestStore(
            initialState: CompetitionFeature.State(publication: current)
        ) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = recorder.client(returning: next)
        }

        await store.send(.acceptTapped(id)) {
            $0.commandIDsInFlight.insert(id)
        }
        await store.receive(.commandFinished(id, expectedRevision: 2)) {
            $0.commandExpectedPublicationRevisions[id] = 2
        }
        await store.send(.acceptTapped(id))
        XCTAssertEqual(recorder.invocations, [.accept(id)])

        await store.send(.publication(next)) {
            $0.publication = next
            $0.commandIDsInFlight.remove(id)
            $0.commandExpectedPublicationRevisions[id] = nil
        }
        await store.finish()
    }

    @MainActor
    func testRefreshAndLifecycleActionsForwardExactTriggers() async {
        let recorder = CompetitionReducerClientRecorder()
        let client = recorder.client(returning: publication(revision: 1))
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.pullToRefresh)
        await store.send(.sceneBecameActive)
        await store.send(.timeZoneChanged)
        await store.finish()

        XCTAssertNil(store.state.publication)
        XCTAssertEqual(
            recorder.invocations,
            [
                .reconcile(.pullToRefresh),
                .reconcile(.foreground),
                .reconcile(.timeZoneChange),
            ]
        )
    }

    @MainActor
    func testSceneBecameActiveRereadsNotificationAuthorization() async {
        var client = CompetitionReducerClientRecorder()
            .client(returning: publication(revision: 1))
        client.loadNotificationAuthorizationState = { .denied }
        let store = TestStore(
            initialState: CompetitionFeature.State(
                notificationAuthorizationState: .authorized
            )
        ) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.sceneBecameActive)
        await store.receive(.notificationAuthorizationLoaded(.denied)) {
            $0.notificationAuthorizationState = .denied
        }
        await store.finish()
    }

    func testScoreVisibilityBeginsOnlyWhenDayOneStarts() {
        let pendingDate = Date(timeIntervalSinceReferenceDate: 1)
        XCTAssertFalse(
            competitionShouldShowScores(
                .pending(
                    direction: .outgoing,
                    createdAt: pendingDate,
                    expiresAt: nil
                )
            )
        )
        XCTAssertFalse(competitionShouldShowScores(.scheduled))
        XCTAssertTrue(competitionShouldShowScores(.active(dayOrdinal: 1)))
        XCTAssertTrue(competitionShouldShowScores(.endsToday))
        XCTAssertTrue(
            competitionShouldShowScores(.tallying(startedAt: pendingDate))
        )
    }

    func testMuteTargetsEachMatchOpponentOnlyWhenNotificationsAreAllowed() {
        func match(_ opponentIdentity: String) -> LocalCompetitionPresentation {
            LocalCompetitionPresentation(
                id: CompetitionID(UUID()),
                ownerDisplayName: "Naren",
                opponentDisplayName: "Hermes",
                opponentIdentity: opponentIdentity,
                lifecycle: .scheduled,
                acceptedConfiguration: nil,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                lastRefresh: nil,
                tally: nil,
                terminalResult: nil
            )
        }
        let hermes = RemoteCompetitionOpponentIdentity.identity(for: UUID())
        let priya = RemoteCompetitionOpponentIdentity.identity(for: UUID())
        let waitingForCompetitor = match("remote-profile:v1:pending")

        XCTAssertEqual(
            competitionMuteIdentity(match(hermes), authorization: .authorized),
            hermes
        )
        XCTAssertEqual(
            competitionMuteIdentity(match(priya), authorization: .provisional),
            priya
        )
        XCTAssertNil(
            competitionMuteIdentity(
                waitingForCompetitor,
                authorization: .authorized
            )
        )
        let notificationsOff: [CompetitionNotificationAuthorizationState?] = [
            .notDetermined,
            .denied,
            nil,
        ]
        for authorization in notificationsOff {
            XCTAssertNil(
                competitionMuteIdentity(
                    match(hermes),
                    authorization: authorization
                )
            )
        }
    }

    @MainActor
    func testChallengeAgainPrefillsSheet() async {
        let profileID = UUID(uuidString: "85000000-0000-4000-8000-000000000001")!
        let closedID = CompetitionID(UUID(uuidString: "85000000-0000-4000-8000-000000000002")!)
        let anonymousID = CompetitionID(UUID(uuidString: "85000000-0000-4000-8000-000000000003")!)
        func closed(_ id: CompetitionID, identity: String) -> LocalCompetitionPresentation {
            LocalCompetitionPresentation(
                id: id,
                ownerDisplayName: "Naren",
                opponentDisplayName: "Sam",
                opponentIdentity: identity,
                lifecycle: .expired(at: Date(timeIntervalSince1970: 0), direction: .outgoing),
                acceptedConfiguration: nil,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                lastRefresh: nil,
                tally: nil,
                terminalResult: nil
            )
        }
        func publication(_ source: CompetitionPublicationSource) -> LocalCompetitionPublication {
            LocalCompetitionPublication(
                publicationRevision: 1,
                dashboard: LocalCompetitionDashboard(
                    competitions: [
                        closed(closedID, identity: RemoteCompetitionOpponentIdentity.identity(for: profileID)),
                        closed(anonymousID, identity: "remote-profile:v1:pending"),
                    ],
                    awards: [],
                    issues: [],
                    hiddenTerminalCompetitionCount: 0
                ),
                source: source
            )
        }
        let store = TestStore(
            initialState: CompetitionFeature.State(
                publication: publication(.remoteParticipants),
                inviteCreations: [.sheet: CompetitionFeature.InviteCreation(
                    recipient: .profile(UUID()), idempotencyKey: UUID(), status: .creating
                )]
            )
        ) {
            CompetitionFeature()
        }

        await store.send(.challengeSheetDismissed) {
            $0.inviteCreations = [:]
        }
        await store.send(.challengeAgainTapped(closedID)) {
            $0.inviteRecipient = .init(AuthenticatedProfile(id: profileID, displayName: "Sam"))
            $0.inviteRecipientCode = profileID.uuidString.lowercased()
        }
        XCTAssertEqual(store.state.challengeSheetStatus, .ready)
        await store.send(.challengeAgainTapped(anonymousID))

        let fixture = TestStore(
            initialState: CompetitionFeature.State(publication: publication(.simulatedFixture))
        ) {
            CompetitionFeature()
        }
        await fixture.send(.challengeAgainTapped(closedID))
    }

    private func publication(revision: UInt64) -> LocalCompetitionPublication {
        LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: LocalCompetitionDashboard(
                competitions: [],
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            )
        )
    }
}

final class CompetitionReducerStreamHarness: @unchecked Sendable {
    enum Event: Equatable {
        case streamStarted
        case streamCancelled
        case clientStopped
    }

    private struct State {
        var continuations: [
            UUID: AsyncStream<LocalCompetitionPublication>.Continuation
        ] = [:]
        var startCount = 0
        var stopCount = 0
        var events: [Event] = []
    }

    private let lock = NSLock()
    private var state = State()

    var activeSubscriberCount: Int {
        lock.withLock { state.continuations.count }
    }

    var startCount: Int {
        lock.withLock { state.startCount }
    }

    var stopCount: Int {
        lock.withLock { state.stopCount }
    }

    var events: [Event] {
        lock.withLock { state.events }
    }

    var client: CompetitionClient {
        CompetitionClient(
            start: { [weak self] in self?.stream() ?? Self.finishedStream() },
            updates: { Self.finishedStream() },
            reconcileAll: { _ in Self.emptyPublication },
            accept: { _ in Self.emptyPublication },
            decline: { _ in Self.emptyPublication },
            archive: { _ in Self.emptyPublication },
            rematch: { _ in Self.emptyPublication },
            reinvite: { Self.emptyPublication },
            waitUntil: { _ in },
            stop: { [weak self] in
                self?.lock.withLock {
                    self?.state.stopCount += 1
                    self?.state.events.append(.clientStopped)
                }
            }
        )
    }

    func publish(_ publication: LocalCompetitionPublication) {
        let continuations = lock.withLock {
            Array(state.continuations.values)
        }
        for continuation in continuations {
            continuation.yield(publication)
        }
    }

    func waitForActiveSubscriberCount(_ count: Int) async {
        for _ in 0..<1_000 where activeSubscriberCount != count {
            await Task.yield()
        }
        XCTAssertEqual(activeSubscriberCount, count)
    }

    func waitForStartCount(_ count: Int) async {
        for _ in 0..<1_000 where startCount != count {
            await Task.yield()
        }
        XCTAssertEqual(startCount, count)
    }

    private func stream() -> AsyncStream<LocalCompetitionPublication> {
        let token = UUID()
        return AsyncStream { continuation in
            lock.withLock {
                state.startCount += 1
                state.events.append(.streamStarted)
                state.continuations[token] = continuation
            }
            continuation.onTermination = { [weak self] _ in
                self?.lock.withLock {
                    self?.state.continuations[token] = nil
                    self?.state.events.append(.streamCancelled)
                }
            }
        }
    }

    private static func finishedStream() -> AsyncStream<LocalCompetitionPublication> {
        AsyncStream { $0.finish() }
    }

    private static let emptyPublication = LocalCompetitionPublication(
        publicationRevision: 0,
        dashboard: LocalCompetitionDashboard(
            competitions: [],
            awards: [],
            issues: [],
            hiddenTerminalCompetitionCount: 0
        )
    )
}

private final class CompetitionReducerClientRecorder: @unchecked Sendable {
    enum Invocation: Equatable {
        case accept(CompetitionID)
        case decline(CompetitionID)
        case archive(CompetitionID)
        case rematch(CompetitionID)
        case reinvite
        case reconcile(ActivityRefreshTrigger)
    }

    private let lock = NSLock()
    private var values: [Invocation] = []

    var invocations: [Invocation] {
        lock.withLock { values }
    }

    func client(
        returning publication: LocalCompetitionPublication
    ) -> CompetitionClient {
        CompetitionClient(
            start: { AsyncStream { $0.finish() } },
            updates: { AsyncStream { $0.finish() } },
            reconcileAll: { [weak self] trigger in
                self?.append(.reconcile(trigger))
                return publication
            },
            accept: { [weak self] id in
                self?.append(.accept(id))
                return publication
            },
            decline: { [weak self] id in
                self?.append(.decline(id))
                return publication
            },
            archive: { [weak self] id in
                self?.append(.archive(id))
                return publication
            },
            rematch: { [weak self] id in
                self?.append(.rematch(id))
                return publication
            },
            reinvite: { [weak self] in
                self?.append(.reinvite)
                return publication
            },
            waitUntil: { _ in },
            stop: {}
        )
    }

    private func append(_ invocation: Invocation) {
        lock.withLock { values.append(invocation) }
    }
}

private actor CompetitionBlockingCommandGate {
    private var calls: [CompetitionID] = []
    private var callWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    var callCount: Int { calls.count }

    func run(
        id: CompetitionID,
        returning publication: LocalCompetitionPublication
    ) async -> LocalCompetitionPublication {
        calls.append(id)
        let waiters = callWaiters
        callWaiters.removeAll()
        waiters.forEach { $0.resume() }
        await withCheckedContinuation { continuation in
            releaseWaiters.append(continuation)
        }
        return publication
    }

    func waitForCallCount(_ count: Int) async {
        while calls.count < count {
            await withCheckedContinuation { continuation in
                callWaiters.append(continuation)
            }
        }
    }

    func release() {
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private enum CompetitionFeatureFixtureError: Error {
    case preferenceWriteFailed
}

private actor CompetitionMutePreferenceGate {
    private var calls: [(String, Bool)] = []
    private var callWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    var callCount: Int { calls.count }

    func setMuted(_ identity: String, _ isMuted: Bool) async throws {
        calls.append((identity, isMuted))
        let waiters = callWaiters
        callWaiters.removeAll()
        waiters.forEach { $0.resume() }
        await withCheckedContinuation { continuation in
            releaseWaiters.append(continuation)
        }
    }

    func waitForCallCount(_ count: Int) async {
        while calls.count < count {
            await withCheckedContinuation { continuation in
                callWaiters.append(continuation)
            }
        }
    }

    func release() {
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private actor CompetitionDeleteRecorder {
    private let publication: LocalCompetitionPublication
    private(set) var deletedIDs: [CompetitionID] = []

    init(returning publication: LocalCompetitionPublication) {
        self.publication = publication
    }

    func delete(_ id: CompetitionID) -> LocalCompetitionPublication {
        deletedIDs.append(id)
        return publication
    }
}

private actor CompetitionAuthorizationRecorder {
    private(set) var requestCount = 0

    func request() {
        requestCount += 1
    }
}

extension CompetitionFeatureTests {
    @MainActor
    func testPracticeStartTracksTheCommandUntilItsPublication() async {
        let returned = publication(revision: 5)
        let targets = LockIsolated<[PracticeStartTarget]>([])
        var client = CompetitionReducerClientRecorder().client(returning: returned)
        client.startPractice = { target in
            targets.withValue { $0.append(target) }
            return returned
        }
        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }
        let id = PracticeMatch.startCommandID

        await store.send(.practiceStartTapped(.bot(.challenging))) {
            $0.commandIDsInFlight.insert(id)
        }
        await store.receive(.commandFinished(id, expectedRevision: 5)) {
            $0.commandExpectedPublicationRevisions[id] = 5
        }
        await store.send(.practiceStartTapped(.bot(.relaxed)))
        await store.send(.publication(returned)) {
            $0.publication = returned
            $0.commandIDsInFlight.remove(id)
            $0.commandExpectedPublicationRevisions[id] = nil
        }
        await store.finish()
        XCTAssertEqual(targets.value, [.bot(.challenging)])
    }

    func testAppIconBadgeCountsPendingIncomingChallengesAndOptionalFriendRequests() throws {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let future = now.addingTimeInterval(3_600)
        let past = now.addingTimeInterval(-60)

        func duel(_ lifecycle: LocalCompetitionLifecyclePresentation) -> LocalCompetitionPresentation {
            LocalCompetitionPresentation(
                id: CompetitionID(UUID()),
                ownerDisplayName: "You",
                opponentDisplayName: "Opponent",
                lifecycle: lifecycle,
                acceptedConfiguration: nil,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                lastRefresh: nil,
                tally: nil,
                terminalResult: nil,
                evaluatedAt: now
            )
        }

        func group(
            lifecycle: LocalCompetitionLifecyclePresentation,
            viewerInvite: GroupMatchInviteState
        ) throws -> GroupMatchPresentation {
            let viewerSeatID = UUID()
            return try GroupMatchPresentation(
                id: CompetitionID(UUID()),
                lifecycle: lifecycle,
                format: .threeWay,
                seats: [
                    GroupMatchSeat(id: UUID(), number: 1, name: "Host", occupant: .person(profileID: UUID(), invite: .accepted)),
                    GroupMatchSeat(id: viewerSeatID, number: 2, name: "You", occupant: .person(profileID: UUID(), invite: viewerInvite)),
                    GroupMatchSeat(id: UUID(), number: 3, name: "Third", occupant: .person(profileID: UUID(), invite: .invited)),
                ],
                viewerSeatID: viewerSeatID
            )
        }

        let publication = LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: [
                    duel(.pending(direction: .incoming, createdAt: past, expiresAt: future)),
                    duel(.pending(direction: .incoming, createdAt: past, expiresAt: past)),
                    duel(.pending(direction: .outgoing, createdAt: past, expiresAt: future)),
                    duel(.scheduled),
                ],
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0,
                groupMatches: [
                    try group(lifecycle: .pending(direction: .incoming, createdAt: past, expiresAt: future), viewerInvite: .invited),
                    try group(lifecycle: .pending(direction: .incoming, createdAt: past, expiresAt: future), viewerInvite: .accepted),
                    try group(lifecycle: .pending(direction: .incoming, createdAt: past, expiresAt: past), viewerInvite: .invited),
                    try group(lifecycle: .pending(direction: .outgoing, createdAt: past, expiresAt: future), viewerInvite: .accepted),
                ]
            ),
            evaluatedAt: now,
            source: .remoteParticipants
        )

        XCTAssertEqual(
            CompetitionAppIconBadge.count(
                publication: publication,
                incomingFriendRequests: 3,
                switchedOffChoices: []
            ),
            5
        )
        XCTAssertEqual(
            CompetitionAppIconBadge.count(
                publication: publication,
                incomingFriendRequests: 3,
                switchedOffChoices: [.friendRequest]
            ),
            2
        )
    }

    @MainActor
    func testAppIconBadgeWaitsForFriendsAndUpdatesOnToggleAndChanges() async {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let incomingChallenge = LocalCompetitionPresentation(
            id: CompetitionID(UUID()),
            ownerDisplayName: "You",
            opponentDisplayName: "Alex",
            lifecycle: .pending(direction: .incoming, createdAt: now, expiresAt: now.addingTimeInterval(3_600)),
            acceptedConfiguration: nil,
            userPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            lastRefresh: nil,
            tally: nil,
            terminalResult: nil,
            evaluatedAt: now
        )
        let remoteWithChallenge = LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: [incomingChallenge],
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: now,
            source: .remoteParticipants
        )
        let remoteEmpty = LocalCompetitionPublication(
            publicationRevision: 2,
            dashboard: LocalCompetitionDashboard(
                competitions: [],
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: now,
            source: .remoteParticipants,
            friendsRevision: 1
        )
        let requester = FriendPerson(id: UUID(), displayName: "Sam", username: "sam", relationship: .incoming)
        let badges = LockIsolated<[Int]>([])
        let switchedOff = LockIsolated<Set<CompetitionNotificationChoice>>([])
        var client = CompetitionReducerClientRecorder().client(returning: remoteWithChallenge)
        client.setAppIconBadgeCount = { count in
            badges.withValue { $0.append(count) }
        }
        client.switchedOffNotificationChoices = { switchedOff.value }
        client.listFriends = { FriendsList(incoming: [requester]) }

        let store = TestStore(initialState: CompetitionFeature.State()) {
            CompetitionFeature()
        } withDependencies: {
            $0.competitionClient = client
        }

        await store.send(.publication(remoteWithChallenge)) {
            $0.publication = remoteWithChallenge
        }
        await store.finish()
        XCTAssertEqual(badges.value, [])

        await store.send(.friends(.loaded(FriendsList(incoming: [requester])))) {
            $0.friends.merge(FriendsList(incoming: [requester]))
        }
        await store.finish()
        XCTAssertEqual(badges.value, [2])

        switchedOff.setValue([.friendRequest])
        await store.send(.notificationChoicesChanged)
        await store.finish()
        XCTAssertEqual(badges.value, [2, 1])

        switchedOff.setValue([])
        await store.send(.notificationChoicesChanged)
        await store.finish()
        XCTAssertEqual(badges.value, [2, 1, 2])

        await store.send(.publication(remoteEmpty)) {
            $0.publication = remoteEmpty
        }
        await store.receive(.friends(.requested))
        await store.receive(.friends(.loaded(FriendsList(incoming: [requester])))) {
            $0.loadedFriendsRevision = 1
        }
        await store.finish()
        XCTAssertEqual(badges.value.last, 1)
    }
}
