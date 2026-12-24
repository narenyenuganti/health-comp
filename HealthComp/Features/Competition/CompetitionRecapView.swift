import CompetitionCore
import LinkPresentation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CompetitionRecapHighlight: Equatable {
    let title: String
    let value: String
    let accessibilityValue: String
}

enum CompetitionRecapBelt: Equatable {
    case youTook, theyTook, youDefended(defenses: Int), theyDefended(defenses: Int)

    var isYours: Bool {
        switch self {
        case .youTook, .youDefended: true
        case .theyTook, .theyDefended: false
        }
    }
}

struct CompetitionRecap: Equatable {
    let weekText: String?
    let headline: String
    let opponentLabel: String
    let userPointsText: String
    let opponentPointsText: String
    let marginText: String?
    let marginIsYours: Bool
    let daysText: String?
    let days: [LocalCompetitionDayPresentation]
    let highlights: [CompetitionRecapHighlight]
    let belt: CompetitionRecapBelt?
    let beltText: String?
    let line: CompetitionHeadline?
    let accessibilityText: String
}

func competitionRecapBelt(
    _ event: CompetitionBeltEvent?,
    outcome: CompetitionOutcome,
    isRetired: Bool
) -> CompetitionRecapBelt? {
    guard !isRetired, outcome != .tie, let event else { return nil }
    switch event {
    case .took(.you, _, _): return .youTook
    case .took(.them, _, _): return .theyTook
    case let .defended(.you, _, defenses): return .youDefended(defenses: defenses)
    case let .defended(.them, _, defenses): return .theyDefended(defenses: defenses)
    default: return nil
    }
}

func competitionRecapAllowsNameChoice(_ competition: LocalCompetitionPresentation) -> Bool {
    competition.opponentDisplayName != competitionFormerCompetitorName
}

func competitionRecapBeltText(_ belt: CompetitionRecapBelt, opponentName: String?) -> String {
    let they = opponentName ?? "They"
    return switch belt {
    case .youTook: "Took the belt"
    case .theyTook: "\(they) took the belt"
    case let .youDefended(defenses): competitionTitleDefenseText(defenses)
    case let .theyDefended(defenses):
        "\(opponentName.map { "\($0)’s" } ?? "Their") \(competitionTitleDefenseText(defenses))"
    }
}

func competitionRecapBeltRowText(_ belt: CompetitionRecapBelt, opponentName: String) -> String {
    switch belt {
    case .youTook, .theyTook: competitionRecapBeltText(belt, opponentName: opponentName)
    case .youDefended: "Kept the belt"
    case .theyDefended: "\(opponentName) kept the belt"
    }
}

