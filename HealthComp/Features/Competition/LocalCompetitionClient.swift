import CompetitionCore
import Dependencies
import Foundation

struct LocalCompetitionIdentity: Equatable, Sendable {
    static let ownerDisplayName = "Naren"
    static let opponentDisplayName = "Alex"
    static let opponentIdentity = "local-opponent:v1:default"
    static let bootstrapCompetitionID = CompetitionID(
        UUID(uuidString: "6D33D624-2E0C-4C03-9D41-2A27E0D58E01")!
    )
}

struct LocalCompetitionAcceptedPresentation: Equatable, Sendable {
    let schedule: CompetitionSchedule
    let difficulty: OpponentDifficulty
}

enum LocalCompetitionLifecyclePresentation: Equatable, Sendable {
    case pending(
        direction: InvitationDirection,
        createdAt: Date,
        expiresAt: Date?
    )
    case declined(at: Date, direction: InvitationDirection)
    case expired(at: Date, direction: InvitationDirection)
    case cancelled(at: Date)
    case scheduled
    case active(dayOrdinal: Int)
    case endsToday
    case tallying(startedAt: Date)
    case completed(
        outcome: CompetitionOutcome,
        basis: FinalizationBasis,
        completedAt: Date
    )
    case archived(
        outcome: CompetitionOutcome,
        basis: FinalizationBasis,
        completedAt: Date,
        archivedAt: Date
    )
}

enum LocalCompetitionOwnerAvailability: Equatable, Sendable {
    case notYetOccurred
    case notSyncedYet
    case observed
    case missing
    case unavailable(reason: ActivityUnavailableReason)
}

struct LocalCompetitionDayPresentation: Equatable, Sendable {
    let day: CompetitionDay
    let ordinal: Int
    var ownerAcceptedPoints: Double?
    let ownerLatestAvailability: LocalCompetitionOwnerAvailability
    var opponentRevealedPoints: Double?
    let opponentReportedNoData: Bool
    let ownerAcceptedSnapshot: ActivitySnapshot?
    let ownerLatestSnapshot: ActivitySnapshot?
    let scoringPolicy: ActivityScoringPolicy
    var hasPendingRingUpload = false
    var ownerRingPoints: [Double]? = nil
    var opponentRingPoints: [Double]? = nil
    var ownerSleepPoints: Double? = nil
    var opponentSleepPoints: Double? = nil
    var ownerSleepReading: CompetitionSleepReading? = nil
    var metrics: CompetitionMetrics = .threeRings
    var dailyMaximum: Double = ActivityScore.maximumDailyPoints

    init(
        day: CompetitionDay,
        ordinal: Int,
        ownerAcceptedPoints: Double?,
        ownerLatestAvailability: LocalCompetitionOwnerAvailability,
        opponentRevealedPoints: Double?,
        opponentReportedNoData: Bool = false,
        ownerAcceptedSnapshot: ActivitySnapshot? = nil,
        ownerLatestSnapshot: ActivitySnapshot? = nil,
        scoringPolicy: ActivityScoringPolicy = .healthKitCompatibility
    ) {
        self.day = day
        self.ordinal = ordinal
        self.ownerAcceptedPoints = ownerAcceptedPoints
        self.ownerLatestAvailability = ownerLatestAvailability
        self.opponentRevealedPoints = opponentRevealedPoints
        self.opponentReportedNoData = opponentReportedNoData
        self.ownerAcceptedSnapshot = ownerAcceptedSnapshot
        self.ownerLatestSnapshot = ownerLatestSnapshot
        self.scoringPolicy = scoringPolicy
    }
}

struct LocalCompetitionRefreshPresentation: Equatable, Sendable {
    let trigger: ActivityRefreshTrigger
    let attemptedAt: Date
    let readAt: Date
    let status: ActivityRefreshReadStatus
}

