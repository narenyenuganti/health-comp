import AVFoundation
import CompetitionCore
import SwiftUI

enum CampaignStyle {
    static let stage = Color(hex: 0x0E0F12)
    static let gold = Color(hex: 0xD9A531)
    static let paleGold = Color(hex: 0xF4C95D)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy).width(.condensed) }
}

struct CampaignAvatar: View {
    let speaker: CampaignSpeaker
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let photo = speaker.avatar {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Text(speaker.initials)
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(speaker.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

struct CampaignBelt: View {
    var body: some View {
        if let belt = CampaignMedia.belt {
            Image(uiImage: belt).resizable().scaledToFit()
                .accessibilityLabel("The HFC title belt")
        } else {
            CompetitionMedal(art: .badge(.hfcChampion), isEarned: true, size: 180)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("The HFC title belt")
        }
    }
}

struct CampaignBubble: View {
    let speaker: CampaignSpeaker
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CampaignAvatar(speaker: speaker, size: 34)
            if let clip = CampaignClip.voice(text) {
                CampaignVoiceBubble(speaker: speaker, text: text, clip: clip)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(speaker.name).font(.footnote.weight(.bold))
                    Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.panel, in: UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 14))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct CampaignVoiceBubble: View {
    let speaker: CampaignSpeaker
    let text: String
    let clip: CampaignClip

    private var voice: CampaignVoice { .shared }

    var body: some View {
        let isPlaying = voice.playing == clip.id
        Button { voice.toggle(clip) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(speaker.name).font(.footnote.weight(.bold))
                    Spacer(minLength: 8)
                    CampaignVoiceGlyph(isPlaying: isPlaying, progress: isPlaying ? voice.progress : 0)
                }
                Text("“\(text)”").font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Text("Tap to hear it · real clip").font(.caption).foregroundStyle(Theme.secondary)
            }
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 14))
            .overlay(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 14).stroke(Theme.youFill, lineWidth: 1.5))
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityLabel("\(speaker.name): \(text)")
        .accessibilityHint(isPlaying ? "Stops the clip" : "Plays the real clip")
        .accessibilityIdentifier("campaign.voice.\(clip.id)")
    }
}

private struct CampaignVoiceGlyph: View {
    let isPlaying: Bool
    let progress: Double

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || CampaignModel.assumesReduceMotion }
    @State private var pulses = false

    var body: some View {
        ZStack {
            if !isPlaying {
                Circle()
                    .stroke(CampaignStyle.gold.opacity(0.6), lineWidth: 2)
                    .scaleEffect(pulses && !reduceMotion ? 1.45 : 1)
                    .opacity(pulses && !reduceMotion ? 0 : 1)
            }
            Circle().fill(CampaignStyle.gold)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(1.5)
            if isPlaying {
                TimelineView(.animation(paused: reduceMotion)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    HStack(spacing: 1.5) {
                        ForEach(0..<5, id: \.self) { index in
                            Capsule()
                                .fill(Color(hex: 0x1B1200))
                                .frame(width: 2, height: reduceMotion ? 8 : CGFloat(5 + 7 * abs(sin(t * 7 + Double(index) * 0.9))))
                        }
                    }
                }
            } else {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1B1200))
                    .offset(x: 1)
            }
        }
        .frame(width: 30, height: 30)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulses = true }
        }
        .accessibilityHidden(true)
    }
}

struct CampaignChat: View {
    let lines: [CampaignLine]
    var movesInMinutes = false
    var pick: (CampaignReply) -> Void = { _ in }
    var finished: () -> Void = {}

    private struct Entry: Identifiable, Equatable {
        enum Kind: Equatable { case speaker(CampaignSpeaker), you, note }
        let id: Int
        let kind: Kind
        let text: String
    }