func competitionRecap(
    _ competition: LocalCompetitionPresentation,
    belt: CompetitionRecapBelt?,
    hidesName: Bool,
    personalBest: String? = nil,
    locale: Locale = .current
) -> CompetitionRecap {
    let hidden = hidesName || !competitionRecapAllowsNameChoice(competition)
    let name: String? = hidden ? nil : competition.opponentDisplayName
    let label = name ?? "Them"
    let user = competition.userPoints
    let opponent = competition.opponentPoints
    let digits = competitionFinalFractionDigits(userPoints: user, opponentPoints: opponent)
    let outcome = competitionResultOutcome(competition)
    let headline = switch outcome {
    case .win: name.map { "Beat \($0)" } ?? "Match won"
    case .loss: "\(name ?? "They") won"
    case .tie: "All square"
    }

    var week: (first: CompetitionDay, last: CompetitionDay)?
    if let first = competition.days.first?.day, let last = competition.days.last?.day {
        week = (first, last)
    } else if let schedule = competition.acceptedConfiguration?.schedule,
              let window = try? schedule.calendar.sevenDayWindow(startingOn: schedule.startDay),
              let first = window.first, let last = window.last {
        week = (first, last)
    }
    let weekText = week.map {
        competitionWeekText($0.first, $0.last, includesYear: true, locale: locale)
    }

    let marginText = competitionMarginText(
        userPoints: user, opponentPoints: opponent, fractionDigits: digits, locale: locale
    )
    let daysText = competitionDaysSummaryText(competition.days)
    let highlights = competitionRecapHighlights(
        days: competition.days,
        userPoints: user,
        opponentPoints: opponent,
        outcome: outcome,
        fractionDigits: digits,
        locale: locale
    )
    let beltText = belt.map { competitionRecapBeltText($0, opponentName: name) }
    let line = competitionHeadline(
        belt: belt, personalBest: personalBest, days: competition.days, opponentName: name
    )

    func spoken(_ points: Double) -> String {
        competitionPointsAccessibilityText(points, fractionDigits: digits, locale: locale)
    }
    let summary = [marginText, daysText].compactMap { $0 }.joined(separator: ", ")
    let parts: [String?] = [
        headline,
        weekText?.replacingOccurrences(of: #"\s*–\s*"#, with: " to ", options: .regularExpression),
        "You \(spoken(user))",
        "\(label) \(spoken(opponent))",
        summary.isEmpty ? nil : summary,
    ]
    let accessibilityText = (
        parts.compactMap { $0 }
            + highlights.map { "\($0.title): \($0.accessibilityValue)" }
            + [line?.text].compactMap { $0 }
    ).joined(separator: ". ") + "."

    return CompetitionRecap(
        weekText: weekText,
        headline: headline,
        opponentLabel: label,
        userPointsText: competitionPointsText(user, fractionDigits: digits, locale: locale),
        opponentPointsText: competitionPointsText(opponent, fractionDigits: digits, locale: locale),
        marginText: marginText,
        marginIsYours: competitionDisplayedMargin(
            userPoints: user, opponentPoints: opponent, fractionDigits: digits
        ) > 0,
        daysText: daysText,
        days: competition.days,
        highlights: highlights,
        belt: belt,
        beltText: beltText,
        line: line,
        accessibilityText: accessibilityText
    )
}

func competitionRecapHighlights(
    days: [LocalCompetitionDayPresentation],
    userPoints: Double,
    opponentPoints: Double,
    outcome: CompetitionOutcome,
    fractionDigits: Int,
    locale: Locale = .current
) -> [CompetitionRecapHighlight] {
    var highlights: [CompetitionRecapHighlight] = []
    func points(_ value: Double) -> String { competitionPointsText(value, locale: locale) }
    func spoken(_ value: Double) -> String { competitionPointsAccessibilityText(value, locale: locale) }

    let margin = competitionDisplayedMargin(
        userPoints: userPoints, opponentPoints: opponentPoints, fractionDigits: fractionDigits
    )
    if outcome != .tie, margin != 0, abs(margin) < 0.01 * max(userPoints, opponentPoints) {
        highlights.append(CompetitionRecapHighlight(
            title: "Photo finish",
            value: "Decided by \(competitionPointsText(abs(margin), fractionDigits: fractionDigits, locale: locale))",
            accessibilityValue: "decided by \(competitionPointsAccessibilityText(abs(margin), fractionDigits: fractionDigits, locale: locale))"
        ))
    }

    let ordered = days.sorted { $0.ordinal < $1.ordinal }
    let sumUser = ordered.reduce(0.0) { $0 + ($1.ownerAcceptedPoints ?? 0) }
    let sumOpponent = ordered.reduce(0.0) { $0 + ($1.opponentRevealedPoints ?? 0) }
    if outcome == .win, !ordered.isEmpty,
       competitionDisplayedMargin(
           userPoints: sumUser, opponentPoints: sumOpponent, fractionDigits: fractionDigits
       ) == margin {
        var runningUser = 0.0
        var runningOpponent = 0.0
        var worst: (deficit: Double, day: CompetitionDay)?
        for day in ordered.prefix(6) {
            runningUser += day.ownerAcceptedPoints ?? 0
            runningOpponent += day.opponentRevealedPoints ?? 0
            let running = competitionDisplayedMargin(
                userPoints: runningUser, opponentPoints: runningOpponent, fractionDigits: fractionDigits
            )
            if running <= -50, -running > (worst?.deficit ?? 0) {
                worst = (-running, day.day)
            }
        }
        if let worst {
            highlights.append(CompetitionRecapHighlight(
                title: "Comeback",
                value: "Down \(points(worst.deficit)) after \(weekdayText(worst.day, locale: locale))",
                accessibilityValue: "down \(spoken(worst.deficit)) after \(weekdayName(worst.day, locale: locale))"
            ))
        }
    }

    let scored = ordered.compactMap { day in
        day.ownerAcceptedPoints.map { (day: day.day, points: $0) }
    }.filter { $0.points.rounded(.toNearestOrAwayFromZero) > 0 }
    if let best = scored.max(by: { $0.points < $1.points }) {
        let perfect = scored.filter {
            $0.points.rounded(.toNearestOrAwayFromZero) >= ActivityScore.maximumDailyPoints
        }.count
        let title = perfect > 0 ? "Perfect day" : "Best day"
        if perfect > 1 {
            highlights.append(CompetitionRecapHighlight(
                title: title,
                value: "\(perfect) days at \(points(ActivityScore.maximumDailyPoints))",
                accessibilityValue: "\(perfect) days at \(spoken(ActivityScore.maximumDailyPoints))"
            ))
        } else {
            highlights.append(CompetitionRecapHighlight(
                title: title,
                value: "\(weekdayText(best.day, locale: locale)) · \(points(best.points))",
                accessibilityValue: "\(weekdayName(best.day, locale: locale)), \(spoken(best.points))"
            ))
        }
    }

    return Array(highlights.prefix(2))
}

struct CompetitionRecapPeople {
    var owner: String
    var opponent: String?
    var opponentPhoto: UUID?
    var isBot: Bool

    init(_ competition: LocalCompetitionPresentation, hidesName: Bool) {
        let hidden = hidesName || !competitionRecapAllowsNameChoice(competition)
        owner = competition.ownerDisplayName
        opponent = hidden ? nil : competition.opponentDisplayName
        opponentPhoto = hidden ? nil : competition.opponentProfileID
        isBot = competition.isPractice
    }

    func avatar(_ holder: CompetitionBeltHolder, size: CGFloat) -> PersonAvatar {
        holder == .you
            ? PersonAvatar(name: owner, size: size, isYou: true)
            : PersonAvatar(name: opponent ?? "", photo: opponentPhoto, size: size, isBot: isBot)
    }
}

struct CompetitionRecapCard: View {
    let recap: CompetitionRecap
    let people: CompetitionRecapPeople
    let outcome: CompetitionOutcome
    static let size = CGSize(width: 360, height: 450)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CompetitionRecapMark()
                Spacer(minLength: 0)
                if let week = recap.weekText {
                    Text(week)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            portraits
            Text(recap.headline)
                .font(.score(size: 46))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.top, 10)
            HStack(spacing: 12) {
                Text(recap.userPointsText)
                    .foregroundStyle(Theme.youFill)
                SlantedBar()
                    .fill(Theme.ink.opacity(0.28))
                    .frame(width: 2, height: 24)
                Text(recap.opponentPointsText)
                    .foregroundStyle(Theme.ink)
            }
            .font(.score(size: 36).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            if let summary {
                Text(summary)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 4)
            }
            Spacer(minLength: 8)
            if recap.line?.isBelt == true {
                CompetitionBeltArt()
                    .frame(width: Self.size.width * 1.02)
                    .frame(height: 110)
            } else if !recap.days.isEmpty {
                CompetitionWeekBars(days: recap.days, currentDayOrdinal: nil)
                    .padding(.vertical, 10)
            }
            if let line = recap.line {
                Text(line.text)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 8)
            }
            Text("healthcomp.app")
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiary)
                .padding(.top, 10)
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
        .background {
            StageBackground(light: UnitPoint(x: 0.5, y: 0.3), strength: 0.4, radius: 250)
        }
        .clipped()
    }

    private var summary: String? {
        let parts = [recap.marginText, recap.daysText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var portraits: some View {
        if outcome == .tie {
            HStack(spacing: -10) {
                people.avatar(.you, size: 92)
                people.avatar(.them, size: 86).cutsOut()
            }
            .compositingGroup()
        } else {
            let winner: CompetitionBeltHolder = outcome == .win ? .you : .them
            ZStack {
                people.avatar(winner == .you ? .them : .you, size: 64)
                    .opacity(0.55)
                    .offset(x: 78, y: 26)
                people.avatar(winner, size: 116)
                    .cutsOut()
            }
            .compositingGroup()
        }
    }
}

struct CompetitionRecapMark: View {
    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                ForEach(0..<3, id: \.self) { bar in
                    MarkPolygon(MarkPolygon.bars[bar]).fill(MarkPolygon.barColors[bar])
                }
                MarkPolygon(MarkPolygon.block).fill(Theme.ink)
            }
            .frame(width: 25, height: 20)
            Text("HealthComp")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
        }
    }
}

