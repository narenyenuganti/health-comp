import AVFoundation
import Combine
import CompetitionCore
import SwiftUI

enum CoachCharactersBeta {
    static let enabledKey = "healthcomp.coachCharactersBeta.enabled"
}

struct PracticeCharacter: Identifiable, Equatable {
    struct Coach: Equatable {
        let key: String
        let name: String
        let signature: String
        let voiceFile: String

        static let mike = Self(key: "mike", name: "Mr Mike", signature: "AAAAAHHHH!!!", voiceFile: "mike_scream")
        static let jeff = Self(key: "jeff", name: "Jeff Nippahd",
                               signature: "I'm tempted to say S tier, but I'll go with A tier.",
                               voiceFile: "jeff_s_tier")
        static let greg = Self(key: "greg", name: "Coach Greg",
                               signature: "Just go harder. Stop it. Harder, more effort, more intensity, go freaking harder.",
                               voiceFile: "greg_player_leading_1")
    }

    let id: OpponentDifficulty
    let tagline: String
    let bars: [CGFloat]
    let tint: Color
    let coach: Coach?

    static func roster(coaches: Bool) -> [Self] {
        [
            .init(id: .chill, tagline: "A little under your usual. Starts slow.", bars: [8, 9, 10, 11, 12, 13, 14],
                  tint: Color(hex: 0x64BBE7), coach: coaches ? .mike : nil),
            .init(id: .pacer, tagline: "Your usual week, steady every day.", bars: [18, 19, 18, 19, 18, 19, 18],
                  tint: Color(hex: 0xB1A0FF), coach: coaches ? .jeff : nil),
            .init(id: .erratic, tagline: "Huge days and off days. Hard to read.", bars: [26, 6, 24, 10, 28, 5, 20],
                  tint: Color(hex: 0x91D7A1), coach: nil),
            .init(id: .beast, tagline: "Well above your usual, every day.", bars: [24, 25, 26, 26, 27, 28, 28],
                  tint: Color(hex: 0xFF8394), coach: coaches ? .greg : nil),
        ]
    }

    var name: String { coach?.name ?? id.rawValue.capitalized }

    var portrait: UIImage? {
        guard let coach else { return nil }
        return UIImage(named: "Characters/avatar_\(coach.key).jpg", in: .main, compatibleWith: nil)
    }

    static func clipURL(_ file: String) -> URL? {
        let stem = file.hasSuffix(".mp4") ? String(file.dropLast(4)) : file
        return Bundle.main.url(forResource: stem, withExtension: "mp4", subdirectory: "Characters")
    }
}

struct PracticeLine {
    let text: String
    let url: URL
}

enum PracticeStanding: String {
    case leading = "player_leading"
    case close
    case behind = "player_behind"

    init(userPoints: Double, opponentPoints: Double) {
        let margin = userPoints - opponentPoints
        if abs(margin) <= max(50, max(userPoints, opponentPoints) / 20) {
            self = .close
        } else {
            self = margin > 0 ? .leading : .behind
        }
    }
}

extension LocalCompetitionPresentation {
    var practiceCharacter: PracticeCharacter? {
        isPractice ? PracticeCharacter.roster(coaches: true).first { $0.coach?.name == opponentDisplayName } : nil
    }

    var dailyPracticeLine: PracticeLine? {
        guard let coach = practiceCharacter?.coach else { return nil }
        let standing = PracticeStanding(userPoints: userPoints, opponentPoints: opponentPoints)
        return PracticeClip.line(for: coach, standing: standing, dayIndex: practiceDayIndex)
    }

    var practiceDayIndex: Int { max(0, (currentDayOrdinal ?? 7) - 1) }

    var resultPracticeLine: PracticeLine? {
        guard let coach = practiceCharacter?.coach else { return nil }
        let standing: PracticeStanding = switch competitionResultOutcome(self) {
        case .win: .leading
        case .loss: .behind
        case .tie: .close
        }
        return PracticeClip.line(for: coach, standing: standing, dayIndex: 3)
    }
}

struct PracticeClip: Decodable {
    let id: String
    let file: String
    let line: String
    let real: Bool?

    private static let bundled: [Self] = {
        guard let url = Bundle.main.url(forResource: "clips", withExtension: "json", subdirectory: "Characters"),
              let data = try? Data(contentsOf: url),
              let clips = try? JSONDecoder().decode([PracticeClip].self, from: data) else { return [] }
        return clips.filter { $0.real != false && PracticeCharacter.clipURL($0.file) != nil }.sorted { $0.id < $1.id }
    }()