    @State private var entries: [Entry] = []
    @State private var index = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(entries) { entry in
                switch entry.kind {
                case let .speaker(speaker):
                    CampaignBubble(speaker: speaker, text: entry.text)
                case .you:
                    Text(entry.text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onYouFill)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Theme.youFill, in: UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 4, topTrailingRadius: 14))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                case .note:
                    Text(entry.text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onYouFill)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.youFill, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("campaign.bonus.note")
                }
            }
            if index < lines.count {
                ForEach(Array(lines[index].replies.enumerated()), id: \.offset) { number, reply in
                    Button { answer(reply) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("“\(reply.text)”").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            if let bonus = reply.bonus {
                                Text(bonus.detail(movesInMinutes: movesInMinutes)).font(.caption).foregroundStyle(Theme.secondary)
                            } else if reply.picks {
                                Text("No bonus today").font(.caption).foregroundStyle(Theme.secondary)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.outline))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(CompetitionPressButtonStyle())
                    .accessibilityIdentifier("campaign.reply.\(number)")
                }
            }
        }
        .animation(Motion.fade, value: entries)
        .onAppear {
            guard entries.isEmpty else { return }
            show(from: 0)
        }
    }

    private func show(from start: Int) {
        index = start
        while index < lines.count {
            let line = lines[index]
            entries.append(Entry(id: entries.count, kind: .speaker(line.speaker), text: line.text))
            if !line.replies.isEmpty { return }
            index += 1
        }
        finished()
    }

    private func answer(_ reply: CampaignReply) {
        guard index < lines.count else { return }
        entries.append(Entry(id: entries.count, kind: .you, text: reply.text))
        entries.append(Entry(id: entries.count, kind: .speaker(lines[index].speaker), text: reply.answer))
        if reply.picks {
            let note = reply.bonus.map { bonus in
                bonus.kind == .allRings
                    ? "Today’s bonus: all three rings · +\(bonus.points)"
                    : "Today’s bonus: \(bonus.kind.title) \(bonus.targetText(movesInMinutes: movesInMinutes)) · +\(bonus.points)"
            } ?? "No bonus today. Normal scoring as always."
            entries.append(Entry(id: entries.count, kind: .note, text: note))
            pick(reply)
        }
        show(from: index + 1)
    }
}

struct CampaignStamp: View {
    let text: String
    var color = Color(hex: 0xFFD27A)
    let shown: Bool

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || CampaignModel.assumesReduceMotion }

    var body: some View {
        Text(text)
            .font(CampaignStyle.title(30))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color, lineWidth: 3))
            .rotationEffect(.degrees(-8))
            .scaleEffect(shown || reduceMotion ? 1 : 2.2)
            .opacity(shown ? 1 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.55), value: shown)
    }
}

@MainActor
func campaignBeats(_ times: [Double], reduceMotion: Bool, cue: String, set: @escaping (Int) -> Void) async {
#if DEBUG
    CampaignModel.cue(cue)
#endif
    guard !reduceMotion else {
        set(times.count)
        return
    }
    let start = Date.now
    for (index, time) in times.enumerated() {
        try? await Task.sleep(for: .seconds(max(time - Date.now.timeIntervalSince(start), 0)))
        guard !Task.isCancelled else { return }
        withAnimation(.snappy(duration: 0.4)) { set(index + 1) }
    }
}

struct CampaignSheetRow: View {
    let model: CampaignModel
    let open: () -> Void

    var body: some View {
        let unlocked = model.isUnlocked
        Button(action: open) {
            HStack(spacing: 12) {
                CompetitionMedal(art: .badge(.hfcChampion), isEarned: unlocked, size: 30)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Title Shot")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text(unlocked ? "Three HFC fights against bot bosses" : "Finish 3 matches to unlock · \(model.unlockProgress) of 3")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if unlocked {
                    if model.state == nil {
                        Text("New")
                            .themeLabel()
                            .foregroundStyle(Theme.onYouFill)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Theme.youFill, in: RoundedRectangle(cornerRadius: 6))
                    }
                    DisclosureChevron()
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionRowButtonStyle())
        .disabled(!unlocked)
        .opacity(unlocked ? 1 : 0.55)
        .accessibilityIdentifier("campaign.sheet.row")
    }
}