func competitionRecapStickerLine(_ recap: CompetitionRecap) -> String? {
    let parts = [recap.marginText, recap.line?.text].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

struct CompetitionRecapSticker: View {
    let recap: CompetitionRecap
    let people: CompetitionRecapPeople
    static let size = CompetitionRecapCard.size

    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 0) {
                side(.you, points: recap.userPointsText)
                SlantedBar()
                    .fill(Theme.ink.opacity(0.4))
                    .frame(width: 2.5, height: 78)
                    .padding(.top, 4)
                side(.them, points: recap.opponentPointsText)
            }
            if let line = competitionLeadLine(recap.days, currentDayOrdinal: nil) {
                CompetitionLeadLineView(
                    line: line,
                    days: recap.days,
                    currentDayOrdinal: nil,
                    opponentName: recap.opponentLabel,
                    usesBothSides: true,
                    height: 118
                )
            }
            if let text = competitionRecapStickerLine(recap) {
                Text(text)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(28)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func side(_ holder: CompetitionBeltHolder, points: String) -> some View {
        VStack(spacing: 0) {
            people.avatar(holder, size: 84)
            Text(holder == .you ? "You" : recap.opponentLabel)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 8)
            Text(points)
                .font(.score(size: 54).monospacedDigit())
                .foregroundStyle(holder == .you ? Theme.youFill : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct CompetitionStickerGround: View {
    var body: some View {
        Canvas { context, size in
            let side = 15.0
            let squares = Path { path in
                for row in 0 ..< Int((size.height / side).rounded(.up)) {
                    for column in 0 ..< Int((size.width / side).rounded(.up))
                        where (row + column).isMultiple(of: 2) {
                        path.addRect(CGRect(
                            x: Double(column) * side, y: Double(row) * side, width: side, height: side
                        ))
                    }
                }
            }
            context.fill(squares, with: .color(Theme.control))
        }
        .background(Theme.ground)
    }
}

final class CompetitionRecapShareItem: NSObject, UIActivityItemSource {
    let png: Data
    let image: UIImage
    let title: String

    init(png: Data, image: UIImage, title: String) {
        self.png = png
        self.image = image
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_: UIActivityViewController) -> Any { image }

    func activityViewController(
        _: UIActivityViewController,
        itemForActivityType _: UIActivity.ActivityType?
    ) -> Any? { png }

    func activityViewController(
        _: UIActivityViewController,
        dataTypeIdentifierForActivityType _: UIActivity.ActivityType?
    ) -> String { UTType.png.identifier }

    func activityViewControllerLinkMetadata(_: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        metadata.imageProvider = NSItemProvider(object: image)
        return metadata
    }
}

@MainActor
func competitionPresentShareSheet(_ item: CompetitionRecapShareItem) {
    guard var top = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap(\.windows)
        .first(where: \.isKeyWindow)?
        .rootViewController
    else { return }
    while let presented = top.presentedViewController, !presented.isBeingDismissed {
        top = presented
    }
    top.present(
        UIActivityViewController(activityItems: [item], applicationActivities: nil),
        animated: true
    )
}

@MainActor
func competitionShareImage(_ card: some View, photos: ProfilePhotoImages) -> UIImage? {
    competitionRender(
        card.environment(\.profilePhotos, photos),
        size: CompetitionRecapCard.size, scheme: .light, isOpaque: true
    )
}

@MainActor
func competitionRecapStickerImage(
    _ sticker: CompetitionRecapSticker, lightInk: Bool, photos: ProfilePhotoImages
) -> UIImage? {
    competitionRender(
        sticker.environment(\.profilePhotos, photos),
        size: CompetitionRecapSticker.size,
        scheme: lightInk ? .dark : .light,
        isOpaque: false
    )
}

@MainActor
private func competitionRender(
    _ content: some View,
    size: CGSize,
    scheme: ColorScheme,
    isOpaque: Bool
) -> UIImage? {
    let renderer = ImageRenderer(content: content
        .environment(\.colorScheme, scheme)
        .environment(\.dynamicTypeSize, .large))
    renderer.proposedSize = ProposedViewSize(size)
    renderer.scale = 3
    renderer.isOpaque = isOpaque
    var image: UIImage?
    UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light).performAsCurrent {
        image = renderer.uiImage
    }
    return image
}

@MainActor
struct CompetitionRecapSheet: View {
    let competition: LocalCompetitionPresentation
    let belt: CompetitionRecapBelt?
    var personalBest: String? = nil

    @AppStorage("healthcomp.recapHidesName") private var hidesName = false
    @State private var isSticker = false
    @State private var lightInk = false
    @State private var copied = false
    @State private var renderFailed = false
    @Environment(\.profilePhotos) private var photos
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    private var people: CompetitionRecapPeople {
        CompetitionRecapPeople(competition, hidesName: hidesName)
    }

    private func card(_ recap: CompetitionRecap) -> CompetitionRecapCard {
        CompetitionRecapCard(
            recap: recap, people: people, outcome: competitionResultOutcome(competition)
        )
    }

    private func sticker(_ recap: CompetitionRecap) -> CompetitionRecapSticker {
        CompetitionRecapSticker(recap: recap, people: people)
    }

    private var recap: CompetitionRecap {
        competitionRecap(
            competition, belt: belt, hidesName: hidesName, personalBest: personalBest, locale: locale
        )
    }

    var body: some View {
        let recap = recap
        let pinsButtons = !dynamicTypeSize.isAccessibilitySize
        CompetitionDrawer(title: "Share result", detents: [.large]) {
            choice(
                "Image", selection: $isSticker, off: "Card", on: "Sticker",
                id: "competition.recap.kind"
            )
            preview(recap)
            if isSticker {
                choice(
                    "Ink", selection: $lightInk, off: "Dark ink", on: "Light ink",
                    id: "competition.recap.ink"
                )
                .transition(Motion.appear)
            }
            if competitionRecapAllowsNameChoice(competition) {
                choice(
                    "Name on the image", selection: $hidesName,
                    off: "Show \(competition.opponentDisplayName)", on: "Hide name",
                    id: "competition.recap.name"
                )
            }
            if !pinsButtons { buttons(recap) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsButtons { buttons(recap).pinnedFooter() }
        }
        .sensoryFeedback(.error, trigger: renderFailed) { _, failed in failed }
        .sensoryFeedback(.success, trigger: copied) { _, copied in copied }
        .onChange(of: [isSticker, lightInk, hidesName]) { copied = false }
    }

    private func preview(_ recap: CompetitionRecap) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return Color.clear
            .aspectRatio(4 / 5, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        if isSticker {
                            sticker(recap)
                                .background { CompetitionStickerGround() }
                                .environment(\.colorScheme, lightInk ? .dark : .light)
                                .transition(Motion.appear)
                                .zIndex(1)
                        } else {
                            card(recap)
                                .environment(\.colorScheme, .light)
                                .transition(Motion.appear)
                        }
                    }
                    .environment(\.dynamicTypeSize, .large)
                    .scaleEffect(
                        proxy.size.width / CompetitionRecapCard.size.width,
                        anchor: .topLeading
                    )
                    .accessibilityRepresentation { Color.clear }
                }
            }
            .animation(Motion.fade, value: hidesName)
            .animation(Motion.fade, value: lightInk)
            .clipShape(shape)
            .overlay { if isSticker { shape.strokeBorder(Theme.hairline, lineWidth: 1) } }
            .frame(maxWidth: 320)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(recap.accessibilityText)
            .accessibilityIdentifier(isSticker ? "competition.recap.sticker" : "competition.recap.card")
    }

    @ViewBuilder
    private func choice(
        _ title: String,
        selection: Binding<Bool>,
        off: String,
        on: String,
        id: String
    ) -> some View {
        if dynamicTypeSize < .xxLarge {
            CompetitionSegments(selection: selection, options: [(false, off), (true, on)])
                .accessibilityElement(children: .contain)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        } else {
            Toggle(on, isOn: selection)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .frame(minHeight: 44)
                .tint(Theme.youFill)
                .accessibilityIdentifier(id)
        }
    }

    private func rendered(_ recap: CompetitionRecap) -> (image: UIImage, png: Data)? {
        let image = isSticker
            ? competitionRecapStickerImage(sticker(recap), lightInk: lightInk, photos: photos)
            : competitionShareImage(card(recap), photos: photos)
        guard let image, let png = image.pngData() else {
            renderFailed = true
            return nil
        }
        renderFailed = false
        return (image, png)
    }

    private func buttons(_ recap: CompetitionRecap) -> some View {
        VStack(spacing: 10) {
            actions(recap)
            if renderFailed {
                Text("Couldn’t make the image.")
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
                    .accessibilityIdentifier("competition.recap.error")
                    .transition(Motion.appear)
            }
        }
    }

    @ViewBuilder
    private func actions(_ recap: CompetitionRecap) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if isSticker {
                Button {
                    guard let png = rendered(recap)?.png else { return }
                    UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityHint("Copies the sticker to paste over a photo")
                .accessibilityIdentifier("competition.recap.copy")
                .transition(Motion.appear)
            }
            Button {
                guard let made = rendered(recap) else { return }
                competitionPresentShareSheet(
                    CompetitionRecapShareItem(png: made.png, image: made.image, title: recap.headline)
                )
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityHint("Opens the system share sheet")
            .accessibilityIdentifier("competition.recap.share")
        }
    }
}

struct CompetitionRecapPeriod: Hashable, Identifiable, Sendable {
    let year: Int
    var month: Int? = nil
    var id: Self { self }

    func contains(_ day: CompetitionDay) -> Bool {
        day.year == year && (month == nil || day.month == month)
    }

    func title(locale: Locale = .current) -> String {
        month.map { "\(competitionMonthName($0, locale: locale)) \(year)" } ?? String(year)
    }

    func headline(locale: Locale = .current) -> String {
        "Your " + (month.map { competitionMonthName($0, locale: locale) } ?? String(year))
    }
}

private func competitionMonthName(_ month: Int, locale: Locale) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    return calendar.standaloneMonthSymbols[month - 1]
}

