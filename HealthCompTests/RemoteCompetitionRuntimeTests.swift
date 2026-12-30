import ComposableArchitecture
import CompetitionCore
import Foundation
import XCTest

@testable import HealthComp

final class RemoteCompetitionRuntimeTests: XCTestCase {
    func testSQLRecipientRenameRefreshesPendingCacheAndMaterializesAcceptance() async throws {
        struct Snapshot: Decodable {
            let descriptor: CompetitionDescriptor
            let page: CompetitionChangePage
        }
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/recipient-invitation-sql.json")
        let url = Bundle(for: Self.self).url(forResource: "recipient-invitation-sql", withExtension: "json") ?? source
        let snapshots = try JSONDecoder().decode([String: Snapshot].self, from: Data(contentsOf: url))
        let initial = try XCTUnwrap(snapshots["rename_pending_initial"])
        let renamed = try XCTUnwrap(snapshots["rename_pending_full"])
        let incremental = try XCTUnwrap(snapshots["rename_pending_incremental"])
        let accepted = try XCTUnwrap(snapshots["rename_scheduled"])
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let creator = initial.descriptor.creatorProfileID
        let recipient = try XCTUnwrap(accepted.descriptor.participants.first { $0.role == .invitee }?.profileID)
        let createdAt = try XCTUnwrap(initial.page.changes.first?.occurredAt)
        let store = makeStore(root: root.appendingPathComponent("creator"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("cache"), withIntermediateDirectories: true)
        let cache = JSONRemoteCompetitionCacheStore(
            rootDirectory: root.appendingPathComponent("cache"),
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        for snapshot in [initial, incremental] {
            let runtime = RemoteCompetitionRuntime(
                profileID: creator, store: store,
                remoteAPI: remoteAPI(listCompetitions: { [snapshot.descriptor] }, fetchChanges: { cursor, _ in
                    XCTAssertEqual(cursor.lastSeenServerSequence, snapshot.page.afterServerSequence)
                    return snapshot.page
                }), cacheStore: cache, now: { createdAt }
            )
            let outcome = await runtime.synchronizeAll()
            XCTAssertEqual(outcome.failures, [])
            XCTAssertEqual(outcome.successfulCompetitions.count, 1)
            await runtime.stop()
        }
        let entries = try await cache.load(profileID: creator)
        XCTAssertEqual(entries.first?.lastSeenServerSequence, 3)
        XCTAssertEqual(entries.first?.descriptor.participants.last?.profile.displayName, "Fixture Renamed Recipient")
        for (index, snapshot, owner) in [(0, renamed, creator), (1, accepted, creator), (2, accepted, recipient)] {
            let runtime = RemoteCompetitionRuntime(
                profileID: owner, store: index == 1 ? store : makeStore(root: root.appendingPathComponent("fresh-\(index)")),
                remoteAPI: remoteAPI(listCompetitions: { [snapshot.descriptor] }, fetchChanges: { _, _ in snapshot.page }),
                now: { createdAt }
            )
            let outcome = await runtime.synchronizeAll()
            XCTAssertEqual(outcome.failures, [])
            XCTAssertEqual(outcome.successfulCompetitions.count, 1)
            if index != 0 {
                XCTAssertEqual(outcome.successfulCompetitions.first?.journal.projection.competition.remoteConfiguration?.backendDescriptorRevision, 5)
            }
            await runtime.stop()
        }
        let stranger = UUID(uuidString: "99100000-0000-4000-8000-000000000099")!
        let unrelatedPresentation = try CompetitionChange(
            serverSequence: 3, kind: .profilePresentationChanged, entityID: stranger,
            occurredAt: createdAt,
            payload: .profilePresentation(.init(profileID: stranger, displayName: "Unrelated account"))
        )
        let invalidPage = try CompetitionChangePage(
            competitionID: renamed.page.competitionID, afterServerSequence: 0,
            snapshotServerSequence: 3, nextServerSequence: 3, hasMore: false,
            changes: Array(renamed.page.changes.prefix(2)) + [unrelatedPresentation]
        )
        let invalidRuntime = RemoteCompetitionRuntime(
            profileID: creator, store: makeStore(root: root.appendingPathComponent("invalid")),
            remoteAPI: remoteAPI(listCompetitions: { [renamed.descriptor] }, fetchChanges: { _, _ in invalidPage }),
            now: { createdAt }
        )
        let invalidOutcome = await invalidRuntime.synchronizeAll()
        XCTAssertEqual(invalidOutcome.successfulCompetitions.count, 0)
        XCTAssertEqual(invalidOutcome.failures.first?.failure, .serverContractMismatch)
        await invalidRuntime.stop()
    }

    func testRecipientBoundSQLHistoryMaterializesPendingThenAcceptedForBothAccounts() async throws {
        struct Snapshot: Decodable {
            let descriptor: CompetitionDescriptor
            let page: CompetitionChangePage
        }
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/recipient-invitation-sql.json")
        let url = Bundle(for: Self.self).url(forResource: "recipient-invitation-sql", withExtension: "json") ?? source
        let snapshots = try JSONDecoder().decode([String: Snapshot].self, from: Data(contentsOf: url))
        let pending = try XCTUnwrap(snapshots["pending"])
        let scheduled = try XCTUnwrap(snapshots["scheduled"])
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let creatorID = pending.descriptor.creatorProfileID
        let inviteeID = try XCTUnwrap(scheduled.descriptor.participants.first { $0.role == .invitee }?.profileID)
        let createdAt = try XCTUnwrap(pending.page.changes.first?.occurredAt)
        let store = makeStore(root: root.appendingPathComponent("creator"))
        let pendingRuntime = RemoteCompetitionRuntime(
            profileID: creatorID, store: store,
            remoteAPI: remoteAPI(listCompetitions: { [pending.descriptor] }, fetchChanges: { _, _ in pending.page }),
            now: { createdAt }
        )
        let pendingOutcome = await pendingRuntime.synchronizeAll()
        XCTAssertEqual(pendingOutcome.failures, [])
        XCTAssertEqual(pendingOutcome.successfulCompetitions.first?.descriptor.participants.last?.profile.displayName, "Fixture Recipient")
        for id in [creatorID, inviteeID] {
            let runtime = RemoteCompetitionRuntime(
                profileID: id, store: id == creatorID ? store : makeStore(root: root.appendingPathComponent("invitee")),
                remoteAPI: remoteAPI(listCompetitions: { [scheduled.descriptor] }, fetchChanges: { _, _ in scheduled.page }),
                now: { createdAt }
            )
            let outcome = await runtime.synchronizeAll()
            XCTAssertEqual(outcome.failures, [])
            XCTAssertEqual(outcome.successfulCompetitions.first?.journal.projection.competition.remoteConfiguration?.backendDescriptorRevision, 4)
            await runtime.stop()
        }
        await pendingRuntime.stop()
    }

    func testUnknownStandModeStillEncodesAScoredDay() throws {
        let day = try CompetitionDay(era: 1, year: 2026, month: 8, day: 13, timeZoneIdentifier: "America/Los_Angeles")
        let snapshot = ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .unknown,
            move: try ActivityRingReading(value: 420, goal: 600),
            exercise: try ActivityRingReading(value: 24, goal: 30),
            standOrRoll: try ActivityRingReading(value: 10, goal: 12),
            pauseState: .running
        )
        let evidence = try RemoteCompetitionRuntime.remoteEvidence(from: .snapshot(day: day, snapshot: snapshot))
        XCTAssertEqual(evidence.availabilityReason, "available")
        XCTAssertEqual(evidence.standMode, "standHours")
        let wire = try RemoteCompetitionRuntime.wire(
            competitionID: UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!,
            profileID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            ordinal: 1, evidence: evidence, clientRevision: 1
        )
        XCTAssertNotNil(wire.acceptedCentiPoints)
    }

    func testCacheSaveRejectsSymlinkWithoutChangingItsTarget() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let outsideRoot = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: outsideRoot) }
        let target = outsideRoot.appendingPathComponent("outside.json")
        let sentinel = Data("outside-sentinel".utf8)
        try sentinel.write(to: target)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("competition-inventory.v1.json"),
            withDestinationURL: target
        )
        let store = JSONRemoteCompetitionCacheStore(
            rootDirectory: root,
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )

        do {
            try await store.save([], profileID: profileID)
            XCTFail("Expected the cache store to reject a symlink destination")
        } catch {
            XCTAssertEqual(
                error as? RemoteCompetitionCacheFailure,
                .unsafeFilesystemEntry
            )
        }
        XCTAssertEqual(try Data(contentsOf: target), sentinel)
    }

    func testCacheLoadRejectsPersistedCursorOutsideDescriptorBounds()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = JSONRemoteCompetitionCacheStore(
            rootDirectory: root,
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        try await store.save(
            [
                try RemoteCompetitionCacheEntry(
                    descriptor: descriptor,
                    lastSeenServerSequence: descriptor.serverCursor
                ),
            ],
            profileID: profileID
        )
        let fileURL = root.appendingPathComponent(
            "competition-inventory.v1.json"
        )
        var document = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: fileURL))
                as? [String: Any]
        )
        var entries = try XCTUnwrap(document["entries"] as? [[String: Any]])
        entries[0]["lastSeenServerSequence"] = -1
        document["entries"] = entries
        try JSONSerialization.data(withJSONObject: document).write(to: fileURL)

        do {
            _ = try await store.load(profileID: profileID)
            XCTFail("Expected the cache store to reject an invalid cursor")
        } catch {
            XCTAssertEqual(
                error as? RemoteCompetitionCacheFailure,
                .invalidDocument
            )
        }
    }

    func testCacheOperationReapsInterruptedTemporaryFile() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let stale = root.appendingPathComponent(
            ".competition-inventory.\(UUID().uuidString.lowercased()).tmp"
        )
        try Data("interrupted-write".utf8).write(to: stale)
        let store = JSONRemoteCompetitionCacheStore(
            rootDirectory: root,
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )

        let entries = try await store.load(profileID: profileID)

        XCTAssertEqual(entries, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))
    }

    func testSynchronizeWithNoRemoteCompetitionsLeavesProfileCacheEmpty()
        async throws
    {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }

        let store = JSONCompetitionEventStore(
            rootDirectory: root,
            faultInjector: .none,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(listCompetitions: {
                await probe.recordListCall()
                return []
            })
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(outcome.outcomes, [])
        XCTAssertNil(outcome.discoveryFailure)
        let listCallCount = await probe.listCallCount()
        XCTAssertEqual(listCallCount, 1)
        let persistedIDs = try await store.ids()
        XCTAssertEqual(persistedIDs, [])
    }

    func testRemoteDecisionCommitterRecordsStableSemanticDecisionOnlyOnce()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try CompetitionChangePage(
            competitionID: descriptor.competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: [
                try participantAddedChange(
                    sequence: 1,
                    profileID: profileID,
                    role: .creator,
                    occurredAt: createdAt
                ),
            ]
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            )
        )
        let outcome = await runtime.synchronizeAll()
        XCTAssertEqual(outcome.failures, [])
        let decision = try NotificationEmissionRecorded(
            competitionID: CompetitionID(descriptor.competitionID),
            family: .result,
            episodeKey: .result,
            disposition: .suppressed(reason: .superseded),
            decidedAt: createdAt,
            basisPublicationRevision: 1
        )
        let snapshot = CompetitionNotificationCompetitionSnapshot(
            id: CompetitionID(descriptor.competitionID),
            opponentIdentity: "remote-profile:v1:pending",
            opponentDisplayName: "Waiting for competitor",
            lifecycle: .pending(
                direction: .outgoing,
                expiresAt: descriptor.invitationExpiresAt
            ),
            schedule: nil,
            ownerPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            latestRefresh: .none,
            evaluationFreshness: .notFresh,
            terminalResult: nil,
            emissionHistory: NotificationEmissionProjection(),
            evaluatedAt: createdAt,
            timeZoneIdentifier: descriptor.timeZoneIdentifier ?? "UTC"
        )
        let committer = CompetitionNotificationDecisionCommitter.remote(
            runtime: runtime
        )

        let first = try await committer.commit(snapshot) { fresh in
            XCTAssertFalse(
                fresh.emissionHistory.recordedIDs.contains(
                    decision.semanticEventID
                )
            )
            return [.suppression(decision)]
        }
        let second = try await committer.commit(snapshot) { fresh in
            XCTAssertTrue(
                fresh.emissionHistory.recordedIDs.contains(
                    decision.semanticEventID
                )
            )
            return [.suppression(decision)]
        }

        XCTAssertEqual(first, .appended([.suppression(decision)]))
        XCTAssertEqual(second, .duplicate)
        let optionalLoaded = try await store.load(
            CompetitionID(descriptor.competitionID)
        )
        let loaded = try XCTUnwrap(optionalLoaded)
        XCTAssertEqual(
            loaded.projection.notificationEmissions.recordedIDs,
            [decision.semanticEventID]
        )
    }

    func testRemoteDecisionCommitterReplansFromReloadedLifecycleAfterConflict()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let baseStore = makeStore(root: root)
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let declinedAt = createdAt.addingTimeInterval(60)
        let store = RemoteNotificationConflictStore(
            base: baseStore,
            declinedAt: declinedAt
        )
        let descriptor = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let page = try CompetitionChangePage(
            competitionID: descriptor.competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: [
                try participantAddedChange(
                    sequence: 1,
                    profileID: profileID,
                    role: .creator,
                    occurredAt: createdAt
                ),
            ]
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            )
        )
        let outcome = await runtime.synchronizeAll()
        XCTAssertEqual(outcome.failures, [])
        let decision = try NotificationEmissionRecorded(
            competitionID: CompetitionID(descriptor.competitionID),
            family: .result,
            episodeKey: .result,
            disposition: .suppressed(reason: .superseded),
            decidedAt: createdAt,
            basisPublicationRevision: 1
        )
        let snapshot = CompetitionNotificationCompetitionSnapshot(
            id: CompetitionID(descriptor.competitionID),
            opponentIdentity: "remote-profile:v1:pending",
            opponentDisplayName: "Waiting for competitor",
            lifecycle: .pending(
                direction: .outgoing,
                expiresAt: descriptor.invitationExpiresAt
            ),
            schedule: nil,
            ownerPoints: 0,
            opponentPoints: 0,
            days: [],
            currentDayOrdinal: nil,
            latestRefresh: .none,
            evaluationFreshness: .notFresh,
            terminalResult: nil,
            emissionHistory: NotificationEmissionProjection(),
            evaluatedAt: createdAt,
            timeZoneIdentifier: descriptor.timeZoneIdentifier ?? "UTC"
        )
        let replans = RemoteNotificationReplanProbe()
        let committer = CompetitionNotificationDecisionCommitter.remote(
            runtime: runtime
        )

        let result = try await committer.commit(snapshot) { fresh in
            replans.record(fresh.lifecycle)
            guard case .pending = fresh.lifecycle else { return [] }
            return [.suppression(decision)]
        }

        XCTAssertEqual(
            result,
            CompetitionNotificationDecisionCommitResult.noDecision
        )
        let lifecycles = replans.values()
        XCTAssertEqual(lifecycles.count, 2)
        if lifecycles.count == 2 {
            guard case .pending = lifecycles[0] else {
                return XCTFail("Expected the first plan to see pending")
            }
            guard case .declined = lifecycles[1] else {
                return XCTFail("Expected the retry to see declined")
            }
        }
        let optionalLoaded = try await baseStore.load(
            CompetitionID(descriptor.competitionID)
        )
        let loaded = try XCTUnwrap(optionalLoaded)
        XCTAssertEqual(
            loaded.projection.competition.lifecycle,
            .declined(at: declinedAt)
        )
        XCTAssertEqual(
            loaded.projection.notificationEmissions.recordedIDs,
            []
        )
    }

    func testOutgoingPendingDescriptorMaterializesFromGapFreeServerHistory()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let expiresAt = createdAt.addingTimeInterval(48 * 60 * 60)
        let descriptor = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: expiresAt
        )
        let change = try CompetitionChange(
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
        )
        let page = try CompetitionChangePage(
            competitionID: descriptor.competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: [change]
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { cursor, pageSize in
                    await probe.recordFetch(cursor: cursor, pageSize: pageSize)
                    return page
                }
            )
        )

#if HEALTHCOMP_STAGING
        let outcome = await observeActivity(runtime, expecting: [.skippedLifecycle: 1])
#else
        let outcome = await runtime.synchronizeAll()
