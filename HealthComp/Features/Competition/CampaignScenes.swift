import AVFoundation
import CompetitionCore
import SwiftUI

private struct CampaignStageChrome: ViewModifier {
    var tint: Color = CampaignStyle.stage

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                ZStack {
                    CampaignStyle.stage
                    LinearGradient(colors: [tint.opacity(0.35), CampaignStyle.stage, CampaignStyle.stage], startPoint: .top, endPoint: .bottom)
                }
                .ignoresSafeArea()
            )
            .environment(\.colorScheme, .dark)
            .toolbar(.hidden, for: .navigationBar)
            .statusBarHidden()
    }
}

private extension View {
    func campaignStage(_ tint: Color = CampaignStyle.stage) -> some View { modifier(CampaignStageChrome(tint: tint)) }

    func shown(_ isShown: Bool, from offset: CGFloat = 16) -> some View {
        opacity(isShown ? 1 : 0).offset(y: isShown ? 0 : offset)
    }
}

private struct CampaignLabel: View {
    let text: String
    var color = Color.white.opacity(0.7)

    init(_ text: String, color: Color = Color.white.opacity(0.7)) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text).themeLabel().foregroundStyle(color)
    }
}

private struct CampaignSkip: View {
    let action: () -> Void

    var body: some View {
        Button("Skip", action: action)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.white.opacity(0.7))
            .padding(.horizontal, 14)
            .frame(minWidth: 44, minHeight: 36)
            .background(Color.white.opacity(0.12), in: Capsule())
            .accessibilityIdentifier("campaign.skip")
    }
}

private struct CampaignPrimary: View {
    let title: String
    var color = Theme.youFill
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(CampaignStyle.title(22))
                .foregroundStyle(Color(hex: 0x1B1200))
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(color, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityIdentifier(id)
    }
}

struct CampaignIntro: View {
    let model: CampaignModel
    let close: () -> Void