private func competitionRecapDay(_ week: LocalCompetitionPresentation) -> CompetitionDay? {
    week.acceptedConfiguration.flatMap {
        try? $0.schedule.calendar.sevenDayWindow(startingOn: $0.schedule.startDay).last
    } ?? week.days.last?.day
}

func competitionRecapToday(_ publication: LocalCompetitionPublication) -> CompetitionDay? {
    try? CompetitionCalendar(timeZoneIdentifier: publication.timeZoneIdentifier)
        .day(containing: publication.evaluatedAt)
}

func competitionRecapWeeks(
    _ competitions: [LocalCompetitionPresentation],
    in period: CompetitionRecapPeriod
) -> [LocalCompetitionPresentation] {
    competitionHistoryWeeks(competitions).reversed().filter {
        competitionRecapDay($0).map(period.contains) ?? false
    }
}

func competitionRecapPeriods(
    _ competitions: [LocalCompetitionPresentation],
    today: CompetitionDay
) -> [CompetitionRecapPeriod] {
    var periods = Set<CompetitionRecapPeriod>()
    for week in competitionHistoryWeeks(competitions) {
        guard let day = competitionRecapDay(week) else { continue }
        if (day.year, day.month) < (today.year, today.month) {
            periods.insert(CompetitionRecapPeriod(year: day.year, month: day.month))
        }
        if day.year < today.year || (today.month == 12 && today.day == 31) {
            periods.insert(CompetitionRecapPeriod(year: day.year))
        }
    }
    return periods.sorted { ($0.year, $0.month ?? 13) > ($1.year, $1.month ?? 13) }
}