#endif

        XCTAssertNil(outcome.discoveryFailure)
        XCTAssertEqual(outcome.failures, [])
        let materialized = try XCTUnwrap(
            outcome.successfulCompetitions.first
        )
        XCTAssertEqual(outcome.successfulCompetitions.count, 1)
        XCTAssertEqual(materialized.descriptor, descriptor)
        XCTAssertEqual(
            materialized.journal.journal.genesis.direction,
            .outgoing
        )
        XCTAssertEqual(
            materialized.journal.journal.genesis.createdAt,
            createdAt
        )
        XCTAssertEqual(
            materialized.journal.journal.genesis.expiresAt,
            expiresAt
        )
        XCTAssertNil(
            materialized.journal.projection.competition.remoteConfiguration
        )
        guard case let .pendingInvitation(invitation) =
            materialized.journal.projection.competition.lifecycle
        else {
            return XCTFail("Expected outgoing pending invitation")
        }
        XCTAssertEqual(invitation.direction, .outgoing)
        XCTAssertEqual(invitation.createdAt, createdAt)
        XCTAssertEqual(invitation.expiresAt, expiresAt)
        let fetches = await probe.fetchObservations()
        XCTAssertEqual(fetches.count, 1)
        XCTAssertEqual(fetches[0].cursor.competitionID, competitionID)
        XCTAssertEqual(fetches[0].cursor.lastSeenServerSequence, 0)
        XCTAssertEqual(fetches[0].pageSize, 200)
    }

    func testServerDeletedCompetitionRemovesItsJournalAfterConfirmedAbsence()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root.appendingPathComponent("events"))
        let cacheRoot = root.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        let cache = JSONRemoteCompetitionCacheStore(
            rootDirectory: cacheRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let pending = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: createdAt.addingTimeInterval(86_400)
        )
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: [try participantAddedChange(
                sequence: 1, profileID: profileID, role: .creator, occurredAt: createdAt
            )]
        )
        let initial = RemoteCompetitionRuntime(
            profileID: profileID, store: store,
            remoteAPI: remoteAPI(listCompetitions: { [pending] }, fetchChanges: { _, _ in page }),
            cacheStore: cache
        )
        let seeded = await initial.synchronizeAll()
        XCTAssertEqual(seeded.successfulCompetitions.count, 1)
        await initial.stop()

        let presenceReads: [@Sendable (UUID) async throws -> Bool] = [
            { _ in true },
            { _ in throw CompetitionRemoteFailure.unauthenticated },
            { _ in throw CompetitionRemoteFailure.retryableTransport },
            { _ in throw CompetitionRemoteFailure.serverContractMismatch },
        ]
        for presence in presenceReads {
            let incomplete = RemoteCompetitionRuntime(
                profileID: profileID, store: store,
                remoteAPI: remoteAPI(listCompetitions: { [] }, competitionExists: presence),
                cacheStore: cache
            )
            _ = await incomplete.synchronizeAll()
            await incomplete.stop()
            let preservedIDs = try await store.ids()
            let preservedCache = try await cache.load(profileID: profileID)
            XCTAssertEqual(preservedIDs, [CompetitionID(competitionID)])
            XCTAssertEqual(preservedCache.count, 1)
        }

        let afterDeletion = RemoteCompetitionRuntime(
            profileID: profileID, store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [] },
                competitionExists: { id in
                    XCTAssertEqual(id, pending.competitionID)
                    return false
                }
            ),
            cacheStore: cache
        )
        let outcome = await afterDeletion.synchronizeAll()
        await afterDeletion.stop()

        XCTAssertNil(outcome.discoveryFailure)
        XCTAssertEqual(outcome.failures, [])
        let remainingIDs = try await store.ids()
        XCTAssertEqual(remainingIDs, [])
        let remainingCache = try await cache.load(profileID: profileID)
        XCTAssertEqual(remainingCache, [])
    }

    func testStoppedRuntimeDoesNotDeleteAJournalAfterDelayedPresenceRead()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        _ = try await store.create(CompetitionGenesis(
            competitionID: CompetitionID(competitionID), direction: .outgoing,
            createdAt: Date(timeIntervalSince1970: 1_786_540_000), expiresAt: nil,
            scoringPolicy: .appleCompatibility, downwardRevisionPolicy: .maximumObserved
        ))
        let gate = SuspendedScoreSubmissionProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID, store: store,
            remoteAPI: remoteAPI(listCompetitions: { [] }, competitionExists: { _ in
                await gate.suspendUntilReleased()
                return false
            })
        )
        let sync = Task { await runtime.synchronizeAll() }
        await gate.waitUntilStarted()
        await runtime.stop()
        await gate.release()
        _ = await sync.value
        let remaining = try await store.ids()
        XCTAssertEqual(remaining, [CompetitionID(competitionID)])
    }

    func testIncompleteInventoryDoesNotAuthorizePartialJournalDeletion()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let otherID = UUID(uuidString: "73000000-0000-4000-8000-000000000002")!
        for id in [competitionID, otherID] {
            _ = try await store.create(CompetitionGenesis(
                competitionID: CompetitionID(id), direction: .outgoing,
                createdAt: Date(timeIntervalSince1970: 1_786_540_000), expiresAt: nil,
                scoringPolicy: .appleCompatibility, downwardRevisionPolicy: .maximumObserved
            ))
        }
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID, store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [] }, competitionExists: { $0 == otherID }
            )
        )
        let outcome = await runtime.synchronizeAll()
        await runtime.stop()
        XCTAssertNotNil(outcome.discoveryFailure)
        let remaining = try await store.ids()
        XCTAssertEqual(Set(remaining), Set([CompetitionID(competitionID), CompetitionID(otherID)]))
    }

    func testServerDeletedCompetitionRemovesAnOrphanedTerminalOutboxEntry()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let outboxRoot = root.appendingPathComponent("outbox")
        try FileManager.default.createDirectory(at: outboxRoot, withIntermediateDirectories: true)
        let outbox = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        let observedAt = Date(timeIntervalSince1970: 1_786_540_000)
        let request = try CompetitionScoreRevisionRequest(
            competitionID: competitionID,
            semanticEventID: UUID(uuidString: "74000000-0000-4000-8000-000000000009")!,
            dayOrdinal: 1, clientRevision: 1, evaluatedAt: observedAt,
            moveMode: "activeEnergyKilocalories", standMode: "standHours",
            moveBasisPoints: 7_000, exerciseBasisPoints: 8_000, standBasisPoints: 8_333,
            availabilityReason: "available", scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            wireContentSHA256: String(repeating: "a", count: 64)
        )
        let entry = try await outbox.enqueue(.scoreRevision(request), enqueuedAt: observedAt)
        _ = try await outbox.update(
            entry.semanticEventID, expectedGeneration: entry.generation,
            state: .permanentFailure(.appAttestRejectedTerminal, failedAt: observedAt)
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID, store: makeStore(root: root.appendingPathComponent("events")),
            remoteAPI: remoteAPI(listCompetitions: { [] }, competitionExists: { _ in false }),
            outboxStore: outbox
        )

        let outcome = await runtime.synchronizeAll()
        await runtime.stop()

        XCTAssertNil(outcome.discoveryFailure)
        let remaining = try await outbox.entries()
        XCTAssertEqual(remaining, [])
    }

    func testExpiredDescriptorPrunesInventoryWithoutDeletingJournalOrFailure()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let eventsRoot = root.appendingPathComponent(
            "events",
            isDirectory: true
        )
        let cursorsRoot = root.appendingPathComponent(
            "cursors",
            isDirectory: true
        )
        for directory in [eventsRoot, cursorsRoot] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let store = makeStore(root: eventsRoot)
        let cache = JSONRemoteCompetitionCacheStore(
            rootDirectory: cursorsRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let pending = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let initialPage = try CompetitionChangePage(
            competitionID: pending.competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: [
                try participantAddedChange(
                    sequence: 1,
                    profileID: profileID,
                    role: .creator,
                    occurredAt: createdAt
                ),
            ]
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let initialRuntime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [pending] },
                fetchChanges: { cursor, pageSize in
                    await probe.recordFetch(
                        cursor: cursor,
                        pageSize: pageSize
                    )
                    return initialPage
                }
            ),
            cacheStore: cache
        )

        let initial = await initialRuntime.synchronizeAll()

        XCTAssertEqual(initial.failures, [])
        XCTAssertEqual(initial.successfulCompetitions.count, 1)
        let initialCache = try await cache.load(profileID: profileID)
        XCTAssertEqual(initialCache.count, 1)
        let journalIDs = try await store.ids()
        XCTAssertEqual(journalIDs, [CompetitionID(competitionID)])

        let expired = try CompetitionDescriptor(
            competitionID: pending.competitionID,
            creatorProfileID: pending.creatorProfileID,
            timeZoneIdentifier: nil,
            startDay: nil,
            scoringPolicyIdentity: pending.scoringPolicyIdentity,
            lifecycle: .expired,
            invitationExpiresAt: pending.invitationExpiresAt,
            bestAvailableDeadline: nil,
            rematchParentID: pending.rematchParentID,
            nextServerSequence: 3,
            participants: pending.participants
        )
        let terminalRuntime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [expired] },
                fetchChanges: { cursor, pageSize in
                    await probe.recordFetch(
                        cursor: cursor,
                        pageSize: pageSize
                    )
                    throw CompetitionRemoteFailure.operationFailed
                }
            ),
            cacheStore: cache
        )

#if HEALTHCOMP_STAGING
        let terminal = await observeActivity(terminalRuntime, expecting: [.skippedLifecycle: 1])
#else
        let terminal = await terminalRuntime.synchronizeAll()
#endif

        XCTAssertNil(terminal.discoveryFailure)
        XCTAssertEqual(terminal.outcomes, [])
        let fetches = await probe.fetchObservations()
        XCTAssertEqual(fetches.count, 1)
        let terminalCache = try await cache.load(profileID: profileID)
        XCTAssertEqual(terminalCache, [])
        let terminalJournalIDs = try await store.ids()
        XCTAssertEqual(terminalJournalIDs, journalIDs)
    }

    func testOtherNonmaterializedTerminalDescriptorsPruneWithoutFailure()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let pending = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )

        for lifecycle in [
            CompetitionRemoteLifecycle.declined,
            .cancelled,
        ] {
            let caseRoot = root.appendingPathComponent(
                lifecycle.rawValue,
                isDirectory: true
            )
            let eventsRoot = caseRoot.appendingPathComponent(
                "events",
                isDirectory: true
            )
            let cursorsRoot = caseRoot.appendingPathComponent(
                "cursors",
                isDirectory: true
            )
            for directory in [eventsRoot, cursorsRoot] {
                try FileManager.default.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true
                )
            }
            let cache = JSONRemoteCompetitionCacheStore(
                rootDirectory: cursorsRoot,
                fileProtection: JSONCompetitionEventStoreFileProtection {
                    _, _ in
                }
            )
            try await cache.save(
                [
                    try RemoteCompetitionCacheEntry(
                        descriptor: pending,
                        lastSeenServerSequence: pending.serverCursor
                    ),
                ],
                profileID: profileID
            )
            let terminalDescriptor = try CompetitionDescriptor(
                competitionID: pending.competitionID,
                creatorProfileID: pending.creatorProfileID,
                timeZoneIdentifier: nil,
                startDay: nil,
                scoringPolicyIdentity: pending.scoringPolicyIdentity,
                lifecycle: lifecycle,
                invitationExpiresAt: pending.invitationExpiresAt,
                bestAvailableDeadline: nil,
                rematchParentID: pending.rematchParentID,
                nextServerSequence: 3,
                participants: pending.participants
            )
            let probe = RemoteCompetitionRuntimeProbe()
            let runtime = RemoteCompetitionRuntime(
                profileID: profileID,
                store: makeStore(root: eventsRoot),
                remoteAPI: remoteAPI(
                    listCompetitions: { [terminalDescriptor] },
                    fetchChanges: { cursor, pageSize in
                        await probe.recordFetch(
                            cursor: cursor,
                            pageSize: pageSize
                        )
                        throw CompetitionRemoteFailure.operationFailed
                    }
                ),
                cacheStore: cache
            )

#if HEALTHCOMP_STAGING
            let outcome = await observeActivity(runtime, expecting: [.skippedLifecycle: 1])
#else
            let outcome = await runtime.synchronizeAll()
#endif

            XCTAssertNil(outcome.discoveryFailure, lifecycle.rawValue)
            XCTAssertEqual(outcome.outcomes, [], lifecycle.rawValue)
            let fetches = await probe.fetchObservations()
            XCTAssertEqual(fetches.count, 0, lifecycle.rawValue)
            let cachedEntries = try await cache.load(profileID: profileID)
            XCTAssertEqual(cachedEntries, [], lifecycle.rawValue)
        }
    }

    func testEnumerationFailureForOneIDDoesNotSuppressValidCompetition()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let valid = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: createdAt.addingTimeInterval(48 * 60 * 60)
        )
        let unrelatedProfileID = UUID(
            uuidString: "71000000-0000-4000-8000-000000000099"
        )!
        let unrelatedCompetitionID = UUID(
            uuidString: "73000000-0000-4000-8000-000000000099"
        )!
        let invalidForProfile = try CompetitionDescriptor(
            competitionID: unrelatedCompetitionID,
            creatorProfileID: unrelatedProfileID,
            timeZoneIdentifier: nil,
            startDay: nil,
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: .pending,
            invitationExpiresAt: createdAt.addingTimeInterval(48 * 60 * 60),
            bestAvailableDeadline: nil,
            rematchParentID: nil,
            nextServerSequence: 2,
            participants: [
                try CompetitionParticipantDescriptor(
                    profileID: unrelatedProfileID,
                    role: .creator,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(
                        id: unrelatedProfileID,
                        displayName: "Unrelated"
                    )
                ),
            ]
        )
        let validPage = try CompetitionChangePage(
            competitionID: valid.competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 1,
            nextServerSequence: 1,
            hasMore: false,
            changes: [
                try participantAddedChange(
                    sequence: 1,
                    profileID: profileID,
                    role: .creator,
                    occurredAt: createdAt
                ),
            ]
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [invalidForProfile, valid] },
                fetchChanges: { cursor, _ in
                    XCTAssertEqual(cursor.competitionID, valid.competitionID)
                    return validPage
                }
            )
        )

#if HEALTHCOMP_STAGING
        let outcome = await observeActivity(runtime, expecting: [
            .skippedLifecycle: 1, .reconciliationFailed: 1,
        ])
#else
        let outcome = await runtime.synchronizeAll()
#endif

        XCTAssertNil(outcome.discoveryFailure)
        XCTAssertEqual(
            outcome.successfulCompetitions.map(\.descriptor.competitionID),
            [valid.competitionID]
        )
        XCTAssertEqual(
            outcome.failures,
            [
                RemoteCompetitionRuntimeIDFailure(
                    competitionID: CompetitionID(unrelatedCompetitionID),
                    failure: .profileMismatch
                ),
            ]
        )
    }

    func testFetchStopsBeforeRequestingBeyondDescriptorCursor() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let descriptor = try pendingDescriptor(
            creatorProfileID: profileID,
            expiresAt: Date(timeIntervalSince1970: 1_786_712_800)
        )
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 3,
            nextServerSequence: 2,
            hasMore: true,
            changes: try (1...2).map { sequence in
                try CompetitionChange(
                    serverSequence: Int64(sequence),
                    kind: .profilePresentationChanged,
                    entityID: profileID,
                    occurredAt: Date(
                        timeIntervalSince1970: 1_786_540_000
                            + TimeInterval(sequence)
                    ),
                    payload: .profilePresentation(
                        try CompetitionProfilePresentationChange(
                            profileID: profileID,
                            displayName: "Beta Alice"
                        )
                    )
                )
            }
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: makeStore(root: root),
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { cursor, pageSize in
                    await probe.recordFetch(cursor: cursor, pageSize: pageSize)
                    return page
                }
            )
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(
            outcome.failures,
            [
                RemoteCompetitionRuntimeIDFailure(
                    competitionID: CompetitionID(competitionID),
                    failure: .serverContractMismatch
                ),
            ]
        )
        let fetchObservations = await probe.fetchObservations()
        XCTAssertEqual(fetchObservations.count, 1)
    }

    func testIncomingScheduledDescriptorFreezesRemoteConfiguration()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let acceptedAt = createdAt.addingTimeInterval(3_600)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        )
        let lifecycle = try CompetitionLifecycleChange(
            lifecycle: .scheduled,
            timeZoneIdentifier: descriptor.timeZoneIdentifier,
            startDay: descriptor.startDay,
            bestAvailableDeadline: descriptor.bestAvailableDeadline,
            scoringPolicyIdentity: descriptor.scoringPolicyIdentity
        )
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 3,
            nextServerSequence: 3,
            hasMore: false,
            changes: [
                try participantAddedChange(
                    sequence: 1,
                    profileID: creatorID,
                    role: .creator,
                    occurredAt: createdAt
                ),
                try participantAddedChange(
                    sequence: 2,
                    profileID: profileID,
                    role: .invitee,
                    occurredAt: acceptedAt
                ),
                try CompetitionChange(
                    serverSequence: 3,
                    kind: .competitionLifecycleChanged,
                    entityID: competitionID,
                    occurredAt: acceptedAt,
                    payload: .lifecycle(lifecycle)
                ),
            ]
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            now: { acceptedAt }
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(outcome.failures, [])
        let materialized = try XCTUnwrap(
            outcome.successfulCompetitions.first
        )
        XCTAssertEqual(
            materialized.journal.journal.genesis.direction,
            .incoming
        )
        XCTAssertEqual(
            materialized.journal.journal.genesis.createdAt,
            createdAt
        )
        let configuration = try XCTUnwrap(
            materialized.journal.projection.competition.remoteConfiguration
        )
        XCTAssertEqual(configuration.owner.profileID, profileID)
        XCTAssertEqual(configuration.remote.profileID, creatorID)
        XCTAssertEqual(configuration.backendDescriptorRevision, 3)
        XCTAssertEqual(
            configuration.acceptedSchedule.calendar.timeZoneIdentifier,
            "America/Los_Angeles"
        )
        XCTAssertEqual(configuration.acceptedSchedule.startDay.year, 2026)
        XCTAssertEqual(configuration.acceptedSchedule.startDay.month, 8)
        XCTAssertEqual(configuration.acceptedSchedule.startDay.day, 13)
        XCTAssertEqual(
            configuration.bestAvailableDeadline,
            descriptor.bestAvailableDeadline
        )
        guard case .scheduled =
            materialized.journal.projection.competition.lifecycle
        else {
            return XCTFail("Expected scheduled remote competition")
        }
    }

    func testCompletedDescriptorWithoutResultChangeFailsClosed() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            lifecycle: .completed
        )
        let page = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            now: { createdAt }
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(
            outcome.failures,
            [
                RemoteCompetitionRuntimeIDFailure(
                    competitionID: CompetitionID(competitionID),
                    failure: .serverContractMismatch
                ),
            ]
        )
        XCTAssertEqual(outcome.successfulCompetitions, [])
    }

    func testScheduledDescriptorAdvancesToDayOneFromImmutableCalendar()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        )
        let page = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        )
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let dayOne = try CompetitionDay(
            era: 1,
            year: 2026,
            month: 8,
            day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let dayOneNoon = try calendar.startOfDay(dayOne)
            .addingTimeInterval(12 * 60 * 60)
        let api = remoteAPI(
            listCompetitions: { [descriptor] },
            fetchChanges: { _, _ in page }
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: api,
            now: { dayOneNoon }
        )

        let outcome = await runtime.synchronizeAll()

        let materialized = try XCTUnwrap(
            outcome.successfulCompetitions.first
        )
        guard case let .active(day) =
            materialized.journal.projection.competition.lifecycle
        else {
            return XCTFail("Expected authoritative Day 1 projection")
        }
        XCTAssertEqual(day.ordinal, 1)
        XCTAssertNotNil(
            materialized.journal.projection.competition.remoteConfiguration
        )
        XCTAssertNil(materialized.journal.projection.sharedResult)

        let relaunched = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: api,
            now: { dayOneNoon }
        )
        let relaunchedOutcome = await relaunched.synchronizeAll()

        XCTAssertEqual(relaunchedOutcome.failures, [])
        guard case let .active(relaunchedDay) = relaunchedOutcome
            .successfulCompetitions.first?.journal.projection.competition
            .lifecycle
        else {
            return XCTFail("Expected relaunched Day 1 projection")
        }
        XCTAssertEqual(relaunchedDay.ordinal, 1)
    }

    func testImmutableScheduleAdvancesAcrossAllSevenDayOrdinals()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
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

        for ordinal in 1...7 {
            let caseRoot = root.appendingPathComponent(
                "day-\(ordinal)",
                isDirectory: true
            )
            try FileManager.default.createDirectory(
                at: caseRoot,
                withIntermediateDirectories: true
            )
            let descriptor = try scheduledDescriptor(
                creatorID: creatorID,
                inviteeID: profileID,
                createdAt: createdAt,
                lifecycle: ordinal == 7 ? .endsToday : .active
            )
            let page = try scheduledHistoryPage(
                descriptor: descriptor,
                creatorID: creatorID,
                inviteeID: profileID,
                createdAt: createdAt
            )
            let now = try calendar.startOfDay(days[ordinal - 1])
                .addingTimeInterval(12 * 60 * 60)
            let runtime = RemoteCompetitionRuntime(
                profileID: profileID,
                store: makeStore(root: caseRoot),
                remoteAPI: remoteAPI(
                    listCompetitions: { [descriptor] },
                    fetchChanges: { _, _ in page }
                ),
                now: { now }
            )

            let outcome = await runtime.synchronizeAll()

            XCTAssertEqual(outcome.failures, [], "Day \(ordinal)")
            let lifecycle = try XCTUnwrap(
                outcome.successfulCompetitions.first?.journal.projection
                    .competition.lifecycle
            )
            if ordinal == 7 {
                guard case .endsToday = lifecycle else {
                    XCTFail("Expected endsToday on Day 7")
                    continue
                }
            } else {
                guard case let .active(day) = lifecycle else {
                    XCTFail("Expected active on Day \(ordinal)")
                    continue
                }
                XCTAssertEqual(day.ordinal, ordinal)
            }
        }
    }

    func testActivityReadFailurePreservesRemoteMaterializationAndCursor()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let eventsRoot = root.appendingPathComponent(
            "events",
            isDirectory: true
        )
        let outboxRoot = root.appendingPathComponent(
            "outbox",
            isDirectory: true
        )
        let cursorsRoot = root.appendingPathComponent(
            "cursors",
            isDirectory: true
        )
        for directory in [eventsRoot, outboxRoot, cursorsRoot] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: false
            )
        }
        let eventStore = makeStore(root: eventsRoot)
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let cacheStore = JSONRemoteCompetitionCacheStore(
            rootDirectory: cursorsRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        )
        let page = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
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
                        epochID: "activity-read-failure",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: days.map { .missing(day: $0) },
                initialReadState: .failure(.healthDataUnavailable),
                changes: []
            )
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: eventStore,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page },
                appendScoreRevision: { request in
                    await probe.recordScoreRequest(request)
                    throw CompetitionRemoteFailure.operationFailed
                }
            ),
            environment: .accelerated(source: source),
            outboxStore: outboxStore,
            cacheStore: cacheStore,
            now: { dayOneNoon }
        )

