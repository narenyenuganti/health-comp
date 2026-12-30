import CompetitionCore
import Dependencies
import Foundation
import OSLog

extension CompetitionClient {
    static func live(
        provider: SupabaseClientProvider,
        installationEnvironment: CompetitionInstallationEnvironment? = try?
            .configured()
    ) -> Self {
        let remoteAPI = SupabaseCompetitionRemoteAPI.live(provider: provider)
        let pushRegistrationClient: CompetitionPushRegistrationClient? =
            installationEnvironment == nil ? nil : .liveValue
        var notificationClient = CompetitionNotificationClient.liveValue
        let postNow = notificationClient.postNow
        notificationClient.postNow = { request in
            var request = request
            request.recipientUserID = provider.signedInUserID()
            try await postNow(request)
        }
        return remote(
            remoteAPI: remoteAPI,
            environment: .production(),
            realtimeClient: .supabase(provider: provider),
            notificationClient: notificationClient,
            pushRegistrationClient: pushRegistrationClient,
            installationEnvironment: installationEnvironment,
            appAttestServiceFactory: { DeviceCheckAppAttestClient() },
            notificationPreferencesFactory: { _ in
                var preferences = CompetitionNotificationPreferencesClient.remote(remoteAPI: remoteAPI)
                preferences.switchedOff = { CompetitionNotificationChoice.switchedOff() }
                return preferences
            },
            observerDeliveryReceiptFactory: { _ in .processLifetime() },
            widgetSnapshots: .liveValue,
            liveActivities: CompetitionLiveActivities(client: .live),
            switchedOffNotificationChoices: { CompetitionNotificationChoice.switchedOff() }
        )
    }

    static func remote(
        remoteAPI: CompetitionRemoteAPI,
        environment: CompetitionEnvironmentClient,
        realtimeClient: CompetitionRealtimeClient = .inert,
        notificationClient: CompetitionNotificationClient? = nil,
        pushRegistrationClient: CompetitionPushRegistrationClient? = nil,
        installationEnvironment: CompetitionInstallationEnvironment? = nil,
        appAttestServiceFactory: (@Sendable () ->
            any AppAttestServiceProtocol)? = nil,
        notificationPreferencesFactory: @escaping @Sendable (
            AuthenticatedProfileStoragePaths
        ) -> CompetitionNotificationPreferencesClient = { _ in
            .constant(mutedOpponentIdentities: [])
        },
        observerDeliveryReceiptFactory: @escaping @Sendable (
            AuthenticatedProfileStoragePaths
        ) -> HealthKitObserverDeliveryReceiptClient = { _ in
            .discarding
        },
        widgetSnapshots: CompetitionWidgetSnapshotClient = .noop,
        liveActivities: CompetitionLiveActivities? = nil,
        switchedOffNotificationChoices: @escaping @Sendable () -> Set<CompetitionNotificationChoice> = { [] },
        refreshTiming: CompetitionRefreshTiming = CompetitionRefreshTiming(),
        lifecycleInvalidationObserver: @escaping @Sendable () -> Void = {}
    ) -> Self {
        let router = RemoteCompetitionPublicationRouter()
        let lifecycle = RemoteCompetitionClientLifecycle(
            didInvalidateMounts: lifecycleInvalidationObserver
        )
        let coordinator = RemoteCompetitionClientCoordinator(
            remoteAPI: remoteAPI,
            environment: environment,
            realtimeClient: realtimeClient,
            notificationClient: notificationClient,
            pushRegistrationClient: pushRegistrationClient,
            installationEnvironment: installationEnvironment,
            appAttestServiceFactory: appAttestServiceFactory,
            notificationPreferencesFactory: notificationPreferencesFactory,
            observerDeliveryReceiptFactory: observerDeliveryReceiptFactory,
            router: router,
            widgetSnapshots: widgetSnapshots,
            liveActivities: liveActivities,
            refreshTiming: refreshTiming
        )
        var client = Self(
            start: {
                let stream = router.stream()
                Task { await coordinator.start() }
                return stream
            },
            updates: { router.stream() },
            reconcileAll: { trigger in
                await coordinator.reconcileAll(trigger: trigger)
            },
            accept: { id in
                await coordinator.respond(id) { try await $0.acceptChallenge($1) }
            },
            decline: { id in
                await coordinator.respond(id, inviteUnavailableIsDone: true) {
                    try await $0.declineChallenge($1)
                }
            },
            archive: { id in await coordinator.archive(id) },
            rematch: { id in await coordinator.unsupported(id) },
            reinvite: { await coordinator.unsupported(nil) },
            delete: { id in await coordinator.endPractice(id) },
            reconcileNotifications: {
                await coordinator.reconcileNotifications()
            },
            setAppIconBadgeCount: { count in
                await notificationClient?.setBadgeCount(count)
            },
            switchedOffNotificationChoices: switchedOffNotificationChoices,
            loadMutedOpponentIdentities: {
                try await coordinator.loadMutedOpponentIdentities()
            },
            setNotificationMuted: { identity, isMuted in
                try await coordinator.setNotificationMuted(
                    identity,
                    isMuted: isMuted
                )
            },
            loadNotificationAuthorizationState: {
                await coordinator.notificationAuthorizationState()
            },
            requestNotificationAuthorization: {
                await coordinator.requestNotificationAuthorization()
            },
            waitUntil: { date in try await environment.wait(until: date) },
            stop: {
                lifecycle.invalidateMounts()
                await coordinator.stop()
            },
            prepareForProfileTeardown: { requireRemoteRemoval in
                lifecycle.invalidateMounts()
                try await coordinator.prepareForProfileTeardown(
                    requireRemoteInstallationRemoval: requireRemoteRemoval
                )
            },
            mountAuthenticatedProfile: { profile, paths in
                let lease = lifecycle.issueMountLease()
                try await coordinator.mount(
                    profile: profile,
                    paths: paths,
                    lease: lease,
                    lifecycle: lifecycle
                )
            },
            createInvite: { request in
                try await coordinator.createInvite(request)
            },
            claimInvite: { request in
                try await coordinator.claimInvite(request)
            },
            resolveInviteRecipient: { profileID in
                try await coordinator.resolveInviteRecipient(profileID)
            },
            restoreInvite: { id in try await coordinator.restoreInvite(id) },
            cancel: { id in
                await coordinator.respond(id) { try await $0.cancelCompetition($1) }
            },
            block: { id in
                await coordinator.respond(id, changesFriends: true) {
                    try await $0.blockChallenger($1)
                }
            },
            loadBlockedProfiles: {
                try await coordinator.remote { try await $0.listBlockedProfiles() }
            },
            unblock: { profileID in
                try await coordinator.remote { try await $0.unblockProfile(profileID) }
            },
            getFriendSettings: {
                try await coordinator.read { try await $0.getFriendSettings() }
            },
            setUsername: { username in
                try await coordinator.remote { try await $0.setUsername(username) }
            },
            usernameAvailable: { username in
                try await coordinator.read { try await $0.usernameAvailable(username) }
            },
            updateFriendSettings: { showInSearch, challengePolicy in
                try await coordinator.remote {
                    try await $0.updateFriendSettings(showInSearch, challengePolicy)
                }
            },
            getCareerSummary: { profileID in
                try await coordinator.read { try await $0.getCareerSummary(profileID) }
            },
            getCareerSharing: {
                try await coordinator.read { try await $0.getCareerSharing() }
            },
            setCareerSharing: { enabled in
                try await coordinator.remote { try await $0.setCareerSharing(enabled) }
            },
            listFriends: {
                try await coordinator.read { try await $0.listFriends() }
            },
            searchPeople: { query in
                try await coordinator.read { try await $0.searchPeople(query) }
            },
            sendFriendRequest: { profileID in
                try await coordinator.remote { try await $0.sendFriendRequest(profileID) }
            },
            respondToFriendRequest: { profileID, accept in
                try await coordinator.remote {
                    try await $0.respondToFriendRequest(profileID, accept)
                }
            },
            removeFriend: { profileID in
                try await coordinator.remote { try await $0.removeFriend(profileID) }
            },
            blockProfile: { profileID in
                try await coordinator.remote { try await $0.blockProfile(profileID) }
            },
            reportProfile: { profileID in
                try await coordinator.remote { try await $0.reportProfile(profileID) }
            },
            previewInvite: { request in
                try await coordinator.previewInvite(request)
            },
            loadChallengeLinkCode: {
                try await coordinator.read { try await $0.loadChallengeLinkCode() }
            },
            resetChallengeLinkCode: {
                try await coordinator.remote { try await $0.resetChallengeLinkCode() }
            },
            resolveChallengeLink: { code in
                try await coordinator.read { try await $0.resolveChallengeLink(code) }
            },
            nudge: { id in
                try await coordinator.remote {
                    try await $0.nudgeCompetitionParticipant(id.rawValue)
                }
            },
            setReaction: { id, target, kind in
                try await coordinator.setReaction(id, target, kind)
            },
            startPractice: { await coordinator.startPractice($0) },
            loadProfilePhotos: { try await coordinator.loadProfilePhotos($0) },
            loadOwnProfilePhoto: { try await coordinator.loadOwnProfilePhoto() },
            profilePhotoData: { try await coordinator.profilePhotoData($0) },
            cachedProfilePhotoData: { await coordinator.cachedProfilePhotoData($0) },
            setProfilePhoto: { try await coordinator.setProfilePhoto($0) },
            removeProfilePhoto: { try await coordinator.removeProfilePhoto() },
            reportProfilePhoto: { try await coordinator.reportProfilePhoto($0) },
            isProfilePhotoReported: { await coordinator.isProfilePhotoReported($0) },
            groupMatchCommand: { try await coordinator.groupMatchCommand($0) }
        )
        client.readTodayActivity = { try await environment.readTodayActivity() }
        client.enableSleep = { id in try await coordinator.enableSleep(id) }
        client.setCompetitionMetrics = { id, metrics in
            try await coordinator.setCompetitionMetrics(id, metrics)
        }
        return client
    }
}

struct CompetitionRefreshTiming: Sendable {
    var retryDelay: Duration = .seconds(1)
    var foregroundInterval: TimeInterval = 30
}

private struct RemoteCompetitionMountLease: Equatable, Sendable {
    let generation: UInt64
}

private final class RemoteCompetitionClientLifecycle: @unchecked Sendable {
    private let lock = NSLock()
    private let didInvalidateMounts: @Sendable () -> Void
    private var generation: UInt64 = 0

    init(didInvalidateMounts: @escaping @Sendable () -> Void) {
        self.didInvalidateMounts = didInvalidateMounts
    }

    func issueMountLease() -> RemoteCompetitionMountLease {
        lock.withLock {
            generation &+= 1
            return RemoteCompetitionMountLease(generation: generation)
        }
    }

    func invalidateMounts() {
        lock.withLock { generation &+= 1 }
        didInvalidateMounts()
    }

    func isCurrent(_ lease: RemoteCompetitionMountLease) -> Bool {
        lock.withLock { lease.generation == generation }
    }
}

extension CompetitionClient: DependencyKey {
    static let liveValue = CompetitionClient.live(provider: .live())
}

extension RemoteCompetitionRuntimeFailure {
    var competitionClientIssue: LocalCompetitionClientIssue? {
        switch self {
        case .cancelled:
            nil
        case .storageUnavailable:
            .storageUnavailable
        case .discoveryUnavailable:
            .remoteUnavailable
        case .unauthenticated,
             .forbidden,
             .profileMismatch,
             .competitionNotMaterialized,
             .serverContractMismatch,
             .cursorRetryLimitExceeded:
            .remoteFailure
        }
    }
}

private final class RemoteCompetitionPublicationRouter: @unchecked Sendable {
    private let lock = NSLock()
    private var hub = LocalCompetitionPublicationHub()

    func stream() -> AsyncStream<CompetitionPublication> {
        lock.withLock { hub.stream() }
    }

    func activate(_ replacement: LocalCompetitionPublicationHub) {
        let prior = lock.withLock { () -> LocalCompetitionPublicationHub in
            let prior = hub
            hub = replacement
            return prior
        }
        prior.finish()
    }

    func finishCurrent() {
        lock.withLock { hub }.finish()
    }
}

private struct RemoteCompetitionStoppedTasks {
    let signal: Task<Void, Never>?
    let realtime: Task<Void, Never>?
    var reconcileDrain: Task<Void, Never>? = nil
    var groupSync: Task<Void, Never>? = nil

    func join() async {
        await signal?.value
        await realtime?.value
        await reconcileDrain?.value
        await groupSync?.value
    }
}

private struct RemoteCompetitionCompletedMount {
    let stoppedTasks: RemoteCompetitionStoppedTasks
    let profileID: UUID
    let ownershipLease: EnvironmentSignalOwnershipLease
    let ownershipScope: EnvironmentSignalOwnershipScope
    let runtimeGeneration: UInt64
    let ownsNewSignalScope: Bool
}

enum ProfileScopedAppAttestRemoteAPI {
    static func make(
        profileID: UUID,
        paths: AuthenticatedProfileStoragePaths,
        installationStore: CompetitionInstallationStateStore,
        remoteAPI: CompetitionRemoteAPI,
        service: any AppAttestServiceProtocol
    ) async throws -> CompetitionRemoteAPI {
        let installationState = try await installationStore.loadOrCreate()
        let appAttest = AppAttestClient.live(
            profileID: profileID,
            installationID: installationState.installationID,
            service: service,
            stateStore: AppAttestStateStore(
                profileID: profileID,
                directory: paths.appAttestDirectory
            ),
            issueChallenge: remoteAPI.issueAppAttestChallenge,
            submit: remoteAPI.submitAttestedScoreRevision
        )
        var wrapped = remoteAPI
        wrapped.appendScoreRevision = appAttest.appendScoreRevision
        return wrapped
    }
}