func competitionRecapOffer(
    _ competitions: [LocalCompetitionPresentation],
    today: CompetitionDay
) -> CompetitionRecapPeriod? {
    let period: CompetitionRecapPeriod
    if today.month == 12, today.day == 31 {
        period = CompetitionRecapPeriod(year: today.year)
    } else if today.month == 1, today.day <= 3 {
        period = CompetitionRecapPeriod(year: today.year - 1)
    } else if today.day <= 3 {
        period = CompetitionRecapPeriod(year: today.year, month: today.month - 1)
    } else {
        return nil
    }
    return competitionRecapPeriods(competitions, today: today).contains(period) ? period : nil
}

private func competitionRecapTally(
    _ weeks: [LocalCompetitionPresentation]
) -> (won: Int, lost: Int, tied: Int) {
    let outcomes = weeks.compactMap(\.terminalResult?.outcome)
    return (
        outcomes.filter { $0 == .win }.count,
        outcomes.filter { $0 == .loss }.count,
        outcomes.filter { $0 == .tie }.count
    )
}

private func competitionRecapTallyWords(_ tally: (won: Int, lost: Int, tied: Int)) -> String {
    [(tally.won, "won"), (tally.lost, "lost"), (tally.tied, "tied")]
        .filter { $0.0 > 0 }
        .map { "\($0.0) \($0.1)" }
        .joined(separator: ", ")
}

func competitionRecapSummaryLine(
    _ competitions: [LocalCompetitionPresentation],
    period: CompetitionRecapPeriod
) -> String {
    let weeks = competitionRecapWeeks(competitions, in: period)
    return "\(competitionWeeksText(weeks.count)) · \(competitionRecapTallyWords(competitionRecapTally(weeks)))"
}

struct CompetitionRecapPeriodCard: Equatable, Identifiable {
    enum Kind: String { case weeks, record, belt, bestDay, rings, rival }
    enum Side: Equatable { case you, them, even }
    enum Value: Equatable {
        case text(String, side: Side?)
        case record(won: Int, lost: Int, tied: Int)
    }
    enum Link: Hashable {
        case week(CompetitionID)
        case person(String)

        var historyRoutes: [CompetitionHomeRoute] {
            switch self {
            case let .week(id): [.history, .competition(id)]
            case let .person(identity): [.history, .person(identity)]
            }
        }
    }
    struct Row: Equatable {
        let title: String
        let detail: String
        let side: Side?
        let link: Link
    }

    let kind: Kind
    let label: String
    let value: Value
    let detail: String
    var rows: [Row] = []
    var id: Kind { kind }

    var accessibilityText: String {
        let spoken = switch value {
        case let .text(text, _): text
        case let .record(won, lost, tied): competitionRecapTallyWords((won: won, lost: lost, tied: tied))
        }
        if detail.lowercased().hasPrefix(spoken.lowercased()) {
            return "\(label): \(spoken)\(detail.dropFirst(spoken.count))"
        }
        return "\(label): \(spoken). \(detail)"
    }
}

