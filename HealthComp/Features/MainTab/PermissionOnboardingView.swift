import CompetitionCore
import SwiftUI

struct PermissionOnboardingView: View {
    let step: PermissionOnboardingStep
    let isRequesting: Bool
    var isForChallenge = false
    let continueTapped: () -> Void
    let notNowTapped: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var pointsSize: CGFloat = 92
    @State private var isGrown = false

    var body: some View {
        let pinsActions = !dynamicTypeSize.isAccessibilitySize
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                switch step {
                case .health: healthDetails
                case .notifications: notificationExamples
                }
                if !pinsActions {
                    actions
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 36)
            .padding(.bottom, 24)
            .frame(maxWidth: 480, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            if pinsActions {
                actions
                    .frame(maxWidth: 480)
                    .pinnedFooter()
            }
        }
        .background(Theme.ground)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.body)
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 4)
    }

    private var title: String {
        switch step {
        case .health:
            isForChallenge
                ? "Connect Health so your rings count"
                : "Score with your rings"
        case .notifications:
            "Know when the lead changes"
        }
    }

    private var message: String {
        switch step {
        case .health:
            isForChallenge
                ? "HealthComp reads your Activity rings to score each match day. You’ll join the match right after."
                : "HealthComp reads your Activity rings to score each match day."
        case .notifications:
            "HealthComp sends match moments, like these, and friend requests."
        }
    }

    private var healthDetails: some View {
        VStack(spacing: 12) {
            pointsStage
            VStack(alignment: .leading, spacing: 0) {
                privacyRow(
                    "iphone",
                    "Scored on this iPhone",
                    "Raw Health data stays on it"
                )
                CompetitionRuleDivider()
                privacyRow(
                    "person.2.fill",
                    "Shared with the people you play",
                    "Daily points, rounded ring percentages and ring modes"
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
        }
    }

    private var pointsStage: some View {
        let most = Int(CompetitionMetrics.threeRings.dailyMaximum)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 0) {
            Text(String(most))
                .font(.score(size: min(pointsSize, 130)))
            Text("points a day at most")
                .font(.title3.weight(.semibold))
            Text("1 point for every 1% of each ring")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .padding(.top, 3)
            layout {
                ForEach(Array([CompetitionMetric.move, .exercise, .stand].enumerated()), id: \.element) { index, metric in
                    VStack(spacing: 8) {
                        SlantedBar()
                            .fill(metric.ringColor)
                            .frame(height: 10)
                            .scaleEffect(x: isGrown ? 1 : 0, anchor: .leading)
                            .moving(Motion.grow(index, of: 3), value: isGrown)
                        Text(metric.title)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .padding(.top, 24)
        }
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity)
        .stage(light: UnitPoint(x: 0.5, y: 0.28), strength: 0.34)
        .onAppear { isGrown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Move, Exercise and Stand. 1 point for every 1% of each ring, up to \(most) points a day."
        )
    }

    private func privacyRow(
        _ systemImage: String,
        _ title: String,
        _ detail: String
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var notificationExamples: some View {
        VStack(spacing: 10) {
            ForEach(Array(Self.notificationSamples.enumerated()), id: \.offset) { _, sample in
                exampleNotification(sample.time, sample.content.title, sample.content.body)
            }
            Text("Mute anyone from your match with them.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
    }

    private static let notificationSamples: [(time: String, content: CompetitionNotificationContent)] = {
        let sampleID = CompetitionID(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        func sample(
            _ family: CompetitionNotificationMessageFamily,
            _ ownerPoints: Double? = nil,
            _ opponentPoints: Double? = nil,
            _ outcome: CompetitionOutcome? = nil
        ) -> CompetitionNotificationContent {
            CompetitionNotificationPolicy.liveV1.content(
                CompetitionNotificationMessage(
                    family: family,
                    competitionID: sampleID,
                    opponentDisplayName: "Alex",
                    ownerPoints: ownerPoints,
                    opponentPoints: opponentPoints,
                    outcome: outcome
                )
            )
        }
        return [
            ("now", sample(.opportunistic(.leadChange), 1_217, 1_194)),
            ("earlier", sample(.scheduled(.finalDay))),
            ("Wed", sample(.opportunistic(.result), 2_431, 2_198, .win)),
        ]
    }()

    private func exampleNotification(
        _ time: String,
        _ title: String,
        _ body: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            BrandMark()
                .frame(width: 26)
                .frame(width: 36, height: 36)
                .background(
                    Theme.ground,
                    in: RoundedRectangle(cornerRadius: 9)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Theme.hairline)
                )
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("HealthComp")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer(minLength: 8)
                        Text(time)
                            .font(.caption)
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(body)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(cornerRadius: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example notification. \(title). \(body)")
    }

    private var actions: some View {
        VStack(spacing: 6) {
            Button(
                step == .health ? "Connect Health" : "Turn On Notifications",
                action: continueTapped
            )
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("onboarding.continue")
            if step == .health {
                Text("iOS will ask which Activity data to share.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            } else {
                Button("Not Now", action: notNowTapped)
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityIdentifier("onboarding.notNow")
            }
        }
        .disabled(isRequesting)
    }
}
