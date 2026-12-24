import ComposableArchitecture
import Foundation

private actor AppProfileTransitionGate {
    private var isHeld = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func run<Value: Sendable>(
        _ operation: @Sendable () async throws -> Value
    ) async rethrows -> Value {
        await acquire()
        defer { release() }
        return try await operation()
    }

    private func acquire() async {
        guard isHeld else {
            isHeld = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        guard !waiters.isEmpty else {
            isHeld = false
            return
        }
        waiters.removeFirst().resume()
    }
}

@Reducer
struct AppFeature {
    @ObservableState
    struct State: Equatable {
        enum Phase: Equatable, Sendable {
            case launching
            case signedOut
            case bootstrappingProfile
            case settingUpProfile
            case authenticated
            case tearingDown
            case launchFailure
        }

        var phase: Phase
        var account: AccountFeature.State
        var mainTab: MainTabFeature.State?
        var profile: AuthenticatedProfile?
        var profileStoragePaths: AuthenticatedProfileStoragePaths?
        var pendingTeardown: PendingTeardown?
        var authEpoch: UInt64
        var isAuthenticationMonitoring: Bool
        var pendingChallengeSequence: UInt64?
        var newAccountClaimLinksThrough: UInt64?
        var isNewAccount = false
        var needsProfileCheck = false

        var hasPendingChallenge: Bool { pendingChallengeSequence != nil }

        init(
            phase: Phase = .launching,
            account: AccountFeature.State = AccountFeature.State(
                mode: .signedOut
            ),
            mainTab: MainTabFeature.State? = nil,
            profile: AuthenticatedProfile? = nil,
            profileStoragePaths: AuthenticatedProfileStoragePaths? = nil,
            pendingTeardown: PendingTeardown? = nil,
            authEpoch: UInt64 = 0,
            isAuthenticationMonitoring: Bool = false
        ) {
            self.phase = phase
            self.account = account
            self.mainTab = mainTab
            self.profile = profile
            self.profileStoragePaths = profileStoragePaths
            self.pendingTeardown = pendingTeardown
            self.authEpoch = authEpoch
            self.isAuthenticationMonitoring = isAuthenticationMonitoring
        }

        static func signedOut(epoch: UInt64) -> Self {
            Self(
                phase: .signedOut,
                account: AccountFeature.State(mode: .signedOut),
                authEpoch: epoch
            )
        }

        static func authenticated(
            profile: AuthenticatedProfile,
            epoch: UInt64
        ) -> Self {
            Self(
                phase: .authenticated,
                account: AccountFeature.State(
                    mode: .authenticated,
                    displayName: profile.displayName
                ),
                mainTab: MainTabFeature.State(
                    competition: CompetitionFeature.State(ownProfile: profile)
                ),
                profile: profile,
                authEpoch: epoch
            )
        }
    }

    enum SessionResponse: Equatable, Sendable {
        case success(AuthenticationSession?)
        case failure(AuthenticationClientFailure)
    }

    enum SignInResponse: Equatable, Sendable {
        case success(AuthenticationSession)
        case failure(AuthenticationClientFailure)
    }

    enum ProfileResponse: Equatable, Sendable {
        case success(AuthenticatedProfile)
        case failure(AuthenticationClientFailure)
    }

    enum AccountDeletionResponse: Equatable, Sendable {
        case success
        case failure(AuthenticationClientFailure)
    }

    enum ProfileStorageResponse: Equatable, Sendable {
        case success(AuthenticatedProfileStoragePaths)
        case failure(AuthenticatedProfileStorageFailure)
    }

    enum TeardownReason: Equatable, Sendable {
        case userRequested
        case sessionEnded
        case accountDeleted
        case restoredWithoutSession
        case cancelledAuthentication
        case profileConflict
    }

    struct PendingTeardown: Equatable, Sendable {
        enum Stage: Equatable, Sendable {
            case prepareRuntime
            case removeProfileStorage
            case finishUserSignOut
            case retireAuthentication
        }

        var reason: TeardownReason
        let profileID: UUID?
        let stopRuntime: Bool
        var stage: Stage
        var isRunning: Bool
    }

    enum Action: Equatable, Sendable {
        case task
        case stop
        case restoreSessionResponse(epoch: UInt64, SessionResponse)
        case savedProfileRestored(epoch: UInt64, AuthenticatedProfile)
        case profileCheckResponse(epoch: UInt64, ProfileResponse)
        case signInResponse(epoch: UInt64, SignInResponse)
        case bootstrapProfileResponse(epoch: UInt64, ProfileResponse)
        case updateProfileResponse(epoch: UInt64, ProfileResponse)
        case accountDeletionResponse(
            epoch: UInt64,
            AccountDeletionResponse
        )
        case profileStorageResponse(
            epoch: UInt64,
            profile: AuthenticatedProfile,
            ProfileStorageResponse
        )
        case authenticationEvent(AuthenticationEvent)
        case teardownStageCompleted(
            epoch: UInt64,
            reason: TeardownReason,
            stage: PendingTeardown.Stage
        )
        case teardownCompleted(epoch: UInt64, reason: TeardownReason)
        case teardownFailed(
            epoch: UInt64,
            reason: TeardownReason,
            stage: PendingTeardown.Stage,
            failure: AuthenticatedProfileStorageFailure
        )
        case routeReceived(CompetitionRouteEnvelope)
        case account(AccountFeature.Action)
        case mainTab(MainTabFeature.Action)
    }

    @Dependency(\.authenticationClient) private var authenticationClient
    @Dependency(\.authenticatedProfileStorage)
    private var authenticatedProfileStorage
    @Dependency(\.competitionClient) private var competitionClient
    @Dependency(\.competitionRoutingClient) private var competitionRoutingClient
    @Dependency(\.competitionWidgetSnapshotClient)
    private var competitionWidgetSnapshotClient
    private let profileTransitionGate = AppProfileTransitionGate()

    private enum CancelID {
        case authenticationEvents
        case authenticationOperation
        case profileCheck
        case accountDeletion
        case teardown
        case routes
    }

    var body: some ReducerOf<Self> {
        Scope(state: \.account, action: \.account) {
            AccountFeature()
        }
        Reduce { state, action in
            switch action {
            case .task:
                guard !state.isAuthenticationMonitoring else { return .none }
                state.isAuthenticationMonitoring = true
                if var pendingTeardown = state.pendingTeardown {
                    state.phase = .tearingDown
                    guard !pendingTeardown.isRunning else {
                        return .merge(authenticationEvents(), observeRoutes())
                    }
                    pendingTeardown.isRunning = true
                    state.pendingTeardown = pendingTeardown
                    return .merge(
                        authenticationEvents(),
                        resumeTeardown(
                            epoch: state.authEpoch,
                            pendingTeardown: pendingTeardown
                        ),
                        observeRoutes()
                    )
                }
                state.authEpoch &+= 1
                state.phase = .launching
                let epoch = state.authEpoch
                return .merge(
                    restoreSession(epoch: epoch),
                    authenticationEvents(),
                    observeRoutes()
                )

            case .stop:
                state.isAuthenticationMonitoring = false
                if state.pendingTeardown != nil {
                    return .merge(
                        .cancel(id: CancelID.authenticationEvents),
                        .cancel(id: CancelID.routes)
                    )
                }
                let shouldStopRuntime = state.profile != nil
                    || state.mainTab != nil
                return .merge(
                    .cancel(id: CancelID.authenticationEvents),
                    .cancel(id: CancelID.authenticationOperation),
                    .cancel(id: CancelID.profileCheck),
                    .cancel(id: CancelID.teardown),
                    .cancel(id: CancelID.routes),
                    shouldStopRuntime
                        ? .run { _ in
                            await profileTransitionGate.run {
                                await competitionClient.stop()
                            }
                        }
                        : .none
                )

            case let .savedProfileRestored(epoch, profile):
                guard epoch == state.authEpoch else { return .none }
                state.profile = profile
                state.profileStoragePaths = nil
                state.needsProfileCheck = true
                return mountProfileStorage(profile, epoch: epoch)

            case .mainTab(.scenePhaseChanged(.active)):
                guard state.phase == .authenticated, state.needsProfileCheck else {
                    return .none
                }
                return checkProfile(epoch: state.authEpoch)

            case let .profileCheckResponse(epoch, response):
                guard epoch == state.authEpoch,
                      state.phase == .authenticated,
                      let profile = state.profile
                else {
                    return .none
                }
                switch response {
                case let .success(confirmed) where confirmed.id == profile.id:
                    state.needsProfileCheck = false
                    guard confirmed != profile else { return .none }
                    return .send(.updateProfileResponse(epoch: epoch, response))

                case .success, .failure(.terminalSession), .failure(.sessionExpired),
                     .failure(.displayNameRequired):
                    return .send(
                        .updateProfileResponse(epoch: epoch, .failure(.terminalSession))
                    )

                case .failure:
                    return .none
                }

            case let .restoreSessionResponse(epoch, response):
                guard epoch == state.authEpoch else { return .none }
                switch response {
                case .success(nil):
                    if state.profile != nil || state.mainTab != nil {
                        state.account.isRequestInFlight = true
                        return beginTeardown(
                            state: &state,
                            epoch: epoch,
                            reason: .sessionEnded,
                            stopRuntime: true,
                            profileID: state.profile?.id
                        )
                    }
                    if authenticationClient.finishRetirement != nil {
                        return beginTeardown(
                            state: &state, epoch: epoch,
                            reason: .restoredWithoutSession,
                            stopRuntime: false, profileID: nil
                        )
                    }
                    becomeSignedOut(state: &state, message: nil)
                    return .run { _ in
                        try? await competitionWidgetSnapshotClient.clear()
                        await competitionClient.setAppIconBadgeCount(0)
                    }

                case .success(.some):
                    state.phase = .bootstrappingProfile
                    state.account.isRequestInFlight = false
                    state.account.message = nil
                    return bootstrapProfile(nil, epoch: epoch)

                case let .failure(failure):
                    return handleLaunchFailure(failure, state: &state)
                }

            case let .signInResponse(epoch, response):
                guard epoch == state.authEpoch else { return .none }
                switch response {
                case .success:
                    state.phase = .bootstrappingProfile
                    state.account.isRequestInFlight = false
                    state.account.message = nil
                    return .merge(
                        bootstrapProfile(nil, epoch: epoch),
                        state.isAuthenticationMonitoring ? authenticationEvents() : .none
                    )

                case .failure(.retirementRequired):
                    return handleLaunchFailure(.retirementRequired, state: &state)

                case let .failure(failure):
                    becomeSignedOut(
                        state: &state,
                        message: accountMessage(for: failure)
                    )
                    return .none
                }

            case let .bootstrapProfileResponse(epoch, response):
                guard epoch == state.authEpoch else { return .none }
                switch response {
                case let .success(profile):
                    state.profile = profile
                    state.profileStoragePaths = nil
                    state.needsProfileCheck = false
                    return mountProfileStorage(profile, epoch: epoch)

                case .failure(.displayNameRequired):
                    state.phase = .settingUpProfile
                    state.profile = nil
                    state.profileStoragePaths = nil
                    state.mainTab = nil
                    state.account = AccountFeature.State(
                        mode: .settingUpProfile,
                        displayName: state.account.displayName
                    )
                    return .none

                case .failure(.invalidDisplayName):
                    state.phase = .settingUpProfile
                    state.account.isRequestInFlight = false
                    state.account.message = .invalidDisplayName
                    return .none

                case .failure(.usernameUnavailable):
                    state.phase = .settingUpProfile
                    state.account.isRequestInFlight = false
                    state.account.message = .usernameTaken
                    return .none

                case let .failure(failure):
                    return handleLaunchFailure(failure, state: &state)
                }

            case let .authenticationEvent(event):
                return handleAuthenticationEvent(event, state: &state)

            case let .profileStorageResponse(epoch, profile, response):
                guard epoch == state.authEpoch,
                      state.profile == profile
                else {
                    return .none
                }
                switch response {
                case let .success(paths) where paths.profileID == profile.id:
                    state.phase = .authenticated
                    state.profileStoragePaths = paths
                    state.account = AccountFeature.State(
                        mode: .authenticated,
                        displayName: profile.displayName
                    )
                    var mainTab = MainTabFeature.State(
                        competition: CompetitionFeature.State(ownProfile: profile)
                    )
                    mainTab.claimLinksBeforeAccountThrough =
                        state.newAccountClaimLinksThrough ?? 0
                    mainTab.showsTour = state.isNewAccount
                    state.isNewAccount = false
                    state.mainTab = mainTab
                    state.pendingChallengeSequence = nil
                    state.newAccountClaimLinksThrough = nil
                    return state.needsProfileCheck ? checkProfile(epoch: epoch) : .none
                case .failure(.profileTransitionRequiresCleanup):
                    let isUnmounted = state.profileStoragePaths == nil && state.mainTab == nil
                    becomeLaunchFailure(state: &state)
                    state.account.message = .profileConflict
                    if isUnmounted, authenticationClient.signOutCurrentSession != nil,
                       authenticationClient.finishRetirement != nil {
                        state.account.mode = .profileConflict
                    }
                case .success, .failure:
                    becomeLaunchFailure(state: &state)
                }
                return .none

            case let .teardownStageCompleted(epoch, reason, stage):
                guard epoch == state.authEpoch,
                      var pendingTeardown = state.pendingTeardown,
                      pendingTeardown.stage == stage,
                      pendingTeardown.isRunning
                else {
                    return .none
                }
                if pendingTeardown.reason == .profileConflict,
                   reason == .sessionEnded, stage == .finishUserSignOut {
                    pendingTeardown.reason = .sessionEnded
                }
                switch stage {
                case .prepareRuntime:
                    pendingTeardown.stage = .removeProfileStorage
                    state.pendingTeardown = pendingTeardown
                    return resumeTeardown(
                        epoch: epoch,
                        pendingTeardown: pendingTeardown
                    )

                case .removeProfileStorage:
                    pendingTeardown.stage = .finishUserSignOut
                    state.pendingTeardown = pendingTeardown
                    return resumeTeardown(
                        epoch: epoch,
                        pendingTeardown: pendingTeardown
                    )

                case .finishUserSignOut, .retireAuthentication:
                    if stage == .finishUserSignOut,
                       authenticationClient.finishRetirement != nil {
                        pendingTeardown.stage = .retireAuthentication
                        state.pendingTeardown = pendingTeardown
                        return resumeTeardown(epoch: epoch, pendingTeardown: pendingTeardown)
                    }
                    return .send(
                        .teardownCompleted(
                            epoch: epoch,
                            reason: pendingTeardown.reason
                        )
                    )
                }

            case let .teardownCompleted(epoch, reason):
                guard epoch == state.authEpoch else { return .none }
                let authoritativeReason = state.pendingTeardown?.reason
                    ?? reason
                let message: AccountFeature.Message? = switch authoritativeReason {
                case .sessionEnded: .sessionEnded
                case .accountDeleted: .accountDeleted
                case .userRequested, .restoredWithoutSession,
                     .cancelledAuthentication, .profileConflict:
                    nil
                }
                becomeSignedOut(state: &state, message: message)
                return .none

            case let .teardownFailed(epoch, _, stage, _):
                guard epoch == state.authEpoch,
                      var pendingTeardown = state.pendingTeardown,
                      pendingTeardown.stage == stage,
                      pendingTeardown.isRunning
                else {
                    return .none
                }
                pendingTeardown.stage = stage
                pendingTeardown.isRunning = false
                state.pendingTeardown = pendingTeardown
                state.phase = .launchFailure
                state.mainTab = nil
                state.account = AccountFeature.State(mode: .launchFailure)
                state.account.message = Self.teardownFailureMessage(
                    reason: pendingTeardown.reason,
                    stage: stage
                )
                return .none

            case let .routeReceived(envelope):
                guard case .claimInvite = envelope.route else { return .none }
                switch state.phase {
                case .launching, .signedOut, .bootstrappingProfile,
                     .settingUpProfile, .launchFailure, .tearingDown:
                    state.pendingChallengeSequence = max(
                        state.pendingChallengeSequence ?? 0,
                        envelope.sequence
                    )
                case .authenticated:
                    break
                }
                return .none

            case .account(.delegate(.signInWithAppleRequested)):
                guard state.phase == .signedOut else { return .none }
                state.authEpoch &+= 1
                return signInWithApple(epoch: state.authEpoch)

            case .account(.delegate(.signInWithAppleInBrowserRequested)):
                guard state.phase == .signedOut,
                      state.account.isBrowserSignInAvailable,
                      state.account.isRequestInFlight else { return .none }
                state.authEpoch &+= 1
                return signInWithApple(epoch: state.authEpoch, inBrowser: true)

            case let .account(.delegate(.displayNameSubmitted(name))):
                guard state.phase == .settingUpProfile else { return .none }
                state.isNewAccount = true
                if let sequence = state.pendingChallengeSequence {
                    state.newAccountClaimLinksThrough = max(
                        state.newAccountClaimLinksThrough ?? 0,
                        sequence
                    )
                }
                return bootstrapProfile(name, epoch: state.authEpoch)

            case let .mainTab(.competition(.friendSettings(.loaded(settings?)))),
                 let .mainTab(.competition(.friendSettings(.usernameSaveFinished(.success(settings))))):
                return followUsername(settings, state: &state)

            case let .updateProfileResponse(epoch, response):
                guard epoch == state.authEpoch,
                      state.phase == .authenticated,
                      let currentProfile = state.profile
                else {
                    return .none
                }
                switch response {
                case let .success(profile) where profile.id == currentProfile.id:
                    state.profile = profile
                    state.needsProfileCheck = false
                    state.mainTab?.competition.ownProfile = profile
                    return .merge(
                        .cancel(id: CancelID.profileCheck),
                        .send(
                            .account(
                                .profileUpdateFinished(profile.displayName)
                            )
                        ),
                        .run { _ in
                            _ = await competitionClient.reconcileAll(
                                .pullToRefresh
                            )
                        }
                    )

                case .success:
                    return .none

                case let .failure(failure):
                    if failure == .terminalSession
                        || failure == .sessionExpired {
                        state.authEpoch &+= 1
                        return beginTeardown(
                            state: &state,
                            epoch: state.authEpoch,
                            reason: .sessionEnded,
                            stopRuntime: state.profile != nil
                                || state.mainTab != nil,
                            profileID: currentProfile.id
                        )
                    }
                    return .none
                }

            case .account(.delegate(.retryRequested)):
                guard state.phase == .launchFailure else { return .none }
                state.authEpoch &+= 1
                if var pendingTeardown = state.pendingTeardown {
                    pendingTeardown.isRunning = true
                    state.pendingTeardown = pendingTeardown
                    state.phase = .tearingDown
                    state.account.isRequestInFlight = true
                    return resumeTeardown(
                        epoch: state.authEpoch,
                        pendingTeardown: pendingTeardown
                    )
                }
                state.phase = .launching
                return restoreSession(epoch: state.authEpoch)

            case .account(.delegate(.signOutRequested)):
                if state.phase == .launchFailure, state.account.mode == .profileConflict,
                   state.pendingTeardown == nil, state.profile == nil,
                   state.profileStoragePaths == nil, state.mainTab == nil,
                   authenticationClient.signOutCurrentSession != nil,
                   authenticationClient.finishRetirement != nil {
                    state.authEpoch &+= 1
                    return beginTeardown(
                        state: &state, epoch: state.authEpoch,
                        reason: .profileConflict, stopRuntime: false, profileID: nil
                    )
                }
                if state.phase == .settingUpProfile, state.pendingTeardown == nil,
                   state.profile == nil, state.profileStoragePaths == nil, state.mainTab == nil,
                   authenticationClient.signOutCurrentSession != nil,
                   authenticationClient.finishRetirement != nil {
                    state.authEpoch &+= 1
                    return beginTeardown(
                        state: &state, epoch: state.authEpoch,
                        reason: .profileConflict, stopRuntime: false, profileID: nil
                    )
                }
                guard state.phase == .authenticated else { return .none }
                state.authEpoch &+= 1
                return beginTeardown(
                    state: &state,
                    epoch: state.authEpoch,
                    reason: .userRequested,
                    stopRuntime: state.mainTab != nil,
                    profileID: state.profile?.id
                )

            case .account(.delegate(.deleteAccountRequested)):
                guard state.phase == .authenticated,
                      state.account.isDeletingAccount,
                      state.profile != nil
                else {
                    return .none
                }
                state.authEpoch &+= 1
                return deleteAccount(epoch: state.authEpoch)

            case .account(.delegate(.deleteAccountInBrowserRequested)):
                guard state.phase == .authenticated,
                      state.account.isBrowserDeletionAvailable,
                      state.account.isDeletingAccount,
                      state.account.isRequestInFlight,
                      state.profile != nil else { return .none }
                state.authEpoch &+= 1
                return deleteAccount(epoch: state.authEpoch, inBrowser: true)

            case let .accountDeletionResponse(epoch, response):
                guard epoch == state.authEpoch,
                      state.phase == .authenticated,
                      state.account.isDeletingAccount,
                      let profile = state.profile
                else {
                    return .none
                }
                switch response {
                case .success:
                    state.authEpoch &+= 1
                    return beginTeardown(
                        state: &state,
                        epoch: state.authEpoch,
                        reason: .accountDeleted,
                        stopRuntime: state.mainTab != nil,
                        profileID: profile.id
                    )

                case let .failure(failure):
                    if failure == .terminalSession
                        || failure == .sessionExpired {
                        state.authEpoch &+= 1
                        return beginTeardown(
                            state: &state,
                            epoch: state.authEpoch,
                            reason: .sessionEnded,
                            stopRuntime: state.mainTab != nil,
                            profileID: profile.id
                        )
                    }
                    return .send(.account(.operationFailed(failure)))
                }

            case .account, .mainTab:
                return .none
            }
        }
        .ifLet(\.mainTab, action: \.mainTab) {
            MainTabFeature()
        }
        .onChange(of: { $0.mainTab?.pendingRoute?.sequence }) { heldSequence, _ in
            Reduce { state, _ in
                guard state.mainTab == nil, let heldSequence else { return .none }
                return .run { _ in competitionRoutingClient.consume(heldSequence) }
            }
        }
    }

    static func teardownFailureMessage(
        reason: TeardownReason,
        stage: PendingTeardown.Stage
    ) -> AccountFeature.Message {
        switch (reason, stage) {
        case (.userRequested, .removeProfileStorage): .signOutCleanupFailed
        case (.userRequested, .retireAuthentication): .signOutFinishFailed
        case (.userRequested, _): .signOutFailed
        case (.accountDeleted, _): .deletedCleanupFailed
        case (.sessionEnded, _): .sessionEndedCleanupFailed
        case (.profileConflict, _): .profileRecoveryFailed
        case (.restoredWithoutSession, _), (.cancelledAuthentication, _):
            .tryAgain
        }
    }

    private func handleAuthenticationEvent(
        _ event: AuthenticationEvent, state: inout State
    ) -> Effect<Action> {
        switch event {
        case let .owned(origin, payload):
            if case .owned = payload { return .none }
            return origin.withActiveOwner {
                handleAuthenticationEvent(payload, state: &state)
            } ?? .none
        case .sessionRefreshed:
            return .none

        case .signedOut:
            guard state.phase != .signedOut else { return .none }
            if var pendingTeardown = state.pendingTeardown {
                if pendingTeardown.reason == .userRequested,
                   pendingTeardown.stage != .finishUserSignOut {
                    pendingTeardown.reason = .sessionEnded
                    state.pendingTeardown = pendingTeardown
                }
                return .none
            }
            guard !(state.account.isDeletingAccount
                && state.account.isRequestInFlight)
            else { return .none }
            state.authEpoch &+= 1
            state.account.isRequestInFlight = true
            return beginTeardown(
                state: &state,
                epoch: state.authEpoch,
                reason: .sessionEnded,
                stopRuntime: state.profile != nil
                    || state.mainTab != nil,
                profileID: state.profile?.id
            )

        case .accountDeleted:
            guard state.phase != .signedOut else { return .none }
            if var pendingTeardown = state.pendingTeardown {
                pendingTeardown.reason = .accountDeleted
                state.pendingTeardown = pendingTeardown
                return .none
            }
            state.authEpoch &+= 1
            state.account.isRequestInFlight = true
            return beginTeardown(
                state: &state,
                epoch: state.authEpoch,
                reason: .accountDeleted,
                stopRuntime: state.profile != nil
                    || state.mainTab != nil,
                profileID: state.profile?.id
            )
        }
    }

    private func observeRoutes() -> Effect<Action> {
        .run { send in
            for await envelope in competitionRoutingClient.routes() {
                guard !Task.isCancelled else { return }
                await send(.routeReceived(envelope))
            }
        }
        .cancellable(id: CancelID.routes, cancelInFlight: true)
    }

    private func authenticationEvents() -> Effect<Action> {
        .run { send in
            for await event in authenticationClient.events() {
                guard !Task.isCancelled else { return }
                await send(.authenticationEvent(event))
            }
        }
        .cancellable(
            id: CancelID.authenticationEvents,
            cancelInFlight: true
        )
    }

    private func restoreSession(epoch: UInt64) -> Effect<Action> {
        .run { send in
            if let profile = await authenticationClient.savedProfile() {
                await send(.savedProfileRestored(epoch: epoch, profile))
                return
            }
            do {
                await send(
                    .restoreSessionResponse(
                        epoch: epoch,
                        .success(try await authenticationClient.restoreSession())
                    )
                )
            } catch {
                await send(
                    .restoreSessionResponse(
                        epoch: epoch,
                        .failure(authenticationFailure(from: error))
                    )
                )
            }
        }
        .cancellable(
            id: CancelID.authenticationOperation,
            cancelInFlight: true
        )
    }

    private func checkProfile(epoch: UInt64) -> Effect<Action> {
        .run { send in
            do {
                await send(
                    .profileCheckResponse(
                        epoch: epoch,
                        .success(try await authenticationClient.confirmProfile())
                    )
                )
            } catch {
                await send(
                    .profileCheckResponse(
                        epoch: epoch,
                        .failure(authenticationFailure(from: error))
                    )
                )
            }
        }
        .cancellable(id: CancelID.profileCheck, cancelInFlight: true)
    }

    private func signInWithApple(epoch: UInt64, inBrowser: Bool = false) -> Effect<Action> {
        .run { send in
            do {
                let operation = inBrowser
                    ? authenticationClient.signInWithAppleInBrowser
                    : authenticationClient.signInWithApple
                guard let operation else { throw AuthenticationClientFailure.operationFailed }
                await send(
                    .signInResponse(
                        epoch: epoch,
                        .success(
                            try await operation()
                        )
                    )
                )
            } catch {
                await send(
                    .signInResponse(
                        epoch: epoch,
                        .failure(authenticationFailure(from: error))
                    )
                )
            }
        }
        .cancellable(
            id: CancelID.authenticationOperation,
            cancelInFlight: true
        )
    }

    private func bootstrapProfile(
        _ displayName: String?,
        epoch: UInt64
    ) -> Effect<Action> {
        .run { send in
            do {
                await send(
                    .bootstrapProfileResponse(
                        epoch: epoch,
                        .success(
                            try await authenticationClient.bootstrapProfile(
                                displayName
                            )
                        )
                    )
                )
            } catch {
                await send(
                    .bootstrapProfileResponse(
                        epoch: epoch,
                        .failure(authenticationFailure(from: error))
                    )
                )
            }
        }
        .cancellable(
            id: CancelID.authenticationOperation,
            cancelInFlight: true
        )
    }

    private func followUsername(
        _ settings: FriendSettings,
        state: inout State
    ) -> Effect<Action> {
        guard state.phase == .authenticated,
              let profile = state.profile,
              let username = settings.username,
              username != profile.displayName,
              !state.account.isRequestInFlight
        else { return .none }
        return updateProfile(username, epoch: state.authEpoch)
    }

    private func updateProfile(
        _ displayName: String,
        epoch: UInt64
    ) -> Effect<Action> {
        .run { send in
            do {
                await send(
                    .updateProfileResponse(
                        epoch: epoch,
                        .success(
                            try await authenticationClient.updateProfile(
                                displayName
                            )
                        )
                    )
                )
            } catch {
                await send(
                    .updateProfileResponse(
                        epoch: epoch,
                        .failure(authenticationFailure(from: error))
                    )
                )
            }
        }
        .cancellable(
            id: CancelID.authenticationOperation,
            cancelInFlight: true
        )
    }

    private func deleteAccount(epoch: UInt64, inBrowser: Bool = false) -> Effect<Action> {
        .run { send in
            do {
                let operation = inBrowser
                    ? authenticationClient.deleteAccountInBrowser
                    : authenticationClient.deleteAccount
                guard let operation else { throw AuthenticationClientFailure.operationFailed }
                try await operation()
                await send(
                    .accountDeletionResponse(epoch: epoch, .success)
                )
            } catch {
                await send(
                    .accountDeletionResponse(
                        epoch: epoch,
                        .failure(authenticationFailure(from: error))
                    )
                )
            }
        }
        .cancellable(
            id: CancelID.accountDeletion,
            cancelInFlight: true
        )
    }

    private func mountProfileStorage(
        _ profile: AuthenticatedProfile,
        epoch: UInt64
    ) -> Effect<Action> {
        .run { send in
            do {
                let paths = try await profileTransitionGate.run {
                    try Task.checkCancellation()
                    let paths = try await authenticatedProfileStorage.mount(
                        profile.id
                    )
                    do {
                        try Task.checkCancellation()
                        try await competitionClient.mountAuthenticatedProfile(
                            profile,
                            paths
                        )
                        try Task.checkCancellation()
                    } catch let mountError {
                        guard !Task.isCancelled else { throw mountError }
                        await competitionClient.stop()
                        guard paths.isNewlyCreated else { throw mountError }
                        do {
                            try await authenticatedProfileStorage.teardown(
                                profile.id
                            )
                        } catch {
                            throw error as? AuthenticatedProfileStorageFailure
                                ?? .cleanupFailed
                        }
                        throw mountError
                    }
                    return paths
                }
                await send(
                    .profileStorageResponse(
                        epoch: epoch,
                        profile: profile,
                        .success(paths)
                    )
                )
            } catch {
                await send(
                    .profileStorageResponse(
                        epoch: epoch,
                        profile: profile,
                        .failure(
                            error as? AuthenticatedProfileStorageFailure
                                ?? .unsafeFilesystemEntry
                        )
                    )
                )
            }
        }
        .cancellable(
            id: CancelID.authenticationOperation,
            cancelInFlight: true
        )
    }

    private func beginTeardown(
        state: inout State,
        epoch: UInt64,
        reason: TeardownReason,
        stopRuntime: Bool,
        profileID: UUID?
    ) -> Effect<Action> {
        let pendingTeardown = PendingTeardown(
            reason: reason,
            profileID: profileID,
            stopRuntime: stopRuntime,
            stage: reason == .profileConflict ? .finishUserSignOut : .prepareRuntime,
            isRunning: true
        )
        state.phase = .tearingDown
        state.mainTab = nil
        state.pendingTeardown = pendingTeardown
        return resumeTeardown(
            epoch: epoch,
            pendingTeardown: pendingTeardown
        )
    }

    private func resumeTeardown(
        epoch: UInt64,
        pendingTeardown: PendingTeardown
    ) -> Effect<Action> {
        .concatenate(
            .cancel(id: CancelID.authenticationOperation),
            .cancel(id: CancelID.profileCheck),
            .run { send in
                switch pendingTeardown.stage {
                case .prepareRuntime:
                    do {
                        try await profileTransitionGate.run {
                            if pendingTeardown.stopRuntime {
                                try await competitionClient
                                    .prepareForProfileTeardown(
                                        requireRemoteInstallationRemoval:
                                            pendingTeardown.reason
                                                == .userRequested
                                    )
                                await competitionClient.stop()
                            }
                        }
                    } catch {
                        await send(
                            .teardownFailed(
                                epoch: epoch,
                                reason: pendingTeardown.reason,
                                stage: .prepareRuntime,
                                failure: .cleanupFailed
                            )
                        )
                        return
                    }

                case .removeProfileStorage:
                    do {
                        try await profileTransitionGate.run {
                            try await competitionWidgetSnapshotClient.clear()
                            await competitionClient.setAppIconBadgeCount(0)
                            await CompetitionNotificationClient.deleteDonatedInteractions()
                            UserDefaults.standard.removeObject(forKey: CompetitionReactionsSeen.storageKey)
                            UserDefaults.standard.removeObject(forKey: CompetitionMotionSeen.storageKey)
                            UserDefaults.standard.removeObject(forKey: CompetitionDismissedChallenges.storageKey)
                            UserDefaults.standard.removeObject(forKey: SavedProfile.storageKey)
                            if let profileID = pendingTeardown.profileID {
                                try await authenticatedProfileStorage.teardown(
                                    profileID
                                )
                            }
                        }
                    } catch {
                        await send(
                            .teardownFailed(
                                epoch: epoch,
                                reason: pendingTeardown.reason,
                                stage: .removeProfileStorage,
                                failure: error as?
                                    AuthenticatedProfileStorageFailure
                                    ?? .cleanupFailed
                            )
                        )
                        return
                    }

                case .finishUserSignOut:
                    if pendingTeardown.reason == .userRequested || pendingTeardown.reason == .profileConflict {
                        do {
                            if pendingTeardown.reason == .profileConflict {
                                guard let signOut = authenticationClient.signOutCurrentSession else {
                                    throw AuthenticationClientFailure.operationFailed
                                }
                                try await signOut()
                            } else {
                                try await authenticationClient.signOut()
                            }
                        } catch AuthenticationClientFailure.terminalSession
                            where pendingTeardown.reason == .profileConflict {
                            await send(
                                .teardownStageCompleted(
                                    epoch: epoch, reason: .sessionEnded,
                                    stage: .finishUserSignOut
                                )
                            )
                            return
                        } catch {
                            await send(
                                .teardownFailed(
                                    epoch: epoch,
                                    reason: pendingTeardown.reason,
                                    stage: .finishUserSignOut,
                                    failure: .cleanupFailed
                                )
                            )
                            return
                        }
                    }

                case .retireAuthentication:
                    do {
                        guard let finishRetirement = authenticationClient.finishRetirement else {
                            throw AuthenticationClientFailure.operationFailed
                        }
                        try await finishRetirement()
                    } catch {
                        await send(
                            .teardownFailed(
                                epoch: epoch,
                                reason: pendingTeardown.reason,
                                stage: .retireAuthentication,
                                failure: .cleanupFailed
                            )
                        )
                        return
                    }
                }
                await send(
                    .teardownStageCompleted(
                        epoch: epoch,
                        reason: pendingTeardown.reason,
                        stage: pendingTeardown.stage
                    )
                )
            }
            .cancellable(id: CancelID.teardown)
        )
    }

    private func handleLaunchFailure(
        _ failure: AuthenticationClientFailure,
        state: inout State
    ) -> Effect<Action> {
        switch failure {
        case .retirementRequired:
            guard authenticationClient.finishRetirement != nil else {
                becomeLaunchFailure(state: &state)
                return .none
            }
            return beginTeardown(
                state: &state, epoch: state.authEpoch,
                reason: .cancelledAuthentication,
                stopRuntime: state.profile != nil || state.mainTab != nil,
                profileID: state.profile?.id
            )

        case .terminalSession, .sessionExpired:
            if authenticationClient.finishRetirement != nil {
                return beginTeardown(
                    state: &state, epoch: state.authEpoch,
                    reason: .sessionEnded,
                    stopRuntime: state.profile != nil || state.mainTab != nil,
                    profileID: state.profile?.id
                )
            }
            becomeSignedOut(state: &state, message: .sessionEnded)

        case .displayNameRequired:
            state.phase = .settingUpProfile
            state.profile = nil
            state.profileStoragePaths = nil
            state.mainTab = nil
            state.account = AccountFeature.State(mode: .settingUpProfile)

        case .invalidDisplayName:
            state.phase = .settingUpProfile
            state.profile = nil
            state.profileStoragePaths = nil
            state.mainTab = nil
            state.account = AccountFeature.State(mode: .settingUpProfile)
            state.account.message = .invalidDisplayName

        case .usernameUnavailable:
            state.phase = .settingUpProfile
            state.account.isRequestInFlight = false
            state.account.message = .usernameTaken

        case .cancelled:
            becomeSignedOut(state: &state, message: nil)

        case .invalidCredential, .nonceMismatch, .nonceGenerationFailed,
             .reauthenticationRequired, .refreshRetryable, .operationFailed:
            state.phase = .launchFailure
            state.profile = nil
            state.profileStoragePaths = nil
            state.mainTab = nil
            state.account = AccountFeature.State(
                mode: .launchFailure,
                displayName: state.account.displayName
            )
            state.account.message = accountMessage(for: failure)
        }
        return .none
    }

    private func becomeSignedOut(
        state: inout State,
        message: AccountFeature.Message?
    ) {
        state.phase = .signedOut
        state.profile = nil
        state.profileStoragePaths = nil
        state.pendingTeardown = nil
        state.mainTab = nil
        state.newAccountClaimLinksThrough = nil
        state.isNewAccount = false
        state.needsProfileCheck = false
        state.account = AccountFeature.State(mode: .signedOut)
        state.account.isBrowserSignInAvailable = authenticationClient.signInWithAppleInBrowser != nil
        state.account.isBrowserDeletionAvailable = authenticationClient.deleteAccountInBrowser != nil
        state.account.message = message
    }

    private func becomeLaunchFailure(state: inout State) {
        state.phase = .launchFailure
        state.profile = nil
        state.profileStoragePaths = nil
        state.pendingTeardown = nil
        state.mainTab = nil
        state.account = AccountFeature.State(mode: .launchFailure)
        state.account.message = .tryAgain
    }

    private func authenticationFailure(
        from error: any Error
    ) -> AuthenticationClientFailure {
        error as? AuthenticationClientFailure ?? .operationFailed
    }

    private func accountMessage(
        for failure: AuthenticationClientFailure
    ) -> AccountFeature.Message? {
        switch failure {
        case .cancelled:
            nil
        case .invalidCredential, .nonceMismatch:
            .invalidCredential
        case .terminalSession, .sessionExpired:
            .sessionEnded
        case .invalidDisplayName:
            .invalidDisplayName
        case .usernameUnavailable:
            .usernameTaken
        case .reauthenticationRequired:
            .reauthenticationRequired
        case .refreshRetryable, .nonceGenerationFailed,
             .displayNameRequired, .operationFailed, .retirementRequired:
            .tryAgain
        }
    }
}
