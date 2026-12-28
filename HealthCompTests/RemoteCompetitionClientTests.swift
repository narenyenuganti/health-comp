import CompetitionCore
import ComposableArchitecture
import Foundation
import XCTest

@testable import HealthComp

final class RemoteCompetitionClientTests: XCTestCase {
    func testLiveClientMountsWhenAPNsEnvironmentIsUnavailable() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "7f000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let provider = SupabaseClientProvider {
            throw SupabaseConfigurationError.missingURL
        }
        let client = CompetitionClient.live(
            provider: provider,
            installationEnvironment: nil
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        await client.stop()
    }

    func testAuthenticatedProfileTeardownRemovesRegisteredInstallation()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "80000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let installations = RemoteCompetitionInstallationProbe()
        let registration = RemoteCompetitionPushProbe(
            token: String(repeating: "ac", count: 32)
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [] },
                registerInstallation: { request in
                    try await installations.register(request)
                },
                removeInstallation: { id in
                    try await installations.remove(id)
                }
            ),
            environment: try environment(),
            pushRegistrationClient: registration.client,
            installationEnvironment: .sandbox
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: true
        )
        await client.stop()

        let requests = await installations.registrationRequests()
        let removals = await installations.removalIDs()
        let registrationCalls = await registration.recordedCalls()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(removals, requests.map(\.installationID))
        XCTAssertEqual(
            registrationCalls,
            ["register", "unregister"]
        )
    }

    func testProfileScopedAppAttestWrapperReusesStableInstallationOnRelaunch()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profileID = UUID(
            uuidString: "8a000000-0000-4000-8000-000000000001"
        )!
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profileID,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let probe = RemoteCompetitionAppAttestProbe()
        let service = RemoteCompetitionAppAttestServiceProbe()
        let rawAPI = remoteAPI(
            listCompetitions: { [] },
            issueAppAttestChallenge: { try await probe.issue($0) },
            submitAttestedScoreRevision: { try await probe.submit($0) }
        )

        let first = try await ProfileScopedAppAttestRemoteAPI.make(
            profileID: profileID,
            paths: paths,
            installationStore: CompetitionInstallationStateStore(
                directory: paths.installationsDirectory
            ),
            remoteAPI: rawAPI,
            service: service
        )
        _ = try await first.appendScoreRevision(
            appAttestScoreRequest(revision: 1)
        )
        let relaunched = try await ProfileScopedAppAttestRemoteAPI.make(
            profileID: profileID,
            paths: paths,
            installationStore: CompetitionInstallationStateStore(
                directory: paths.installationsDirectory
            ),
            remoteAPI: rawAPI,
            service: service
        )
        _ = try await relaunched.appendScoreRevision(
            appAttestScoreRequest(revision: 2)
        )

        let challenges = await probe.challengeRequests()
        let submissions = await probe.submissions()
        let generatedKeyCount = await service.generatedKeyCount()
        XCTAssertEqual(challenges.count, 2)
        XCTAssertEqual(
            Set(challenges.map(\.installationID)).count,
            1
        )
        XCTAssertEqual(
            submissions.map(\.appAttest.proofKind),
            [.attestation, .assertion]
        )
        XCTAssertEqual(generatedKeyCount, 1)
    }

    func testNotificationPreferenceReadCompletesBeforeProfileRemount()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let firstProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "7f000000-0000-4000-8000-000000000002"
            )!,
            displayName: "Beta Alice"
        )
        let secondProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "7f000000-0000-4000-8000-000000000003"
            )!,
            displayName: "Beta Bob"
        )
        let firstPaths = AuthenticatedProfileStoragePaths(
            profileID: firstProfile.id,
            rootDirectory: root.appendingPathComponent("first")
        )
        let secondPaths = AuthenticatedProfileStoragePaths(
            profileID: secondProfile.id,
            rootDirectory: root.appendingPathComponent("second")
        )
        for directory in firstPaths.fixedDirectories
            + secondPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let probe = RemoteNotificationOperationOrderProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: try environment(),
            notificationPreferencesFactory: { paths in
                if paths.profileID == firstProfile.id {
                    return probe.blockingClient
                }
                probe.record("second-mounted")
                return .constant(mutedOpponentIdentities: [])
            }
        )

        try await client.mountAuthenticatedProfile(firstProfile, firstPaths)
        let readTask = Task {
            try await client.loadMutedOpponentIdentities()
        }
        await probe.waitUntilReadStarts()
        let mountTask = Task {
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
            await client.stop()
            try await client.mountAuthenticatedProfile(
                secondProfile,
                secondPaths
            )
        }
        try await Task.sleep(for: .milliseconds(50))
        await probe.releaseRead()
        _ = try await readTask.value
        try await mountTask.value

        XCTAssertEqual(
            probe.events(),
            ["read-start", "read-end", "second-mounted"]
        )
        await client.stop()
    }

    func testAuthorizationPromptFinishesBeforeTerminalProfileRemount()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let firstProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "7f000000-0000-4000-8000-000000000004"
            )!,
            displayName: "Beta Alice"
        )
        let secondProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "7f000000-0000-4000-8000-000000000005"
            )!,
            displayName: "Beta Bob"
        )
        let firstPaths = AuthenticatedProfileStoragePaths(
            profileID: firstProfile.id,
            rootDirectory: root.appendingPathComponent("first")
        )
        let secondPaths = AuthenticatedProfileStoragePaths(
            profileID: secondProfile.id,
            rootDirectory: root.appendingPathComponent("second")
        )
        for directory in firstPaths.fixedDirectories
            + secondPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let authorization = RemoteNotificationAuthorizationProbe()
        let secondMount = expectation(description: "second profile mounted")
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: try environment(),
            notificationClient: authorization.client,
            notificationPreferencesFactory: { paths in
                if paths.profileID == secondProfile.id {
                    secondMount.fulfill()
                }
                return .constant(mutedOpponentIdentities: [])
            }
        )

        try await client.mountAuthenticatedProfile(firstProfile, firstPaths)
        let authorizationTask = Task {
            await client.requestNotificationAuthorization()
        }
        await authorization.waitUntilRequestStarts()
        let mountTask = Task {
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
            await client.stop()
            try await client.mountAuthenticatedProfile(
                secondProfile,
                secondPaths
            )
        }

        await authorization.releaseRequest()
        await fulfillment(of: [secondMount], timeout: 1)
        try await mountTask.value
        let state = await authorizationTask.value
        XCTAssertEqual(state, .authorized)
        await client.stop()
    }

    func testMountedRemoteClientPublishesEmptyCanonicalDashboard()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let probe = RemoteCompetitionClientProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                await probe.recordList()
                return []
            }),
            environment: try environment()
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let nextPublication = await iterator.next()
        let publication = try XCTUnwrap(nextPublication)

        XCTAssertEqual(publication.publicationRevision, 1)
        XCTAssertEqual(publication.dashboard.competitions, [])
        XCTAssertEqual(publication.dashboard.awards, [])
        XCTAssertEqual(publication.dashboard.issues, [])
        let listCount = await probe.listCount()
        XCTAssertEqual(listCount, 1)
        await client.stop()
    }

    private func widgetTestProfile() throws -> (AuthenticatedProfile, AuthenticatedProfileStoragePaths) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return (profile, paths)
    }

    private func waitForWidgetWrite(_ spy: WidgetSnapshotSpy) async throws {
        for _ in 0..<200 where spy.writes.isEmpty {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func testCanonicalPublishWritesTheWidgetSnapshot() async throws {
        let (profile, paths) = try widgetTestProfile()
        let spy = WidgetSnapshotSpy()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: try environment(),
            widgetSnapshots: spy.client
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        try await waitForWidgetWrite(spy)

        XCTAssertEqual(spy.writes.count, 1)
        XCTAssertEqual(spy.writes.first?.snapshot.matches, [])
        XCTAssertEqual(spy.writes.first?.carryForward, [])
        await client.stop()
        _ = await client.reconcileAll(.pullToRefresh)
        XCTAssertEqual(spy.writes.count, 1)
    }

    func testColdMountCarriesForwardAMatchWhoseSyncFailedOrWasCancelled() async throws {
        let (profile, paths) = try widgetTestProfile()
        let failedID = UUID(uuidString: "82000000-0000-4000-8000-0000000000F1")!
        let cancelledID = UUID(uuidString: "82000000-0000-4000-8000-0000000000F2")!
        let expiresAt = Date(timeIntervalSince1970: 1_786_540_000 + 48 * 60 * 60)
        let descriptors = try [failedID, cancelledID].map {
            try pendingDescriptor(competitionID: $0, profile: profile, expiresAt: expiresAt)
        }
        let spy = WidgetSnapshotSpy()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { descriptors },
                fetchChanges: { cursor, _ in
                    if cursor.competitionID == cancelledID { throw CancellationError() }
                    throw CompetitionRemoteFailure.operationFailed
                }
            ),
            environment: try environment(),
            widgetSnapshots: spy.client,
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        try await waitForWidgetWrite(spy)

        XCTAssertEqual(spy.writes.first?.carryForward, [failedID, cancelledID])
        XCTAssertEqual(spy.writes.first?.snapshot.matches, [])
        await client.stop()
    }

    func testDiscoveryFailureDoesNotWriteTheWidgetSnapshot() async throws {
        let (profile, paths) = try widgetTestProfile()
        let spy = WidgetSnapshotSpy()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { throw CompetitionRemoteFailure.operationFailed }),
            environment: try environment(),
            widgetSnapshots: spy.client,
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        _ = await client.reconcileAll(.pullToRefresh)

        XCTAssertEqual(spy.writes.count, 0)
        await client.stop()
    }

    private func waitForLiveActivityCheck(_ probe: LiveActivityProbe) async throws {
        for _ in 0..<200 where probe.currentCalls == 0 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func testPublishSubmitsToLiveActivitiesAndStopEndsThem() async throws {
        let (profile, paths) = try widgetTestProfile()
        let leftover = CompetitionLiveActivitySnapshot(
            matchID: "82000000-0000-4000-8000-0000000000c1",
            state: MatchActivityAttributes.ContentState(
                phase: .live, title: "Last day", timing: nil, opponentName: "Sam",
                userPoints: 10, opponentPoints: 9, freshness: nil
            )
        )
        let probe = LiveActivityProbe(running: [leftover], started: [leftover.matchID])
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { throw CompetitionRemoteFailure.operationFailed }),
            environment: try environment(),
            liveActivities: CompetitionLiveActivities(client: probe.client),
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        try await waitForLiveActivityCheck(probe)
        XCTAssertGreaterThan(probe.currentCalls, 0, "publish reached the Live Activity planner")
        XCTAssertEqual(probe.ends, [])

        await client.stop()
        XCTAssertEqual(probe.ends, [leftover.matchID])
        XCTAssertFalse(probe.started.contains(leftover.matchID))
    }

    func testRemountDoesNotEndLiveActivities() async throws {
        let (profile, paths) = try widgetTestProfile()
        let leftover = CompetitionLiveActivitySnapshot(
            matchID: "82000000-0000-4000-8000-0000000000c2",
            state: MatchActivityAttributes.ContentState(
                phase: .live, title: "Last day", timing: nil, opponentName: "Sam",
                userPoints: 10, opponentPoints: 9, freshness: nil
            )
        )
        let probe = LiveActivityProbe(running: [leftover], started: [leftover.matchID])
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { throw CompetitionRemoteFailure.operationFailed }),
            environment: try environment(),
            liveActivities: CompetitionLiveActivities(client: probe.client),
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        try await client.mountAuthenticatedProfile(profile, paths)
        var remounted = client.start().makeAsyncIterator()
        _ = await remounted.next()

        XCTAssertEqual(probe.ends, [], "a mount never ends the card the last process left")
        await client.stop()
    }

    func testStartRequestsHealthAuthorizationAndPublishesFailure()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000002"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let start = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let days = try calendar.sevenDayWindow(startingOn: start)
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: try calendar.startOfDay(start),
                    monotonic: MonotonicInstant(
                        epochID: "task13-remote-health-authorization",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: days.map { .missing(day: $0) },
                initialAuthorizationState: .failure(
                    .healthDataUnavailable
                ),
                changes: []
            )
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: source)
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let nextPublication = await iterator.next()
        let publication = try XCTUnwrap(nextPublication)

        let authorizationRequestCount = await source.authorizationRequestCount()
        XCTAssertEqual(authorizationRequestCount, 1)
        XCTAssertEqual(
            publication.dashboard.issues,
            [.authorizationUnavailable]
        )

        let refreshedPublication = await client.reconcileAll(
            .reconciliationProbe
        )
        XCTAssertEqual(
            refreshedPublication.dashboard.issues,
            [.authorizationUnavailable]
        )
        await client.stop()
    }

    func testHealthAuthorizationPromptDoesNotPublishAcrossTerminalProfileRemount()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let firstProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000003"
            )!,
            displayName: "Beta Alice"
        )
        let secondProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000004"
            )!,
            displayName: "Beta Bob"
        )
        let firstPaths = AuthenticatedProfileStoragePaths(
            profileID: firstProfile.id,
            rootDirectory: root.appendingPathComponent("first")
        )
        let secondPaths = AuthenticatedProfileStoragePaths(
            profileID: secondProfile.id,
            rootDirectory: root.appendingPathComponent("second")
        )
        for directory in firstPaths.fixedDirectories
            + secondPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let start = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let days = try calendar.sevenDayWindow(startingOn: start)
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: try calendar.startOfDay(start),
                    monotonic: MonotonicInstant(
                        epochID: "task13-remote-health-remount",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: days.map { .missing(day: $0) },
                changes: []
            )
        )
        await source.blockNextAuthorizationRequest()
        let lists = RemoteCompetitionClientProbe()
        let secondMount = expectation(description: "second profile mounted")
        let firstStreamFinished = expectation(
            description: "first profile stream finished after remount"
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                await lists.recordList()
                return []
            }),
            environment: .accelerated(source: source),
            notificationPreferencesFactory: { paths in
                if paths.profileID == secondProfile.id {
                    secondMount.fulfill()
                }
                return .constant(mutedOpponentIdentities: [])
            }
        )

        try await client.mountAuthenticatedProfile(firstProfile, firstPaths)
        var firstIterator = client.start().makeAsyncIterator()
        let firstStreamTask = Task {
            while await firstIterator.next() != nil {}
            firstStreamFinished.fulfill()
        }
        await source.waitUntilAuthorizationRequestIsBlocked()
        let mountTask = Task {
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
            await client.stop()
            try await client.mountAuthenticatedProfile(
                secondProfile,
                secondPaths
            )
        }

        await fulfillment(of: [secondMount], timeout: 1)
        try await mountTask.value
        await fulfillment(of: [firstStreamFinished], timeout: 1)
        await firstStreamTask.value

        var secondIterator = client.start().makeAsyncIterator()
        let nextSecondPublication = await secondIterator.next()
        let secondStartPublication = try XCTUnwrap(nextSecondPublication)
        XCTAssertEqual(secondStartPublication.publicationRevision, 1)

        await source.releaseBlockedAuthorizationRequest()
        await source.waitUntilAuthorizationRequestCompletionCount(2)
        let reconciledPublication = await client.reconcileAll(
            .reconciliationProbe
        )
        XCTAssertEqual(reconciledPublication.publicationRevision, 2)
        let listCount = await lists.listCount()
        XCTAssertEqual(listCount, 3)
        await client.stop()
    }

    func testCreatedInviteRequestIsReplayedToRestoreLink() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-000000000071")!
        let token = Data(repeating: 0x43, count: 32)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let invite = try CompetitionInvite(competitionID: competitionID, token: token)
        let probe = RemoteCompetitionClientCommandProbe()
        func makeClient() throws -> CompetitionClient {
            CompetitionClient.remote(
                remoteAPI: remoteAPI(
                    listCompetitions: { [] },
                    createInvite: { request in
                        await probe.recordCreate(request)
                        return invite
                    }
                ),
                environment: try environment()
            )
        }
        let request = try CompetitionInviteCreationRequest(
            recipientProfileID: UUID(uuidString: "22000000-0000-4000-8000-000000000001")!,
            timeZoneIdentifier: "America/Los_Angeles",
            rematchParentID: nil,
            idempotencyKey: UUID(uuidString: "83000000-0000-4000-8000-000000000071")!
        )

        let first = try makeClient()
        try await first.mountAuthenticatedProfile(profile, paths)
        var firstIterator = first.start().makeAsyncIterator()
        _ = await awaitNext(&firstIterator)
        _ = try await first.createInvite(request)
        await first.stop()

        let relaunched = try makeClient()
        try await relaunched.mountAuthenticatedProfile(profile, paths)
        var relaunchedIterator = relaunched.start().makeAsyncIterator()
        _ = await awaitNext(&relaunchedIterator)
        let restored = try await relaunched.restoreInvite(CompetitionID(competitionID))

        XCTAssertEqual(restored.invite, invite)
        let creates = await probe.createRequests()
        XCTAssertEqual(creates, [request, request])
        await relaunched.stop()
    }

    func testRestoreInviteWithoutStoredRequestThrowsNotFound() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let probe = RemoteCompetitionClientCommandProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [] },
                createInvite: { request in
                    await probe.recordCreate(request)
                    throw CompetitionRemoteFailure.operationFailed
                }
            ),
            environment: try environment()
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        do {
            _ = try await client.restoreInvite(CompetitionID(UUID()))
            XCTFail("A challenge made elsewhere has no link on this iPhone")
        } catch {
            XCTAssertEqual(error as? CompetitionRemoteFailure, .notFound)
        }
        let creates = await probe.createRequests()
        XCTAssertEqual(creates, [])
        await client.stop()
    }

    func testInviteRequestStoreDropsEntriesAfter25Hours() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RemoteInviteRequestStore(
            fileURL: root.appendingPathComponent("InviteRequests.json")
        )
        let request = try CompetitionInviteCreationRequest(
            recipientProfileID: UUID(uuidString: "22000000-0000-4000-8000-000000000001")!,
            timeZoneIdentifier: "UTC",
            rematchParentID: nil,
            idempotencyKey: UUID(uuidString: "83000000-0000-4000-8000-000000000072")!
        )
        let old = CompetitionID(UUID(uuidString: "82000000-0000-4000-8000-000000000072")!)
        let fresh = CompetitionID(UUID(uuidString: "82000000-0000-4000-8000-000000000073")!)
        let start = Date(timeIntervalSince1970: 1_786_000_000)

        await store.save(request, for: old, now: start)
        await store.save(request, for: old, now: start.addingTimeInterval(3_600))
        let withinWindow = await store.request(for: old, now: start.addingTimeInterval(24.9 * 3_600))
        XCTAssertEqual(withinWindow, request)
        let expired = await store.request(for: old, now: start.addingTimeInterval(25 * 3_600))
        XCTAssertNil(expired)

        await store.save(request, for: fresh, now: start.addingTimeInterval(26 * 3_600))
        let kept = await store.request(for: fresh, now: start.addingTimeInterval(26 * 3_600))
        XCTAssertEqual(kept, request)
        let dropped = await store.request(for: old, now: start)
        XCTAssertNil(dropped, "A later save drops entries older than 25 hours")

        try Data("not json".utf8).write(to: root.appendingPathComponent("InviteRequests.json"))
        let corrupt = await store.request(for: fresh, now: start.addingTimeInterval(26 * 3_600))
        XCTAssertNil(corrupt)
    }

    func testRemotePresentationCarriesRematchParentID() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-000000000074")!
        let parentID = UUID(uuidString: "82000000-0000-4000-8000-000000000075")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            rematchParentID: parentID
        )
        let page = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            environment: try environment()
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let next = await awaitNext(&iterator)
        let publication = try XCTUnwrap(next)
        XCTAssertEqual(
            publication.dashboard.competitions.map(\.rematchParentID),
            [CompetitionID(parentID)]
        )
        await client.stop()
    }

    private func reactionMatch(
        profile: AuthenticatedProfile,
        root: URL,
        competitionID: UUID
    ) throws -> (
        paths: AuthenticatedProfileStoragePaths,
        descriptor: CompetitionDescriptor,
        page: CompetitionChangePage
    ) {
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        return (paths, descriptor, page)
    }

    func testReactionsAttachToTheirMatchAndSurviveAFailedFetch() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let jordan = UUID(uuidString: "81000000-0000-4000-8000-0000000000d2")!
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-0000000000d1")!
        let match = try reactionMatch(profile: profile, root: root, competitionID: competitionID)
        let theirs = CompetitionReactionRecord(
            competitionID: competitionID, target: .day(2), authorProfileID: jordan,
            kind: .huffing, updatedAt: Date(timeIntervalSince1970: 1_786_550_000)
        )
        let yours = CompetitionReactionRecord(
            competitionID: competitionID, target: .day(1), authorProfileID: profile.id,
            kind: .fire, updatedAt: Date(timeIntervalSince1970: 1_786_540_000)
        )
        let elsewhere = CompetitionReactionRecord(
            competitionID: UUID(uuidString: "82000000-0000-4000-8000-0000000000d9")!,
            target: .result, authorProfileID: jordan,
            kind: .clap, updatedAt: Date(timeIntervalSince1970: 1_786_560_000)
        )
        let calls = ChallengeFetchCounter()
        var api = remoteAPI(
            listCompetitions: { [match.descriptor] },
            fetchChanges: { _, _ in match.page }
        )
        api.listReactions = {
            guard calls.next() == 1 else { throw CompetitionRemoteFailure.retryableTransport }
            return [elsewhere, yours, theirs]
        }
        let client = CompetitionClient.remote(remoteAPI: api, environment: try environment(), refreshTiming: .immediate)
        try await client.mountAuthenticatedProfile(profile, match.paths)
        var iterator = client.start().makeAsyncIterator()
        let firstNext = await awaitNext(&iterator)
        let first = try XCTUnwrap(firstNext)
        let expected = [
            CompetitionReaction(
                target: .day(2), kind: .huffing, isFromYou: false, updatedAt: theirs.updatedAt
            ),
            CompetitionReaction(
                target: .day(1), kind: .fire, isFromYou: true, updatedAt: yours.updatedAt
            ),
        ]
        XCTAssertEqual(first.dashboard.competitions.map(\.reactions), [expected])

        let second = await client.reconcileAll(.foreground)
        XCTAssertGreaterThanOrEqual(calls.count, 2)
        XCTAssertEqual(second.dashboard.competitions.map(\.reactions), [expected])
        await client.stop()
    }

    func testSetReactionRepublishesWithoutAFullReconcile() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-0000000000d3")!
        let match = try reactionMatch(profile: profile, root: root, competitionID: competitionID)
        let lists = ChallengeFetchCounter()
        let fetches = ChallengeFetchCounter()
        let sets = ReactionRequestRecorder()
        var api = remoteAPI(
            listCompetitions: {
                _ = lists.next()
                return [match.descriptor]
            },
            fetchChanges: { _, _ in
                _ = fetches.next()
                return match.page
            }
        )
        api.listReactions = { [] }
        api.setReaction = { sets.record($0) }
        let client = CompetitionClient.remote(remoteAPI: api, environment: try environment())
        try await client.mountAuthenticatedProfile(profile, match.paths)
        var iterator = client.start().makeAsyncIterator()
        let firstNext = await awaitNext(&iterator)
        let first = try XCTUnwrap(firstNext)
        let listsBefore = lists.count
        let fetchesBefore = fetches.count

        let published = try await client.setReaction(
            CompetitionID(competitionID), .day(1), .fire
        )

        XCTAssertEqual(sets.requests, [
            CompetitionReactionRequest(competitionID: competitionID, target: .day(1), kind: .fire),
        ])
        XCTAssertEqual(lists.count, listsBefore)
        XCTAssertEqual(fetches.count, fetchesBefore)
        XCTAssertGreaterThan(published.publicationRevision, first.publicationRevision)
        XCTAssertEqual(
            published.dashboard.competitions.first?.ownReaction(.day(1))?.kind,
            .fire
        )

        let removed = try await client.setReaction(CompetitionID(competitionID), .day(1), nil)
        XCTAssertNil(removed.dashboard.competitions.first?.ownReaction(.day(1)))
        await client.stop()
    }

    func testProfileSwitchClearsReactions() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000011")!,
            displayName: "Beta Alice"
        )
        let second = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000012")!,
            displayName: "Beta Bob"
        )
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-0000000000d4")!
        let firstMatch = try reactionMatch(
            profile: first,
            root: root.appendingPathComponent("first", isDirectory: true),
            competitionID: competitionID
        )
        let secondMatch = try reactionMatch(
            profile: second,
            root: root.appendingPathComponent("second", isDirectory: true),
            competitionID: competitionID
        )
        let mounted = ProfileBox(first.id)
        let calls = ChallengeFetchCounter()
        var api = remoteAPI(
            listCompetitions: {
                [mounted.value == first.id ? firstMatch.descriptor : secondMatch.descriptor]
            },
            fetchChanges: { _, _ in
                mounted.value == first.id ? firstMatch.page : secondMatch.page
            }
        )
        api.listReactions = {
            guard calls.next() == 1 else { throw CompetitionRemoteFailure.retryableTransport }
            return [CompetitionReactionRecord(
                competitionID: competitionID, target: .day(2),
                authorProfileID: UUID(uuidString: "81000000-0000-4000-8000-0000000000d5")!,
                kind: .salute, updatedAt: Date(timeIntervalSince1970: 1_786_550_000)
            )]
        }
        let client = CompetitionClient.remote(remoteAPI: api, environment: try environment())

        try await client.mountAuthenticatedProfile(first, firstMatch.paths)
        var firstIterator = client.start().makeAsyncIterator()
        let firstPublication = await firstIterator.next()
        XCTAssertEqual(firstPublication?.dashboard.competitions.first?.reactions.count, 1)

        try await client.prepareForProfileTeardown(requireRemoteInstallationRemoval: false)
        await client.stop()
        mounted.value = second.id
        try await client.mountAuthenticatedProfile(second, secondMatch.paths)
        var secondIterator = client.start().makeAsyncIterator()
        let secondPublication = await secondIterator.next()
        XCTAssertEqual(secondPublication?.dashboard.competitions.map(\.id.rawValue), [competitionID])
        XCTAssertEqual(secondPublication?.dashboard.competitions.first?.reactions, [])
        XCTAssertGreaterThanOrEqual(calls.count, 2)
        await client.stop()
    }

    func testCreateAndClaimReturnCanonicalPublicationRevisions()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000001"
        )!
        let token = Data(repeating: 0x42, count: 32)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let invite = try CompetitionInvite(
            competitionID: competitionID,
            token: token
        )
        let claim = try CompetitionInviteClaim(
            competitionID: competitionID
        )
        let probe = RemoteCompetitionClientCommandProbe()
        var api = remoteAPI(
            listCompetitions: {
                await probe.recordList()
                return []
            },
            createInvite: { request in
                await probe.recordCreate(request)
                return invite
            },
            claimInvite: { request in
                await probe.recordClaim(request)
                return claim
            }
        )
        let recipient = AuthenticatedProfile(
            id: UUID(uuidString: "22000000-0000-4000-8000-000000000001")!,
            displayName: "Chosen recipient"
        )
        api.resolveInviteRecipient = { id in
            await probe.recordRecipientLookup(id)
            return recipient
        }
        let client = CompetitionClient.remote(
            remoteAPI: api,
            environment: try environment()
        )
        let createRequest = try CompetitionInviteCreationRequest(
            recipientProfileID: recipient.id,
            timeZoneIdentifier: "America/Los_Angeles",
            rematchParentID: nil,
            idempotencyKey: UUID(
                uuidString: "83000000-0000-4000-8000-000000000001"
            )!
        )
        let claimRequest = try CompetitionInviteClaimRequest(token: token)

        do {
            _ = try await client.resolveInviteRecipient(recipient.id)
            XCTFail("Recipient lookup must require an authenticated owner")
        } catch {
            XCTAssertEqual(error as? CompetitionRemoteFailure, .unauthenticated)
        }
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let initialPublication = await iterator.next()
        XCTAssertEqual(initialPublication?.publicationRevision, 1)

        let resolvedRecipient = try await client.resolveInviteRecipient(recipient.id)
        XCTAssertEqual(resolvedRecipient, recipient)

        let creation = try await client.createInvite(createRequest)
        let nextCreationPublication = await iterator.next()
        let creationPublication = try XCTUnwrap(nextCreationPublication)
        XCTAssertEqual(creation.invite, invite)
        XCTAssertEqual(creation.expectedPublicationRevision, 2)
        XCTAssertEqual(creationPublication.publicationRevision, 2)
        XCTAssertEqual(creationPublication.dashboard.competitions, [])

        let claimed = try await client.claimInvite(claimRequest)
        let nextClaimPublication = await iterator.next()
        let claimPublication = try XCTUnwrap(nextClaimPublication)
        XCTAssertEqual(claimed.claim, claim)
        XCTAssertEqual(claimed.expectedPublicationRevision, 3)
        XCTAssertEqual(claimPublication.publicationRevision, 3)
        XCTAssertEqual(claimPublication.dashboard.competitions, [])

        let listCount = await probe.listCount()
        let createRequests = await probe.createRequests()
        let claimRequests = await probe.claimRequests()
        XCTAssertEqual(listCount, 3)
        XCTAssertEqual(createRequests, [createRequest])
        XCTAssertEqual(claimRequests, [claimRequest])
        await client.stop()
        do {
            _ = try await client.resolveInviteRecipient(recipient.id)
            XCTFail("Recipient lookup must not outlive the authenticated owner")
        } catch {
            XCTAssertEqual(error as? CompetitionRemoteFailure, .unauthenticated)
        }
        let recipientLookups = await probe.recipientLookups()
        XCTAssertEqual(recipientLookups, [recipient.id])
    }

    func testArchiveCallsServerThenReturnsCanonicalPublicationRevision()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = CompetitionID(
            UUID(
                uuidString: "82000000-0000-4000-8000-000000000001"
            )!
        )
        let probe = RemoteCompetitionClientCommandProbe()
        var api = remoteAPI(listCompetitions: {
            await probe.recordList()
            return []
        })
        api.archiveCompetition = { id in
            await probe.recordArchive(id)
        }
        let client = CompetitionClient.remote(
            remoteAPI: api,
            environment: try environment()
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let initial = await iterator.next()
        XCTAssertEqual(initial?.publicationRevision, 1)

        let returned = await client.archive(competitionID)
        let canonical = await iterator.next()

        XCTAssertEqual(returned.publicationRevision, 2)
        XCTAssertEqual(canonical?.publicationRevision, 2)
        let archives = await probe.archiveRequests()
        XCTAssertEqual(archives, [competitionID.rawValue])
        await client.stop()
    }

    func testChallengeLinkPreviewAndDeclineBeforeStartDoNotRefresh()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = CompetitionID(
            UUID(
                uuidString: "82000000-0000-4000-8000-000000000002"
            )!
        )
        let preview = CompetitionInvitePreview(
            competitionID: competitionID.rawValue,
            state: .pending,
            sender: AuthenticatedProfile(
                id: UUID(
                    uuidString: "81000000-0000-4000-8000-000000000009"
                )!,
                displayName: "Naren"
            ),
            timeZoneIdentifier: "America/Los_Angeles",
            expiresAt: Date(timeIntervalSince1970: 1_786_867_200)
        )
        let probe = RemoteCompetitionClientCommandProbe()
        var api = remoteAPI(listCompetitions: {
            await probe.recordList()
            return []
        })
        let rejectedID = CompetitionID(
            UUID(uuidString: "82000000-0000-4000-8000-000000000003")!
        )
        let lapsedID = CompetitionID(
            UUID(uuidString: "82000000-0000-4000-8000-000000000004")!
        )
        api.previewInvite = { _ in preview }
        api.declineChallenge = { id in
            await probe.recordDecline(id)
            switch id {
            case rejectedID.rawValue: throw CompetitionRemoteFailure.operationFailed
            case lapsedID.rawValue: throw CompetitionRemoteFailure.inviteUnavailable
            default: break
            }
        }
        let client = CompetitionClient.remote(
            remoteAPI: api,
            environment: try environment()
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        let loaded = try await client.previewInvite(
            try CompetitionInviteClaimRequest(
                token: String(repeating: "P", count: 43)
            )
        )
        let returned = await client.decline(competitionID)
        let rejected = await client.decline(rejectedID)
        let lapsed = await client.decline(lapsedID)

        XCTAssertEqual(loaded, preview)
        XCTAssertEqual(returned.dashboard.issues, [])
        XCTAssertEqual(rejected.dashboard.issues, [.commandRejected(rejectedID)])
        XCTAssertEqual(rejected.publicationRevision, 0)
        XCTAssertEqual(lapsed.dashboard.issues, [])
        let declines = await probe.declineRequests()
        XCTAssertEqual(
            declines,
            [competitionID.rawValue, rejectedID.rawValue, lapsedID.rawValue]
        )
        let lists = await probe.listCount()
        XCTAssertEqual(lists, 0)

        var iterator = client.start().makeAsyncIterator()
        let initial = await iterator.next()
        XCTAssertEqual(initial?.publicationRevision, 1)
        XCTAssertEqual(initial?.dashboard.issues, [])
        await client.stop()
    }

    func testAnonymizedOpponentIdentityRemainsVisibleInRemoteHistory()
        throws
    {
        let ownerID = UUID(
            uuidString: "81000000-0000-4000-8000-000000000001"
        )!
        let opponentID = UUID(
            uuidString: "81000000-0000-4000-8000-000000000002"
        )!
        let profile = AuthenticatedProfile(
            id: ownerID,
            displayName: "Beta Alice"
        )
        let descriptor = try CompetitionDescriptor(
            competitionID: UUID(
                uuidString: "82000000-0000-4000-8000-000000000001"
            )!,
            creatorProfileID: ownerID,
            timeZoneIdentifier: "UTC",
            startDay: "2026-08-01",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: .archived,
            invitationExpiresAt: Date(timeIntervalSince1970: 1_786_032_000),
            bestAvailableDeadline: Date(
                timeIntervalSince1970: 1_786_809_600
            ),
            rematchParentID: nil,
            nextServerSequence: 10,
            participants: [
                try CompetitionParticipantDescriptor(
                    profileID: ownerID,
                    role: .creator,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(
                        id: ownerID,
                        displayName: "Beta Alice"
                    )
                ),
                try CompetitionParticipantDescriptor(
                    profileID: opponentID,
                    role: .invitee,
                    state: .anonymized,
                    profile: try CompetitionProfilePresentation(
                        id: opponentID,
                        displayName: "Former competitor"
                    )
                ),
            ]
        )

        let participantPresentation = remoteCompetitionParticipantPresentation(
            descriptor: descriptor,
            profile: profile
        )

        XCTAssertEqual(participantPresentation.ownerName, "Beta Alice")
        XCTAssertEqual(
            participantPresentation.opponentName,
            "Former competitor"
        )
        XCTAssertEqual(participantPresentation.opponentID, opponentID)
        XCTAssertEqual(
            competitionResultTitle(
                outcome: .loss,
                opponentDisplayName: participantPresentation.opponentName
            ),
            "Former competitor won"
        )
    }

    func testRemoteTallyWaitsOnWhoeverHasMissingDays() {
        func attention(
            ownerMissing: Set<Int>,
            opponentMissing: Set<Int>,
            ownerAttestedStable: Bool
        ) -> CompetitionTallyAttention {
            RemoteCompetitionProjector.remoteTallyAttention(
                ownerMissing: ownerMissing,
                opponentMissing: opponentMissing,
                ownerAttestedStable: ownerAttestedStable
            )
        }
        XCTAssertEqual(
            attention(ownerMissing: [7], opponentMissing: [6, 7], ownerAttestedStable: false),
            .incomplete(missingOrdinals: [7], unavailableOrdinals: [])
        )
        for stable in [false, true] {
            XCTAssertEqual(
                attention(ownerMissing: [], opponentMissing: [7], ownerAttestedStable: stable),
                .opponentPlanUnavailable
            )
        }
        XCTAssertEqual(
            attention(ownerMissing: [7], opponentMissing: [6, 7], ownerAttestedStable: true),
            .opponentPlanUnavailable
        )
        XCTAssertEqual(
            attention(ownerMissing: [7], opponentMissing: [], ownerAttestedStable: true),
            .awaitingOpponentCheck
        )
        XCTAssertEqual(
            attention(ownerMissing: [], opponentMissing: [], ownerAttestedStable: false),
            .awaitingStability
        )
        XCTAssertEqual(
            attention(ownerMissing: [], opponentMissing: [], ownerAttestedStable: true),
            .awaitingOpponentCheck
        )
    }

    func testProfileSwitchAndStopTerminateTheirPriorCanonicalStreams()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let firstProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let secondProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000002"
            )!,
            displayName: "Beta Bob"
        )
        let firstPaths = AuthenticatedProfileStoragePaths(
            profileID: firstProfile.id,
            rootDirectory: root.appendingPathComponent(
                "first",
                isDirectory: true
            )
        )
        let secondPaths = AuthenticatedProfileStoragePaths(
            profileID: secondProfile.id,
            rootDirectory: root.appendingPathComponent(
                "second",
                isDirectory: true
            )
        )
        for directory in firstPaths.fixedDirectories
            + secondPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let probe = RemoteCompetitionClientProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                await probe.recordList()
                return []
            }),
            environment: try environment()
        )

        try await client.mountAuthenticatedProfile(firstProfile, firstPaths)
        var firstIterator = client.start().makeAsyncIterator()
        let firstPublication = await firstIterator.next()
        XCTAssertEqual(firstPublication?.publicationRevision, 1)

        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        await client.stop()
        try await client.mountAuthenticatedProfile(secondProfile, secondPaths)
        let terminalPublication = await firstIterator.next()
        XCTAssertEqual(terminalPublication?.publicationRevision, 2)
        let firstStreamTermination = await firstIterator.next()
        XCTAssertNil(firstStreamTermination)

        var secondIterator = client.start().makeAsyncIterator()
        let secondPublication = await secondIterator.next()
        XCTAssertEqual(secondPublication?.publicationRevision, 1)

        await client.stop()
        let secondStreamTermination = await secondIterator.next()
        XCTAssertNil(secondStreamTermination)
        let listCount = await probe.listCount()
        XCTAssertEqual(listCount, 3)
    }

    func testChallengesFromOneProfileNeverReachTheNextAfterAFailedFetch()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000011")!,
            displayName: "Beta Alice"
        )
        let second = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000012")!,
            displayName: "Beta Bob"
        )
        let firstPaths = AuthenticatedProfileStoragePaths(
            profileID: first.id,
            rootDirectory: root.appendingPathComponent("first", isDirectory: true)
        )
        let secondPaths = AuthenticatedProfileStoragePaths(
            profileID: second.id,
            rootDirectory: root.appendingPathComponent("second", isDirectory: true)
        )
        for directory in firstPaths.fixedDirectories + secondPaths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let challengeID = UUID(uuidString: "81000000-0000-4000-8000-0000000000c1")!
        let calls = ChallengeFetchCounter()
        var api = remoteAPI(listCompetitions: { [] })
        api.listChallenges = {
            let call = calls.next()
            guard call == 1 else { throw CompetitionRemoteFailure.retryableTransport }
            return CompetitionChallengeList(
                incoming: [.init(
                    competitionID: challengeID,
                    sender: AuthenticatedProfile(
                        id: UUID(uuidString: "81000000-0000-4000-8000-0000000000c2")!,
                        displayName: "Naren"
                    ),
                    timeZoneIdentifier: "UTC",
                    createdAt: .distantPast,
                    expiresAt: .distantFuture
                )],
                closed: []
            )
        }
        let client = CompetitionClient.remote(remoteAPI: api, environment: try environment())

        try await client.mountAuthenticatedProfile(first, firstPaths)
        var firstIterator = client.start().makeAsyncIterator()
        let firstPublication = await firstIterator.next()
        XCTAssertEqual(
            firstPublication?.dashboard.competitions.map(\.id.rawValue),
            [challengeID]
        )

        try await client.prepareForProfileTeardown(requireRemoteInstallationRemoval: false)
        await client.stop()
        try await client.mountAuthenticatedProfile(second, secondPaths)
        var secondIterator = client.start().makeAsyncIterator()
        let secondPublication = await secondIterator.next()
        XCTAssertEqual(secondPublication?.dashboard.competitions, [])
        XCTAssertGreaterThanOrEqual(calls.count, 2)
        await client.stop()
    }

    func testStartAfterStopCannotRestartUntilAProfileIsMountedAgain()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let startDay = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let initialDate = try calendar.startOfDay(startDay)
        let signalDate = initialDate.addingTimeInterval(60)
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: initialDate,
                    monotonic: MonotonicInstant(
                        epochID: "task13-stop",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: try calendar.sevenDayWindow(
                    startingOn: startDay
                ).map { .missing(day: $0) },
                changes: [
                    try FixtureActivityChange(
                        at: signalDate,
                        updates: [],
                        triggers: [.observerWakeupBackground]
                    ),
                ]
            )
        )
        let probe = RemoteCompetitionClientProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                await probe.recordList()
                return []
            }),
            environment: .accelerated(source: source)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        await client.stop()

        var stoppedIterator = client.start().makeAsyncIterator()
        let stoppedPublication = await stoppedIterator.next()
        XCTAssertNil(stoppedPublication)
        try await Task.sleep(nanoseconds: 50_000_000)
        let stoppedSubscriberCount = await source.signalSubscriberCount()
        try await source.advance(to: signalDate)
        try await Task.sleep(nanoseconds: 50_000_000)
        let stoppedListCount = await probe.listCount()
        let stoppedCompletionCount = await source.signalCompletionCount(
            "fixture-signal-1"
        )
        XCTAssertEqual(stoppedListCount, 0)
        XCTAssertEqual(stoppedSubscriberCount, 0)
        XCTAssertEqual(stoppedCompletionCount, 0)

        try await client.mountAuthenticatedProfile(profile, paths)
        var remountedIterator = client.start().makeAsyncIterator()
        let remountedPublication = await remountedIterator.next()
        let remountedListCount = await probe.listCount()
        XCTAssertEqual(remountedPublication?.publicationRevision, 1)
        XCTAssertEqual(remountedListCount, 1)
        await client.stop()
    }

    func testBackgroundObserverCompletionWaitsForDurableReceipt()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000021"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let startDay = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let initialDate = try calendar.startOfDay(startDay)
        let signalDate = initialDate.addingTimeInterval(60)
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: initialDate,
                    monotonic: MonotonicInstant(
                        epochID: "remote-durable-background-receipt",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: try calendar.sevenDayWindow(
                    startingOn: startDay
                ).map { .missing(day: $0) },
                changes: [
                    try FixtureActivityChange(
                        at: signalDate,
                        updates: [],
                        triggers: [.observerWakeupBackground]
                    ),
                ]
            )
        )
        let receiptStarted = expectation(
            description: "background receipt commit started"
        )
        let receiptGate = RemoteObserverDeliveryReceiptGate()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: source),
            observerDeliveryReceiptFactory: { _ in
                HealthKitObserverDeliveryReceiptClient { receipt in
                    await receiptGate.record(receipt)
                    receiptStarted.fulfill()
                    await receiptGate.waitForRelease()
                }
            }
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        let subscriberCount = await source.signalSubscriberCount()
        XCTAssertEqual(subscriberCount, 1)

        try await source.advance(to: signalDate)
        await fulfillment(of: [receiptStarted], timeout: 1)
        let completionCountBeforeReceipt = await source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(completionCountBeforeReceipt, 0)

        await receiptGate.release()
        await waitForBoundedAsyncCondition("receipt completion") {
            await source.waitUntilSignalCompletionCount(
                "fixture-signal-1",
                minimum: 1
            )
        }
        let receiptCount = await receiptGate.receiptCount()
        let finalCompletionCount = await source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(receiptCount, 1)
        XCTAssertEqual(finalCompletionCount, 1)
        await client.stop()
    }

    func testBackgroundObserverReceiptFailureRetriesBeforeCompletion()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000022",
            epochID: "remote-background-receipt-retry"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receiptProbe = RemoteObserverDeliveryReceiptRetryProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { _ in
                HealthKitObserverDeliveryReceiptClient { receipt in
                    try await receiptProbe.commitFailingFirst(receipt)
                }
            },
            refreshTiming: .immediate
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()

        try await fixture.source.advance(to: fixture.signalDate)
        await waitForBoundedAsyncCondition("first receipt attempt") {
            await receiptProbe.waitUntilAttemptCount(1)
        }
        let completionAfterFailure = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(completionAfterFailure, 0)

        _ = await client.reconcileAll(.foreground)

        let receipts = await receiptProbe.attemptedReceipts()
        let completionAfterRetry = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(receipts.count, 2)
        XCTAssertEqual(receipts.first, receipts.last)
        XCTAssertEqual(
            receipts.map(\.trigger),
            [.observerWakeupBackground, .observerWakeupBackground]
        )
        XCTAssertEqual(completionAfterRetry, 1)
        await client.stop()
    }

    func testForegroundObserverCompletionWaitsForDurableReceiptAndPreservesTrigger()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000058",
            epochID: "remote-durable-foreground-receipt",
            trigger: .observerWakeupForeground
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receiptStarted = expectation(
            description: "foreground observer receipt commit started"
        )
        let receiptGate = RemoteObserverDeliveryReceiptGate()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { _ in
                HealthKitObserverDeliveryReceiptClient { receipt in
                    await receiptGate.record(receipt)
                    receiptStarted.fulfill()
                    await receiptGate.waitForRelease()
                }
            }
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()

        try await fixture.source.advance(to: fixture.signalDate)
        await fulfillment(of: [receiptStarted], timeout: 1)
        let receiptsBeforeCommit = await receiptGate.recordedReceipts()
        let completionBeforeCommit = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(
            receiptsBeforeCommit.map(\.trigger),
            [.observerWakeupForeground]
        )
        XCTAssertEqual(completionBeforeCommit, 0)

        await receiptGate.release()
        await waitForBoundedAsyncCondition("foreground receipt completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-1",
                minimum: 1
            )
        }
        let completionAfterCommit = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(completionAfterCommit, 1)
        await client.stop()
    }

    func testForegroundObserverReceiptFailureRetriesBeforeCompletionAndPreservesTrigger()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000059",
            epochID: "remote-foreground-receipt-retry",
            trigger: .observerWakeupForeground
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receiptProbe = RemoteObserverDeliveryReceiptRetryProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { _ in
                HealthKitObserverDeliveryReceiptClient { receipt in
                    try await receiptProbe.commitFailingFirst(receipt)
                }
            },
            refreshTiming: .immediate
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()

        try await fixture.source.advance(to: fixture.signalDate)
        await waitForBoundedAsyncCondition("first foreground receipt attempt") {
            await receiptProbe.waitUntilAttemptCount(1)
        }
        let firstAttempts = await receiptProbe.attemptedReceipts()
        let completionAfterFailure = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(
            firstAttempts.map(\.trigger),
            [.observerWakeupForeground]
        )
        XCTAssertEqual(completionAfterFailure, 0)

        _ = await client.reconcileAll(.foreground)

        let attempts = await receiptProbe.attemptedReceipts()
        let completionAfterRetry = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(
            attempts.map(\.trigger),
            [.observerWakeupForeground, .observerWakeupForeground]
        )
        XCTAssertEqual(completionAfterRetry, 1)
        await client.stop()
    }

    func testStopLeavesCommittedCallbackPendingAndRemountCompletesReplay()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000023",
            epochID: "remote-background-receipt-remount",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let cancellationObserved = expectation(
            description: "pending receipt commit observed cancellation"
        )
        let receiptStore = RemoteObserverDeliveryReceiptPersistenceGate {
            cancellationObserved.fulfill()
        }
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { _ in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptStore.contains(signalID)
                    },
                    commit: { receipt in
                        await receiptStore.commitUntilCancelled(receipt)
                    }
                )
            }
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var firstIterator = client.start().makeAsyncIterator()
        _ = await firstIterator.next()
        try await fixture.source.advance(to: fixture.signalDate)
        await waitForBoundedAsyncCondition("interrupted receipt commit") {
            await receiptStore.waitUntilCommitCount(1)
        }

        let stopTask = Task { await client.stop() }
        await fulfillment(of: [cancellationObserved], timeout: 1)
        await stopTask.value

        let completionAfterStop = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let receiptWasStored = await receiptStore.isStored(
            "fixture-signal-1"
        )
        XCTAssertEqual(completionAfterStop, 0)
        XCTAssertTrue(receiptWasStored)

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var secondIterator = client.start().makeAsyncIterator()
        _ = await secondIterator.next()
        await waitForBoundedAsyncCondition("receipt replay lookup") {
            await receiptStore.waitUntilContainsCount(2)
        }
        await waitForBoundedAsyncCondition("remount completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-1",
                minimum: 1
            )
        }

        let finalCompletionCount = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let commitCount = await receiptStore.commitCount()
        XCTAssertEqual(finalCompletionCount, 1)
        XCTAssertEqual(commitCount, 1)
        await client.stop()
    }

    func testTerminalTeardownCancelsBlockedReceiptBeforeJoiningGate()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000048",
            epochID: "remote-background-terminal-blocked-receipt",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let cancellationObserved = expectation(
            description: "terminal teardown cancelled receipt persistence"
        )
        let cancellationFlag = RemoteLockedFlag()
        let receiptStore = RemoteObserverDeliveryReceiptPersistenceGate {
            cancellationFlag.setTrue()
            cancellationObserved.fulfill()
        }
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { _ in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptStore.contains(signalID)
                    },
                    commit: { receipt in
                        await receiptStore.commitUntilCancelled(receipt)
                    }
                )
            }
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        try await fixture.source.advance(to: fixture.signalDate)
        await waitForBoundedAsyncCondition("blocked terminal receipt") {
            await receiptStore.waitUntilCommitCount(1)
        }

        let teardownTask = Task {
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
        }
        await fulfillment(of: [cancellationObserved], timeout: 1)
        if !cancellationFlag.value {
            await client.stop()
        }
        try await teardownTask.value

        let receiptWasStored = await receiptStore.isStored(
            "fixture-signal-1"
        )
        let completionCount = await fixture.source.signalCompletionCount(
            "fixture-signal-1"
        )
        XCTAssertTrue(receiptWasStored)
        XCTAssertEqual(completionCount, 1)
        await client.stop()
    }

    func testTerminalTeardownDrainsNoSubscriberCallbackBeforeStorageDeletion()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000031",
            epochID: "remote-background-terminal-drain",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000032"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let receiptProbe = RemoteProfileBoundObserverReceiptProbe(
            blockedProfileID: nil
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { paths in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptProbe.contains(
                            profileID: paths.profileID,
                            signalID: signalID
                        )
                    },
                    commit: { receipt in
                        await receiptProbe.commit(
                            profileID: paths.profileID,
                            receipt: receipt
                        )
                    }
                )
            }
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        await waitForBoundedAsyncCondition("no origin signal subscriber") {
            await fixture.source.waitUntilSignalSubscriberCount(0)
        }
        let originSubscriberCountBeforeTeardown = await fixture.source
            .signalSubscriberCount()
        XCTAssertEqual(originSubscriberCountBeforeTeardown, 0)
        try await fixture.source.advance(to: fixture.signalDate)

        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )

        let completionCount = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let completionAttemptCount = await fixture.source
            .signalCompletionAttemptCount("fixture-signal-1")
        let commitCount = await receiptProbe.commitCount(
            profileID: fixture.profile.id
        )
        let containsCount = await receiptProbe.containsCount(
            profileID: fixture.profile.id
        )
        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(completionAttemptCount, 1)
        XCTAssertEqual(commitCount, 1)
        XCTAssertEqual(containsCount, 1)
        let originSubscriberCountAfterTeardown = await fixture.source
            .signalSubscriberCount()
        let signalProductionIsQuiesced = await fixture.source
            .signalProductionIsCurrentlyQuiesced()
        XCTAssertEqual(originSubscriberCountAfterTeardown, 0)
        XCTAssertTrue(signalProductionIsQuiesced)
        await client.stop()
        try FileManager.default.removeItem(at: fixture.paths.rootDirectory)

        try await client.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        var replacementIterator = client.start().makeAsyncIterator()
        let replacementInitialState = await replacementIterator.next()
        XCTAssertNotNil(replacementInitialState)
        await waitForBoundedAsyncCondition("replacement subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(1)
        }
        try await fixture.source.advance(to: fixture.barrierDate)
        await waitForBoundedAsyncCondition("replacement barrier receipt") {
            await receiptProbe.waitUntilCommitted(
                signalID: "fixture-signal-2",
                profileID: replacementProfile.id
            )
        }
        await waitForBoundedAsyncCondition("replacement barrier completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-2",
                minimum: 1
            )
        }
        let finalOriginContainsCount = await receiptProbe.containsCount(
            profileID: fixture.profile.id
        )
        let finalOriginCommitCount = await receiptProbe.commitCount(
            profileID: fixture.profile.id
        )
        let finalOriginCompletionCount = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let finalOriginCompletionAttempts = await fixture.source
            .signalCompletionAttemptCount("fixture-signal-1")
        let replacementContainsIDs = await receiptProbe.containedSignalIDs(
            profileID: replacementProfile.id
        )
        let replacementCommitIDs = await receiptProbe.committedSignalIDs(
            profileID: replacementProfile.id
        )
        XCTAssertEqual(finalOriginContainsCount, containsCount)
        XCTAssertEqual(finalOriginCommitCount, commitCount)
        XCTAssertEqual(finalOriginCompletionCount, completionCount)
        XCTAssertEqual(
            finalOriginCompletionAttempts,
            completionAttemptCount
        )
        XCTAssertEqual(replacementContainsIDs, ["fixture-signal-2"])
        XCTAssertEqual(replacementCommitIDs, ["fixture-signal-2"])
        let replacementCompletionCount = await fixture.source
            .signalCompletionCount("fixture-signal-2")
        XCTAssertEqual(replacementCompletionCount, 1)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: fixture.paths.rootDirectory.path
            )
        )
        await client.stop()
    }

    func testDifferentProfileCannotMountBeforeOriginOwnershipRetires()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000033",
            epochID: "remote-background-owner-activation-guard"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000034"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        let sentinel = fixture.paths.rootDirectory.appendingPathComponent(
            "ordinary-stop-sentinel"
        )
        try Data("origin-retained".utf8).write(to: sentinel)
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        await client.stop()

        do {
            try await client.mountAuthenticatedProfile(
                replacementProfile,
                replacementPaths
            )
            XCTFail("replacement profile mounted before origin retirement")
        } catch let error as EnvironmentSignalOwnershipError {
            XCTAssertEqual(error, .activeOwnerNotRetired)
        } catch {
            XCTFail("unexpected replacement mount error: \(error)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinel.path))

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinel.path))
        await client.stop()
    }

    func testCancelledBootstrapMountCannotResurrectProfileAfterStop()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000041",
            epochID: "remote-cancelled-bootstrap-mount"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000042"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let sentinel = fixture.paths.rootDirectory.appendingPathComponent(
            "bootstrap-sentinel"
        )
        try Data("origin-retained".utf8).write(to: sentinel)
        let registration = RemoteBlockingCompetitionPushProbe()
        let lifecycleInvalidated = expectation(
            description: "stop invalidated bootstrap mount lease"
        )
        lifecycleInvalidated.assertForOverFulfill = false
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            pushRegistrationClient: registration.client,
            installationEnvironment: .sandbox,
            lifecycleInvalidationObserver: {
                lifecycleInvalidated.fulfill()
            }
        )

        let mountTask = Task {
            try await client.mountAuthenticatedProfile(
                fixture.profile,
                fixture.paths
            )
        }
        await waitForBoundedAsyncCondition("bootstrap register entered") {
            await registration.waitUntilRegisterStarts()
        }
        mountTask.cancel()
        let stopTask = Task { await client.stop() }
        await fulfillment(of: [lifecycleInvalidated], timeout: 1)
        await registration.releaseRegister()

        do {
            try await mountTask.value
            XCTFail("cancelled bootstrap mount unexpectedly succeeded")
        } catch is CancellationError {
        } catch {
            XCTFail("unexpected cancelled mount error: \(error)")
        }
        await stopTask.value

        var stoppedIterator = client.start().makeAsyncIterator()
        let stoppedInitialState = await stoppedIterator.next()
        XCTAssertNil(stoppedInitialState)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinel.path))

        try await client.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        var replacementIterator = client.start().makeAsyncIterator()
        let replacementInitialState = await replacementIterator.next()
        XCTAssertNotNil(replacementInitialState)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinel.path))
        await client.stop()
    }

    func testCancelledCommittedSameProfileRemountRemainsTerminallyRetirable()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000049",
            epochID: "remote-cancelled-committed-same-profile-remount"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000050"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "cancelled-commit-replacement",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let lifecycleInvalidated = expectation(
            description: "stop invalidated committed remount lease"
        )
        lifecycleInvalidated.assertForOverFulfill = false
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            lifecycleInvalidationObserver: {
                lifecycleInvalidated.fulfill()
            }
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        await fixture.source.blockNextSignalOwnershipCommit()

        let remountTask = Task {
            try await client.mountAuthenticatedProfile(
                fixture.profile,
                fixture.paths
            )
        }
        await waitForBoundedAsyncCondition("committed remount blocked") {
            await fixture.source.waitUntilSignalOwnershipCommitIsBlocked()
        }
        let stopTask = Task { await client.stop() }
        await fulfillment(of: [lifecycleInvalidated], timeout: 1)
        await fixture.source.releaseBlockedSignalOwnershipCommit()

        do {
            try await remountTask.value
            XCTFail("invalidated committed remount unexpectedly succeeded")
        } catch is CancellationError {
        } catch {
            XCTFail("unexpected committed remount error: \(error)")
        }
        await stopTask.value
        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        await client.stop()

        try await client.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        await client.stop()
    }

    func testFailedInitialMountReleasesNewOwnershipReservation() async throws {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000037",
            epochID: "remote-background-failed-new-activation"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try FileManager.default.removeItem(
            at: fixture.paths.installationsDirectory
        )
        try Data("not-a-directory".utf8).write(
            to: fixture.paths.installationsDirectory
        )
        let failedClient = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            appAttestServiceFactory: {
                RemoteCompetitionAppAttestServiceProbe()
            }
        )

        do {
            try await failedClient.mountAuthenticatedProfile(
                fixture.profile,
                fixture.paths
            )
            XCTFail("mount unexpectedly succeeded with invalid storage")
        } catch let error as CompetitionInstallationStateStoreFailure {
            XCTAssertEqual(error, .invalidDirectory)
        } catch {
            XCTFail("unexpected post-activation storage error: \(error)")
        }

        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000038"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let replacementClient = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )

        try await replacementClient.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        await replacementClient.stop()
    }

    func testFailedReplacementMountPreservesReusedOwnershipReservation()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000039",
            epochID: "remote-background-failed-reused-activation"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let ownerClient = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        try await ownerClient.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        await ownerClient.stop()

        try FileManager.default.removeItem(
            at: fixture.paths.installationsDirectory
        )
        try Data("not-a-directory".utf8).write(
            to: fixture.paths.installationsDirectory
        )
        let failedReplacement = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            appAttestServiceFactory: {
                RemoteCompetitionAppAttestServiceProbe()
            }
        )
        do {
            try await failedReplacement.mountAuthenticatedProfile(
                fixture.profile,
                fixture.paths
            )
            XCTFail("replacement mount unexpectedly succeeded")
        } catch let error as CompetitionInstallationStateStoreFailure {
            XCTAssertEqual(error, .invalidDirectory)
        } catch {
            XCTFail("unexpected replacement storage error: \(error)")
        }

        let otherProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000040"
            )!,
            displayName: "Beta Bob"
        )
        let otherPaths = AuthenticatedProfileStoragePaths(
            profileID: otherProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "other-profile",
                isDirectory: true
            )
        )
        for directory in otherPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let otherClient = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        do {
            try await otherClient.mountAuthenticatedProfile(
                otherProfile,
                otherPaths
            )
            XCTFail("failed replacement released a reused reservation")
        } catch let error as EnvironmentSignalOwnershipError {
            XCTAssertEqual(error, .activeOwnerNotRetired)
        } catch {
            XCTFail("unexpected other-profile mount error: \(error)")
        }

        try FileManager.default.removeItem(
            at: fixture.paths.installationsDirectory
        )
        try FileManager.default.createDirectory(
            at: fixture.paths.installationsDirectory,
            withIntermediateDirectories: true
        )
        try await ownerClient.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        try await ownerClient.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        await ownerClient.stop()
    }

    func testFailedSameProfileRemountCanTerminallyRetireOriginOwnership()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000043",
            epochID: "remote-background-failed-remount-terminal-retirement"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let originSentinel = fixture.paths.rootDirectory.appendingPathComponent(
            "failed-remount-origin-sentinel"
        )
        try Data("origin-retained".utf8).write(to: originSentinel)
        let originClient = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        try await originClient.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        await originClient.stop()

        try FileManager.default.removeItem(
            at: fixture.paths.installationsDirectory
        )
        try Data("not-a-directory".utf8).write(
            to: fixture.paths.installationsDirectory
        )
        let failedRemount = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            appAttestServiceFactory: {
                RemoteCompetitionAppAttestServiceProbe()
            }
        )
        do {
            try await failedRemount.mountAuthenticatedProfile(
                fixture.profile,
                fixture.paths
            )
            XCTFail("same-profile remount unexpectedly succeeded")
        } catch let error as CompetitionInstallationStateStoreFailure {
            XCTAssertEqual(error, .invalidDirectory)
        } catch {
            XCTFail("unexpected same-profile remount error: \(error)")
        }
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: originSentinel.path)
        )

        try FileManager.default.removeItem(
            at: fixture.paths.installationsDirectory
        )
        try FileManager.default.createDirectory(
            at: fixture.paths.installationsDirectory,
            withIntermediateDirectories: true
        )
        try await failedRemount.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        await failedRemount.stop()
        try FileManager.default.removeItem(at: fixture.paths.rootDirectory)

        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000044"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let replacementClient = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        do {
            try await replacementClient.mountAuthenticatedProfile(
                replacementProfile,
                replacementPaths
            )
        } catch {
            XCTFail(
                "replacement remained blocked after terminal retirement: "
                    + "\(error)"
            )
            return
        }
        await replacementClient.stop()
    }

    func testTerminalReceiptFailureKeepsCallbackRetryableAndBlocksReplacement()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000035",
            epochID: "remote-background-terminal-receipt-retry",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receiptProbe = RemoteObserverDeliveryReceiptRetryProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { _ in
                HealthKitObserverDeliveryReceiptClient { receipt in
                    try await receiptProbe.commitFailingFirst(receipt)
                }
            }
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        try await fixture.source.advance(to: fixture.signalDate)

        do {
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
            XCTFail("terminal teardown succeeded without a durable receipt")
        } catch {
        }
        let completionAfterFailure = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let attemptsAfterFailure = await receiptProbe.attemptedReceipts()
        XCTAssertEqual(completionAfterFailure, 0)
        XCTAssertEqual(attemptsAfterFailure.count, 1)

        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000047"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "terminal-receipt-replacement",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let replacementClient = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        do {
            try await replacementClient.mountAuthenticatedProfile(
                replacementProfile,
                replacementPaths
            )
            XCTFail("replacement mounted before terminal receipt retry")
        } catch let error as EnvironmentSignalOwnershipError {
            XCTAssertEqual(error, .activeOwnerNotRetired)
        } catch {
            XCTFail("unexpected replacement mount error: \(error)")
        }

        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        let receipts = await receiptProbe.attemptedReceipts()
        XCTAssertEqual(receipts.count, 2)
        XCTAssertEqual(receipts.first, receipts.last)
        let completionAfterRetry = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(completionAfterRetry, 1)
        await client.stop()
        try await replacementClient.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        await replacementClient.stop()
    }

    func testConcurrentAndPostSuccessTerminalPreparationIsIdempotent()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000037",
            epochID: "remote-background-terminal-idempotent",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receiptProbe = RemoteProfileBoundObserverReceiptProbe(
            blockedProfileID: fixture.profile.id
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { paths in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptProbe.contains(
                            profileID: paths.profileID,
                            signalID: signalID
                        )
                    },
                    commit: { receipt in
                        await receiptProbe.commit(
                            profileID: paths.profileID,
                            receipt: receipt
                        )
                    }
                )
            }
        )

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        try await fixture.source.advance(to: fixture.signalDate)
        let firstPrepare = Task {
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
        }
        await waitForBoundedAsyncCondition("first prepare receipt commit") {
            await receiptProbe.waitUntilCommitCount(
                1,
                profileID: fixture.profile.id
            )
        }

        let concurrentPrepareStarted = expectation(
            description: "concurrent prepare started"
        )
        let concurrentPrepare = Task {
            concurrentPrepareStarted.fulfill()
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
        }
        await fulfillment(of: [concurrentPrepareStarted], timeout: 1)
        await receiptProbe.releaseBlockedCommit()
        try await firstPrepare.value
        try await concurrentPrepare.value

        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        let containsCount = await receiptProbe.containsCount(
            profileID: fixture.profile.id
        )
        let commitCount = await receiptProbe.commitCount(
            profileID: fixture.profile.id
        )
        let completionCount = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let completionAttemptCount = await fixture.source
            .signalCompletionAttemptCount("fixture-signal-1")
        XCTAssertEqual(containsCount, 1)
        XCTAssertEqual(commitCount, 1)
        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(completionAttemptCount, 1)
        await client.stop()
    }

    func testTerminalTeardownBlocksQueuedRemoteCommands() async throws {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000036",
            epochID: "remote-background-terminal-command-gate",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let token = Data(repeating: 0x42, count: 32)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000036"
        )!
        let invite = try CompetitionInvite(
            competitionID: competitionID,
            token: token
        )
        let claim = try CompetitionInviteClaim(competitionID: competitionID)
        let commandProbe = RemoteCompetitionClientCommandProbe()
        var api = remoteAPI(
            listCompetitions: {
                await commandProbe.recordList()
                return []
            },
            createInvite: { request in
                await commandProbe.recordCreate(request)
                return invite
            },
            claimInvite: { request in
                await commandProbe.recordClaim(request)
                return claim
            }
        )
        api.archiveCompetition = { id in
            await commandProbe.recordArchive(id)
        }
        let receiptProbe = RemoteProfileBoundObserverReceiptProbe(
            blockedProfileID: fixture.profile.id
        )
        let client = CompetitionClient.remote(
            remoteAPI: api,
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { paths in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptProbe.contains(
                            profileID: paths.profileID,
                            signalID: signalID
                        )
                    },
                    commit: { receipt in
                        await receiptProbe.commit(
                            profileID: paths.profileID,
                            receipt: receipt
                        )
                    }
                )
            }
        )
        let createRequest = try CompetitionInviteCreationRequest(
            recipientProfileID: UUID(uuidString: "22000000-0000-4000-8000-000000000001")!,
            timeZoneIdentifier: "America/Los_Angeles",
            rematchParentID: nil,
            idempotencyKey: UUID(
                uuidString: "83000000-0000-4000-8000-000000000036"
            )!
        )
        let claimRequest = try CompetitionInviteClaimRequest(token: token)

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        try await fixture.source.advance(to: fixture.signalDate)
        let prepareTask = Task {
            try await client.prepareForProfileTeardown(
                requireRemoteInstallationRemoval: false
            )
        }
        await waitForBoundedAsyncCondition("blocked terminal receipt") {
            await receiptProbe.waitUntilCommitCount(
                1,
                profileID: fixture.profile.id
            )
        }

        let commandsStarted = expectation(
            description: "terminal commands queued"
        )
        commandsStarted.expectedFulfillmentCount = 4
        let reconcileTask = Task {
            commandsStarted.fulfill()
            return await client.reconcileAll(.pullToRefresh)
        }
        let archiveTask = Task {
            commandsStarted.fulfill()
            return await client.archive(CompetitionID(competitionID))
        }
        let createTask = Task {
            commandsStarted.fulfill()
            do {
                _ = try await client.createInvite(createRequest)
                return false
            } catch let error as EnvironmentSignalOwnershipError {
                return error == .activeOwnerNotRetired
            } catch {
                return false
            }
        }
        let claimTask = Task {
            commandsStarted.fulfill()
            do {
                _ = try await client.claimInvite(claimRequest)
                return false
            } catch let error as EnvironmentSignalOwnershipError {
                return error == .activeOwnerNotRetired
            } catch {
                return false
            }
        }
        await fulfillment(of: [commandsStarted], timeout: 1)
        await receiptProbe.releaseBlockedCommit()
        try await prepareTask.value

        let reconcilePublication = await reconcileTask.value
        let archivePublication = await archiveTask.value
        let createWasBlocked = await createTask.value
        let claimWasBlocked = await claimTask.value
        let listCount = await commandProbe.listCount()
        let createRequests = await commandProbe.createRequests()
        let claimRequests = await commandProbe.claimRequests()
        let archiveRequests = await commandProbe.archiveRequests()
        XCTAssertEqual(
            reconcilePublication.publicationRevision,
            archivePublication.publicationRevision
        )
        XCTAssertTrue(createWasBlocked)
        XCTAssertTrue(claimWasBlocked)
        XCTAssertEqual(listCount, 1)
        XCTAssertEqual(createRequests, [])
        XCTAssertEqual(claimRequests, [])
        XCTAssertEqual(archiveRequests, [])
        await client.stop()
    }

    func testCancelledQueuedCreateInviteDoesNotExecuteRemoteWrite()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000045",
            epochID: "remote-cancelled-command-gate"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let gate = RemoteNotificationOperationGate()
        let commandProbe = RemoteCompetitionClientCommandProbe()
        let token = Data(repeating: 0x45, count: 32)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let invite = try CompetitionInvite(
            competitionID: UUID(),
            token: token
        )
        let request = try CompetitionInviteCreationRequest(
            recipientProfileID: UUID(uuidString: "22000000-0000-4000-8000-000000000001")!,
            timeZoneIdentifier: "America/Los_Angeles",
            rematchParentID: nil,
            idempotencyKey: UUID()
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: {
                    await gate.enterAndWait()
                    await commandProbe.recordList()
                    return []
                },
                createInvite: { request in
                    await commandProbe.recordCreate(request)
                    return invite
                }
            ),
            environment: .accelerated(source: fixture.source)
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        let holdingOperation = Task {
            await client.reconcileAll(.pullToRefresh)
        }
        await gate.waitUntilEntered()

        let cancelledCreate = Task {
            try await client.createInvite(request)
        }
        for _ in 0..<20 { await Task.yield() }
        cancelledCreate.cancel()
        await gate.release()
        _ = await holdingOperation.value

        do {
            _ = try await cancelledCreate.value
            XCTFail("cancelled queued invite executed its remote write")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let createRequests = await commandProbe.createRequests()
        XCTAssertEqual(createRequests, [])
        await client.stop()
    }

    func testCancelledQueuedArchiveDoesNotExecuteRemoteWrite() async throws {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000046",
            epochID: "remote-cancelled-archive-gate"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let gate = RemoteNotificationOperationGate()
        let commandProbe = RemoteCompetitionClientCommandProbe()
        let competitionID = CompetitionID(UUID())
        var api = remoteAPI(listCompetitions: {
            await gate.enterAndWait()
            await commandProbe.recordList()
            return []
        })
        api.archiveCompetition = { id in
            await commandProbe.recordArchive(id)
        }
        let client = CompetitionClient.remote(
            remoteAPI: api,
            environment: .accelerated(source: fixture.source)
        )
        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        let holdingOperation = Task {
            await client.reconcileAll(.pullToRefresh)
        }
        await gate.waitUntilEntered()

        let cancelledArchive = Task {
            await client.archive(competitionID)
        }
        for _ in 0..<20 { await Task.yield() }
        cancelledArchive.cancel()
        await gate.release()
        _ = await holdingOperation.value
        _ = await cancelledArchive.value

        let archiveRequests = await commandProbe.archiveRequests()
        XCTAssertEqual(archiveRequests, [])
        await client.stop()
    }

    func testPendingBackgroundCallbackStaysBoundToOriginProfile()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000024",
            epochID: "remote-background-receipt-profile-switch",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000025"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let receiptProbe = RemoteProfileBoundObserverReceiptProbe(
            blockedProfileID: fixture.profile.id
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { paths in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptProbe.contains(
                            profileID: paths.profileID,
                            signalID: signalID
                        )
                    },
                    commit: { receipt in
                        await receiptProbe.commit(
                            profileID: paths.profileID,
                            receipt: receipt
                        )
                    }
                )
            }
        )

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var originIterator = client.start().makeAsyncIterator()
        _ = await originIterator.next()
        await waitForBoundedAsyncCondition("origin signal subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(1)
        }
        try await fixture.source.advance(to: fixture.signalDate)
        await waitForBoundedAsyncCondition("origin receipt commit") {
            await receiptProbe.waitUntilCommitCount(
                1,
                profileID: fixture.profile.id
            )
        }

        await client.stop()
        do {
            try await client.mountAuthenticatedProfile(
                replacementProfile,
                replacementPaths
            )
            XCTFail("replacement mounted before origin callback retirement")
        } catch let error as EnvironmentSignalOwnershipError {
            XCTAssertEqual(error, .activeOwnerNotRetired)
        } catch {
            XCTFail("unexpected replacement mount error: \(error)")
        }

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var recoveredIterator = client.start().makeAsyncIterator()
        _ = await recoveredIterator.next()
        await waitForBoundedAsyncCondition("recovered origin subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(2)
        }
        await waitForBoundedAsyncCondition("recovered origin completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-1",
                minimum: 1
            )
        }

        let originContainsCount = await receiptProbe.containsCount(
            profileID: fixture.profile.id
        )
        let originCommitCount = await receiptProbe.commitCount(
            profileID: fixture.profile.id
        )
        let completionAfterOriginRemount = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let completionAttemptsAfterOriginRemount = await fixture.source
            .signalCompletionAttemptCount("fixture-signal-1")
        XCTAssertEqual(originContainsCount, 2)
        XCTAssertEqual(originCommitCount, 1)
        XCTAssertEqual(completionAfterOriginRemount, 1)
        XCTAssertEqual(completionAttemptsAfterOriginRemount, 1)

        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        await client.stop()

        try await client.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        var replacementIterator = client.start().makeAsyncIterator()
        _ = await replacementIterator.next()
        await waitForBoundedAsyncCondition("replacement subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(3)
        }
        try await fixture.source.advance(to: fixture.barrierDate)
        await waitForBoundedAsyncCondition("replacement barrier commit") {
            await receiptProbe.waitUntilCommitted(
                signalID: "fixture-signal-2",
                profileID: replacementProfile.id
            )
        }
        await waitForBoundedAsyncCondition("replacement barrier completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-2",
                minimum: 1
            )
        }
        let replacementContainsSignalIDs = await receiptProbe
            .containedSignalIDs(profileID: replacementProfile.id)
        let replacementCommitSignalIDs = await receiptProbe
            .committedSignalIDs(profileID: replacementProfile.id)
        XCTAssertEqual(replacementContainsSignalIDs, ["fixture-signal-2"])
        XCTAssertEqual(replacementCommitSignalIDs, ["fixture-signal-2"])
        await client.stop()
    }

    func testBackgroundCallbackEmittedAfterStopRetainsPriorProfileOwner()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000026",
            epochID: "remote-background-no-subscriber-profile-switch",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000027"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let receiptProbe = RemoteProfileBoundObserverReceiptProbe(
            blockedProfileID: nil
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { paths in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptProbe.contains(
                            profileID: paths.profileID,
                            signalID: signalID
                        )
                    },
                    commit: { receipt in
                        await receiptProbe.commit(
                            profileID: paths.profileID,
                            receipt: receipt
                        )
                    }
                )
            }
        )

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var originIterator = client.start().makeAsyncIterator()
        _ = await originIterator.next()
        await waitForBoundedAsyncCondition("origin signal subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(1)
        }
        await client.stop()
        try FileManager.default.removeItem(at: fixture.paths.rootDirectory)
        await waitForBoundedAsyncCondition("zero signal subscribers") {
            await fixture.source.waitUntilSignalSubscriberCount(0)
        }
        let subscriberCountBeforeGapSignal = await fixture.source
            .signalSubscriberCount()
        XCTAssertEqual(subscriberCountBeforeGapSignal, 0)

        try await fixture.source.advance(to: fixture.signalDate)
        do {
            try await client.mountAuthenticatedProfile(
                replacementProfile,
                replacementPaths
            )
            XCTFail("replacement mounted before origin callback recovery")
        } catch let error as EnvironmentSignalOwnershipError {
            XCTAssertEqual(error, .activeOwnerNotRetired)
        } catch {
            XCTFail("unexpected replacement mount error: \(error)")
        }

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var recoveredIterator = client.start().makeAsyncIterator()
        _ = await recoveredIterator.next()
        await waitForBoundedAsyncCondition("recovered origin receipt") {
            await receiptProbe.waitUntilCommitted(
                signalID: "fixture-signal-1",
                profileID: fixture.profile.id
            )
        }
        await waitForBoundedAsyncCondition("recovered origin completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-1",
                minimum: 1
            )
        }

        let originContainsCount = await receiptProbe.containsCount(
            profileID: fixture.profile.id
        )
        let originCommitCount = await receiptProbe.commitCount(
            profileID: fixture.profile.id
        )
        let completionAfterOriginRemount = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        let completionAttemptsAfterOriginRemount = await fixture.source
            .signalCompletionAttemptCount("fixture-signal-1")
        XCTAssertEqual(originContainsCount, 1)
        XCTAssertEqual(originCommitCount, 1)
        XCTAssertEqual(completionAfterOriginRemount, 1)
        XCTAssertEqual(completionAttemptsAfterOriginRemount, 1)

        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        await client.stop()

        try await client.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        var replacementIterator = client.start().makeAsyncIterator()
        _ = await replacementIterator.next()
        await waitForBoundedAsyncCondition("replacement subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(3)
        }
        try await fixture.source.advance(to: fixture.barrierDate)
        await waitForBoundedAsyncCondition("replacement barrier commit") {
            await receiptProbe.waitUntilCommitted(
                signalID: "fixture-signal-2",
                profileID: replacementProfile.id
            )
        }
        await waitForBoundedAsyncCondition("replacement barrier completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-2",
                minimum: 1
            )
        }
        let replacementContainsSignalIDs = await receiptProbe
            .containedSignalIDs(profileID: replacementProfile.id)
        let replacementCommitSignalIDs = await receiptProbe
            .committedSignalIDs(profileID: replacementProfile.id)
        XCTAssertEqual(replacementContainsSignalIDs, ["fixture-signal-2"])
        XCTAssertEqual(replacementCommitSignalIDs, ["fixture-signal-2"])
        await client.stop()
    }

    func testReplacementClientRecoversSameProfileBackgroundCallback()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000028",
            epochID: "remote-background-client-replacement",
            replaysPendingCompletionSignals: true
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receiptProbe = RemoteProfileBoundObserverReceiptProbe(
            blockedProfileID: fixture.profile.id
        )
        let makeClient = {
            CompetitionClient.remote(
                remoteAPI: self.remoteAPI(listCompetitions: { [] }),
                environment: .accelerated(source: fixture.source),
                observerDeliveryReceiptFactory: { paths in
                    HealthKitObserverDeliveryReceiptClient(
                        contains: { signalID in
                            await receiptProbe.contains(
                                profileID: paths.profileID,
                                signalID: signalID
                            )
                        },
                        commit: { receipt in
                            await receiptProbe.commit(
                                profileID: paths.profileID,
                                receipt: receipt
                            )
                        }
                    )
                }
            )
        }

        do {
            let originClient = makeClient()
            try await originClient.mountAuthenticatedProfile(
                fixture.profile,
                fixture.paths
            )
            var originIterator = originClient.start().makeAsyncIterator()
            _ = await originIterator.next()
            await waitForBoundedAsyncCondition("origin subscription") {
                await fixture.source.waitUntilSignalSubscriptionCount(1)
            }
            try await fixture.source.advance(to: fixture.signalDate)
            await waitForBoundedAsyncCondition("origin receipt commit") {
                await receiptProbe.waitUntilCommitCount(
                    1,
                    profileID: fixture.profile.id
                )
            }
            await originClient.stop()
        }

        let replacementClient = makeClient()
        try await replacementClient.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var replacementIterator = replacementClient.start()
            .makeAsyncIterator()
        _ = await replacementIterator.next()
        await waitForBoundedAsyncCondition("replacement subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(2)
        }
        try await fixture.source.advance(to: fixture.barrierDate)
        await waitForBoundedAsyncCondition("replacement barrier completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-2",
                minimum: 1
            )
        }

        let originCompletionCount = await fixture.source
            .signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(originCompletionCount, 1)
        await replacementClient.stop()
    }

    func testQueuedOriginSummarySignalCannotReconcileReplacementProfile()
        async throws
    {
        let fixture = try makeObserverSignalFixture(
            profileID: "81000000-0000-4000-8000-000000000029",
            epochID: "remote-summary-profile-switch"
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let replacementProfile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000030"
            )!,
            displayName: "Beta Bob"
        )
        let replacementPaths = AuthenticatedProfileStoragePaths(
            profileID: replacementProfile.id,
            rootDirectory: fixture.root.appendingPathComponent(
                "replacement-profile",
                isDirectory: true
            )
        )
        for directory in replacementPaths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let listProbe = RemoteCompetitionClientProbe()
        let receiptProbe = RemoteProfileBoundObserverReceiptProbe(
            blockedProfileID: nil
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                await listProbe.recordList()
                return []
            }),
            environment: .accelerated(source: fixture.source),
            observerDeliveryReceiptFactory: { paths in
                HealthKitObserverDeliveryReceiptClient(
                    contains: { signalID in
                        await receiptProbe.contains(
                            profileID: paths.profileID,
                            signalID: signalID
                        )
                    },
                    commit: { receipt in
                        await receiptProbe.commit(
                            profileID: paths.profileID,
                            receipt: receipt
                        )
                    }
                )
            }
        )

        try await client.mountAuthenticatedProfile(
            fixture.profile,
            fixture.paths
        )
        var originIterator = client.start().makeAsyncIterator()
        _ = await originIterator.next()
        await waitForBoundedAsyncCondition("origin signal subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(1)
        }
        let originActivation = try await fixture.source.activateSignalOwnership(
            for: fixture.profile.id
        )
        let originScope = originActivation.scope
        try await client.prepareForProfileTeardown(
            requireRemoteInstallationRemoval: false
        )
        await client.stop()

        try await client.mountAuthenticatedProfile(
            replacementProfile,
            replacementPaths
        )
        var replacementIterator = client.start().makeAsyncIterator()
        _ = await replacementIterator.next()
        await waitForBoundedAsyncCondition("replacement subscription") {
            await fixture.source.waitUntilSignalSubscriptionCount(2)
        }
        let replacementActivation = try await fixture.source
            .activateSignalOwnership(
            for: replacementProfile.id
        )
        let replacementScope = replacementActivation.scope
        await fixture.source.emitSignal(
            .summaryUpdate,
            ownershipScope: originScope
        )
        await fixture.source.emitSignal(
            .observerWakeupBackground,
            ownershipScope: replacementScope
        )
        await waitForBoundedAsyncCondition("replacement barrier commit") {
            await receiptProbe.waitUntilCommitted(
                signalID: "fixture-signal-2",
                profileID: replacementProfile.id
            )
        }
        await waitForBoundedAsyncCondition("replacement barrier completion") {
            await fixture.source.waitUntilSignalCompletionCount(
                "fixture-signal-2",
                minimum: 1
            )
        }

        let replacementContainsSignalIDs = await receiptProbe
            .containedSignalIDs(profileID: replacementProfile.id)
        let replacementCommitSignalIDs = await receiptProbe
            .committedSignalIDs(profileID: replacementProfile.id)
        let listCount = await listProbe.listCount()
        let originCompletionAttempts = await fixture.source
            .signalCompletionAttemptCount("fixture-signal-1")
        XCTAssertEqual(listCount, 4)
        XCTAssertEqual(replacementContainsSignalIDs, ["fixture-signal-2"])
        XCTAssertEqual(replacementCommitSignalIDs, ["fixture-signal-2"])
        XCTAssertEqual(originCompletionAttempts, 0)
        await client.stop()
    }

    func testConcurrentReconciliationsUseOneSerializedCanonicalOperation()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let probe = SerializedRemoteCompetitionListProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                await probe.listCompetitions()
            }),
            environment: try environment(),
            refreshTiming: .immediate
        )
        try await client.mountAuthenticatedProfile(profile, paths)

        let first = Task {
            await client.reconcileAll(.pullToRefresh)
        }
        await probe.waitUntilFirstCallEntered()
        let second = Task {
            await client.reconcileAll(.foreground)
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        let maximumBeforeRelease = await probe.maximumConcurrentCalls()
        await probe.releaseFirstCall()
        let firstPublication = await first.value
        let secondPublication = await second.value
        let maximumAfterRelease = await probe.maximumConcurrentCalls()

        XCTAssertEqual(maximumBeforeRelease, 1)
        XCTAssertEqual(maximumAfterRelease, 1)
        XCTAssertEqual(
            Set([
                firstPublication.publicationRevision,
                secondPublication.publicationRevision,
            ]),
            Set([1, 2])
        )
        await client.stop()
    }

    func testRelaunchOfflinePublishesProfileScopedDurableCache()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let expiresAt = createdAt.addingTimeInterval(48 * 60 * 60)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: expiresAt
        )
        let page = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        let online = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            environment: try environment(),
            refreshTiming: .immediate
        )

        try await online.mountAuthenticatedProfile(profile, paths)
        var onlineIterator = online.start().makeAsyncIterator()
        let nextOnlinePublication = await awaitNext(&onlineIterator)
        let onlinePublication = try XCTUnwrap(nextOnlinePublication)
        XCTAssertEqual(
            onlinePublication.dashboard.competitions.map(\.id),
            [CompetitionID(competitionID)]
        )
        XCTAssertEqual(onlinePublication.dashboard.issues, [])
        await online.stop()

        let offline = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                throw CompetitionRemoteFailure.operationFailed
            }),
            environment: try environment(),
            refreshTiming: .immediate
        )
        try await offline.mountAuthenticatedProfile(profile, paths)
        var offlineIterator = offline.start().makeAsyncIterator()
        let nextOfflinePublication = await awaitNext(&offlineIterator)
        let offlinePublication = try XCTUnwrap(nextOfflinePublication)

        XCTAssertEqual(
            offlinePublication.dashboard.competitions.map(\.id),
            [CompetitionID(competitionID)]
        )
        XCTAssertEqual(
            offlinePublication.dashboard.issues,
            [.remoteUnavailable]
        )
        await offline.stop()
    }

    func testDiscoveryFailureIssueKeepsRemoteAndStorageFailuresDistinct() {
        XCTAssertNil(
            RemoteCompetitionRuntimeFailure.cancelled.competitionClientIssue
        )
        XCTAssertEqual(
            RemoteCompetitionRuntimeFailure.discoveryUnavailable
                .competitionClientIssue,
            .remoteUnavailable
        )
        XCTAssertEqual(
            RemoteCompetitionRuntimeFailure.storageUnavailable
                .competitionClientIssue,
            .storageUnavailable
        )
        let nonRetryableFailures: [RemoteCompetitionRuntimeFailure] = [
            .unauthenticated,
            .forbidden,
            .profileMismatch,
            .competitionNotMaterialized,
            .serverContractMismatch,
            .cursorRetryLimitExceeded,
        ]
        XCTAssertEqual(
            nonRetryableFailures.map(\.competitionClientIssue),
            Array(repeating: .remoteFailure, count: nonRetryableFailures.count)
        )
    }

    func testRemoteDiscoveryIssueHasTruthfulRetryingMessage() {
        XCTAssertEqual(
            competitionIssueSummary([.remoteUnavailable], attributedIDs: []),
            "Offline. Scores update when you reconnect."
        )
        XCTAssertEqual(
            competitionIssueSummary([.storageUnavailable], attributedIDs: []),
            "Match storage on this iPhone is unavailable."
        )
        XCTAssertEqual(
            competitionIssueSummary([.remoteFailure], attributedIDs: []),
            "Matches could not be refreshed."
        )
        XCTAssertEqual(
            competitionIssueSummary(
                [.remoteUnavailable, .authorizationUnavailable],
                attributedIDs: []
            ),
            "HealthComp can’t read Health. Check Account → Health."
        )
    }

    func testLapsedPendingChallengeShowsAsExpiredForOneDayOnlyOnTheDashboard()
        throws
    {
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "83000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let competitionID = UUID(
            uuidString: "83000000-0000-4000-8000-000000000002"
        )!
        let expiresAt = Date(timeIntervalSince1970: 1_786_032_000)
        let materialization = RemoteCompetitionMaterialization(
            descriptor: try pendingDescriptor(
                competitionID: competitionID,
                profile: profile,
                expiresAt: expiresAt
            ),
            journal: try LoadedCompetitionJournal(
                journal: try CompetitionJournal(
                    genesis: try CompetitionGenesis(
                        competitionID: CompetitionID(competitionID),
                        direction: .outgoing,
                        createdAt: expiresAt.addingTimeInterval(-48 * 60 * 60),
                        expiresAt: expiresAt,
                        scoringPolicy: .healthKitCompatibility,
                        downwardRevisionPolicy: .maximumObserved
                    )
                ),
                source: .primary
            )
        )
        func context(_ wallDate: Date) -> CompetitionEnvironmentContext {
            CompetitionEnvironmentContext(
                instant: EnvironmentInstant(
                    wallDate: wallDate,
                    monotonic: MonotonicInstant(
                        epochID: "remote-lapsed-pending",
                        nanoseconds: 1_000
                    )
                ),
                timeZoneIdentifier: "UTC"
            )
        }
        let hourLater = context(expiresAt.addingTimeInterval(3_600))

        let dashboard = RemoteCompetitionProjector.dashboard(
            materializations: [materialization],
            profile: profile,
            context: hourLater,
            issues: []
        )
        XCTAssertEqual(
            dashboard.competitions.map(\.lifecycle),
            [.expired(at: expiresAt, direction: .outgoing)]
        )
        XCTAssertEqual(dashboard.hiddenTerminalCompetitionCount, 0)

        let nextDay = RemoteCompetitionProjector.dashboard(
            materializations: [materialization],
            profile: profile,
            context: context(expiresAt.addingTimeInterval(24 * 60 * 60)),
            issues: []
        )
        XCTAssertEqual(nextDay.competitions, [])
        XCTAssertEqual(nextDay.hiddenTerminalCompetitionCount, 1)

        XCTAssertEqual(
            RemoteCompetitionProjector.notificationCompetition(
                from: materialization,
                profile: profile,
                context: hourLater
            )?.lifecycle,
            .pending(direction: .outgoing, expiresAt: expiresAt)
        )
        XCTAssertEqual(
            RemoteCompetitionProjector.notificationCompetition(
                from: materialization,
                profile: profile,
                context: hourLater,
                isFresh: false
            )?.evaluationFreshness,
            .notFresh
        )
    }

    func testRemoteAwardsAreWinsOnlyNewestFirst() {
        func week(
            _ id: String,
            _ name: String,
            _ outcome: CompetitionOutcome,
            completedAt: TimeInterval
        ) -> CompetitionPresentation {
            let completed = Date(timeIntervalSince1970: completedAt)
            return CompetitionPresentation(
                id: CompetitionID(UUID(uuidString: id)!),
                ownerDisplayName: "Beta Alice",
                opponentDisplayName: name,
                opponentIdentity: "remote-profile:v1:\(id.lowercased())",
                lifecycle: .completed(
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completed
                ),
                acceptedConfiguration: nil,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                lastRefresh: nil,
                tally: nil,
                terminalResult: CompetitionTerminalPresentation(
                    userPoints: 0,
                    opponentPoints: 0,
                    outcome: outcome,
                    basis: .stableAcrossPostBoundaryReads,
                    completedAt: completed
                )
            )
        }
        let older = week("84000000-0000-4000-8000-000000000001", "Hermes", .win, completedAt: 1_000)
        let loss = week("84000000-0000-4000-8000-000000000002", "Andy", .loss, completedAt: 2_000)
        let newer = week("84000000-0000-4000-8000-000000000003", "Andy", .win, completedAt: 3_000)

        let awards = RemoteCompetitionProjector.awards(from: [older, loss, newer])

        XCTAssertEqual(awards.map(\.competitionID), [newer.id, older.id])
        XCTAssertEqual(awards.map(\.friendDisplayName), ["Andy", "Hermes"])
        XCTAssertEqual(
            awards.map(\.opponentIdentity),
            [newer.opponentIdentity, older.opponentIdentity]
        )
    }

    func testRemotePublicationSchedulesThroughRuntimeNeutralCoordinator()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        let notifications = RemoteCompetitionNotificationProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            environment: try environment(),
            notificationClient: notifications.client,
            notificationPreferencesFactory: { _ in
                .constant(mutedOpponentIdentities: [])
            }
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        let request = await notifications.firstUpsert()

        XCTAssertEqual(
            request.identifier,
            CompetitionNotificationIdentifier.scheduled(
                competitionID: CompetitionID(competitionID),
                family: .inviteExpiry
            )
        )
        XCTAssertEqual(request.route, .competition(CompetitionID(competitionID)))
        await client.stop()
    }

    func testStopCancelsPriorNotificationAfterTransientReconciliationFailure()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        let fetches = RemoteCompetitionFetchSequenceProbe(page: page)
        let moved = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            nextServerSequence: 3
        )
        let notifications = RemoteCompetitionNotificationProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { await fetches.isFailing ? [moved] : [descriptor] },
                fetchChanges: { _, _ in try await fetches.fetch() }
            ),
            environment: try environment(),
            notificationClient: notifications.client,
            notificationPreferencesFactory: { _ in
                .constant(mutedOpponentIdentities: [])
            },
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        let scheduled = await notifications.firstUpsert()
        let initiallyPending = await notifications.pendingIdentifiers()
        XCTAssertEqual(initiallyPending, [scheduled.identifier])
        await fetches.failSubsequentFetches()

        let failed = await client.reconcileAll(.pullToRefresh)
        XCTAssertEqual(
            failed.dashboard.issues,
            [.competitionFailures([CompetitionID(competitionID)])]
        )
        await client.stop()

        let remaining = await notifications.pendingIdentifiers()
        XCTAssertEqual(remaining, [], "Profile teardown must cancel prior work")
    }

    func testStopCancelsGroupMatchNotificationsOutsideTheMountedDuels() async throws {
        let (profile, paths) = try widgetTestProfile()
        let notifications = RemoteCompetitionNotificationProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: try environment(),
            notificationClient: notifications.client,
            notificationPreferencesFactory: { _ in
                .constant(mutedOpponentIdentities: [])
            }
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        let banter = CompetitionNotificationIdentifier.competitionPrefix(CompetitionID(UUID())) + "banter"
        await notifications.seedPending(banter)

        await client.stop()

        let remaining = await notifications.pendingIdentifiers()
        XCTAssertEqual(remaining, [], "Sign-out must clear group match notifications too")
    }

    func testRealtimeWakeUpsDuringAPassShareTheNextPass() async throws {
        let (profile, paths) = try widgetTestProfile()
        let probe = ReconcileBurstProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: {
                await probe.list()
                return []
            }),
            environment: try environment(),
            realtimeClient: CompetitionRealtimeClient(
                wakeUps: { _ in
                    AsyncStream(unfolding: { await probe.pull() })
                },
                stop: {}
            )
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()

        var allPulled = false
        for _ in 0..<500 {
            allPulled = await probe.allPulled
            if allPulled { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(allPulled, "Wake-ups waited behind a pass in flight")
        await probe.release()
        await client.stop()

        let lists = await probe.listCount
        XCTAssertLessThanOrEqual(lists, 3)
    }

    func testAWakeUpDuringAFailingPassLoadsEveryListAgain() async throws {
        let (profile, paths) = try widgetTestProfile()
        let lists = ChallengeFetchCounter()
        let reactions = ChallengeFetchCounter()
        var api = remoteAPI(listCompetitions: {
            if lists.next() <= 2 { throw CompetitionRemoteFailure.retryableTransport }
            return []
        })
        api.listReactions = {
            _ = reactions.next()
            return []
        }
        let (wakeUps, continuation) = AsyncStream<CompetitionRealtimeWakeUp>.makeStream()
        continuation.yield(CompetitionRealtimeWakeUp(reason: .broadcast, serverCursorHint: 9))
        let client = CompetitionClient.remote(
            remoteAPI: api,
            environment: try environment(),
            realtimeClient: CompetitionRealtimeClient(wakeUps: { _ in wakeUps }, stop: {}),
            refreshTiming: CompetitionRefreshTiming(retryDelay: .milliseconds(20), foregroundInterval: 0)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let first = await awaitNext(&iterator)
        XCTAssertEqual(first?.dashboard.issues, [])
        for _ in 0..<200 where reactions.count < 2 {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(reactions.count, 2, "The lists of a running pass can be older than the wake-up")
        await client.stop()
    }

    private func savedHomeAPI(
        for profile: AuthenticatedProfile,
        answers: ServerAnswerGate,
        failsMetrics: LockIsolated<Bool> = LockIsolated(false)
    ) throws -> CompetitionRemoteAPI {
        let creatorID = UUID(uuidString: "82000000-0000-4000-8000-000000000002")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            competitionID: UUID(uuidString: "82000000-0000-4000-8000-000000000001")!,
            creatorID: creatorID,
            inviteeID: profile.id,
            createdAt: createdAt
        )
        let page = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profile.id,
            createdAt: createdAt
        )
        let challenge = CompetitionChallengeList.Incoming(
            competitionID: UUID(uuidString: "82000000-0000-4000-8000-0000000000c1")!,
            sender: AuthenticatedProfile(
                id: UUID(uuidString: "82000000-0000-4000-8000-0000000000c2")!,
                displayName: "Naren"
            ),
            timeZoneIdentifier: "UTC",
            createdAt: .distantPast,
            expiresAt: .distantFuture
        )
        var api = remoteAPI(
            listCompetitions: {
                try await answers.wait()
                return [descriptor]
            },
            fetchChanges: { _, _ in page }
        )
        api.listChallenges = {
            try await answers.wait()
            return CompetitionChallengeList(incoming: [challenge], closed: [])
        }
        api.listReactions = { [] }
        api.listSleepScoring = { [] }
        api.listCompetitionMetrics = {
            try await answers.wait()
            if failsMetrics.value { throw CompetitionRemoteFailure.serverContractMismatch }
            return [CompetitionMetricsRecord(
                competitionID: descriptor.competitionID,
                metrics: [.move, .exercise]
            )]
        }
        return api
    }

    private func finishedSleepMatchClient(
        for profile: AuthenticatedProfile,
        calls: LockIsolated<[String]>,
        hasEveryScore: Bool = true,
        opponentNight: LockIsolated<Bool> = LockIsolated(false),
        submit: @escaping @Sendable (Int) throws -> Void = { _ in }
    ) throws -> CompetitionClient {
        let creatorID = UUID(uuidString: "82000000-0000-4000-8000-000000000002")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            competitionID: UUID(uuidString: "82000000-0000-4000-8000-000000000001")!,
            creatorID: creatorID, inviteeID: profile.id, createdAt: createdAt,
            nextServerSequence: hasEveryScore ? 11 : 4
        )
        let accepted = try scheduledHistoryPage(
            descriptor: descriptor, creatorID: creatorID, inviteeID: profile.id, createdAt: createdAt
        )
        let scores = try (1...7).map { ordinal -> CompetitionChange in
            let wire = try RemoteScoreRevisionWireV1(
                competitionID: descriptor.competitionID, participantID: profile.id, dayOrdinal: ordinal,
                moveMode: "activeEnergyKilocalories", standMode: "standHours",
                moveBasisPoints: 10_000, exerciseBasisPoints: 10_000, standBasisPoints: 10_000,
                availabilityReason: "available", scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
                clientRevision: Int64(ordinal)
            )
            let evaluatedAt = createdAt.addingTimeInterval(TimeInterval(7_200 + ordinal * 60))
            return try CompetitionChange(
                serverSequence: Int64(ordinal + 3), kind: .scoreRevisionRecorded,
                entityID: profile.id, occurredAt: evaluatedAt,
                payload: .score(try CompetitionScoreChange(
                    participantProfileID: profile.id, dayOrdinal: ordinal, clientRevision: Int64(ordinal),
                    moveMode: wire.moveMode, standMode: wire.standMode,
                    moveBasisPoints: wire.moveBasisPoints, exerciseBasisPoints: wire.exerciseBasisPoints,
                    standBasisPoints: wire.standBasisPoints, acceptedCentiPoints: wire.acceptedCentiPoints,
                    availabilityReason: wire.availabilityReason,
                    scoringPolicyIdentity: wire.scoringPolicyIdentity,
                    wireDigestVersion: 1, wireContentSHA256: wire.wireContentSHA256,
                    serverSequence: Int64(ordinal + 3), evaluatedAt: evaluatedAt
                ))
            )
        }
        let page = hasEveryScore ? try CompetitionChangePage(
            competitionID: descriptor.competitionID, afterServerSequence: 0,
            snapshotServerSequence: 10, nextServerSequence: 10, hasMore: false,
            changes: accepted.changes + scores
        ) : accepted
        var api = remoteAPI(listCompetitions: { [descriptor] }, fetchChanges: { _, _ in page })
        api.listChallenges = { .empty }
        api.listReactions = { [] }
        api.listCompetitionMetrics = {
            [CompetitionMetricsRecord(competitionID: descriptor.competitionID, metrics: .all)]
        }
        api.listSleepScoring = {
            let isNew = opponentNight.withValue { wasSent in defer { wasSent = false }; return wasSent }
            return [CompetitionSleepMatch(
                competitionID: descriptor.competitionID,
                nights: isNew ? [CompetitionSleepNight(profileID: creatorID, dayOrdinal: 7, basisPoints: 9_000)] : []
            )]
        }
        api.submitSleepNight = { night, _ in
            try submit(night.dayOrdinal)
            calls.withValue { $0.append("night \(night.dayOrdinal)") }
        }
        api.submitAttestation = { request in
            calls.withValue { $0.append("final scores") }
            return try CompetitionAttestationReceipt(
                disposition: .appended,
                windowCommitmentSHA256: request.windowCommitmentSHA256,
                entityServerSequence: 11
            )
        }
        let calendar = try CompetitionCalendar(timeZoneIdentifier: "America/Los_Angeles")
        let dayOne = try calendar.startOfDay(
            CompetitionDay(era: 1, year: 2026, month: 8, day: 13, timeZoneIdentifier: calendar.timeZoneIdentifier)
        )
        let nights = (0..<7).map { day in
            let wake = dayOne.addingTimeInterval(Double(day) * 86_400 + 6 * 3_600)
            return SleepSample(interval: DateInterval(start: wake.addingTimeInterval(-7 * 3_600), end: wake), source: .watch)
        }
        return .remote(
            remoteAPI: api,
            environment: try environment(
                at: dayOne.addingTimeInterval(7 * 86_400 + 9 * 3_600), sleep: nights,
                closesEveryRing: hasEveryScore
            ),
            refreshTiming: .immediate
        )
    }

    func testAFirstLaunchAfterTheWeekSendsEveryNightBeforeTheFinalScores() async throws {
        let (profile, paths) = try widgetTestProfile()
        let calls = LockIsolated<[String]>([])
        let client = try finishedSleepMatchClient(
            for: profile, calls: calls, opponentNight: LockIsolated(true)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let shown = await awaitNext(&iterator)
        await client.stop()

        XCTAssertEqual(calls.value, (1...7).map { "night \($0)" } + ["final scores"], "Each goes out once")
        let sleep = shown?.dashboard.competitions.first?.sleep
        XCTAssertEqual(sleep?.owner.count, 7)
        XCTAssertEqual(sleep?.opponent, [7: 90], "Their newer night stays")
    }

    func testANightThatCannotBeSentHoldsTheFinalScores() async throws {
        let (profile, paths) = try widgetTestProfile()
        let calls = LockIsolated<[String]>([])
        let isOffline = LockIsolated(true)
        let client = try finishedSleepMatchClient(for: profile, calls: calls) { day in
            if day == 4, isOffline.value { throw CompetitionRemoteFailure.retryableTransport }
        }
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await awaitNext(&iterator)
        XCTAssertTrue(calls.value.contains("night 7"))
        XCTAssertFalse(calls.value.contains("final scores"), "The match would close without night 4")

        isOffline.setValue(false)
        _ = await client.reconcileAll(.pullToRefresh)
        await client.stop()
        let night = try XCTUnwrap(calls.value.firstIndex(of: "night 4"))
        let final = try XCTUnwrap(calls.value.firstIndex(of: "final scores"))
        XCTAssertLessThan(night, final)
    }

    func testARefusedNightNeverHoldsTheFinalScores() async throws {
        let (profile, paths) = try widgetTestProfile()
        let calls = LockIsolated<[String]>([])
        let client = try finishedSleepMatchClient(for: profile, calls: calls) { _ in
            throw CompetitionRemoteFailure.operationFailed
        }
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await awaitNext(&iterator)
        await client.stop()
        XCTAssertEqual(calls.value, ["final scores"])
    }

    func testNothingWaitsForSleepAfterTheDeadline() async throws {
        let (profile, paths) = try widgetTestProfile()
        let calls = LockIsolated<[String]>([])
        let client = try finishedSleepMatchClient(for: profile, calls: calls, hasEveryScore: false) { _ in
            throw CompetitionRemoteFailure.retryableTransport
        }
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await awaitNext(&iterator)
        await client.stop()
        XCTAssertEqual(calls.value, ["final scores"], "The server takes no nights any more")
    }

    func testRelaunchShowsSavedMatchesBeforeTheServerAnswers() async throws {
        let (profile, paths) = try widgetTestProfile()
        let answers = ServerAnswerGate()
        let widgets = WidgetSnapshotSpy()
        func client() throws -> CompetitionClient {
            .remote(
                remoteAPI: try savedHomeAPI(for: profile, answers: answers),
                environment: try environment(),
                widgetSnapshots: widgets.client,
                refreshTiming: .immediate
            )
        }

        let firstLaunch = try client()
        try await firstLaunch.mountAuthenticatedProfile(profile, paths)
        await answers.open()
        var firstIterator = firstLaunch.start().makeAsyncIterator()
        let refreshedValue = await awaitNext(&firstIterator)
        let refreshed = try XCTUnwrap(refreshedValue)
        XCTAssertEqual(refreshed.dashboard.competitions.count, 2)
        await firstLaunch.stop()
        let writes = widgets.writes.count
        XCTAssertGreaterThan(writes, 0)

        await answers.close()
        let relaunch = try client()
        try await relaunch.mountAuthenticatedProfile(profile, paths)
        var iterator = relaunch.start().makeAsyncIterator()
        let savedValue = await awaitNext(&iterator)
        let saved = try XCTUnwrap(savedValue)
        XCTAssertEqual(
            saved.dashboard.competitions.map(\.id),
            refreshed.dashboard.competitions.map(\.id)
        )
        XCTAssertEqual(
            saved.dashboard.competitions.map(\.metrics),
            refreshed.dashboard.competitions.map(\.metrics)
        )
        XCTAssertEqual(saved.dashboard.issues, [])
        XCTAssertEqual(widgets.writes.count, writes, "Saved matches must only change the screen")

        await answers.refuse()
        let offlineValue = await awaitNext(&iterator)
        let offline = try XCTUnwrap(offlineValue)
        XCTAssertEqual(
            offline.dashboard.competitions.map(\.id),
            refreshed.dashboard.competitions.map(\.id)
        )
        XCTAssertFalse(offline.dashboard.issues.isEmpty)

        await answers.open()
        let online = await relaunch.reconcileAll(.pullToRefresh)
        XCTAssertEqual(online.dashboard.issues, [])
        XCTAssertGreaterThan(widgets.writes.count, writes)
        await relaunch.stop()
    }

    func testLaunchWaitsForTheServerWithoutACompleteSavedHome() async throws {
        let (profile, paths) = try widgetTestProfile()
        let answers = ServerAnswerGate()
        let failsMetrics = LockIsolated(true)
        func opensBeforeTheServerAnswers() async throws -> Bool {
            await answers.close()
            let client = CompetitionClient.remote(
                remoteAPI: try savedHomeAPI(
                    for: profile, answers: answers, failsMetrics: failsMetrics
                ),
                environment: try environment(),
                refreshTiming: .immediate
            )
            try await client.mountAuthenticatedProfile(profile, paths)
            let hasOpened = LockIsolated(false)
            let first = Task {
                var iterator = client.start().makeAsyncIterator()
                _ = await iterator.next()
                hasOpened.setValue(true)
            }
            for _ in 0..<400 {
                if await answers.waiting > 0 { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let waiting = await answers.waiting
            XCTAssertGreaterThan(waiting, 0, "The refresh must reach the server")
            try await Task.sleep(for: .milliseconds(30))
            let opened = hasOpened.value
            await answers.open()
            await first.value
            await client.stop()
            return opened
        }

        for _ in 0..<2 {
            let withoutMetrics = try await opensBeforeTheServerAnswers()
            XCTAssertFalse(withoutMetrics, "A list that never loaded leaves the totals unknown")
        }
        failsMetrics.setValue(false)
        _ = try await opensBeforeTheServerAnswers()
        let complete = try await opensBeforeTheServerAnswers()
        XCTAssertTrue(complete)

        try FileManager.default.removeItem(
            at: paths.serverCursorsDirectory.appendingPathComponent("competition-inventory.v1.json")
        )
        let withoutInventory = try await opensBeforeTheServerAnswers()
        XCTAssertFalse(withoutInventory, "The saved lists belong to matches that did not load")
        let again = try await opensBeforeTheServerAnswers()
        XCTAssertTrue(again)
    }

    func testReturningToTheAppSkipsAPassThatJustSucceeded() async throws {
        let (profile, paths) = try widgetTestProfile()
        let lists = ChallengeFetchCounter()
        let failing = LockIsolated("")
        let environment = try environment()
        var api = remoteAPI(listCompetitions: {
            _ = lists.next()
            if failing.value == "matches" { throw CompetitionRemoteFailure.serverContractMismatch }
            return []
        })
        api.listChallenges = {
            if failing.value == "challenges" { throw CompetitionRemoteFailure.retryableTransport }
            return .empty
        }
        api.listReactions = { [] }
        api.listSleepScoring = { [] }
        api.listGroupMatches = {
            if failing.value == "groups" { throw CompetitionRemoteFailure.retryableTransport }
            return Data(#"{"version":1,"matches":[]}"#.utf8)
        }
        let client = CompetitionClient.remote(remoteAPI: api, environment: environment)
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let first = await awaitNext(&iterator)
        XCTAssertEqual(lists.count, 1)

        let recent = await client.reconcileAll(.foreground)
        XCTAssertEqual(recent, first)
        XCTAssertEqual(lists.count, 1)

        let startedAt = await environment.context().instant.wallDate
        try await environment.advanceFixture(to: startedAt.addingTimeInterval(31))
        _ = await client.reconcileAll(.foreground)
        XCTAssertEqual(lists.count, 2)

        for failure in ["matches", "challenges", "groups"] {
            failing.setValue(failure)
            _ = await client.reconcileAll(.pullToRefresh)
            try await Task.sleep(for: .milliseconds(60))
            failing.setValue("")
            let before = lists.count
            _ = await client.reconcileAll(.foreground)
            XCTAssertEqual(lists.count, before + 1, "Failed \(failure) must not hide the next pass")
            _ = await client.reconcileAll(.foreground)
            XCTAssertEqual(lists.count, before + 1)
        }
        await client.stop()
    }

    func testReadingFriendsDoesNotWaitForAPassInFlight() async throws {
        let (profile, paths) = try widgetTestProfile()
        let probe = ReconcileBurstProbe()
        var api = remoteAPI(listCompetitions: {
            await probe.list()
            return []
        })
        let friends = FriendsList(incoming: [])
        api.listFriends = { friends }
        let client = CompetitionClient.remote(remoteAPI: api, environment: try environment())
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await awaitNext(&iterator)

        let refresh = Task { await client.reconcileAll(.pullToRefresh) }
        while await probe.listCount < 2 { await Task.yield() }
        let read = expectation(description: "friends arrive while the pass is held")
        let reader = Task {
            let loaded = try await client.listFriends()
            read.fulfill()
            return loaded
        }
        await fulfillment(of: [read], timeout: 2)
        await probe.release()
        let loaded = try await reader.value
        XCTAssertEqual(loaded, friends)
        _ = await refresh.value
        await client.stop()
    }

    func testStopCancelsAndJoinsTheGroupPassInFlight() async throws {
        let (profile, paths) = try widgetTestProfile()
        let hold = GroupListHold()
        var api = remoteAPI(listCompetitions: { [] })
        api.listGroupMatches = {
            await hold.hold()
            throw CompetitionRemoteFailure.operationFailed
        }
        let client = CompetitionClient.remote(remoteAPI: api, environment: try environment())
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        for _ in 0..<500 {
            if await hold.entered { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let entered = await hold.entered
        XCTAssertTrue(entered)

        await client.stop()

        let exited = await hold.exited
        XCTAssertTrue(exited, "stop must cancel and join the group pass")
    }

    func testOneTransientSyncFailureIsRetriedAndRaisesNoIssue()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-00000000000B")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(descriptor: descriptor, profileID: profile.id, createdAt: createdAt)
        let fetches = RemoteCompetitionFetchSequenceProbe(page: page)
        let moved = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            nextServerSequence: 3
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { await fetches.isFailing ? [moved] : [descriptor] },
                fetchChanges: { _, _ in try await fetches.fetch() }
            ),
            environment: try environment(),
            notificationClient: RemoteCompetitionNotificationProbe().client,
            notificationPreferencesFactory: { _ in .constant(mutedOpponentIdentities: []) },
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let optionalFirst = await iterator.next()
        let shown = try XCTUnwrap(XCTUnwrap(optionalFirst).dashboard.competitions.first)
        await fetches.failNextFetchOnly()

        let refreshed = await client.reconcileAll(.foreground)

        XCTAssertEqual(refreshed.dashboard.issues, [])
        XCTAssertEqual(refreshed.dashboard.competitions.map(\.id), [shown.id])
        await client.stop()
    }

    func testTransientUnauthenticatedSyncFailureIsRetriedAndRaisesNoIssue()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-00000000000C")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(descriptor: descriptor, profileID: profile.id, createdAt: createdAt)
        let fetches = RemoteCompetitionFetchSequenceProbe(page: page)
        let moved = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            nextServerSequence: 3
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { await fetches.isFailing ? [moved] : [descriptor] },
                fetchChanges: { _, _ in try await fetches.fetch() }
            ),
            environment: try environment(),
            notificationClient: RemoteCompetitionNotificationProbe().client,
            notificationPreferencesFactory: { _ in .constant(mutedOpponentIdentities: []) },
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let optionalFirst = await iterator.next()
        let shown = try XCTUnwrap(XCTUnwrap(optionalFirst).dashboard.competitions.first)
        await fetches.failNextFetches(count: 1, failure: .unauthenticated)

        let refreshed = await client.reconcileAll(.pullToRefresh)

        XCTAssertEqual(refreshed.dashboard.issues, [])
        XCTAssertEqual(refreshed.dashboard.competitions.map(\.id), [shown.id])
        await client.stop()
    }

    func testOverlappingForegroundAndPullToRefreshDoNotFlashScoreUpdateIssue()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-00000000000D")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(descriptor: descriptor, profileID: profile.id, createdAt: createdAt)
        let fetches = RemoteCompetitionFetchSequenceProbe(page: page)
        let moved = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            nextServerSequence: 3
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { await fetches.isFailing ? [moved] : [descriptor] },
                fetchChanges: { _, _ in try await fetches.fetch() }
            ),
            environment: try environment(),
            notificationClient: RemoteCompetitionNotificationProbe().client,
            notificationPreferencesFactory: { _ in .constant(mutedOpponentIdentities: []) },
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        let stream = client.start()
        var iterator = stream.makeAsyncIterator()
        let optionalFirst = await iterator.next()
        let first = try XCTUnwrap(optionalFirst)
        XCTAssertEqual(first.dashboard.issues, [])

        await fetches.failNextFetches(count: 2, pauseFirstFetch: true)
        let foreground = Task { await client.reconcileAll(.foreground) }
        await fetches.waitUntilPausedFetchEntered()
        let pullToRefresh = Task { await client.reconcileAll(.pullToRefresh) }
        try await Task.sleep(for: .milliseconds(30))
        await fetches.releasePausedFetch()

        let foregroundPub = await foreground.value
        let pullPub = await pullToRefresh.value
        let optionalPub1 = await iterator.next()
        let optionalPub2 = await iterator.next()
        let pub1 = try XCTUnwrap(optionalPub1)
        let pub2 = try XCTUnwrap(optionalPub2)

        XCTAssertEqual(foregroundPub.dashboard.issues, [], "Queued pull-to-refresh must suppress mid-burst failure flash")
        XCTAssertEqual(pullPub.dashboard.issues, [])
        XCTAssertEqual(pub1.dashboard.issues, [])
        XCTAssertEqual(pub2.dashboard.issues, [])

        await fetches.failSubsequentFetches()
        let persistent = await client.reconcileAll(.pullToRefresh)
        let optionalPersistentStreamed = await iterator.next()
        let persistentStreamed = try XCTUnwrap(optionalPersistentStreamed)
        XCTAssertEqual(persistent.dashboard.issues, [.competitionFailures([CompetitionID(competitionID)])])
        XCTAssertEqual(persistentStreamed.dashboard.issues, [.competitionFailures([CompetitionID(competitionID)])])
        await client.stop()
    }

    func testRealtimeWakeUpDuringFailingPullToRefreshDoesNotFlashScoreUpdateIssue()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let competitionID = UUID(uuidString: "82000000-0000-4000-8000-00000000000F")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(descriptor: descriptor, profileID: profile.id, createdAt: createdAt)
        let fetches = RemoteCompetitionFetchSequenceProbe(page: page)
        let moved = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            nextServerSequence: 3
        )
        let (wakeStream, wakeContinuation) = AsyncStream<CompetitionRealtimeWakeUp>.makeStream()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { await fetches.isFailing ? [moved] : [descriptor] },
                fetchChanges: { _, _ in try await fetches.fetch() }
            ),
            environment: try environment(),
            realtimeClient: CompetitionRealtimeClient(
                wakeUps: { _ in wakeStream },
                stop: { wakeContinuation.finish() }
            ),
            notificationClient: RemoteCompetitionNotificationProbe().client,
            notificationPreferencesFactory: { _ in .constant(mutedOpponentIdentities: []) },
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        let stream = client.start()
        var iterator = stream.makeAsyncIterator()
        let optionalFirst = await iterator.next()
        let first = try XCTUnwrap(optionalFirst)
        XCTAssertEqual(first.dashboard.issues, [])

        await fetches.failNextFetches(count: 2, pauseFirstFetch: true)
        let pull = Task { await client.reconcileAll(.pullToRefresh) }
        await fetches.waitUntilPausedFetchEntered()
        wakeContinuation.yield(CompetitionRealtimeWakeUp(reason: .subscribed, serverCursorHint: nil))
        try await Task.sleep(for: .milliseconds(30))
        await fetches.releasePausedFetch()

        let pullPub = await pull.value
        let optionalStreamed = await iterator.next()
        let streamed = try XCTUnwrap(optionalStreamed)
        XCTAssertEqual(pullPub.dashboard.issues, [], "Realtime wake-up mid-refresh must recover before publishing failure")
        XCTAssertEqual(streamed.dashboard.issues, [])
        await client.stop()
    }

    func testFailedRefreshKeepsTheLastPresentationWithItsIssue()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "81000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-00000000000A"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        let fetches = RemoteCompetitionFetchSequenceProbe(page: page)
        let moved = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            nextServerSequence: 3
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { await fetches.isFailing ? [moved] : [descriptor] },
                fetchChanges: { _, _ in try await fetches.fetch() }
            ),
            environment: try environment(),
            notificationClient: RemoteCompetitionNotificationProbe().client,
            notificationPreferencesFactory: { _ in
                .constant(mutedOpponentIdentities: [])
            },
            refreshTiming: .immediate
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let optionalFirst = await iterator.next()
        let first = try XCTUnwrap(optionalFirst)
        let shown = try XCTUnwrap(first.dashboard.competitions.first)
        await fetches.failSubsequentFetches()

        let failed = await client.reconcileAll(.pullToRefresh)
        let id = CompetitionID(competitionID)

        XCTAssertEqual(failed.dashboard.competitions, [shown])
        XCTAssertEqual(failed.dashboard.issues, [.competitionFailures([id])])
        XCTAssertEqual(competitionRowIssue(id, in: failed.dashboard.issues), .refresh)
        let layout = competitionHomeLayout(failed.dashboard, now: failed.evaluatedAt)
        let drawn = ([layout.hero].compactMap { $0 } + layout.needsYou + layout.live
            + layout.upNext + layout.recentResults).map(\.id)
        XCTAssertEqual(drawn, [id])
        XCTAssertNil(competitionIssueSummary(failed.dashboard.issues, attributedIDs: Set(drawn)))
        await client.stop()
    }

    func testRelaunchResumesFromDurableServerCursor()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: competitionID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let bootstrapPage = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        let first = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in bootstrapPage }
            ),
            environment: try environment()
        )
        try await first.mountAuthenticatedProfile(profile, paths)
        var firstIterator = first.start().makeAsyncIterator()
        let firstPublication = await awaitNext(&firstIterator)
        XCTAssertEqual(firstPublication?.dashboard.competitions.count, 1)
        await first.stop()

        let probe = RemoteCompetitionCursorProbe()
        let incrementalPage = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 1,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: []
        )
        let relaunched = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { cursor, pageSize in
                    await probe.record(cursor: cursor, pageSize: pageSize)
                    return incrementalPage
                }
            ),
            environment: try environment()
        )

        try await relaunched.mountAuthenticatedProfile(profile, paths)
        var relaunchedIterator = relaunched.start().makeAsyncIterator()
        let relaunchedPublication = await awaitNext(&relaunchedIterator)

        XCTAssertEqual(
            relaunchedPublication?.dashboard.competitions.map(\.id),
            [CompetitionID(competitionID)]
        )
        XCTAssertEqual(relaunchedPublication?.dashboard.issues, [])
        let observations = await probe.observations()
        XCTAssertEqual(observations.count, 0)
        await relaunched.stop()
    }

    func testActivityReadFailurePublishesMaterializedCompetitionAndIssue()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(
                uuidString: "81000000-0000-4000-8000-000000000001"
            )!,
            displayName: "Beta Bob"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let competitionID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000001"
        )!
        let creatorID = UUID(
            uuidString: "82000000-0000-4000-8000-000000000002"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            competitionID: competitionID,
            creatorID: creatorID,
            inviteeID: profile.id,
            createdAt: createdAt
        )
        let page = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profile.id,
            createdAt: createdAt
        )
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let startDay = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let days = try calendar.sevenDayWindow(startingOn: startDay)
        let dayOneNoon = try calendar.startOfDay(startDay)
            .addingTimeInterval(12 * 60 * 60)
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: dayOneNoon,
                    monotonic: MonotonicInstant(
                        epochID: "client-activity-read-failure",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: days.map { .missing(day: $0) },
                initialReadState: .failure(.healthDataUnavailable),
                changes: []
            )
        )
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            environment: .accelerated(source: source)
        )

        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let publication = await awaitNext(&iterator)

        XCTAssertEqual(
            publication?.dashboard.competitions.map(\.id),
            [CompetitionID(competitionID)]
        )
        XCTAssertEqual(
            publication?.dashboard.issues,
            [.activityFailures([CompetitionID(competitionID)])]
        )
        XCTAssertEqual(
            publication.map {
                competitionIssueSummary($0.dashboard.issues, attributedIDs: [])
            },
            "Matches loaded, but Activity could not be refreshed."
        )
        XCTAssertNil(
            publication.flatMap {
                competitionIssueSummary(
                    $0.dashboard.issues,
                    attributedIDs: [CompetitionID(competitionID)]
                )
            }
        )
        XCTAssertEqual(
            competitionIssueSummary(
                [
                    .activityFailures([CompetitionID(competitionID)]),
                    .competitionFailures([CompetitionID(competitionID)]),
                ],
                attributedIDs: []
            ),
            "Some matches could not be refreshed."
        )
        await client.stop()
    }

    private func makeObserverSignalFixture(
        profileID: String,
        epochID: String,
        trigger: ActivityRefreshTrigger = .observerWakeupBackground,
        replaysPendingCompletionSignals: Bool = false
    ) throws -> RemoteObserverSignalFixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: profileID)!,
            displayName: "Beta Alice"
        )
        let paths = AuthenticatedProfileStoragePaths(
            profileID: profile.id,
            rootDirectory: root.appendingPathComponent(
                "origin-profile",
                isDirectory: true
            )
        )
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let startDay = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let initialDate = try calendar.startOfDay(startDay)
        let signalDate = initialDate.addingTimeInterval(60)
        let barrierDate = signalDate.addingTimeInterval(60)
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: initialDate,
                    monotonic: MonotonicInstant(
                        epochID: epochID,
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: try calendar.sevenDayWindow(
                    startingOn: startDay
                ).map { .missing(day: $0) },
                changes: [
                    try FixtureActivityChange(
                        at: signalDate,
                        updates: [],
                        triggers: [trigger]
                    ),
                    try FixtureActivityChange(
                        at: barrierDate,
                        updates: [],
                        triggers: [trigger]
                    ),
                ]
            ),
            replaysPendingCompletionSignals:
                replaysPendingCompletionSignals
        )
        return RemoteObserverSignalFixture(
            root: root,
            profile: profile,
            paths: paths,
            source: source,
            signalDate: signalDate,
            barrierDate: barrierDate
        )
    }

    private func environment(
        at date: Date? = nil,
        sleep: [SleepSample] = [],
        closesEveryRing: Bool = false
    ) throws -> CompetitionEnvironmentClient {
        let closed = try ActivitySnapshot(
            moveMode: .activeEnergyKilocalories, standMode: .standHours,
            move: ActivityRingReading(value: 600, goal: 600),
            exercise: ActivityRingReading(value: 30, goal: 30),
            standOrRoll: ActivityRingReading(value: 12, goal: 12),
            pauseState: .running
        )
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let start = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let days = try calendar.sevenDayWindow(startingOn: start)
        return .accelerated(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: try date ?? calendar.startOfDay(start),
                    monotonic: MonotonicInstant(
                        epochID: "task13-remote-client",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: days.map {
                    closesEveryRing ? .snapshot(day: $0, snapshot: closed) : .missing(day: $0)
                },
                changes: [],
                sleepSamples: sleep
            )
        )
    }

    private func pendingDescriptor(
        competitionID: UUID,
        profile: AuthenticatedProfile,
        expiresAt: Date,
        rematchParentID: UUID? = nil,
        nextServerSequence: Int64 = 2
    ) throws -> CompetitionDescriptor {
        try CompetitionDescriptor(
            competitionID: competitionID,
            creatorProfileID: profile.id,
            timeZoneIdentifier: nil,
            startDay: nil,
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: .pending,
            invitationExpiresAt: expiresAt,
            bestAvailableDeadline: nil,
            rematchParentID: rematchParentID,
            nextServerSequence: nextServerSequence,
            participants: [
                try CompetitionParticipantDescriptor(
                    profileID: profile.id,
                    role: .creator,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(
                        id: profile.id,
                        displayName: profile.displayName
                    )
                ),
            ]
        )
    }

    private func scheduledDescriptor(
        competitionID: UUID,
        creatorID: UUID,
        inviteeID: UUID,
        createdAt: Date,
        nextServerSequence: Int64 = 4
    ) throws -> CompetitionDescriptor {
        try CompetitionDescriptor(
            competitionID: competitionID,
            creatorProfileID: creatorID,
            timeZoneIdentifier: "America/Los_Angeles",
            startDay: "2026-08-13",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: .scheduled,
            invitationExpiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            bestAvailableDeadline: Date(
                timeIntervalSince1970: 1_787_299_200
            ),
            rematchParentID: nil,
            nextServerSequence: nextServerSequence,
            participants: [
                try CompetitionParticipantDescriptor(
                    profileID: creatorID,
                    role: .creator,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(
                        id: creatorID,
                        displayName: "Beta Alice"
                    )
                ),
                try CompetitionParticipantDescriptor(
                    profileID: inviteeID,
                    role: .invitee,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(
                        id: inviteeID,
                        displayName: "Beta Bob"
                    )
                ),
            ]
        )
    }

    private func scheduledHistoryPage(
        descriptor: CompetitionDescriptor,
        creatorID: UUID,
        inviteeID: UUID,
        createdAt: Date
    ) throws -> CompetitionChangePage {
        let acceptedAt = createdAt.addingTimeInterval(3_600)
        return try CompetitionChangePage(
            competitionID: descriptor.competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 3,
            nextServerSequence: 3,
            hasMore: false,
            changes: [
                try CompetitionChange(
                    serverSequence: 1,
                    kind: .participantAdded,
                    entityID: creatorID,
                    occurredAt: createdAt,
                    payload: .participant(
                        try CompetitionParticipantChange(
                            profileID: creatorID,
                            role: .creator,
                            state: .accepted
                        )
                    )
                ),
                try CompetitionChange(
                    serverSequence: 2,
                    kind: .participantAdded,
                    entityID: inviteeID,
                    occurredAt: acceptedAt,
                    payload: .participant(
                        try CompetitionParticipantChange(
                            profileID: inviteeID,
                            role: .invitee,
                            state: .accepted
                        )
                    )
                ),
                try CompetitionChange(
                    serverSequence: 3,
                    kind: .competitionLifecycleChanged,
                    entityID: descriptor.competitionID,
                    occurredAt: acceptedAt,
                    payload: .lifecycle(
                        try CompetitionLifecycleChange(
                            lifecycle: .scheduled,
                            timeZoneIdentifier: descriptor
                                .timeZoneIdentifier,
                            startDay: descriptor.startDay,
                            bestAvailableDeadline: descriptor
                                .bestAvailableDeadline,
                            scoringPolicyIdentity: descriptor
                                .scoringPolicyIdentity
                        )
                    )
                ),
            ]
        )
    }

    private func pendingHistoryPage(
        descriptor: CompetitionDescriptor,
        profileID: UUID,
        createdAt: Date
    ) throws -> CompetitionChangePage {
        try CompetitionChangePage(
            competitionID: descriptor.competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: [
                try CompetitionChange(
                    serverSequence: 1,
                    kind: .participantAdded,
                    entityID: profileID,
                    occurredAt: createdAt,
                    payload: .participant(
                        try CompetitionParticipantChange(
                            profileID: profileID,
                            role: .creator,
                            state: .accepted
                        )
                    )
                ),
            ]
        )
    }

    private func awaitNext(
        _ iterator: inout AsyncStream<CompetitionPublication>.Iterator
    ) async -> CompetitionPublication? {
        await iterator.next()
    }

    private func appAttestScoreRequest(revision: Int64) throws
        -> CompetitionScoreRevisionRequest
    {
        try CompetitionScoreRevisionRequest(
            competitionID: UUID(
                uuidString: "8b000000-0000-4000-8000-000000000001"
            )!,
            semanticEventID: UUID(
                uuidString: String(
                    format: "8c000000-0000-4000-8000-%012lld",
                    revision
                )
            )!,
            dayOrdinal: 1,
            clientRevision: revision,
            evaluatedAt: Date(timeIntervalSince1970: 1_786_536_000),
            moveMode: "activeEnergyKilocalories",
            standMode: "standHours",
            moveBasisPoints: 10_000,
            exerciseBasisPoints: 9_000,
            standBasisPoints: 8_000,
            availabilityReason: "available",
            scoringPolicyIdentity: "healthcomp.activity-score.v1",
            wireContentSHA256: String(repeating: "d", count: 64)
        )
    }

    private func remoteAPI(
        listCompetitions: @escaping @Sendable () async throws ->
            [CompetitionDescriptor],
        createInvite: @escaping @Sendable (
            CompetitionInviteCreationRequest
        ) async throws -> CompetitionInvite = { _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        claimInvite: @escaping @Sendable (
            CompetitionInviteClaimRequest
        ) async throws -> CompetitionInviteClaim = { _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        fetchChanges: @escaping @Sendable (
            CompetitionSynchronizationCursor,
            Int
        ) async throws -> CompetitionChangePage = { _, _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        registerInstallation: @escaping @Sendable (
            CompetitionInstallationRequest
        ) async throws -> CompetitionInstallation = { _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        removeInstallation: @escaping @Sendable (
            UUID
        ) async throws -> CompetitionInstallation = { _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        issueAppAttestChallenge: @escaping @Sendable (
            CompetitionAppAttestChallengeRequest
        ) async throws -> CompetitionAppAttestChallenge = { _ in
            throw CompetitionRemoteFailure.appAttestUnavailable
        },
        submitAttestedScoreRevision: @escaping @Sendable (
            CompetitionAttestedScoreRevisionRequest
        ) async throws -> CompetitionScoreRevisionResponse = { _ in
            throw CompetitionRemoteFailure.appAttestUnavailable
        }
    ) -> CompetitionRemoteAPI {
        CompetitionRemoteAPI(
            bootstrapProfile: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            updateProfile: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            listCompetitions: listCompetitions,
            fetchCompetition: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            createInvite: createInvite,
            claimInvite: claimInvite,
            appendScoreRevision: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            issueAppAttestChallenge: issueAppAttestChallenge,
            submitAttestedScoreRevision: submitAttestedScoreRevision,
            submitAttestation: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            fetchChanges: fetchChanges,
            registerInstallation: registerInstallation,
            removeInstallation: removeInstallation,
            requestAccountDeletion: {
                throw CompetitionRemoteFailure.operationFailed
            }
        )
    }

    private func waitForBoundedAsyncCondition(
        _ description: String,
        operation: @escaping @Sendable () async -> Void
    ) async {
        let completed = expectation(description: description)
        let waiter = Task {
            await operation()
            guard !Task.isCancelled else { return }
            completed.fulfill()
        }
        await fulfillment(of: [completed], timeout: 1)
        waiter.cancel()
        await waiter.value
    }
}

private extension CompetitionRefreshTiming {
    static let immediate = CompetitionRefreshTiming(
        retryDelay: .zero,
        foregroundInterval: 0
    )
}

private actor RemoteCompetitionInstallationProbe {
    private var registrations: [CompetitionInstallationRequest] = []
    private var removals: [UUID] = []

    func register(
        _ request: CompetitionInstallationRequest
    ) throws -> CompetitionInstallation {
        registrations.append(request)
        return try CompetitionInstallation(
            installationID: request.installationID,
            environment: request.environment,
            state: .active
        )
    }

    func remove(_ id: UUID) throws -> CompetitionInstallation {
        removals.append(id)
        return try CompetitionInstallation(
            installationID: id,
            environment: .sandbox,
            state: .revoked
        )
    }

    func registrationRequests() -> [CompetitionInstallationRequest] {
        registrations
    }

    func removalIDs() -> [UUID] { removals }
}

private actor RemoteObserverDeliveryReceiptGate {
    private var receipts: [HealthKitObserverDeliveryReceipt] = []
    private var isReleased = false
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    func record(_ receipt: HealthKitObserverDeliveryReceipt) {
        receipts.append(receipt)
    }

    func waitForRelease() async {
        guard !isReleased else { return }
        await withCheckedContinuation { continuation in
            releaseContinuation = continuation
        }
    }

    func release() {
        isReleased = true
        releaseContinuation?.resume()
        releaseContinuation = nil
    }

    func receiptCount() -> Int { receipts.count }

    func recordedReceipts() -> [HealthKitObserverDeliveryReceipt] {
        receipts
    }
}

private struct RemoteObserverSignalFixture {
    let root: URL
    let profile: AuthenticatedProfile
    let paths: AuthenticatedProfileStoragePaths
    let source: FixtureActivitySource
    let signalDate: Date
    let barrierDate: Date
}

private struct RemoteObserverDeliveryInjectedFailure: Error {}

private actor RemoteObserverDeliveryReceiptRetryProbe {
    private struct AttemptWaiter {
        let minimum: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private var attempts: [HealthKitObserverDeliveryReceipt] = []
    private var attemptWaiters: [UUID: AttemptWaiter] = [:]

    func commitFailingFirst(
        _ receipt: HealthKitObserverDeliveryReceipt
    ) throws {
        attempts.append(receipt)
        resumeAttemptWaiters()
        if attempts.count == 1 {
            throw RemoteObserverDeliveryInjectedFailure()
        }
    }

    func waitUntilAttemptCount(_ minimum: Int) async {
        guard attempts.count < minimum else { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                attemptWaiters[waiterID] = AttemptWaiter(
                    minimum: minimum,
                    continuation: continuation
                )
            }
        } onCancel: {
            Task { await self.cancelAttemptWaiter(waiterID) }
        }
    }

    func attemptedReceipts() -> [HealthKitObserverDeliveryReceipt] {
        attempts
    }

    private func resumeAttemptWaiters() {
        let readyIDs = attemptWaiters.compactMap { id, waiter in
            attempts.count >= waiter.minimum ? id : nil
        }
        for id in readyIDs {
            attemptWaiters.removeValue(forKey: id)?.continuation.resume()
        }
    }

    private func cancelAttemptWaiter(_ id: UUID) {
        attemptWaiters.removeValue(forKey: id)?.continuation.resume()
    }
}

private final class RemoteLockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var storedValue = false

    var value: Bool { lock.withLock { storedValue } }

    func setTrue() {
        lock.withLock { storedValue = true }
    }
}

private final class WidgetSnapshotSpy: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [(snapshot: CompetitionWidgetSnapshot, carryForward: Set<UUID>)] = []

    var writes: [(snapshot: CompetitionWidgetSnapshot, carryForward: Set<UUID>)] {
        lock.withLock { stored }
    }

    var client: CompetitionWidgetSnapshotClient {
        CompetitionWidgetSnapshotClient(
            write: { snapshot, carryForward in
                self.lock.withLock { self.stored.append((snapshot, carryForward)) }
            },
            clear: {}
        )
    }
}

private actor RemoteObserverDeliveryReceiptPersistenceGate {
    private struct CountWaiter {
        let minimum: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private let onCancellation: @Sendable () -> Void
    private var storedBySignalID: [
        String: HealthKitObserverDeliveryReceipt
    ] = [:]
    private var commits: [HealthKitObserverDeliveryReceipt] = []
    private var containsCalls = 0
    private var commitWaiters: [UUID: CountWaiter] = [:]
    private var containsWaiters: [UUID: CountWaiter] = [:]
    private var commitRelease: CheckedContinuation<Void, Never>?

    init(onCancellation: @escaping @Sendable () -> Void) {
        self.onCancellation = onCancellation
    }

    func contains(_ signalID: String) -> Bool {
        containsCalls += 1
        resumeContainsWaiters()
        return storedBySignalID[signalID] != nil
    }

    func commitUntilCancelled(
        _ receipt: HealthKitObserverDeliveryReceipt
    ) async {
        commits.append(receipt)
        resumeCommitWaiters()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                commitRelease = continuation
            }
        } onCancel: {
            Task { await self.cancelCommit() }
        }
        storedBySignalID[receipt.signalID] = receipt
    }

    private func cancelCommit() {
        onCancellation()
        commitRelease?.resume()
        commitRelease = nil
    }

    func waitUntilCommitCount(_ minimum: Int) async {
        guard commits.count < minimum else { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                commitWaiters[waiterID] = CountWaiter(
                    minimum: minimum,
                    continuation: continuation
                )
            }
        } onCancel: {
            Task { await self.cancelCommitWaiter(waiterID) }
        }
    }

    func waitUntilContainsCount(_ minimum: Int) async {
        guard containsCalls < minimum else { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                containsWaiters[waiterID] = CountWaiter(
                    minimum: minimum,
                    continuation: continuation
                )
            }
        } onCancel: {
            Task { await self.cancelContainsWaiter(waiterID) }
        }
    }

    func isStored(_ signalID: String) -> Bool {
        storedBySignalID[signalID] != nil
    }

    func commitCount() -> Int { commits.count }

    private func resumeCommitWaiters() {
        let readyIDs = commitWaiters.compactMap { id, waiter in
            commits.count >= waiter.minimum ? id : nil
        }
        for id in readyIDs {
            commitWaiters.removeValue(forKey: id)?.continuation.resume()
        }
    }

    private func resumeContainsWaiters() {
        let readyIDs = containsWaiters.compactMap { id, waiter in
            containsCalls >= waiter.minimum ? id : nil
        }
        for id in readyIDs {
            containsWaiters.removeValue(forKey: id)?.continuation.resume()
        }
    }

    private func cancelCommitWaiter(_ id: UUID) {
        commitWaiters.removeValue(forKey: id)?.continuation.resume()
    }

    private func cancelContainsWaiter(_ id: UUID) {
        containsWaiters.removeValue(forKey: id)?.continuation.resume()
    }
}

