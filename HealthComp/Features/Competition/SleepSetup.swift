import CompetitionCore
import Foundation
import HealthKit
import SwiftUI

struct SleepAccessNight: Equatable, Sendable {
    let minutesAsleep: Double
    let source: SleepSource
    let wokeAt: Date
}

struct SleepAccessGap: Equatable, Sendable {
    var wanted = SleepSourcePreference.automatic
    var otherSource: SleepSource?
    var otherApp: String?

    var seesNothing: Bool { otherSource == nil && otherApp == nil }
}

enum SleepAccess: Equatable, Sendable {
    case notRequested
    case ready(SleepAccessNight)
    case missing(SleepAccessGap)

    static let nightsChecked = 14

    var isReady: Bool {
        if case .ready = self { true } else { false }
    }

    static func evaluate(
        samples: [SleepSample],
        otherApps: [String],
        preference: SleepSourcePreference,
        now: Date,
        calendar: Calendar = .current
    ) -> Self {
        for window in windows(now: now, calendar: calendar) {
            let night = SleepScore.night(samples, in: window, preference: preference, usualOnsetMinutes: nil)
            if night.minutesAsleep > 0, let source = night.source {
                return .ready(SleepAccessNight(
                    minutesAsleep: night.minutesAsleep, source: source, wokeAt: window.end
                ))
            }
        }
        let first = windows(now: now, calendar: calendar).last?.start ?? now
        return .missing(SleepAccessGap(
            wanted: preference,
            otherSource: samples.last { $0.interval.end > first }?.source,
            otherApp: otherApps.first
        ))
    }

    static func windows(now: Date, calendar: Calendar) -> [DateInterval] {
        guard let latest = calendar.nextDate(
            after: now, matching: DateComponents(hour: 18), matchingPolicy: .nextTime
        ) else { return [] }
        return (0...nightsChecked).compactMap { back in
            guard let end = calendar.date(byAdding: .day, value: -back, to: latest),
                  let start = calendar.date(byAdding: .day, value: -1, to: end)
            else { return nil }
            return DateInterval(start: start, end: end)
        }
    }
}

struct SleepAccessClient: Sendable {
    var access: @Sendable () async -> SleepAccess?
    var request: @Sendable () async -> Void

    static let live: SleepAccessClient = {
        let store = HKHealthStore()
        let type = HKCategoryType(.sleepAnalysis)
        return SleepAccessClient(
            access: {
                guard HKHealthStore.isHealthDataAvailable() else { return .missing(SleepAccessGap()) }
                let status = try? await store.statusForAuthorizationRequest(toShare: [], read: [type])
                guard status != .shouldRequest else { return .notRequested }
                let now = Date.now
                guard let first = SleepAccess.windows(now: now, calendar: .current).last?.start,
                      let found = try? await HKSampleQueryDescriptor(
                          predicates: [.categorySample(
                              type: type, predicate: HKQuery.predicateForSamples(withStart: first, end: now)
                          )],
                          sortDescriptors: [SortDescriptor(\.startDate)]
                      ).result(for: store)
                else { return nil }
                return SleepAccess.evaluate(
                    samples: found.compactMap(HealthKitProvider.sleepSample(from:)),
                    otherApps: found.reversed().compactMap(HealthKitProvider.uncountedSleepApp(from:)),
                    preference: SleepBeta.sourcePreference,
                    now: now
                )
            },
            request: { try? await store.requestAuthorization(toShare: [], read: [type]) }
        )
    }()
}

@MainActor @Observable
final class SleepSetup {
    private(set) var access: SleepAccess?
    @ObservationIgnored private let client: SleepAccessClient

    init(_ client: SleepAccessClient = .live) { self.client = client }

    var needsAttention: Bool { access.map { !$0.isReady } ?? false }

    func check() async {
        if let access = await client.access() { self.access = access }
    }