func competitionRecapCards(
    _ competitions: [LocalCompetitionPresentation],
    period: CompetitionRecapPeriod,
    hidesNames: Bool = false,
    now: Date,
    locale: Locale = .current
) -> [CompetitionRecapPeriodCard] {
    typealias Card = CompetitionRecapPeriodCard
    let weeks = competitionRecapWeeks(competitions, in: period)
    guard !weeks.isEmpty else { return [] }
    func points(_ value: Double) -> String { competitionPointsText(value, locale: locale) }
    func range(_ week: LocalCompetitionPresentation) -> String {
        week.acceptedConfiguration.flatMap {
            competitionScheduleDateRangeText($0.schedule, now: now, locale: locale)
        } ?? ""
    }
    func weekRow(_ week: LocalCompetitionPresentation) -> Card.Row {
        let name = week.opponentDisplayName
        let result: (detail: String, side: Card.Side) = switch week.terminalResult?.outcome {
        case .win: ("Beat \(name)", .you)
        case .loss: ("Lost to \(name)", .them)
        case .tie, nil: ("Tied with \(name)", .even)
        }
        return Card.Row(title: range(week), detail: result.detail, side: result.side, link: .week(week.id))
    }

    var rivals: [(identity: String, name: String, weeks: [LocalCompetitionPresentation])] = []
    for week in weeks.reversed() {
        if let index = rivals.firstIndex(where: { $0.identity == week.opponentIdentity }) {
            rivals[index].weeks.append(week)
        } else {
            rivals.append((identity: week.opponentIdentity, name: week.opponentDisplayName, weeks: [week]))
        }
    }
    func hidden(_ name: String) -> Bool { hidesNames || name == competitionFormerCompetitorName }
    func personRow(_ rival: (identity: String, name: String, weeks: [LocalCompetitionPresentation])) -> Card.Row {
        let tally = competitionRecapTally(rival.weeks)
        let record = ([tally.won, tally.lost] + (tally.tied > 0 ? [tally.tied] : []))
            .map(String.init).joined(separator: "–")
        return Card.Row(
            title: rival.name,
            detail: "\(competitionWeeksText(rival.weeks.count)) · \(record)",
            side: nil,
            link: .person(rival.identity)
        )
    }
    let rivalCount = rivals.count == 1 ? "1 rival" : "\(rivals.count) rivals"
    var cards: [Card] = []

    let against = rivals.count > 2 || rivals.contains(where: { hidden($0.name) })
        ? rivalCount
        : rivals.map { $0.name }.joined(separator: " and ")
    cards.append(Card(
        kind: .weeks,
        label: "Weeks played",
        value: .text(String(weeks.count), side: nil),
        detail: "Against \(against)",
        rows: rivals.prefix(5).map(personRow)
    ))

    let tally = competitionRecapTally(weeks)
    cards.append(Card(
        kind: .record,
        label: "Your record",
        value: .record(won: tally.won, lost: tally.lost, tied: tally.tied),
        detail: "Across \(competitionWeeksText(weeks.count))" + (rivals.count > 1 ? ", \(rivalCount)" : ""),
        rows: weeks.suffix(5).map(weekRow)
    ))

    var events: [CompetitionBeltEvent] = []
    var beltRows: [Card.Row] = []
    for week in weeks {
        let found = competitionBeltEvent(for: week, in: competitions)
        guard let outcome = week.terminalResult?.outcome,
              let belt = competitionRecapBelt(
                  found,
                  outcome: outcome,
                  isRetired: week.opponentDisplayName == competitionFormerCompetitorName
              ),
              let event = found
        else { continue }
        events.append(event)
        beltRows.append(Card.Row(
            title: range(week),
            detail: competitionRecapBeltRowText(belt, opponentName: week.opponentDisplayName),
            side: belt.isYours ? .you : .them,
            link: .week(week.id)
        ))
    }
    func count(_ matches: (CompetitionBeltEvent) -> Bool) -> Int { events.filter(matches).count }
    let took = count { if case .took(.you, _, _) = $0 { true } else { false } }
    let defended = count { if case .defended(.you, _, _) = $0 { true } else { false } }
    let lost = count { if case .took(.them, .some, _) = $0 { true } else { false } }
    if took + defended + lost > 0 {
        cards.append(Card(
            kind: .belt,
            label: "Title matches",
            value: .text(String(beltRows.count), side: took + defended > 0 ? .you : .them),
            detail: competitionRecapTallyWords(
                (won: took + defended, lost: beltRows.count - took - defended, tied: 0)
            ),
            rows: Array(beltRows.suffix(5))
        ))
    }

    let scored = weeks.flatMap { week in
        week.days.compactMap { day in day.ownerAcceptedPoints.map { (week: week, day: day, points: $0) } }
    }
    if let best = scored.max(by: { $0.points < $1.points }), best.points > 0 {
        cards.append(Card(
            kind: .bestDay,
            label: "Your best day",
            value: .text(points(best.points), side: .you),
            detail: competitionDayText(best.day.day, now: now, locale: locale),
            rows: [weekRow(best.week)]
        ))
    }

    let days = weeks.flatMap(\.days)
    var closed = [0, 0, 0]
    for day in days {
        for (ring, isClosed) in (competitionClosedRings(day) ?? []).enumerated() where isClosed {
            closed[ring] += 1
        }
    }
    if closed.reduce(0, +) > 0 {
        let names = ["Move", "Exercise", competitionStandTitle(days).capitalized]
        cards.append(Card(
            kind: .rings,
            label: "Rings you closed",
            value: .text(points(Double(closed.reduce(0, +))), side: .you),
            detail: zip(names, closed).map { "\($0) \(points(Double($1)))" }.joined(separator: ", ")
        ))
    }

    func gap(_ weeks: [LocalCompetitionPresentation]) -> Double {
        weeks.reduce(0) { total, week in
            total + abs((week.terminalResult?.userPoints ?? 0) - (week.terminalResult?.opponentPoints ?? 0))
        } / Double(weeks.count)
    }
    if rivals.count > 1, let closest = rivals.min(by: { gap($0.weeks) < gap($1.weeks) }) {
        let tally = competitionRecapTally(closest.weeks)
        let average = points(gap(closest.weeks))
        let apart = "\(average) \(average == "1" ? "point" : "points") apart on average"
        cards.append(Card(
            kind: .rival,
            label: "Closest rival",
            value: hidden(closest.name)
                ? .record(won: tally.won, lost: tally.lost, tied: tally.tied)
                : .text(closest.name, side: nil),
            detail: hidden(closest.name)
                ? apart
                : "\(competitionRecapTallyWords(tally)) · \(apart)",
            rows: [personRow(closest)]
        ))
    }
    return cards
}

func competitionClosedRings(_ day: LocalCompetitionDayPresentation) -> [Bool]? {
    if let snapshot = day.ownerAcceptedSnapshot {
        return [snapshot.move, snapshot.exercise, snapshot.standOrRoll].map { reading in
            guard let value = reading.value, let goal = reading.goal, goal > 0 else { return false }
            return value >= goal
        }
    }
    guard day.ownerAcceptedPoints != nil, let rings = day.ownerRingPoints, rings.count == 3 else {
        return nil
    }
    return rings.map { $0 >= 100 }
}