private actor RemoteProfileBoundObserverReceiptProbe {
    private struct CommitWaiter {
        let profileID: UUID
        let minimum: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct SignalCommitWaiter {
        let profileID: UUID
        let signalID: String
        let continuation: CheckedContinuation<Void, Never>
    }

    private let blockedProfileID: UUID?
    private var storedSignalIDsByProfile: [UUID: Set<String>] = [:]
    private var containsCounts: [UUID: Int] = [:]
    private var commitCounts: [UUID: Int] = [:]
    private var containedSignalIDsByProfile: [UUID: [String]] = [:]
    private var committedSignalIDsByProfile: [UUID: [String]] = [:]
    private var committedReceiptsByProfile: [
        UUID: [HealthKitObserverDeliveryReceipt]
    ] = [:]
    private var commitWaiters: [UUID: CommitWaiter] = [:]
    private var signalCommitWaiters: [UUID: SignalCommitWaiter] = [:]
    private var blockedCommitContinuation: CheckedContinuation<Void, Never>?

    init(blockedProfileID: UUID?) {
        self.blockedProfileID = blockedProfileID
    }

    func contains(profileID: UUID, signalID: String) -> Bool {
        containsCounts[profileID, default: 0] += 1
        containedSignalIDsByProfile[profileID, default: []].append(signalID)
        return storedSignalIDsByProfile[profileID, default: []]
            .contains(signalID)
    }

    func commit(
        profileID: UUID,
        receipt: HealthKitObserverDeliveryReceipt
    ) async {
        commitCounts[profileID, default: 0] += 1
        committedSignalIDsByProfile[profileID, default: []].append(
            receipt.signalID
        )
        committedReceiptsByProfile[profileID, default: []].append(receipt)
        resumeCommitWaiters()
        resumeSignalCommitWaiters()
        if blockedProfileID == profileID,
           commitCounts[profileID] == 1 {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    guard !Task.isCancelled else {
                        continuation.resume()
                        return
                    }
                    blockedCommitContinuation = continuation
                }
            } onCancel: {
                Task { await self.releaseBlockedCommit() }
            }
        }
        storedSignalIDsByProfile[profileID, default: []].insert(
            receipt.signalID
        )
    }

    func waitUntilCommitCount(_ minimum: Int, profileID: UUID) async {
        guard commitCounts[profileID, default: 0] < minimum else { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                commitWaiters[waiterID] = CommitWaiter(
                    profileID: profileID,
                    minimum: minimum,
                    continuation: continuation
                )
            }
        } onCancel: {
            Task { await self.cancelCommitWaiter(waiterID) }
        }
    }

    func waitUntilCommitted(signalID: String, profileID: UUID) async {
        guard !committedSignalIDsByProfile[profileID, default: []]
            .contains(signalID) else { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                signalCommitWaiters[waiterID] = SignalCommitWaiter(
                    profileID: profileID,
                    signalID: signalID,
                    continuation: continuation
                )
            }
        } onCancel: {
            Task { await self.cancelSignalCommitWaiter(waiterID) }
        }
    }

    func containsCount(profileID: UUID) -> Int {
        containsCounts[profileID, default: 0]
    }

    func commitCount(profileID: UUID) -> Int {
        commitCounts[profileID, default: 0]
    }

    func containedSignalIDs(profileID: UUID) -> [String] {
        containedSignalIDsByProfile[profileID, default: []]
    }

    func committedSignalIDs(profileID: UUID) -> [String] {
        committedSignalIDsByProfile[profileID, default: []]
    }

    func committedReceipts(
        profileID: UUID
    ) -> [HealthKitObserverDeliveryReceipt] {
        committedReceiptsByProfile[profileID, default: []]
    }

    func removeStoredProfile(_ profileID: UUID) {
        storedSignalIDsByProfile[profileID] = nil
    }

    func releaseBlockedCommit() {
        blockedCommitContinuation?.resume()
        blockedCommitContinuation = nil
    }

    private func resumeCommitWaiters() {
        let readyIDs = commitWaiters.compactMap { id, waiter in
            commitCounts[waiter.profileID, default: 0] >= waiter.minimum
                ? id
                : nil
        }
        for id in readyIDs {
            commitWaiters.removeValue(forKey: id)?.continuation.resume()
        }
    }

    private func resumeSignalCommitWaiters() {
        let readyIDs = signalCommitWaiters.compactMap { id, waiter in
            committedSignalIDsByProfile[waiter.profileID, default: []]
                .contains(waiter.signalID) ? id : nil
        }
        for id in readyIDs {
            signalCommitWaiters.removeValue(forKey: id)?
                .continuation.resume()
        }
    }

    private func cancelCommitWaiter(_ id: UUID) {
        commitWaiters.removeValue(forKey: id)?.continuation.resume()
    }

    private func cancelSignalCommitWaiter(_ id: UUID) {
        signalCommitWaiters.removeValue(forKey: id)?.continuation.resume()
    }
}

