import CompetitionCore
import SwiftUI

struct CreateCompetitionView: View {
    let status: CompetitionFeature.ChallengeSheetStatus
    let timeZoneIdentifier: String
    let evaluatedAt: Date
    @Binding var recipientCode: String
    let recipient: CompetitionFeature.InviteRecipient?
    let recipientStatus: CompetitionFeature.InviteRecipientStatus
    var metrics: Binding<CompetitionMetrics>? = nil
    var requestSleepAccess: (() -> Void)? = nil
    let senderName: String?
    var ownChallengeLink: URL? = nil
    var friends: [FriendPerson] = []
    var competitions: [LocalCompetitionPresentation] = []
    var chooseFriend: ((FriendPerson) -> Void)? = nil
    var searchPeople: (() -> Void)? = nil
    var practice: CompetitionPracticeStart? = nil
    let findRecipient: () -> Void
    let create: () -> Void
    let openChallenge: (CompetitionID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @FocusState private var recipientCodeIsFocused: Bool
    @State private var entersLink = false
    @State private var picksBot = false
    @State private var botSelection: OpponentDifficulty = .pacer
    @State private var botMetrics: CompetitionMetrics = .threeRings
    @State private var shadowRivalID: String?
    @State private var hasAttemptedPractice = false

    private var isPicking: Bool { recipient == nil && !entersLink && !picksBot }

    var body: some View {
        let pinsControl = !dynamicTypeSize.isAccessibilitySize && !isPicking
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if isPicking {
                    picker
                } else if picksBot {
                    Text(PracticeMatchSheet.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                    botPicker
                    if dynamicTypeSize.isAccessibilitySize {
                        practiceControlSlot
                    }
                } else {
                    recipientSelection
                    if let metrics {
                        CompetitionMetricPicker(
                            selection: metrics,
                            requestSleepAccess: requestSleepAccess
                        )
                    }
                    CompetitionRulesCard(
                        source: .remoteParticipants,
                        metrics: metrics?.wrappedValue ?? .threeRings
                    )
                    Text(competitionTimeZoneText(timeZoneIdentifier, locale: locale))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("competition.create.time-zone")
                    if dynamicTypeSize.isAccessibilitySize {
                        controlSlot
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .pinnedHeader { header }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if recipientCodeIsFocused {
                Button("Done") { recipientCodeIsFocused = false }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("competition.create.keyboard-done")
                    .pinnedFooter()
            } else if pinsControl {
                Group {
                    if picksBot {
                        practiceControlSlot
                    } else {
                        controlSlot
                    }
                }
                .pinnedFooter()
            }
        }
        .moving(Motion.settle, value: status.controlPhase)
        .moving(Motion.settle, value: recipient?.displayName)
        .moving(Motion.settle, value: competitionRecipientErrorText(recipientStatus))
        .moving(Motion.settle, value: showsPracticeError)
        .moving(Motion.settle, value: botSelection == .shadow)
        .moving(Motion.settle, value: ownChallengeLink)
        .moving(Motion.settle, value: isPicking)
        .background(Theme.ground)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.ground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.create.card")
        .sensoryFeedback(.success, trigger: isSent) { !$0 && $1 }
        .onChange(of: isSent) { _, sent in if sent { Sounds.play(.sent) } }
        .sensoryFeedback(.error, trigger: status.controlPhase == .failed) { _, new in new }
        .sensoryFeedback(.error, trigger: showsPracticeError) { _, new in new }
        .onChange(of: practice?.isStarting) { wasStarting, isStarting in
            if hasAttemptedPractice, wasStarting == true, isStarting == false, practice?.failed == false {
                dismiss()
            }
        }
        .sensoryFeedback(.error, trigger: recipientStatus) { _, new in
            competitionRecipientErrorText(new) != nil
        }
        .onChange(of: recipientStatus) { _, newValue in
            if let text = competitionRecipientErrorText(newValue) {
                announce(text)
            }
        }
        .onChange(of: recipient) { _, newValue in
            if newValue != nil, let recipient {
                announce("Found \(recipient.displayName)")
            }
        }
        .onChange(of: status) { oldValue, newValue in
            switch newValue {
            case .sent:
                if case .sent = oldValue { return }
                announce("Challenge sent")
            case let .failed(failure):
                announce(failureText(failure))
            case .ready, .creating, .alreadyChallenged, .challengedYou, .inMatch:
                break
            }
        }
    }

    private func failureText(_ failure: CompetitionFeature.InviteCreationFailure) -> String {
        failure == .recipientGone
            ? "You can’t challenge \(recipientName) right now."
            : competitionInviteFailureText(failure, opponentName: recipientName)
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    private var isSent: Bool {
        status.controlPhase == .sent || status.controlPhase == .accepted
    }

    private var showsPracticeError: Bool {
        hasAttemptedPractice && practice?.failed == true && practice?.isStarting == false
    }

    private var isPracticeBusy: Bool {
        practice?.isStarting == true || (hasAttemptedPractice && practice?.failed == false)
    }

    private var isLocked: Bool {
        if picksBot { return isPracticeBusy }
        return switch status {
        case .creating, .sent: true
        case .ready, .alreadyChallenged, .challengedYou, .inMatch, .failed: false
        }
    }

    private var canFind: Bool {
        !isLocked
            && recipientStatus != .lookingUp
            && !recipientCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var codeBinding: Binding<String> {
        Binding(
            get: { recipientCode },
            set: { newValue in
                guard newValue.contains(where: \.isNewline) else {
                    recipientCode = newValue
                    return
                }
                let code = newValue.filter { !$0.isNewline }
                recipientCode = code
                if !isLocked, recipientStatus != .lookingUp,
                   !code.trimmingCharacters(in: .whitespaces).isEmpty {
                    find()
                }
            }
        )
    }

    private func find() {
        recipientCodeIsFocused = false
        findRecipient()
    }

    private var canGoBack: Bool { !isPicking && !isLocked }

    private func goBack() {
        recipientCodeIsFocused = false
        entersLink = false
        picksBot = false
        hasAttemptedPractice = false
        recipientCode = ""
    }

    private var recipientName: String {
        recipient?.displayName ?? "them"
    }

    private func moment(_ date: Date) -> String {
        competitionMomentText(date, now: evaluatedAt, locale: locale, timeZone: timeZone)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            if canGoBack {
                CompetitionDrawerBackButton(action: goBack)
                    .accessibilityIdentifier("competition.create.back")
            }
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(Motion.fade, value: title)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)

            CompetitionDrawerCloseButton { dismiss() }
                .accessibilityIdentifier("competition.create.done")
        }
    }

    private var picker: some View {
        let inset: CGFloat = dynamicTypeSize.isAccessibilitySize ? Theme.cardInset : Theme.rowInset
        return VStack(alignment: .leading, spacing: 28) {
            if !friends.isEmpty {
                pickerGroup("A friend", id: "competition.create.friends") {
                    ForEach(Array(friends.enumerated()), id: \.element.id) { index, friend in
                        if index > 0 { CompetitionRowDivider(inset: inset) }
                        friendRow(friend)
                    }
                }
            }
            pickerGroup("Someone else", id: "competition.create.someone-else") {
                if let searchPeople {
                    Button(action: searchPeople) {
                        pickerRowLabel("Search people", systemImage: "magnifyingglass", opens: true)
                    }
                    .buttonStyle(CompetitionRowButtonStyle())
                    .accessibilityIdentifier("competition.create.search-people")
                    CompetitionRowDivider(inset: inset)
                }
                Button { entersLink = true } label: {
                    pickerRowLabel("Paste a challenge link", systemImage: "link", opens: true)
                }
                .buttonStyle(CompetitionRowButtonStyle())
                .accessibilityIdentifier("competition.create.paste-link")
                if let ownChallengeLink {
                    CompetitionRowDivider(inset: inset)
                    ShareLink(
                        item: ownChallengeLink,
                        subject: Text("My HealthComp challenge link"),
                        message: Text("Challenge me to a week of rings on HealthComp.")
                    ) {
                        pickerRowLabel("Share your link", systemImage: "square.and.arrow.up", opens: false)
                    }
                    .buttonStyle(CompetitionRowButtonStyle())
                    .transition(Motion.appear)
                    .accessibilityIdentifier("competition.create.share-own-link")
                }
            }
            if practice != nil {
                pickerGroup("A bot", id: "competition.create.bot-group") {
                    botPickerRow
                }
            }
        }
    }

    private var shadowRivals: [PracticeShadowRival] {
        practice?.shadowRivals ?? []
    }

    private var selectedShadowRival: PracticeShadowRival? {
        if let shadowRivalID, let found = shadowRivals.first(where: { $0.id == shadowRivalID }) {
            return found
        }
        return shadowRivals.first
    }

    private var botPickerRow: some View {
        let blocker = PracticeMatch.startBlocker(in: competitions)
        let detail = blocker ?? "Practice against a set pace"
        let isDimmed = blocker != nil
        let stacks = dynamicTypeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 14))
        return Button {
            botSelection = .pacer
            shadowRivalID = shadowRivals.first?.id
            hasAttemptedPractice = false
            picksBot = true
        } label: {
            HStack(spacing: 12) {
                layout {
                    PersonAvatar(name: "Pacer", size: 46, isBot: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Play a bot")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(isDimmed ? Theme.ink : Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isDimmed {
                    DisclosureChevron()
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, Theme.cardInset)
            .frame(minHeight: 74)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionRowButtonStyle())
        .disabled(isDimmed)
        .compositingGroup()
        .opacity(isDimmed ? 0.55 : 1)
        .accessibilityIdentifier("competition.create.bot")
    }

    private var botPicker: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 12) {
                PracticePacePicker(selection: $botSelection)
                PracticeShadowOptionCard(
                    activeRival: selectedShadowRival,
                    hasRivals: !shadowRivals.isEmpty,
                    isSelected: botSelection == .shadow
                ) {
                    if shadowRivalID == nil { shadowRivalID = shadowRivals.first?.id }
                    botSelection = .shadow
                }
            }
            .sensoryFeedback(.selection, trigger: botSelection)

            if botSelection == .shadow, !shadowRivals.isEmpty {
                PracticeShadowRivalPicker(
                    rivals: shadowRivals,
                    selectedID: $shadowRivalID
                )
                .transition(Motion.appear)
            }

            CompetitionMetricPicker(
                selection: $botMetrics,
                requestSleepAccess: requestSleepAccess
            )
        }
    }

