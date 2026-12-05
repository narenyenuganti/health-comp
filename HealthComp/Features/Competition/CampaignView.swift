import AVFoundation
import CompetitionCore
import SwiftUI

struct CampaignHomeCard: View {
    let model: CampaignModel
    let open: () -> Void

    var body: some View {
        let chapter = model.chapter
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(model.state == nil ? "NEW · CAMPAIGN" : "CAMPAIGN")
                    .themeLabel()
                    .foregroundStyle(Theme.youFill)
                Spacer()
                Text("Solo")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            Text("The Circuit")
                .font(.system(size: 40, weight: .heavy).width(.condensed))
                .foregroundStyle(Theme.ink)
            Text(model.homeLine)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(CampaignBoss.allCases, id: \.self) { boss in
                    let isOpen = boss.rawValue <= chapter
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ch. \(boss.rawValue)").font(.caption2)
                        Text(isOpen ? boss.name : "Locked")
                            .font(.footnote.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(isOpen ? Color.white : Theme.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .bottomLeading)
                    .background(isOpen ? boss.tint : Theme.control, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .accessibilityElement(children: .combine)
            Button(action: open) {
                Text(model.state == nil ? "Start the campaign" : "Continue")
                    .font(.headline.width(.condensed))
                    .foregroundStyle(Theme.onYouFill)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Theme.youFill, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(CompetitionPressButtonStyle())
            .accessibilityIdentifier("campaign.home.open")
        }
        .padding(20)
        .themePanel()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campaign.home.card")
    }
}

extension CampaignModel {
    var chapter: Int {
        switch state?.phase {
        case nil: 1
        case let .fight(boss, _)?: boss.rawValue
        case let .camp(next)?: next.rawValue
        case .finished?: 3
        }
    }

    var homeLine: String {
        switch state?.phase {
        case nil: "30 days. 3 bosses. Each one is harder than the last."
        case let .fight(boss, _)?:
            dayOrdinal < 1 ? "\(boss.name) starts tomorrow." : "Day \(dayOrdinal) of 7 vs \(boss.name)."
        case let .camp(next)?: "Training camp. \(next.name) is next."
        case .finished?: "You won The Circuit. The finale is waiting."
        }
    }

    var pendingBell: CampaignResult? {
        guard let state, let last = state.results.last,
              !state.seen.contains("bell.\(state.results.count)")
        else { return nil }
        return last
    }
}

private enum CampaignRoute: Hashable {
    case walkout
    case match
    case bell
    case camp
    case finale
}

struct CampaignView: View {
    let model: CampaignModel

    @Environment(\.dismiss) private var dismiss
    @State private var path: [CampaignRoute] = []
    @State private var scene: CampaignScene?
    @State private var afterScene: (() -> Void)?
    @State private var bossMove: CampaignBoss?
    @State private var confirmsLeave = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if model.state == nil {
                    CampaignPrologue(model: model, close: { dismiss() })
                } else {
                    CampaignMap(model: model, menu: menu, close: { dismiss() }, primary: mapAction)
                }
            }
            .navigationDestination(for: CampaignRoute.self) { route in
                switch route {
                case .walkout:
                    CampaignWalkout(model: model, replay: replayWalkout) {
                        if let key = walkoutKey { model.markSeen(key) }
                        path = [.match]
                    }
                case .match:
                    CampaignMatchDay(model: model, menu: menu)
                        .onAppear(perform: matchBeats)
                        .onChange(of: model.score()) { _, _ in matchBeats() }
                        .onChange(of: model.state?.results.count) { _, _ in matchBeats() }
                case .bell:
                    CampaignFinalBell(model: model, next: afterBell)
                case .camp:
                    CampaignCamp(model: model, menu: menu, playCope: { play(.cope) {} })
                case .finale:
                    CampaignFinale(model: model) {
                        model.markSeen("finale")
                        dismiss()
                    }
                }
            }
        }
        .tint(Theme.ink)
        .overlay {
            if let scene {
                CampaignCutscene(scene: scene) {
                    self.scene = nil
                    let next = afterScene
                    afterScene = nil
                    next?()
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.fade, value: scene)
        .sheet(item: $bossMove) { boss in
            CampaignBossMoveSheet(model: model, boss: boss) { bossMove = nil }
                .presentationDetents([.large])
        }
        .confirmationDialog("Leave The Circuit?", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("Leave the Campaign", role: .destructive) {
                model.leave()
                dismiss()
            }
            Button("Keep Going", role: .cancel) {}
        } message: {
            Text("Your progress is deleted and the card leaves Home.")
        }
        .task {
            if model.state == nil {
                play(.prologue) {}
                await model.loadBaseline()
            }
            await model.refresh()
        }
    }

    private var walkoutKey: String? {
        guard case let .fight(boss, attempt)? = model.state?.phase else { return nil }
        return "walkout.\(boss.key).\(attempt)"
    }

    private func play(_ next: CampaignScene, then: @escaping () -> Void) {
        afterScene = then
        scene = next
    }

    private func replayWalkout() {
        guard case let .fight(boss, _)? = model.state?.phase else { return }
        play(.walkout(boss)) {}
    }

    private func mapAction() {
        guard let state = model.state else { return }
        if model.pendingBell != nil {
            path = [.bell]
            return
        }
        switch state.phase {
        case let .fight(boss, _):
            if let key = walkoutKey, !model.hasSeen(key) {
                play(.walkout(boss)) { path = [.walkout] }
            } else {
                path = [.match]
            }
        case .camp:
            path = [.camp]
        case .finished:
            play(.finale) { path = [.finale] }
        }
    }

    private func matchBeats() {
        guard scene == nil, bossMove == nil else { return }
        if model.pendingBell != nil {
            path = [.bell]
            return
        }
        guard case let .fight(boss, attempt)? = model.state?.phase, let score = model.score() else { return }
        if boss == .mike, score.youTotal > score.bossTotal, !model.hasSeen("scream") {
            model.markSeen("scream")
            play(.scream) { matchBeats() }
        } else if model.dayOrdinal >= 4, !model.hasSeen("move.\(boss.key).\(attempt)") {
            model.markSeen("move.\(boss.key).\(attempt)")
            play(.move(boss)) { bossMove = boss }
        }
    }

    private func afterBell() {
        guard let result = model.state?.results.last else { return }
        model.markSeen("bell.\(model.state?.results.count ?? 0)")
        guard result.won else {
            path = []
            return
        }
        if result.boss == .greg {
            play(.finale) { path = [.finale] }
        } else if result.boss == .mike {
            model.markSeen("cope")
            play(.cope) { path = [.camp] }
        } else {
            path = [.camp]
        }
    }

    private var menu: CampaignMenu {
        CampaignMenu(model: model, leave: { confirmsLeave = true }) { path = [] }
    }
}

private struct CampaignMenu: View {
    let model: CampaignModel
    let leave: () -> Void
    let skipped: () -> Void

    var body: some View {
        Menu {
            if case .camp? = model.state?.phase {
                Button("Skip Camp, Fight Now", systemImage: "forward.fill") {
                    model.skipCamp()
                    skipped()
                }
            }
#if DEBUG
            if model.isSeeded {
                Button("Next Day (Test Lab)", systemImage: "calendar.badge.plus") { model.advanceDay() }
            }
#endif
            Button("Leave the Campaign", systemImage: "xmark.circle", role: .destructive, action: leave)
        } label: {
            CompetitionMoreLabel()
        }
        .accessibilityIdentifier("campaign.more")
    }
}


private struct CampaignBubble: View {
    let initials: String
    let tint: Color
    var photo: UIImage?
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    Text(initials)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(tint)
                }
            }
            .frame(width: 36, height: 36)
            .clipShape(Circle())
            .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.ground, in: UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 14))
                .overlay(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 14).stroke(Theme.hairline))
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    static func sal(_ text: String) -> Self { Self(initials: "SA", tint: Theme.ink, text: text) }
    static func boss(_ boss: CampaignBoss, _ text: String) -> Self { Self(initials: boss.initials, tint: boss.tint, photo: boss.avatar, text: text) }
}