private actor RemoteCompetitionAppAttestServiceProbe:
    AppAttestServiceProtocol
{
    private let keyID = Data(repeating: 0x51, count: 32)
        .base64EncodedString()
    private var keyGenerationCount = 0

    func isSupported() -> Bool { true }

    func generateKey() -> String {
        keyGenerationCount += 1
        return keyID
    }

    func attestKey(_ keyID: String, clientDataHash: Data) -> Data {
        Data("attestation".utf8)
    }

    func generateAssertion(
        _ keyID: String,
        clientDataHash: Data
    ) -> Data {
        Data("assertion".utf8)
    }

    func generatedKeyCount() -> Int { keyGenerationCount }
}

private actor RemoteCompetitionAppAttestProbe {
    private var challenges: [CompetitionAppAttestChallengeRequest] = []
    private var submitted: [CompetitionAttestedScoreRevisionRequest] = []

    func issue(
        _ request: CompetitionAppAttestChallengeRequest
    ) throws -> CompetitionAppAttestChallenge {
        challenges.append(request)
        let ordinal = challenges.count
        let challengeID = UUID(
            uuidString: String(
                format: "8d000000-0000-4000-8000-%012d",
                ordinal
            )
        )!
        return try CompetitionAppAttestChallenge(
            challengeID: challengeID,
            challenge: Data(repeating: UInt8(ordinal), count: 32),
            expiresAt: Date().addingTimeInterval(300),
            proofKind: ordinal == 1 ? .attestation : .assertion
        )
    }

    func submit(
        _ request: CompetitionAttestedScoreRevisionRequest
    ) throws -> CompetitionScoreRevisionResponse {
        submitted.append(request)
        return try CompetitionScoreRevisionResponse(
            disposition: .appended,
            rejectionCode: nil,
            acceptedCentiPoints: 27_000,
            wireContentSHA256: request.score.wireContentSHA256,
            acceptedServerSequence: request.score.clientRevision,
            competitionCursor: request.score.clientRevision
        )
    }

    func challengeRequests() -> [CompetitionAppAttestChallengeRequest] {
        challenges
    }

    func submissions() -> [CompetitionAttestedScoreRevisionRequest] {
        submitted
    }
}