    func request() async {
        await client.request()
        access = await client.access() ?? .missing(SleepAccessGap(wanted: SleepBeta.sourcePreference))
    }
}

extension SleepSource {
    var deviceName: String { self == .oura ? "Oura Ring" : "Apple Watch" }
}

func sleepAccessNightText(
    _ night: SleepAccessNight,
    now: Date = .now,
    calendar: Calendar = .current,
    locale: Locale = .current
) -> String {
    let duration = competitionSleepDurationText(night.minutesAsleep)
    let source = night.source.deviceName
    if calendar.isDate(night.wokeAt, inSameDayAs: now) { return "Last night \(duration), \(source)" }
    let evening = night.wokeAt.addingTimeInterval(-86_400)
    return "\(evening.formatted(.dateTime.weekday(.wide).locale(locale))) night \(duration), \(source)"
}

struct SleepSetupSheet: View {
    var anyway: String? = nil
    let finish: (_ goesAhead: Bool) -> Void

    @Environment(SleepSetup.self) private var setup: SleepSetup?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SleepBeta.sourceKey) private var source = SleepSourcePreference.automatic.rawValue
    @State private var isBusy = false
    @State private var isFinished = false
    @State private var access = SleepAccess.notRequested
    @State private var contentHeight: CGFloat = 330
    @State private var footerHeight: CGFloat = 170

    private struct Step: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { title }
    }

    private var gap: SleepAccessGap? {
        if case let .missing(gap) = access { gap } else { nil }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image(systemName: "bed.double.fill")
                        .font(.title)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(Theme.sleep)
                        .frame(width: 76, height: 76)
                        .background(Theme.sleep.opacity(0.14), in: Circle())
                        .padding(.bottom, 8)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.title2.bold())
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("sleep.setup.title")
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if gap == nil {
                        Text("On the next screen, turn on Sleep, then tap Allow.")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                if !steps.isEmpty { stepList }
            }
            .padding(.horizontal, 16)
            .padding(.top, 36)
            .frame(maxWidth: .infinity)
            .id(title)
            .transition(Motion.appear)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .moving(Motion.settle, value: title)
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topTrailing) {
            if anyway != nil, gap != nil {
                CompetitionDrawerCloseButton { complete(false) }
                    .disabled(isBusy)
                    .padding(.top, 24)
                    .padding(.trailing, 20)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button { run(act) } label: { BusyLabel(action, isBusy: isBusy) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("sleep.setup.action")
                if let anyway, gap != nil {
                    Button(anyway) { complete(true) }
                        .buttonStyle(QuietButtonStyle())
                        .accessibilityIdentifier("sleep.setup.anyway")
                } else {
                    Button("Not Now") { complete(false) }
                        .buttonStyle(QuietButtonStyle())
                        .accessibilityIdentifier("sleep.setup.not-now")
                }
            }
            .disabled(isBusy)
            .pinnedFooter()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .background(Theme.ground)
        .presentationDetents([.height(contentHeight + footerHeight), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.ground)
        .interactiveDismissDisabled(isBusy)
        .onChange(of: setup?.access, initial: true) { _, latest in
            if let latest, !latest.isReady { access = latest }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, gap != nil else { return }
            run { await setup?.check() }
        }
        .onAppear { isFinished = false }
        .onDisappear { isFinished = true }
    }

    private var stepList: some View {
        VStack(spacing: 0) {
            ForEach(steps) { step in
                if step.id != steps.first?.id { CompetitionRowDivider(inset: 58) }
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: step.symbol)
                        .font(.body.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(Theme.sleep)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        Text(step.detail)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 15)
                .accessibilityElement(children: .combine)
            }
        }
        .themePanel()
    }

    private var title: String {
        switch gap?.wanted {
        case nil: "Your sleep, scored"
        case .automatic: "No sleep found"
        case .oura: "No Oura nights found"
        case .watch: "No Apple Watch nights found"
        }
    }

    private var detail: String {
        guard let gap else {
            return "HealthComp reads when and how long you slept from Apple Health, from an Apple Watch or Oura Ring. Only each night’s points leave your iPhone."
        }
        if let other = gap.otherSource {
            return "HealthComp sees nights from your \(other.deviceName), but it’s set to count \(gap.wanted.title) only."
        }
        if let app = gap.otherApp {
            return "HealthComp sees nights from \(app), but only an Apple Watch or Oura Ring counts."
        }
        return "HealthComp can’t see any of your last \(SleepAccess.nightsChecked) nights, so every night would score 0."
    }

    private var steps: [Step] {
        guard let gap else { return [] }
        var steps: [Step] = []
        if gap.seesNothing {
            steps.append(Step(
                symbol: "heart.fill", title: "Turn on Sleep for HealthComp",
                detail: "Settings → Privacy & Security → Health → HealthComp"
            ))
        }
        if gap.wanted != .watch {
            steps.append(Step(
                symbol: "circle", title: "Oura Ring",
                detail: "In the Oura app: menu → Settings → Apple Health → Connect to Health. Then open Oura each morning."
            ))
        }
        if gap.wanted != .oura {
            steps.append(Step(
                symbol: "applewatch", title: "Apple Watch",
                detail: "Turn on sleep tracking in the Watch app and wear it to bed."
            ))
        }
        return steps
    }

    private var action: String {
        guard let gap else { return "Continue" }
        return gap.otherSource == nil ? "Check Again" : "Count Both"
    }

    private func act() async {
        if gap == nil {
            await setup?.request()
        } else {
            if gap?.otherSource != nil { source = SleepSourcePreference.automatic.rawValue }
            await setup?.check()
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            await work()
            isBusy = false
            if setup?.access?.isReady == true { complete(true) }
        }
    }

    private func complete(_ goesAhead: Bool) {
        guard !isFinished else { return }
        isFinished = true
        finish(goesAhead)
    }
}