private struct CampaignScreen<Content: View, Footer: View>: View {
    let content: Content
    let footer: Footer

    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) { footer }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(Theme.ground)
        }
        .background(Theme.ground)
    }
}

private struct CampaignTitle: View {
    let label: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .themeLabel()
                .foregroundStyle(Theme.secondary)
            Text(title)
                .font(.system(size: 40, weight: .heavy).width(.condensed))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

private struct CampaignPrologue: View {
    let model: CampaignModel
    let close: () -> Void

    @State private var name = "The Quiet Storm"

    var body: some View {
        CampaignScreen {
            CampaignTitle(label: "Prologue · Day 0", title: "Meet Sal")
            CampaignBubble.sal("Kid, I got you three fights. Each one is harder. Don’t embarrass me.")
            SectionLabel("YOUR OPPONENTS")
            HStack(spacing: 8) {
                ForEach(CampaignBoss.allCases, id: \.self) { boss in
                    VStack(alignment: .leading) {
                        Text("Week \(boss.rawValue)").font(.caption)
                        Spacer()
                        Text(boss.name)
                            .font(.title3.weight(.heavy).width(.condensed))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
                    .background(boss.tint, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("BASELINE CHECK")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let baseline = model.baseline {
                        Text("\(baseline)").font(.score(size: 40))
                    } else {
                        ProgressView()
                    }
                    Text("points a day").foregroundStyle(Theme.secondary)
                }
                Text("Your average from the last 14 days. Every boss scales to this number.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel()
            VStack(alignment: .leading, spacing: 6) {
                Text("Fighter name").font(.subheadline.weight(.semibold))
                TextField("Fighter name", text: $name)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("campaign.name")
            }
        } footer: {
            Button("Sign with Sal") { model.sign(name: name) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.baseline == nil)
                .accessibilityIdentifier("campaign.prologue.sign")
            Text("All characters are parodies. Not affiliated with or endorsed by any real person.")
                .font(.caption)
                .foregroundStyle(Theme.tertiary)
                .multilineTextAlignment(.center)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
        }
    }
}

private struct CampaignMap: View {
    let model: CampaignModel
    let menu: CampaignMenu
    let close: () -> Void
    let primary: () -> Void

    var body: some View {
        if let state = model.state {
            CampaignScreen {
                CampaignTitle(label: "Record \(state.wins)–\(state.losses) · Day \(max(model.today, 0)) of \(state.finaleDay)", title: "The Circuit")
                VStack(alignment: .leading, spacing: 0) {
                    stop("Day 0", "Signed with Sal", "Baseline \(state.baseline) a day", .done)
                    ForEach(Array(state.results.enumerated()), id: \.offset) { _, result in
                        stop(
                            "Ch. \(result.boss.rawValue)",
                            result.boss.name,
                            "\(result.won ? "Won" : "Lost") \(result.you.formatted())–\(result.them.formatted())",
                            .done
                        )
                    }
                    ForEach(Array(state.upcoming.enumerated()), id: \.offset) { index, item in
                        upcomingStop(item.phase, start: item.start, isNow: index == 0)
                    }
                }
            } footer: {
                Button(action: primary) {
                    Text(primaryTitle(state))
                        .font(.headline.width(.condensed))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(primaryTint(state), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(CompetitionPressButtonStyle())
                .accessibilityIdentifier("campaign.map.primary")
            }
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: close).accessibilityIdentifier("campaign.close")
                }
                ToolbarItem(placement: .primaryAction) { menu }
            }
        }
    }

    private enum Stage { case done, now, later }

    private func primaryTitle(_ state: CampaignState) -> String {
        if model.pendingBell != nil { return "Hear the Final Bell" }
        switch state.phase {
        case let .fight(boss, attempt):
            return model.hasSeen("walkout.\(boss.key).\(attempt)") ? "Open the Match" : "Walk Out vs \(boss.name)"
        case .camp: return "Go to Training Camp"
        case .finished: return "See the Finale"
        }
    }

    private func primaryTint(_ state: CampaignState) -> Color {
        if case let .fight(boss, _) = state.phase, model.pendingBell == nil { return boss.tint }
        return Theme.ink
    }

    @ViewBuilder
    private func upcomingStop(_ phase: CampaignState.Phase, start: Int, isNow: Bool) -> some View {
        let stage: Stage = isNow ? .now : .later
        switch phase {
        case let .fight(boss, attempt):
            let range = "Days \(start)–\(start + CampaignState.fightLength - 1)\(isNow ? " · now" : "")"
            let note = isNow
                ? "\(boss.pace)\(attempt > 1 ? " · rematch" : "") · \(boss.next.map { "win to unlock Ch. \($0.rawValue)" } ?? "win the title")"
                : "Locked"
            stop(range, "Ch. \(boss.rawValue) · \(boss.name)", note, stage, tint: boss.tint)
        case .camp:
            stop("Days \(start)–\(start + CampaignState.campLength - 1)\(isNow ? " · now" : "")", "Training camp", "Side quests, 1 perk", stage, tint: Theme.exercise)
        case .finished:
            stop("Day \(start)", "Finale", "Trophy and title", isNow ? .done : .later)
        }
    }

    private func stop(_ when: String, _ title: String, _ note: String, _ stage: Stage, tint: Color = Theme.ink) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Circle()
                    .strokeBorder(stage == .later ? Theme.outline : (stage == .now ? tint : Theme.ink), lineWidth: 3)
                    .background(Circle().fill(stage == .done ? Theme.ink : Theme.ground))
                    .frame(width: 16, height: 16)
                    .padding(.top, 10)
                Rectangle().fill(Theme.hairline).frame(width: 2)
            }
            .frame(width: 28)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(when).font(.caption).foregroundStyle(stage == .now ? tint : Theme.secondary)
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(note).font(.footnote).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(stage == .now ? Theme.panel : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .padding(.bottom, 8)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CampaignWalkout: View {
    let model: CampaignModel
    let replay: () -> Void
    let fight: () -> Void

    var body: some View {
        if let state = model.state, case let .fight(boss, attempt) = state.phase {
            let scene = CampaignScene.walkout(boss)
            CampaignScreen {
                VStack(alignment: .leading, spacing: 14) {
                    Text("WALKOUT · CHAPTER \(boss.rawValue)\(attempt > 1 ? " · REMATCH" : "")")
                        .themeLabel()
                    HStack(spacing: 16) {
                        CampaignPortrait(boss: boss, scene: scene)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(boss.name.uppercased())
                                .font(.system(size: 44, weight: .heavy).width(.compressed))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text(boss.tagline).font(.footnote)
                        }
                    }
                    Text(scene.clip?.line ?? boss.morningLine)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.ground, in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16))
                    Button(action: replay) {
                        Label("Play Line", systemImage: "speaker.wave.2.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .overlay(Capsule().stroke(.white))
                    }
                    .accessibilityIdentifier("campaign.walkout.replay")
                }
                .foregroundStyle(.white)
                .padding(20)
                .background(boss.tint, in: RoundedRectangle(cornerRadius: 20))
                HStack(spacing: 14) {
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Text("VS").font(.system(size: 30, weight: .heavy).width(.condensed))
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
                .accessibilityHidden(true)
                HStack(spacing: 14) {
                    Text("YOU")
                        .font(.system(size: 24, weight: .heavy).width(.condensed))
                        .foregroundStyle(Theme.onYouFill)
                        .frame(width: 64, height: 64)
                        .background(Theme.youFill, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.fighterName)
                            .font(.system(size: 28, weight: .heavy).width(.condensed))
                            .foregroundStyle(Theme.you)
                        Text("Baseline \(state.baseline) a day · record \(state.wins)–\(state.losses)")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                HStack(spacing: 8) {
                    fact("Length", "7 days")
                    fact("His pace", boss.pace)
                    fact("Your perk", state.perk?.title ?? "None")
                }
                Text("\(boss.next.map { "Win to unlock Chapter \($0.rawValue)." } ?? "Win to take the title.") Lose and you get a rematch week.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } footer: {
                Button("Fight", action: fight)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("campaign.walkout.fight")
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(Theme.secondary)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(cornerRadius: 12)
        .accessibilityElement(children: .combine)
    }
}

private struct CampaignPortrait: View {
    let boss: CampaignBoss
    let scene: CampaignScene

    var body: some View {
        Group {
            if let poster = scene.clip?.poster {
                Image(uiImage: poster).resizable().scaledToFill()
            } else {
                Text(boss.initials)
                    .font(.system(size: 34, weight: .heavy).width(.condensed))
                    .foregroundStyle(boss.tint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.ground)
            }
        }
        .frame(width: 88, height: 110)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}

private struct CampaignMatchDay: View {
    let model: CampaignModel
    let menu: CampaignMenu

    var body: some View {
        if let state = model.state, case let .fight(boss, _) = state.phase, let score = model.score() {
            let ordinal = model.dayOrdinal
            let lead = score.youTotal - score.bossTotal
            CampaignScreen {
                Text(ordinal < 1 ? "STARTS TOMORROW" : "DAY \(min(ordinal, 7)) OF 7")
                    .themeLabel()
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("campaign.match.day")
                HStack(alignment: .lastTextBaseline) {
                    side("You", score.youTotal, Theme.you, Theme.ink, .leading)
                    Spacer()
                    Text(lead == 0 ? "Level" : lead > 0 ? "+\(lead.formatted()) ahead" : "\((-lead).formatted()) behind")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    side(boss.name, score.bossTotal, boss.tint, Theme.secondary, .trailing)
                }
                GeometryReader { proxy in
                    let total = max(score.youTotal + score.bossTotal, 1)
                    let width = proxy.size.width - 2
                    HStack(spacing: 2) {
                        Rectangle().fill(Theme.youFill).frame(width: width * CGFloat(score.youTotal) / CGFloat(total))
                        Rectangle().fill(boss.tint)
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)
                .accessibilityHidden(true)
                if let today = model.todayDay, ordinal >= 1, ordinal <= 7 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Today · \(score.you.last ?? today.points) points").font(.subheadline.weight(.semibold))
                        ring("Move", today.move, Theme.move)
                        ring("Exercise", today.exercise, Theme.exercise)
                        ring("Stand", today.stand, Theme.stand)
                    }
                    .padding(16)
                    .themePanel(cornerRadius: 16)
                }
                if let note = moveNote(boss, score: score, state: state) {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(boss.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityIdentifier("campaign.match.move")
                }
                if state.perk == .scoutReport, ordinal >= 1, ordinal < 7 {
                    let plan = state.plan(boss, attempt: attemptOf(state))
                    Text("Scout report: he ends tomorrow on \(plan[ordinal].formatted()).")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                if ordinal >= 1 {
                    SectionLabel("RINGSIDE")
                    ForEach(lines(boss, score: score), id: \.self) { line in
                        CampaignBubble.boss(boss, line)
                    }
                }
            } footer: {
                EmptyView()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { menu } }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("campaign.match")
        }
    }

    private func attemptOf(_ state: CampaignState) -> Int {
        if case let .fight(_, attempt) = state.phase { return attempt }
        return 1
    }

    private func side(_ name: String, _ points: Int, _ nameColor: Color, _ color: Color, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(nameColor)
            Text(points.formatted()).font(.score(size: 52)).foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }

    private func ring(_ name: String, _ percent: Double, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.footnote).frame(width: 70, alignment: .leading)
            GeometryReader { proxy in
                Capsule().fill(Theme.track)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: proxy.size.width * CGFloat(min(percent, 100) / 100))
                    }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(Int(percent)) percent")
    }

    private func moveNote(_ boss: CampaignBoss, score: CampaignFightScore, state: CampaignState) -> String? {
        guard model.dayOrdinal >= 4 else { return nil }
        switch boss {
        case .mike:
            return "Homework: \(state.baseline) points today. Beaten \(score.movesBeaten) of \(score.movesSet) so far."
        case .jeff:
            return score.weakRing.map { "Peer Review: protect your \($0.title) ring. Close it or he gets +50." }
        case .greg:
            let days = score.surgeDays.map { "day \($0)" }.joined(separator: " and ")
            return "Surges on \(days). Day 7 counts double."
        }
    }

    private func lines(_ boss: CampaignBoss, score: CampaignFightScore) -> [String] {
        var lines = [boss.morningLine]
        if score.youTotal != score.bossTotal {
            lines.insert(score.youTotal > score.bossTotal ? boss.behindLine : boss.aheadLine, at: 0)
        }
        if model.dayOrdinal >= 4 {
            switch boss {
            case .mike: lines.insert("Well within your recoverable volume. Probably.", at: 0)
            case .jeff: if let ring = score.weakRing { lines.insert("I polled chat. 64% say it’s your \(ring.title) ring.", at: 0) }
            case .greg: if score.surgeDays.contains(model.dayOrdinal) { lines.insert("I’M NOT EVEN WARM YET!", at: 0) }
            }
        }
        return Array(lines.prefix(3))
    }
}

private struct CampaignBossMoveSheet: View {
    let model: CampaignModel
    let boss: CampaignBoss
    let accept: () -> Void

    var body: some View {
        let score = model.score()
        CampaignScreen {
            Text("\(boss.name.uppercased()) USED").themeLabel().foregroundStyle(boss.tint)
            Text(boss.moveName.uppercased())
                .font(.system(size: 52, weight: .heavy).width(.compressed))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(boss.moveDetail)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(panelLabel).font(.footnote.weight(.semibold))
                Text(panelTitle(score)).font(.title3.weight(.semibold))
                Text(panelNote).font(.footnote).foregroundStyle(Theme.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(boss.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            CampaignBubble.boss(boss, bossLine(score))
        } footer: {
            Button(acceptTitle, action: accept)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("campaign.bossmove.accept")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campaign.bossmove")
    }

    private var panelLabel: String {
        switch boss {
        case .mike: "Today’s homework · ±50"
        case .jeff: "Under review · +50 to him"
        case .greg: "Surge days"
        }
    }

    private func panelTitle(_ score: CampaignFightScore?) -> String {
        switch boss {
        case .mike: "\(model.state?.baseline ?? 0) points by midnight"
        case .jeff: "Your \(score?.weakRing?.title ?? "weakest") ring"
        case .greg: (score?.surgeDays ?? []).map { "Day \($0)" }.joined(separator: " and ")
        }
    }

    private var panelNote: String {
        switch boss {
        case .mike: "Set from your own baseline. Not his."
        case .jeff: "Picked from your first three days."
        case .greg: "He scores more on surge days. Day 7 counts double for both of you."
        }
    }

    private func bossLine(_ score: CampaignFightScore?) -> String {
        switch boss {
        case .mike: "Well within your recoverable volume. Probably."
        case .jeff: "I polled chat. 64% say it’s your \(score?.weakRing?.title ?? "Exercise") ring."
        case .greg: "I’M NOT EVEN WARM YET!"
        }
    }

    private var acceptTitle: String {
        switch boss {
        case .mike: "Accept the Homework"
        case .jeff: "Accept the Review"
        case .greg: "Bring It On"
        }
    }
}

private struct CampaignFinalBell: View {
    let model: CampaignModel
    let next: () -> Void

    var body: some View {
        if let state = model.state, let result = state.results.last {
            let boss = result.boss
            CampaignScreen {
                Text("FINAL BELL · CHAPTER \(boss.rawValue)").themeLabel().foregroundStyle(Theme.secondary)
                VStack(spacing: 8) {
                    Text("THE JUDGES’ DECISION").themeLabel().foregroundStyle(Theme.secondary)
                    Text(result.won ? "YOU WIN" : "HE WINS")
                        .font(.score(size: 64))
                        .foregroundStyle(result.won ? Theme.youFill : Theme.ink)
                    Text("\(result.you.formatted()) – \(result.them.formatted())")
                        .font(.system(size: 30, weight: .heavy).width(.condensed))
                        .foregroundStyle(Theme.ink)
                    Text(summary(result))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(22)
                .themePanel()
                .environment(\.colorScheme, .dark)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("campaign.bell.result")
                CampaignBubble.boss(boss, result.won ? boss.winLine : boss.loseLine)
                if result.won {
                    HStack(spacing: 14) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(boss.tint)
                            .frame(width: 52, height: 52)
                            .background(boss.tint.opacity(0.12), in: Circle())
                            .overlay(Circle().stroke(boss.tint, lineWidth: 3))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Medal: \(boss.medal)").font(.body.weight(.semibold))
                            Text("\(boss.next.map { "Chapter \($0.rawValue) unlocked" } ?? "The title is yours") · record \(state.wins)–\(state.losses)")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themePanel(cornerRadius: 16)
                    .accessibilityElement(children: .combine)
                }
                CampaignBubble.sal(salLine(result))
            } footer: {
                Button(nextTitle(result), action: next)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("campaign.bell.next")
            }
            .navigationBarBackButtonHidden()
        }
    }

    private func summary(_ result: CampaignResult) -> String {
        let days = "Won \(result.daysWon) of 7 days"
        switch result.boss {
        case .mike: return "\(days) · homework beaten \(result.movesBeaten) of \(result.movesSet)"
        case .jeff: return "\(days) · ring protected \(result.movesBeaten) of \(result.movesSet)"
        case .greg: return days
        }
    }

    private func salLine(_ result: CampaignResult) -> String {
        guard result.won else { return "Shake it off, kid. The rematch starts tomorrow." }
        switch result.boss {
        case .mike: return "Not bad, kid. Camp starts tomorrow. The next guy reads studies."
        case .jeff: return "Two down, kid. The last one yells."
        case .greg: return "That’s the title, kid."
        }
    }

    private func nextTitle(_ result: CampaignResult) -> String {
        guard result.won else { return "Start the Rematch" }
        return result.boss == .greg ? "Go to the Finale" : "Go to Training Camp"
    }
}

private struct CampaignCamp: View {
    let model: CampaignModel
    let menu: CampaignMenu
    let playCope: () -> Void

    var body: some View {
        if let state = model.state, case let .camp(next) = state.phase {
            let quests = CampaignState.sideQuests(model.campDays)
            let unlocked = quests.contains(where: \.isDone)
            let left = state.phaseStart + CampaignState.campLength - model.today
            CampaignScreen {
                HStack(alignment: .lastTextBaseline) {
                    CampaignTitle(label: "Training camp · Day \(max(model.today, 0))", title: "Camp")
                    Spacer()
                    Text("\(next.name) in \(left) \(left == 1 ? "day" : "days")")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.exercise)
                }
                ForEach(posts(next), id: \.title) { post in
                    Button {
                        if post.plays { playCope() }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: post.plays ? "play.fill" : "text.bubble.fill")
                                .foregroundStyle(.white)
                                .frame(width: 72, height: 48)
                                .background(post.boss.tint, in: RoundedRectangle(cornerRadius: 8))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(post.kind).font(.caption).foregroundStyle(Theme.secondary)
                                Text(post.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hairline))
                    }
                    .buttonStyle(CompetitionPressButtonStyle())
                    .disabled(!post.plays)
                }
                SectionLabel("SIDE QUESTS")
                ForEach(quests, id: \.title) { quest in
                    HStack {
                        Text(quest.title)
                        Spacer()
                        Text(quest.isDone ? "Done" : "\(quest.progress) / \(quest.goal)")
                            .fontWeight(.semibold)
                            .foregroundStyle(quest.isDone ? Theme.exercise : Theme.ink)
                    }
                    .font(.subheadline)
                    .padding(14)
                    .background(quest.isDone ? Theme.exercise.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(quest.isDone ? Color.clear : Theme.exercise, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .accessibilityElement(children: .combine)
                }
                SectionLabel("PICK 1 PERK FOR CHAPTER \(next.rawValue)")
                if !unlocked {
                    Text("Finish a side quest to pick a perk.").font(.footnote).foregroundStyle(Theme.secondary)
                }
                ForEach(CampaignPerk.allCases, id: \.self) { perk in
                    let isPicked = state.perk == perk
                    Button { model.choosePerk(perk) } label: {
                        HStack {
                            Text(perk.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(perk.detail).font(.footnote).foregroundStyle(Theme.secondary)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(isPicked ? Theme.ground : Theme.panel, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isPicked ? Theme.ink : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(CompetitionPressButtonStyle())
                    .disabled(!unlocked)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
                    .accessibilityIdentifier("campaign.camp.perk.\(perk.rawValue)")
                }
            } footer: {
                Text("Camp is optional. Skip it from the ••• menu and fight now.")
                    .font(.caption)
                    .foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.center)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { menu } }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("campaign.camp")
        }
    }

    private struct Post {
        let boss: CampaignBoss
        let kind: String
        let title: String
        var plays = false
    }

    private func posts(_ next: CampaignBoss) -> [Post] {
        let name = model.state?.fighterName ?? ""
        if next == .jeff {
            return [
                Post(boss: .mike, kind: "Mr Mike posted · cope video", title: "Why I let you win: a science-based explanation", plays: true),
                Post(boss: .jeff, kind: "Jeff Nippahd posted · diss", title: "A 2026 meta-analysis of \(name)"),
            ]
        }
        return [
            Post(boss: .jeff, kind: "Jeff Nippahd posted · cope", title: "I was wrong. Again."),
            Post(boss: .greg, kind: "Coach Greg posted · roast", title: "Mr Mike eats 6,000 calories and calls it science. NOT A FAN."),
        ]
    }
}

private struct CampaignFinale: View {
    let model: CampaignModel
    let home: () -> Void

    var body: some View {
        if let state = model.state {
            let points = state.results.reduce(0) { $0 + $1.you }
            CampaignScreen {
                Text("FINALE · DAY \(max(model.today, 0))").themeLabel().foregroundStyle(Theme.secondary)
                VStack(spacing: 12) {
                    Image(systemName: "trophy")
                        .font(.system(size: 64, weight: .regular))
                        .foregroundStyle(Theme.youFill)
                        .accessibilityHidden(true)
                    Text("THE FRENCH TOAST TROPHY").themeLabel().foregroundStyle(Theme.secondary)
                    Text("Champion of The Circuit")
                        .font(.system(size: 44, weight: .heavy).width(.condensed))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.ink)
                    Text("Record \(state.wins)–\(state.losses) · \(max(model.today, 0)) days · \(points.formatted()) points")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .themePanel()
                .environment(\.colorScheme, .dark)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("campaign.finale.trophy")
                CampaignBubble.boss(.greg, CampaignBoss.greg.winLine)
                SectionLabel("MEDALS")
                HStack(spacing: 8) {
                    ForEach(CampaignBoss.allCases, id: \.self) { boss in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ch. \(boss.rawValue)").font(.footnote.weight(.bold)).foregroundStyle(boss.tint)
                            Text(boss.medal).font(.footnote).foregroundStyle(Theme.ink)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                        .background(boss.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .accessibilityElement(children: .combine)
                CampaignBubble.sal("Told you, kid.")
            } footer: {
                ShareLink(item: "I won The Circuit in HealthComp. Record \(state.wins)–\(state.losses), \(points.formatted()) points.") {
                    Text("Share the Trophy")
                        .font(.headline.width(.condensed))
                        .foregroundStyle(Theme.onYouFill)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Theme.youFill, in: RoundedRectangle(cornerRadius: 14))
                }
                Button("Back to Home", action: home)
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityIdentifier("campaign.finale.home")
            }
            .navigationBarBackButtonHidden()
        }
    }
}


struct CampaignCutscene: View {
    let scene: CampaignScene
    let finish: () -> Void

    @State private var player: AVPlayer?

    var body: some View {
        let clip = scene.clip
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                CampaignVideo(player: player).ignoresSafeArea()
            } else if let poster = clip?.poster {
                Color.clear
                    .overlay { Image(uiImage: poster).resizable().scaledToFill() }
                    .clipped()
                    .ignoresSafeArea()
            } else {
                LinearGradient(colors: [(scene.boss?.tint ?? Theme.youFill).opacity(0.6), .black], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .overlay {
                        Text(scene.boss?.initials ?? "SA")
                            .font(.system(size: 120, weight: .heavy).width(.compressed))
                            .foregroundStyle(.white.opacity(0.25))
                    }
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                HStack {
                    Text(scene.chip.uppercased())
                        .themeLabel()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    Spacer()
                    Button("Skip", action: finish)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minWidth: 44, minHeight: 36)
                        .background(.white.opacity(0.18), in: Capsule())
                        .accessibilityIdentifier("campaign.cutscene.skip")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    Text((clip?.speaker ?? scene.speaker).uppercased())
                        .font(.title3.weight(.heavy).width(.condensed))
                        .foregroundStyle(speakerTint)
                    Text(clip?.line ?? scene.line)
                        .font(.title3.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = scene.note {
                        Text(note).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    }
                    if let clip, clip.real, let credit = clip.credit {
                        Text("Real clip · \(credit)").font(.footnote).foregroundStyle(.white.opacity(0.7))
                    }
                    Button(action: finish) {
                        Text("Continue")
                            .font(.headline.width(.condensed))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityIdentifier("campaign.cutscene.continue")
                }
                .padding(.horizontal, 20)
                .padding(.top, 72)
                .padding(.bottom, 16)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.92), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campaign.cutscene.\(scene.id)")
        .task {
#if DEBUG
            CampaignModel.cue(scene.id)
#endif
            guard let url = clip?.url else { return }
            let player = AVPlayer(url: url)
            player.isMuted = Sounds.isMuted || Sounds.level(.versus) == nil
            player.allowsExternalPlayback = false
            self.player = player
            player.play()
        }
        .onDisappear { player?.pause() }
    }

    private var speakerTint: Color {
        switch scene.boss {
        case .mike?: Color(hex: 0x4DA8E8)
        case .jeff?: Theme.sleep
        case .greg? where scene.id != CampaignScene.finale.id: Color(hex: 0xFF4D6D)
        default: Theme.youFill
        }
    }
}

private struct CampaignVideo: UIViewRepresentable {
    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.backgroundColor = .black
        (view.layer as? AVPlayerLayer)?.player = player
        (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {}
}