private actor RemoteCompetitionPushProbe {
    private let token: String
    private var calls: [String] = []

    init(token: String) {
        self.token = token
    }

    nonisolated var client: CompetitionPushRegistrationClient {
        CompetitionPushRegistrationClient(
            register: { [weak self] in await self?.record("register") },
            unregister: { [weak self] in
                await self?.record("unregister")
            },
            latestToken: { [weak self] in await self?.currentToken() },
            events: {
                AsyncStream<CompetitionPushRegistrationEvent> {
                    $0.finish()
                }
            }
        )
    }

    func recordedCalls() -> [String] { calls }

    private func currentToken() -> String { token }

    private func record(_ call: String) { calls.append(call) }
}

private actor RemoteBlockingCompetitionPushProbe {
    private var registerStarted = false
    private var registerReleased = false
    private var registerStartWaiters: [UUID: CheckedContinuation<Void, Never>] =
        [:]
    private var registerReleaseContinuation: CheckedContinuation<Void, Never>?

    nonisolated var client: CompetitionPushRegistrationClient {
        CompetitionPushRegistrationClient(
            register: { [weak self] in await self?.blockRegister() },
            unregister: {},
            latestToken: { nil },
            events: {
                AsyncStream<CompetitionPushRegistrationEvent> {
                    $0.finish()
                }
            }
        )
    }

    func waitUntilRegisterStarts() async {
        guard !registerStarted else { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                registerStartWaiters[waiterID] = continuation
            }
        } onCancel: {
            Task { await self.cancelRegisterStartWaiter(waiterID) }
        }
    }

    func releaseRegister() {
        registerReleased = true
        registerReleaseContinuation?.resume()
        registerReleaseContinuation = nil
    }

    private func blockRegister() async {
        registerStarted = true
        let waiters = registerStartWaiters.values
        registerStartWaiters = [:]
        waiters.forEach { $0.resume() }
        guard !registerReleased else { return }
        await withCheckedContinuation { continuation in
            registerReleaseContinuation = continuation
        }
    }

    private func cancelRegisterStartWaiter(_ id: UUID) {
        registerStartWaiters.removeValue(forKey: id)?.resume()
    }
}