    static let count = 10

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || CampaignModel.assumesReduceMotion }
    @State private var page = 0
    @State private var name = "The Quiet Storm"
    @State private var booked = false
    @State private var slammed = false
    @State private var pushed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(0..<Self.count, id: \.self) { index in
                    Capsule()
                        .fill(index <= page ? Theme.youFill : Color.white.opacity(0.2))
                        .frame(height: 3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .accessibilityHidden(true)
            HStack {
                Button("Close", action: close)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .accessibilityIdentifier("campaign.close")
                Spacer()
                if page < Self.count - 1 {
                    CampaignSkip { go(Self.count - 1) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            ScrollView {
                panel
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(page)
                    .transition(.opacity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(alignment: .top) {
                if page == 0, let arena = CampaignMedia.arena {
                    Image(uiImage: arena)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(pushed ? 1.12 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .overlay(LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            HStack(spacing: 12) {
                Button("Back") { go(page - 1) }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(minWidth: 88, minHeight: 50)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .disabled(page == 0)
                    .opacity(page == 0 ? 0.4 : 1)
                    .accessibilityIdentifier("campaign.intro.back")
                if page < Self.count - 1 {
                    CampaignPrimary(title: "Next", id: "campaign.intro.next") { go(page + 1) }
                } else {
                    CampaignPrimary(title: "Sign with Dana", id: "campaign.intro.sign", action: sign)
                        .disabled(model.baseline == nil || booked)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .campaignStage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campaign.intro")
        .onAppear {
            if model.introSeen { page = Self.count - 1 }
            start()
        }
    }

    private func go(_ next: Int) {
        let clamped = min(max(next, 0), Self.count - 1)
        withAnimation(Motion.fade) { page = clamped }
#if DEBUG
        CampaignModel.cue("intro.\(clamped + 1)")
#endif
    }

    private func start() {
#if DEBUG
        CampaignModel.cue("intro.\(page + 1)")
#endif
        guard !reduceMotion else {
            slammed = true
            pushed = true
            return
        }
        withAnimation(.easeOut(duration: 9)) { pushed = true }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            withAnimation(.spring(response: 0.32, dampingFraction: 0.5)) { slammed = true }
            Sounds.play(.slam)
        }
    }

    private func sign() {
        booked = true
        Sounds.play(.stamp)
#if DEBUG
        CampaignModel.cue("intro.booked")
#endif
        Task {
            try? await Task.sleep(for: .seconds(1.1))
            model.sign(name: name)
        }
    }

    @ViewBuilder
    private var panel: some View {
        switch page {
        case 0: coldOpen
        case 1:
            VStack(alignment: .leading, spacing: 14) {
                CampaignLabel("THE HFC TITLE")
                CampaignBelt().padding(.vertical, 12)
                Text("Everyone wants it.").font(CampaignStyle.title(34))
                Text("One man has held it for 41 straight weeks. Nobody has come close.").font(.body)
            }
        case 2:
            fighter(.greg, plate: "COACH GREG · CHAMPION",
                    text: "The loudest man in the league. Reviews everyone’s food and calls most of it garbage. Never takes a rest day, and wants you to know it.",
                    line: "Shut up, train harder than last time.")
        case 3:
            fighter(.jeff, plate: "JEFF NIPPAHD · NO. 1 CONTENDER",
                    text: "The scientist. Reads every study, then polls his chat before he decides anything. Next in line for Greg.",
                    line: "Heat can help with recovery, but the research isn't super clear yet.")
        case 4:
            fighter(.mike, plate: "MR MIKE · NO. 3",
                    text: "The professor. Knows exactly how much training you can recover from. And he’ll tell you how smart he is.",
                    line: "…on a raw IQ scale, smarter than almost every coach. Maybe every coach.")
        case 5:
            VStack(alignment: .leading, spacing: 14) {
                portrait(.dana)
                plate("DANA PINK · HFC PRESIDENT", CampaignSpeaker.dana.tint, border: CampaignStyle.paleGold)
                Text("Runs the HFC and books every fight himself. Greg has beaten everyone, so Dana needs a new name to sell.")
                CampaignBubble(speaker: .dana, text: "I watched your last 3 matches. You finished every one. I can sell that.")
            }
        case 6: you
        case 7: plan
        case 8:
            VStack(alignment: .leading, spacing: 14) {
                CampaignLabel("HOW A FIGHT WORKS")
                Text("Same match. Louder.").font(CampaignStyle.title(34))
                ForEach([
                    "Each fight is a normal 7-day match. Same scoring.",
                    "Every morning your opponent talks. Your answer picks a bonus, a bit above your own average, up to +30.",
                    "Lose and you get a rematch. Nothing touches your real belt.",
                ], id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(Theme.youFill).frame(width: 7, height: 7)
                        Text(item).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        default: contract
        }
    }

    private var coldOpen: some View {
        VStack(spacing: 10) {
            CampaignLabel("HEALTHCOMP FIGHTING CHAMPIONSHIP", color: .white)
            Text("HFC")
                .font(CampaignStyle.title(96))
                .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFBE3A0), CampaignStyle.gold], startPoint: .top, endPoint: .bottom))
                .shadow(color: CampaignStyle.gold.opacity(0.6), radius: 18)
                .scaleEffect(slammed ? 1 : 2.4)
                .opacity(slammed ? 1 : 0)
            Text("TITLE SHOT")
                .font(CampaignStyle.title(34))
                .tracking(4)
                .shown(slammed)
            Spacer(minLength: 120)
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    ForEach([CampaignSpeaker.mike, .jeff, .greg], id: \.self) { speaker in
                        VStack(spacing: 4) {
                            CampaignAvatar(speaker: speaker, size: 58)
                                .overlay(Circle().stroke(speaker == .greg ? CampaignStyle.gold : Color.clear, lineWidth: 2))
                            Text(speaker.boss?.shortName ?? "").font(.caption.weight(.semibold))
                        }
                    }
                    VStack(spacing: 4) {
                        Text("You")
                            .font(CampaignStyle.title(20))
                            .foregroundStyle(Theme.onYouFill)
                            .frame(width: 58, height: 58)
                            .background(Theme.youFill, in: Circle())
                        Text("You").font(.caption.weight(.semibold))
                    }
                }
                Text("3 fighters · 3 weeks · 1 belt")
                    .font(CampaignStyle.title(21))
                    .lineLimit(1)
                Text("Your Apple Watch activity is your score.")
                    .font(.footnote)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
            .shown(slammed, from: 30)
        }
        .frame(maxWidth: .infinity)
    }

    private var you: some View {
        let baseline = model.baseline ?? PracticeMatch.fallbackBaselineDailyPoints
        return VStack(alignment: .leading, spacing: 10) {
            CampaignLabel("YOU · UNRANKED")
            Text(model.baseline.map { $0.formatted() } ?? "…")
                .font(.score(size: 96))
                .foregroundStyle(Theme.youFill)
            Text(averagesText).fixedSize(horizontal: false, vertical: true)
            CampaignBubble(speaker: .dana, text: baseline >= 450
                ? "Good numbers. Greg’s are better. People love a fight."
                : "Not champion numbers. Not yet. People love an underdog.")
        }
    }

    private var averagesText: String {
        var parts: [String] = []
        if let averages = model.averages {
            if let exercise = averages.exercise { parts.append("Exercise \(Int(exercise.rounded())) min") }
            if let stand = averages.stand { parts.append("Stand \(Int(stand.rounded())) hours") }
            if let move = averages.move {
                parts.append("Move \(Int(move.rounded()).formatted()) \(averages.movesInMinutes ? "min" : "kcal")")
            }
        }
        let lead = "Your average a day over the last 14 days."
        return parts.isEmpty ? lead : "\(lead) \(parts.joined(separator: ", "))."
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 10) {
            CampaignLabel("THE PLAN")
            ForEach([CampaignSpeaker.greg, .jeff, .mike], id: \.self) { speaker in
                HStack(spacing: 12) {
                    CampaignAvatar(speaker: speaker, size: 40)
                    Text("\(speaker == .greg ? "C" : speaker == .jeff ? "1" : "3") · \(speaker.name)").font(.headline)
                    Spacer()
                }
                .padding(10)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(speaker == .greg ? CampaignStyle.gold : Color.white.opacity(0.15)))
            }
            HStack(spacing: 12) {
                Circle().fill(Theme.youFill).frame(width: 40, height: 40)
                Text("NR · You").font(.headline).foregroundStyle(Theme.youFill)
                Spacer()
            }
            .padding(10)
            .accessibilityElement(children: .combine)
            CampaignBubble(speaker: .dana, text: "Beat Mike and you’re ranked. Beat Jeff and I give you Greg. Simple.")
        }
    }

    private var contract: some View {
        VStack(alignment: .leading, spacing: 14) {
            CampaignLabel("HFC BOUT AGREEMENT")
            Text("Three fights. One title shot.").font(CampaignStyle.title(34))
            VStack(alignment: .leading, spacing: 6) {
                Text("Fighter name").font(.footnote.weight(.semibold))
                TextField("Fighter name", text: $name)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("campaign.name")
            }
            Text("Fight 1 against Mr Mike starts tomorrow.")
            CampaignStamp(text: "BOOKED", color: Color(hex: 0xE0313F), shown: booked)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("campaign.intro.booked")
            Text("All characters are parodies. Not affiliated with or endorsed by any real person.")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.6))
        }
    }

    private func fighter(_ boss: CampaignBoss, plate text: String, text body: String, line: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            portrait(CampaignSpeaker(boss))
            plate(text, boss.tint)
            Text(body).fixedSize(horizontal: false, vertical: true)
            CampaignBubble(speaker: CampaignSpeaker(boss), text: line)
        }
    }

    private func portrait(_ speaker: CampaignSpeaker) -> some View {
        Group {
            if let photo = speaker.avatar {
                Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }
            } else {
                Text(speaker.initials)
                    .font(CampaignStyle.title(72))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: [speaker.tint, CampaignStyle.stage], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(height: 190)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityHidden(true)
    }

    private func plate(_ text: String, _ color: Color, border: Color = .clear) -> some View {
        Text(text)
            .font(CampaignStyle.title(18))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(border))
    }
}

struct CampaignFaceOff: View {
    let model: CampaignModel

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || CampaignModel.assumesReduceMotion }
    @State private var beat = 0
    @State private var hits = 0

    var body: some View {
        if let state = model.state, case let .fight(boss, attempt) = state.phase {
            let isTitle = boss == .greg
            let line = attempt > 1 ? model.rematchLine(boss)?.text ?? boss.faceOffLine : boss.faceOffLine
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        CampaignLabel(boss.bout, color: isTitle ? CampaignStyle.paleGold : .white.opacity(0.7))
                        Spacer()
                        CampaignSkip(action: finish)
                    }
                    ZStack {
                        HStack {
                            CampaignAvatar(speaker: CampaignSpeaker(boss), size: 112)
                                .offset(x: beat >= 1 ? 0 : -160)
                            Spacer()
                            Text("YOU")
                                .font(CampaignStyle.title(36))
                                .foregroundStyle(Theme.onYouFill)
                                .frame(width: 112, height: 112)
                                .background(Theme.youFill, in: Circle())
                                .offset(x: beat >= 1 ? 0 : 160)
                        }
                        Text("VS")
                            .font(CampaignStyle.title(48))
                            .scaleEffect(beat >= 3 ? 1 : 2)
                            .opacity(beat >= 3 ? 1 : 0)
                    }
                    .frame(height: 130)
                    .overlay {
                        Rectangle()
                            .fill(boss.tint)
                            .frame(width: 520, height: 12)
                            .rotationEffect(.degrees(-12))
                            .scaleEffect(x: beat == 2 ? 1 : 0.001)
                            .opacity(beat == 2 ? 1 : 0)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    if attempt > 1 {
                        CampaignStamp(text: "REMATCH", color: Color(hex: 0xE0313F), shown: beat >= 3)
                            .accessibilityIdentifier("campaign.faceoff.rematch")
                    }
                    HStack {
                        Text(boss.name.uppercased()).frame(maxWidth: .infinity)
                        Text(state.fighterName.uppercased()).frame(maxWidth: .infinity).foregroundStyle(Theme.youFill)
                    }
                    .font(CampaignStyle.title(20))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .shown(beat >= 4)
                    VStack(spacing: 0) {
                        tape(boss.rankText, "Rank", state.rank.short, at: 5)
                        tape(boss.record, "Record", "\(state.wins)–\(state.losses)", at: 6)
                        tape("~\(average(state, boss, attempt))", "Points a day", state.baseline.formatted(), at: 7)
                        tape(targets(boss, state), "Targets", targetNote(boss), at: 8)
                    }
                    .padding(.horizontal, 4)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                    CampaignBubble(speaker: CampaignSpeaker(boss), text: line)
                        .shown(beat >= 9)
                    CampaignPrimary(title: "FIGHT", id: "campaign.faceoff.fight", action: finish)
                        .shown(beat >= 10)
                }
                .padding(20)
            }
            .overlay {
                if isTitle {
                    RoundedRectangle(cornerRadius: 28)
                        .stroke(LinearGradient(colors: [Color(hex: 0xFBE3A0), CampaignStyle.gold], startPoint: .top, endPoint: .bottom), lineWidth: 4)
                        .padding(6)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                }
            }
            .campaignStage(boss.tint)
            .sensoryFeedback(.impact(weight: .heavy), trigger: hits)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("campaign.faceoff")
            .task {
                await campaignBeats(
                    [0.2, 0.8, 1.15, 1.6, 2.0, 2.25, 2.5, 2.75, 3.3, 3.9],
                    reduceMotion: reduceMotion,
                    cue: "faceoff.\(boss.key).\(attempt)"
                ) { next in
                    beat = next
                    if next == 2 {
                        hits += 1
                        Sounds.play(.versus)
                    }
                }
            }
        }
    }

    private func tape(_ his: String, _ label: String, _ yours: String, at step: Int) -> some View {
        HStack {
            Text(his).font(.headline).frame(maxWidth: .infinity)
            Text(label.uppercased()).themeLabel().foregroundStyle(Color.white.opacity(0.6)).frame(width: 110)
            Text(yours).font(.headline).foregroundStyle(Theme.youFill).frame(maxWidth: .infinity)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.vertical, 10)
        .shown(beat >= step, from: 8)
        .accessibilityElement(children: .combine)
    }

    private func average(_ state: CampaignState, _ boss: CampaignBoss, _ attempt: Int) -> String {
        let plan = state.plan(boss, attempt: attempt)
        return (plan.reduce(0, +) / max(plan.count, 1) / 10 * 10).formatted()
    }

    private func targets(_ boss: CampaignBoss, _ state: CampaignState) -> String {
        switch boss {
        case .mike: "Exercise + Move"
        case .jeff: (state.averages.weakestRing ?? .exercise).title
        case .greg: "Yesterday"
        }
    }

    private func targetNote(_ boss: CampaignBoss) -> String {
        switch boss {
        case .mike: "Homework"
        case .jeff: "Weakest ring"
        case .greg: "Harder than last time"
        }
    }

    private func finish() {
        guard case let .fight(boss, attempt)? = model.state?.phase else { return }
        model.markSeen("faceoff.\(boss.key).\(attempt)")
    }
}

