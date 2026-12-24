import HealthKit
import HealthKitUI
import SwiftUI

struct CompetitionComparisonRow: View {
    let title: String
    let you: Double?
    let them: Double?
    let maximum: Double
    var youText: String? = nil
    var themText: String? = nil
    var marker: Color? = nil
    var emoji: String? = nil
    var opens = false
    var isGrown = true
    var order = 0
    var isStrong = false
    var opponentName = ""

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    value(youText ?? competitionPointsText(you, locale: locale), points: you, leads: leads(you, them))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    label
                        .layoutPriority(1)
                    value(themText ?? competitionPointsText(them, locale: locale), points: them, leads: leads(them, you))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                bars
            }
        }
    }

    private var label: some View {
        HStack(spacing: 7) {
            if let marker {
                SlantedBar().fill(marker).frame(width: 9, height: 11)
            }
            Text(title)
                .font(.subheadline.weight(isStrong ? .semibold : .medium))
                .foregroundStyle(isStrong ? Theme.ink : Theme.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let emoji { Text(emoji).font(.subheadline) }
            if opens { DisclosureChevron() }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if let marker { SlantedBar().fill(marker).frame(width: 12, height: 18) }
                Text(title)
                    .font(.subheadline.weight(isStrong ? .semibold : .medium))
                    .foregroundStyle(isStrong ? Theme.ink : Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let emoji { Text(emoji).font(.subheadline) }
                if opens { DisclosureChevron() }
            }
            stackedValue("You", youText ?? competitionPointsText(you, locale: locale), leads: leads(you, them))
            stackedValue(
                opponentName, themText ?? competitionPointsText(them, locale: locale), leads: leads(them, you)
            )
            bars
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stackedValue(_ name: String, _ value: String, leads: Bool) -> some View {
        Text("\(name) \(value.replacing("–", with: "\u{2060}–\u{2060}"))")
            .fontWeight(leads ? .bold : .regular)
            .foregroundStyle(leads ? Theme.ink : Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func value(_ text: String, points: Double?, leads: Bool) -> some View {
        Text(text)
            .font(.body.monospacedDigit())
            .fontWeight(leads ? .bold : .regular)
            .foregroundStyle(leads ? Theme.ink : Theme.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .scoreRoll(points, id: "\(title)\(points == nil)")
    }

    private var bars: some View {
        GeometryReader { proxy in
            let gap: CGFloat = 5
            let half = max(0, (proxy.size.width - gap) / 2)
            HStack(spacing: gap) {
                track(length(you, in: half), color: Theme.youFill, width: half, alignment: .trailing)
                track(length(them, in: half), color: Theme.ink, width: half, alignment: .leading)
            }
        }
        .frame(height: 7)
        .accessibilityHidden(true)
    }

    private func track(_ length: CGFloat, color: Color, width: CGFloat, alignment: Alignment) -> some View {
        ZStack(alignment: alignment) {
            SlantedBar().fill(Theme.track)
            SlantedBar().fill(color)
                .frame(width: isGrown ? length : 0)
                .opacity(length > 0 ? 1 : 0)
        }
        .frame(width: width)
        .moving(Motion.grow(order, of: 6), value: isGrown)
        .moving(Motion.settle, value: length)
    }

    private func length(_ value: Double?, in width: CGFloat) -> CGFloat {
        guard let value, value > 0, maximum > 0 else { return 0 }
        return max(4, width * min(value / maximum, 1))
    }

    private func leads(_ value: Double?, _ other: Double?) -> Bool {
        guard let value else { return false }
        return value >= other ?? 0
    }
}

struct ActivityRings: UIViewRepresentable {
    let move: Double
    let exercise: Double
    let stand: Double
    var isAnimated = true

    func makeUIView(context: Context) -> HKActivityRingView {
        let view = HKActivityRingView()
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.setActivitySummary(summary(0, 0, 0), animated: false)
        return view
    }

    func updateUIView(_ view: HKActivityRingView, context: Context) {
        let isMoving = isAnimated && !context.environment.accessibilityReduceMotion
        view.setActivitySummary(summary(move, exercise, stand), animated: isMoving)
    }

    private func summary(_ move: Double, _ exercise: Double, _ stand: Double) -> HKActivitySummary {
        let summary = HKActivitySummary()
        summary.activeEnergyBurned = HKQuantity(unit: .kilocalorie(), doubleValue: max(0, move) * 100)
        summary.activeEnergyBurnedGoal = HKQuantity(unit: .kilocalorie(), doubleValue: 100)
        summary.appleExerciseTime = HKQuantity(unit: .minute(), doubleValue: max(0, exercise) * 100)
        summary.appleExerciseTimeGoal = HKQuantity(unit: .minute(), doubleValue: 100)
        summary.appleStandHours = HKQuantity(unit: .count(), doubleValue: max(0, stand) * 100)
        summary.appleStandHoursGoal = HKQuantity(unit: .count(), doubleValue: 100)
        return summary
    }
}

struct ActivityRingsWell: View {
    let rings: [CompetitionRing]
    var isAnimated = true

    var body: some View {
        GeometryReader { proxy in
            ActivityRings(
                move: progress(0), exercise: progress(1), stand: progress(2), isAnimated: isAnimated
            )
            .padding(proxy.size.width * 0.055)
        }
        .aspectRatio(1, contentMode: .fit)
        .background(.black, in: Circle())
        .accessibilityHidden(true)
    }

    private func progress(_ index: Int) -> Double {
        rings.indices.contains(index) ? rings[index].progress : 0
    }
}