private func competitionRecapValueText(_ value: CompetitionRecapPeriodCard.Value) -> Text {
    switch value {
    case let .text(text, side):
        return Text(text).foregroundStyle(side == .you ? Theme.youFill : Theme.ink)
    case let .record(won, lost, tied):
        return competitionRecordText(wins: won, losses: lost, ties: tied)
    }
}

private struct TrimmedLine: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let line = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: line.width, height: line.height * 0.72)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: bounds.width, height: nil)
        )
    }
}

private struct CompetitionRecapArt: View {
    let card: CompetitionRecapPeriodCard
    let weeks: [LocalCompetitionPresentation]
    var hidesNames = false

    var body: some View {
        switch card.kind {
        case .weeks:
            HStack(spacing: -20) {
                ForEach(rivals.prefix(4), id: \.opponentIdentity) { avatar($0, size: 92).cutsOut(4) }
            }
            .compositingGroup()
        case .belt:
            CompetitionBeltArt(glints: true)
                .padding(.horizontal, -20)
                .frame(maxHeight: 150)
        case .record, .bestDay:
            if let week = weeks.first {
                PersonAvatar(name: week.ownerDisplayName, size: 112, isYou: true)
            }
        case .rings:
            HStack(spacing: 7) {
                ForEach([Theme.ringMove, Theme.ringExercise, Theme.ringStand], id: \.self) { color in
                    SlantedBar().fill(color).frame(width: 40, height: 40)
                }
            }
            .padding(.horizontal, 6)
        case .rival:
            if let week = rival {
                HStack(spacing: 16) {
                    PersonAvatar(name: week.ownerDisplayName, size: 98, isYou: true)
                    SlantedBar().fill(Theme.ink.opacity(0.28)).frame(width: 2.5, height: 84)
                    avatar(week, size: 92)
                }
            }
        }
    }

    private var rivals: [LocalCompetitionPresentation] {
        var seen = Set<String>()
        return weeks.reversed().filter { seen.insert($0.opponentIdentity).inserted }
    }

    private var rival: LocalCompetitionPresentation? {
        guard case let .person(identity) = card.rows.first?.link else { return nil }
        return weeks.last { $0.opponentIdentity == identity }
    }

    private func avatar(_ week: LocalCompetitionPresentation, size: CGFloat) -> some View {
        PersonAvatar(
            name: hidesNames ? "" : week.opponentDisplayName,
            photo: hidesNames ? nil : week.opponentProfileID,
            size: size
        )
    }

}

struct CompetitionRecapPeriodShareCard: View {
    let title: String
    let card: CompetitionRecapPeriodCard
    let weeks: [LocalCompetitionPresentation]
    let hidesNames: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                CompetitionRecapMark()
                Spacer(minLength: 0)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            CompetitionRecapArt(card: card, weeks: weeks, hidesNames: hidesNames)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.label)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                TrimmedLine {
                    competitionRecapValueText(card.value)
                        .font(.score(size: 112))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                }
                Text(card.detail)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                if card.kind == .record {
                    CompetitionFormStrip(outcomes: weeks.compactMap(\.terminalResult?.outcome), opponentName: "")
                        .padding(.top, 14)
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 12)
            Text("healthcomp.app")
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(28)
        .frame(
            width: CompetitionRecapCard.size.width,
            height: CompetitionRecapCard.size.height,
            alignment: .topLeading
        )
        .environment(\.colorScheme, .dark)
        .background {
            StageBackground(light: UnitPoint(x: 0.3, y: 0.3), strength: 0.36, radius: 250)
        }
        .clipped()
    }
}

@MainActor
struct CompetitionRecapDeck: View {
    let publication: LocalCompetitionPublication
    let period: CompetitionRecapPeriod
    let open: (CompetitionRecapPeriodCard.Link) -> Void

    @AppStorage("healthcomp.recapHidesName") private var hidesName = false
    @State private var shown = CompetitionRecapPeriodCard.Kind.weeks
    @State private var renderFailed = false
    @Environment(\.profilePhotos) private var photos
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var valueSize: CGFloat = 96

    private var weeks: [LocalCompetitionPresentation] {
        competitionRecapWeeks(publication.dashboard.competitions, in: period)
    }