struct CampaignDailyOpenView: View {
    let model: CampaignModel

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || CampaignModel.assumesReduceMotion }
    @State private var open: CampaignDailyOpen?
    @State private var beat = 0
    @State private var done = false
    @State private var player: AVPlayer?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer()
                    CampaignSkip(action: finish)
                }
                if let open {
                    content(open)
                }
            }
            .padding(20)
        }
        .overlay {
            if let open, beat < 2, !reduceMotion {
                ZStack {
                    Rectangle()
                        .fill(open.boss.tint)
                        .frame(width: 600, height: 14)
                        .rotationEffect(.degrees(-12))
                        .scaleEffect(x: beat >= 1 ? 1 : 0.001)
                    Text("Day \(open.ordinal)")
                        .font(CampaignStyle.title(60))
                        .scaleEffect(beat >= 1 ? 1 : 1.6)
                }
                .transition(.opacity)
                .accessibilityHidden(true)
            }
        }
        .campaignStage(open?.boss.tint ?? CampaignStyle.stage)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campaign.daily")
        .onDisappear { player?.pause() }
        .task {
            guard open == nil, let made = model.dailyOpen() else { return }
            open = made
            let hasYesterday = made.ordinal > 1
            await campaignBeats(
                hasYesterday ? [0.15, 1.3, 1.6, 3.0, 3.6, 4.4] : [0.15, 1.3, 1.6, 2.0, 2.2, 2.4],
                reduceMotion: reduceMotion,
                cue: "daily.\(model.today)"
            ) { next in
                beat = next
                if next == 4, hasYesterday { Sounds.play(.stamp) }
                if next == 5, let url = made.clip?.url {
#if DEBUG
                    CampaignModel.cue("clip.\(made.clip?.id ?? "")")
#endif
                    let player = AVPlayer(url: url)
                    player.isMuted = Sounds.isMuted || Sounds.level(.versus) == nil
                    self.player = player
                    player.play()
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ open: CampaignDailyOpen) -> some View {
        let week = (model.state?.results.count ?? 0) + 1
        CampaignLabel(open.ordinal > 1 ? "WEEK \(week) · DAY \(open.ordinal) · YESTERDAY" : "WEEK \(week) · DAY 1 · FIGHT WEEK")
            .shown(beat >= 2)
        if open.ordinal > 1 {
            VStack(spacing: 8) {
                HStack {
                    Text((beat >= 3 ? open.you : 0).formatted())
                        .foregroundStyle(Theme.youFill)
                        .scoreRoll(Double(beat >= 3 ? open.you : 0), id: "you")
                    Spacer()
                    Text((beat >= 3 ? open.them : 0).formatted())
                        .foregroundStyle(open.boss.tint)
                        .scoreRoll(Double(beat >= 3 ? open.them : 0), id: "them")
                }
                .font(.score(size: 40))
                CampaignMeter(you: beat >= 3 ? open.you : 1, them: beat >= 3 ? open.them : 1, tint: open.boss.tint)
                    .frame(height: 10)
                    .animation(reduceMotion ? nil : .easeOut(duration: 1.2), value: beat >= 3)
            }
            .shown(beat >= 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Yesterday: you \(open.you), \(open.boss.name) \(open.them)")
            CampaignStamp(text: stamp(open.standing), shown: beat >= 4)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("campaign.daily.stamp")
            if let clip = open.clip {
                clipCard(clip)
                    .shown(beat >= 5)
            }
        }
        if beat >= 6 {
            CampaignChat(lines: open.lines, movesInMinutes: model.movesInMinutes, pick: { model.pick($0.bonus) }) {
                withAnimation(Motion.fade) { done = true }
            }
            .transition(.opacity)
            if done {
                CampaignPrimary(title: "To the match", id: "campaign.daily.continue", action: finish)
            }
        }
    }

    private func clipCard(_ clip: CampaignClip) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let player {
                        CampaignVideo(player: player)
                    } else if let poster = clip.poster {
                        Color.clear.overlay { Image(uiImage: poster).resizable().scaledToFill() }
                    } else {
                        Color.white.opacity(0.08)
                    }
                }
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                Text("Reaction clip · \(clip.speaker)")
                    .themeLabel()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.6), in: UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 12, bottomTrailingRadius: 0, topTrailingRadius: 8))
            }
            .onTapGesture {
                player?.seek(to: .zero)
                player?.play()
            }
            Text("“\(clip.line)”").font(.subheadline).fixedSize(horizontal: false, vertical: true)
            if clip.real, let credit = clip.credit {
                Text("Real clip · \(credit)").font(.caption).foregroundStyle(Color.white.opacity(0.6))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("campaign.daily.clip")
    }

    private func stamp(_ standing: CampaignFightScore.Standing) -> String {
        switch standing {
        case .playerLeading: "AHEAD"
        case .close: "CLOSE"
        case .playerBehind: "BEHIND"
        }
    }

    private func finish() {
        player?.pause()
        model.finishDaily()
    }
}