private actor ServerAnswerGate {
    private enum Mode { case open, closed, refusing }
    private var mode = Mode.closed
    private var waiters: [CheckedContinuation<Void, Never>] = []
    var waiting: Int { waiters.count }

    func wait() async throws {
        while mode == .closed {
            await withCheckedContinuation { waiters.append($0) }
        }
        if mode == .refusing { throw CompetitionRemoteFailure.retryableTransport }
    }

    func open() { change(to: .open) }
    func close() { change(to: .closed) }
    func refuse() { change(to: .refusing) }

    private func change(to mode: Mode) {
        self.mode = mode
        let resumed = waiters
        waiters = []
        resumed.forEach { $0.resume() }
    }
}

private actor ReconcileBurstProbe {
    private(set) var listCount = 0
    private(set) var allPulled = false
    private var pulls = 0
    private var released = false
    private var held: CheckedContinuation<Void, Never>?

    func list() async {
        listCount += 1
        guard listCount == 2, !released else { return }
        await withCheckedContinuation { held = $0 }
    }

    func release() {
        released = true
        held?.resume()
        held = nil
    }

    func pull() -> CompetitionRealtimeWakeUp? {
        pulls += 1
        guard pulls <= 5 else {
            allPulled = true
            return nil
        }
        return CompetitionRealtimeWakeUp(reason: .broadcast, serverCursorHint: nil)
    }
}