    var body: some View {
        let cards = competitionRecapCards(
            publication.dashboard.competitions,
            period: period,
            now: publication.evaluatedAt,
            locale: locale
        )
        let index = cards.firstIndex { $0.kind == shown } ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(cards.indices, id: \.self) { item in
                    Capsule()
                        .fill(item <= index ? Theme.ink : Theme.track)
                        .frame(height: 4)
                }
            }
            .animation(Motion.fade, value: index)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Card \(index + 1) of \(cards.count)")
            HStack(spacing: 12) {
                Text(period.headline(locale: locale))
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                CompetitionDrawerCloseButton { dismiss() }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            if cards.isEmpty {
                Text("Finished matches appear here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                Spacer()
            } else {
                TabView(selection: $shown) {
                    ForEach(cards) { card in
                        GeometryReader { proxy in
                            ScrollView {
                                page(card, isShown: card.kind == shown || reduceMotion)
                                    .padding(.horizontal, 20)
                                    .frame(minHeight: proxy.size.height, alignment: .top)
                                    .contentShape(Rectangle())
                                    .onTapGesture { location in
                                        turn(location.x < proxy.size.width / 3 ? -1 : 1, in: cards)
                                    }
                            }
                            .scrollBounceBehavior(.basedOnSize)
                        }
                        .tag(card.kind)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, -20)
                share(cards[index])
                if renderFailed {
                    Text("Couldn’t make the image.")
                        .font(.callout)
                        .foregroundStyle(Theme.secondary)
                        .transition(Motion.appear)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .bottomRoom()
        .background {
            StageBackground(
                light: UnitPoint(x: cards.indices.contains(index) && cards[index].kind == .belt ? 0.5 : 0.2, y: 0.26),
                strength: 0.36,
                radius: 340,
                base: .black
            )
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.error, trigger: renderFailed) { _, failed in failed }
        .onChange(of: shown) { renderFailed = false }
        .accessibilityIdentifier("competition.recap.deck")
    }

    private func turn(_ step: Int, in cards: [CompetitionRecapPeriodCard]) {
        guard let index = cards.firstIndex(where: { $0.kind == shown }),
              cards.indices.contains(index + step)
        else { return }
        withAnimation(reduceMotion ? nil : Motion.settle) { shown = cards[index + step].kind }
    }

    private func page(_ card: CompetitionRecapPeriodCard, isShown: Bool) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            CompetitionRecapArt(card: card, weeks: weeks)
                .frame(height: 150, alignment: .bottomLeading)
                .scaleEffect(isShown ? 1 : 0.8, anchor: .bottomLeading)
                .animation(reduceMotion ? nil : Motion.pop, value: isShown)
                .padding(.top, 20)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.label)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                TrimmedLine {
                    competitionRecapValueText(card.value)
                        .font(.score(size: min(valueSize, 170)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                }
                .offset(y: isShown ? 0 : 18)
                .animation(reduceMotion ? nil : Motion.pop, value: isShown)
                Text(card.detail)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(card.accessibilityText)
            .accessibilityIdentifier("competition.recap.\(card.kind.rawValue)")

            if card.kind == .record {
                CompetitionFormStrip(outcomes: weeks.compactMap(\.terminalResult?.outcome), opponentName: "")
                    .accessibilityHidden(true)
            }

            if !card.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(card.rows.enumerated()), id: \.offset) { item, row in
                        if item > 0 {
                            CompetitionRowDivider()
                        }
                        Button { open(row.link) } label: { rowLabel(row) }
                            .buttonStyle(CompetitionRowButtonStyle())
                            .accessibilityLabel("\(row.title), \(row.detail)")
                            .accessibilityHint({
                                if case .person = row.link { return "Opens their page in History" }
                                return "Opens this match in History"
                            }())
                    }
                }
                .themePanel()
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 12)
    }

    private func rowLabel(_ row: CompetitionRecapPeriodCard.Row) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return HStack(spacing: 14) {
            rowAvatar(row)
            layout {
                Text(row.title)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: 8)
                }
                Text(row.detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DisclosureChevron()
        }
        .padding(.horizontal, Theme.cardInset)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func rowAvatar(_ row: CompetitionRecapPeriodCard.Row) -> some View {
        switch row.link {
        case let .person(identity):
            if let week = weeks.last(where: { $0.opponentIdentity == identity }) {
                PersonAvatar(name: week.opponentDisplayName, photo: week.opponentProfileID, size: 46)
            }
        case let .week(id):
            if let week = weeks.first(where: { $0.id == id }) {
                CompetitionWinnerAvatar(
                    competition: week, outcome: competitionResultOutcome(week), size: 46
                )
            }
        }
    }

    private func share(_ card: CompetitionRecapPeriodCard) -> some View {
        Button {
            let shared = competitionRecapCards(
                publication.dashboard.competitions,
                period: period,
                hidesNames: hidesName,
                now: publication.evaluatedAt,
                locale: locale
            ).first { $0.kind == card.kind } ?? card
            guard let image = competitionShareImage(
                CompetitionRecapPeriodShareCard(
                    title: period.title(locale: locale),
                    card: shared,
                    weeks: weeks,
                    hidesNames: hidesName
                ),
                photos: photos
            ),
                  let png = image.pngData()
            else {
                renderFailed = true
                return
            }
            renderFailed = false
            competitionPresentShareSheet(
                CompetitionRecapShareItem(png: png, image: image, title: period.headline(locale: locale))
            )
        } label: {
            Label("Share This Card", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityHint("Opens the system share sheet")
        .accessibilityIdentifier("competition.recap.deck.share")
    }
}

extension View {
    func competitionRecapDeck(
        _ period: Binding<CompetitionRecapPeriod?>,
        publication: LocalCompetitionPublication?,
        openHistory: @escaping ([CompetitionHomeRoute]) -> Void
    ) -> some View {
        fullScreenCover(item: period) { shown in
            if let publication {
                CompetitionRecapDeck(publication: publication, period: shown) { link in
                    period.wrappedValue = nil
                    openHistory(link.historyRoutes)
                }
            }
        }
    }
}

struct CompetitionRecapRow: View {
    let title: String
    let period: CompetitionRecapPeriod
    let competitions: [LocalCompetitionPresentation]
    var isPanel = false
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let weeks = competitionRecapWeeks(competitions, in: period)
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        Button(action: open) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    DotText(competitionRecapSummaryLine(competitions, period: period))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
                if !isStacked { Spacer(minLength: 8) }
                CompetitionOutcomeBars(outcomes: weeks.compactMap(\.terminalResult?.outcome))
                DisclosureChevron()
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, Theme.cardInset)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
            .background(isPanel ? Theme.panel : .clear, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .accessibilityHint(period.month == nil ? "Opens your year" : "Opens your month")
    }
}

struct CompetitionOutcomeBars: View {
    let outcomes: [CompetitionOutcome]
    var width: CGFloat = 7
    var height: CGFloat = 16

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(outcomes.suffix(7).enumerated()), id: \.offset) { _, outcome in
                SlantedBar()
                    .fill(outcome == .win ? Theme.youFill : outcome == .loss ? Theme.ink : Theme.tertiary)
                    .frame(width: width, height: height)
            }
        }
        .accessibilityHidden(true)
    }
}