enum LocalCompetitionTallyAttention: Equatable, Sendable {
    case noRead
    case incomplete(
        missingOrdinals: Set<Int>,
        unavailableOrdinals: Set<Int>
    )
    case unacceptedScores(ordinals: Set<Int>)
    case opponentPlanUnavailable
    case awaitingOpponentCheck
    case awaitingStability
}

struct LocalCompetitionTallyPresentation: Equatable, Sendable {
    let attention: LocalCompetitionTallyAttention?
    let consecutiveStableCompleteReads: Int
    let stabilityStart: MonotonicInstant?
    let bestAvailableDeadline: Date
}

struct LocalCompetitionTerminalPresentation: Equatable, Sendable {
    let userPoints: Double
    let opponentPoints: Double
    let outcome: CompetitionOutcome
    let basis: FinalizationBasis
    let completedAt: Date
}

struct LocalCompetitionPresentation: Equatable, Identifiable, Sendable {
    let id: CompetitionID
    let ownerDisplayName: String
    let opponentDisplayName: String
    let opponentIdentity: String
    var lifecycle: LocalCompetitionLifecyclePresentation
    let acceptedConfiguration: LocalCompetitionAcceptedPresentation?
    var userPoints: Double
    var opponentPoints: Double
    var days: [LocalCompetitionDayPresentation]
    let currentDayOrdinal: Int?
    let lastRefresh: LocalCompetitionRefreshPresentation?
    let tally: LocalCompetitionTallyPresentation?
    var terminalResult: LocalCompetitionTerminalPresentation?
    let evaluatedAt: Date
    let timeZoneIdentifier: String
    let lastSuccessfulFullWindowRefreshAt: Date?
    let opponentUpdatedAt: Date?
    var rematchParentID: CompetitionID?
    var reactions: [CompetitionReaction] = []
    var metrics: CompetitionMetrics = .threeRings
    var sleep: CompetitionSleepPresentation? = nil

    init(
        id: CompetitionID,
        ownerDisplayName: String,
        opponentDisplayName: String,
        opponentIdentity: String = LocalCompetitionIdentity.opponentIdentity,
        lifecycle: LocalCompetitionLifecyclePresentation,
        acceptedConfiguration: LocalCompetitionAcceptedPresentation?,
        userPoints: Double,
        opponentPoints: Double,
        days: [LocalCompetitionDayPresentation],
        currentDayOrdinal: Int?,
        lastRefresh: LocalCompetitionRefreshPresentation?,
        tally: LocalCompetitionTallyPresentation?,
        terminalResult: LocalCompetitionTerminalPresentation?,
        evaluatedAt: Date = .distantPast,
        timeZoneIdentifier: String = "UTC",
        lastSuccessfulFullWindowRefreshAt: Date? = nil,
        opponentUpdatedAt: Date? = nil,
        rematchParentID: CompetitionID? = nil
    ) {
        self.id = id
        self.ownerDisplayName = ownerDisplayName
        self.opponentDisplayName = opponentDisplayName
        self.opponentIdentity = opponentIdentity
        self.lifecycle = lifecycle
        self.acceptedConfiguration = acceptedConfiguration
        self.userPoints = userPoints
        self.opponentPoints = opponentPoints
        self.days = days
        self.currentDayOrdinal = currentDayOrdinal
        self.lastRefresh = lastRefresh
        self.tally = tally
        self.terminalResult = terminalResult
        self.evaluatedAt = evaluatedAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.lastSuccessfulFullWindowRefreshAt =
            lastSuccessfulFullWindowRefreshAt
        self.opponentUpdatedAt = opponentUpdatedAt
        self.rematchParentID = rematchParentID
    }
}

struct LocalCompetitionAward: Equatable, Identifiable, Sendable {
    let id: String
    let competitionID: CompetitionID
    let awardedAt: Date
    let friendDisplayName: String
    let opponentIdentity: String
}