private actor GroupListHold {
    private(set) var entered = false
    private(set) var exited = false
    private var cancelled = false
    private var continuation: CheckedContinuation<Void, Never>?

    func hold() async {
        entered = true
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if cancelled { continuation.resume() } else { self.continuation = continuation }
            }
        } onCancel: {
            Task { await self.cancel() }
        }
        exited = true
    }

    private func cancel() {
        cancelled = true
        continuation?.resume()
        continuation = nil
    }
}

private actor RemoteCompetitionNotificationProbe {
    private var upserts: [CompetitionScheduledNotificationRequest] = []
    private var waiters: [
        CheckedContinuation<CompetitionScheduledNotificationRequest, Never>
    ] = []

    nonisolated var client: CompetitionNotificationClient {
        CompetitionNotificationClient(
            requestAuthorization: { true },
            authorizationState: { .authorized },
            upsert: { [weak self] request in
                await self?.record(request)
            },
            postNow: { _ in },
            pendingIDs: { [weak self] prefix in
                await self?.pendingIdentifiers(prefix: prefix) ?? []
            },
            deliveredIDs: { _ in [] },
            removePending: { [weak self] identifiers in
                await self?.removePending(identifiers)
            },
            removeDelivered: { _ in },
            setBadgeCount: { _ in }
        )
    }

    func firstUpsert() async -> CompetitionScheduledNotificationRequest {
        if let first = upserts.first { return first }
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private var seeded: Set<String> = []

    func seedPending(_ identifier: String) {
        seeded.insert(identifier)
    }

    func pendingIdentifiers(prefix: String? = nil) -> Set<String> {
        Set(upserts.map(\.identifier)).union(seeded).filter { identifier in
            prefix.map(identifier.hasPrefix) ?? true
        }
    }

    private func removePending(_ identifiers: [String]) {
        let removed = Set(identifiers)
        upserts.removeAll { removed.contains($0.identifier) }
        seeded.subtract(removed)
    }

    private func record(_ request: CompetitionScheduledNotificationRequest) {
        upserts.append(request)
        let continuations = waiters
        waiters.removeAll()
        continuations.forEach { $0.resume(returning: request) }
    }
}

private actor RemoteCompetitionFetchSequenceProbe {
    private let page: CompetitionChangePage
    private var shouldFail = false
    private var remainingFailures = 0
    private var nextFailure: CompetitionRemoteFailure = .operationFailed
    private var pauseFirstFetch = false
    private var enteredPausedFetch = false
    private var pausedFetchWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    init(page: CompetitionChangePage) {
        self.page = page
    }

    func failSubsequentFetches() {
        shouldFail = true
        remainingFailures = 0
        nextFailure = .operationFailed
    }

    func failNextFetchOnly() {
        failNextFetches(count: 1)
    }

    func failNextFetches(
        count: Int,
        failure: CompetitionRemoteFailure = .operationFailed,
        pauseFirstFetch: Bool = false
    ) {
        shouldFail = count > 0
        remainingFailures = count
        nextFailure = failure
        self.pauseFirstFetch = pauseFirstFetch
        enteredPausedFetch = false
    }

    func waitUntilPausedFetchEntered() async {
        if enteredPausedFetch { return }
        await withCheckedContinuation { pausedFetchWaiters.append($0) }
    }

    func releasePausedFetch() {
        pauseFirstFetch = false
        releaseContinuation?.resume()
        releaseContinuation = nil
    }

    var isFailing: Bool { shouldFail }

    func fetch() async throws -> CompetitionChangePage {
        if pauseFirstFetch {
            pauseFirstFetch = false
            enteredPausedFetch = true
            let waiters = pausedFetchWaiters
            pausedFetchWaiters.removeAll()
            waiters.forEach { $0.resume() }
            await withCheckedContinuation { releaseContinuation = $0 }
        }
        if shouldFail {
            let failure = nextFailure
            if remainingFailures > 0 {
                remainingFailures -= 1
                if remainingFailures == 0 { shouldFail = false }
            }
            throw failure
        }
        return page
    }
}

private actor RemoteCompetitionClientCommandProbe {
    private var lists = 0
    private var creates: [CompetitionInviteCreationRequest] = []
    private var claims: [CompetitionInviteClaimRequest] = []
    private var archives: [UUID] = []
    private var declines: [UUID] = []
    private var recipients: [UUID] = []

    func recordRecipientLookup(_ profileID: UUID) {
        recipients.append(profileID)
    }

    func recipientLookups() -> [UUID] {
        recipients
    }

    func recordList() {
        lists += 1
    }

    func recordCreate(_ request: CompetitionInviteCreationRequest) {
        creates.append(request)
    }

    func recordClaim(_ request: CompetitionInviteClaimRequest) {
        claims.append(request)
    }

    func recordArchive(_ competitionID: UUID) {
        archives.append(competitionID)
    }

    func recordDecline(_ competitionID: UUID) {
        declines.append(competitionID)
    }

    func declineRequests() -> [UUID] {
        declines
    }

    func listCount() -> Int {
        lists
    }

    func createRequests() -> [CompetitionInviteCreationRequest] {
        creates
    }

    func claimRequests() -> [CompetitionInviteClaimRequest] {
        claims
    }

    func archiveRequests() -> [UUID] {
        archives
    }
}

private actor RemoteCompetitionCursorProbe {
    struct Observation: Equatable, Sendable {
        let cursor: CompetitionSynchronizationCursor
        let pageSize: Int
    }

    private var values: [Observation] = []

    func record(
        cursor: CompetitionSynchronizationCursor,
        pageSize: Int
    ) {
        values.append(Observation(cursor: cursor, pageSize: pageSize))
    }

    func observations() -> [Observation] {
        values
    }
}

private actor RemoteCompetitionClientProbe {
    private var lists = 0

    func recordList() {
        lists += 1
    }

    func listCount() -> Int {
        lists
    }
}

private final class RemoteNotificationOperationOrderProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let gate = RemoteNotificationOperationGate()
    private var recordedEvents: [String] = []

    var blockingClient: CompetitionNotificationPreferencesClient {
        CompetitionNotificationPreferencesClient(
            mutedOpponentIdentities: { [self] in
                record("read-start")
                await gate.enterAndWait()
                record("read-end")
                return []
            },
            setMuted: { _, _ in }
        )
    }

    func record(_ event: String) {
        lock.withLock { recordedEvents.append(event) }
    }

    func events() -> [String] {
        lock.withLock { recordedEvents }
    }

    func waitUntilReadStarts() async {
        await gate.waitUntilEntered()
    }

    func releaseRead() async {
        await gate.release()
    }
}

