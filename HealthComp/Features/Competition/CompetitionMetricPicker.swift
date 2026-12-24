import CompetitionCore
import SwiftUI

extension CompetitionMetric {
    var color: Color {
        switch self {
        case .move: Theme.move
        case .exercise: Theme.exercise
        case .stand: Theme.stand
        case .sleep: Theme.sleep
        }
    }

    var rateLabel: String {
        self == .sleep ? "Up to 100 a night" : "Up to 200 a day"
    }
}

extension CompetitionMetrics {
    var listText: String {
        let names = orderedMetrics.map(\.title)
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) & \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + " & " + names[names.count - 1]
        }
    }

    var shortText: String? {
        if isDefaultRings { return nil }
        if self == .all { return "Rings + Sleep" }
        return orderedMetrics.count == 1 ? "\(listText) only" : listText
    }

    var spokenSummary: String {
        "\(listText), up to \(Int(dailyMaximum)) points a day"
    }
}

struct CompetitionMetricPicker: View {
    @Binding var selection: CompetitionMetrics
    var requestSleepAccess: (() -> Void)? = nil

    @AppStorage(SleepBeta.introSeenKey) private var sleepIntroSeen = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsSleepPriming = false
    @State private var showsMinWarning = false
    @State private var errorPulse = 0

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("What counts", detail: "Up to \(Int(selection.dailyMaximum)) a day")
                .padding(.horizontal, 4)

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(CompetitionMetric.allCases) { metric in
                    tile(metric)
                }
            }
            .sensoryFeedback(.selection, trigger: selection)
            .sensoryFeedback(.error, trigger: errorPulse)

            if showsMinWarning {
                Text("Pick at least 1 metric for the match.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .transition(Motion.appear)
                    .accessibilityIdentifier("competition.metrics.min-warning")
            } else if selection.includesSleep {
                Text("Beta. Players need Sleep in Apple Health, from an Apple Watch or Oura Ring. A night with nothing there scores 0.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .transition(Motion.appear)
                    .accessibilityIdentifier("competition.metrics.sleep-note")
            }
        }
        .moving(Motion.settle, value: selection)
        .moving(Motion.settle, value: showsMinWarning)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.metrics.picker")
        .sheet(isPresented: $showsSleepPriming) {
            SleepPrimingSheet {
                sleepIntroSeen = true
                showsSleepPriming = false
                requestSleepAccess?()
                if let next = selection.toggling(.sleep) {
                    selection = next
                }
                showsMinWarning = false
            } notNow: {
                showsSleepPriming = false
            }
        }
    }

    private func tile(_ metric: CompetitionMetric) -> some View {
        let isSelected = selection.contains(metric)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button {
            if metric == .sleep, !isSelected, !sleepIntroSeen, requestSleepAccess != nil {
                showsSleepPriming = true
                return
            }
            if let next = selection.toggling(metric) {
                selection = next
                showsMinWarning = false
            } else {
                showsMinWarning = true
                errorPulse += 1
            }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SlantedBar()
                        .fill(metric.ringColor)
                        .frame(width: 26, height: 14)
                        .opacity(isSelected ? 1 : 0.35)
                    Spacer(minLength: 4)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Theme.ink : Theme.outline)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(metric.title)
                            .font(.headline)
                            .foregroundStyle(isSelected ? Theme.ink : Theme.secondary)
                        if metric.isBeta {
                            Text("Beta")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    Text(metric.rateLabel)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: shape)
            .animation(Motion.fade, value: isSelected)
            .contentShape(shape)
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.title)\(metric.isBeta ? ", Beta" : ""), up to \(Int(metric.maximumDailyPoints)) points")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("competition.metrics.tile.\(metric.rawValue)")
    }
}

struct CompetitionMetricTagStrip: View {
    let metrics: CompetitionMetrics

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !metrics.isDefaultRings {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 18))
            VStack(alignment: .leading, spacing: 14) {
                SectionLabel("What counts", detail: "Up to \(Int(metrics.dailyMaximum)) a day")
                layout {
                    ForEach(metrics.orderedMetrics) { metric in
                        HStack(spacing: 7) {
                            SlantedBar()
                                .fill(metric.ringColor)
                                .frame(width: 10, height: 12)
                            Text(metric.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Theme.ink)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Metrics in this match: \(metrics.spokenSummary)")
            .accessibilityIdentifier("competition.metrics.strip")
        }
    }
}

struct SleepPrimingSheet: View {
    let proceed: () -> Void
    let notNow: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "bed.double.fill")
                    .font(.title)
                    .foregroundStyle(Theme.sleep)
                    .frame(width: 76, height: 76)
                    .background(Theme.sleep.opacity(0.14), in: Circle())
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
                Text("Your sleep, scored")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("HealthComp reads when and how long you slept from Apple Health, from an Apple Watch or Oura Ring. Only each night’s points leave your iPhone.")
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button("Continue", action: proceed)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("account.sleep.continue")
                Button("Not Now", action: notNow)
                    .buttonStyle(QuietButtonStyle())
            }
            .pinnedFooter()
        }
        .background(Theme.ground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