extension [LocalCompetitionAward] {
    func sortedNewestFirst() -> Self {
        sorted { ($0.awardedAt, $1.id) > ($1.awardedAt, $0.id) }
    }
}

enum LocalCompetitionClientIssue: Error, Equatable, Sendable {
    case storageUnavailable
    case remoteUnavailable
    case remoteFailure
    case authorizationUnavailable
    case activityFailures([CompetitionID])
    case competitionFailures([CompetitionID])
    case commandRejected(CompetitionID)
    case bootstrapIdentityRetired
    case publicationRevisionExhausted
    case unimplemented
}

struct LocalCompetitionDashboard: Equatable, Sendable {
    let competitions: [LocalCompetitionPresentation]
    let awards: [LocalCompetitionAward]
    let issues: [LocalCompetitionClientIssue]
    let hiddenTerminalCompetitionCount: Int
    var groupMatches: [GroupMatchPresentation] = []
}

let competitionClosedChallengeRetention: TimeInterval = 24 * 60 * 60

func competitionIsRetainedOnDashboard(
    _ lifecycle: LocalCompetitionLifecyclePresentation, now: Date
) -> Bool {
    switch lifecycle {
    case let .declined(at, _), let .expired(at, _), let .cancelled(at):
        now < at.addingTimeInterval(competitionClosedChallengeRetention)
    default: true
    }
}

extension LocalCompetitionDashboard {
    func keepingFailedCompetitions(
        from previous: LocalCompetitionDashboard?,
        now: Date
    ) -> Self {
        let failedIDs = Set(issues.flatMap { issue -> [CompetitionID] in
            if case let .competitionFailures(ids) = issue { return ids }
            return []
        })
        let shownIDs = Set(competitions.map(\.id))
        let kept = (previous?.competitions ?? []).filter {
            failedIDs.contains($0.id) && !shownIDs.contains($0.id)
                && competitionIsRetainedOnDashboard($0.lifecycle, now: now)
        }
        guard !kept.isEmpty else { return self }
        let keptIDs = Set(kept.map(\.id))
        return Self(
            competitions: (competitions + kept).sorted {
                $0.id.rawValue.uuidString < $1.id.rawValue.uuidString
            },
            awards: (awards + (previous?.awards ?? []).filter {
                keptIDs.contains($0.competitionID)
            }).sortedNewestFirst(),
            issues: issues,
            hiddenTerminalCompetitionCount: hiddenTerminalCompetitionCount,
            groupMatches: groupMatches
        )
    }

    func nextHomeBoundary(after now: Date) -> Date? {
        let duels = competitions.compactMap { competition -> Date? in
            if case .completed = competition.lifecycle {
                return competitionResultLeavesHome(competition)?.at
            }
            return competitionInviteBoundary(competition.lifecycle)
        }
        let groups = groupMatches.compactMap { match -> Date? in
            if case let .completed(_, _, completedAt) = match.lifecycle, let schedule = match.schedule {
                return competitionResultLeavesHome(schedule: schedule, completedAt: completedAt)?.at
            }
            return competitionInviteBoundary(match.lifecycle)
        }
        return (duels + groups).filter { $0 > now }.min()
    }
}

private func competitionInviteBoundary(_ lifecycle: LocalCompetitionLifecyclePresentation) -> Date? {
    switch lifecycle {
    case let .pending(_, _, expiresAt):
        expiresAt
    case let .declined(at, _), let .expired(at, _), let .cancelled(at):
        at.addingTimeInterval(competitionClosedChallengeRetention)
    default:
        nil
    }
}

enum CompetitionPublicationSource: Equatable, Sendable {
    case simulatedFixture
    case remoteParticipants
}

struct LocalCompetitionPublication: Equatable, Sendable {
    let publicationRevision: UInt64
    let dashboard: LocalCompetitionDashboard
    let evaluatedAt: Date
    let timeZoneIdentifier: String
    let source: CompetitionPublicationSource
    let friendsRevision: UInt64

