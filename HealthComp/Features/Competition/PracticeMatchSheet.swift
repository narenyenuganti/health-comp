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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selection: OpponentDifficulty = .pacer
    @AppStorage(CoachCharactersBeta.enabledKey) private var coaches = false
    @State private var metrics: CompetitionMetrics = .threeRings
    @State private var shadowRivalID: String?
    @State private var hasAttempted = false

    static let shadowDefaultBars: [CGFloat] = [14, 20, 12, 22, 16, 26, 19]
    static let shadowDetail = "Modeled on a past rival’s week, with natural variation."
    static let shadowLockedDetail = "Play at least 3 days with someone to unlock their Shadow."
    static let subtitle = "Seven days against a bot, scaled to your last two weeks. It doesn’t count toward your record."
    static let startError = "Couldn’t start the practice match. Try again."

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button("Cancel") { dismiss() }
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("competition.practice.cancel")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Practice Match")
                        .font(.largeTitle.weight(.heavy).width(.condensed))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(Self.subtitle)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 10) {
                    PracticeCharacterPicker(selection: $selection, coaches: coaches)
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
                }
                .sensoryFeedback(.selection, trigger: selection)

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

                if dynamicTypeSize.isAccessibilitySize {
                    startControl
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            if !dynamicTypeSize.isAccessibilitySize {
                startControl
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .background(Theme.ground)
            }
        }
        .moving(Motion.settle, value: showsError)
        .moving(Motion.settle, value: selection == .shadow)
        .background(Theme.ground)
        .presentationBackground(Theme.ground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.practice.sheet")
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
                    .font(.callout)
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
                    practice.start(.bot(selection, metrics: metrics, coaches: coaches))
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

struct PracticeCharacterPicker: View {
    @Binding var selection: OpponentDifficulty
    let coaches: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize: CGFloat = 44

    var body: some View {
        let roster = PracticeCharacter.roster(coaches: coaches)
        VStack(spacing: 12) {
            if let selected = roster.first(where: { $0.id == selection }) {
                detail(selected)
            }
            if dynamicTypeSize.isAccessibilitySize {
                ForEach(roster) { card($0) }
            } else {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow { ForEach(roster.prefix(2)) { card($0) } }
                    GridRow { ForEach(roster.dropFirst(2)) { card($0) } }
                }
            }
        }
    }

    private func detail(_ character: PracticeCharacter) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 0) {
                        heroArt(character)
                            .frame(height: 152)
                        billing(character)
                            .padding(16)
                    }
                } else {
                    HStack(spacing: 0) {
                        billing(character)
                            .padding(.leading, 16)
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(maxWidth: .infinity)
                    }
                    .frame(minHeight: 176)
                    .background {
                        GeometryReader { proxy in
                            heroArt(character)
                                .frame(width: proxy.size.width * 0.47)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }
            }
            .background(Theme.beltWell)
            .clipped()

            Group {
                if let coach = character.coach, let url = PracticeCharacter.clipURL(coach.voiceFile) {
                    PracticeVoiceBubble(line: coach.signature, url: url, heardKey: coach.voiceFile)
                        .accessibilityIdentifier("competition.practice.character.voice")
                } else {
                    Text(character.tagline)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.practice.character.detail")
    }

    private func heroArt(_ character: PracticeCharacter) -> some View {
        ZStack {
            PracticePortrait(character: character)
                .id(character.id)
                .transition(reduceMotion ? .opacity : .offset(x: 5, y: -24).combined(with: .opacity))
        }
        .animation(reduceMotion ? Motion.fade : Motion.settle, value: character.id)
        .clipShape(SlantedBar())
        .padding(.leading, 10)
        .background(character.tint, in: SlantedBar())
        .padding(.leading, 3)
        .background(.white.opacity(0.8), in: SlantedBar())
        .padding(.trailing, -20)
        .accessibilityHidden(true)
    }

    private func billing(_ character: PracticeCharacter) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(character.name.uppercased())
                .font(dynamicTypeSize.isAccessibilitySize ? .title.weight(.black).width(.compressed) : .score(size: nameSize))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(character.name)
                .accessibilityAddTraits(.isHeader)
                .id(character.id)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.88, anchor: .leading).combined(with: .opacity))
            VStack(alignment: .leading, spacing: 4) {
                Text(character.coach == nil ? "7-day pace" : "\(character.id.rawValue.capitalized) pace")
                    .font(.footnote.weight(.bold).width(.condensed))
                    .textCase(.uppercase)
                    .fixedSize(horizontal: false, vertical: true)
                PracticePaceBars(heights: character.bars)
                    .frame(width: 76, height: 20)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(character.tint)
        }
        .animation(reduceMotion ? Motion.fade : Motion.settle, value: character.id)
    }

    private func card(_ character: PracticeCharacter) -> some View {
        let selected = selection == character.id
        let shape = RoundedRectangle(cornerRadius: 10)
        return Button {
            selection = character.id
        } label: {
            HStack(spacing: 8) {
                PracticePortrait(character: character)
                    .frame(width: 42, height: 46)
                    .clipShape(SlantedBar())
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 17, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Theme.onYouFill, Theme.youFill)
                        }
                    }
                Text(character.name.uppercased())
                    .font(.headline.weight(.heavy).width(.condensed))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(Theme.panel, in: shape)
            .overlay { shape.strokeBorder(selected ? Theme.youFill : Theme.outline, lineWidth: selected ? 3 : 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .opacity(selected ? 1 : 0.87)
        .offset(y: selected && !reduceMotion ? -2 : 0)
        .moving(Motion.press, value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(character.name)
        .accessibilityValue(character.tagline)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("competition.practice.pace.\(character.id.rawValue)")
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
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, height in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Theme.ink)
                        .frame(width: 5, height: height)
                }
            }
            .frame(height: 28, alignment: .bottom)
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
        let inset: CGFloat = dynamicTypeSize.isAccessibilitySize ? 14 : 62
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("RIVAL").padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(rivals.enumerated()), id: \.element.id) { index, rival in
                    if index > 0 { CompetitionRowDivider(inset: inset) }
                    rivalRow(rival, isSelected: activeID == rival.id)
                }
            }
            .themePanel()
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .sensoryFeedback(.selection, trigger: activeID)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.practice.shadow.rivals")
    }

    private func rivalRow(_ rival: PracticeShadowRival, isSelected: Bool) -> some View {
        let stacks = dynamicTypeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        let rowID = rival.profileID?.uuidString.lowercased() ?? rival.id
        return Button {
            selectedID = rival.id
        } label: {
            HStack(spacing: 12) {
                layout {
                    PersonAvatar(name: rival.displayName, photo: rival.profileID, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rival.displayName)
                            .font(.body.weight(.semibold))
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
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionRowButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(rival.displayName), \(rival.summaryLine)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("competition.practice.shadow.rival.\(rowID)")
    }
}
