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

    @Environment(SleepSetup.self) private var sleepSetup: SleepSetup?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsSleepSetup = false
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
                VStack(alignment: .leading, spacing: 6) {
                    if case let .ready(night)? = sleepSetup?.access {
                        Label {
                            Text(sleepAccessNightText(night)).foregroundStyle(Theme.ink)
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Theme.sleep)
                        }
                        .font(.subheadline.weight(.semibold))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(sleepAccessNightText(night))
                        .accessibilityIdentifier("competition.metrics.sleep-ready")
                    }
                    Text("Beta. Players need Sleep in Apple Health, from an Apple Watch or Oura Ring. A night with nothing there scores 0.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .accessibilityIdentifier("competition.metrics.sleep-note")
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .transition(Motion.appear)
            }
        }
        .moving(Motion.settle, value: selection)
        .moving(Motion.settle, value: showsMinWarning)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.metrics.picker")
        .sheet(isPresented: $showsSleepSetup) {
            SleepSetupSheet(anyway: "Use Sleep Anyway") { goesAhead in
                showsSleepSetup = false
                if goesAhead, !selection.contains(.sleep) { toggle(.sleep) }
            }
        }
    }

    private func toggle(_ metric: CompetitionMetric) {
        if let next = selection.toggling(metric) {
            selection = next
            showsMinWarning = false
        } else {
            showsMinWarning = true
            errorPulse += 1
        }
    }

    private func tile(_ metric: CompetitionMetric) -> some View {
        let isSelected = selection.contains(metric)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button {
            guard metric == .sleep, !isSelected, let sleepSetup else { return toggle(metric) }
            Task {
                await sleepSetup.check()
                guard !selection.contains(.sleep) else { return }
                if sleepSetup.access?.isReady == true { toggle(.sleep) } else { showsSleepSetup = true }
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