    init(
        publicationRevision: UInt64,
        dashboard: LocalCompetitionDashboard,
        evaluatedAt: Date = .distantPast,
        timeZoneIdentifier: String = "UTC",
        source: CompetitionPublicationSource = .simulatedFixture,
        friendsRevision: UInt64 = 0
    ) {
        self.publicationRevision = publicationRevision
        self.dashboard = dashboard
        self.evaluatedAt = evaluatedAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.source = source
        self.friendsRevision = friendsRevision
    }
}

final class LocalCompetitionPublicationHub: @unchecked Sendable {
    private struct State {
        var continuations: [
            UUID: AsyncStream<LocalCompetitionPublication>.Continuation
        ] = [:]
        var latest: LocalCompetitionPublication?
        var isFinished = false
    }

    private let lock = NSRecursiveLock()
    private var state = State()

    var subscriberCount: Int {
        lock.withLock { state.continuations.count }
    }

    func stream() -> AsyncStream<LocalCompetitionPublication> {
        let token = UUID()
        return AsyncStream { continuation in
            lock.withLock {
                continuation.onTermination = { [weak self] _ in
                    self?.remove(token)
                }
                if !state.isFinished {
                    state.continuations[token] = continuation
                }
                if let latest = state.latest {
                    continuation.yield(latest)
                }
                if state.isFinished {
                    continuation.finish()
                }
            }
        }
    }

    func publish(_ publication: LocalCompetitionPublication) {
        lock.withLock {
            guard !state.isFinished,
                  publication.publicationRevision
                    > (state.latest?.publicationRevision ?? 0)
            else {
                return
            }
            state.latest = publication
            for continuation in state.continuations.values {
                continuation.yield(publication)
            }
        }
    }

    func finish() {
        lock.withLock {
            guard !state.isFinished else { return }
            state.isFinished = true
            let continuations = Array(state.continuations.values)
            state.continuations.removeAll()
            for continuation in continuations {
                continuation.finish()
            }
        }
    }

    private func remove(_ token: UUID) {
        lock.withLock {
            state.continuations[token] = nil
        }
    }
}

extension CompetitionClient {
    static func storageUnavailable() -> Self {
        closed(issue: .storageUnavailable)
    }

    private static func closed(issue: LocalCompetitionClientIssue) -> Self {
        let hub = LocalCompetitionPublicationHub()
        let publication = LocalCompetitionPublication(
            publicationRevision: 1,
            dashboard: LocalCompetitionDashboard(
                competitions: [],
                awards: [],
                issues: [issue],
                hiddenTerminalCompetitionCount: 0
            )
        )
        let publishOnce = LocalCompetitionPublishOnce(
            hub: hub,
            publication: publication
        )
        return Self(
            start: {
                let stream = hub.stream()
                publishOnce.publish()
                return stream
            },
            updates: { hub.stream() },
            reconcileAll: { _ in publication },
            accept: { _ in publication },
            decline: { _ in publication },
            archive: { _ in publication },
            rematch: { _ in publication },
            reinvite: { publication },
            delete: { _ in publication },
            reconcileNotifications: {},
            loadMutedOpponentIdentities: { [] },
            setNotificationMuted: { _, _ in },
            loadNotificationAuthorizationState: { nil },
            requestNotificationAuthorization: { .denied },
            waitUntil: { _ in },
            stop: { hub.finish() }
        )
    }
}

private final class LocalCompetitionPublishOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var didPublish = false
    private let hub: LocalCompetitionPublicationHub
    private let publication: LocalCompetitionPublication

    init(
        hub: LocalCompetitionPublicationHub,
        publication: LocalCompetitionPublication
    ) {
        self.hub = hub
        self.publication = publication
    }

    func publish() {
        let shouldPublish = lock.withLock { () -> Bool in
            guard !didPublish else { return false }
            didPublish = true
            return true
        }
        if shouldPublish { hub.publish(publication) }
    }
}