    static func line(for coach: PracticeCharacter.Coach, standing: PracticeStanding, dayIndex: Int) -> PracticeLine? {
        let pool = bundled.filter { $0.id.hasPrefix("\(coach.key).\(standing.rawValue).") }
        guard !pool.isEmpty else { return nil }
        let clip = pool[dayIndex % pool.count]
        guard let url = PracticeCharacter.clipURL(clip.file) else { return nil }
        return PracticeLine(text: clip.line, url: url)
    }
}

struct PracticePortrait: View {
    let character: PracticeCharacter

    var body: some View {
        GeometryReader { proxy in
            if let photo = character.portrait {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                let side = min(proxy.size.width, proxy.size.height)
                ZStack {
                    character.tint
                    SlantedBar()
                        .fill(.white.opacity(0.17))
                        .frame(width: proxy.size.width * 0.52)
                    PracticePaceBars(heights: character.bars)
                        .fill(.black.opacity(0.84))
                        .frame(width: side * 0.77, height: side * 0.69)
                }
                .clipped()
            }
        }
        .accessibilityHidden(true)
    }
}

struct PracticePaceBars: Shape {
    let heights: [CGFloat]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let slant = min(rect.width * 0.12, rect.height * 0.2)
        let step = (rect.width - slant) / CGFloat(heights.count)
        for (index, value) in heights.enumerated() {
            let x = rect.minX + CGFloat(index) * step
            let top = rect.maxY - rect.height * value / 28
            let shift = slant * value / 28
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + shift, y: top))
            path.addLine(to: CGPoint(x: x + shift + step * 0.78, y: top))
            path.addLine(to: CGPoint(x: x + step * 0.78, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

struct PracticeVoiceHistory: RawRepresentable {
    static let storageKey = "healthcomp.practiceVoiceNotesHeard"
    var keys: Set<String> = []

    init() {}

    init?(rawValue: String) {
        guard let keys = try? JSONDecoder().decode(Set<String>.self, from: Data(rawValue.utf8)) else { return nil }
        self.keys = keys
    }

    var rawValue: String {
        guard let data = try? JSONEncoder().encode(keys.sorted()) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}

struct PracticeVoiceBubble: View {
    let line: String
    let url: URL
    let heardKey: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PracticeVoiceHistory.storageKey) private var history = PracticeVoiceHistory()
    @State private var player: AVPlayer?
    @State private var playbackStarted: AnyCancellable?

    private var isNew: Bool { !history.keys.contains(heardKey) }

    var body: some View {
        Button {
            if player != nil {
                stop()
            } else {
                try? AVAudioSession.sharedInstance().setCategory(.ambient)
                let next = AVPlayer(url: url)
                next.isMuted = Sounds.isMuted
                next.volume = Sounds.level(.versus) ?? 0
                player = next
                if isNew {
                    playbackStarted = next.publisher(for: \.timeControlStatus)
                        .first { $0 == .playing }
                        .receive(on: DispatchQueue.main)
                        .sink { _ in history.keys.insert(heardKey) }
                }
                next.play()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: player == nil ? "play.fill" : "stop.fill")
                    .font(.caption.weight(.bold))
                Text("Voice note")
                    .font(.themeLabel)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "waveform")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isNew ? Theme.you : Theme.secondary)
                    .symbolEffect(.pulse, options: .repeating.speed(0.5), isActive: isNew && !reduceMotion)
                    .overlay(alignment: .trailing) {
                        if isNew {
                            Circle().fill(Theme.you).frame(width: 4, height: 4).offset(x: 8)
                        }
                    }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isNew ? Theme.youFill.opacity(0.16) : Theme.control, in: Capsule())
            .moving(Motion.fade, value: isNew)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompetitionPressButtonStyle())
        .accessibilityLabel(line)
        .accessibilityHint(player == nil ? "Play clip" : "Stop clip")
#if DEBUG
        .accessibilityValue(url.deletingPathExtension().lastPathComponent)
#else
        .accessibilityValue(isNew ? "New" : "")
#endif
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)
            .merge(with: NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime))) { notice in
            if let item = notice.object as? AVPlayerItem, item === player?.currentItem { stop() }
        }
        .onChange(of: url) { stop() }
        .onChange(of: heardKey) { stop() }
        .onDisappear { stop() }
    }

    private func stop() {
        playbackStarted = nil
        player?.pause()
        player = nil
    }
}