#if HEALTHCOMP_STAGING
        let outcome = await observeActivity(runtime, expecting: [.readStarted: 1, .readFailed: 1])
#else
        let outcome = await runtime.synchronizeAll()
#endif

        XCTAssertEqual(outcome.failures, [])
        XCTAssertEqual(outcome.successfulCompetitions.count, 1)
        XCTAssertEqual(
            outcome.activityFailures.map(\.competitionID),
            [CompetitionID(competitionID)]
        )
        XCTAssertEqual(
            outcome.activityFailures.map(\.failure),
            [.healthDataUnavailable]
        )
        let cached = try await cacheStore.load(profileID: profileID)
        XCTAssertEqual(cached.count, 1)
        XCTAssertEqual(
            cached.first?.lastSeenServerSequence,
            descriptor.serverCursor
        )
        let scoreRequests = await probe.scoreRequests()
        XCTAssertEqual(scoreRequests, [])
        let activity = try XCTUnwrap(
            outcome.successfulCompetitions.first?.ownerActivity
        )
        XCTAssertEqual(activity.checkFailure, .healthDataUnavailable)
        XCTAssertEqual(activity.checkedAt, dayOneNoon)
        XCTAssertNil(activity.readAt)
        XCTAssertEqual(activity.days, [])
        XCTAssertEqual(cached.first?.ownerActivity, activity)
    }

    func testOwnerHealthRefreshEnqueuesPrivacySafeRevisionAndPersistsAck()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let eventsRoot = root.appendingPathComponent(
            "events",
            isDirectory: true
        )
        let outboxRoot = root.appendingPathComponent(
            "outbox",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: eventsRoot,
            withIntermediateDirectories: false
        )
        try FileManager.default.createDirectory(
            at: outboxRoot,
            withIntermediateDirectories: false
        )
        let eventStore = makeStore(root: eventsRoot)
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        )
        let page = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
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
        let snapshot = ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .standHours,
            move: try ActivityRingReading(value: 420, goal: 600),
            exercise: try ActivityRingReading(value: 24, goal: 30),
            standOrRoll: try ActivityRingReading(value: 10, goal: 12),
            pauseState: .running
        )
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: dayOneNoon,
                    monotonic: MonotonicInstant(
                        epochID: "task13-owner-refresh",
                        nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: [
                    .snapshot(day: days[0], snapshot: snapshot),
                ] + days.dropFirst().map { .missing(day: $0) },
                changes: []
            )
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: eventStore,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page },
                appendScoreRevision: { request in
                    await probe.recordScoreRequest(request)
                    return try CompetitionScoreRevisionResponse(
                        disposition: .appended,
                        rejectionCode: nil,
                        acceptedCentiPoints: 23_333,
                        wireContentSHA256: request.wireContentSHA256,
                        acceptedServerSequence: 4,
                        competitionCursor: 4
                    )
                }
            ),
            environment: .accelerated(source: source),
            outboxStore: outboxStore,
            now: { dayOneNoon }
        )

#if HEALTHCOMP_STAGING
        let observation = StagingScoringOperatorControls()
        observation.bind(StagingScoringCaptureOwner())
        XCTAssertTrue(observation.requestActivityObservation())
        let outcome = await observation.observeActivity {
            await runtime.synchronizeAll()
        }
        XCTAssertEqual(observation.activityDisplayState(), .complete(.init(counts: [
            .readStarted: 1, .readCompleted: 1, .snapshotDays: 1,
            .missingDays: 6, .futureDays: 6, .queuedRevisions: 1,
        ])))
#else
        let outcome = await runtime.synchronizeAll()