extension CompetitionClient: TestDependencyKey {
    static var testValue: Self { closed(issue: .unimplemented) }
    static var previewValue: Self { closed(issue: .unimplemented) }
}

enum LocalCompetitionProjector {
    static func practicePresentations(
        journals: [LoadedCompetitionJournal],
        context: CompetitionEnvironmentContext,
        configuration: LocalCompetitionRuntimeConfiguration,
        ownerDisplayName: String
    ) -> [LocalCompetitionPresentation] {
        journals.compactMap { loaded in
            switch loaded.projection.competition.lifecycle {
            case .scheduled, .active, .endsToday, .tallying, .completed:
                return presentation(
                    from: loaded,
                    context: context,
                    configuration: configuration,
                    ownerDisplayName: ownerDisplayName,
                    opponentDisplayName: PracticeMatch.opponentDisplayName(
                        for: loaded.projection.competition.opponentPlan
                    ),
                    opponentIdentity: PracticeMatch.opponentIdentity
                )
            case .pendingInvitation, .declined, .expired, .archived:
                return nil
            }
        }
    }

    static func notificationLifecycle(
        _ lifecycle: LocalCompetitionLifecyclePresentation
    ) -> CompetitionNotificationLifecycle {
        switch lifecycle {
        case let .pending(direction, _, expiresAt):
            return .pending(direction: direction, expiresAt: expiresAt)
        case .declined, .cancelled:
            return .declined
        case .expired:
            return .expired
        case .scheduled:
            return .scheduled
        case let .active(dayOrdinal):
            return .active(dayOrdinal: dayOrdinal)
        case .endsToday:
            return .endsToday
        case .tallying:
            return .tallying
        case .completed:
            return .completed
        case .archived:
            return .archived
        }
    }

    private static func presentation(
        from loaded: LoadedCompetitionJournal,
        context: CompetitionEnvironmentContext,
        configuration: LocalCompetitionRuntimeConfiguration,
        ownerDisplayName: String = LocalCompetitionIdentity.ownerDisplayName,
        opponentDisplayName: String = LocalCompetitionIdentity.opponentDisplayName,
        opponentIdentity: String = LocalCompetitionIdentity.opponentIdentity
    ) -> LocalCompetitionPresentation {
        let projection = loaded.projection
        let competition = projection.competition
        let terminal = terminalPresentation(for: competition.lifecycle)
        let lifecycle = lifecyclePresentation(
            competition.lifecycle,
            direction: loaded.journal.genesis.direction
        )
        let plan = competition.opponentPlan
        let acceptedConfiguration = plan.map {
            LocalCompetitionAcceptedPresentation(
                schedule: $0.schedule,
                difficulty: $0.difficulty
            )
        }
        let currentDayOrdinal = currentDayOrdinal(
            schedule: competition.schedule,
            now: context.instant.wallDate
        )
        let days = dayPresentations(
            projection: projection,
            now: context.instant.wallDate,
            terminal: terminal
        )
        let liveOwnerPoints = min(
            ActivityScore.maximumCompetitionPoints,
            projection.scoreLedger.entries.reduce(0) {
                $0 + ($1.acceptedScore?.points ?? 0)
            }
        )
        let liveOpponentPoints = days.reduce(0) {
            $0 + ($1.opponentRevealedPoints ?? 0)
        }
        let latestRefresh = projection.activityRefresh.latestAttempt.map {
            LocalCompetitionRefreshPresentation(
                trigger: $0.trigger,
                attemptedAt: $0.attemptedAt,
                readAt: $0.readAt,
                status: $0.readStatus
            )
        }
        return LocalCompetitionPresentation(
            id: competition.id,
            ownerDisplayName: ownerDisplayName,
            opponentDisplayName: opponentDisplayName,
            opponentIdentity: opponentIdentity,
            lifecycle: lifecycle,
            acceptedConfiguration: acceptedConfiguration,
            userPoints: terminal?.userPoints ?? liveOwnerPoints,
            opponentPoints: terminal?.opponentPoints ?? liveOpponentPoints,
            days: days,
            currentDayOrdinal: currentDayOrdinal,
            lastRefresh: latestRefresh,
            tally: tallyPresentation(
                lifecycle: competition.lifecycle,
                configuration: configuration
            ),
            terminalResult: terminal,
            evaluatedAt: context.instant.wallDate,
            timeZoneIdentifier: context.timeZoneIdentifier,
            lastSuccessfulFullWindowRefreshAt:
                projection.activityRefresh.lastSuccessfulFullWindowRefreshAt
        )
    }

