import SwiftUI

struct CompetitionBeltArt: View {
    var glints = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glint = 0

    var body: some View {
        belt
            .overlay {
                if glints, !reduceMotion {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.black, Color(white: 0.45), .black],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: proxy.size.width * 0.16, height: proxy.size.height * 1.4)
                        .rotationEffect(.degrees(12))
                        .phaseAnimator([-0.2, 1.2], trigger: glint) { streak, position in
                            streak.position(
                                x: proxy.size.width * position, y: proxy.size.height / 2
                            )
                        } animation: { position in
                            position > 0 ? .easeInOut(duration: 1.1) : nil
                        }
                    }
                    .mask { belt }
                    .blendMode(.colorDodge)
                }
            }
            .task(id: glints) {
                guard glints, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
                glint += 1
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var belt: some View {
        Image(decorative: "BeltHero")
            .interpolation(.high)
            .resizable()
            .scaledToFit()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.16),
                        .init(color: .black, location: 0.84),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
    }
}

struct CompetitionBeltCard: View {
    let title: String
    var detail: String? = nil
    var defenses = 0
    var isHeld = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(2.5, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        CompetitionBeltArt(glints: isHeld)
                            .frame(width: proxy.size.width * 1.16)
                            .position(x: proxy.size.width / 2, y: proxy.size.height * 0.56)
                            .saturation(isHeld ? 1 : 0)
                            .opacity(isHeld ? 1 : 0.42)
                    }
                }
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    if let detail {
                        DotText(detail)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if defenses > 0 {
                    if !isStacked { Spacer(minLength: 0) }
                    VStack(alignment: isStacked ? .leading : .trailing, spacing: 6) {
                        if !isStacked { CompetitionDefensePips(count: defenses, color: Theme.youFill) }
                        Text(competitionDefensesText(defenses))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stage(light: isHeld ? UnitPoint(x: 0.5, y: 0.3) : nil)
    }
}

struct CompetitionBeltStandingCard: View {
    let belt: CompetitionBelt
    let name: String
    let weeks: [LocalCompetitionPresentation]
    let now: Date

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let title = competitionBeltTitle(belt, name: name)
        let reign = belt.holder == nil ? nil : belt.current
        let since = reign.flatMap {
            competitionBeltSinceText($0, weeks: weeks, now: now, locale: locale, timeZone: timeZone)
        }
        let defenses = reign?.defenses ?? 0
        CompetitionBeltCard(
            title: title, detail: since, defenses: defenses, isHeld: belt.holder != nil
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [title, since, defenses > 0 ? competitionDefensesText(defenses) : nil]
                .compactMap { $0 }
                .joined(separator: ", ")
        )
    }
}

struct CompetitionBeltMark: View {
    @ScaledMetric(relativeTo: .headline) private var width: CGFloat = 27

    var body: some View {
        BeltPlate()
            .frame(width: width)
    }
}

struct CompetitionDefensePips: View {
    let count: Int
    var lit: Int? = nil
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<min(count, 12), id: \.self) { index in
                SlantedBar()
                    .fill(index < lit ?? count ? color : Theme.track)
                    .frame(width: 7, height: 18)
            }
        }
        .accessibilityHidden(true)
    }
}