#endif

        XCTAssertEqual(outcome.failures, [])
        let requests = await probe.scoreRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(request.competitionID, competitionID)
        XCTAssertEqual(request.dayOrdinal, 1)
        XCTAssertEqual(request.clientRevision, 1)
        XCTAssertEqual(request.moveMode, "activeEnergyKilocalories")
        XCTAssertEqual(request.standMode, "standHours")
        XCTAssertEqual(request.moveBasisPoints, 7_000)
        XCTAssertEqual(request.exerciseBasisPoints, 8_000)
        XCTAssertEqual(request.standBasisPoints, 8_333)
        XCTAssertEqual(request.availabilityReason, "available")
        XCTAssertEqual(
            request.scoringPolicyIdentity,
            RemoteScoringWireV1.policyIdentity
        )
        XCTAssertFalse(request.wireContentSHA256.isEmpty)
        let remainingOutboxEntries = try await outboxStore.entries()
        XCTAssertEqual(remainingOutboxEntries, [])
        let materialized = try XCTUnwrap(
            outcome.successfulCompetitions.first
        )
        let ownerLedger = try XCTUnwrap(
            materialized.journal.projection.remoteScoreLedgers[profileID]
        )
        let accepted = try XCTUnwrap(
            try ownerLedger.visibleEntry(forActiveDayOrdinal: 1)
        )
        XCTAssertEqual(accepted.acceptedCentiPoints, 23_333)
        XCTAssertEqual(accepted.clientRevision, 1)
        XCTAssertEqual(
            materialized.journal.projection.synchronizationCursor,
            4
        )
        let activity = try XCTUnwrap(materialized.ownerActivity)
        XCTAssertEqual(activity.readAt, dayOneNoon)
        XCTAssertEqual(activity.checkedAt, dayOneNoon)
        XCTAssertNil(activity.checkFailure)
        XCTAssertEqual(activity.days.count, 1)
        XCTAssertEqual(activity.days.first?.latestSnapshot, snapshot)
        XCTAssertEqual(activity.days.first?.acceptedSnapshot, snapshot)
        XCTAssertEqual(activity.days.first?.acceptedClientRevision, 1)
    }

    func testFourPendingRingDaysRecoverForBothPlayersWithoutSleepOrDuplicateScores() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let date = harness.dayOneNoon.addingTimeInterval(3 * 86_400)
        let snapshots = try Dictionary(uniqueKeysWithValues: (1...4).map {
            ($0, try harness.snapshot(move: Double($0 * 150)))
        })
        let started = Date()
        let clock = LockIsolated(started)
        let attempts = LockIsolated(0)
        let owner = profileID
        let server = harness.server
        let service = AppAttestServiceProbe(
            assertionResults: Array(repeating: .success(Data("assertion".utf8)), count: 4)
        )
        let uploader = AppAttestClient.live(
            profileID: owner, installationID: UUID(), service: service,
            stateStore: AppAttestStateStore(
                profileID: owner, directory: harness.root,
                fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
            ),
            issueChallenge: { _ in
                attempts.withValue { $0 += 1 }
                guard clock.value > started else { throw AppAttestRateLimit() }
                return try CompetitionAppAttestChallenge(
                    challengeID: UUID(), challenge: Data(repeating: 1, count: 32),
                    expiresAt: clock.value.addingTimeInterval(300), proofKind: .assertion
                )
            },
            submit: { try await server.appendScoreRevision(for: owner, request: $0.score) },
            now: { clock.value }
        )
        let runtime = ownerRuntime(harness, at: date, snapshots: snapshots, uploader: uploader)
        let sleep = CompetitionSleepMatch(competitionID: competitionID, nights: [])
        for _ in 1...3 {
            let run = await runtime.synchronizeAll()
            XCTAssertEqual(run.failures, [])
            let match = try XCTUnwrap(project(run.successfulCompetitions, at: date).first)
                .addingSleep(sleep, viewer: owner)
            XCTAssertEqual(match.days.filter(\.hasPendingRingUpload).count, 4)
            XCTAssertEqual(match.days.compactMap(\.ownerLatestSnapshot).count, 4)
            XCTAssertTrue(match.days.compactMap(\.ownerAcceptedPoints).isEmpty)
            XCTAssertEqual(competitionFreshnessText(match)?.hasPrefix("Your points are waiting to sync"), true)
        }
        XCTAssertEqual(attempts.value, 1)
        clock.setValue(started.addingTimeInterval(302))
        _ = await runtime.synchronizeAll()
        let run = await runtime.synchronizeAll()
        await runtime.stop()
        XCTAssertEqual(run.failures, [])
        let match = try XCTUnwrap(project(run.successfulCompetitions, at: date).first)
            .addingSleep(sleep, viewer: owner)
        XCTAssertFalse(match.days.contains(where: \.hasPendingRingUpload))
        let scores = match.days.compactMap(\.ownerAcceptedPoints)
        XCTAssertEqual(scores.count, 4)
        let accepted = await server.appendedScoreCount()
        XCTAssertEqual(accepted, 4)
        XCTAssertEqual(attempts.value, 5)

        let opponent = harness.creatorID
        let root = harness.root.appendingPathComponent("opponent")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let other = RemoteCompetitionRuntime(
            profileID: opponent, store: makeStore(root: root),
            remoteAPI: remoteAPI(
                listCompetitions: { try await server.listCompetitions(for: opponent) },
                fetchChanges: { try await server.fetchChanges(for: opponent, cursor: $0, pageSize: $1) }
            ),
            now: { date }
        )
        let received = await other.synchronizeAll()
        await other.stop()
        XCTAssertEqual(received.failures, [])
        let mirror = try XCTUnwrap(project(received.successfulCompetitions, at: date, viewer: opponent).first)
            .addingSleep(sleep, viewer: opponent)
        XCTAssertEqual(mirror.days.compactMap(\.opponentRevealedPoints), scores)
    }

    func testUnsyncedReadKeepsEarlierAcceptedSnapshot() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let first = try harness.snapshot(move: 420)
        let firstRun = await ownerRuntime(harness, at: harness.dayOneNoon, snapshots: [1: first])
            .synchronizeAll()
        XCTAssertEqual(firstRun.failures, [])

        let changed = try harness.snapshot(move: 480)
        let secondRun = await ownerRuntime(
            harness,
            at: harness.dayOneNoon.addingTimeInterval(600),
            snapshots: [1: changed],
            acceptsAppend: { _ in false },
            failure: .operationFailed
        ).synchronizeAll()

        XCTAssertEqual(secondRun.failures, [])
        let day = try XCTUnwrap(secondRun.successfulCompetitions.first?.ownerActivity?.days.first)
        XCTAssertEqual(day.latestSnapshot, changed)
        XCTAssertEqual(day.acceptedSnapshot, first)
        XCTAssertEqual(day.acceptedClientRevision, 1)
    }

    func testReadingAcceptedInALaterRunBecomesTheAcceptedSnapshot() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let first = try harness.snapshot(move: 420)
        let offlineRuntime = ownerRuntime(
            harness, at: harness.dayOneNoon, snapshots: [1: first],
            acceptsAppend: { _ in false }
        )
        let firstRun = await offlineRuntime.synchronizeAll()
        await offlineRuntime.stop()
        XCTAssertEqual(firstRun.failures, [])
        let queued = try XCTUnwrap(firstRun.successfulCompetitions.first?.ownerActivity?.days.first)
        XCTAssertNil(queued.acceptedClientRevision)
        XCTAssertEqual(queued.pendingSnapshot, first)
        XCTAssertEqual(queued.pendingClientRevision, 1)

        let changed = try harness.snapshot(move: 480)
        let server = harness.server
        let secondRuntime = ownerRuntime(
            harness, at: harness.dayOneNoon.addingTimeInterval(3_600), snapshots: [1: changed],
            acceptsAppend: { $0.clientRevision == 1 },
            beforeList: {
                while await server.appendedScoreCount() < 1 {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        )
        let secondRun = await secondRuntime.synchronizeAll()
        await secondRuntime.stop()
        XCTAssertEqual(secondRun.failures, [])
        let materialization = try XCTUnwrap(secondRun.successfulCompetitions.first)
        XCTAssertEqual(
            try materialization.journal.projection.remoteScoreLedgers[profileID]?
                .visibleEntry(forActiveDayOrdinal: 1)?.clientRevision,
            1
        )
        let day = try XCTUnwrap(materialization.ownerActivity?.days.first)
        XCTAssertEqual(day.latestSnapshot, changed)
        XCTAssertEqual(day.acceptedSnapshot, first)
        XCTAssertEqual(day.acceptedClientRevision, 1)
        XCTAssertEqual(day.pendingSnapshot, changed)
        XCTAssertEqual(day.pendingClientRevision, 2)
        let shown = try XCTUnwrap(project([materialization], at: harness.dayOneNoon).first?.days.first)
        XCTAssertEqual(shown.ownerAcceptedSnapshot, first)
    }

    func testRefreshNeverReusesARevisionTheOutboxStoredAfterTheMatchLoaded() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let offlineRuntime = ownerRuntime(
            harness, at: harness.dayOneNoon, snapshots: [1: try harness.snapshot(move: 420)],
            acceptsAppend: { _ in false }
        )
        _ = await offlineRuntime.synchronizeAll()
        await offlineRuntime.stop()

        let outbox = JSONCompetitionOutboxStore(
            rootDirectory: harness.root.appendingPathComponent("outbox"),
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        let delivery = SuspendedScoreSubmissionProbe()
        let runtime = ownerRuntime(
            harness, at: harness.dayOneNoon.addingTimeInterval(3_600),
            snapshots: [1: try harness.snapshot(move: 480)],
            beforeAppend: { request in
                if request.clientRevision == 1 { await delivery.suspendUntilReleased() }
            },
            afterList: {
                await delivery.release()
                for _ in 0..<500 {
                    if (try? await outbox.entries().isEmpty) == true { return }
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                XCTFail("The outbox never delivered revision 1")
            }
        )
        let run = await runtime.synchronizeAll()
        await runtime.stop()

        XCTAssertEqual(run.failures, [])
        let leftInOutbox = try await outbox.entries()
        XCTAssertEqual(leftInOutbox.count, 0)
        XCTAssertEqual(
            try run.successfulCompetitions.first?.journal.projection
                .remoteScoreLedgers[profileID]?.visibleEntry(forActiveDayOrdinal: 1)?.clientRevision,
            2
        )
    }

    func testRejectedUploadIsQueuedAgainForTheSameReading() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let reading = try harness.snapshot(move: 420)
        let rejected = ownerRuntime(
            harness, at: harness.dayOneNoon, snapshots: [1: reading],
            acceptsAppend: { _ in false }, failure: .unauthenticated
        )
        _ = await rejected.synchronizeAll()
        await rejected.stop()

        let retried = ownerRuntime(
            harness, at: harness.dayOneNoon.addingTimeInterval(600), snapshots: [1: reading]
        )
        let run = await retried.synchronizeAll()
        await retried.stop()

        XCTAssertEqual(run.failures, [])
        XCTAssertEqual(
            try run.successfulCompetitions.first?.journal.projection
                .remoteScoreLedgers[profileID]?.visibleEntry(forActiveDayOrdinal: 1)?.clientRevision,
            2
        )
        let left = try await JSONCompetitionOutboxStore(
            rootDirectory: harness.root.appendingPathComponent("outbox"),
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        ).entries()
        XCTAssertEqual(left, [])
    }

    func testStableCheckWaitsForAPostWindowReadAndEveryUpload() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let outbox = JSONCompetitionOutboxStore(
            rootDirectory: harness.root.appendingPathComponent("outbox"),
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        func attestations() async throws -> [CompetitionAttestationRequest] {
            try await outbox.entries().compactMap { entry in
                guard case let .finalWindowAttestation(request) = entry.payload else { return nil }
                return request
            }
        }
        var week: [Int: ActivitySnapshot] = [:]
        for ordinal in 1...7 { week[ordinal] = try harness.snapshot(move: 420) }
        let daySevenNoon = harness.dayOneNoon.addingTimeInterval(6 * 86_400)
        let dayEightNoon = daySevenNoon.addingTimeInterval(86_400)
        let live = ownerRuntime(harness, at: daySevenNoon, snapshots: week)
        let first = await live.synchronizeAll()
        await live.stop()
        XCTAssertEqual(first.failures, [])

        let locked = ownerRuntime(
            harness, at: dayEightNoon, snapshots: week, readFailure: .protectedDataUnavailable
        )
        _ = await locked.synchronizeAll()
        await locked.stop()
        let afterLockedRead = try await attestations()
        XCTAssertEqual(afterLockedRead, [])

        week[7] = try harness.snapshot(move: 560)
        let backingOff = ownerRuntime(
            harness, at: dayEightNoon.addingTimeInterval(600), snapshots: week,
            acceptsAppend: { _ in false }
        )
        _ = await backingOff.synchronizeAll()
        await backingOff.stop()
        let afterBackoff = try await attestations()
        XCTAssertEqual(afterBackoff, [])

        let settled = ownerRuntime(harness, at: dayEightNoon.addingTimeInterval(1_200), snapshots: week)
        _ = await settled.synchronizeAll()
        await settled.stop()
        let afterSettling = try await attestations()
        XCTAssertEqual(afterSettling.map(\.basis), [.stable])
        XCTAssertEqual(afterSettling.first?.acceptedRevisions, [1, 2, 3, 4, 5, 6, 8])
    }

    func testChangeLandingBetweenListAndFetchWaitsForTheNextPass() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let server = harness.server
        let ownerID = profileID
        let opponentRow = harness
        let runtime = RemoteCompetitionRuntime(
            profileID: ownerID,
            store: makeStore(root: harness.root.appendingPathComponent("events")),
            remoteAPI: remoteAPI(
                listCompetitions: {
                    let listed = try await server.listCompetitions(for: ownerID)
                    try await opponentRow.append(
                        for: opponentRow.creatorID, ordinal: 1, revision: 1, at: opponentRow.dayOneNoon
                    )
                    return listed
                },
                fetchChanges: { cursor, pageSize in
                    try await server.fetchChanges(for: ownerID, cursor: cursor, pageSize: pageSize)
                }
            ),
            now: { opponentRow.dayOneNoon }
        )

        let outcome = await runtime.synchronizeAll()
        await runtime.stop()

        XCTAssertEqual(outcome.failures, [])
        XCTAssertNil(
            try outcome.successfulCompetitions.first?.journal.projection
                .remoteScoreLedgers[harness.creatorID]?.visibleEntry(forActiveDayOrdinal: 1)
        )
    }

    func testCancelledMatchKeepsItsLastMaterializationAndRaisesNoIssue() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let outcome = await ownerRuntime(harness, at: harness.dayOneNoon, snapshots: nil)
            .synchronizeAll()
        let materialization = try XCTUnwrap(outcome.successfulCompetitions.first)
        let cancelledID = CompetitionID(UUID(uuidString: "73000000-0000-4000-8000-000000000002")!)
        let failedID = CompetitionID(UUID(uuidString: "73000000-0000-4000-8000-000000000003")!)
        let mixed = RemoteCompetitionRuntimeOutcome(
            outcomes: [
                .success(materialization),
                .failure(.init(competitionID: cancelledID, failure: .cancelled)),
                .failure(.init(competitionID: failedID, failure: .discoveryUnavailable)),
            ],
            discoveryFailure: nil
        )

        let reconciled = mixed.reconciled(previous: [cancelledID: materialization])
        XCTAssertEqual(reconciled.materializations, [materialization, materialization])
        XCTAssertEqual(reconciled.failedIDs, [failedID])

        let unknown = mixed.reconciled(previous: [:])
        XCTAssertEqual(unknown.materializations, [materialization])
        XCTAssertEqual(unknown.failedIDs, [failedID])
    }

    func testFailedMatchKeepsItsLastMaterializationForALaterCancel() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let outcome = await ownerRuntime(harness, at: harness.dayOneNoon, snapshots: nil)
            .synchronizeAll()
        let materialization = try XCTUnwrap(outcome.successfulCompetitions.first)
        let id = CompetitionID(materialization.descriptor.competitionID)

        let failed = RemoteCompetitionRuntimeOutcome(
            outcomes: [.failure(.init(competitionID: id, failure: .discoveryUnavailable))],
            discoveryFailure: nil
        ).reconciled(previous: [id: materialization])
        XCTAssertEqual(failed.materializations, [])
        XCTAssertEqual(failed.failedIDs, [id])
        XCTAssertEqual(failed.lastGood, [id: materialization])

        let cancelled = RemoteCompetitionRuntimeOutcome(
            outcomes: [.failure(.init(competitionID: id, failure: .cancelled))],
            discoveryFailure: nil
        ).reconciled(previous: failed.lastGood)
        XCTAssertEqual(cancelled.materializations, [materialization])
        XCTAssertEqual(cancelled.failedIDs, [])
        XCTAssertEqual(cancelled.lastGood, [id: materialization])
    }

    func testOwnerActivityPersistsAndPublishesOffline() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let online = await ownerRuntime(
            harness, at: harness.dayOneNoon, snapshots: [1: try harness.snapshot(move: 420)]
        ).synchronizeAll()
        let activity = try XCTUnwrap(online.successfulCompetitions.first?.ownerActivity)

        let offline = await ownerRuntime(
            harness, at: harness.dayOneNoon.addingTimeInterval(60), snapshots: [:], offline: true
        ).synchronizeAll()

        XCTAssertNotNil(offline.discoveryFailure)
        XCTAssertEqual(offline.successfulCompetitions.first?.ownerActivity, activity)
    }

    func testCacheRoundTripsOwnerActivityAndOmitsTheKeyWhenAbsent() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheStore = JSONRemoteCompetitionCacheStore(
            rootDirectory: root,
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        let descriptor = try scheduledDescriptor(
            creatorID: UUID(uuidString: "72000000-0000-4000-8000-000000000001")!,
            inviteeID: profileID,
            createdAt: Date(timeIntervalSince1970: 1_786_540_000)
        )
        let snapshot = try OwnerActivityHarness.snapshot(move: 420)
        let activity = RemoteOwnerActivity(
            checkedAt: Date(timeIntervalSince1970: 1_786_600_000),
            checkFailure: nil,
            readAt: Date(timeIntervalSince1970: 1_786_600_000),
            days: [.init(ordinal: 1, latestSnapshot: snapshot, acceptedSnapshot: snapshot, acceptedClientRevision: 1)]
        )
        let fileURL = root.appendingPathComponent("competition-inventory.v1.json")
        func isExcludedFromBackup() throws -> Bool? {
            try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }

        let withActivity = try RemoteCompetitionCacheEntry(
            descriptor: descriptor,
            lastSeenServerSequence: descriptor.serverCursor,
            ownerActivity: activity
        )
        try await cacheStore.save([withActivity], profileID: profileID)
        XCTAssertEqual(try isExcludedFromBackup(), true)
        let loaded = try await cacheStore.load(profileID: profileID)
        XCTAssertEqual(loaded, [withActivity])

        let without = try RemoteCompetitionCacheEntry(
            descriptor: descriptor,
            lastSeenServerSequence: descriptor.serverCursor
        )
        let encoded = String(decoding: try JSONEncoder().encode(without), as: UTF8.self)
        XCTAssertFalse(encoded.contains("ownerActivity"))
        try await cacheStore.save([without], profileID: profileID)
        XCTAssertEqual(try isExcludedFromBackup(), true)
        XCTAssertFalse(String(decoding: try Data(contentsOf: fileURL), as: UTF8.self).contains("ownerActivity"))
        let reloaded = try await cacheStore.load(profileID: profileID)
        XCTAssertEqual(reloaded, [without])
    }

    func testProjectorFeedsSnapshotsRefreshAndOtherPersonsReadTime() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let newest = harness.dayOneNoon.addingTimeInterval(-3_600)
        try await harness.append(for: harness.creatorID, ordinal: 1, revision: 1, at: newest)
        try await harness.append(for: harness.creatorID, ordinal: 1, revision: 2, at: newest.addingTimeInterval(-3_600))
        let snapshot = try harness.snapshot(move: 420)
        let outcome = await ownerRuntime(harness, at: harness.dayOneNoon, snapshots: [1: snapshot])
            .synchronizeAll()
        XCTAssertEqual(outcome.failures, [])

        let competition = try XCTUnwrap(project(outcome.successfulCompetitions, at: harness.dayOneNoon).first)
        XCTAssertEqual(competition.lastRefresh?.status, .completed)
        XCTAssertEqual(competition.lastSuccessfulFullWindowRefreshAt, harness.dayOneNoon)
        XCTAssertEqual(competition.opponentUpdatedAt, newest)
        XCTAssertEqual(competition.days.first?.ownerAcceptedSnapshot, snapshot)
        XCTAssertEqual(competition.days.first?.ownerLatestSnapshot, snapshot)
        XCTAssertEqual(competition.days.count, 7)
        XCTAssertTrue(competition.days.allSatisfy { $0.scoringPolicy == .remoteWireV1 })
    }

    func testSleepLeadUsesDisplayedTotalsThroughCommitAndRetry() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let now = harness.dayOneNoon.addingTimeInterval(86_400)
        let runtime = ownerRuntime(harness, at: now, snapshots: nil)
        let profile = AuthenticatedProfile(id: profileID, displayName: "Beta Bob")
        let id = CompetitionID(harness.competitionID)
        let context = CompetitionEnvironmentContext(
            instant: EnvironmentInstant(
                wallDate: now, monotonic: MonotonicInstant(epochID: "lead", nanoseconds: 1)
            ),
            timeZoneIdentifier: "America/Los_Angeles"
        )
        var leaders = RemoteScoredLeaders()
        func snapshot(_ sleep: Int, fresh: Bool = true) async throws -> CompetitionNotificationCompetitionSnapshot {
            let outcome = await runtime.synchronizeAll()
            let item = try XCTUnwrap(outcome.successfulCompetitions.first)
            let nights = CompetitionSleepMatch(competitionID: harness.competitionID, nights: [
                .init(profileID: profileID, dayOrdinal: 1, basisPoints: 9_000),
                .init(profileID: profileID, dayOrdinal: 2, basisPoints: sleep),
                .init(profileID: harness.creatorID, dayOrdinal: 1, basisPoints: 7_500),
                .init(profileID: harness.creatorID, dayOrdinal: 2, basisPoints: 7_710),
            ])
            let dashboard = RemoteCompetitionProjector.dashboard(
                materializations: [item], profile: profile, context: context,
                issues: [], sleep: [nights]
            )
            let freshIDs: Set<CompetitionID> = fresh ? [id] : []
            let plan = RemoteCompetitionProjector.notificationSnapshot(
                publication: CompetitionPublication(publicationRevision: 1, dashboard: dashboard),
                materializations: [item], profile: profile, context: context,
                knownCompetitionIDs: [id], freshCompetitionIDs: freshIDs,
                previousLeaders: leaders.previous
            )
            leaders.observe(dashboard, freshIDs: freshIDs)
            return try XCTUnwrap(plan.competitions.first)
        }
        @Sendable func leads(_ match: CompetitionNotificationCompetitionSnapshot) throws
            -> [CompetitionNotificationEmissionDecision] {
            try CompetitionNotificationPlanner(policy: .liveV1).plan(
                CompetitionNotificationPlanningSnapshot(
                    publicationRevision: 1, evaluatedAt: now,
                    timeZoneIdentifier: context.timeZoneIdentifier, competitions: [match]
                ),
                authorization: .authorized, mutedOpponentIdentities: []
            ).emissionDecisions.filter { $0.record.family == .leadChange }
        }

        try await harness.append(for: profileID, ordinal: 2, revision: 1, at: now, rings: (4_480, 3_000, 3_000))
        try await harness.append(for: harness.creatorID, ordinal: 2, revision: 1, at: now, rings: (4_710, 3_000, 3_000))
        let before = try await snapshot(9_200)
        XCTAssertEqual(before.ownerPoints, 286.80, accuracy: 0.001)
        XCTAssertEqual(before.opponentPoints, 259.20, accuracy: 0.001)
        XCTAssertEqual(before.days.first?.ownerAcceptedPoints, 90.00)
        let oldLeader = try NotificationEmissionRecorded.semanticID(
            competitionID: id, family: .leadChange,
            episodeKey: .leader(dayOrdinal: 1, leader: .opponent)
        )
        XCTAssertTrue(try leads(before.replacingEmissionHistory(.init(recordedIDs: [oldLeader]))).isEmpty)

        try await harness.append(for: profileID, ordinal: 2, revision: 2, at: now, rings: (6_480, 3_000, 3_000))
        let after = try await snapshot(9_200)
        XCTAssertEqual(after.ownerPoints, 306.80, accuracy: 0.001)
        XCTAssertTrue(try leads(after).isEmpty)
        let stale = try await runtime.commitNotificationDecisions(competition: before) { _ in
            XCTFail("Do not mix a newer journal with an older sleep snapshot")
            return []
        }
        XCTAssertEqual(stale, .noDecision)

        let incomplete = try await snapshot(4_000, fresh: false)
        XCTAssertTrue(try leads(incomplete).isEmpty)
        let tie = try await snapshot(4_445)
        XCTAssertTrue(try leads(tie).isEmpty)
        let changed = try await snapshot(4_000)
        let result = try await runtime.commitNotificationDecisions(competition: changed) { reloaded in
            try leads(reloaded).map(CompetitionNotificationDurableDecision.emission)
        }
        guard case let .appended(decisions) = result, decisions.count == 1,
              case let .emission(alert) = decisions[0] else {
            return XCTFail("Expected one genuine sleep-driven lead change")
        }
        let copy = CompetitionNotificationPolicy.liveV1Content(alert.message, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(copy.title, "Beta Alice took the lead")
        XCTAssertEqual(copy.body, "Beta Alice 259, you 255. Six days left.")
        let retry = try await runtime.commitNotificationDecisions(competition: changed) { reloaded in
            try leads(reloaded).map(CompetitionNotificationDurableDecision.emission)
        }
        XCTAssertEqual(retry, .noDecision)

        let regained = try await snapshot(9_200)
        let ownerAlert = try XCTUnwrap(leads(regained).first)
        let ownerCopy = CompetitionNotificationPolicy.liveV1Content(
            ownerAlert.message, locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(ownerCopy.title, "You took the lead")
        XCTAssertEqual(ownerCopy.body, "You 307, Beta Alice 259. Six days left.")
        let unchanged = try await snapshot(9_200)
        XCTAssertTrue(try leads(unchanged).isEmpty)
    }

    func testNotificationSnapshotCarriesWhatItTakesFromOwnerActivity() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        try await harness.append(for: harness.creatorID, ordinal: 1, revision: 1, at: harness.dayOneNoon)
        try await harness.append(for: profileID, ordinal: 1, revision: 1, at: harness.dayOneNoon)
        let outcome = await ownerRuntime(harness, at: harness.dayOneNoon, snapshots: nil)
            .synchronizeAll()
        XCTAssertEqual(outcome.failures, [])
        var materialization = try XCTUnwrap(outcome.successfulCompetitions.first)
        let snapshot = try harness.snapshot(move: 420)
        materialization.ownerActivity = RemoteOwnerActivity(
            checkedAt: harness.dayOneNoon,
            checkFailure: nil,
            readAt: harness.dayOneNoon,
            days: [.init(ordinal: 1, latestSnapshot: snapshot, acceptedSnapshot: snapshot, acceptedClientRevision: 1)]
        )

        let notification = try XCTUnwrap(RemoteCompetitionProjector.notificationCompetition(
            from: materialization,
            profile: AuthenticatedProfile(id: profileID, displayName: "Beta Bob"),
            context: CompetitionEnvironmentContext(
                instant: EnvironmentInstant(
                    wallDate: harness.dayOneNoon,
                    monotonic: MonotonicInstant(epochID: "projector", nanoseconds: 1)
                ),
                timeZoneIdentifier: "America/Los_Angeles"
            )
        ))
        let takes = try XCTUnwrap(notification.whatItTakes)
        XCTAssertEqual(takes.points, 1)
        XCTAssertEqual(takes.dayOrdinal, 1)

        let reloaded = RemoteCompetitionProjector.notificationCompetition(
            reloading: materialization.journal,
            profileID: profileID,
            baseline: notification
        )
        XCTAssertEqual(reloaded.whatItTakes, takes)
        XCTAssertEqual(reloaded.currentDayOrdinal, takes.dayOrdinal)
    }

    func testProjectorDropsAcceptedSnapshotWhenTheRowMovedOn() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        try await harness.append(for: profileID, ordinal: 1, revision: 1, at: harness.dayOneNoon)
        try await harness.append(for: profileID, ordinal: 1, revision: 2, at: harness.dayOneNoon)
        let outcome = await ownerRuntime(harness, at: harness.dayOneNoon, snapshots: nil)
            .synchronizeAll()
        var materialization = try XCTUnwrap(outcome.successfulCompetitions.first)
        let snapshot = try harness.snapshot(move: 420)
        materialization.ownerActivity = RemoteOwnerActivity(
            checkedAt: harness.dayOneNoon,
            checkFailure: nil,
            readAt: harness.dayOneNoon,
            days: [.init(ordinal: 1, latestSnapshot: snapshot, acceptedSnapshot: snapshot, acceptedClientRevision: 1)]
        )

        let day = try XCTUnwrap(project([materialization], at: harness.dayOneNoon).first?.days.first)
        XCTAssertNil(day.ownerAcceptedSnapshot)
        XCTAssertEqual(day.ownerLatestSnapshot, snapshot)
    }

    func testRemoteTodayWithoutSummaryIsNotSyncedAndPastDayIsMissing() async throws {
        let harness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let dayThreeNoon = harness.dayOneNoon.addingTimeInterval(2 * 86_400)
        try await harness.append(for: profileID, ordinal: 1, revision: 1, at: harness.dayOneNoon, reason: "sourceDataUnavailable")
        try await harness.append(for: profileID, ordinal: 2, revision: 2, at: harness.dayOneNoon, reason: "summaryPaused")
        try await harness.append(for: profileID, ordinal: 3, revision: 3, at: dayThreeNoon, reason: "sourceDataUnavailable")
        let outcome = await ownerRuntime(harness, at: dayThreeNoon, snapshots: nil).synchronizeAll()
        XCTAssertEqual(outcome.failures, [])

        let days = try XCTUnwrap(project(outcome.successfulCompetitions, at: dayThreeNoon).first?.days)
        XCTAssertEqual(days[0].ownerLatestAvailability, .missing)
        XCTAssertEqual(days[1].ownerLatestAvailability, .unavailable(reason: .invalidSourceData))
        XCTAssertEqual(days[2].ownerLatestAvailability, .notSyncedYet)
        XCTAssertEqual(days[3].ownerLatestAvailability, .notYetOccurred)

        let tallyHarness = try ownerActivityHarness()
        defer { try? FileManager.default.removeItem(at: tallyHarness.root) }
        for ordinal in 1...6 {
            try await tallyHarness.append(for: profileID, ordinal: ordinal, revision: Int64(ordinal), at: tallyHarness.dayOneNoon)
        }
        try await tallyHarness.append(for: profileID, ordinal: 7, revision: 7, at: tallyHarness.dayOneNoon, reason: "sourceDataUnavailable")
        for ordinal in 1...7 {
            try await tallyHarness.append(for: tallyHarness.creatorID, ordinal: ordinal, revision: Int64(ordinal), at: tallyHarness.dayOneNoon)
        }
        let afterWindow = tallyHarness.dayOneNoon.addingTimeInterval(6 * 86_400 + 13 * 3_600)
        let tallying = await ownerRuntime(tallyHarness, at: afterWindow, snapshots: nil).synchronizeAll()
        XCTAssertEqual(tallying.failures, [])
        let tally = try XCTUnwrap(project(tallying.successfulCompetitions, at: afterWindow).first?.tally)
        XCTAssertEqual(tally.attention, .incomplete(missingOrdinals: [7], unavailableOrdinals: []))

        let ledger = try XCTUnwrap(tallying.successfulCompetitions.first?.journal.projection.remoteScoreLedgers[profileID])
        try await tallyHarness.server.appendAttestation(
            for: profileID,
            acceptedRevisions: (1...7).map(Int64.init),
            windowCommitmentSHA256: try ledger.windowCommitment(),
            at: afterWindow
        )
        let attested = await ownerRuntime(tallyHarness, at: afterWindow, snapshots: nil).synchronizeAll()
        XCTAssertEqual(attested.failures, [])
        XCTAssertEqual(
            project(attested.successfulCompetitions, at: afterWindow).first?.tally?.attention,
            .awaitingOpponentCheck
        )
    }

    func testSameDayHealthRecoveryReplacesPersistedUnavailableScoreOnce()
        async throws
    {
        try await assertHealthRecovery(availableAfter: 60, expectedAppendedScores: 2)
    }

    func testNextDayHealthRecoveryReplacesPreviousDaysUnavailableScoreOnce()
        async throws
    {
        try await assertHealthRecovery(availableAfter: 24 * 60 * 60 + 60, expectedAppendedScores: 3)
    }

    private func assertHealthRecovery(
        availableAfter: TimeInterval,
        expectedAppendedScores: Int
    ) async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for child in ["events", "outbox", "cursors"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(child),
                withIntermediateDirectories: false
            )
        }
        let noProtection = JSONCompetitionEventStoreFileProtection { _, _ in }
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: root.appendingPathComponent("outbox"),
            fileProtection: noProtection
        )
        let ownerID = profileID
        let server = try TwoClientCompetitionServer(
            competitionID: competitionID,
            creatorID: UUID(uuidString: "72000000-0000-4000-8000-000000000001")!,
            inviteeID: ownerID,
            createdAt: Date(timeIntervalSince1970: 1_786_540_000)
        )
        let calendar = try CompetitionCalendar(
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let startDay = try CompetitionDay(
            era: 1, year: 2026, month: 8, day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        let days = try calendar.sevenDayWindow(startingOn: startDay)
        let dayOneNoon = try calendar.startOfDay(startDay)
            .addingTimeInterval(12 * 60 * 60)
        let availableAt = dayOneNoon.addingTimeInterval(availableAfter)
        let snapshot = ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .standHours,
            move: try ActivityRingReading(value: 420, goal: 600),
            exercise: try ActivityRingReading(value: 24, goal: 30),
            standOrRoll: try ActivityRingReading(value: 10, goal: 12),
            pauseState: .running
        )
        let source = FixtureActivitySource(
            fixture: try ActivityFixture(
                initialInstant: EnvironmentInstant(
                    wallDate: dayOneNoon,
                    monotonic: MonotonicInstant(
                        epochID: "same-day-availability", nanoseconds: 1
                    )
                ),
                timeZoneIdentifier: calendar.timeZoneIdentifier,
                initialDays: days.map { .missing(day: $0) },
                changes: [
                    try FixtureActivityChange(
                        at: availableAt,
                        updates: [.snapshot(day: days[0], snapshot: snapshot)],
                        triggers: []
                    ),
                ]
            )
        )
        let api = remoteAPI(
            listCompetitions: { try await server.listCompetitions(for: ownerID) },
            fetchChanges: { cursor, pageSize in
                try await server.fetchChanges(
                    for: ownerID, cursor: cursor, pageSize: pageSize
                )
            },
            appendScoreRevision: { request in
                try await server.appendScoreRevision(for: ownerID, request: request)
            }
        )
        func makeRuntime(at date: Date) -> RemoteCompetitionRuntime {
            RemoteCompetitionRuntime(
                profileID: ownerID,
                store: makeStore(root: root.appendingPathComponent("events")),
                remoteAPI: api,
                environment: .accelerated(source: source),
                outboxStore: JSONCompetitionOutboxStore(
                    rootDirectory: root.appendingPathComponent("outbox"),
                    fileProtection: noProtection
                ),
                cacheStore: JSONRemoteCompetitionCacheStore(
                    rootDirectory: root.appendingPathComponent("cursors"),
                    fileProtection: noProtection
                ),
                now: { date }
            )
        }
        let initialRuntime = makeRuntime(at: dayOneNoon)
        let initial = await initialRuntime.synchronizeAll()
        XCTAssertNil(initial.discoveryFailure)
        XCTAssertEqual(initial.failures, [])
        XCTAssertEqual(initial.activityFailures, [])
        let unavailable = try XCTUnwrap(
            try initial.successfulCompetitions.first?.journal.projection
                .remoteScoreLedgers[ownerID]?.visibleEntry(forActiveDayOrdinal: 1)
        )
        XCTAssertEqual(unavailable.availabilityReason, "sourceDataUnavailable")
        XCTAssertNil(unavailable.acceptedCentiPoints)
        XCTAssertEqual(unavailable.clientRevision, 1)
        let initialOutbox = try await outboxStore.entries()
        XCTAssertEqual(initialOutbox, [])
        await initialRuntime.stop()

        try await source.advance(to: availableAt)
        let recoveredRuntime = makeRuntime(at: availableAt)
        let recovered = await recoveredRuntime.synchronizeAll()
        let duplicate = await recoveredRuntime.synchronizeAll()
        for outcome in [recovered, duplicate] {
            XCTAssertNil(outcome.discoveryFailure)
            XCTAssertEqual(outcome.failures, [])
            XCTAssertEqual(outcome.activityFailures, [])
            let available = try XCTUnwrap(
                try outcome.successfulCompetitions.first?.journal.projection
                    .remoteScoreLedgers[ownerID]?.visibleEntry(forActiveDayOrdinal: 1)
            )
            XCTAssertNil(available.availabilityReason)
            XCTAssertEqual(available.acceptedCentiPoints, 23_333)
            XCTAssertEqual(available.clientRevision, 2)
            XCTAssertEqual(available.serverSequence, 5)
        }
        let appendedScores = await server.appendedScoreCount()
        let remainingOutbox = try await outboxStore.entries()
        XCTAssertEqual(appendedScores, expectedAppendedScores)
        XCTAssertEqual(remainingOutbox, [])
        await recoveredRuntime.stop()
    }

    func testRelaunchWakesPersistedScoreOutbox() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let eventsRoot = root.appendingPathComponent(
            "events",
            isDirectory: true
        )
        let outboxRoot = root.appendingPathComponent(
            "outbox",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: eventsRoot,
            withIntermediateDirectories: false
        )
        try FileManager.default.createDirectory(
            at: outboxRoot,
            withIntermediateDirectories: false
        )
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let observedAt = Date(
            timeIntervalSince1970:
                floor(Date().timeIntervalSince1970) + 300
        )
        let request = try CompetitionScoreRevisionRequest(
            competitionID: competitionID,
            semanticEventID: UUID(
                uuidString: "74000000-0000-4000-8000-000000000001"
            )!,
            dayOrdinal: 1,
            clientRevision: 1,
            evaluatedAt: observedAt,
            moveMode: "activeEnergyKilocalories",
            standMode: "standHours",
            moveBasisPoints: 7_000,
            exerciseBasisPoints: 8_000,
            standBasisPoints: 8_333,
            availabilityReason: "available",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            wireContentSHA256: String(repeating: "a", count: 64)
        )
        _ = try await outboxStore.enqueue(
            .scoreRevision(request),
            enqueuedAt: observedAt
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: makeStore(root: eventsRoot),
            remoteAPI: remoteAPI(
                listCompetitions: {
                    await probe.waitForScoreRequestCount(1)
                    return []
                },
                appendScoreRevision: { submitted in
                    await probe.recordScoreRequest(submitted)
                    throw CompetitionRemoteFailure.retryableTransport
                }
            ),
            outboxStore: outboxStore,
            now: { observedAt }
        )

        let outcome = await runtime.synchronizeAll()
        await runtime.stop()

        XCTAssertEqual(outcome.failures, [])
        let requests = await probe.scoreRequests()
        XCTAssertEqual(requests, [request])
        let durable = try await outboxStore.entries()
        XCTAssertEqual(durable.count, 1)
        XCTAssertEqual(
            durable.first?.state,
            .pending(
                attemptCount: 1,
                retryAt: observedAt.addingTimeInterval(1)
            )
        )
    }

    func testPersistedOutboxDrainDoesNotBlockCompetitionDiscovery()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let eventsRoot = root.appendingPathComponent(
            "events",
            isDirectory: true
        )
        let outboxRoot = root.appendingPathComponent(
            "outbox",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: eventsRoot,
            withIntermediateDirectories: false
        )
        try FileManager.default.createDirectory(
            at: outboxRoot,
            withIntermediateDirectories: false
        )
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let observedAt = Date(timeIntervalSince1970: 1_786_536_000)
        let request = try CompetitionScoreRevisionRequest(
            competitionID: competitionID,
            semanticEventID: UUID(
                uuidString: "74000000-0000-4000-8000-000000000002"
            )!,
            dayOrdinal: 1,
            clientRevision: 1,
            evaluatedAt: observedAt,
            moveMode: "activeEnergyKilocalories",
            standMode: "standHours",
            moveBasisPoints: 7_000,
            exerciseBasisPoints: 8_000,
            standBasisPoints: 8_333,
            availabilityReason: "available",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            wireContentSHA256: String(repeating: "b", count: 64)
        )
        _ = try await outboxStore.enqueue(
            .scoreRevision(request),
            enqueuedAt: observedAt
        )
        let submission = SuspendedScoreSubmissionProbe()
        let discoveryStarted = expectation(
            description: "competition discovery is not blocked by outbox"
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: makeStore(root: eventsRoot),
            remoteAPI: remoteAPI(
                listCompetitions: {
                    discoveryStarted.fulfill()
                    return []
                },
                appendScoreRevision: { _ in
                    await submission.suspendUntilReleased()
                    throw CompetitionRemoteFailure.retryableTransport
                }
            ),
            outboxStore: outboxStore,
            now: { observedAt }
        )

        let synchronization = Task {
            await runtime.synchronizeAll()
        }
        await submission.waitUntilStarted()
        await fulfillment(of: [discoveryStarted], timeout: 2)
        await submission.release()
        let outcome = await synchronization.value
        await runtime.stop()

        let durableCount = try await outboxStore.entries().count
        XCTAssertEqual(outcome.failures, [])
        XCTAssertEqual(durableCount, 1)
    }

    func testRemoteScoreArrivalPersistsLedgerAndRelaunchIsIdempotent()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let scoreEntityID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000003"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            nextServerSequence: 5
        )
        let bootstrap = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        ).changes
        let wire = try RemoteScoreRevisionWireV1(
            competitionID: competitionID,
            participantID: creatorID,
            dayOrdinal: 1,
            moveMode: "activeEnergyKilocalories",
            standMode: "standHours",
            moveBasisPoints: 9_000,
            exerciseBasisPoints: 8_500,
            standBasisPoints: 8_000,
            availabilityReason: "available",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            clientRevision: 1
        )
        let scoreChange = try CompetitionChange(
            serverSequence: 4,
            kind: .scoreRevisionRecorded,
            entityID: scoreEntityID,
            occurredAt: createdAt.addingTimeInterval(7_200),
            payload: .score(
                try CompetitionScoreChange(
                    participantProfileID: creatorID,
                    dayOrdinal: wire.dayOrdinal,
                    clientRevision: wire.clientRevision,
                    moveMode: wire.moveMode,
                    standMode: wire.standMode,
                    moveBasisPoints: wire.moveBasisPoints,
                    exerciseBasisPoints: wire.exerciseBasisPoints,
                    standBasisPoints: wire.standBasisPoints,
                    acceptedCentiPoints: wire.acceptedCentiPoints,
                    availabilityReason: wire.availabilityReason,
                    scoringPolicyIdentity: wire.scoringPolicyIdentity,
                    wireDigestVersion: 1,
                    wireContentSHA256: wire.wireContentSHA256,
                    serverSequence: 4,
                    evaluatedAt: createdAt.addingTimeInterval(7_200)
                )
            )
        )
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 4,
            nextServerSequence: 4,
            hasMore: false,
            changes: bootstrap + [scoreChange]
        )
        let api = remoteAPI(
            listCompetitions: { [descriptor] },
            fetchChanges: { _, _ in page }
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: api,
            now: { createdAt }
        )

        let first = await runtime.synchronizeAll()

        XCTAssertEqual(first.failures, [])
        let firstMaterialization = try XCTUnwrap(
            first.successfulCompetitions.first
        )
        let remoteLedger = try XCTUnwrap(
            firstMaterialization.journal.projection
                .remoteScoreLedgers[creatorID]
        )
        XCTAssertEqual(
            try remoteLedger.visibleEntry(forActiveDayOrdinal: 1),
            try RemoteAcceptedScoreRow(
                ordinal: 1,
                acceptedCentiPoints: 25_500,
                availabilityReason: nil,
                wireContentSHA256: wire.wireContentSHA256,
                clientRevision: 1,
                serverSequence: 4
            )
        )
        let firstCursor = firstMaterialization.journal.journal.cursor

        let relaunched = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: api,
            now: { createdAt }
        )
        let second = await relaunched.synchronizeAll()

        XCTAssertEqual(second.failures, [])
        XCTAssertEqual(
            second.successfulCompetitions.first?.journal.journal.cursor,
            firstCursor
        )
    }

    func testStableServerResultIsTheOnlyRemoteCompletionAuthority()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let completedAt = Date(timeIntervalSince1970: 1_787_317_200)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            nextServerSequence: 19,
            lifecycle: .completed
        )
        var changes = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        ).changes
        var frozenWindows: [CompetitionFrozenParticipantWindow] = []
        var sequence: Int64 = 4
        for participant in [profileID, creatorID] {
            var frozenDays: [CompetitionFrozenDay] = []
            for ordinal in 1...7 {
                let basisPoints = participant == profileID ? 10_000 : 9_000
                let wire = try RemoteScoreRevisionWireV1(
                    competitionID: competitionID,
                    participantID: participant,
                    dayOrdinal: ordinal,
                    moveMode: "activeEnergyKilocalories",
                    standMode: "standHours",
                    moveBasisPoints: basisPoints,
                    exerciseBasisPoints: basisPoints,
                    standBasisPoints: basisPoints,
                    availabilityReason: "available",
                    scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
                    clientRevision: Int64(ordinal)
                )
                let evaluatedAt = createdAt.addingTimeInterval(
                    TimeInterval(sequence * 60)
                )
                changes.append(
                    try CompetitionChange(
                        serverSequence: sequence,
                        kind: .scoreRevisionRecorded,
                        entityID: participant,
                        occurredAt: evaluatedAt,
                        payload: .score(
                            try CompetitionScoreChange(
                                participantProfileID: participant,
                                dayOrdinal: ordinal,
                                clientRevision: Int64(ordinal),
                                moveMode: wire.moveMode,
                                standMode: wire.standMode,
                                moveBasisPoints: wire.moveBasisPoints,
                                exerciseBasisPoints: wire.exerciseBasisPoints,
                                standBasisPoints: wire.standBasisPoints,
                                acceptedCentiPoints: wire
                                    .acceptedCentiPoints,
                                availabilityReason: wire
                                    .availabilityReason,
                                scoringPolicyIdentity: wire
                                    .scoringPolicyIdentity,
                                wireDigestVersion: 1,
                                wireContentSHA256: wire
                                    .wireContentSHA256,
                                serverSequence: sequence,
                                evaluatedAt: evaluatedAt
                            )
                        )
                    )
                )
                frozenDays.append(
                    try CompetitionFrozenDay(
                        ordinal: ordinal,
                        status: .points,
                        source: .acceptedRevision,
                        centiPoints: wire.acceptedCentiPoints,
                        reason: nil,
                        wireContentSHA256: wire.wireContentSHA256,
                        clientRevision: Int64(ordinal),
                        serverSequence: sequence,
                        scoringPolicyIdentity: wire
                            .scoringPolicyIdentity
                    )
                )
                sequence += 1
            }
            let commitment = try RemoteFinalizationWireV1.windowCommitment(
                competitionID: competitionID,
                participantID: participant,
                days: try frozenDays.map { day in
                    try RemoteFinalizationDayV1(
                        ordinal: day.ordinal,
                        status: .points,
                        source: .acceptedRevision,
                        points: day.centiPoints,
                        reason: nil,
                        wireContentSHA256: day.wireContentSHA256,
                        clientRevision: day.clientRevision,
                        serverSequence: day.serverSequence
                    )
                }
            )
            frozenWindows.append(
                try CompetitionFrozenParticipantWindow(
                    profileID: participant,
                    totalCentiPoints: participant == profileID
                        ? 210_000
                        : 189_000,
                    windowCommitmentSHA256: commitment,
                    days: frozenDays
                )
            )
        }
        let immutableHash = try RemoteFinalizationWireV1.resultHash(
            competitionID: competitionID,
            participantA: profileID,
            totalA: 210_000,
            commitmentA: frozenWindows[0].windowCommitmentSHA256,
            participantB: creatorID,
            totalB: 189_000,
            commitmentB: frozenWindows[1].windowCommitmentSHA256,
            outcome: "winner",
            winner: profileID,
            basis: "stable"
        )
        changes.append(
            try CompetitionChange(
                serverSequence: sequence,
                kind: .competitionResultConfirmed,
                entityID: competitionID,
                occurredAt: completedAt,
                payload: .result(
                    try CompetitionResultChange(
                        participantAProfileID: profileID,
                        participantBProfileID: creatorID,
                        participantATotalCentiPoints: 210_000,
                        participantBTotalCentiPoints: 189_000,
                        winnerProfileID: profileID,
                        outcome: .winner,
                        finalizationBasis: .stable,
                        completedAt: completedAt,
                        frozenWindow: try CompetitionFrozenWindow(
                            policy: RemoteScoringWireV1.policyIdentity,
                            participants: frozenWindows
                        ),
                        immutableHash: immutableHash,
                        serverSequence: sequence
                    )
                )
            )
        )
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: sequence,
            nextServerSequence: sequence,
            hasMore: false,
            changes: changes
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            now: { completedAt }
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(outcome.failures, [])
        let materialized = try XCTUnwrap(
            outcome.successfulCompetitions.first
        )
        XCTAssertEqual(
            materialized.journal.projection.sharedResult?.resultHash,
            immutableHash
        )
        guard case let .completed(completed) = materialized.journal
            .projection.competition.lifecycle
        else {
            return XCTFail("Expected server-confirmed completion")
        }
        XCTAssertEqual(completed.basis, .stableAcrossPostBoundaryReads)
        XCTAssertEqual(completed.snapshot.userPoints, 2_100)
        XCTAssertEqual(completed.snapshot.opponentPoints, 1_890)

        let archivedAt = completedAt.addingTimeInterval(86_400)
        let archivedDescriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            nextServerSequence: sequence + 2,
            lifecycle: .archived
        )
        let archiveChange = try CompetitionChange(
            serverSequence: sequence + 1,
            kind: .competitionLifecycleChanged,
            entityID: competitionID,
            occurredAt: archivedAt,
            payload: .lifecycle(
                try CompetitionLifecycleChange(
                    lifecycle: .archived,
                    timeZoneIdentifier: archivedDescriptor
                        .timeZoneIdentifier,
                    startDay: archivedDescriptor.startDay,
                    bestAvailableDeadline: archivedDescriptor
                        .bestAvailableDeadline,
                    scoringPolicyIdentity: archivedDescriptor
                        .scoringPolicyIdentity
                )
            )
        )
        let archivedPage = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: sequence + 1,
            nextServerSequence: sequence + 1,
            hasMore: false,
            changes: changes + [archiveChange]
        )
        let archivedRuntime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [archivedDescriptor] },
                fetchChanges: { _, _ in archivedPage }
            ),
            now: { archivedAt }
        )

        let archivedOutcome = await archivedRuntime.synchronizeAll()

        XCTAssertEqual(archivedOutcome.failures, [])
        guard case let .archived(archived) = archivedOutcome
            .successfulCompetitions.first?.journal.projection
            .competition.lifecycle
        else {
            return XCTFail("Expected server-confirmed archive")
        }
        XCTAssertEqual(archived.archivedAt, archivedAt)
        XCTAssertEqual(archived.completed.completedAt, completedAt)
    }

    func testCompleteOwnerWindowEnqueuesStableAttestationAndKeepsAckUntilFeed()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let outboxRoot = root.appendingPathComponent(
            "outbox",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: outboxRoot,
            withIntermediateDirectories: true
        )
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            faultInjector: .none,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            nextServerSequence: 18,
            lifecycle: .tallying
        )
        var changes = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        ).changes
        for (index, participantID) in [profileID, creatorID].enumerated() {
            for ordinal in 1...7 {
                let sequence = Int64(index * 7 + ordinal + 3)
                let wire = try RemoteScoreRevisionWireV1(
                    competitionID: competitionID,
                    participantID: participantID,
                    dayOrdinal: ordinal,
                    moveMode: "activeEnergyKilocalories",
                    standMode: "standHours",
                    moveBasisPoints: 10_000,
                    exerciseBasisPoints: 10_000,
                    standBasisPoints: 10_000,
                    availabilityReason: "available",
                    scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
                    clientRevision: Int64(ordinal)
                )
                let evaluatedAt = createdAt.addingTimeInterval(
                    TimeInterval(sequence * 60)
                )
                changes.append(
                    try CompetitionChange(
                        serverSequence: sequence,
                        kind: .scoreRevisionRecorded,
                        entityID: participantID,
                        occurredAt: evaluatedAt,
                        payload: .score(
                            try CompetitionScoreChange(
                                participantProfileID: participantID,
                                dayOrdinal: ordinal,
                                clientRevision: Int64(ordinal),
                                moveMode: wire.moveMode,
                                standMode: wire.standMode,
                                moveBasisPoints: wire.moveBasisPoints,
                                exerciseBasisPoints: wire.exerciseBasisPoints,
                                standBasisPoints: wire.standBasisPoints,
                                acceptedCentiPoints: wire.acceptedCentiPoints,
                                availabilityReason: wire.availabilityReason,
                                scoringPolicyIdentity: wire
                                    .scoringPolicyIdentity,
                                wireDigestVersion: 1,
                                wireContentSHA256: wire.wireContentSHA256,
                                serverSequence: sequence,
                                evaluatedAt: evaluatedAt
                            )
                        )
                    )
                )
            }
        }
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 17,
            nextServerSequence: 17,
            hasMore: false,
            changes: changes
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page },
                submitAttestation: { request in
                    await probe.recordAttestationRequest(request)
                    return try CompetitionAttestationReceipt(
                        disposition: .appended,
                        windowCommitmentSHA256: request
                            .windowCommitmentSHA256,
                        entityServerSequence: 18
                    )
                }
            ),
            outboxStore: outboxStore,
            now: {
                descriptor.bestAvailableDeadline!
                    .addingTimeInterval(-3_600)
            }
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(outcome.failures, [])
        let materialized = try XCTUnwrap(
            outcome.successfulCompetitions.first
        )
        let ledger = try XCTUnwrap(
            materialized.journal.projection.remoteScoreLedgers[profileID]
        )
        let requests = await probe.attestationRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(request.competitionID, competitionID)
        XCTAssertEqual(request.basis, .stable)
        XCTAssertEqual(request.acceptedRevisions, (1...7).map(Int64.init))
        XCTAssertEqual(
            request.windowCommitmentSHA256,
            try ledger.windowCommitment()
        )
        let outboxEntries = try await outboxStore.entries()
        XCTAssertEqual(outboxEntries.count, 1)
        XCTAssertEqual(outboxEntries.first?.payload, .finalWindowAttestation(request))
        guard case let .attestationAcknowledged(receipt, _)? =
            outboxEntries.first?.state
        else {
            return XCTFail("Expected durable attestation acknowledgment")
        }
        XCTAssertEqual(receipt.entityServerSequence, 18)
        XCTAssertNil(
            materialized.journal.projection
                .remoteWindowAttestations[profileID]
        )
        XCTAssertEqual(
            project([materialized], at: descriptor.bestAvailableDeadline!.addingTimeInterval(-3_600))
                .first?.tally?.attention,
            .awaitingStability
        )

        let attestedAt = try XCTUnwrap(descriptor.bestAvailableDeadline)
            .addingTimeInterval(-3_600)
        let updatedDescriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            nextServerSequence: 19,
            lifecycle: .tallying
        )
        let attestationChange = try CompetitionChange(
            serverSequence: 18,
            kind: .participantAttested,
            entityID: UUID(
                uuidString: "72000000-0000-4000-8000-000000000002"
            )!,
            occurredAt: attestedAt,
            payload: .participantAttestation(
                try CompetitionParticipantAttestationChange(
                    participantProfileID: profileID,
                    basis: .stable,
                    windowCommitmentSHA256: request
                        .windowCommitmentSHA256,
                    acceptedRevisions: request.acceptedRevisions,
                    attestationVersion: request.attestationVersion,
                    serverSequence: 18,
                    attestedAt: attestedAt
                )
            )
        )
        let pageWithAttestation = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 18,
            nextServerSequence: 18,
            hasMore: false,
            changes: changes + [attestationChange]
        )
        let relaunched = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [updatedDescriptor] },
                fetchChanges: { _, _ in pageWithAttestation }
            ),
            outboxStore: outboxStore,
            now: { attestedAt }
        )

        let reconciled = await relaunched.synchronizeAll()

        XCTAssertEqual(reconciled.failures, [])
        XCTAssertEqual(
            reconciled.successfulCompetitions.first?.journal.projection
                .remoteWindowAttestations[profileID]?
                .windowCommitment,
            request.windowCommitmentSHA256
        )
        XCTAssertEqual(
            project(reconciled.successfulCompetitions, at: attestedAt)
                .first?.tally?.attention,
            .awaitingOpponentCheck
        )
        let cleanedEntries = try await outboxStore.entries()
        XCTAssertEqual(cleanedEntries, [])
        let finalRequests = await probe.attestationRequests()
        XCTAssertEqual(finalRequests.count, 1)
    }

    func testIncompleteBestAvailableServerResultCompletesAfterDeadline()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            nextServerSequence: 6,
            lifecycle: .completed
        )
        let completedAt = try XCTUnwrap(descriptor.bestAvailableDeadline)
            .addingTimeInterval(3_600)
        var changes = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        ).changes
        let wire = try RemoteScoreRevisionWireV1(
            competitionID: competitionID,
            participantID: profileID,
            dayOrdinal: 1,
            moveMode: "activeEnergyKilocalories",
            standMode: "standHours",
            moveBasisPoints: 10_000,
            exerciseBasisPoints: 10_000,
            standBasisPoints: 10_000,
            availabilityReason: "available",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            clientRevision: 1
        )
        let ownerPoints = try XCTUnwrap(wire.acceptedCentiPoints)
        changes.append(
            try CompetitionChange(
                serverSequence: 4,
                kind: .scoreRevisionRecorded,
                entityID: profileID,
                occurredAt: completedAt.addingTimeInterval(-60),
                payload: .score(
                    try CompetitionScoreChange(
                        participantProfileID: profileID,
                        dayOrdinal: 1,
                        clientRevision: 1,
                        moveMode: wire.moveMode,
                        standMode: wire.standMode,
                        moveBasisPoints: wire.moveBasisPoints,
                        exerciseBasisPoints: wire.exerciseBasisPoints,
                        standBasisPoints: wire.standBasisPoints,
                        acceptedCentiPoints: wire.acceptedCentiPoints,
                        availabilityReason: wire.availabilityReason,
                        scoringPolicyIdentity: wire.scoringPolicyIdentity,
                        wireDigestVersion: 1,
                        wireContentSHA256: wire.wireContentSHA256,
                        serverSequence: 4,
                        evaluatedAt: completedAt.addingTimeInterval(-60)
                    )
                )
            )
        )
        let ownerDays = try (1...7).map {
            ordinal -> CompetitionFrozenDay in
            if ordinal == 1 {
                return try CompetitionFrozenDay(
                    ordinal: ordinal,
                    status: .points,
                    source: .acceptedRevision,
                    centiPoints: wire.acceptedCentiPoints,
                    reason: nil,
                    wireContentSHA256: wire.wireContentSHA256,
                    clientRevision: wire.clientRevision,
                    serverSequence: 4,
                    scoringPolicyIdentity: wire.scoringPolicyIdentity
                )
            }
            return try CompetitionFrozenDay(
                ordinal: ordinal,
                status: .unavailable,
                source: .deadlineMissing,
                centiPoints: nil,
                reason: "missing",
                wireContentSHA256: nil,
                clientRevision: nil,
                serverSequence: nil,
                scoringPolicyIdentity: nil
            )
        }
        let remoteDays = try (1...7).map {
            ordinal in
            try CompetitionFrozenDay(
                ordinal: ordinal,
                status: .unavailable,
                source: .deadlineMissing,
                centiPoints: nil,
                reason: "missing",
                wireContentSHA256: nil,
                clientRevision: nil,
                serverSequence: nil,
                scoringPolicyIdentity: nil
            )
        }
        let ownerCommitment = try RemoteFinalizationWireV1
            .windowCommitment(
                competitionID: competitionID,
                participantID: profileID,
                days: try ownerDays.map { try $0.domainValueForTest() }
            )
        let remoteCommitment = try RemoteFinalizationWireV1
            .windowCommitment(
                competitionID: competitionID,
                participantID: creatorID,
                days: try remoteDays.map { try $0.domainValueForTest() }
            )
        let ownerWindow = try CompetitionFrozenParticipantWindow(
            profileID: profileID,
            totalCentiPoints: ownerPoints,
            windowCommitmentSHA256: ownerCommitment,
            days: ownerDays
        )
        let remoteWindow = try CompetitionFrozenParticipantWindow(
            profileID: creatorID,
            totalCentiPoints: 0,
            windowCommitmentSHA256: remoteCommitment,
            days: remoteDays
        )
        let immutableHash = try RemoteFinalizationWireV1.resultHash(
            competitionID: competitionID,
            participantA: profileID,
            totalA: ownerPoints,
            commitmentA: ownerCommitment,
            participantB: creatorID,
            totalB: 0,
            commitmentB: remoteCommitment,
            outcome: "winner",
            winner: profileID,
            basis: "best_available"
        )
        changes.append(
            try CompetitionChange(
                serverSequence: 5,
                kind: .competitionResultConfirmed,
                entityID: competitionID,
                occurredAt: completedAt,
                payload: .result(
                    try CompetitionResultChange(
                        participantAProfileID: profileID,
                        participantBProfileID: creatorID,
                        participantATotalCentiPoints: ownerPoints,
                        participantBTotalCentiPoints: 0,
                        winnerProfileID: profileID,
                        outcome: .winner,
                        finalizationBasis: .bestAvailable,
                        completedAt: completedAt,
                        frozenWindow: try CompetitionFrozenWindow(
                            policy: RemoteScoringWireV1.policyIdentity,
                            participants: [ownerWindow, remoteWindow]
                        ),
                        immutableHash: immutableHash,
                        serverSequence: 5
                    )
                )
            )
        )
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 5,
            nextServerSequence: 5,
            hasMore: false,
            changes: changes
        )
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            now: { completedAt }
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(outcome.failures, [])
        let projection = try XCTUnwrap(
            outcome.successfulCompetitions.first?.journal.projection
        )
        XCTAssertEqual(projection.sharedResult?.resultHash, immutableHash)
        XCTAssertEqual(projection.sharedResult?.basis, .bestAvailable)
        guard case let .completed(completed) = projection
            .competition.lifecycle
        else {
            return XCTFail("Expected server-confirmed completion")
        }
        XCTAssertEqual(completed.basis, .bestAvailable)
        XCTAssertEqual(completed.snapshot.userPoints, 300)
        XCTAssertEqual(completed.snapshot.opponentPoints, 0)

        let scorelessRoot = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: scorelessRoot) }
        let scorelessRuntime = RemoteCompetitionRuntime(
            profileID: creatorID,
            store: makeStore(root: scorelessRoot),
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page }
            ),
            now: { completedAt }
        )

        let scorelessOutcome = await scorelessRuntime.synchronizeAll()

        XCTAssertEqual(scorelessOutcome.failures, [])
        let scorelessProjection = try XCTUnwrap(
            scorelessOutcome.successfulCompetitions.first?.journal.projection
        )
        XCTAssertEqual(scorelessProjection.sharedResult?.resultHash, immutableHash)
        XCTAssertNil(scorelessProjection.remoteScoreLedgers[creatorID])
        XCTAssertEqual(
            scorelessProjection.competition.remoteConfiguration?.owner.profileID,
            creatorID
        )
        guard case let .completed(scorelessCompleted) = scorelessProjection
            .competition.lifecycle
        else {
            return XCTFail("Expected completion for the scoreless participant")
        }
        XCTAssertEqual(scorelessCompleted.basis, .bestAvailable)
        XCTAssertEqual(scorelessCompleted.snapshot.userPoints, 0)
        XCTAssertEqual(scorelessCompleted.snapshot.opponentPoints, 300)
    }

    func testDeadlineWithMissingOwnerDayEnqueuesBestAvailableAttestation()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let outboxRoot = root.appendingPathComponent(
            "outbox",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: outboxRoot,
            withIntermediateDirectories: true
        )
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            faultInjector: .none,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            nextServerSequence: 10,
            lifecycle: .tallying
        )
        var changes = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        ).changes
        var finalizationDays: [RemoteFinalizationDayV1] = []
        for ordinal in 1...6 {
            let sequence = Int64(ordinal + 3)
            let wire = try RemoteScoreRevisionWireV1(
                competitionID: competitionID,
                participantID: profileID,
                dayOrdinal: ordinal,
                moveMode: "activeEnergyKilocalories",
                standMode: "standHours",
                moveBasisPoints: 10_000,
                exerciseBasisPoints: 10_000,
                standBasisPoints: 10_000,
                availabilityReason: "available",
                scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
                clientRevision: Int64(ordinal)
            )
            let evaluatedAt = createdAt.addingTimeInterval(
                TimeInterval(sequence * 60)
            )
            changes.append(
                try CompetitionChange(
                    serverSequence: sequence,
                    kind: .scoreRevisionRecorded,
                    entityID: profileID,
                    occurredAt: evaluatedAt,
                    payload: .score(
                        try CompetitionScoreChange(
                            participantProfileID: profileID,
                            dayOrdinal: ordinal,
                            clientRevision: Int64(ordinal),
                            moveMode: wire.moveMode,
                            standMode: wire.standMode,
                            moveBasisPoints: wire.moveBasisPoints,
                            exerciseBasisPoints: wire.exerciseBasisPoints,
                            standBasisPoints: wire.standBasisPoints,
                            acceptedCentiPoints: wire.acceptedCentiPoints,
                            availabilityReason: wire.availabilityReason,
                            scoringPolicyIdentity: wire
                                .scoringPolicyIdentity,
                            wireDigestVersion: 1,
                            wireContentSHA256: wire.wireContentSHA256,
                            serverSequence: sequence,
                            evaluatedAt: evaluatedAt
                        )
                    )
                )
            )
            finalizationDays.append(
                try RemoteFinalizationDayV1(
                    ordinal: ordinal,
                    status: .points,
                    source: .acceptedRevision,
                    points: wire.acceptedCentiPoints,
                    reason: nil,
                    wireContentSHA256: wire.wireContentSHA256,
                    clientRevision: Int64(ordinal),
                    serverSequence: sequence
                )
            )
        }
        finalizationDays.append(
            try RemoteFinalizationDayV1(
                ordinal: 7,
                status: .unavailable,
                source: .deadlineMissing,
                points: nil,
                reason: "missing",
                wireContentSHA256: nil,
                clientRevision: nil,
                serverSequence: nil
            )
        )
        let page = try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 9,
            nextServerSequence: 9,
            hasMore: false,
            changes: changes
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page },
                submitAttestation: { request in
                    await probe.recordAttestationRequest(request)
                    return try CompetitionAttestationReceipt(
                        disposition: .appended,
                        windowCommitmentSHA256: request
                            .windowCommitmentSHA256,
                        entityServerSequence: 10
                    )
                }
            ),
            outboxStore: outboxStore,
            now: { descriptor.bestAvailableDeadline! }
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(outcome.failures, [])
        let requests = await probe.attestationRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(request.basis, .bestAvailable)
        XCTAssertEqual(
            request.acceptedRevisions,
            [1, 2, 3, 4, 5, 6, 0]
        )
        XCTAssertEqual(
            request.windowCommitmentSHA256,
            try RemoteFinalizationWireV1.windowCommitment(
                competitionID: competitionID,
                participantID: profileID,
                days: finalizationDays
            )
        )
        let entries = try await outboxStore.entries()
        XCTAssertEqual(entries.count, 1)
        guard case .attestationAcknowledged? = entries.first?.state else {
            return XCTFail("Expected durable attestation acknowledgment")
        }
    }

    func testDeadlineWithNoOwnerRowsEnqueuesAllMissingAttestation()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeStore(root: root)
        let outboxRoot = root.appendingPathComponent(
            "outbox-all-missing",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: outboxRoot,
            withIntermediateDirectories: true
        )
        let outboxStore = JSONCompetitionOutboxStore(
            rootDirectory: outboxRoot,
            faultInjector: .none,
            fileProtection: JSONCompetitionEventStoreFileProtection { _, _ in }
        )
        let creatorID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let descriptor = try scheduledDescriptor(
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt,
            lifecycle: .tallying
        )
        let page = try scheduledHistoryPage(
            descriptor: descriptor,
            creatorID: creatorID,
            inviteeID: profileID,
            createdAt: createdAt
        )
        let probe = RemoteCompetitionRuntimeProbe()
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: store,
            remoteAPI: remoteAPI(
                listCompetitions: { [descriptor] },
                fetchChanges: { _, _ in page },
                submitAttestation: { request in
                    await probe.recordAttestationRequest(request)
                    return try CompetitionAttestationReceipt(
                        disposition: .appended,
                        windowCommitmentSHA256: request
                            .windowCommitmentSHA256,
                        entityServerSequence: 4
                    )
                }
            ),
            outboxStore: outboxStore,
            now: { descriptor.bestAvailableDeadline! }
        )

        let outcome = await runtime.synchronizeAll()

        XCTAssertEqual(outcome.failures, [])
        let requests = await probe.attestationRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(request.basis, .bestAvailable)
        XCTAssertEqual(request.acceptedRevisions, Array(repeating: 0, count: 7))
        let allMissingDays = try (1...7).map { ordinal in
            try RemoteFinalizationDayV1(
                ordinal: ordinal,
                status: .unavailable,
                source: .deadlineMissing,
                points: nil,
                reason: "missing",
                wireContentSHA256: nil,
                clientRevision: nil,
                serverSequence: nil
            )
        }
        XCTAssertEqual(
            request.windowCommitmentSHA256,
            try RemoteFinalizationWireV1.windowCommitment(
                competitionID: competitionID,
                participantID: profileID,
                days: allMissingDays
            )
        )
    }

    func testTwoIndependentClientsConvergeAfterOfflineAndDuplicateReconciliation()
        async throws
    {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let aliceID = profileID
        let bobID = UUID(
            uuidString: "72000000-0000-4000-8000-000000000001"
        )!
        let createdAt = Date(timeIntervalSince1970: 1_786_540_000)
        let server = try TwoClientCompetitionServer(
            competitionID: competitionID,
            creatorID: aliceID,
            inviteeID: bobID,
            createdAt: createdAt
        )
        let aliceRoot = root.appendingPathComponent(
            "alice",
            isDirectory: true
        )
        let bobRoot = root.appendingPathComponent("bob", isDirectory: true)
        for profileRoot in [aliceRoot, bobRoot] {
            try FileManager.default.createDirectory(
                at: profileRoot,
                withIntermediateDirectories: true
            )
            for child in ["events", "outbox", "cursors"] {
                try FileManager.default.createDirectory(
                    at: profileRoot.appendingPathComponent(
                        child,
                        isDirectory: true
                    ),
                    withIntermediateDirectories: true
                )
            }
        }
        let aliceStore = makeStore(
            root: aliceRoot.appendingPathComponent("events")
        )
        let bobStore = makeStore(
            root: bobRoot.appendingPathComponent("events")
        )
        let noProtection = JSONCompetitionEventStoreFileProtection {
            _, _ in
        }
        let aliceOutbox = JSONCompetitionOutboxStore(
            rootDirectory: aliceRoot.appendingPathComponent("outbox"),
            faultInjector: .none,
            fileProtection: noProtection
        )
        let bobOutbox = JSONCompetitionOutboxStore(
            rootDirectory: bobRoot.appendingPathComponent("outbox"),
            faultInjector: .none,
            fileProtection: noProtection
        )
        let aliceCache = JSONRemoteCompetitionCacheStore(
            rootDirectory: aliceRoot.appendingPathComponent("cursors"),
            fileProtection: noProtection
        )
        let bobCache = JSONRemoteCompetitionCacheStore(
            rootDirectory: bobRoot.appendingPathComponent("cursors"),
            fileProtection: noProtection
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
        let aliceSnapshot = ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .standHours,
            move: try ActivityRingReading(value: 420, goal: 600),
            exercise: try ActivityRingReading(value: 24, goal: 30),
            standOrRoll: try ActivityRingReading(value: 10, goal: 12),
            pauseState: .running
        )
        let bobSnapshot = ActivitySnapshot(
            moveMode: .activeEnergyKilocalories,
            standMode: .standHours,
            move: try ActivityRingReading(value: 600, goal: 600),
            exercise: try ActivityRingReading(value: 30, goal: 30),
            standOrRoll: try ActivityRingReading(value: 12, goal: 12),
            pauseState: .running
        )
        func environment(
            epochID: String,
            snapshot: ActivitySnapshot
        ) throws -> CompetitionEnvironmentClient {
            .accelerated(
                fixture: try ActivityFixture(
                    initialInstant: EnvironmentInstant(
                        wallDate: dayOneNoon,
                        monotonic: MonotonicInstant(
                            epochID: epochID,
                            nanoseconds: 1
                        )
                    ),
                    timeZoneIdentifier: calendar.timeZoneIdentifier,
                    initialDays: [
                        .snapshot(day: days[0], snapshot: snapshot),
                    ] + days.dropFirst().map { .missing(day: $0) },
                    changes: []
                )
            )
        }
        let aliceAPI = remoteAPI(
            listCompetitions: {
                try await server.listCompetitions(for: aliceID)
            },
            fetchChanges: { cursor, pageSize in
                try await server.fetchChanges(
                    for: aliceID,
                    cursor: cursor,
                    pageSize: pageSize
                )
            },
            appendScoreRevision: { request in
                try await server.appendScoreRevision(
                    for: aliceID,
                    request: request
                )
            }
        )
        let bobAPI = remoteAPI(
            listCompetitions: {
                try await server.listCompetitions(for: bobID)
            },
            fetchChanges: { cursor, pageSize in
                try await server.fetchChanges(
                    for: bobID,
                    cursor: cursor,
                    pageSize: pageSize
                )
            },
            appendScoreRevision: { request in
                try await server.appendScoreRevision(
                    for: bobID,
                    request: request
                )
            }
        )
        let aliceRuntime = RemoteCompetitionRuntime(
            profileID: aliceID,
            store: aliceStore,
            remoteAPI: aliceAPI,
            environment: try environment(
                epochID: "two-client-alice",
                snapshot: aliceSnapshot
            ),
            outboxStore: aliceOutbox,
            cacheStore: aliceCache,
            now: { dayOneNoon }
        )
        let bobRuntime = RemoteCompetitionRuntime(
            profileID: bobID,
            store: bobStore,
            remoteAPI: bobAPI,
            environment: try environment(
                epochID: "two-client-bob",
                snapshot: bobSnapshot
            ),
            outboxStore: bobOutbox,
            cacheStore: bobCache,
            now: { dayOneNoon }
        )

        let initialAlice = await aliceRuntime.synchronizeAll()
        let initialBob = await bobRuntime.synchronizeAll()
        XCTAssertEqual(initialAlice.failures, [])
        XCTAssertEqual(initialBob.failures, [])
        await server.setOnline(false, for: aliceID)
        let offlineAlice = await aliceRuntime.synchronizeAll()
        XCTAssertNotNil(offlineAlice.discoveryFailure)
        XCTAssertEqual(offlineAlice.successfulCompetitions.count, 1)
        await server.setOnline(true, for: aliceID)

        let convergedAlice = await aliceRuntime.synchronizeAll()
        let convergedBob = await bobRuntime.synchronizeAll()
        let duplicateAlice = await aliceRuntime.synchronizeAll()
        let duplicateBob = await bobRuntime.synchronizeAll()

        for outcome in [
            convergedAlice,
            convergedBob,
            duplicateAlice,
            duplicateBob,
        ] {
            XCTAssertNil(outcome.discoveryFailure)
            XCTAssertEqual(outcome.failures, [])
        }
        let aliceProjection = try XCTUnwrap(
            duplicateAlice.successfulCompetitions.first?.journal.projection
        )
        let bobProjection = try XCTUnwrap(
            duplicateBob.successfulCompetitions.first?.journal.projection
        )
        for participantID in [aliceID, bobID] {
            XCTAssertEqual(
                try aliceProjection.remoteScoreLedgers[participantID]?
                    .visibleEntry(forActiveDayOrdinal: 1),
                try bobProjection.remoteScoreLedgers[participantID]?
                    .visibleEntry(forActiveDayOrdinal: 1)
            )
        }
        XCTAssertEqual(
            try aliceProjection.remoteScoreLedgers[aliceID]?
                .visibleEntry(forActiveDayOrdinal: 1)?
                .acceptedCentiPoints,
            23_333
        )
        XCTAssertEqual(
            try aliceProjection.remoteScoreLedgers[bobID]?
                .visibleEntry(forActiveDayOrdinal: 1)?
                .acceptedCentiPoints,
            30_000
        )
        let appendedScoreCount = await server.appendedScoreCount()
        let aliceOutboxEntries = try await aliceOutbox.entries()
        let bobOutboxEntries = try await bobOutbox.entries()
        XCTAssertEqual(appendedScoreCount, 2)
        XCTAssertEqual(aliceOutboxEntries, [])
        XCTAssertEqual(bobOutboxEntries, [])
        await aliceRuntime.stop()
        await bobRuntime.stop()
    }

