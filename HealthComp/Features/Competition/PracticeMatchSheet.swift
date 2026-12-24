import CompetitionCore
import SwiftUI

struct CompetitionPracticeStart {
    let isStarting: Bool
    let failed: Bool
    var shadowRivals: [PracticeShadowRival] = []
    let start: (PracticeStartTarget) -> Void
}

struct PracticeMatchSheet: View {
    let practice: CompetitionPracticeStart
    var requestSleepAccess: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var selection: OpponentDifficulty = .pacer
    @State private var metrics: CompetitionMetrics = .threeRings
    @State private var shadowRivalID: String?
    @State private var hasAttempted = false

    static let shadowDefaultBars: [CGFloat] = [14, 20, 12, 22, 16, 26, 19]
    static let shadowDetail = "Modeled on a past rival’s week, with natural variation."
    static let shadowLockedDetail = "Play at least 3 days with someone to unlock their Shadow."
    static let subtitle = "Seven days against a bot, scaled to your last two weeks. It doesn’t count toward your record."
    static let startError = "Couldn’t start the practice match. Try again."

    var body: some View {
        NavigationStack {
            GroupMatchPage {
                GroupMatchHeading("Pick a bot", detail: Self.subtitle)
                PracticePacePicker(selection: $selection)
                if !practice.shadowRivals.isEmpty {
                    PracticeShadowOptionCard(
                        activeRival: selectedShadowRival,
                        hasRivals: true,
                        isSelected: selection == .shadow
                    ) {
                        if shadowRivalID == nil { shadowRivalID = practice.shadowRivals.first?.id }
                        selection = .shadow
                    }
                }
                if selection == .shadow, !practice.shadowRivals.isEmpty {
                    PracticeShadowRivalPicker(
                        rivals: practice.shadowRivals,
                        selectedID: $shadowRivalID
                    )
                    .transition(Motion.appear)
                }
                CompetitionMetricPicker(
                    selection: $metrics,
                    requestSleepAccess: requestSleepAccess
                )
                .padding(.top, 16)
            } actions: {
                startControl
            }
            .sensoryFeedback(.selection, trigger: selection)
            .moving(Motion.settle, value: showsError)
            .moving(Motion.settle, value: selection == .shadow)
            .navigationTitle("Practice match")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("competition.practice.cancel")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("competition.practice.sheet")
        }
        .presentationBackground(Theme.ground)
        .sensoryFeedback(.error, trigger: showsError) { _, new in new }
        .onAppear { hasAttempted = false }
    }

    private var showsError: Bool {
        hasAttempted && practice.failed && !practice.isStarting
    }

    private var isBusy: Bool {
        practice.isStarting || (hasAttempted && !practice.failed)
    }

    private var selectedShadowRival: PracticeShadowRival? {
        if let shadowRivalID, let match = practice.shadowRivals.first(where: { $0.id == shadowRivalID }) {
            return match
        }
        return practice.shadowRivals.first
    }

    private var startControl: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsError {
                Text(Self.startError)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Motion.appear)
                    .accessibilityIdentifier("competition.practice.error")
            }
            Button {
                hasAttempted = true
                if selection == .shadow, let rival = selectedShadowRival {
                    practice.start(.shadow(rival, metrics: metrics))
                } else {
                    practice.start(.bot(selection, metrics: metrics))
                }
            } label: {
                BusyLabel("Start Tomorrow", isBusy: isBusy)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isBusy || (selection == .shadow && selectedShadowRival == nil))
            .accessibilityLabel("Start Tomorrow")
            .accessibilityValue(isBusy ? "Action in progress" : "")
            .accessibilityIdentifier("competition.practice.start")
        }
    }
}

struct PracticePacePicker: View {
    @Binding var selection: OpponentDifficulty

    var body: some View {
        ForEach(PracticePace.options) { pace in
            GroupMatchOptionCard(
                title: pace.name,
                detail: pace.tagline,
                isSelected: selection == pace.id,
                identifier: "competition.practice.pace.\(pace.id.rawValue)"
            ) {
                PracticePaceBars(heights: pace.bars)
            } leading: {
                PersonAvatar(name: pace.name, size: 46, isBot: true)
            } action: {
                selection = pace.id
            }
        }
    }
}

struct PracticePaceBars: View {
    let heights: [CGFloat]

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, height in
                let tall = height * 1.3
                SlantedBar()
                    .fill(Theme.ink)
                    .frame(width: 7, height: tall)
                    .offset(x: SlantedBar.lean(tall))
            }
        }
        .frame(height: 38, alignment: .bottom)
        .padding(.trailing, SlantedBar.lean(38) * 1.5)
    }
}

struct PracticeShadowOptionCard: View {
    let activeRival: PracticeShadowRival?
    let hasRivals: Bool
    let isSelected: Bool
    let action: () -> Void

    private var bars: [CGFloat] {
        guard isSelected || hasRivals, let activeRival else {
            return PracticeMatchSheet.shadowDefaultBars
        }
        return activeRival.profile.weekdayBarHeights(maxHeight: 28).map { CGFloat($0) }
    }

    var body: some View {
        GroupMatchOptionCard(
            title: "Shadow",
            detail: hasRivals ? PracticeMatchSheet.shadowDetail : PracticeMatchSheet.shadowLockedDetail,
            isSelected: isSelected,
            identifier: "competition.practice.pace.shadow"
        ) {
            PracticePaceBars(heights: bars)
        } leading: {
            PersonAvatar(name: "Shadow", size: 46, isBot: true)
        } action: {
            action()
        }
        .disabled(!hasRivals)
        .compositingGroup()
        .opacity(hasRivals ? 1 : 0.55)
    }
}

struct PracticeShadowRivalPicker: View {
    let rivals: [PracticeShadowRival]
    @Binding var selectedID: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var activeID: String? {
        if let selectedID, rivals.contains(where: { $0.id == selectedID }) {
            return selectedID
        }
        return rivals.first?.id
    }

    var body: some View {
        let inset: CGFloat = dynamicTypeSize.isAccessibilitySize ? Theme.cardInset : Theme.rowInset
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Rival").padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(rivals.enumerated()), id: \.element.id) { index, rival in
                    if index > 0 { CompetitionRowDivider(inset: inset) }
                    rivalRow(rival, isSelected: activeID == rival.id)
                }
            }
            .themePanel()
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .sensoryFeedback(.selection, trigger: activeID)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.practice.shadow.rivals")
    }

    private func rivalRow(_ rival: PracticeShadowRival, isSelected: Bool) -> some View {
        let stacks = dynamicTypeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 14))
        let rowID = rival.profileID?.uuidString.lowercased() ?? rival.id
        return Button {
            selectedID = rival.id
        } label: {
            HStack(spacing: 12) {
                layout {
                    PersonAvatar(name: rival.displayName, photo: rival.profileID, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rival.displayName)
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(rival.summaryLine)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(isSelected ? Theme.ink : Theme.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, Theme.cardInset)
            .frame(minHeight: 74)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionRowButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(rival.displayName), \(rival.summaryLine)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("competition.practice.shadow.rival.\(rowID)")
    }
}