    static func lifecyclePresentation(
        _ lifecycle: CompetitionLifecycle,
        direction: InvitationDirection
    ) -> LocalCompetitionLifecyclePresentation {
        switch lifecycle {
        case let .pendingInvitation(invitation):
            return .pending(
                direction: invitation.direction,
                createdAt: invitation.createdAt,
                expiresAt: invitation.expiresAt
            )
        case let .declined(at): return .declined(at: at, direction: direction)
        case let .expired(at): return .expired(at: at, direction: direction)
        case .scheduled: return .scheduled
        case let .active(day): return .active(dayOrdinal: day.ordinal)
        case .endsToday: return .endsToday
        case let .tallying(tally): return .tallying(startedAt: tally.startedAt)
        case let .completed(completed):
            return .completed(
                outcome: completed.outcome,
                basis: completed.basis,
                completedAt: completed.completedAt
            )
        case let .archived(archived):
            return .archived(
                outcome: archived.completed.outcome,
                basis: archived.completed.basis,
                completedAt: archived.completed.completedAt,
                archivedAt: archived.archivedAt
            )
        }
    }

    static func terminalPresentation(
        for lifecycle: CompetitionLifecycle
    ) -> LocalCompetitionTerminalPresentation? {
        let completed: CompletedCompetition
        switch lifecycle {
        case let .completed(value): completed = value
        case let .archived(value): completed = value.completed
        default: return nil
        }
        return LocalCompetitionTerminalPresentation(
            userPoints: completed.snapshot.userPoints,
            opponentPoints: completed.snapshot.opponentPoints,
            outcome: completed.outcome,
            basis: completed.basis,
            completedAt: completed.completedAt
        )
    }

    static func currentDayOrdinal(
        schedule: CompetitionSchedule?,
        now: Date
    ) -> Int? {
        guard let schedule,
              let days = try? schedule.calendar.sevenDayWindow(
                  startingOn: schedule.startDay
              )
        else {
            return nil
        }
        for (offset, day) in days.enumerated() {
            guard let start = try? schedule.calendar.startOfDay(day),
                  let nextDay = try? schedule.calendar.day(after: day),
                  let end = try? schedule.calendar.startOfDay(nextDay)
            else {
                continue
            }
            if now >= start, now < end { return offset + 1 }
        }
        return nil
    }