actor RemoteInviteRequestStore {
    private struct Entry: Codable {
        let request: CompetitionInviteCreationRequest
        let createdAt: Date
    }

    private struct Document: Codable {
        var version = 1
        var entries: [String: Entry]
    }

    static let retention: TimeInterval = 25 * 3_600

    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func save(
        _ request: CompetitionInviteCreationRequest,
        for id: CompetitionID,
        now: Date
    ) {
        var entries = load().filter {
            now.timeIntervalSince($0.value.createdAt) < Self.retention
        }
        let key = id.rawValue.uuidString.lowercased()
        entries[key] = Entry(
            request: request,
            createdAt: entries[key]?.createdAt ?? now
        )
        guard let data = try? JSONEncoder().encode(Document(entries: entries))
        else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(
            to: fileURL,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    func request(
        for id: CompetitionID,
        now: Date
    ) -> CompetitionInviteCreationRequest? {
        guard let entry = load()[id.rawValue.uuidString.lowercased()],
              now.timeIntervalSince(entry.createdAt) < Self.retention
        else { return nil }
        return entry.request
    }

    private func load() -> [String: Entry] {
        guard let data = try? Data(contentsOf: fileURL),
              let document = try? JSONDecoder().decode(Document.self, from: data),
              document.version == 1
        else { return [:] }
        return document.entries
    }
}

struct RemoteCompetitionLists: Codable, Equatable, Sendable {
    let matchIDs: Set<UUID>
    let challenges: CompetitionChallengeList
    let reactions: [CompetitionReactionRecord]
    let metrics: [CompetitionMetricsRecord]
    let sleep: [CompetitionSleepMatch]

    static func load(from fileURL: URL) -> Self? {
        (try? Data(contentsOf: fileURL)).flatMap {
            try? JSONDecoder().decode(Self.self, from: $0)
        }
    }

    func save(to fileURL: URL) {
        guard let data = try? JSONEncoder().encode(self),
              (try? data.write(
                  to: fileURL,
                  options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
              )) != nil
        else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var fileURL = fileURL
        try? fileURL.setResourceValues(values)
    }
}

private actor RemoteCompetitionClientCoordinator {
    private struct OperationWaiter {
        let id: UUID
        let continuation: CheckedContinuation<Bool, Never>
    }

    private struct PendingObserverDelivery {
        let signal: EnvironmentSignal
        let ownershipScope: EnvironmentSignalOwnershipScope
        var observedGeneration: UInt64?
        var receipt: HealthKitObserverDeliveryReceipt?
    }

    private struct TerminalTeardown {
        enum Stage {
            case quiescing
            case retired
        }

        let profileID: UUID
        let ownershipLease: EnvironmentSignalOwnershipLease
        let ownershipScope: EnvironmentSignalOwnershipScope
        let runtimeGeneration: UInt64
        var requiresRemoteInstallationRemoval: Bool
        var installationPreparationCompleted: Bool
        var remoteRemovalRequirementSatisfied: Bool
        var stage: Stage
    }

    private struct TerminalPreparationWork {
        let id: UUID
        let task: Task<Void, Error>
    }

    private let remoteAPI: CompetitionRemoteAPI
    private let environment: CompetitionEnvironmentClient
    private let realtimeClient: CompetitionRealtimeClient
    private let notificationClient: CompetitionNotificationClient?
    private let pushRegistrationClient: CompetitionPushRegistrationClient?
    private let installationEnvironment: CompetitionInstallationEnvironment?
    private let appAttestServiceFactory: (@Sendable () ->
        any AppAttestServiceProtocol)?
    private let notificationPreferencesFactory: @Sendable (
        AuthenticatedProfileStoragePaths
    ) -> CompetitionNotificationPreferencesClient
    private let observerDeliveryReceiptFactory: @Sendable (
        AuthenticatedProfileStoragePaths
    ) -> HealthKitObserverDeliveryReceiptClient
    private let router: RemoteCompetitionPublicationRouter
    private let widgetSnapshots: CompetitionWidgetSnapshotClient
    private let liveActivities: CompetitionLiveActivities?
    private let refreshTiming: CompetitionRefreshTiming

    private var profile: AuthenticatedProfile?
    private var runtime: RemoteCompetitionRuntime?
    private var hub: LocalCompetitionPublicationHub?
    private var publicationRevision: UInt64 = 0
    private var scoredLeaders = RemoteScoredLeaders()
    private var latestPublication: CompetitionPublication?
    private var signalTask: Task<Void, Never>?
    private var realtimeTask: Task<Void, Never>?
    private var reconcileDrainTask: Task<Void, Never>?
    private var reconcileRequested = false
    private var friendsRevision: UInt64 = 0
    private var lastCleanRefreshAt: Date?
    private var listsURL: URL?
    private var savedLists: RemoteCompetitionLists?
    private var pendingExplicitReconciliations = 0
    private var boundaryTask: Task<Void, Never>?
    private var lastPublishInputs: (
        materializations: [RemoteCompetitionMaterialization],
        issues: [CompetitionClientIssue],
        knownCompetitionIDs: Set<CompetitionID>?
    )?
    private var notificationCoordinator: CompetitionNotificationCoordinatorClient =
        .noop
    private var notificationPreferences: CompetitionNotificationPreferencesClient =
        .unavailable
    private var observerDeliveryReceipts: HealthKitObserverDeliveryReceiptClient =
        .discarding
    private var pendingObserverDeliveries: [
        String: PendingObserverDelivery
    ] = [:]
    private var activeSignalOwnershipScope: EnvironmentSignalOwnershipScope?
    private var activeSignalOwnershipLease: EnvironmentSignalOwnershipLease?
    private var recoverableSignalOwnershipActivation:
        EnvironmentSignalOwnershipActivation?
    private var terminalTeardown: TerminalTeardown?
    private var terminalPreparationWork: TerminalPreparationWork?
    private var installationCoordinator: CompetitionInstallationCoordinator?
    private var inviteRequests: RemoteInviteRequestStore?
    private var photoCache: ProfilePhotoCache?
    private var mountedCompetitionIDs: Set<CompetitionID> = []
    private var lastMaterializations: [CompetitionID: RemoteCompetitionMaterialization] = [:]
    private var latestChallenges = CompetitionChallengeList.empty
    private var latestReactions: [CompetitionReactionRecord] = []
    private var latestSleep: [CompetitionSleepMatch] = []
    private var latestMetrics: [CompetitionMetricsRecord] = []
    private var nightsSentBeforeFinalScores: [UUID: [CompetitionSleepNight]] = [:]
    private var ownSleepReadings: [UUID: [Int: CompetitionSleepReading]] = [:]
    private var practiceSleepReadings: [UUID: [Int: CompetitionSleepReading]] = [:]
    private var latestGroupMatches: [GroupMatchReadModel] = []
    private var groupSync: (runtime: RemoteCompetitionRuntime, again: Bool)?
    private var groupSyncTask: Task<Void, Never>?
    private var ownPhotoSaves: UInt64 = 0
    private var groupCreationKeys: [GroupMatchDraft: (key: UUID, zone: String)] = [:]
    private var hasStarted = false
    private var isStopped = false
    private var healthAuthorizationIssue: CompetitionClientIssue?
    private var runtimeGeneration: UInt64 = 0
    private var operationIsInProgress = false
    private var operationWaiters: [OperationWaiter] = []
    private var practiceRuntime: LocalCompetitionRuntime?
    private var practiceJournals: [LoadedCompetitionJournal] = []
    private var practiceIssues: [CompetitionClientIssue] = []

    init(
        remoteAPI: CompetitionRemoteAPI,
        environment: CompetitionEnvironmentClient,
        realtimeClient: CompetitionRealtimeClient,
        notificationClient: CompetitionNotificationClient?,
        pushRegistrationClient: CompetitionPushRegistrationClient?,
        installationEnvironment: CompetitionInstallationEnvironment?,
        appAttestServiceFactory: (@Sendable () ->
            any AppAttestServiceProtocol)?,
        notificationPreferencesFactory: @escaping @Sendable (
            AuthenticatedProfileStoragePaths
        ) -> CompetitionNotificationPreferencesClient,
        observerDeliveryReceiptFactory: @escaping @Sendable (
            AuthenticatedProfileStoragePaths
        ) -> HealthKitObserverDeliveryReceiptClient,
        router: RemoteCompetitionPublicationRouter,
        widgetSnapshots: CompetitionWidgetSnapshotClient,
        liveActivities: CompetitionLiveActivities?,
        refreshTiming: CompetitionRefreshTiming
    ) {
        self.refreshTiming = refreshTiming
        self.widgetSnapshots = widgetSnapshots
        self.liveActivities = liveActivities
        self.remoteAPI = remoteAPI
        self.environment = environment
        self.realtimeClient = realtimeClient
        self.notificationClient = notificationClient
        self.pushRegistrationClient = pushRegistrationClient
        self.installationEnvironment = installationEnvironment
        self.appAttestServiceFactory = appAttestServiceFactory
        self.notificationPreferencesFactory = notificationPreferencesFactory
        self.observerDeliveryReceiptFactory = observerDeliveryReceiptFactory
        self.router = router
    }

    func mount(
        profile: AuthenticatedProfile,
        paths: AuthenticatedProfileStoragePaths,
        lease: RemoteCompetitionMountLease,
        lifecycle: RemoteCompetitionClientLifecycle
    ) async throws {
        try Self.validateMountLease(lease, lifecycle: lifecycle)
        guard profile.id == paths.profileID else {
            throw RemoteCompetitionRuntimeFailure.profileMismatch
        }
        if pushRegistrationClient != nil,
           installationEnvironment == nil {
            throw CompetitionPushRegistrationFailure.invalidConfiguration
        }
        let completedMount = try await withCancellableOperationGate {
            try Self.validateMountLease(lease, lifecycle: lifecycle)
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            let signalOwnershipActivation = try await environment
                .activateSignalOwnership(for: profile.id)
            var stoppedPriorRuntime = false
            var committedSignalOwnership = false
            do {
                try Self.validateMountLease(lease, lifecycle: lifecycle)
                let stoppedTasks = await stopRuntime()
                stoppedPriorRuntime = true
                try Self.validateMountLease(lease, lifecycle: lifecycle)
                let replacement = LocalCompetitionPublicationHub()
                router.activate(replacement)
                self.profile = profile
                self.hub = replacement
                self.publicationRevision = 0
                self.friendsRevision = 0
                self.latestPublication = nil
                self.latestChallenges = .empty
                self.latestReactions = []
                self.latestSleep = []
                self.latestMetrics = []
                self.ownSleepReadings = [:]
                self.practiceSleepReadings = [:]
                self.latestGroupMatches = []
                self.listsURL = paths.serverCursorsDirectory
                    .appendingPathComponent("match-lists.v1.json")
                self.savedLists = nil
                self.hasStarted = false
                self.isStopped = false
                let installationStore = CompetitionInstallationStateStore(
                    directory: paths.installationsDirectory
                )
                self.inviteRequests = RemoteInviteRequestStore(
                    fileURL: paths.rootDirectory
                        .appendingPathComponent("InviteRequests.json")
                )
                self.photoCache = ProfilePhotoCache(directory: paths.profilePhotosDirectory)
                var mountedRemoteAPI = remoteAPI
                if let appAttestServiceFactory {
                    mountedRemoteAPI = try await ProfileScopedAppAttestRemoteAPI
                        .make(
                            profileID: profile.id,
                            paths: paths,
                            installationStore: installationStore,
                            remoteAPI: remoteAPI,
                            service: appAttestServiceFactory()
                        )
                    try Self.validateMountLease(lease, lifecycle: lifecycle)
                }
                let submitAttestation = mountedRemoteAPI.submitAttestation
                mountedRemoteAPI.submitAttestation = { [weak self] request in
                    if request.basis == .stable {
                        try await self?.sendNights(beforeFinalScoresOf: request.competitionID)
                    }
                    return try await submitAttestation(request)
                }
                let runtime = RemoteCompetitionRuntime(
                    profileID: profile.id,
                    store: JSONCompetitionEventStore(
                        rootDirectory: paths.competitionEventsDirectory
                    ),
                    remoteAPI: mountedRemoteAPI,
                    environment: environment,
                    outboxStore: JSONCompetitionOutboxStore(
                        rootDirectory: paths.outboxDirectory
                    ),
                    cacheStore: JSONRemoteCompetitionCacheStore(
                        rootDirectory: paths.serverCursorsDirectory
                    ),
                    groupMatchStore: GroupMatchStore(
                        directory: paths.rootDirectory.appendingPathComponent(
                            "GroupMatches", isDirectory: true
                        ),
                        profileID: profile.id
                    )
                )
                self.runtime = runtime
                self.lastMaterializations = [:]
                self.practiceRuntime = LocalCompetitionRuntime(
                    environment: environment,
                    store: JSONCompetitionEventStore(
                        rootDirectory: paths.practiceEventsDirectory
                    )
                )
                self.practiceJournals = []
                self.practiceIssues = []
                let preferences = notificationPreferencesFactory(paths)
                self.notificationPreferences = preferences
                self.observerDeliveryReceipts =
                    observerDeliveryReceiptFactory(paths)
                if var notificationClient {
                    let upsert = notificationClient.upsert
                    let postNow = notificationClient.postNow
                    notificationClient.upsert = { [weak self] request in
                        var request = request
                        request.sender = await self?.notificationSender(request.sender, accountID: profile.id)
                        try await upsert(request)
                    }
                    notificationClient.postNow = { [weak self] request in
                        var request = request
                        request.sender = await self?.notificationSender(request.sender, accountID: profile.id)
                        try await postNow(request)
                    }
                    self.notificationCoordinator = .live(
                        decisionCommitter: .remote(runtime: runtime),
                        planner: CompetitionNotificationPlanner(
                            policy: .liveV1
                        ),
                        notifications: notificationClient,
                        preferences: preferences
                    )
                } else {
                    self.notificationCoordinator = .noop
                }
                if let pushRegistrationClient,
                   let installationEnvironment {
                    let installationCoordinator =
                        CompetitionInstallationCoordinator(
                            remoteAPI: remoteAPI,
                            registration: pushRegistrationClient,
                            store: installationStore,
                            environment: installationEnvironment,
                            mutedPushKinds: { CompetitionNotificationChoice.mutedPushKinds() }
                        )
                    self.installationCoordinator = installationCoordinator
                    try await installationCoordinator.start()
                    try Self.validateMountLease(lease, lifecycle: lifecycle)
                }
                try Self.validateMountLease(lease, lifecycle: lifecycle)
                try await environment.commitSignalOwnershipActivation(
                    signalOwnershipActivation
                )
                committedSignalOwnership = true
                try Self.validateMountLease(lease, lifecycle: lifecycle)
                activeSignalOwnershipLease = signalOwnershipActivation.lease
                activeSignalOwnershipScope = signalOwnershipActivation.scope
                recoverableSignalOwnershipActivation = nil
                return RemoteCompetitionCompletedMount(
                    stoppedTasks: stoppedTasks,
                    profileID: profile.id,
                    ownershipLease: signalOwnershipActivation.lease,
                    ownershipScope: signalOwnershipActivation.scope,
                    runtimeGeneration: runtimeGeneration,
                    ownsNewSignalScope:
                        signalOwnershipActivation.reservationID != nil
                )
            } catch {
                if committedSignalOwnership,
                   signalOwnershipActivation.reservationID != nil {
                    _ = try? await environment.quiesceSignalOwnership(
                        signalOwnershipActivation.lease
                    )
                    try? await environment.retireSignalOwnership(
                        signalOwnershipActivation.lease
                    )
                } else if !committedSignalOwnership {
                    await environment.rollbackSignalOwnershipActivation(
                        signalOwnershipActivation
                    )
                }
                if stoppedPriorRuntime {
                    _ = await stopRuntime()
                    self.profile = nil
                    hub = nil
                    latestPublication = nil
                    latestChallenges = .empty
                    latestReactions = []
                    latestSleep = []
                    latestMetrics = []
                    ownSleepReadings = [:]
                    practiceSleepReadings = [:]
                    latestGroupMatches = []
                    publicationRevision = 0
                    hasStarted = false
                    isStopped = true
                    router.finishCurrent()
                    if signalOwnershipActivation.reservationID == nil {
                        self.profile = profile
                        recoverableSignalOwnershipActivation =
                            committedSignalOwnership
                            ? EnvironmentSignalOwnershipActivation(
                                lease: signalOwnershipActivation.lease,
                                reservationID: nil,
                                expectedOwnerID:
                                    signalOwnershipActivation.lease.ownerID
                            )
                            : signalOwnershipActivation
                    }
                }
                throw error
            }
        }
        await completedMount.stoppedTasks.join()
        do {
            try Self.validateMountLease(lease, lifecycle: lifecycle)
        } catch {
            try await abortCompletedMountIfNeeded(completedMount)
            throw error
        }
    }

    private static func validateMountLease(
        _ lease: RemoteCompetitionMountLease,
        lifecycle: RemoteCompetitionClientLifecycle
    ) throws {
        try Task.checkCancellation()
        guard lifecycle.isCurrent(lease) else { throw CancellationError() }
    }

    private func abortCompletedMountIfNeeded(
        _ completedMount: RemoteCompetitionCompletedMount
    ) async throws {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil,
                  profile?.id == completedMount.profileID,
                  activeSignalOwnershipScope
                    == completedMount.ownershipScope,
                  activeSignalOwnershipLease
                    == completedMount.ownershipLease,
                  runtimeGeneration == completedMount.runtimeGeneration
            else { return }
            if completedMount.ownsNewSignalScope {
                let drained = try await environment.quiesceSignalOwnership(
                    completedMount.ownershipLease
                )
                guard drained.isEmpty else {
                    throw CompetitionRemoteFailure.retryableTransport
                }
                try await environment.retireSignalOwnership(
                    completedMount.ownershipLease
                )
                activeSignalOwnershipLease = nil
                activeSignalOwnershipScope = nil
            }
            let recoverableProfile = profile
            _ = await stopRuntime()
            if completedMount.ownsNewSignalScope {
                profile = nil
            } else {
                profile = recoverableProfile
                recoverableSignalOwnershipActivation =
                    EnvironmentSignalOwnershipActivation(
                        lease: completedMount.ownershipLease,
                        reservationID: nil,
                        expectedOwnerID:
                            completedMount.ownershipLease.ownerID
                    )
            }
            hub = nil
            latestPublication = nil
            latestChallenges = .empty
            latestReactions = []
            latestSleep = []
            latestMetrics = []
            ownSleepReadings = [:]
            practiceSleepReadings = [:]
            latestGroupMatches = []
            publicationRevision = 0
            hasStarted = false
            isStopped = true
            router.finishCurrent()
        }
    }

    func start() async {
        let generation: UInt64? = await withOperationGate {
            guard terminalTeardown == nil,
                  !hasStarted,
                  !isStopped else { return nil }
            hasStarted = true
            await publishSavedMatches()
            return runtimeGeneration
        }
        guard let generation else { return }

        let authorizationIssue: CompetitionClientIssue?
        do {
            try await environment.requestHealthAuthorization()
            authorizationIssue = nil
        } catch {
            authorizationIssue = .authorizationUnavailable
        }

        await withOperationGate {
            guard generation == runtimeGeneration,
                  terminalTeardown == nil,
                  hasStarted,
                  !isStopped else {
                return
            }
            healthAuthorizationIssue = authorizationIssue
            startSignals()
            startRealtime()
            _ = await performReconciliation()
        }
    }

    private func publishSavedMatches() async {
        guard let runtime, let profile,
              let lists = listsURL.flatMap(RemoteCompetitionLists.load(from:))
        else { return }
        let saved = await runtime.savedOutcome().reconciled(previous: [:])
        let groupMatches = await runtime.cachedGroupMatches()
        guard lists.matchIDs == Self.matchIDs(saved.materializations, groupMatches) else { return }
        savedLists = lists
        lastMaterializations = saved.lastGood
        latestChallenges = lists.challenges
        latestReactions = lists.reactions
        latestMetrics = lists.metrics
        latestSleep = lists.sleep
        latestGroupMatches = groupMatches
        practiceJournals = await practiceRuntime?.loadAll().successfulJournals ?? []
        let expired = PracticeMatch.expiredResults(
            journals: practiceJournals,
            now: await environment.context().instant.wallDate
        )
        practiceJournals.removeAll { expired.contains($0.projection.competition.id) }
        await syncPracticeSleep()
        _ = await publish(
            materializations: saved.materializations,
            profile: profile,
            issues: [],
            knownCompetitionIDs: nil,
            isSaved: true
        )
    }

    private static func matchIDs(
        _ materializations: [RemoteCompetitionMaterialization],
        _ groupMatches: [GroupMatchReadModel]
    ) -> Set<UUID> {
        Set(materializations.map(\.descriptor.competitionID) + groupMatches.map(\.id))
    }

    private func saveLists(_ materializations: [RemoteCompetitionMaterialization]) {
        let lists = RemoteCompetitionLists(
            matchIDs: Self.matchIDs(materializations, latestGroupMatches),
            challenges: latestChallenges,
            reactions: latestReactions,
            metrics: latestMetrics,
            sleep: latestSleep
        )
        guard let listsURL, lists != savedLists else { return }
        lists.save(to: listsURL)
        savedLists = lists
    }

    func reconcileAll(
        trigger: ActivityRefreshTrigger
    ) async -> CompetitionPublication {
        pendingExplicitReconciliations += 1
        return await withOperationGate {
            pendingExplicitReconciliations -= 1
            guard terminalTeardown == nil else {
                return terminalBlockedPublication()
            }
            if trigger == .foreground, let latestPublication,
               await hasRefreshedRecently() {
                return latestPublication
            }
            if trigger == .pullToRefresh { friendsRevision &+= 1 }
#if HEALTHCOMP_STAGING
            if trigger == .pullToRefresh {
                return await StagingScoringOperatorControls.shared.observeActivity {
                    await self.performReconciliation()
                }
            }
#endif
            return await performReconciliation()
        }
    }

    private func hasRefreshedRecently() async -> Bool {
        guard let lastCleanRefreshAt, pendingObserverDeliveries.isEmpty else {
            return false
        }
        let now = await environment.context().instant.wallDate
        return (0..<refreshTiming.foregroundInterval)
            .contains(now.timeIntervalSince(lastCleanRefreshAt))
    }

    private func synchronizeWithRetry(
        _ runtime: RemoteCompetitionRuntime
    ) async -> RemoteCompetitionRuntimeOutcome {
        var outcome = await runtime.synchronizeAll()
        if outcome.hasRetryableFailure,
           (try? await Task.sleep(for: refreshTiming.retryDelay)) != nil {
            outcome = await runtime.synchronizeAll()
        }
        return outcome
    }

    private func performReconciliation() async -> CompetitionPublication {
        var issues = healthAuthorizationIssue.map { [$0] } ?? []
        guard let runtime, let profile else {
#if HEALTHCOMP_STAGING
            StagingScoringOperatorControls.recordActivity(.missingDependency)
#endif
            let publication = publish(
                materializations: [],
                issues: issues + [.storageUnavailable]
            )
            await completePendingObserverDeliveries(using: publication)
            return publication
        }
        let startedAt = await environment.context().instant.wallDate
        lastCleanRefreshAt = nil
        nightsSentBeforeFinalScores = [:]
        async let fetchedChallenges = try? remoteAPI.listChallenges()
        async let fetchedReactions = try? remoteAPI.listReactions()
        async let fetchedMetrics = try? remoteAPI.listCompetitionMetrics()
        async let fetchedSleep = try? remoteAPI.listSleepScoring()
        await installationCoordinator?.reconcile()
        if latestGroupMatches.isEmpty {
            latestGroupMatches = await runtime.cachedGroupMatches()
        }
        startGroupSync(runtime)
        var outcome = await synchronizeWithRetry(runtime)
        if outcome.hasSyncFailure, reconcileRequested, !Task.isCancelled {
            outcome = await synchronizeWithRetry(runtime)
        }
        await refreshPractice(.reconciliationProbe)
        let challenges = await fetchedChallenges
        let reactions = await fetchedReactions
        let metrics = await fetchedMetrics
        let sleep = await fetchedSleep
        let hasEveryList = challenges != nil && reactions != nil
            && metrics != nil && sleep != nil
        latestChallenges = challenges ?? latestChallenges
        latestReactions = reactions ?? latestReactions
        for failure in outcome.failures {
            failure.failure.recordRefreshDiagnostic()
        }
        let suppressesTransientIssues =
            (pendingExplicitReconciliations > 0 || reconcileRequested)
            && latestPublication != nil
        if let issue = outcome.discoveryFailure?.competitionClientIssue {
            if !suppressesTransientIssues
                || issue == .storageUnavailable
                || latestPublication?.dashboard.issues.contains(issue) == true {
                issues.append(issue)
            }
        }
        let reconciled = outcome.reconciled(previous: lastMaterializations)
        lastMaterializations = reconciled.lastGood
        latestMetrics = metrics ?? latestMetrics
        if let sleep {
            latestSleep = sleep.map { match in
                nightsSentBeforeFinalScores[match.competitionID]
                    .map { match.replacingNights(of: profile.id, with: $0) } ?? match
            }
            await syncOwnSleep(materializations: reconciled.materializations, profile: profile)
        }
        if hasEveryList { saveLists(reconciled.materializations) }
        await syncPracticeSleep()
        let failedIDs = reconciled.failedIDs
        let reportedFailedIDs: [CompetitionID]
        if suppressesTransientIssues, let latest = latestPublication {
            let priorFailed = Set(latest.dashboard.issues.flatMap { issue -> [CompetitionID] in
                if case let .competitionFailures(ids) = issue { return ids }
                return []
            })
            reportedFailedIDs = failedIDs.filter(priorFailed.contains)
        } else {
            reportedFailedIDs = failedIDs
        }
        if !reportedFailedIDs.isEmpty {
            issues.append(.competitionFailures(reportedFailedIDs))
        }
        let activityFailedIDs = outcome.activityFailures.map(\.competitionID)
            .sorted {
                $0.rawValue.uuidString < $1.rawValue.uuidString
            }
        if !activityFailedIDs.isEmpty {
            issues.append(.activityFailures(activityFailedIDs))
        }
        let publication = await publish(
            materializations: reconciled.materializations,
            profile: profile,
            issues: issues,
            knownCompetitionIDs: outcome.discoveryFailure == nil
                ? Set(outcome.outcomes.map(\.competitionID))
                : nil,
            freshCompetitionIDs: metrics == nil || sleep == nil ? [] : Set(reconciled.materializations.map {
                CompetitionID($0.descriptor.competitionID)
            }).subtracting(failedIDs).subtracting(activityFailedIDs)
        )
        if hasEveryList, outcome.discoveryFailure == nil,
           failedIDs.isEmpty, activityFailedIDs.isEmpty {
            lastCleanRefreshAt = startedAt
        }
        await completePendingObserverDeliveries(using: publication)
        return publication
    }

    private func startGroupSync(_ runtime: RemoteCompetitionRuntime) {
        if let current = groupSync, current.runtime === runtime {
            groupSync = (runtime, true)
            return
        }
        groupSync = (runtime, false)
        groupSyncTask = Task { [weak self] in
            var again = true
            while again {
                let synced = await runtime.synchronizeGroupMatches()
                again = await self?.applyGroupMatches(synced, from: runtime) ?? false
            }
        }
    }

    private func applyGroupMatches(
        _ synced: (matches: [GroupMatchReadModel], isFresh: Bool),
        from runtime: RemoteCompetitionRuntime
    ) async -> Bool {
        await withOperationGate {
            guard self.runtime === runtime, let current = groupSync, current.runtime === runtime else { return false }
            guard terminalTeardown == nil, !isStopped else {
                groupSync = nil
                return false
            }
            if !synced.isFresh { lastCleanRefreshAt = nil }
            if synced.matches != latestGroupMatches {
                latestGroupMatches = synced.matches
                if lastPublishInputs != nil { _ = await republishLastInputs() }
            }
            groupSync = current.again ? (runtime, false) : nil
            return current.again
        }
    }

    private func syncGroupMatchesNow() async {
        guard let runtime else { return }
        startGroupSync(runtime)
        await groupSyncTask?.value
    }

    func groupMatchCommand(_ command: GroupMatchCommand) async throws -> CompetitionPublication {
        if case .leave = command { await syncGroupMatchesNow() }
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            guard runtime != nil, let profile else { throw CompetitionRemoteFailure.unauthenticated }
            if case let .block(id) = command {
                try await remoteAPI.blockChallenger(id.rawValue)
                friendsRevision &+= 1
                return
            }
            if case .rematch = command { throw CompetitionRemoteFailure.operationFailed }
            var draft: GroupMatchDraft?
            if case let .create(created) = command { draft = created }
            let remote: GroupMatchRemoteCommand
            if let draft {
                var saved = groupCreationKeys[draft]
                if saved == nil {
                    saved = (UUID(), await environment.context().timeZoneIdentifier)
                    groupCreationKeys[draft] = saved
                }
                guard let saved else { return }
                remote = .create(creator: profile.id, draft, timeZoneIdentifier: saved.zone, idempotencyKey: saved.key)
            } else {
                switch command {
                case let .accept(id): remote = .accept(id.rawValue)
                case let .decline(id), let .withdraw(id): remote = .decline(id.rawValue)
                case let .cancel(id): remote = .cancel(id.rawValue)
                case let .leave(id): remote = .leave(id.rawValue)
                case let .nudge(id):
                    let match = try group(id)
                    let team = match.seats.first { $0.profileID == profile.id }?.team
                    guard let team,
                          let partner = match.seats.first(where: { $0.team == team && $0.profileID != profile.id })?.profileID
                    else { throw CompetitionRemoteFailure.forbidden }
                    remote = .nudge(id.rawValue, recipient: partner)
                case let .react(id, seatID, ordinal, kind):
                    guard let target = try group(id).seats.first(where: { $0.id == seatID })?.profileID else {
                        throw CompetitionRemoteFailure.forbidden
                    }
                    remote = .react(id.rawValue, target: target, ordinal: ordinal, kind)
                case .create, .rematch, .block:
                    return
                }
            }
            let createdID = try await remoteAPI.sendGroupMatchCommand(remote)
            if let draft {
                groupCreationKeys[draft] = nil
                if !draft.metrics.isDefaultRings {
                    try? await remoteAPI.setCompetitionMetrics(createdID, draft.metrics)
                    latestMetrics.removeAll { $0.competitionID == createdID }
                    latestMetrics.insert(
                        CompetitionMetricsRecord(competitionID: createdID, metrics: draft.metrics),
                        at: 0
                    )
                    if draft.metrics.includesSleep,
                       !latestSleep.contains(where: { $0.competitionID == createdID }) {
                        latestSleep.insert(CompetitionSleepMatch(competitionID: createdID, nights: []), at: 0)
                    }
                }
            }
        }
        await syncGroupMatchesNow()
        return await withOperationGate { latestPublication ?? unpublishedPublication(issues: []) }
    }

    private func group(_ id: CompetitionID) throws -> GroupMatchReadModel {
        guard let match = latestGroupMatches.first(where: { $0.id == id.rawValue }) else {
            throw CompetitionRemoteFailure.inviteUnavailable
        }
        return match
    }

    func reconcileNotifications() async {
        await withOperationGate {
            guard terminalTeardown == nil else { return }
            await notificationCoordinator.reconcileLatest()
            await liveActivities?.reconcileLatest()
            await installationCoordinator?.reconcile()
        }
    }

    func loadMutedOpponentIdentities() async throws -> Set<String> {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            return try await notificationPreferences.mutedOpponentIdentities()
        }
    }

    func setNotificationMuted(
        _ identity: String,
        isMuted: Bool
    ) async throws {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            try await notificationPreferences.setMuted(identity, isMuted)
            await notificationCoordinator.reconcileLatest()
        }
    }

    func notificationAuthorizationState()
        async -> CompetitionNotificationAuthorizationState?
    {
        guard let notificationClient else { return nil }
        return await notificationClient.authorizationState()
    }

    func requestNotificationAuthorization()
        async -> CompetitionNotificationAuthorizationState
    {
        guard let notificationClient else { return .denied }
        return await withOperationGate {
            guard terminalTeardown == nil else {
                return await notificationClient.authorizationState()
            }
            do {
                _ = try await notificationClient.requestAuthorization()
            } catch {
                return await notificationClient.authorizationState()
            }
            let state = await notificationClient.authorizationState()
            await notificationCoordinator.reconcileLatest()
            return state
        }
    }

    private func refreshPractice(_ trigger: ActivityRefreshTrigger) async {
        guard let practiceRuntime else { return }
        let outcome = await practiceRuntime.reconcileAll(trigger: trigger)
        practiceJournals = await practiceRuntime.loadAll().successfulJournals
        let now = await environment.context().instant.wallDate
        let expired = PracticeMatch.expiredResults(journals: practiceJournals, now: now)
        for id in expired {
            try? await practiceRuntime.delete(competitionID: id)
        }
        if !expired.isEmpty {
            practiceJournals = await practiceRuntime.loadAll().successfulJournals
        }
        let failedIDs = outcome.failures.map(\.competitionID)
            .filter { !expired.contains($0) }
            .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
        practiceIssues = failedIDs.isEmpty ? [] : [.competitionFailures(failedIDs)]
    }

    func startPractice(_ target: PracticeStartTarget) async -> CompetitionPublication {
        await withOperationGate {
            guard terminalTeardown == nil else {
                return terminalBlockedPublication()
            }
            guard hasStarted, let practiceRuntime,
                  (try? await PracticeMatch.start(
                      target,
                      runtime: practiceRuntime,
                      environment: environment
                  )) != nil
            else {
                return publication(adding: .commandRejected(PracticeMatch.startCommandID))
            }
            await refreshPractice(.reconciliationProbe)
            return await republishLastInputs()
        }
    }

    func endPractice(_ id: CompetitionID) async -> CompetitionPublication {
        await withOperationGate {
            guard terminalTeardown == nil else {
                return terminalBlockedPublication()
            }
            guard let practiceRuntime,
                  practiceJournals.contains(where: { $0.projection.competition.id == id }),
                  (try? await practiceRuntime.delete(competitionID: id)) != nil
            else {
                return publication(adding: .commandRejected(id))
            }
            PracticeMetricsStore.remove(for: id)
            practiceSleepReadings.removeValue(forKey: id.rawValue)
            practiceJournals = await practiceRuntime.loadAll().successfulJournals
            practiceIssues = practiceIssues.compactMap { issue in
                guard case .competitionFailures(let ids) = issue else { return issue }
                let rest = ids.filter { $0 != id }
                return rest.isEmpty ? nil : .competitionFailures(rest)
            }
            return await republishLastInputs()
        }
    }

    private func republishLastInputs() async -> CompetitionPublication {
        guard let profile, let inputs = lastPublishInputs else {
            return await performReconciliation()
        }
        return await publish(
            materializations: inputs.materializations,
            profile: profile,
            issues: inputs.issues,
            knownCompetitionIDs: inputs.knownCompetitionIDs
        )
    }

    func unsupported(_ id: CompetitionID?) async -> CompetitionPublication {
        await withOperationGate {
            guard terminalTeardown == nil else {
                return terminalBlockedPublication()
            }
            let issue = id.map(CompetitionClientIssue.commandRejected)
                ?? .unimplemented
            return publication(adding: issue)
        }
    }

    func archive(_ id: CompetitionID) async -> CompetitionPublication {
        guard let publication = await withCancellableOperationGateIfActive({
            guard terminalTeardown == nil else {
                return terminalBlockedPublication()
            }
            guard runtime != nil else {
                return publication(adding: .commandRejected(id))
            }
            do {
                try await remoteAPI.archiveCompetition(id.rawValue)
                return await performReconciliation()
            } catch {
                return publication(adding: .commandRejected(id))
            }
        }) else {
            return publication(adding: .commandRejected(id))
        }
        return publication
    }

    func respond(
        _ id: CompetitionID,
        inviteUnavailableIsDone: Bool = false,
        changesFriends: Bool = false,
        _ command: @escaping @Sendable (CompetitionRemoteAPI, UUID) async throws -> Void
    ) async -> CompetitionPublication {
        guard let publication = await withCancellableOperationGateIfActive({
            guard terminalTeardown == nil else {
                return terminalBlockedPublication()
            }
            guard runtime != nil else { return rejection(id) }
            do {
                try await command(remoteAPI, id.rawValue)
            } catch CompetitionRemoteFailure.inviteUnavailable where inviteUnavailableIsDone {
            } catch {
                return rejection(id)
            }
            if changesFriends { friendsRevision &+= 1 }
            guard hasStarted else { return unpublishedPublication(issues: []) }
            return await performReconciliation()
        }) else {
            return rejection(id)
        }
        return publication
    }

    private func rejection(_ id: CompetitionID) -> CompetitionPublication {
        hasStarted
            ? publication(adding: .commandRejected(id))
            : unpublishedPublication(issues: [.commandRejected(id)])
    }

    func remote<Value: Sendable>(
        _ operation: @escaping @Sendable (CompetitionRemoteAPI) async throws -> Value
    ) async throws -> Value {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            guard runtime != nil else { throw CompetitionRemoteFailure.unauthenticated }
            return try await operation(remoteAPI)
        }
    }

    func read<Value: Sendable>(
        _ operation: @escaping @Sendable (CompetitionRemoteAPI) async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        guard terminalTeardown == nil else {
            throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
        }
        guard runtime != nil else { throw CompetitionRemoteFailure.unauthenticated }
        let generation = runtimeGeneration
        let value = try await operation(remoteAPI)
        guard generation == runtimeGeneration, terminalTeardown == nil else {
            throw CancellationError()
        }
        return value
    }

    private func photoAccount() throws -> (id: UUID, cache: ProfilePhotoCache) {
        guard terminalTeardown == nil else {
            throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
        }
        guard runtime != nil, let profile, let photoCache else {
            throw CompetitionRemoteFailure.unauthenticated
        }
        return (profile.id, photoCache)
    }

    private func isMountedPhotoCache(_ cache: ProfilePhotoCache) -> Bool {
        runtime != nil && terminalTeardown == nil && photoCache?.directory == cache.directory
    }

    func loadProfilePhotos(_ profileIDs: [UUID]) async throws -> [ProfilePhotoReference] {
        let account = try photoAccount()
        let owners = Array(Set(profileIDs))
        let ownPhotoSaves = self.ownPhotoSaves
        let references = try await remoteAPI.listProfilePhotos(owners)
        if isMountedPhotoCache(account.cache) {
            account.cache.retain(
                references,
                among: ownPhotoSaves == self.ownPhotoSaves ? owners : owners.filter { $0 != account.id }
            )
        }
        return references
    }

    func loadOwnProfilePhoto() async throws -> OwnProfilePhoto {
        let account = try photoAccount()
        let ownPhotoSaves = self.ownPhotoSaves
        let own = try await remoteAPI.ownProfilePhoto(account.id)
        if isMountedPhotoCache(account.cache), ownPhotoSaves == self.ownPhotoSaves {
            account.cache.retain(own.reference.map { [$0] } ?? [], among: [account.id])
        }
        return own
    }

    func profilePhotoData(_ reference: ProfilePhotoReference) async throws -> Data {
        let account = try photoAccount()
        if let cached = account.cache.data(for: reference) { return cached }
        let data = try await remoteAPI.downloadProfilePhoto(reference)
        if isMountedPhotoCache(account.cache) {
            try? account.cache.store(data, for: reference)
        }
        return data
    }

    func cachedProfilePhotoData(_ owner: UUID) -> (data: Data, version: UUID)? {
        guard runtime != nil, terminalTeardown == nil else { return nil }
        return photoCache?.latest(owner: owner)
    }

    private func notificationSender(_ sender: CompetitionNotificationSender?, accountID: UUID) async -> CompetitionNotificationSender? {
        guard let sender, let account = try? photoAccount(), account.id == accountID,
              sender.profileID != account.id, !account.cache.isReported(owner: sender.profileID),
              account.cache.latestData(owner: sender.profileID) != nil else { return nil }
        guard let visible = try? await loadProfilePhotos([sender.profileID]),
              isMountedPhotoCache(account.cache), profile?.id == accountID,
              !account.cache.isReported(owner: sender.profileID) else { return nil }
        let reference = visible.first { $0.ownerProfileID == sender.profileID }
        return sender.permitted(ownProfileID: account.id,
                                cachedJPEG: reference.flatMap { account.cache.data(for: $0) },
                                isVisible: reference != nil)
    }

    func setProfilePhoto(_ jpeg: Data) async throws -> ProfilePhotoReference {
        try await withCancellableOperationGate {
            let account = try photoAccount()
            let current = try await remoteAPI.listProfilePhotos([account.id]).first?.version
            try? await remoteAPI.removeProfilePhotoObjects(account.id, current)
            let reference = ProfilePhotoReference(ownerProfileID: account.id, version: UUID())
            try await remoteAPI.setProfilePhoto(reference, jpeg)
            try? account.cache.store(jpeg, for: reference)
            ownPhotoSaves &+= 1
            try? await remoteAPI.removeProfilePhotoObjects(account.id, reference.version)
            return reference
        }
    }

    func removeProfilePhoto() async throws {
        try await withCancellableOperationGate {
            let account = try photoAccount()
            try await remoteAPI.clearProfilePhoto()
            account.cache.remove(owner: account.id)
            try await remoteAPI.removeProfilePhotoObjects(account.id, nil)
        }
    }

    func reportProfilePhoto(_ owner: UUID) async throws {
        try await withCancellableOperationGate {
            let account = try photoAccount()
            try await remoteAPI.reportProfilePhoto(owner)
            account.cache.remove(owner: owner)
            try? account.cache.markReported(owner: owner)
        }
    }

    func isProfilePhotoReported(_ owner: UUID) -> Bool {
        guard runtime != nil, terminalTeardown == nil else { return false }
        return photoCache?.isReported(owner: owner) ?? false
    }

    func enableSleep(_ id: CompetitionID) async throws -> CompetitionPublication {
        try await setCompetitionMetrics(id, .all)
    }

    func setCompetitionMetrics(
        _ id: CompetitionID,
        _ metrics: CompetitionMetrics
    ) async throws -> CompetitionPublication {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            guard runtime != nil, let profile, let inputs = lastPublishInputs else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            try await remoteAPI.setCompetitionMetrics(id.rawValue, metrics)
            latestMetrics.removeAll { $0.competitionID == id.rawValue }
            if !metrics.isDefaultRings {
                latestMetrics.insert(
                    CompetitionMetricsRecord(competitionID: id.rawValue, metrics: metrics),
                    at: 0
                )
            }
            if metrics.includesSleep {
                if !latestSleep.contains(where: { $0.competitionID == id.rawValue }) {
                    latestSleep.insert(CompetitionSleepMatch(competitionID: id.rawValue, nights: []), at: 0)
                }
            } else {
                latestSleep.removeAll { $0.competitionID == id.rawValue }
            }
            return await publish(
                materializations: inputs.materializations,
                profile: profile,
                issues: inputs.issues,
                knownCompetitionIDs: inputs.knownCompetitionIDs
            )
        }
    }

    private func syncOwnSleep(
        materializations: [RemoteCompetitionMaterialization],
        profile: AuthenticatedProfile
    ) async {
        for match in latestSleep {
            let schedule: CompetitionSchedule?
            if let materialization = materializations.first(where: {
                $0.descriptor.competitionID == match.competitionID
            }) {
                let competition = materialization.journal.projection.competition
                switch competition.lifecycle {
                case .active, .endsToday, .tallying:
                    schedule = competition.schedule
                default:
                    schedule = nil
                }
            } else if let group = latestGroupMatches.first(where: { $0.id == match.competitionID }),
                      group.result == nil,
                      group.seats.first(where: { $0.profileID == profile.id })?.leftAt == nil,
                      let groupSchedule = try? group.schedule() {
                schedule = groupSchedule
            } else {
                schedule = nil
            }
            guard let schedule else { continue }
            let sent = await sendNights(of: match, schedule: schedule, profile: profile).match
            if let index = latestSleep.firstIndex(where: { $0.competitionID == match.competitionID }) {
                latestSleep[index] = sent
            }
        }
    }

    private func sendNights(beforeFinalScoresOf id: UUID) async throws {
        let matches: [CompetitionSleepMatch]
        do {
            matches = try await remoteAPI.listSleepScoring()
        } catch where Self.isTemporary(error) {
            throw error
        } catch {
            return
        }
        guard let profile, let match = matches.first(where: { $0.competitionID == id }),
              let schedule = await runtime?.schedule(for: id)
        else { return }
        let sent = await sendNights(of: match, schedule: schedule, profile: profile)
        let own = sent.match.nights.filter { $0.profileID == profile.id }
        nightsSentBeforeFinalScores[id] = own
        if let index = latestSleep.firstIndex(where: { $0.competitionID == id }) {
            latestSleep[index] = latestSleep[index].replacingNights(of: profile.id, with: own)
        }
        if sent.waitsForRetry { throw CompetitionRemoteFailure.retryableTransport }
    }

    private static func isTemporary(_ error: any Error) -> Bool {
        switch error {
        case CompetitionRemoteFailure.retryableTransport, CompetitionRemoteFailure.cancelled,
             CompetitionActivitySourceError.protectedDataUnavailable, is CancellationError:
            true
        default:
            false
        }
    }

    private func sendNights(
        of match: CompetitionSleepMatch,
        schedule: CompetitionSchedule,
        profile: AuthenticatedProfile
    ) async -> (match: CompetitionSleepMatch, waitsForRetry: Bool) {
        let now = await environment.context().instant.wallDate
        guard let days = try? schedule.calendar.sevenDayWindow(startingOn: schedule.startDay),
              let first = days.first.flatMap(SleepScore.window(for:)),
              let last = days.last.flatMap(SleepScore.window(for:)),
              now > first.start
        else { return (match, false) }
        let samples: [SleepSample]
        do {
            samples = try await environment.readSleepSamples(DateInterval(
                start: first.start.addingTimeInterval(-Double(SleepScore.historyNights) * 86_400),
                end: min(now, last.end)
            ))
        } catch {
            return (match, Self.isTemporary(error))
        }
        let through = LocalCompetitionProjector.currentDayOrdinal(schedule: schedule, now: now) ?? 7
        let readings = competitionOwnSleep(
            days: days, through: through, samples: samples,
            preference: SleepBeta.sourcePreference, readAt: now
        )
        ownSleepReadings[match.competitionID] = readings
        var match = match
        var waitsForRetry = false
        for (ordinal, reading) in readings.sorted(by: { $0.key < $1.key }) {
            let isOwn = { (night: CompetitionSleepNight) in
                night.profileID == profile.id && night.dayOrdinal == ordinal
            }
            let points = reading.night.basisPoints
            guard points != (match.nights.first(where: isOwn)?.basisPoints ?? 0) else { continue }
            let night = CompetitionSleepNight(
                profileID: profile.id, dayOrdinal: ordinal, basisPoints: points
            )
            do {
                try await remoteAPI.submitSleepNight(night, match.competitionID)
                match = CompetitionSleepMatch(
                    competitionID: match.competitionID,
                    nights: match.nights.filter { !isOwn($0) } + [night]
                )
            } catch {
                waitsForRetry = waitsForRetry || Self.isTemporary(error)
                let reason = String(String(describing: error).prefix { $0 != "(" })
                Self.sleepLog.error("Night \(ordinal) not saved: \(reason, privacy: .public)")
            }
        }
        return (match, waitsForRetry)
    }

    private static let sleepLog = Logger(
        subsystem: "com.narenyenuganti.HealthComp", category: "sleep"
    )

    private func syncPracticeSleep() async {
        let now = await environment.context().instant.wallDate
        let preference = SleepBeta.sourcePreference
        for loaded in practiceJournals {
            let competition = loaded.projection.competition
            let metrics = PracticeMetricsStore.metrics(for: competition.id)
            guard metrics.includesSleep,
                  let schedule = competition.schedule,
                  let days = try? schedule.calendar.sevenDayWindow(startingOn: schedule.startDay),
                  let first = days.first.flatMap(SleepScore.window(for:)),
                  let last = days.last.flatMap(SleepScore.window(for:)),
                  now > first.start,
                  let samples = try? await environment.readSleepSamples(
                      DateInterval(
                          start: first.start.addingTimeInterval(-Double(SleepScore.historyNights) * 86_400),
                          end: min(now, last.end)
                      )
                  )
            else { continue }
            let through = LocalCompetitionProjector.currentDayOrdinal(schedule: schedule, now: now) ?? 7
            practiceSleepReadings[competition.id.rawValue] = competitionOwnSleep(
                days: days, through: through, samples: samples,
                preference: preference, readAt: now
            )
        }
    }

    func setReaction(
        _ id: CompetitionID,
        _ target: CompetitionReactionTarget,
        _ kind: CompetitionReactionKind?
    ) async throws -> CompetitionPublication {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            guard runtime != nil, let profile, let inputs = lastPublishInputs else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            try await remoteAPI.setReaction(
                CompetitionReactionRequest(competitionID: id.rawValue, target: target, kind: kind)
            )
            let now = await environment.context().instant.wallDate
            latestReactions.removeAll {
                $0.competitionID == id.rawValue && $0.target == target
                    && $0.authorProfileID == profile.id
            }
            if let kind {
                latestReactions.insert(
                    CompetitionReactionRecord(
                        competitionID: id.rawValue,
                        target: target,
                        authorProfileID: profile.id,
                        kind: kind,
                        updatedAt: now
                    ),
                    at: 0
                )
            }
            return await publish(
                materializations: inputs.materializations,
                profile: profile,
                issues: inputs.issues,
                knownCompetitionIDs: inputs.knownCompetitionIDs
            )
        }
    }

    private func publication(
        adding issue: CompetitionClientIssue
    ) -> CompetitionPublication {
        guard let latestPublication else {
            return publish(materializations: [], issues: [issue])
        }
        if var inputs = lastPublishInputs {
            inputs.issues = Self.deduplicated(inputs.issues + [issue])
            lastPublishInputs = inputs
        }
        return publish(
            dashboard: CompetitionDashboard(
                competitions: latestPublication.dashboard.competitions,
                awards: latestPublication.dashboard.awards,
                issues: Self.deduplicated(
                    latestPublication.dashboard.issues + [issue]
                ),
                hiddenTerminalCompetitionCount: latestPublication.dashboard
                    .hiddenTerminalCompetitionCount,
                groupMatches: latestPublication.dashboard.groupMatches
            ),
            evaluatedAt: latestPublication.evaluatedAt,
            timeZoneIdentifier: latestPublication.timeZoneIdentifier
        )
    }

    func resolveInviteRecipient(_ profileID: UUID) async throws -> AuthenticatedProfile {
        try await read { try await $0.resolveInviteRecipient(profileID) }
    }

    func previewInvite(_ request: CompetitionInviteClaimRequest) async throws -> CompetitionInvitePreview {
        var preview = try await read { try await $0.previewInvite(request) }
        if let found = latestMetrics.first(where: { $0.competitionID == preview.competitionID }) {
            preview.metrics = found.metrics
        } else if let fetched = try? await read({ try await $0.listCompetitionMetrics() }) {
            latestMetrics = fetched
            if let found = fetched.first(where: { $0.competitionID == preview.competitionID }) {
                preview.metrics = found.metrics
            } else if latestSleep.contains(where: { $0.competitionID == preview.competitionID }) {
                preview.metrics = .all
            }
        } else if latestSleep.contains(where: { $0.competitionID == preview.competitionID }) {
            preview.metrics = .all
        }
        return preview
    }

    func createInvite(
        _ request: CompetitionInviteCreationRequest
    ) async throws -> CompetitionInviteCreationOutcome {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            guard runtime != nil else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            let invite = try await remoteAPI.createInvite(request)
            await inviteRequests?.save(
                request,
                for: CompetitionID(invite.competitionID),
                now: await environment.context().instant.wallDate
            )
            let publication = await performReconciliation()
            return CompetitionInviteCreationOutcome(
                invite: invite,
                expectedPublicationRevision: publication.publicationRevision
            )
        }
    }

    func restoreInvite(
        _ id: CompetitionID
    ) async throws -> CompetitionInviteCreationOutcome {
        guard let request = await inviteRequests?.request(
            for: id,
            now: await environment.context().instant.wallDate
        ) else {
            throw CompetitionRemoteFailure.notFound
        }
        let outcome = try await createInvite(request)
        guard outcome.invite.competitionID == id.rawValue else {
            throw CompetitionRemoteFailure.serverContractMismatch
        }
        return outcome
    }

    func claimInvite(
        _ request: CompetitionInviteClaimRequest
    ) async throws -> CompetitionInviteClaimOutcome {
        try await withCancellableOperationGate {
            guard terminalTeardown == nil else {
                throw EnvironmentSignalOwnershipError.activeOwnerNotRetired
            }
            guard runtime != nil else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            let claim = try await remoteAPI.claimInvite(request)
            let publication = await performReconciliation()
            return CompetitionInviteClaimOutcome(
                claim: claim,
                expectedPublicationRevision: publication.publicationRevision
            )
        }
    }

    func stop() async {
        if terminalTeardown == nil,
           recoverableSignalOwnershipActivation == nil {
            signalTask?.cancel()
            realtimeTask?.cancel()
            reconcileDrainTask?.cancel()
            groupSyncTask?.cancel()
        }
        let stoppedTasks: RemoteCompetitionStoppedTasks? =
            await withOperationGate {
            if let terminalTeardown,
               case .quiescing = terminalTeardown.stage {
                return nil
            }
            if recoverableSignalOwnershipActivation != nil {
                return nil
            }
            isStopped = true
            let stoppedTasks = await stopRuntime()
            await liveActivities?.endAll()
            profile = nil
            hub = nil
            latestPublication = nil
            latestChallenges = .empty
            latestReactions = []
            latestSleep = []
            latestMetrics = []
            ownSleepReadings = [:]
            practiceSleepReadings = [:]
            latestGroupMatches = []
            publicationRevision = 0
            hasStarted = false
            router.finishCurrent()
            if let terminalTeardown,
               case .retired = terminalTeardown.stage {
                self.terminalTeardown = nil
            }
            return stoppedTasks
        }
        await stoppedTasks?.join()
    }

    func prepareForProfileTeardown(
        requireRemoteInstallationRemoval: Bool
    ) async throws {
        try Task.checkCancellation()
        if terminalTeardown == nil {
            signalTask?.cancel()
            realtimeTask?.cancel()
            reconcileDrainTask?.cancel()
            groupSyncTask?.cancel()
        }
        let work = try await withCancellableOperationGate {
            () -> TerminalPreparationWork? in
            try Task.checkCancellation()
            guard let profile else {
                guard runtime == nil,
                      activeSignalOwnershipScope == nil,
                      activeSignalOwnershipLease == nil,
                      recoverableSignalOwnershipActivation == nil,
                      terminalTeardown == nil
                else {
                    throw CompetitionRemoteFailure.unauthenticated
                }
                return nil
            }
            if let activation = recoverableSignalOwnershipActivation {
                guard activation.lease.profileID == profile.id else {
                    throw EnvironmentSignalOwnershipError.inactiveOwner
                }
                try await environment.commitSignalOwnershipActivation(
                    activation
                )
                activeSignalOwnershipLease = activation.lease
                activeSignalOwnershipScope = activation.scope
                recoverableSignalOwnershipActivation = nil
                isStopped = false
            }
            if var terminal = terminalTeardown {
                guard terminal.profileID == profile.id,
                      terminal.runtimeGeneration == runtimeGeneration
                else {
                    throw EnvironmentSignalOwnershipError
                        .activeOwnerNotRetired
                }
                terminal.requiresRemoteInstallationRemoval =
                    terminal.requiresRemoteInstallationRemoval
                    || requireRemoteInstallationRemoval
                terminalTeardown = terminal
                if case .retired = terminal.stage {
                    try await satisfyRetiredInstallationRequirementIfNeeded()
                    return nil
                }
                guard activeSignalOwnershipLease == terminal.ownershipLease,
                      activeSignalOwnershipScope == terminal.ownershipScope
                else {
                    throw EnvironmentSignalOwnershipError.inactiveOwner
                }
                if let terminalPreparationWork {
                    return terminalPreparationWork
                }
            } else {
                guard let activeSignalOwnershipLease,
                      let activeSignalOwnershipScope else {
                    throw CompetitionRemoteFailure.unauthenticated
                }
                terminalTeardown = TerminalTeardown(
                    profileID: profile.id,
                    ownershipLease: activeSignalOwnershipLease,
                    ownershipScope: activeSignalOwnershipScope,
                    runtimeGeneration: runtimeGeneration,
                    requiresRemoteInstallationRemoval:
                        requireRemoteInstallationRemoval,
                    installationPreparationCompleted: false,
                    remoteRemovalRequirementSatisfied: false,
                    stage: .quiescing
                )
            }

            let workID = UUID()
            let task = Task { [weak self] in
                guard let self else {
                    throw CompetitionRemoteFailure.unauthenticated
                }
                try await self.performTerminalPreparation()
            }
            let work = TerminalPreparationWork(id: workID, task: task)
            terminalPreparationWork = work
            return work
        }
        guard let work else { return }
        do {
            try await work.task.value
        } catch {
            if terminalPreparationWork?.id == work.id {
                terminalPreparationWork = nil
            }
            throw error
        }
        if terminalPreparationWork?.id == work.id {
            terminalPreparationWork = nil
        }
        try await withCancellableOperationGate {
            try await satisfyRetiredInstallationRequirementIfNeeded()
        }
    }

    private func performTerminalPreparation() async throws {
        let quiescing = try await withCancellableOperationGate { () -> (
            profileID: UUID,
            ownershipLease: EnvironmentSignalOwnershipLease,
            ownershipScope: EnvironmentSignalOwnershipScope,
            runtimeGeneration: UInt64,
            signalTask: Task<Void, Never>?
        ) in
            guard let profile,
                  let activeSignalOwnershipLease,
                  let activeSignalOwnershipScope,
                  var terminal = terminalTeardown,
                  case .quiescing = terminal.stage
            else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            guard terminal.profileID == profile.id,
                  terminal.ownershipLease == activeSignalOwnershipLease,
                  terminal.ownershipScope == activeSignalOwnershipScope,
                  terminal.runtimeGeneration == runtimeGeneration,
                  !isStopped
            else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            if !terminal.installationPreparationCompleted
                || (terminal.requiresRemoteInstallationRemoval
                    && !terminal.remoteRemovalRequirementSatisfied) {
                let requiresRemoteRemoval =
                    terminal.requiresRemoteInstallationRemoval
                try await installationCoordinator?.prepareForProfileTeardown(
                    requireRemoteRemoval: requiresRemoteRemoval
                )
                guard profile.id == terminal.profileID,
                      activeSignalOwnershipLease == terminal.ownershipLease,
                      activeSignalOwnershipScope == terminal.ownershipScope,
                      runtimeGeneration == terminal.runtimeGeneration,
                      self.terminalTeardown?.profileID == terminal.profileID,
                      !isStopped
                else {
                    throw CompetitionRemoteFailure.unauthenticated
                }
                terminal.installationPreparationCompleted = true
                terminal.remoteRemovalRequirementSatisfied =
                    terminal.remoteRemovalRequirementSatisfied
                    || requiresRemoteRemoval
                terminalTeardown = terminal
            }
            let drainedSignals = try await environment
                .quiesceSignalOwnership(terminal.ownershipLease)
            guard profile.id == terminal.profileID,
                  activeSignalOwnershipLease == terminal.ownershipLease,
                  activeSignalOwnershipScope == terminal.ownershipScope,
                  runtimeGeneration == terminal.runtimeGeneration,
                  !isStopped
            else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            try mergeDrainedObserverDeliveries(
                drainedSignals,
                ownershipScope: terminal.ownershipScope,
                generation: terminal.runtimeGeneration
            )
            let task = signalTask
            task?.cancel()
            signalTask = nil
            return (
                terminal.profileID,
                terminal.ownershipLease,
                terminal.ownershipScope,
                terminal.runtimeGeneration,
                task
            )
        }
        await quiescing.signalTask?.value

        try await withCancellableOperationGate {
            guard profile?.id == quiescing.profileID,
                  activeSignalOwnershipLease == quiescing.ownershipLease,
                  activeSignalOwnershipScope == quiescing.ownershipScope,
                  runtimeGeneration == quiescing.runtimeGeneration,
                  terminalTeardown?.profileID == quiescing.profileID,
                  terminalTeardown?.ownershipLease
                    == quiescing.ownershipLease,
                  terminalTeardown?.ownershipScope == quiescing.ownershipScope,
                  terminalTeardown?.runtimeGeneration
                    == quiescing.runtimeGeneration,
                  !isStopped
            else {
                throw CompetitionRemoteFailure.unauthenticated
            }
            guard let terminalTeardown,
                  case .quiescing = terminalTeardown.stage
            else {
                throw EnvironmentSignalOwnershipError.inactiveOwner
            }

            _ = await performReconciliation()
            guard !pendingObserverDeliveries.values.contains(where: {
                $0.ownershipScope == quiescing.ownershipScope
            }) else {
                throw CompetitionRemoteFailure.retryableTransport
            }
            try await environment.retireSignalOwnership(
                quiescing.ownershipLease
            )
            activeSignalOwnershipLease = nil
            activeSignalOwnershipScope = nil
            self.terminalTeardown?.stage = .retired
        }
    }

    private func satisfyRetiredInstallationRequirementIfNeeded()
        async throws
    {
        guard let profile,
              var terminal = terminalTeardown,
              case .retired = terminal.stage,
              terminal.profileID == profile.id,
              terminal.runtimeGeneration == runtimeGeneration,
              !isStopped
        else {
            throw CompetitionRemoteFailure.unauthenticated
        }
        guard terminal.requiresRemoteInstallationRemoval,
              !terminal.remoteRemovalRequirementSatisfied
        else { return }
        try await installationCoordinator?.prepareForProfileTeardown(
            requireRemoteRemoval: true
        )
        guard self.profile?.id == terminal.profileID,
              self.terminalTeardown?.profileID == terminal.profileID,
              self.terminalTeardown?.runtimeGeneration
                == terminal.runtimeGeneration,
              !isStopped
        else {
            throw CompetitionRemoteFailure.unauthenticated
        }
        terminal.installationPreparationCompleted = true
        terminal.remoteRemovalRequirementSatisfied = true
        terminalTeardown = terminal
    }

    private func mergeDrainedObserverDeliveries(
        _ signals: [EnvironmentSignal],
        ownershipScope: EnvironmentSignalOwnershipScope,
        generation: UInt64
    ) throws {
        for signal in signals {
            guard signal.requiresCompletion,
                  signal.ownershipScope == ownershipScope
            else {
                throw EnvironmentSignalOwnershipError.inactiveOwner
            }
            if var existing = pendingObserverDeliveries[signal.id] {
                guard existing.ownershipScope == ownershipScope else {
                    throw EnvironmentSignalOwnershipError.inactiveOwner
                }
                existing.observedGeneration = generation
                pendingObserverDeliveries[signal.id] = existing
            } else {
                pendingObserverDeliveries[signal.id] =
                    PendingObserverDelivery(
                        signal: signal,
                        ownershipScope: ownershipScope,
                        observedGeneration: generation,
                        receipt: nil
                    )
            }
        }
    }

    private func terminalBlockedPublication() -> CompetitionPublication {
        latestPublication ?? unpublishedPublication(issues: [.storageUnavailable])
    }

    private func unpublishedPublication(
        issues: [CompetitionClientIssue]
    ) -> CompetitionPublication {
        CompetitionPublication(
            publicationRevision: publicationRevision,
            dashboard: CompetitionDashboard(
                competitions: [],
                awards: [],
                issues: issues,
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: .distantPast,
            timeZoneIdentifier: "UTC",
            source: .remoteParticipants
        )
    }

    private func stopRuntime() async -> RemoteCompetitionStoppedTasks {
        runtimeGeneration &+= 1
        healthAuthorizationIssue = nil
        let stoppedTasks = RemoteCompetitionStoppedTasks(
            signal: signalTask,
            realtime: realtimeTask,
            reconcileDrain: reconcileDrainTask,
            groupSync: groupSyncTask
        )
        stoppedTasks.signal?.cancel()
        stoppedTasks.realtime?.cancel()
        stoppedTasks.reconcileDrain?.cancel()
        stoppedTasks.groupSync?.cancel()
        signalTask = nil
        realtimeTask = nil
        reconcileDrainTask = nil
        reconcileRequested = false
        lastCleanRefreshAt = nil
        groupSyncTask = nil
        groupSync = nil
        boundaryTask?.cancel()
        boundaryTask = nil
        lastPublishInputs = nil
        latestChallenges = .empty
        latestReactions = []
        latestSleep = []
        latestMetrics = []
        scoredLeaders = RemoteScoredLeaders()
        ownSleepReadings = [:]
        practiceSleepReadings = [:]
        latestGroupMatches = []
        if stoppedTasks.realtime != nil {
            await realtimeClient.stop()
        }
        await notificationCoordinator.removeAll()
        mountedCompetitionIDs = []
        inviteRequests = nil
        photoCache = nil
        notificationCoordinator = .noop
        notificationPreferences = .unavailable
        observerDeliveryReceipts = .discarding
        activeSignalOwnershipLease = nil
        activeSignalOwnershipScope = nil
        await installationCoordinator?.stopListening()
        installationCoordinator = nil
        await runtime?.stop()
        runtime = nil
        lastMaterializations = [:]
        practiceRuntime = nil
        practiceJournals = []
        practiceIssues = []
        return stoppedTasks
    }

    private func startSignals() {
        guard terminalTeardown == nil, signalTask == nil else { return }
        let generation = runtimeGeneration
        signalTask = Task { [weak self, environment] in
            let signals = await environment.signals()
            for await signal in signals {
                guard !Task.isCancelled else { return }
                await self?.consume(signal, generation: generation)
            }
        }
    }

    private func startRealtime() {
        guard terminalTeardown == nil,
              realtimeTask == nil,
              let profile else { return }
        let generation = runtimeGeneration
        realtimeTask = Task { [weak self, realtimeClient] in
            let wakeUps = await realtimeClient.wakeUps(profile.id)
            for await wakeUp in wakeUps {
                guard !Task.isCancelled else { return }
                await self?.consumeRealtime(
                    wakeUp,
                    generation: generation
                )
            }
        }
    }

    private func consume(
        _ signal: EnvironmentSignal,
        generation: UInt64
    ) async {
        await withOperationGate {
            guard terminalTeardown == nil,
                  generation == runtimeGeneration,
                  !Task.isCancelled else {
                return
            }
            guard let activeSignalOwnershipScope else { return }
            if let signalOwnershipScope = signal.ownershipScope,
               signalOwnershipScope != activeSignalOwnershipScope {
                if signal.requiresCompletion,
                   pendingObserverDeliveries[signal.id] == nil {
                    pendingObserverDeliveries[signal.id] =
                        PendingObserverDelivery(
                            signal: signal,
                            ownershipScope: signalOwnershipScope,
                            observedGeneration: nil,
                            receipt: nil
                        )
                }
                return
            }
            if signal.requiresCompletion {
                guard let signalOwnershipScope = signal.ownershipScope else {
                    return
                }
                let existing = pendingObserverDeliveries[signal.id]
                guard existing?.ownershipScope == nil
                    || existing?.ownershipScope == signalOwnershipScope
                else {
                    return
                }
                guard signalOwnershipScope == activeSignalOwnershipScope else {
                    return
                }
                if var existing {
                    existing.observedGeneration = runtimeGeneration
                    pendingObserverDeliveries[signal.id] = existing
                } else {
                    pendingObserverDeliveries[signal.id] =
                        PendingObserverDelivery(
                            signal: signal,
                            ownershipScope: signalOwnershipScope,
                            observedGeneration: runtimeGeneration,
                            receipt: nil
                        )
                }
            }
            requestReconciliation(generation: generation)
        }
    }

    private func requestReconciliation(generation: UInt64) {
        reconcileRequested = true
        guard reconcileDrainTask == nil else { return }
        reconcileDrainTask = Task { [weak self] in
            await self?.drainReconciliation(generation: generation)
        }
    }

    private func drainReconciliation(generation: UInt64) async {
        while generation == runtimeGeneration, reconcileRequested, !Task.isCancelled {
            await withOperationGate {
                guard generation == runtimeGeneration else { return }
                guard reconcileRequested,
                      terminalTeardown == nil,
                      !Task.isCancelled else {
                    reconcileRequested = false
                    return
                }
                reconcileRequested = false
                _ = await performReconciliation()
            }
        }
        if generation == runtimeGeneration { reconcileDrainTask = nil }
    }

    private func completePendingObserverDeliveries(
        using publication: CompetitionPublication
    ) async {
        guard let activeSignalOwnershipScope else { return }
        for signalID in pendingObserverDeliveries.keys.sorted() {
            guard var pending = pendingObserverDeliveries[signalID]
            else { continue }
            guard pending.ownershipScope == activeSignalOwnershipScope,
                  pending.observedGeneration == runtimeGeneration
            else { continue }
            do {
                if try await observerDeliveryReceipts.contains(signalID) {
                    HealthKitDeliveryDiagnostic.receiptAlreadyStored.record()
                    guard canCompleteObserverDelivery(
                        signalID,
                        ownershipScope: pending.ownershipScope
                    ) else { continue }
                    if await environment.completeSignal(signalID) {
                        pendingObserverDeliveries[signalID] = nil
                    }
                    continue
                }
                if pending.receipt == nil {
                    pending.receipt = HealthKitObserverDeliveryReceipt(
                        signalID: pending.signal.id,
                        trigger: pending.signal.trigger,
                        processedAt: publication.evaluatedAt,
                        publicationRevision: publication.publicationRevision,
                        hadIssues: !publication.dashboard.issues.isEmpty
                    )
                    pendingObserverDeliveries[signalID] = pending
                }
                guard let receipt = pending.receipt else { continue }
                try await observerDeliveryReceipts.commit(receipt)
                HealthKitDeliveryDiagnostic.receiptStored.record()
                guard canCompleteObserverDelivery(
                    signalID,
                    ownershipScope: pending.ownershipScope
                ) else { continue }
                if await environment.completeSignal(signalID) {
                    pendingObserverDeliveries[signalID] = nil
                }
            } catch {
                HealthKitDeliveryDiagnostic.receiptPersistenceFailed.record()
            }
        }
    }

    private func canCompleteObserverDelivery(
        _ signalID: String,
        ownershipScope: EnvironmentSignalOwnershipScope
    ) -> Bool {
        guard !Task.isCancelled,
              !isStopped,
              activeSignalOwnershipScope == ownershipScope,
              let pending = pendingObserverDeliveries[signalID],
              pending.ownershipScope == ownershipScope,
              pending.observedGeneration == runtimeGeneration
        else {
            return false
        }
        return true
    }

    private func consumeRealtime(
        _ wakeUp: CompetitionRealtimeWakeUp,
        generation: UInt64
    ) async {
        guard terminalTeardown == nil,
              generation == runtimeGeneration,
              !Task.isCancelled else {
            return
        }
        if (wakeUp.serverCursorHint ?? 0) == 0 { friendsRevision &+= 1 }
        requestReconciliation(generation: generation)
    }

    private func withOperationGate<Value>(
        _ operation: () async throws -> Value
    ) async rethrows -> Value {
        await acquireOperationGate()
        do {
            let result = try await operation()
            releaseOperationGate()
            return result
        } catch {
            releaseOperationGate()
            throw error
        }
    }

    private func withCancellableOperationGate<Value>(
        _ operation: () async throws -> Value
    ) async throws -> Value {
        guard await acquireCancellableOperationGate() else {
            throw CancellationError()
        }
        do {
            try Task.checkCancellation()
            let result = try await operation()
            releaseOperationGate()
            return result
        } catch {
            releaseOperationGate()
            throw error
        }
    }

    private func withCancellableOperationGateIfActive<Value>(
        _ operation: () async -> Value
    ) async -> Value? {
        guard await acquireCancellableOperationGate() else { return nil }
        guard !Task.isCancelled else {
            releaseOperationGate()
            return nil
        }
        let result = await operation()
        releaseOperationGate()
        return result
    }

    private func acquireOperationGate() async {
        guard operationIsInProgress else {
            operationIsInProgress = true
            return
        }
        _ = await withCheckedContinuation {
            (continuation: CheckedContinuation<Bool, Never>) in
            operationWaiters.append(
                OperationWaiter(id: UUID(), continuation: continuation)
            )
        }
    }

    private func acquireCancellableOperationGate() async -> Bool {
        guard !Task.isCancelled else { return false }
        guard operationIsInProgress else {
            operationIsInProgress = true
            return true
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(returning: false)
                    return
                }
                operationWaiters.append(
                    OperationWaiter(
                        id: waiterID,
                        continuation: continuation
                    )
                )
            }
        } onCancel: {
            Task { await self.cancelOperationWaiter(waiterID) }
        }
    }

    private func cancelOperationWaiter(_ waiterID: UUID) {
        guard let index = operationWaiters.firstIndex(where: {
            $0.id == waiterID
        }) else { return }
        operationWaiters.remove(at: index).continuation.resume(
            returning: false
        )
    }

    private func releaseOperationGate() {
        guard !operationWaiters.isEmpty else {
            operationIsInProgress = false
            return
        }
        operationWaiters.removeFirst().continuation.resume(returning: true)
    }

    private func publish(
        materializations: [RemoteCompetitionMaterialization],
        issues: [CompetitionClientIssue]
    ) -> CompetitionPublication {
        publish(
            dashboard: CompetitionDashboard(
                competitions: [],
                awards: [],
                issues: Self.deduplicated(issues),
                hiddenTerminalCompetitionCount: 0
            ),
            evaluatedAt: .distantPast,
            timeZoneIdentifier: "UTC"
        )
    }

    private func publish(
        materializations: [RemoteCompetitionMaterialization],
        profile: AuthenticatedProfile,
        issues: [CompetitionClientIssue],
        knownCompetitionIDs: Set<CompetitionID>?,
        freshCompetitionIDs: Set<CompetitionID> = [],
        isSaved: Bool = false
    ) async -> CompetitionPublication {
        let context = await environment.context()
        var dashboard = RemoteCompetitionProjector.dashboard(
            materializations: materializations,
            profile: profile,
            context: context,
            issues: Self.deduplicated(issues + practiceIssues),
            challenges: latestChallenges,
            reactions: latestReactions,
            metrics: latestMetrics,
            sleep: latestSleep,
            sleepReadings: ownSleepReadings
        )
        let metricsByMatch = Dictionary(latestMetrics.map { ($0.competitionID, $0.metrics) }) { first, _ in first }
        let sleepByMatch = Dictionary(latestSleep.map { ($0.competitionID, $0) }) { first, _ in first }
        dashboard.groupMatches = latestGroupMatches.compactMap { match in
            let metrics = metricsByMatch[match.id] ?? (sleepByMatch[match.id] != nil ? .all : .threeRings)
            return match.presentation(
                viewer: profile.id,
                now: context.instant.wallDate,
                metrics: metrics,
                sleep: sleepByMatch[match.id]
            )
        }
        let practiceByID = Dictionary(
            practiceJournals.map { ($0.projection.competition.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let practicePresentations = LocalCompetitionProjector.practicePresentations(
            journals: practiceJournals,
            context: context,
            configuration: .live,
            ownerDisplayName: profile.displayName
        ).map { item -> CompetitionPresentation in
            let metrics = PracticeMetricsStore.metrics(for: item.id)
            guard !metrics.isDefaultRings else { return item }
            var botSleepNights: [Int: Double]?
            if metrics.includesSleep,
               let plan = practiceByID[item.id]?.projection.competition.opponentPlan {
                let mode = BotMode(rawValue: plan.difficulty.rawValue) ?? .pacer
                let nights = CompetitionMetrics.botSleepWeekBasisPoints(seed: plan.seed, mode: mode)
                let through: Int = switch item.lifecycle {
                case let .active(day): day
                case .endsToday, .tallying, .completed, .archived: 7
                default: 0
                }
                if through > 0 {
                    var mapped: [Int: Double] = [:]
                    for ordinal in 1...min(through, 7) {
                        mapped[ordinal] = Double(nights[ordinal - 1]) / 100
                    }
                    botSleepNights = mapped
                }
            }
            return item.applyingMetrics(
                metrics,
                readings: practiceSleepReadings[item.id.rawValue] ?? [:],
                practiceBotSleepNights: botSleepNights
            )
        }
        let publication = publish(
            dashboard: dashboard.addingPractice(practicePresentations).keepingFailedCompetitions(
                from: latestPublication?.dashboard,
                now: context.instant.wallDate
            ),
            evaluatedAt: context.instant.wallDate,
            timeZoneIdentifier: context.timeZoneIdentifier
        )
        lastPublishInputs = (materializations, issues, knownCompetitionIDs)
        let practiceWake = await practiceRuntime?.nextWake(
            in: practiceJournals,
            context: context
        ).map { max($0, context.instant.wallDate.addingTimeInterval(60)) }
        scheduleBoundaryRepublish(
            at: [
                publication.dashboard.nextHomeBoundary(after: context.instant.wallDate),
                practiceWake,
                PracticeMatch.nextPacerReveal(
                    journals: practiceJournals,
                    now: context.instant.wallDate
                ),
            ].compactMap { $0 }.min()
        )
        let materializedIDs = Set(materializations.map {
            CompetitionID($0.descriptor.competitionID)
        })
        if let knownCompetitionIDs {
            mountedCompetitionIDs = knownCompetitionIDs
        } else {
            mountedCompetitionIDs.formUnion(materializedIDs)
        }
        let previousLeaders = scoredLeaders.previous
        scoredLeaders.observe(dashboard, freshIDs: isSaved ? nil : freshCompetitionIDs)
        guard !isSaved else { return publication }
        await notificationCoordinator.submit(
            RemoteCompetitionProjector.notificationSnapshot(
                publication: publication,
                materializations: materializations,
                profile: profile,
                context: context,
                knownCompetitionIDs: knownCompetitionIDs,
                freshCompetitionIDs: freshCompetitionIDs,
                previousLeaders: previousLeaders
            )
        )
        await liveActivities?.submit(publication, knownCompetitionIDs: knownCompetitionIDs)
        if let knownCompetitionIDs {
            let unsynced = Set(knownCompetitionIDs.subtracting(materializedIDs).map(\.rawValue))
            await widgetSnapshots.write(
                CompetitionWidgetSnapshot(dashboard: publication.dashboard), unsynced
            )
        }
        return publication
    }

    private func scheduleBoundaryRepublish(at wake: Date?) {
        boundaryTask?.cancel()
        boundaryTask = nil
        guard let wake else { return }
        let generation = runtimeGeneration
        boundaryTask = Task { [weak self, environment] in
            do {
                try await environment.wait(until: wake)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.republishAtBoundary(generation: generation)
        }
    }

    private func republishAtBoundary(generation: UInt64) async {
        await withOperationGate {
            guard generation == runtimeGeneration,
                  terminalTeardown == nil,
                  !isStopped,
                  profile != nil,
                  lastPublishInputs != nil
            else {
                return
            }
            await refreshPractice(.dayBoundary)
            _ = await republishLastInputs()
        }
    }

    private func publish(
        dashboard: CompetitionDashboard,
        evaluatedAt: Date,
        timeZoneIdentifier: String
    ) -> CompetitionPublication {
        guard publicationRevision < UInt64.max else {
            return latestPublication ?? CompetitionPublication(
                publicationRevision: UInt64.max,
                dashboard: dashboard,
                evaluatedAt: evaluatedAt,
                timeZoneIdentifier: timeZoneIdentifier,
                source: .remoteParticipants,
                friendsRevision: friendsRevision
            )
        }
        publicationRevision += 1
        let publication = CompetitionPublication(
            publicationRevision: publicationRevision,
            dashboard: dashboard,
            evaluatedAt: evaluatedAt,
            timeZoneIdentifier: timeZoneIdentifier,
            source: .remoteParticipants,
            friendsRevision: friendsRevision
        )
        latestPublication = publication
        hub?.publish(publication)
        return publication
    }

    private static func deduplicated(
        _ issues: [CompetitionClientIssue]
    ) -> [CompetitionClientIssue] {
        var result: [CompetitionClientIssue] = []
        for issue in issues where !result.contains(issue) {
            result.append(issue)
        }
        return result
    }
}

extension RemoteCompetitionRuntimeOutcome {
    var hasRetryableFailure: Bool {
        failures.contains {
            $0.failure == .discoveryUnavailable || $0.failure == .unauthenticated
        }
            || discoveryFailure == .discoveryUnavailable
            || discoveryFailure == .unauthenticated
    }

    var hasSyncFailure: Bool {
        discoveryFailure != nil
            || failures.contains { $0.failure != .cancelled }
    }

    func reconciled(
        previous: [CompetitionID: RemoteCompetitionMaterialization]
    ) -> (
        materializations: [RemoteCompetitionMaterialization],
        failedIDs: [CompetitionID],
        lastGood: [CompetitionID: RemoteCompetitionMaterialization]
    ) {
        let cancelled = failures.filter { $0.failure == .cancelled }
        let failedIDs = failures.filter { $0.failure != .cancelled }
            .map(\.competitionID)
            .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
        let materializations = successfulCompetitions
            + cancelled.compactMap { previous[$0.competitionID] }
        let lastGood = previous.filter { failedIDs.contains($0.key) }.merging(
            materializations.map { (CompetitionID($0.descriptor.competitionID), $0) }
        ) { _, new in new }
        return (materializations, failedIDs, lastGood)
    }
}

struct RemoteCompetitionParticipantPresentation: Equatable, Sendable {
    let ownerName: String
    let opponentName: String
    let opponentID: UUID?
}

func remoteCompetitionParticipantPresentation(
    descriptor: CompetitionDescriptor,
    profile: AuthenticatedProfile
) -> RemoteCompetitionParticipantPresentation {
    let ownerName = descriptor.participants
        .first { $0.profileID == profile.id }?.profile.displayName
        ?? profile.displayName
    let opponent = descriptor.participants.first { $0.profileID != profile.id }
    return RemoteCompetitionParticipantPresentation(
        ownerName: ownerName,
        opponentName: opponent?.profile.displayName ?? "Someone",
        opponentID: opponent?.profileID
    )
}

struct RemoteScoredLeaders {
    private(set) var previous: [CompetitionID: NotificationEmissionLeader] = [:]

    mutating func observe(_ dashboard: CompetitionDashboard, freshIDs: Set<CompetitionID>?) {
        for match in dashboard.competitions where !match.metrics.isDefaultRings
            && (freshIDs?.contains(match.id) ?? true) && match.lifecycle.isUnderway {
            let margin = competitionDisplayedMargin(
                userPoints: match.userPoints, opponentPoints: match.opponentPoints
            )
            if margin != 0 {
                previous[match.id] = margin > 0 ? .owner : .opponent
            }
        }
    }
}

enum RemoteCompetitionProjector {
    static func dashboard(
        materializations: [RemoteCompetitionMaterialization],
        profile: AuthenticatedProfile,
        context: CompetitionEnvironmentContext,
        issues: [CompetitionClientIssue],
        challenges: CompetitionChallengeList = .empty,
        reactions: [CompetitionReactionRecord] = [],
        metrics: [CompetitionMetricsRecord] = [],
        sleep: [CompetitionSleepMatch] = [],
        sleepReadings: [UUID: [Int: CompetitionSleepReading]] = [:]
    ) -> CompetitionDashboard {
        let reactionsByMatch = Dictionary(grouping: reactions, by: \.competitionID)
        let metricsByMatch = Dictionary(metrics.map { ($0.competitionID, $0.metrics) }) { first, _ in first }
        let sleepByMatch = Dictionary(sleep.map { ($0.competitionID, $0) }) { first, _ in first }
        func applyingMetrics(_ item: CompetitionPresentation) -> CompetitionPresentation {
            let matchSleep = sleepByMatch[item.id.rawValue]
            let matchMetrics = metricsByMatch[item.id.rawValue] ?? (matchSleep != nil ? .all : .threeRings)
            guard !matchMetrics.isDefaultRings || matchSleep != nil else { return item }
            return item.applyingMetrics(
                matchMetrics,
                sleep: matchSleep,
                viewer: profile.id,
                readings: sleepReadings[item.id.rawValue] ?? [:]
            )
        }
        let materialized = materializations.compactMap { materialization in
            var item = presentation(
                from: materialization,
                profile: profile,
                context: context,
                closesLapsedChallenges: true
            )
            item?.reactions = (reactionsByMatch[materialization.descriptor.competitionID] ?? [])
                .map {
                    CompetitionReaction(
                        target: $0.target,
                        kind: $0.kind,
                        isFromYou: $0.authorProfileID == profile.id,
                        updatedAt: $0.updatedAt
                    )
                }
                .sorted { $0.updatedAt > $1.updatedAt }
            return item.map(applyingMetrics)
        }
        let all = (materialized + challengePresentations(
            challenges,
            excluding: Set(materialized.map(\.id)),
            profile: profile,
            context: context
        ).map(applyingMetrics)).sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
        let visible = all.filter {
            competitionIsRetainedOnDashboard($0.lifecycle, now: context.instant.wallDate)
        }
        return CompetitionDashboard(
            competitions: visible,
            awards: awards(from: visible),
            issues: issues,
            hiddenTerminalCompetitionCount: all.count - visible.count
        )
    }

    static func challengePresentations(
        _ challenges: CompetitionChallengeList,
        excluding materializedIDs: Set<CompetitionID>,
        profile: AuthenticatedProfile,
        context: CompetitionEnvironmentContext
    ) -> [CompetitionPresentation] {
        let now = context.instant.wallDate
        func presentation(
            _ id: UUID,
            other: AuthenticatedProfile,
            lifecycle: CompetitionLifecyclePresentation,
            timeZoneIdentifier: String
        ) -> CompetitionPresentation? {
            guard !materializedIDs.contains(CompetitionID(id)) else { return nil }
            return CompetitionPresentation(
                id: CompetitionID(id),
                ownerDisplayName: profile.displayName,
                opponentDisplayName: other.displayName,
                opponentIdentity: RemoteCompetitionOpponentIdentity.identity(for: other.id),
                lifecycle: lifecycle,
                acceptedConfiguration: nil,
                userPoints: 0,
                opponentPoints: 0,
                days: [],
                currentDayOrdinal: nil,
                lastRefresh: nil,
                tally: nil,
                terminalResult: nil,
                evaluatedAt: now,
                timeZoneIdentifier: timeZoneIdentifier
            )
        }
        let incoming = challenges.incoming.filter { $0.expiresAt > now }.compactMap {
            presentation(
                $0.competitionID,
                other: $0.sender,
                lifecycle: .pending(direction: .incoming, createdAt: $0.createdAt, expiresAt: $0.expiresAt),
                timeZoneIdentifier: $0.timeZoneIdentifier
            )
        }
        let closed = challenges.closed
            .filter { $0.closedAt > now.addingTimeInterval(-competitionClosedChallengeRetention) }
            .compactMap { row -> CompetitionPresentation? in
                presentation(
                    row.competitionID,
                    other: row.other,
                    lifecycle: row.kind == .declined
                        ? .declined(at: row.closedAt, direction: .outgoing)
                        : .cancelled(at: row.closedAt),
                    timeZoneIdentifier: context.timeZoneIdentifier
                )
            }
        return incoming + closed
    }

    static func notificationSnapshot(
        publication: CompetitionPublication,
        materializations: [RemoteCompetitionMaterialization],
        profile: AuthenticatedProfile,
        context: CompetitionEnvironmentContext,
        knownCompetitionIDs: Set<CompetitionID>?,
        freshCompetitionIDs: Set<CompetitionID>? = nil,
        previousLeaders: [CompetitionID: NotificationEmissionLeader] = [:]
    ) -> CompetitionNotificationPlanningSnapshot {
        let scored = Dictionary(
            publication.dashboard.competitions.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let competitions = materializations.compactMap { materialization in
            let id = CompetitionID(materialization.descriptor.competitionID)
            return notificationCompetition(
                from: materialization,
                profile: profile,
                context: context,
                isFresh: freshCompetitionIDs?.contains(id) ?? true,
                scored: scored[id],
                previousLeader: previousLeaders[id]
            )
        }.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
        return CompetitionNotificationPlanningSnapshot(
            publicationRevision: publication.publicationRevision,
            evaluatedAt: context.instant.wallDate,
            timeZoneIdentifier: context.timeZoneIdentifier,
            competitions: competitions,
            knownCompetitionIDs: knownCompetitionIDs.map {
                $0.union(publication.dashboard.groupMatches.map(\.id))
            },
            groupMatches: publication.dashboard.groupMatches
        )
    }

    static func notificationCompetition(
        from materialization: RemoteCompetitionMaterialization,
        profile: AuthenticatedProfile,
        context: CompetitionEnvironmentContext,
        isFresh: Bool = true,
        scored: CompetitionPresentation? = nil,
        previousLeader: NotificationEmissionLeader? = nil
    ) -> CompetitionNotificationCompetitionSnapshot? {
        guard let projected = scored ?? presentation(
            from: materialization,
            profile: profile,
            context: context
        ) else {
            return nil
        }
        var snapshot = CompetitionNotificationCompetitionSnapshot(
            id: projected.id,
            opponentIdentity: projected.opponentIdentity,
            opponentDisplayName: projected.opponentDisplayName,
            lifecycle: LocalCompetitionProjector.notificationLifecycle(projected.lifecycle),
            schedule: materialization.journal.projection.competition.schedule,
            ownerPoints: projected.userPoints,
            opponentPoints: projected.opponentPoints,
            days: projected.days.map {
                CompetitionNotificationDaySnapshot(
                    ordinal: $0.ordinal,
                    ownerAcceptedPoints: $0.ownerAcceptedPoints,
                    opponentRevealedPoints: $0.opponentRevealedPoints
                )
            },
            currentDayOrdinal: projected.currentDayOrdinal,
            latestRefresh: .completed,
            evaluationFreshness: isFresh
                ? .freshCompletedRefresh(
                    attemptID: "remote-reconciliation-v1:\(materialization.descriptor.serverCursor)",
                    readAt: context.instant.wallDate
                )
                : .notFresh,
            terminalResult: projected.terminalResult.map {
                CompetitionNotificationTerminalSnapshot(
                    ownerPoints: $0.userPoints,
                    opponentPoints: $0.opponentPoints,
                    outcome: $0.outcome
                )
            },
            emissionHistory: materialization.journal.projection
                .notificationEmissions,
            evaluatedAt: context.instant.wallDate,
            timeZoneIdentifier: projected.timeZoneIdentifier,
            whatItTakes: competitionWhatItTakes(projected)
        )
        if !projected.metrics.isDefaultRings {
            let projection = materialization.journal.projection
            snapshot.remoteScoreBasis = RemoteNotificationScoreBasis(
                ledgers: projection.remoteScoreLedgers,
                lifecycle: projection.competition.lifecycle,
                metrics: projected.metrics,
                previousLeader: previousLeader
            )
        }
        return snapshot
    }

    static func notificationCompetition(
        reloading loaded: LoadedCompetitionJournal,
        profileID: UUID,
        baseline: CompetitionNotificationCompetitionSnapshot
    ) -> CompetitionNotificationCompetitionSnapshot {
        let projection = loaded.projection
        if baseline.remoteScoreBasis != nil {
            return baseline.replacingEmissionHistory(projection.notificationEmissions)
        }
        let competition = projection.competition
        let opponentID = competition.remoteConfiguration?.remote.profileID
        let terminal = LocalCompetitionProjector.terminalPresentation(for: competition.lifecycle)
        let schedule = competition.schedule
        let days = schedule.map {
            dayPresentations(
                schedule: $0,
                projection: projection,
                ownerID: profileID,
                remoteID: opponentID,
                now: baseline.evaluatedAt,
                terminal: terminal
            )
        } ?? []
        let ownerPoints = projection.remoteScoreLedgers[profileID]
            .map { Double($0.totalAcceptedCentiPoints) / 100 } ?? 0
        let opponentPoints = opponentID.flatMap {
            projection.remoteScoreLedgers[$0]
        }.map { Double($0.totalAcceptedCentiPoints) / 100 } ?? 0
        return CompetitionNotificationCompetitionSnapshot(
            id: competition.id,
            opponentIdentity: opponentID.map {
                RemoteCompetitionOpponentIdentity.identity(for: $0)
            } ?? baseline.opponentIdentity,
            opponentDisplayName: baseline.opponentDisplayName,
            lifecycle: LocalCompetitionProjector.notificationLifecycle(
                LocalCompetitionProjector.lifecyclePresentation(
                    competition.lifecycle,
                    direction: loaded.journal.genesis.direction
                )
            ),
            schedule: schedule,
            ownerPoints: terminal?.userPoints ?? ownerPoints,
            opponentPoints: terminal?.opponentPoints ?? opponentPoints,
            days: days.map {
                CompetitionNotificationDaySnapshot(
                    ordinal: $0.ordinal,
                    ownerAcceptedPoints: $0.ownerAcceptedPoints,
                    opponentRevealedPoints: $0.opponentRevealedPoints
                )
            },
            currentDayOrdinal: LocalCompetitionProjector.currentDayOrdinal(
                schedule: schedule,
                now: baseline.evaluatedAt
            ),
            latestRefresh: baseline.latestRefresh,
            evaluationFreshness: baseline.evaluationFreshness,
            terminalResult: terminal.map {
                CompetitionNotificationTerminalSnapshot(
                    ownerPoints: $0.userPoints,
                    opponentPoints: $0.opponentPoints,
                    outcome: $0.outcome
                )
            },
            emissionHistory: projection.notificationEmissions,
            evaluatedAt: baseline.evaluatedAt,
            timeZoneIdentifier: schedule?.calendar.timeZoneIdentifier
                ?? baseline.timeZoneIdentifier,
            whatItTakes: baseline.whatItTakes
        )
    }

    private static func presentation(
        from materialization: RemoteCompetitionMaterialization,
        profile: AuthenticatedProfile,
        context: CompetitionEnvironmentContext,
        closesLapsedChallenges: Bool = false
    ) -> CompetitionPresentation? {
        let projection = materialization.journal.projection
        let competition = projection.competition
        var lifecycle = LocalCompetitionProjector.lifecyclePresentation(
            competition.lifecycle,
            direction: materialization.journal.journal.genesis.direction
        )
        if closesLapsedChallenges,
           case let .pending(direction, _, expiresAt?) = lifecycle,
           expiresAt <= context.instant.wallDate {
            lifecycle = .expired(at: expiresAt, direction: direction)
        }
        let participantPresentation = remoteCompetitionParticipantPresentation(
            descriptor: materialization.descriptor,
            profile: profile
        )
        let ownerName = participantPresentation.ownerName
        let opponentName = participantPresentation.opponentName
        let opponentID = participantPresentation.opponentID
        let terminal = LocalCompetitionProjector.terminalPresentation(for: competition.lifecycle)
        let schedule = competition.schedule
        let activity = materialization.ownerActivity
        let days = schedule.map {
            dayPresentations(
                schedule: $0,
                projection: projection,
                ownerID: profile.id,
                remoteID: opponentID,
                now: context.instant.wallDate,
                terminal: terminal,
                ownerActivity: activity,
                ringBackfill: materialization.ringBackfill ?? [:]
            )
        } ?? []
        let ownerPoints = projection.remoteScoreLedgers[profile.id]
            .map { Double($0.totalAcceptedCentiPoints) / 100 } ?? 0
        let opponentPoints = opponentID.flatMap {
            projection.remoteScoreLedgers[$0]
        }.map { Double($0.totalAcceptedCentiPoints) / 100 } ?? 0
        return CompetitionPresentation(
            id: competition.id,
            ownerDisplayName: ownerName,
            opponentDisplayName: opponentName,
            opponentIdentity: opponentID.map {
                RemoteCompetitionOpponentIdentity.identity(for: $0)
            } ?? "remote-profile:v1:pending",
            lifecycle: lifecycle,
            acceptedConfiguration: schedule.map {
                CompetitionAcceptedPresentation(
                    schedule: $0,
                    difficulty: .balanced
                )
            },
            userPoints: terminal?.userPoints ?? ownerPoints,
            opponentPoints: terminal?.opponentPoints ?? opponentPoints,
            days: days,
            currentDayOrdinal: LocalCompetitionProjector.currentDayOrdinal(
                schedule: schedule,
                now: context.instant.wallDate
            ),
            lastRefresh: activity.map {
                CompetitionRefreshPresentation(
                    trigger: .reconciliationProbe,
                    attemptedAt: $0.checkedAt,
                    readAt: $0.checkedAt,
                    status: $0.checkFailure.map { .failed(reason: $0) } ?? .completed
                )
            },
            tally: tallyPresentation(
                competition: competition,
                projection: projection,
                ownerID: profile.id,
                opponentID: opponentID
            ),
            terminalResult: terminal,
            evaluatedAt: context.instant.wallDate,
            timeZoneIdentifier: schedule?.calendar.timeZoneIdentifier
                ?? context.timeZoneIdentifier,
            lastSuccessfulFullWindowRefreshAt: activity?.readAt,
            opponentUpdatedAt: opponentID.flatMap {
                projection.remoteLatestRecordedAt[$0]
            },
            rematchParentID: materialization.descriptor.rematchParentID
                .map(CompetitionID.init)
        )
    }

    private static func dayPresentations(
        schedule: CompetitionSchedule,
        projection: CompetitionReplayProjection,
        ownerID: UUID,
        remoteID: UUID?,
        now: Date,
        terminal: CompetitionTerminalPresentation?,
        ownerActivity: RemoteOwnerActivity? = nil,
        ringBackfill: [Int64: [Int]] = [:]
    ) -> [CompetitionDayPresentation] {
        guard let days = try? schedule.calendar.sevenDayWindow(
            startingOn: schedule.startDay
        ) else { return [] }
        return days.enumerated().map { offset, day in
            let ordinal = offset + 1
            let start = try? schedule.calendar.startOfDay(day)
            let end = try? schedule.calendar.startOfDay(
                schedule.calendar.day(after: day)
            )
            let future = start.map { now < $0 } ?? true
            let isToday = !future && end.map { now < $0 } == true
            let activityDay = ownerActivity?.days.first { $0.ordinal == ordinal }
            let owner = projection.remoteScoreLedgers[ownerID].flatMap {
                try? $0.visibleEntry(forActiveDayOrdinal: ordinal)
            }
            let remote = remoteID.flatMap {
                profileID in
                projection.remoteScoreLedgers[profileID].flatMap {
                    try? $0.visibleEntry(forActiveDayOrdinal: ordinal)
                }
            }
            let availability: CompetitionOwnerAvailability
            if future {
                availability = .notYetOccurred
            } else if activityDay?.latestSnapshot != nil
                        || owner?.acceptedCentiPoints != nil {
                availability = .observed
            } else if let reason = owner?.availabilityReason,
                      reason != "sourceDataUnavailable" {
                availability = .unavailable(
                    reason: ActivityUnavailableReason(rawValue: reason)
                        ?? .invalidSourceData
                )
            } else if isToday {
                availability = .notSyncedYet
            } else {
                availability = .missing
            }
            let acceptedSnapshot = activityDay?.acceptedClientRevision != nil
                && activityDay?.acceptedClientRevision == owner?.clientRevision
                ? activityDay?.acceptedSnapshot : nil
            var presentation = CompetitionDayPresentation(
                day: day,
                ordinal: ordinal,
                ownerAcceptedPoints: owner?.acceptedCentiPoints.map {
                    Double($0) / 100
                },
                ownerLatestAvailability: availability,
                opponentRevealedPoints: future && terminal == nil
                    ? nil
                    : remote?.acceptedCentiPoints.map { Double($0) / 100 },
                opponentReportedNoData: !(future && terminal == nil)
                    && remote != nil && remote?.acceptedCentiPoints == nil,
                ownerAcceptedSnapshot: acceptedSnapshot,
                ownerLatestSnapshot: activityDay?.latestSnapshot,
                scoringPolicy: .remoteWireV1
            )
            if terminal == nil, let pending = activityDay?.pendingClientRevision,
               pending > (owner?.clientRevision ?? 0), activityDay?.pendingSnapshot != nil {
                presentation.hasPendingRingUpload = true
            }
            presentation.ownerRingPoints = competitionRingPoints(owner, backfill: ringBackfill)
            presentation.opponentRingPoints = future && terminal == nil
                ? nil
                : competitionRingPoints(remote, backfill: ringBackfill)
            return presentation
        }
    }

    private static func tallyPresentation(
        competition: Competition,
        projection: CompetitionReplayProjection,
        ownerID: UUID,
        opponentID: UUID?
    ) -> CompetitionTallyPresentation? {
        guard case .tallying = competition.lifecycle,
              let configuration = competition.remoteConfiguration
        else { return nil }
        func missingDays(_ id: UUID?) -> Set<Int> {
            let ledger = id.flatMap { projection.remoteScoreLedgers[$0] }
            return Set((1...7).filter { day in
                guard let row = ledger.flatMap({
                    try? $0.visibleEntry(forActiveDayOrdinal: day)
                }) else { return true }
                return id == ownerID
                    && row.availabilityReason == "sourceDataUnavailable"
            })
        }
        return CompetitionTallyPresentation(
            attention: remoteTallyAttention(
                ownerMissing: missingDays(ownerID),
                opponentMissing: missingDays(opponentID),
                ownerAttestedStable: projection
                    .remoteWindowAttestations[ownerID]?.basis == .stable
            ),
            consecutiveStableCompleteReads: 0,
            stabilityStart: nil,
            bestAvailableDeadline: configuration.bestAvailableDeadline
        )
    }

    static func remoteTallyAttention(
        ownerMissing: Set<Int>,
        opponentMissing: Set<Int>,
        ownerAttestedStable: Bool
    ) -> CompetitionTallyAttention {
        if !ownerAttestedStable, !ownerMissing.isEmpty {
            return .incomplete(missingOrdinals: ownerMissing, unavailableOrdinals: [])
        }
        if !opponentMissing.isEmpty { return .opponentPlanUnavailable }
        return ownerAttestedStable ? .awaitingOpponentCheck : .awaitingStability
    }

    static func awards(
        from presentations: [CompetitionPresentation]
    ) -> [CompetitionAward] {
        presentations.compactMap { presentation -> CompetitionAward? in
            guard let terminal = presentation.terminalResult,
                  terminal.outcome == .win else { return nil }
            return CompetitionAward(
                id: "remote-competition-award:v1:\(presentation.id.rawValue.uuidString.lowercased()):victory",
                competitionID: presentation.id,
                awardedAt: terminal.completedAt,
                friendDisplayName: presentation.opponentDisplayName,
                opponentIdentity: presentation.opponentIdentity
            )
        }.sortedNewestFirst()
    }
}

func competitionRingPoints(
    _ row: RemoteAcceptedScoreRow?,
    backfill: [Int64: [Int]]
) -> [Double]? {
    guard let row else { return nil }
    return (row.ringBasisPoints ?? backfill[row.serverSequence])?.map { Double($0) / 100 }
}

struct HealthKitObserverDeliveryReceipt: Equatable, Sendable {
    let signalID: String
    let trigger: ActivityRefreshTrigger
    let processedAt: Date
    let publicationRevision: UInt64
    let hadIssues: Bool
}

struct HealthKitObserverDeliveryReceiptClient: Sendable {
    let contains: @Sendable (_ signalID: String) async throws -> Bool
    let commit: @Sendable (
        HealthKitObserverDeliveryReceipt
    ) async throws -> Void

    init(
        contains: @escaping @Sendable (String) async throws -> Bool = {
            _ in false
        },
        commit: @escaping @Sendable (
            HealthKitObserverDeliveryReceipt
        ) async throws -> Void
    ) {
        self.contains = contains
        self.commit = commit
    }

    static func processLifetime() -> Self {
        let committed = CommittedSignalIDs()
        return Self(
            contains: { await committed.contains($0) },
            commit: { await committed.insert($0.signalID) }
        )
    }

    static let discarding = Self(commit: { _ in })
}

private actor CommittedSignalIDs {
    private var ids: Set<String> = []
    func contains(_ id: String) -> Bool { ids.contains(id) }
    func insert(_ id: String) { ids.insert(id) }
}