private struct CampaignJudges: View {
    let result: CampaignResult
    let beat: Int
    let first: Int

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(result.judges.enumerated()), id: \.offset) { index, card in
                let shown = beat >= first + index
                VStack(spacing: 4) {
                    Text("JUDGE \(index + 1)").font(.caption2.weight(.semibold))
                    Text("\(card.you.formatted())–\(card.them.formatted())")
                        .font(CampaignStyle.title(index == 2 ? 18 : 26))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(card.you > card.them ? "YOU" : card.them > card.you ? result.boss.shortName.uppercased() : "EVEN")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(card.you > card.them ? Theme.you : Theme.ink)
                }
                .foregroundStyle(Theme.ink)
                .environment(\.colorScheme, .light)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(Color(hex: 0xF4F1E8), in: RoundedRectangle(cornerRadius: 10))
                .rotation3DEffect(.degrees(shown ? 0 : 90), axis: (x: 0, y: 1, z: 0))
                .opacity(shown ? 1 : 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(result.judges.enumerated().map { "Judge \($0.offset + 1): \($0.element.you) to \($0.element.them)" }.joined(separator: ". "))
        .accessibilityIdentifier("campaign.end.judges")
    }
}

struct CampaignFightEnd: View {
    let model: CampaignModel
    let result: CampaignResult

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || CampaignModel.assumesReduceMotion }
    @State private var beat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    CampaignLabel("\(result.boss.bout.components(separatedBy: " · ").first ?? "") · THE SCORECARDS")
                    Spacer()
                    CampaignSkip { beat >= 7 ? model.finishResult() : skip() }
                }
                CampaignJudges(result: result, beat: beat, first: 1)
                VStack(spacing: 6) {
                    Text(result.decision).font(CampaignStyle.title(34))
                    Text(totals)
                        .font(CampaignStyle.title(22))
                        .foregroundStyle(Color(hex: 0xFFD27A))
                }
                .frame(maxWidth: .infinity)
                .shown(beat >= 4)
                VStack(spacing: 6) {
                    Text(result.won ? "YOU WIN" : "\(result.boss.shortName.uppercased()) WINS")
                        .font(.score(size: 56))
                        .foregroundStyle(result.won ? Theme.youFill : .white)
                    Text(result.won ? "New rank · \(result.boss.newRank.text)" : "Rematch week starts tomorrow")
                        .font(.headline)
                        .accessibilityIdentifier("campaign.end.rank")
                }
                .frame(maxWidth: .infinity)
                .shown(beat >= 5)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("campaign.end.result")
                if beat >= 6 {
                    CampaignChat(lines: model.resultLines(result))
                        .transition(.opacity)
                }
                CampaignPrimary(title: "Continue", id: "campaign.end.continue") { model.finishResult() }
                    .shown(beat >= 7)
            }
            .padding(20)
        }
        .campaignStage(result.boss.tint)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campaign.end")
        .task {
            await campaignBeats([0.3, 0.9, 1.5, 2.2, 2.9, 3.4, 4.0], reduceMotion: reduceMotion, cue: "end.\(model.state?.results.count ?? 0)") { next in
                beat = next
                if (1...3).contains(next) { Sounds.play(.stamp) }
                if next == 5 { Sounds.play(result.won ? .cheer : .final) }
            }
        }
    }

    private var totals: String {
        let points = "\(result.you.formatted()) – \(result.them.formatted())"
        return result.bonus > 0 ? "\(points) with bonuses" : points
    }

    private func skip() { withAnimation(Motion.fade) { beat = 7 } }
}