private actor RemoteNotificationOperationGate {
    private var entered = false
    private var released = false
    private var entryWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func enterAndWait() async {
        entered = true
        let waitingForEntry = entryWaiters
        entryWaiters.removeAll()
        waitingForEntry.forEach { $0.resume() }
        guard !released else { return }
        await withCheckedContinuation { continuation in
            releaseWaiters.append(continuation)
        }
    }

    func waitUntilEntered() async {
        guard !entered else { return }
        await withCheckedContinuation { continuation in
            entryWaiters.append(continuation)
        }
    }

    func release() {
        released = true
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private actor RemoteNotificationAuthorizationProbe {
    private let gate = RemoteNotificationOperationGate()

    nonisolated var client: CompetitionNotificationClient {
        CompetitionNotificationClient(
            requestAuthorization: { [weak self] in
                guard let self else { return false }
                await self.request()
                return true
            },
            authorizationState: { .authorized },
            upsert: { _ in },
            postNow: { _ in },
            pendingIDs: { _ in [] },
            deliveredIDs: { _ in [] },
            removePending: { _ in },
            removeDelivered: { _ in },
            setBadgeCount: { _ in }
        )
    }

    func waitUntilRequestStarts() async {
        await gate.waitUntilEntered()
    }

    func releaseRequest() async {
        await gate.release()
    }

    private func request() async {
        await gate.enterAndWait()
    }
}

private actor SerializedRemoteCompetitionListProbe {
    private var activeCalls = 0
    private var maximumActiveCalls = 0
    private var totalCalls = 0
    private var firstEntryWaiters: [CheckedContinuation<Void, Never>] = []
    private var firstReleaseContinuation: CheckedContinuation<Void, Never>?

    func listCompetitions() async -> [CompetitionDescriptor] {
        totalCalls += 1
        activeCalls += 1
        maximumActiveCalls = max(maximumActiveCalls, activeCalls)
        if totalCalls == 1 {
            let waiters = firstEntryWaiters
            firstEntryWaiters.removeAll()
            waiters.forEach { $0.resume() }
            await withCheckedContinuation { continuation in
                firstReleaseContinuation = continuation
            }
        }
        activeCalls -= 1
        return []
    }

    func waitUntilFirstCallEntered() async {
        guard totalCalls == 0 else { return }
        await withCheckedContinuation { continuation in
            firstEntryWaiters.append(continuation)
        }
    }

    func releaseFirstCall() {
        firstReleaseContinuation?.resume()
        firstReleaseContinuation = nil
    }

    func maximumConcurrentCalls() -> Int {
        maximumActiveCalls
    }
}

final class RemoteChallengeProjectionTests: XCTestCase {
    private let profile = AuthenticatedProfile(
        id: UUID(uuidString: "84000000-0000-4000-8000-000000000001")!,
        displayName: "Beta Alice"
    )
    private let naren = AuthenticatedProfile(
        id: UUID(uuidString: "84000000-0000-4000-8000-000000000002")!,
        displayName: "Naren"
    )
    private let now = Date(timeIntervalSince1970: 1_786_032_000)

    private func context(_ wallDate: Date) -> CompetitionEnvironmentContext {
        CompetitionEnvironmentContext(
            instant: EnvironmentInstant(
                wallDate: wallDate,
                monotonic: MonotonicInstant(epochID: "remote-challenges", nanoseconds: 1_000)
            ),
            timeZoneIdentifier: "UTC"
        )
    }

    private func list() -> CompetitionChallengeList {
        CompetitionChallengeList(
            incoming: [
                .init(
                    competitionID: UUID(uuidString: "84000000-0000-4000-8000-0000000000a1")!,
                    sender: naren,
                    timeZoneIdentifier: "America/Los_Angeles",
                    createdAt: now.addingTimeInterval(-3_600),
                    expiresAt: now.addingTimeInterval(20 * 3_600)
                ),
                .init(
                    competitionID: UUID(uuidString: "84000000-0000-4000-8000-0000000000a2")!,
                    sender: naren,
                    timeZoneIdentifier: "UTC",
                    createdAt: now.addingTimeInterval(-90_000),
                    expiresAt: now.addingTimeInterval(-60)
                ),
            ],
            closed: [
                .init(
                    competitionID: UUID(uuidString: "84000000-0000-4000-8000-0000000000b1")!,
                    kind: .declined,
                    other: naren,
                    closedAt: now.addingTimeInterval(-3_600)
                ),
                .init(
                    competitionID: UUID(uuidString: "84000000-0000-4000-8000-0000000000b2")!,
                    kind: .cancelled,
                    other: AuthenticatedProfile(
                        id: UUID(uuidString: "84000000-0000-4000-8000-000000000003")!,
                        displayName: "Former competitor"
                    ),
                    closedAt: now.addingTimeInterval(-7_200)
                ),
                .init(
                    competitionID: UUID(uuidString: "84000000-0000-4000-8000-0000000000b3")!,
                    kind: .declined,
                    other: naren,
                    closedAt: now.addingTimeInterval(-90_000)
                ),
            ]
        )
    }

    func testProjectorAddsIncomingChallengeWithSenderIdentityAndDropsExpired() {
        let dashboard = RemoteCompetitionProjector.dashboard(
            materializations: [],
            profile: profile,
            context: context(now),
            issues: [],
            challenges: list()
        )
        let incoming = dashboard.competitions.filter {
            if case .pending(.incoming, _, _) = $0.lifecycle { return true }
            return false
        }
        XCTAssertEqual(incoming.map(\.id.rawValue.uuidString), ["84000000-0000-4000-8000-0000000000A1"])
        XCTAssertEqual(incoming.first?.opponentDisplayName, "Naren")
        XCTAssertEqual(
            incoming.first?.opponentIdentity,
            RemoteCompetitionOpponentIdentity.identity(for: naren.id)
        )
        XCTAssertEqual(incoming.first?.timeZoneIdentifier, "America/Los_Angeles")
    }

    func testProjectorAddsClosedDeclinedAndCancelledWithin24Hours() {
        let dashboard = RemoteCompetitionProjector.dashboard(
            materializations: [],
            profile: profile,
            context: context(now),
            issues: [],
            challenges: list()
        )
        let closed = dashboard.competitions.compactMap { competition -> String? in
            switch competition.lifecycle {
            case .declined(_, .outgoing): "declined \(competition.opponentDisplayName)"
            case .cancelled: "cancelled \(competition.opponentDisplayName)"
            default: nil
            }
        }
        XCTAssertEqual(Set(closed), ["declined Naren", "cancelled Former competitor"])
        XCTAssertEqual(
            competitionHomeLayout(dashboard, now: now).upNext.count,
            2,
            "closed rows go to Up next"
        )
    }

    func testProjectorSkipsChallengesAlreadyMaterialized() {
        let presentations = RemoteCompetitionProjector.challengePresentations(
            list(),
            excluding: [CompetitionID(UUID(uuidString: "84000000-0000-4000-8000-0000000000a1")!)],
            profile: profile,
            context: context(now)
        )
        XCTAssertFalse(presentations.contains {
            $0.id.rawValue == UUID(uuidString: "84000000-0000-4000-8000-0000000000a1")!
        })
    }
}

private final class ChallengeFetchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func next() -> Int { lock.withLock { value += 1; return value } }
}

private final class ReactionRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [CompetitionReactionRequest] = []
    var requests: [CompetitionReactionRequest] { lock.withLock { recorded } }
    func record(_ request: CompetitionReactionRequest) { lock.withLock { recorded.append(request) } }
}