struct SleepCheckedButton<Label: View>: View {
    let countsSleep: Bool
    let anyway: String
    let action: () -> Void
    @ViewBuilder let label: Label

    @Environment(SleepSetup.self) private var setup: SleepSetup?
    @State private var showsSetup = false
    @State private var goesAhead = false
    @State private var check: Task<Void, Never>?

    var body: some View {
        Button {
            check?.cancel()
            guard countsSleep, let setup else { return action() }
            check = Task {
                await setup.check()
                guard !Task.isCancelled else { return }
                if setup.access?.isReady == true { action() } else { showsSetup = true }
            }
        } label: { label }
        .onDisappear { check?.cancel() }
        .sheet(isPresented: $showsSetup) {
            if goesAhead { action() }
            goesAhead = false
        } content: {
            SleepSetupSheet(anyway: anyway) {
                goesAhead = $0
                showsSetup = false
            }
        }
    }
}

struct SleepSetupNotice: View {
    let countsSleep: Bool

    @Environment(SleepSetup.self) private var setup: SleepSetup?

    var body: some View {
        if countsSleep, setup?.needsAttention == true {
            SleepSetupRow()
                .themePanel()
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .transition(Motion.appear)
        }
    }
}

private struct SleepSetupRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsSetup = false

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        Button { showsSetup = true } label: {
            layout {
                Image(systemName: "bed.double.fill")
                    .font(.body)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(Theme.sleep)
                    .frame(width: 46, height: 46)
                    .background(Theme.sleep.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set up sleep")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("Your nights score 0 until you do.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                DisclosureChevron()
            }
            .padding(.horizontal, Theme.cardInset)
            .padding(.vertical, 14)
            .frame(minHeight: 74)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionRowButtonStyle())
        .accessibilityIdentifier("sleep.setup.row")
        .sheet(isPresented: $showsSetup) {
            SleepSetupSheet { _ in showsSetup = false }
        }
    }
}