struct CampaignLiveRow: View {
    let model: CampaignModel

    var body: some View {
        if let state = model.state, let boss = model.boss {
            Button { model.isPresented = true } label: {
                HStack(spacing: 12) {
                    CampaignAvatar(speaker: CampaignSpeaker(boss), size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title(state, boss))
                            .font(.headline.width(.condensed))
                            .foregroundStyle(Theme.ink)
                        Text(subtitle(state, boss))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let lead {
                        Text(lead)
                            .font(.score(size: 26))
                            .foregroundStyle(lead.hasPrefix("+") ? Theme.you : Theme.ink)
                    }
                    DisclosureChevron()
                }
                .padding(16)
                .themePanel()
                .contentShape(Rectangle())
            }
            .buttonStyle(CompetitionPressButtonStyle())
            .accessibilityIdentifier("campaign.home.live")
        }
    }

    private func title(_ state: CampaignState, _ boss: CampaignBoss) -> String {
        if case .rest = state.phase { return "Rest days · \(model.restLeft) left" }
        return "Fight \(boss.rawValue) · \(boss.name)"
    }

    private func subtitle(_ state: CampaignState, _ boss: CampaignBoss) -> String {
        if case .rest = state.phase { return "Title Shot · Next: \(boss.name)" }
        let day = model.dayOrdinal
        return day < 1 ? "Title Shot · Starts tomorrow" : "Title Shot · Day \(min(day, 7)) of 7"
    }

    private var lead: String? {
        guard let score = model.score(), model.dayOrdinal >= 1 else { return nil }
        let lead = score.youTotal - score.bossTotal
        return lead == 0 ? "Level" : lead > 0 ? "+\(lead.formatted())" : "−\((-lead).formatted())"
    }
}

struct CampaignProfileRecord: View {
    let model: CampaignModel

    var body: some View {
        let title = CampaignTitle.stored
        if model.state != nil || title != nil {
            let state = model.state
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("TITLE SHOT")
                    .padding(.horizontal, 4)
                HStack(spacing: 14) {
                    CompetitionMedal(art: .badge(.hfcChampion), isEarned: title != nil, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title != nil ? CampaignRank.champion.text : (state?.rank ?? .unranked).text)
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        Text(record(state, title))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .themePanel()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("campaign.profile.record")
        }
    }

    private func record(_ state: CampaignState?, _ title: CampaignTitle?) -> String {
        let badge = title != nil ? "HFC Champion badge" : "Badge: Win the HFC title"
        guard let state else { return "\(title?.record ?? "0–0") · \(badge)" }
        return "\(state.wins)–\(state.losses) · \(badge)"
    }
}

struct CampaignView: View {
    let model: CampaignModel

    @Environment(\.dismiss) private var dismiss
    @State private var confirmsLeave = false

    var body: some View {
        NavigationStack {
            content
                .id(model.stage)
                .transition(.opacity)
        }
        .animation(Motion.fade, value: model.stage)
        .tint(Theme.ink)
        .confirmationDialog("Leave Title Shot?", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("Leave Title Shot", role: .destructive) {
                model.leave()
                dismiss()
            }
            Button("Keep Fighting", role: .cancel) {}
        } message: {
            Text("Your fights and record are deleted. A badge you earned stays.")
        }
        .task {
            if model.state == nil { await model.loadBaseline() }
            await model.refresh()
        }
        .onDisappear { CampaignVoice.shared.stop() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.stage {
        case .intro:
            CampaignIntro(model: model, close: { dismiss() })
        case .faceOff:
            CampaignFaceOff(model: model)
        case .daily:
            CampaignDailyOpenView(model: model)
        case .fightEnd:
            if let result = model.pendingResult {
                if result.won, result.boss == .greg {
                    CampaignTitleNight(model: model, result: result)
                } else {
                    CampaignFightEnd(model: model, result: result)
                }
            }
        case .match:
            CampaignMatch(model: model).campaignChrome(menu: menu) { dismiss() }
        case .rest:
            CampaignRest(model: model).campaignChrome(menu: menu) { dismiss() }
        case .champion:
            CampaignChampion(model: model) { dismiss() }.campaignChrome(menu: menu) { dismiss() }
        }
    }

    private var menu: CampaignMenu {
        CampaignMenu(model: model) { confirmsLeave = true }
    }
}

private extension View {
    func campaignChrome(menu: CampaignMenu, close: @escaping () -> Void) -> some View {
        navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: close).accessibilityIdentifier("campaign.close")
                }
                ToolbarItem(placement: .primaryAction) { menu }
            }
    }
}