    private static func dayPresentations(
        projection: CompetitionReplayProjection,
        now: Date,
        terminal: LocalCompetitionTerminalPresentation?
    ) -> [LocalCompetitionDayPresentation] {
        guard let schedule = projection.competition.schedule,
              let plan = projection.competition.opponentPlan,
              let days = try? schedule.calendar.sevenDayWindow(
                  startingOn: schedule.startDay
              )
        else {
            return []
        }
        let latestByOrdinal = Dictionary(
            uniqueKeysWithValues: (
                projection.activityRefresh.latestAttempt?.days ?? []
            ).map { ($0.ordinal, $0) }
        )
        return days.enumerated().map { offset, day in
            let ordinal = offset + 1
            let start = try? schedule.calendar.startOfDay(day)
            let end = try? schedule.calendar.startOfDay(
                schedule.calendar.day(after: day)
            )
            let isFuture = start.map { now < $0 } ?? true
            let isToday = !isFuture && end.map { now < $0 } == true
            let ledgerEntry = projection.scoreLedger.entry(
                forDayOrdinal: ordinal
            )
            let notSynced: LocalCompetitionOwnerAvailability =
                isToday && ledgerEntry?.acceptedScore == nil
                    ? .notSyncedYet : .missing
            let availability: LocalCompetitionOwnerAvailability
            if isFuture {
                availability = .notYetOccurred
            } else if let latest = latestByOrdinal[ordinal]?.availability {
                switch latest {
                case .notYetOccurred: availability = .notYetOccurred
                case .observed: availability = .observed
                case .missing: availability = notSynced
                case let .unavailable(reason):
                    availability = .unavailable(reason: reason)
                }
            } else {
                availability = notSynced
            }
            let latestSnapshot: ActivitySnapshot?
            if case let .observed(snapshot) =
                latestByOrdinal[ordinal]?.availability {
                latestSnapshot = snapshot
            } else {
                latestSnapshot = nil
            }
            let opponentPoints: Double?
            if terminal != nil {
                opponentPoints = Double(plan.days[offset].finalPoints)
            } else if isFuture {
                opponentPoints = nil
            } else if let start, let end {
                let progress: Int
                if now >= end {
                    progress = 10_000
                } else {
                    let duration = max(1, end.timeIntervalSince(start))
                    let fraction = max(
                        0,
                        min(1, now.timeIntervalSince(start) / duration)
                    )
                    progress = Int((fraction * 10_000).rounded(.down))
                }
                opponentPoints = Double(
                    (try? plan.revealedPoints(
                        dayOrdinal: ordinal,
                        progressBasisPoints: progress
                    )) ?? 0
                )
            } else {
                opponentPoints = nil
            }
            return LocalCompetitionDayPresentation(
                day: day,
                ordinal: ordinal,
                ownerAcceptedPoints: ledgerEntry?.acceptedScore?.points,
                ownerLatestAvailability: availability,
                opponentRevealedPoints: opponentPoints,
                ownerAcceptedSnapshot: ledgerEntry?.acceptedScore?.snapshot,
                ownerLatestSnapshot: latestSnapshot
            )
        }
    }

    private static func tallyPresentation(
        lifecycle: CompetitionLifecycle,
        configuration: LocalCompetitionRuntimeConfiguration
    ) -> LocalCompetitionTallyPresentation? {
        guard case let .tallying(tally) = lifecycle else { return nil }
        let reconciliation = tally.reconciliation
        let attention: LocalCompetitionTallyAttention?
        guard let latest = reconciliation.latestAttempt else {
            attention = .noRead
            return LocalCompetitionTallyPresentation(
                attention: attention,
                consecutiveStableCompleteReads: 0,
                stabilityStart: nil,
                bestAvailableDeadline: tally.startedAt.addingTimeInterval(
                    configuration.bestAvailableGrace
                )
            )
        }
        if latest.completeWindowContent == nil {
            attention = .incomplete(
                missingOrdinals: latest.missingOrdinals,
                unavailableOrdinals: latest.unavailableOrdinals
            )
        } else {
            let unaccepted = Set(1...7).subtracting(
                latest.acceptedScoreOrdinals
            )
            if !unaccepted.isEmpty {
                attention = .unacceptedScores(ordinals: unaccepted)
            } else if !latest.opponentPlanIsFinal {
                attention = .opponentPlanUnavailable
            } else {
                attention = .awaitingStability
            }
        }
        return LocalCompetitionTallyPresentation(
            attention: attention,
            consecutiveStableCompleteReads:
                reconciliation.consecutiveStableCompleteReads,
            stabilityStart: reconciliation.stabilityStart,
            bestAvailableDeadline: tally.startedAt.addingTimeInterval(
                configuration.bestAvailableGrace
            )
        )
    }
}