    private var practiceControlSlot: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsPracticeError {
                Text(PracticeMatchSheet.startError)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Motion.appear)
                    .accessibilityIdentifier("competition.practice.error")
            }
            Button {
                guard let practice else { return }
                hasAttemptedPractice = true
                if botSelection == .shadow {
                    guard let rival = selectedShadowRival else { return }
                    practice.start(.shadow(rival, metrics: botMetrics))
                } else {
                    practice.start(.bot(botSelection, metrics: botMetrics))
                }
            } label: {
                BusyLabel("Start Tomorrow", isBusy: isPracticeBusy)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isPracticeBusy || practice == nil || (botSelection == .shadow && selectedShadowRival == nil))
            .accessibilityLabel("Start Tomorrow")
            .accessibilityValue(isPracticeBusy ? "Action in progress" : "")
            .accessibilityIdentifier("competition.practice.start")
        }
    }

    private func friendRow(_ friend: FriendPerson) -> some View {
        let blocker: String? = friendChallengeBlocker(identity: friend.identity, competitions: competitions)
        let status: String? = friendStatusLine(
            identity: friend.identity,
            competitions: competitions,
            locale: locale,
            timeZone: timeZone
        )
        let detail: String = blocker ?? status ?? "No matches yet"
        let isDimmed: Bool = blocker != nil
        return Button { chooseFriend?(friend) } label: {
            HStack(spacing: 12) {
                FriendsPersonLabel(
                    person: friend,
                    detail: detail,
                    detailColor: isDimmed ? Theme.ink : Theme.secondary
                )
                if blocker == nil {
                    DisclosureChevron()
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, Theme.cardInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionRowButtonStyle())
        .disabled(isDimmed || chooseFriend == nil)
        .compositingGroup()
        .opacity(isDimmed ? 0.55 : 1)
        .accessibilityIdentifier("competition.create.friend.\(friend.id.uuidString.lowercased())")
    }

    private func pickerRowLabel(_ title: String, systemImage: String, opens: Bool) -> some View {
        let stacks: Bool = dynamicTypeSize.isAccessibilitySize
        let layout: AnyLayout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 14))
        return HStack(spacing: 12) {
            layout {
                Image(systemName: systemImage)
                    .font(.headline)
                    .frame(width: 46, height: 46)
                    .background(Theme.control, in: Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if opens {
                DisclosureChevron()
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 12)
        .padding(.horizontal, Theme.cardInset)
        .frame(minHeight: 70)
        .contentShape(Rectangle())
    }

    private func pickerGroup<Content: View>(
        _ title: String,
        id: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title).padding(.horizontal, 4)
            VStack(spacing: 0) { content() }
                .themePanel()
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private var recipientSelection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if entersLink {
                linkEntry
            }
            if let recipient {
                CompetitionChallengeStage(
                    ownName: senderName ?? "",
                    opponentName: recipient.displayName,
                    opponentPhoto: recipient.photoOwner,
                    title: "Challenge \(recipient.displayName)",
                    detail: entersLink
                        ? "Check that this is the right person." : "Seven days. Most points wins.",
                    isAnswered: isSent,
                    titleIdentifier: "competition.create.recipient-name"
                )
                .transition(Motion.appear)
            }
        }
        .foregroundStyle(Theme.ink)
    }

    @ViewBuilder
    private var linkEntry: some View {
        Text("Paste the link they shared, or send them yours. Only they can accept your challenge.")
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
        TextField("Challenge link", text: codeBinding, axis: .vertical)
            .focused($recipientCodeIsFocused)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.body.monospaced())
            .lineLimit(3, reservesSpace: true)
            .submitLabel(.search)
            .padding(Theme.cardInset)
            .themePanel()
            .disabled(isLocked)
            .accessibilityIdentifier("competition.create.recipient-code")
        Button(action: find) {
            BusyLabel("Find", isBusy: recipientStatus == .lookingUp)
        }
        .buttonStyle(SecondaryButtonStyle())
        .disabled(!canFind)
        .accessibilityValue(recipientStatus == .lookingUp ? "Finding account" : "")
        .accessibilityIdentifier("competition.create.find-recipient")
        if let ownChallengeLink {
            ShareLink(
                item: ownChallengeLink,
                subject: Text("My HealthComp challenge link"),
                message: Text("Challenge me to a week of rings on HealthComp.")
            ) {
                Label("Share Your Link", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SecondaryButtonStyle())
            .transition(Motion.appear)
            .accessibilityIdentifier("competition.create.share-own-link")
        }
        if let error = competitionRecipientErrorText(recipientStatus) {
            Text(error)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .transition(Motion.appear)
                .accessibilityIdentifier("competition.create.recipient-error")
        }
    }

    private var title: String {
        if picksBot { return "Pick a bot" }
        if case .sent = status { return "Challenge sent" }
        return entersLink ? "Paste a challenge link" : "Challenge someone"
    }

    private var controlSlot: some View {
        ZStack(alignment: .top) {
            control
                .id(status.controlPhase)
                .transition(Motion.appear)
        }
        .geometryGroup()
    }

    @ViewBuilder
    private var control: some View {
        switch status {
        case .ready, .creating:
            createButton(title: "Create Challenge")

        case let .alreadyChallenged(challenge):
            VStack(alignment: .leading, spacing: 10) {
                Text(alreadyChallengedText(challenge))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("competition.create.already-pending")
                Button("Open Challenge") { openChallenge(challenge.id) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("competition.create.open-existing")
            }

        case let .challengedYou(challenge):
            conflictControl(
                "\(challenge.opponentDisplayName) already challenged you.",
                button: "Review Challenge",
                id: challenge.id
            )

        case let .inMatch(match):
            conflictControl(
                "You already have a match with \(match.opponentDisplayName).",
                button: "View Match",
                id: match.id
            )

        case let .sent(_, challenge, link):
            sentControl(challenge: challenge, link: link)

        case .failed(.connection):
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    competitionInviteFailureText(.connection, opponentName: recipientName),
                    systemImage: "wifi.exclamationmark"
                )
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .accessibilityIdentifier("competition.create.send-error")
                createButton(title: "Try Again")
            }

        case .failed(.unavailable):
            Label(
                competitionInviteFailureText(.unavailable, opponentName: recipientName),
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
            .accessibilityIdentifier("competition.create.configuration-error")

        case .failed(.recipientGone):
            Text(failureText(.recipientGone))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("competition.create.recipient-unavailable")

        case .failed(.conflict):
            Text(competitionInviteFailureText(.conflict, opponentName: recipientName))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("competition.create.conflict")

        case let .failed(failure):
            Text(competitionInviteFailureText(failure, opponentName: recipientName))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("competition.create.already-pending")
        }
    }

    private func conflictControl(_ text: String, button: String, id: CompetitionID) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("competition.create.conflict")
            Button(button) { openChallenge(id) }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("competition.create.open-existing")
        }
    }

    @ViewBuilder
    private func sentControl(
        challenge: LocalCompetitionPresentation?,
        link: CompetitionInviteShareLink?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let challenge, !challenge.isPending {
                Text(competitionStatusText(challenge, style: .row, locale: locale, timeZone: timeZone).line)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            } else {
                if let link {
                    ShareLink(
                        item: competitionShareMessage(senderName: senderName, link: link),
                        subject: Text("Join my HealthComp match")
                    ) {
                        Label("Share Challenge", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityHint(
                        "Opens the system share sheet. The private link is not read aloud."
                    )
                    .accessibilityIdentifier("competition.create.share")
                }
                Text(waitingText(challenge))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func waitingText(_ challenge: LocalCompetitionPresentation?) -> String {
        let name = challenge?.opponentDisplayName ?? recipientName
        if let expiresAt = challenge?.pendingExpiresAt {
            return "\(name) gets it in HealthComp. Waiting for \(name). Expires \(moment(expiresAt))."
        }
        return "\(name) gets it in HealthComp. Waiting for \(name). Expires in 24 hours."
    }

    private func alreadyChallengedText(_ challenge: LocalCompetitionPresentation) -> String {
        let sentence = "You already challenged \(challenge.opponentDisplayName)."
        guard let expiresAt = challenge.pendingExpiresAt else { return sentence }
        return "\(sentence) Expires \(moment(expiresAt))."
    }

    private func createButton(title: String) -> some View {
        let isCreating = status == .creating
        return Button(action: create) {
            BusyLabel(title, isBusy: isCreating)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(isCreating || recipient == nil || recipientStatus == .lookingUp)
        .accessibilityLabel(isCreating ? "Creating challenge" : title)
        .accessibilityIdentifier("competition.create.button")
    }
}

enum ChallengeControlPhase: Hashable {
    case compose, existing, sent, accepted, failed
}

extension CompetitionFeature.ChallengeSheetStatus {
    var controlPhase: ChallengeControlPhase {
        switch self {
        case .ready, .creating: .compose
        case .alreadyChallenged, .challengedYou, .inMatch: .existing
        case let .sent(_, challenge, _): challenge?.isPending == false ? .accepted : .sent
        case .failed: .failed
        }
    }
}

extension LocalCompetitionPresentation {
    var isPending: Bool {
        if case .pending = lifecycle { return true }
        return false
    }

    var pendingExpiresAt: Date? {
        if case let .pending(_, _, expiresAt) = lifecycle { return expiresAt }
        return nil
    }
}

func competitionTimeZoneText(_ identifier: String, locale: Locale = .current) -> String {
    let name = TimeZone(identifier: identifier)?
        .localizedName(for: .generic, locale: locale) ?? identifier
    return "Days run midnight to midnight, \(name)."
}

func competitionShareMessage(
    senderName: String?,
    link: CompetitionInviteShareLink
) -> String {
    guard let senderName, !senderName.isEmpty else {
        return "Join me for a week of rings on HealthComp: \(link.url.absoluteString)"
    }
    return "\(senderName) challenged you to a week of rings on HealthComp: \(link.url.absoluteString)"
}

func competitionRecipientErrorText(
    _ status: CompetitionFeature.InviteRecipientStatus
) -> String? {
    switch status {
    case .idle, .lookingUp: nil
    case .invalidCode: "That isn’t a full challenge link. Ask them to share it again."
    case .ownCode: "That’s your own link. Ask them for theirs."
    case .notFound: "No account has this link. Check it and try again."
    case .connectionFailed: "Couldn’t look up that link. Check your connection and try again."
    }
}

func competitionInviteFailureText(
    _ failure: CompetitionFeature.InviteCreationFailure,
    opponentName: String
) -> String {
    switch failure {
    case .connection:
        return "Couldn’t send the challenge. Check your connection and try again."
    case .unavailable:
        #if DEBUG || HEALTHCOMP_STAGING
        return "Challenge links are not configured for this build."
        #else
        return "Challenges aren’t available right now."
        #endif
    case .recipientGone:
        return "You can’t challenge \(opponentName)."
    case .alreadyPending:
        return "You already challenged \(opponentName). It expires 24 hours after you sent it."
    case .conflict:
        return "You already have a challenge or match with \(opponentName)."
    }
}

struct ChallengeFromLinkView: View {
    let link: MainTabFeature.ChallengeFromLink
    let ownName: String
    let status: CompetitionFeature.ChallengeSheetStatus
    var metrics: Binding<CompetitionMetrics>? = nil
    var requestSleepAccess: (() -> Void)? = nil
    let send: () -> Void
    let retry: () -> Void
    let openCompetition: (CompetitionID) -> Void
    let close: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let pinsControl = !dynamicTypeSize.isAccessibilitySize
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ZStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 12) { content }
                        .id(link.status)
                        .transition(Motion.appear)
                }
                if !pinsControl, case .ready = link.status {
                    controlSlot
                        .transition(Motion.appear)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .pinnedHeader { header }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            if pinsControl, case .ready = link.status {
                controlSlot
                    .pinnedFooter()
                    .transition(Motion.appear)
            }
        }
        .moving(Motion.settle, value: controlPhase)
        .background(Theme.ground)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.ground)
        .interactiveDismissDisabled(status == .creating)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.link.sheet")
        .sensoryFeedback(.error, trigger: status.controlPhase == .failed) { _, new in new }
        .sensoryFeedback(.error, trigger: linkFailed) { _, new in new }
        .onChange(of: link.status) { _, newValue in
            switch newValue {
            case let .ready(name): announce("Challenge \(name)?")
            case .ownLink: announce("That’s your link")
            case .unavailable: announce("Link not found. This challenge link isn’t active.")
            case .retryable: announce("Couldn’t connect. Check your connection and try again.")
            case .resolving: break
            }
        }
        .onChange(of: status) { _, newValue in
            switch newValue {
            case .creating: announce("Sending")
            case let .failed(failure): announce(competitionInviteFailureText(failure, opponentName: name))
            default: break
            }
        }
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("New challenge")
                .font(.title2.bold())
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            CompetitionDrawerCloseButton(action: close)
                .accessibilityIdentifier("competition.link.close")
        }
    }

    private var linkFailed: Bool {
        link.status == .unavailable || link.status == .retryable
    }

    private var controlPhase: ChallengeControlPhase {
        switch status.controlPhase {
        case .sent, .accepted: .compose
        case let phase: phase
        }
    }

    private var controlSlot: some View {
        ZStack(alignment: .top) {
            control
                .id(controlPhase)
                .transition(Motion.appear)
        }
        .geometryGroup()
    }

    @ViewBuilder
    private var content: some View {
        switch link.status {
        case .resolving:
            ProgressView("Opening link…")
                .waitingFade()
                .frame(maxWidth: .infinity, minHeight: 200)
        case let .ready(name):
            CompetitionChallengeStage(
                ownName: ownName,
                opponentName: name,
                title: "Challenge \(name)?",
                detail: "Seven days. Most points wins.",
                isAnswered: false,
                titleIdentifier: "competition.link.name"
            )
            if let metrics {
                CompetitionMetricPicker(
                    selection: metrics,
                    requestSleepAccess: requestSleepAccess
                )
            }
            CompetitionRulesCard(
                source: .remoteParticipants,
                opponentName: name,
                metrics: metrics?.wrappedValue ?? .threeRings,
                startsWithSharing: true
            )
        case .ownLink:
            message("That’s your link", "Share it with someone so they can challenge you.")
        case .unavailable:
            message("Link not found", "This challenge link isn’t active. Ask for a new one.")
        case .retryable:
            message("Couldn’t connect", "Check your connection and try again.")
            Button("Try Again", action: retry)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("competition.link.retry")
        }
    }

    private func message(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(body)
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var name: String {
        if case let .ready(name) = link.status { return name }
        return "them"
    }

    @ViewBuilder
    private var control: some View {
        switch status {
        case .ready, .creating, .sent:
            VStack(spacing: 10) {
                ZStack {
                    if status == .ready {
                        Button("Send Challenge", action: send)
                            .buttonStyle(PrimaryButtonStyle())
                            .transition(Motion.appear)
                            .accessibilityIdentifier("competition.link.send")
                    } else {
                        HStack(spacing: 10) {
                            ProgressView()
                                .waitingFade()
                            Text("Sending…")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .transition(Motion.appear)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("\(name) will see it in HealthComp.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
        case let .alreadyChallenged(challenge):
            existing("You already challenged \(challenge.opponentDisplayName).", "Open Challenge", challenge.id)
        case let .challengedYou(challenge):
            existing("\(challenge.opponentDisplayName) already challenged you.", "Review Challenge", challenge.id)
        case let .inMatch(match):
            existing("You already have a match with \(match.opponentDisplayName).", "View Match", match.id)
        case let .failed(failure):
            VStack(alignment: .leading, spacing: 8) {
                Text(competitionInviteFailureText(failure, opponentName: name))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("competition.create.send-error")
                if failure == .connection {
                    Button("Try Again", action: send)
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("competition.link.send")
                }
            }
        }
    }

    private func existing(_ text: String, _ button: String, _ id: CompetitionID) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("competition.create.conflict")
            Button(button) { openCompetition(id) }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("competition.create.open-existing")
        }
    }
}