#if HEALTHCOMP_STAGING
    func testActivityObservationCountsCacheSaveFailure() async throws {
        struct Expected: Error {}
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheRoot = root.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: false)
        let cache = JSONRemoteCompetitionCacheStore(
            rootDirectory: cacheRoot,
            fileProtection: JSONCompetitionEventStoreFileProtection { url, _ in
                if url.pathExtension == "tmp" { throw Expected() }
            }
        )
        let initialCache = try await cache.load(profileID: profileID)
        XCTAssertEqual(initialCache, [])
        let runtime = RemoteCompetitionRuntime(
            profileID: profileID,
            store: makeStore(root: root.appendingPathComponent("events")),
            remoteAPI: remoteAPI(listCompetitions: { [] }),
            cacheStore: cache
        )
        let outcome = await observeActivity(runtime, expecting: [.reconciliationFailed: 1])
        XCTAssertEqual(outcome.discoveryFailure, .storageUnavailable)
    }

    private func observeActivity(
        _ runtime: RemoteCompetitionRuntime,
        expecting counts: [StagingScoringOperatorControls.ActivityEvent: Int]
    ) async -> RemoteCompetitionRuntimeOutcome {
        let observation = StagingScoringOperatorControls()
        observation.bind(StagingScoringCaptureOwner())
        XCTAssertTrue(observation.requestActivityObservation())
        let outcome = await observation.observeActivity { await runtime.synchronizeAll() }
        XCTAssertEqual(observation.activityDisplayState(), .complete(.init(counts: counts)))
        return outcome
    }