private struct CampaignMenu: View {
    let model: CampaignModel
    let leave: () -> Void

    var body: some View {
        Menu {
            if case .rest? = model.state?.phase {
                Button("Skip Rest Days, Fight Now", systemImage: "forward.fill") { model.skipRest() }
            }
#if DEBUG
            if model.isSeeded {
                Button("Next Day (Test Lab)", systemImage: "calendar.badge.plus") { model.advanceDay() }
            }
#endif
            Button("Leave Title Shot", systemImage: "xmark.circle", role: .destructive, action: leave)
        } label: {
            CompetitionMoreLabel()
        }
        .accessibilityIdentifier("campaign.more")
    }
}

private struct CampaignScreen<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.ground)
    }
}

private struct CampaignMatch: View {
    let model: CampaignModel

    @State private var line: CampaignLine?

    var body: some View {
        if let state = model.state, case let .fight(boss, attempt) = state.phase, let score = model.score() {
            let ordinal = model.dayOrdinal
            let lead = score.youTotal - score.bossTotal
            CampaignScreen {
                VStack(spacing: 2) {
                    Text("TITLE SHOT · FIGHT \(boss.rawValue)\(attempt > 1 ? " · REMATCH" : "")")
                        .themeLabel()
                        .foregroundStyle(boss.tint)
                    Text(ordinal < 1 ? "STARTS TOMORROW" : "DAY \(min(ordinal, 7)) OF 7")
                        .themeLabel()
                        .foregroundStyle(Theme.secondary)
                        .accessibilityIdentifier("campaign.match.day")
                }
                .frame(maxWidth: .infinity)
                HStack(alignment: .lastTextBaseline) {
                    side(state.fighterName, score.youTotal, Theme.you, Theme.ink, .leading)
                    Spacer()
                    Text(lead == 0 ? "Level" : lead > 0 ? "+\(lead.formatted()) ahead" : "\((-lead).formatted()) behind")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    side(boss.name, score.bossTotal, boss.tint, Theme.secondary, .trailing)
                }
                CampaignMeter(you: score.youTotal, them: score.bossTotal, tint: boss.tint)
                    .frame(height: 10)
                if score.bonusTotal > 0 {
                    Text("Includes +\(score.bonusTotal) in bonuses")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                if ordinal >= 1, ordinal <= 7 {
                    bonusCard
                    if let today = model.todayDay {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Today · \(today.points.formatted()) points").font(.subheadline.weight(.semibold))
                            ring("Move", today.move, Theme.move)
                            ring("Exercise", today.exercise, Theme.exercise)
                            ring("Stand", today.stand, Theme.stand)
                        }
                        .padding(16)
                        .themePanel(cornerRadius: 16)
                    }
                    SectionLabel("RINGSIDE")
                    if let line {
                        CampaignChat(lines: [line], movesInMinutes: model.movesInMinutes)
                            .id(line.text)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("campaign.match")
            .task(id: score) {
                if let event = model.ringside() {
                    line = event
                } else if line == nil {
                    line = model.morningLine()
                }
            }
        }
    }

    @ViewBuilder
    private var bonusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("TODAY’S BONUS")
            if let bonus = model.todayPick {
                let progress = bonus.progress(model.todayDay) ?? 0
                Text(bonus.detail(movesInMinutes: model.movesInMinutes))
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text(bonus.progressText(model.todayDay, movesInMinutes: model.movesInMinutes))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                GeometryReader { proxy in
                    Capsule().fill(Theme.track)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Theme.youFill)
                                .frame(width: proxy.size.width * CGFloat(min(progress / max(bonus.target, 1), 1)))
                        }
                }
                .frame(height: 8)
                Text("Counts once the day ends. Under 30% of your average is a rest day: no bonus, no penalty.")
                    .font(.caption)
                    .foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("No bonus today. Normal scoring as always.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.youFill, lineWidth: model.todayPick == nil ? 0 : 1.5))
        .themePanel(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("campaign.match.bonus")
    }

    private func side(_ name: String, _ points: Int, _ nameColor: Color, _ color: Color, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(nameColor).lineLimit(1)
            Text(points.formatted()).font(.score(size: 52)).foregroundStyle(color)
                .scoreRoll(Double(points), id: name)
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
}

struct CampaignMeter: View {
    let you: Int
    let them: Int
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let total = max(you + them, 1)
            let share = you + them == 0 ? 0.5 : CGFloat(you) / CGFloat(total)
            HStack(spacing: 2) {
                Rectangle().fill(Theme.youFill).frame(width: max(proxy.size.width - 2, 0) * share)
                Rectangle().fill(tint)
            }
            .clipShape(Capsule())
        }
        .accessibilityHidden(true)
    }
}

private struct CampaignRest: View {
    let model: CampaignModel

    var body: some View {
        if let state = model.state, case let .rest(next) = state.phase {
            CampaignScreen {
                VStack(alignment: .leading, spacing: 4) {
                    Text("REST DAYS · \(model.restLeft) LEFT")
                        .themeLabel()
                        .foregroundStyle(Theme.secondary)
                    Text("Rest days")
                        .font(CampaignStyle.title(40))
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                HStack(spacing: 14) {
                    CampaignAvatar(speaker: CampaignSpeaker(next), size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next · Fight \(next.rawValue)").font(.caption).foregroundStyle(Theme.secondary)
                        Text(next.name).font(.title3.weight(.heavy).width(.condensed)).foregroundStyle(Theme.ink)
                        Text("You’re \(state.rank.text) · \(state.wins)–\(state.losses)").font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .themePanel(cornerRadius: 16)
                .accessibilityElement(children: .combine)
                SectionLabel("THE WEEK AHEAD")
                CampaignChat(lines: model.restLines())
                    .id(model.today)
                Text("Rest days are optional. Skip them from the ••• menu and fight now.")
                    .font(.caption)
                    .foregroundStyle(Theme.tertiary)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("campaign.rest")
        }
    }
}

private struct CampaignChampion: View {
    let model: CampaignModel
    let home: () -> Void

    var body: some View {
        if let state = model.state {
            CampaignScreen {
                VStack(spacing: 12) {
                    CampaignBelt().frame(maxHeight: 180)
                    Text("HFC champion")
                        .font(CampaignStyle.title(44))
                        .foregroundStyle(.white)
                    Text("\(state.fighterName) · \(state.wins)–\(state.losses)")
                        .themeLabel()
                        .foregroundStyle(CampaignStyle.paleGold)
                }
                .frame(maxWidth: .infinity)
                .padding(22)
                .background(RadialGradient(colors: [Color(hex: 0x3A2A08), CampaignStyle.stage], center: .top, startRadius: 10, endRadius: 360), in: RoundedRectangle(cornerRadius: 20))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("campaign.champion")
                CampaignChat(lines: [model.championLine()].compactMap { $0 })
                ShareLink(item: "I won the HFC title in HealthComp’s Title Shot. Record \(state.wins)–\(state.losses).") {
                    Text("Share")
                        .font(.headline.width(.condensed))
                        .foregroundStyle(Theme.onYouFill)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Theme.youFill, in: RoundedRectangle(cornerRadius: 14))
                }
                Button("Back to Home", action: home)
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityIdentifier("campaign.champion.home")
            }
        }
    }
}

struct CampaignVideo: UIViewRepresentable {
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