struct CampaignTitleNight: View {
    let model: CampaignModel
    let result: CampaignResult

    static let gregLine = "And it is not fair. This is ridiculous."

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || CampaignModel.assumesReduceMotion }
    @State private var beat = 0
    @State private var glows = false

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hex: 0x3A2A08), CampaignStyle.stage], center: UnitPoint(x: 0.5, y: 0.3), startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        CampaignLabel("WEEK \(model.state?.results.count ?? 3) · HFC TITLE · THE SCORECARDS", color: CampaignStyle.paleGold)
                        Spacer()
                        CampaignSkip { beat >= 11 ? model.finishResult() : skip() }
                    }
                    if beat < 5 {
                        CampaignJudges(result: result, beat: beat, first: 1)
                        Text(result.decision).font(CampaignStyle.title(34)).shown(beat >= 4)
                        Text("\(result.you.formatted()) – \(result.them.formatted())\(result.bonus > 0 ? " with bonuses" : "")")
                            .font(CampaignStyle.title(22))
                            .foregroundStyle(Color(hex: 0xFFD27A))
                            .shown(beat >= 4)
                    } else {
                        Text("And new…")
                            .font(CampaignStyle.title(56))
                            .foregroundStyle(CampaignStyle.paleGold)
                            .transition(.opacity)
                        CampaignBelt()
                            .frame(maxHeight: 200)
                            .shadow(color: CampaignStyle.gold.opacity(glows ? 0.9 : 0), radius: 30)
                            .offset(y: beat >= 6 ? 0 : -500)
                            .accessibilityIdentifier("campaign.title.belt")
                        Text("HFC champion").font(CampaignStyle.title(40)).shown(beat >= 7)
                        CampaignLabel("\(model.state?.fighterName.uppercased() ?? "") · \(model.state?.wins ?? 3)–\(model.state?.losses ?? 0)", color: .white)
                            .shown(beat >= 8)
                        CampaignBubble(speaker: .greg, text: Self.gregLine)
                            .shown(beat >= 9)
                        HStack(spacing: 12) {
                            CompetitionMedal(art: .badge(.hfcChampion), isEarned: true, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Badge earned").font(.headline)
                                Text("HFC Champion").font(.footnote).foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                        .environment(\.colorScheme, .light)
                        .shown(beat >= 10)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("campaign.title.badge")
                        CampaignPrimary(title: "Continue", color: CampaignStyle.paleGold, id: "campaign.end.continue") { model.finishResult() }
                            .shown(beat >= 11)
                    }
                }
                .padding(20)
            }
        }
        .campaignStage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campaign.title")
        .task {
            await campaignBeats(
                [0.3, 0.9, 1.5, 2.3, 4.6, 5.5, 6.4, 6.9, 7.6, 8.6, 9.3],
                reduceMotion: reduceMotion,
                cue: "title"
            ) { next in
                beat = next
                if (1...3).contains(next) { Sounds.play(.stamp) }
                if next == 6 {
                    Sounds.play(.slam)
                    Sounds.play(.crowd, in: 0.2)
                    guard !reduceMotion else { return }
                    withAnimation(.easeOut(duration: 0.4)) { glows = true }
                    withAnimation(.easeIn(duration: 0.9).delay(0.6)) { glows = false }
                }
            }
        }
    }

    private func skip() { withAnimation(Motion.fade) { beat = 11 } }
}