private final class ProfileBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: UUID
    init(_ value: UUID) { current = value }
    var value: UUID {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

extension RemoteCompetitionClientTests {
    private func practiceSource(
        changes: [FixtureActivityChange] = []
    ) throws -> (source: FixtureActivitySource, calendar: CompetitionCalendar, startedAt: Date) {
        let calendar = try CompetitionCalendar(timeZoneIdentifier: "America/Los_Angeles")
        let startedAt = try practiceDay(13, in: calendar).addingTimeInterval(9 * 3_600)
        let week = try calendar.sevenDayWindow(
            startingOn: calendar.day(containing: practiceDay(14, in: calendar))
        )
        let snapshot = ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .standHours,
            move: try ActivityRingReading(value: 300, goal: 100),
            exercise: try ActivityRingReading(value: 0, goal: 30),
            standOrRoll: try ActivityRingReading(value: 0, goal: 12),
            pauseState: .running
        )
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: startedAt,
                    monotonic: MonotonicInstant(epochID: "remote-practice", nanoseconds: 1)
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: week.map { .snapshot(day: $0, snapshot: snapshot) },
                changes: changes
            )
        )
        return (source, calendar, startedAt)
    }

    private func practiceDay(_ day: Int, in calendar: CompetitionCalendar) throws -> Date {
        try calendar.startOfDay(
            CompetitionDay(
                era: 1, year: 2026, month: 8, day: day,
                timeZoneIdentifier: calendar.timeZoneIdentifier
            )
        )
    }

    func testPracticePublishesBesideRemoteMatchesWithoutServerCalls() async throws {
        let (profile, paths) = try widgetTestProfile()
        let fixture = try practiceSource()
        let realID = UUID(uuidString: "82000000-0000-4000-8000-0000000000A1")!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            competitionID: realID,
            profile: profile,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try pendingHistoryPage(
            descriptor: descriptor,
            profileID: profile.id,
            createdAt: createdAt
        )
        let probe = RemoteCompetitionClientProbe()
        let fetches = ChallengeFetchCounter()
        let spy = WidgetSnapshotSpy()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(
                listCompetitions: {
                    await probe.recordList()
                    return [descriptor]
                },
                fetchChanges: { _, _ in
                    _ = fetches.next()
                    return page
                }
            ),
            environment: .accelerated(source: fixture.source),
            widgetSnapshots: spy.client
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        let first = await awaitNext(&iterator)
        let real = try XCTUnwrap(
            first?.dashboard.competitions.first(where: { $0.id == CompetitionID(realID) })
        )
        XCTAssertFalse(real.isPractice)
        let listsBefore = await probe.listCount()
        let fetchesBefore = fetches.count

        let publication = await client.startPractice(.pacer)

        let listsAfter = await probe.listCount()
        XCTAssertEqual(listsAfter, listsBefore)
        XCTAssertEqual(fetches.count, fetchesBefore)
        XCTAssertEqual(publication.source, .remoteParticipants)
        XCTAssertEqual(
            publication.dashboard.competitions.filter { !$0.isPractice },
            [real]
        )
        let practice = publication.dashboard.competitions.filter(\.isPractice)
        XCTAssertEqual(practice.count, 1)
        XCTAssertEqual(practice.first?.opponentDisplayName, "Pacer")
        XCTAssertEqual(practice.first?.ownerDisplayName, "Beta Alice")
        XCTAssertEqual(practice.first?.lifecycle, .scheduled)
        XCTAssertEqual(publication.dashboard.awards, [])
        XCTAssertEqual(publication.dashboard.issues, [])
        XCTAssertEqual(spy.writes.last?.snapshot.matches, [])

        let again = await client.startPractice(.chill)
        XCTAssertTrue(again.dashboard.issues.contains(.commandRejected(PracticeMatch.startCommandID)))
        XCTAssertEqual(again.dashboard.competitions.filter(\.isPractice).map(\.id), practice.map(\.id))
        await client.stop()
    }

    func testPracticeRefreshesOnReconcileAndAdvancesAtDayBoundary() async throws {
        let (profile, paths) = try widgetTestProfile()
        let fixture = try practiceSource()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        _ = await client.startPractice(.pacer)

        try await fixture.source.advance(to: practiceDay(14, in: fixture.calendar))
        await waitForBoundedAsyncCondition("Day 1 at the boundary") {
            for await publication in client.updates() {
                if publication.dashboard.competitions.contains(where: {
                    $0.isPractice && $0.lifecycle == .active(dayOrdinal: 1)
                }) { return }
            }
        }

        let noon = try practiceDay(14, in: fixture.calendar).addingTimeInterval(12 * 3_600)
        try await fixture.source.advance(to: noon)
        let reconciled = await client.reconcileAll(.pullToRefresh)
        let practice = try XCTUnwrap(reconciled.dashboard.competitions.first(where: \.isPractice))
        XCTAssertEqual(practice.lastRefresh?.attemptedAt, noon)
        await client.stop()
    }

    func testEndPracticeDeletesOnlyPracticeAndOtherDeletesStayRejected() async throws {
        let (profile, paths) = try widgetTestProfile()
        let fixture = try practiceSource()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        let started = await client.startPractice(.pacer)
        let id = try XCTUnwrap(started.dashboard.competitions.first(where: \.isPractice)?.id)

        let ended = await client.delete(id)
        XCTAssertFalse(ended.dashboard.competitions.contains(where: \.isPractice))
        XCTAssertFalse(ended.dashboard.issues.contains(.commandRejected(id)))

        let other = CompetitionID(UUID())
        let rejected = await client.delete(other)
        XCTAssertTrue(rejected.dashboard.issues.contains(.commandRejected(other)))

        let restarted = await client.startPractice(.chill)
        let next = try XCTUnwrap(restarted.dashboard.competitions.first(where: \.isPractice))
        XCTAssertNotEqual(next.id, id)
        await client.stop()
    }

    func testEndPracticeAfterTeardownIsTerminalBlocked() async throws {
        let (profile, paths) = try widgetTestProfile()
        let fixture = try practiceSource()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        let started = await client.startPractice(.pacer)
        let id = try XCTUnwrap(started.dashboard.competitions.first(where: \.isPractice)?.id)

        try await client.prepareForProfileTeardown(requireRemoteInstallationRemoval: false)
        let ended = await client.delete(id)
        let restarted = await client.startPractice(.pacer)

        XCTAssertEqual(ended.publicationRevision, restarted.publicationRevision)
        XCTAssertFalse(ended.dashboard.issues.contains(.commandRejected(id)))
        XCTAssertFalse(
            restarted.dashboard.issues.contains(.commandRejected(PracticeMatch.startCommandID))
        )
        await client.stop()
    }

    func testFinishedPracticeIsDeletedWhenItLeavesHome() async throws {
        let (profile, paths) = try widgetTestProfile()
        let fixture = try practiceSource()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        _ = await client.startPractice(.pacer)

        let end = try practiceDay(21, in: fixture.calendar)
        try await fixture.source.advance(to: end.addingTimeInterval(1))
        _ = await client.reconcileAll(.pullToRefresh)
        try await fixture.source.advance(to: end.addingTimeInterval(24 * 3_600 + 2))
        let finished = await client.reconcileAll(.pullToRefresh)
        let practice = try XCTUnwrap(finished.dashboard.competitions.first(where: \.isPractice))
        guard case .completed = practice.lifecycle else {
            return XCTFail("Not completed: \(practice.lifecycle)")
        }
        let leaves = try XCTUnwrap(competitionResultLeavesHome(practice)?.at)

        try await fixture.source.advance(to: leaves)
        let gone = await client.reconcileAll(.pullToRefresh)
        XCTAssertFalse(gone.dashboard.competitions.contains(where: \.isPractice))
        await client.stop()
        let journals = await LocalCompetitionRuntime(
            environment: .accelerated(source: fixture.source),
            store: JSONCompetitionEventStore(rootDirectory: paths.practiceEventsDirectory)
        ).loadAll().successfulJournals
        XCTAssertEqual(journals, [])
    }

    func testPracticeNeverReachesTheNotificationSnapshot() async throws {
        let (profile, paths) = try widgetTestProfile()
        let fixture = try practiceSource()
        let notifications = RemoteCompetitionNotificationProbe()
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source),
            notificationClient: notifications.client
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        _ = await client.startPractice(.pacer)
        try await fixture.source.advance(
            to: practiceDay(20, in: fixture.calendar).addingTimeInterval(9 * 3_600)
        )
        _ = await client.reconcileAll(.pullToRefresh)
        await client.reconcileNotifications()

        let pending = await notifications.pendingIdentifiers()
        XCTAssertEqual(pending, [])
        await client.stop()
    }

    func testPracticeDoesNotTakeSignalOwnership() async throws {
        let (profile, paths) = try widgetTestProfile()
        let signalDate = try practiceSource().startedAt.addingTimeInterval(60)
        let fixture = try practiceSource(changes: [
            try FixtureActivityChange(
                at: signalDate,
                updates: [],
                triggers: [.observerWakeupBackground]
            ),
        ])
        let client = CompetitionClient.remote(
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            environment: .accelerated(source: fixture.source)
        )
        try await client.mountAuthenticatedProfile(profile, paths)
        var iterator = client.start().makeAsyncIterator()
        _ = await iterator.next()
        let started = await client.startPractice(.pacer)
        XCTAssertTrue(started.dashboard.competitions.contains(where: \.isPractice))
        let subscribers = await fixture.source.signalSubscriberCount()
        XCTAssertEqual(subscribers, 1)

        try await fixture.source.advance(to: signalDate)
        await waitForBoundedAsyncCondition("remote completes the observer signal") {
            await fixture.source.waitUntilSignalCompletionCount("fixture-signal-1", minimum: 1)
        }
        let completions = await fixture.source.signalCompletionCount("fixture-signal-1")
        XCTAssertEqual(completions, 1)
        await client.stop()
    }
}

extension RemoteCompetitionClientTests {
    func testProfilePhotosCacheByVersionAndFollowVisibility() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = AuthenticatedProfile(
            id: UUID(uuidString: "8f000000-0000-4000-8000-000000000001")!,
            displayName: "Beta Alice"
        )
        let opponent = UUID(uuidString: "8f000000-0000-4000-8000-000000000002")!
        let paths = AuthenticatedProfileStoragePaths(profileID: profile.id, rootDirectory: root)
        for directory in paths.fixedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let server = ProfilePhotoServerProbe(
            opponent: ProfilePhotoReference(ownerProfileID: opponent, version: UUID()),
            jpeg: ProfilePhotoTestLabServer.fixtureJPEG(red: 0.3, green: 0.3, blue: 0.9)
        )
        var api = remoteAPI(listCompetitions: { [] })
        api.listProfilePhotos = { try await server.list($0) }
        api.setProfilePhoto = { try await server.set($0, $1) }
        api.ownProfilePhoto = { _ in await server.ownPhoto() }
        api.clearProfilePhoto = { await server.record("clear") }
        api.removeProfilePhotoObjects = { _, keeping in
            await server.record("remove keeping \(keeping.map(\.uuidString) ?? "none")")
        }
        api.downloadProfilePhoto = { try await server.download($0) }
        api.reportProfilePhoto = { await server.record("report \($0.uuidString)") }
        let client = CompetitionClient.remote(remoteAPI: api, environment: try environment())

        do {
            _ = try await client.loadProfilePhotos([opponent])
            XCTFail("needs a mounted account")
        } catch {
            XCTAssertEqual(error as? CompetitionRemoteFailure, .unauthenticated)
        }
        try await client.mountAuthenticatedProfile(profile, paths)

        let references = try await client.loadProfilePhotos([opponent, opponent])
        XCTAssertEqual(references.map(\.ownerProfileID), [opponent])
        let first = try await client.profilePhotoData(references[0])
        let second = try await client.profilePhotoData(references[0])
        XCTAssertEqual(first, second)
        let downloads = await server.downloads
        XCTAssertEqual(downloads, 1)
        let cached = await client.cachedProfilePhotoData(opponent)
        XCTAssertEqual(cached?.data, first)
        XCTAssertEqual(cached?.version, references[0].version)

        await server.hideOpponent()
        let hidden = try await client.loadProfilePhotos([opponent])
        XCTAssertEqual(hidden, [])
        let afterHide = await client.cachedProfilePhotoData(opponent)
        XCTAssertNil(afterHide)

        try await client.reportProfilePhoto(opponent)
        let reported = await client.isProfilePhotoReported(opponent)
        XCTAssertTrue(reported)

        let mine = try await client.setProfilePhoto(server.jpeg)
        XCTAssertEqual(mine.ownerProfileID, profile.id)
        let own = await client.cachedProfilePhotoData(profile.id)
        XCTAssertEqual(own?.data, server.jpeg)
        let ownState = try await client.loadOwnProfilePhoto()
        XCTAssertEqual(ownState, OwnProfilePhoto(reference: mine, removedByReview: false))

        await server.removeByReview()
        let reviewed = try await client.loadOwnProfilePhoto()
        XCTAssertEqual(reviewed, OwnProfilePhoto(reference: nil, removedByReview: true))
        let ownAfterReview = await client.cachedProfilePhotoData(profile.id)
        XCTAssertNil(ownAfterReview)
        try await client.removeProfilePhoto()
        let ownAfterRemove = await client.cachedProfilePhotoData(profile.id)
        XCTAssertNil(ownAfterRemove)
        let calls = await server.calls
        XCTAssertEqual(calls, [
            "report \(opponent.uuidString)",
            "remove keeping none",
            "set \(mine.version.uuidString)",
            "remove keeping \(mine.version.uuidString)",
            "clear",
            "remove keeping none",
        ])
        await client.stop()
    }
}

private actor ProfilePhotoServerProbe {
    let opponent: ProfilePhotoReference
    nonisolated let jpeg: Data
    private var opponentVisible = true
    private var own: ProfilePhotoReference?
    private var removedByReview = false
    private(set) var downloads = 0
    private(set) var calls: [String] = []

    init(opponent: ProfilePhotoReference, jpeg: Data) {
        self.opponent = opponent
        self.jpeg = jpeg
    }

    func list(_ ids: [UUID]) -> [ProfilePhotoReference] {
        ids.compactMap { id in
            if id == opponent.ownerProfileID { return opponentVisible ? opponent : nil }
            return own?.ownerProfileID == id ? own : nil
        }
    }

    func set(_ reference: ProfilePhotoReference, _ data: Data) {
        calls.append("set \(reference.version.uuidString)")
        own = reference
    }

    func download(_ reference: ProfilePhotoReference) throws -> Data {
        downloads += 1
        guard reference == opponent, opponentVisible else { throw CompetitionRemoteFailure.notFound }
        return jpeg
    }

    func hideOpponent() { opponentVisible = false }

    func ownPhoto() -> OwnProfilePhoto { OwnProfilePhoto(reference: own, removedByReview: removedByReview) }

    func removeByReview() {
        own = nil
        removedByReview = true
    }

    func record(_ call: String) {
        calls.append(call)
        if call == "clear" { own = nil }
    }
}