#endif

    private func remoteAPI(
        listCompetitions: @escaping @Sendable () async throws ->
            [CompetitionDescriptor],
        competitionExists: @escaping @Sendable (UUID) async throws -> Bool = { _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        fetchChanges: @escaping @Sendable (
            CompetitionSynchronizationCursor,
            Int
        ) async throws -> CompetitionChangePage = { _, _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        appendScoreRevision: @escaping @Sendable (
            CompetitionScoreRevisionRequest
        ) async throws -> CompetitionScoreRevisionResponse = { _ in
            throw CompetitionRemoteFailure.operationFailed
        },
        submitAttestation: @escaping @Sendable (
            CompetitionAttestationRequest
        ) async throws -> CompetitionAttestationReceipt = { _ in
            throw CompetitionRemoteFailure.operationFailed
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
            competitionExists: competitionExists,
            createInvite: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            claimInvite: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            appendScoreRevision: appendScoreRevision,
            submitAttestation: submitAttestation,
            fetchChanges: fetchChanges,
            registerInstallation: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            removeInstallation: { _ in
                throw CompetitionRemoteFailure.operationFailed
            },
            requestAccountDeletion: {
                throw CompetitionRemoteFailure.operationFailed
            }
        )
    }

    private func pendingDescriptor(
        creatorProfileID: UUID,
        expiresAt: Date
    ) throws -> CompetitionDescriptor {
        try CompetitionDescriptor(
            competitionID: competitionID,
            creatorProfileID: creatorProfileID,
            timeZoneIdentifier: nil,
            startDay: nil,
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: .pending,
            invitationExpiresAt: expiresAt,
            bestAvailableDeadline: nil,
            rematchParentID: nil,
            nextServerSequence: 2,
            participants: [
                try CompetitionParticipantDescriptor(
                    profileID: creatorProfileID,
                    role: .creator,
                    state: .accepted,
                    profile: try CompetitionProfilePresentation(
                        id: creatorProfileID,
                        displayName: "Beta Alice"
                    )
                ),
            ]
        )
    }

    private func scheduledDescriptor(
        creatorID: UUID,
        inviteeID: UUID,
        createdAt: Date,
        nextServerSequence: Int64 = 4,
        lifecycle: CompetitionRemoteLifecycle = .scheduled
    ) throws -> CompetitionDescriptor {
        try CompetitionDescriptor(
            competitionID: competitionID,
            creatorProfileID: creatorID,
            timeZoneIdentifier: "America/Los_Angeles",
            startDay: "2026-08-13",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: lifecycle,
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

    private func participantAddedChange(
        sequence: Int64,
        profileID: UUID,
        role: CompetitionParticipantRole,
        occurredAt: Date
    ) throws -> CompetitionChange {
        try CompetitionChange(
            serverSequence: sequence,
            kind: .participantAdded,
            entityID: profileID,
            occurredAt: occurredAt,
            payload: .participant(
                try CompetitionParticipantChange(
                    profileID: profileID,
                    role: role,
                    state: .accepted
                )
            )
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
            competitionID: competitionID,
            afterServerSequence: 0,
            snapshotServerSequence: 3,
            nextServerSequence: 3,
            hasMore: false,
            changes: [
                try participantAddedChange(
                    sequence: 1,
                    profileID: creatorID,
                    role: .creator,
                    occurredAt: createdAt
                ),
                try participantAddedChange(
                    sequence: 2,
                    profileID: inviteeID,
                    role: .invitee,
                    occurredAt: acceptedAt
                ),
                try CompetitionChange(
                    serverSequence: 3,
                    kind: .competitionLifecycleChanged,
                    entityID: competitionID,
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

    private func makeTemporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        return root
    }

    private func makeStore(root: URL) -> JSONCompetitionEventStore {
        JSONCompetitionEventStore(
            rootDirectory: root,
            faultInjector: .none,
            fileProtection: JSONCompetitionEventStoreFileProtection {
                _, _ in
            }
        )
    }

    private struct OwnerActivityHarness {
        let root: URL
        let server: TwoClientCompetitionServer
        let creatorID: UUID
        let competitionID: UUID
        let calendar: CompetitionCalendar
        let days: [CompetitionDay]
        let dayOneNoon: Date

        static func snapshot(move: Double) throws -> ActivitySnapshot {
            ActivitySnapshot(
                moveMode: .activeEnergyKilocalories,
                standMode: .standHours,
                move: try ActivityRingReading(value: move, goal: 600),
                exercise: try ActivityRingReading(value: 24, goal: 30),
                standOrRoll: try ActivityRingReading(value: 10, goal: 12),
                pauseState: .running
            )
        }

        func snapshot(move: Double) throws -> ActivitySnapshot {
            try Self.snapshot(move: move)
        }

        func append(
            for participantID: UUID,
            ordinal: Int,
            revision: Int64,
            at evaluatedAt: Date,
            reason: String = "available",
            rings: (Int, Int, Int) = (9_000, 8_500, 8_000)
        ) async throws {
            let available = reason == "available"
            let wire = try RemoteScoreRevisionWireV1(
                competitionID: competitionID,
                participantID: participantID,
                dayOrdinal: ordinal,
                moveMode: "activeEnergyKilocalories",
                standMode: available ? "standHours" : "unknown",
                moveBasisPoints: available ? rings.0 : nil,
                exerciseBasisPoints: available ? rings.1 : nil,
                standBasisPoints: available ? rings.2 : nil,
                availabilityReason: reason,
                scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
                clientRevision: revision
            )
            _ = try await server.appendScoreRevision(
                for: participantID,
                request: CompetitionScoreRevisionRequest(
                    competitionID: competitionID,
                    semanticEventID: UUID(),
                    dayOrdinal: ordinal,
                    clientRevision: revision,
                    evaluatedAt: evaluatedAt,
                    moveMode: wire.moveMode,
                    standMode: wire.standMode,
                    moveBasisPoints: wire.moveBasisPoints,
                    exerciseBasisPoints: wire.exerciseBasisPoints,
                    standBasisPoints: wire.standBasisPoints,
                    availabilityReason: wire.availabilityReason,
                    scoringPolicyIdentity: wire.scoringPolicyIdentity,
                    wireContentSHA256: wire.wireContentSHA256
                )
            )
        }
    }

    private func ownerActivityHarness() throws -> OwnerActivityHarness {
        let root = try makeTemporaryDirectory()
        for child in ["events", "outbox", "cursors"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(child),
                withIntermediateDirectories: false
            )
        }
        let creatorID = UUID(uuidString: "72000000-0000-4000-8000-000000000001")!
        let calendar = try CompetitionCalendar(timeZoneIdentifier: "America/Los_Angeles")
        let startDay = try CompetitionDay(
            era: 1, year: 2026, month: 8, day: 13,
            timeZoneIdentifier: calendar.timeZoneIdentifier
        )
        return OwnerActivityHarness(
            root: root,
            server: try TwoClientCompetitionServer(
                competitionID: competitionID,
                creatorID: creatorID,
                inviteeID: profileID,
                createdAt: Date(timeIntervalSince1970: 1_786_540_000)
            ),
            creatorID: creatorID,
            competitionID: competitionID,
            calendar: calendar,
            days: try calendar.sevenDayWindow(startingOn: startDay),
            dayOneNoon: try calendar.startOfDay(startDay).addingTimeInterval(12 * 60 * 60)
        )
    }

    private func ownerRuntime(
        _ harness: OwnerActivityHarness,
        at date: Date,
        snapshots: [Int: ActivitySnapshot]?,
        acceptsAppend: @escaping @Sendable (CompetitionScoreRevisionRequest) -> Bool = { _ in true },
        failure: CompetitionRemoteFailure = .retryableTransport,
        readFailure: CompetitionActivitySourceError? = nil,
        offline: Bool = false,
        uploader: AppAttestClient? = nil,
        beforeList: @escaping @Sendable () async -> Void = {},
        beforeAppend: @escaping @Sendable (CompetitionScoreRevisionRequest) async -> Void = { _ in },
        afterList: @escaping @Sendable () async -> Void = {}
    ) -> RemoteCompetitionRuntime {
        let noProtection = JSONCompetitionEventStoreFileProtection { _, _ in }
        let server = harness.server
        let ownerID = profileID
        let api = remoteAPI(
            listCompetitions: {
                if offline { throw CompetitionRemoteFailure.retryableTransport }
                await beforeList()
                let listed = try await server.listCompetitions(for: ownerID)
                await afterList()
                return listed
            },
            fetchChanges: { cursor, pageSize in
                try await server.fetchChanges(for: ownerID, cursor: cursor, pageSize: pageSize)
            },
            appendScoreRevision: { request in
                if let uploader { return try await uploader.appendScoreRevision(request) }
                await beforeAppend(request)
                guard acceptsAppend(request) else { throw failure }
                return try await server.appendScoreRevision(for: ownerID, request: request)
            }
        )
        let environment = snapshots.map { snapshots in
            CompetitionEnvironmentClient.accelerated(source: FixtureActivitySource(
                fixture: try! ActivityFixture(
                    initialInstant: EnvironmentInstant(
                        wallDate: date,
                        monotonic: MonotonicInstant(epochID: "owner-activity", nanoseconds: 1)
                    ),
                    timeZoneIdentifier: harness.calendar.timeZoneIdentifier,
                    initialDays: harness.days.enumerated().map { offset, day in
                        snapshots[offset + 1].map { .snapshot(day: day, snapshot: $0) }
                            ?? .missing(day: day)
                    },
                    initialReadState: readFailure.map(FixtureActivityReadState.failure) ?? .available,
                    changes: []
                )
            ))
        }
        return RemoteCompetitionRuntime(
            profileID: ownerID,
            store: makeStore(root: harness.root.appendingPathComponent("events")),
            remoteAPI: api,
            environment: environment,
            outboxStore: snapshots == nil ? nil : JSONCompetitionOutboxStore(
                rootDirectory: harness.root.appendingPathComponent("outbox"),
                fileProtection: noProtection
            ),
            cacheStore: JSONRemoteCompetitionCacheStore(
                rootDirectory: harness.root.appendingPathComponent("cursors"),
                fileProtection: noProtection
            ),
            now: { date }
        )
    }

    private func project(
        _ materializations: [RemoteCompetitionMaterialization],
        at date: Date,
        viewer: UUID? = nil
    ) -> [CompetitionPresentation] {
        RemoteCompetitionProjector.dashboard(
            materializations: materializations,
            profile: AuthenticatedProfile(id: viewer ?? profileID, displayName: "Beta Bob"),
            context: CompetitionEnvironmentContext(
                instant: EnvironmentInstant(
                    wallDate: date,
                    monotonic: MonotonicInstant(epochID: "projector", nanoseconds: 1)
                ),
                timeZoneIdentifier: "America/Los_Angeles"
            ),
            issues: []
        ).competitions
    }

    private let profileID = UUID(
        uuidString: "71000000-0000-4000-8000-000000000001"
    )!
    private let competitionID = UUID(
        uuidString: "73000000-0000-4000-8000-000000000001"
    )!
}

private actor RemoteCompetitionRuntimeProbe {
    struct FetchObservation: Equatable, Sendable {
        let cursor: CompetitionSynchronizationCursor
        let pageSize: Int
    }

    private var listCalls = 0
    private var fetches: [FetchObservation] = []
    private var submittedScoreRequests: [CompetitionScoreRevisionRequest] = []
    private var submittedAttestationRequests:
        [CompetitionAttestationRequest] = []
    private var scoreRequestWaiters: [
        (count: Int, continuation: CheckedContinuation<Void, Never>)
    ] = []

    func recordListCall() {
        listCalls += 1
    }

    func listCallCount() -> Int {
        listCalls
    }

    func recordFetch(
        cursor: CompetitionSynchronizationCursor,
        pageSize: Int
    ) {
        fetches.append(FetchObservation(cursor: cursor, pageSize: pageSize))
    }

    func fetchObservations() -> [FetchObservation] {
        fetches
    }

    func recordScoreRequest(_ request: CompetitionScoreRevisionRequest) {
        submittedScoreRequests.append(request)
        let ready = scoreRequestWaiters.filter {
            submittedScoreRequests.count >= $0.count
        }
        scoreRequestWaiters.removeAll {
            submittedScoreRequests.count >= $0.count
        }
        ready.forEach { $0.continuation.resume() }
    }

    func scoreRequests() -> [CompetitionScoreRevisionRequest] {
        submittedScoreRequests
    }

    func waitForScoreRequestCount(_ count: Int) async {
        guard submittedScoreRequests.count < count else { return }
        await withCheckedContinuation { continuation in
            scoreRequestWaiters.append((count, continuation))
        }
    }

    func recordAttestationRequest(
        _ request: CompetitionAttestationRequest
    ) {
        submittedAttestationRequests.append(request)
    }

    func attestationRequests() -> [CompetitionAttestationRequest] {
        submittedAttestationRequests
    }
}

private actor SuspendedScoreSubmissionProbe {
    private var started = false
    private var released = false
    private var startWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func waitUntilStarted() async {
        guard !started else { return }
        await withCheckedContinuation { startWaiter = $0 }
    }

    func suspendUntilReleased() async {
        started = true
        startWaiter?.resume()
        startWaiter = nil
        guard !released else { return }
        await withCheckedContinuation { releaseWaiter = $0 }
    }

    func release() {
        released = true
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

private final class RemoteNotificationReplanProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var lifecycles: [CompetitionNotificationLifecycle] = []

    func record(_ lifecycle: CompetitionNotificationLifecycle) {
        lock.withLock { lifecycles.append(lifecycle) }
    }

    func values() -> [CompetitionNotificationLifecycle] {
        lock.withLock { lifecycles }
    }
}

private actor RemoteNotificationConflictStore: CompetitionEventStore {
    private let base: JSONCompetitionEventStore
    private let declinedAt: Date
    private var didInjectConflict = false

    init(base: JSONCompetitionEventStore, declinedAt: Date) {
        self.base = base
        self.declinedAt = declinedAt
    }

    func ids() async throws -> [CompetitionID] {
        try await base.ids()
    }

    func load(_ id: CompetitionID) async throws -> LoadedCompetitionJournal? {
        try await base.load(id)
    }

    func create(
        _ genesis: CompetitionGenesis
    ) async throws -> CompetitionEventStoreCreateResult {
        try await base.create(genesis)
    }

    func append(
        _ events: [CompetitionDomainEvent],
        to id: CompetitionID,
        expectedCursor: CompetitionJournalCursor
    ) async throws -> CompetitionJournalAppendResult {
        if !didInjectConflict,
           events.contains(where: {
               if case .notificationEmissionRecorded = $0 { return true }
               return false
           }) {
            didInjectConflict = true
            guard let loaded = try await base.load(id) else {
                throw CompetitionEventStoreError.identityNotFound
            }
            let decline = try CompetitionEngine().decline(
                loaded.projection.competition,
                at: declinedAt
            )
            _ = try await base.append(
                [.lifecycle(decline)],
                to: id,
                expectedCursor: expectedCursor
            )
        }
        return try await base.append(
            events,
            to: id,
            expectedCursor: expectedCursor
        )
    }

    func delete(
        _ id: CompetitionID,
        expectedCursor: CompetitionJournalCursor
    ) async throws {
        try await base.delete(id, expectedCursor: expectedCursor)
    }
}

private actor TwoClientCompetitionServer {
    private struct AcceptedScore: Sendable {
        let request: CompetitionScoreRevisionRequest
        let participantID: UUID
        let serverSequence: Int64
        let acceptedCentiPoints: Int?
    }

    private let competitionID: UUID
    private let creatorID: UUID
    private let inviteeID: UUID
    private let createdAt: Date
    private let invitationExpiresAt: Date
    private let bestAvailableDeadline: Date
    private var changes: [CompetitionChange]
    private var onlineByProfile: [UUID: Bool]
    private var acceptedBySemanticID: [UUID: AcceptedScore] = [:]

    init(
        competitionID: UUID,
        creatorID: UUID,
        inviteeID: UUID,
        createdAt: Date
    ) throws {
        self.competitionID = competitionID
        self.creatorID = creatorID
        self.inviteeID = inviteeID
        self.createdAt = createdAt
        self.invitationExpiresAt = createdAt.addingTimeInterval(48 * 60 * 60)
        self.bestAvailableDeadline = Date(
            timeIntervalSince1970: 1_787_299_200
        )
        self.onlineByProfile = [creatorID: true, inviteeID: true]
        self.changes = [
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
                occurredAt: createdAt.addingTimeInterval(3_600),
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
                entityID: competitionID,
                occurredAt: createdAt.addingTimeInterval(3_600),
                payload: .lifecycle(
                    try CompetitionLifecycleChange(
                        lifecycle: .scheduled,
                        timeZoneIdentifier: "America/Los_Angeles",
                        startDay: "2026-08-13",
                        bestAvailableDeadline: Date(
                            timeIntervalSince1970: 1_787_299_200
                        ),
                        scoringPolicyIdentity: RemoteScoringWireV1
                            .policyIdentity
                    )
                )
            ),
        ]
    }

    func setOnline(_ isOnline: Bool, for profileID: UUID) {
        onlineByProfile[profileID] = isOnline
    }

    func listCompetitions(
        for profileID: UUID
    ) throws -> [CompetitionDescriptor] {
        try requireOnlineAndParticipant(profileID)
        return [try descriptor()]
    }

    func fetchChanges(
        for profileID: UUID,
        cursor: CompetitionSynchronizationCursor,
        pageSize: Int
    ) throws -> CompetitionChangePage {
        try requireOnlineAndParticipant(profileID)
        guard cursor.competitionID == competitionID,
              (1...200).contains(pageSize)
        else {
            throw CompetitionRemoteFailure.serverContractMismatch
        }
        let snapshot = changes.last?.serverSequence ?? 0
        let available = changes.filter {
            $0.serverSequence > cursor.lastSeenServerSequence
        }
        let pageChanges = Array(available.prefix(pageSize))
        let next = pageChanges.last?.serverSequence
            ?? cursor.lastSeenServerSequence
        return try CompetitionChangePage(
            competitionID: competitionID,
            afterServerSequence: cursor.lastSeenServerSequence,
            snapshotServerSequence: snapshot,
            nextServerSequence: next,
            hasMore: next < snapshot,
            changes: pageChanges
        )
    }

    func appendScoreRevision(
        for profileID: UUID,
        request: CompetitionScoreRevisionRequest
    ) throws -> CompetitionScoreRevisionResponse {
        try requireOnlineAndParticipant(profileID)
        guard request.competitionID == competitionID else {
            throw CompetitionRemoteFailure.serverContractMismatch
        }
        if let existing = acceptedBySemanticID[request.semanticEventID] {
            guard existing.request == request,
                  existing.participantID == profileID
            else {
                throw CompetitionRemoteFailure.divergentDuplicate
            }
            return try CompetitionScoreRevisionResponse(
                disposition: .duplicate,
                rejectionCode: nil,
                acceptedCentiPoints: existing.acceptedCentiPoints,
                wireContentSHA256: request.wireContentSHA256,
                acceptedServerSequence: existing.serverSequence,
                competitionCursor: changes.last?.serverSequence ?? 0
            )
        }
        guard !acceptedBySemanticID.values.contains(where: {
            $0.participantID == profileID
                && $0.request.clientRevision == request.clientRevision
        }) else {
            throw CompetitionRemoteFailure.divergentDuplicate
        }
        guard !acceptedBySemanticID.values.contains(where: {
            $0.participantID == profileID
                && $0.request.clientRevision > request.clientRevision
        }) else {
            throw CompetitionRemoteFailure.staleRevision
        }
        let acceptedCentiPoints: Int?
        if request.availabilityReason == "available" {
            acceptedCentiPoints = min(
                request.moveBasisPoints!
                    + request.exerciseBasisPoints!
                    + request.standBasisPoints!,
                60_000
            )
        } else {
            acceptedCentiPoints = nil
        }
        let serverSequence = (changes.last?.serverSequence ?? 0) + 1
        let score = try CompetitionScoreChange(
            participantProfileID: profileID,
            dayOrdinal: request.dayOrdinal,
            clientRevision: request.clientRevision,
            moveMode: request.moveMode,
            standMode: request.standMode,
            moveBasisPoints: request.moveBasisPoints,
            exerciseBasisPoints: request.exerciseBasisPoints,
            standBasisPoints: request.standBasisPoints,
            acceptedCentiPoints: acceptedCentiPoints,
            availabilityReason: request.availabilityReason,
            scoringPolicyIdentity: request.scoringPolicyIdentity,
            wireDigestVersion: 1,
            wireContentSHA256: request.wireContentSHA256,
            serverSequence: serverSequence,
            evaluatedAt: request.evaluatedAt
        )
        changes.append(
            try CompetitionChange(
                serverSequence: serverSequence,
                kind: .scoreRevisionRecorded,
                entityID: profileID,
                occurredAt: request.evaluatedAt,
                payload: .score(score)
            )
        )
        acceptedBySemanticID[request.semanticEventID] = AcceptedScore(
            request: request,
            participantID: profileID,
            serverSequence: serverSequence,
            acceptedCentiPoints: acceptedCentiPoints
        )
        return try CompetitionScoreRevisionResponse(
            disposition: .appended,
            rejectionCode: nil,
            acceptedCentiPoints: acceptedCentiPoints,
            wireContentSHA256: request.wireContentSHA256,
            acceptedServerSequence: serverSequence,
            competitionCursor: serverSequence
        )
    }

    func appendedScoreCount() -> Int {
        acceptedBySemanticID.count
    }

    func appendAttestation(
        for profileID: UUID,
        acceptedRevisions: [Int64],
        windowCommitmentSHA256: String,
        at attestedAt: Date
    ) throws {
        let serverSequence = (changes.last?.serverSequence ?? 0) + 1
        changes.append(
            try CompetitionChange(
                serverSequence: serverSequence,
                kind: .participantAttested,
                entityID: UUID(),
                occurredAt: attestedAt,
                payload: .participantAttestation(
                    try CompetitionParticipantAttestationChange(
                        participantProfileID: profileID,
                        basis: .stable,
                        windowCommitmentSHA256: windowCommitmentSHA256,
                        acceptedRevisions: acceptedRevisions,
                        attestationVersion: 1,
                        serverSequence: serverSequence,
                        attestedAt: attestedAt
                    )
                )
            )
        )
    }

    private func descriptor() throws -> CompetitionDescriptor {
        try CompetitionDescriptor(
            competitionID: competitionID,
            creatorProfileID: creatorID,
            timeZoneIdentifier: "America/Los_Angeles",
            startDay: "2026-08-13",
            scoringPolicyIdentity: RemoteScoringWireV1.policyIdentity,
            lifecycle: .active,
            invitationExpiresAt: invitationExpiresAt,
            bestAvailableDeadline: bestAvailableDeadline,
            rematchParentID: nil,
            nextServerSequence: (changes.last?.serverSequence ?? 0) + 1,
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

    private func requireOnlineAndParticipant(_ profileID: UUID) throws {
        guard profileID == creatorID || profileID == inviteeID else {
            throw CompetitionRemoteFailure.forbidden
        }
        guard onlineByProfile[profileID] == true else {
            throw CompetitionRemoteFailure.retryableTransport
        }
    }
}

private extension CompetitionFrozenDay {
    func domainValueForTest() throws -> RemoteFinalizationDayV1 {
        try RemoteFinalizationDayV1(
            ordinal: ordinal,
            status: status == .points ? .points : .unavailable,
            source: source == .acceptedRevision
                ? .acceptedRevision
                : .deadlineMissing,
            points: centiPoints,
            reason: reason,
            wireContentSHA256: wireContentSHA256,
            clientRevision: clientRevision,
            serverSequence: serverSequence
        )
    }
}
