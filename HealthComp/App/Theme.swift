import SwiftUI
import UIKit

enum Theme {
    static let move = Color(hex: 0xE4003A)
    static let exercise = Color(hex: 0x009A4E)
    static let stand = Color(hex: 0x0072BC)
    static let sleep = dynamic(light: 0x5856D6, dark: 0x8E8BFF)
    static let ringMove = Color(hex: 0xFA114F)
    static let ringExercise = dynamic(light: 0x62B800, dark: 0xA6FF00)
    static let ringStand = dynamic(light: 0x00A9BF, dark: 0x00FFF6)

    static let you = dynamic(light: 0x111111, dark: 0xF2A100)
    static let youFill = Color(hex: 0xF2A100)
    static let onYouFill = Color(hex: 0x111111)

    static let inkUI = UIColor(light: 0x111111, dark: 0xF7F5EF)
    static let groundUI = UIColor(light: 0xF1F0EB, dark: 0x000000, raised: 0x1B1B1D)
    static let ink = Color(uiColor: inkUI)
    static let onInk = dynamic(light: 0xFFFFFF, dark: 0x111111)
    static let secondary = dynamic(light: 0x5E5E62, dark: 0xB1AFA8, highContrast: (0x3A3A40, 0xD9D7D0))
    static let tertiary = dynamic(light: 0x6B6B70, dark: 0x96948E, highContrast: (0x5E5E62, 0xB1AFA8))
    static let faint = dynamic(light: 0xB8B8B2, dark: 0x4D4D52, raised: 0x5E5E64, highContrast: (0x8E8E93, 0x6E6E73))
    static let ground = Color(uiColor: groundUI)
    static let panel = dynamic(light: 0xFFFFFF, dark: 0x1B1B1D, raised: 0x2A2A2D)
    static let control = dynamic(light: 0xE2E1D9, dark: 0x2C2C30, raised: 0x3B3B40)
    static let segment = dynamic(light: 0xFFFFFF, dark: 0x4A4A50, raised: 0x5B5B62)
    static let hairline = dynamic(light: 0xE8E7E1, dark: 0x2E2E32, raised: 0x3D3D42, highContrast: (0xB8B8B2, 0x4D4D52))
    static let track = dynamic(light: 0xE9E8E2, dark: 0x343438, raised: 0x434348, highContrast: (0xCFCFC9, 0x4D4D52))
    static let outline = dynamic(light: 0xD3D2CB, dark: 0x3F3F45, raised: 0x505057, highContrast: (0x8E8E93, 0x6E6E73))
    static let stage = dynamic(light: 0x121213, dark: 0x1B1B1D, raised: 0x2A2A2D)
    static let spotlight = Color(hex: 0xFFE3AE)

    static let cardRadius: CGFloat = 26
    static let stageRadius: CGFloat = 30
    static let insetRadius: CGFloat = 16
    static let cardInset: CGFloat = 20
    static let rowInset: CGFloat = 80

    private static func dynamic(
        light: UInt32,
        dark: UInt32,
        raised: UInt32? = nil,
        highContrast: (light: UInt32, dark: UInt32)? = nil
    ) -> Color {
        Color(uiColor: UIColor(light: light, dark: dark, raised: raised, highContrast: highContrast))
    }

#if !os(watchOS)
    static func applyNavigationBarAppearance() {
        if #available(iOS 26, *) { return }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = groundUI
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [.foregroundColor: inkUI]
        appearance.largeTitleTextAttributes = [.foregroundColor: inkUI]
        let bar = UINavigationBar.appearance()
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.compactAppearance = appearance
    }
#endif
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    convenience init(
        light: UInt32,
        dark: UInt32,
        raised: UInt32? = nil,
        highContrast: (light: UInt32, dark: UInt32)? = nil
    ) {
#if os(watchOS)
        self.init(hex: dark)
#else
        self.init { traits in
            let isRaised = traits.userInterfaceLevel == .elevated
            let standard: (light: UInt32, dark: UInt32) = (light: light, dark: isRaised ? raised ?? dark : dark)
            let values = traits.accessibilityContrast == .high
                ? highContrast ?? standard : standard
            return UIColor(hex: traits.userInterfaceStyle == .dark ? values.dark : values.light)
        }
#endif
    }
}

extension Font {
    static func score(size: CGFloat) -> Font {
#if os(watchOS)
        Font(UIFont.preferredFont(forTextStyle: .largeTitle).withSize(size))
            .weight(.heavy).width(.compressed)
#else
        .system(size: size, weight: .heavy).width(.compressed)
#endif
    }

    static func score(_ style: Font.TextStyle) -> Font {
#if os(watchOS)
        Font(UIFont.preferredFont(forTextStyle: style.uiKit))
            .weight(.heavy).width(.compressed).monospacedDigit()
#else
        .system(style, weight: .heavy).width(.compressed).monospacedDigit()
#endif
    }

    static let themeLabel = Font.footnote.weight(.semibold)
}

#if os(watchOS)
private extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}
#endif

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "healthcomp.appearance"

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct BrandMark: View {
    var grows = false
    var spins = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var plays = 0

    var body: some View {
        KeyframeAnimator(initialValue: [1.0, 1, 1], trigger: plays) { growth in
            ZStack {
                ForEach(0..<3, id: \.self) { bar in
                    MarkPolygon(MarkPolygon.bars[bar], growth: growth[bar])
                        .fill(MarkPolygon.barColors[bar])
                }
                MarkPolygon(MarkPolygon.block)
                    .fill(Theme.ink)
            }
        } keyframes: { _ in
            KeyframeTrack(\.[0]) { Self.grow(after: 0) }
            KeyframeTrack(\.[1]) { Self.grow(after: 0.15) }
            KeyframeTrack(\.[2]) { Self.grow(after: 0.3) }
        }
        .aspectRatio(1.25, contentMode: .fit)
        .contentShape(Rectangle())
        .onAppear(perform: play)
        .task(id: spins) {
            while spins, !reduceMotion, !Task.isCancelled {
                plays += 1
                try? await Task.sleep(for: .seconds(0.75))
            }
        }
        .gesture(TapGesture().onEnded(play), including: grows ? .all : .subviews)
        .accessibilityHidden(true)
    }

    private func play() {
        if grows && !reduceMotion { plays += 1 }
    }

    @KeyframeTrackContentBuilder<Double>
    private static func grow(after delay: Double) -> some KeyframeTrackContent<Double> {
        MoveKeyframe(0)
        LinearKeyframe(0, duration: delay)
        LinearKeyframe(1, duration: 0.45, timingCurve: .bezier(
            startControlPoint: UnitPoint(x: 0.25, y: 1.2),
            endControlPoint: UnitPoint(x: 0.5, y: 1)
        ))
    }
}

struct MarkPolygon: Shape {
    static let bars: [[(CGFloat, CGFloat)]] = [
        [(17.4, 8), (57.4, 8), (53.8, 26), (13.8, 26)],
        [(22.8, 31), (52.8, 31), (49.2, 49), (19.2, 49)],
        [(12.2, 54), (48.2, 54), (44.6, 72), (8.6, 72)],
    ]
    static let barColors = [Theme.move, Theme.exercise, Theme.stand]
    static let block: [(CGFloat, CGFloat)] = [(63.4, 8), (91.4, 8), (78.6, 72), (50.6, 72)]

    let points: [CGPoint]
    let growth: CGFloat
    let shift: CGFloat
    let stretch: CGFloat

    init(
        _ points: [(CGFloat, CGFloat)],
        growth: CGFloat = 1,
        shift: CGFloat = 0,
        stretch: CGFloat = 1
    ) {
        self.points = points.map { CGPoint(x: $0.0, y: $0.1) }
        self.growth = growth
        self.shift = shift
        self.stretch = stretch
    }

    func path(in rect: CGRect) -> Path {
        var points = points
        if shift > 0 {
            for (left, right) in [(0, 1), (3, 2)] {
                let width = points[right].x - points[left].x
                points[left].x += shift
                points[right].x = points[left].x + width * stretch
            }
        } else {
            for (left, right) in [(0, 1), (3, 2)] {
                let width = points[right].x - points[left].x
                points[right].x += shift
                points[left].x = points[right].x - width * growth * stretch
            }
        }
        return Path { path in
            path.addLines(points.map {
                CGPoint(
                    x: rect.minX + $0.x / 100 * rect.width,
                    y: rect.minY + $0.y / 80 * rect.height
                )
            })
            path.closeSubpath()
        }
    }
}

struct MedalPicture: View {
    let name: String
    let outline: String

    static func outline(ofBadge badge: String) -> String {
        ["defender", "hotStreak", "collector", "rival"].contains(badge) ? "reign" : "weekly"
    }

    var body: some View {
        Image(decorative: "Medal/\(name)")
            .resizable()
            .mask { Image(decorative: "Medal/outline-\(outline)").resizable() }
            .scaledToFit()
    }
}

struct BeltPlate: View {
    var body: some View {
        GeometryReader { proxy in
            let shape = RoundedRectangle(cornerRadius: proxy.size.width * 0.17, style: .continuous)
            MarkShape()
                .fill(Theme.onYouFill)
                .padding(.vertical, proxy.size.height * 0.10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0xFFC95A), Theme.youFill],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: shape
                )
                .overlay { shape.stroke(Theme.panel, lineWidth: max(1.5, proxy.size.width * 0.06)) }
        }
        .aspectRatio(1.72, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private struct MarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let width = min(rect.width, rect.height * 1.25)
        let box = CGRect(x: rect.midX - width / 2, y: rect.midY - width / 2.5, width: width, height: width / 1.25)
        var path = Path()
        for points in MarkPolygon.bars + [MarkPolygon.block] {
            path.addPath(MarkPolygon(points).path(in: box))
        }
        return path
    }
}

struct SlantedBar: Shape {
    static func lean(_ height: CGFloat) -> CGFloat { height * tan(12 * .pi / 180) / 2 }

    func path(in rect: CGRect) -> Path {
        let inset = Self.lean(rect.height)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX + inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX - inset, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

private enum ButtonShape {
    static let large = RoundedRectangle(cornerRadius: 28, style: .continuous)
    static let compact = RoundedRectangle(cornerRadius: 20, style: .continuous)
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Theme.onInk : Theme.tertiary)
            .tint(isEnabled ? Theme.onInk : Theme.tertiary)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isEnabled ? Theme.ink : Theme.control, in: ButtonShape.large)
            .contentShape(ButtonShape.large)
            .pressFeel(configuration.isPressed, isEnabled: isEnabled, reduceMotion: reduceMotion)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Theme.ink : Theme.tertiary)
            .tint(isEnabled ? Theme.ink : Theme.tertiary)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Theme.control, in: ButtonShape.large)
            .contentShape(ButtonShape.large)
            .pressFeel(configuration.isPressed, isEnabled: isEnabled, reduceMotion: reduceMotion)
    }
}

struct QuietButtonStyle: ButtonStyle {
    var color = Theme.secondary
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? color : Theme.tertiary)
            .tint(isEnabled ? color : Theme.tertiary)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Capsule())
            .pressFeel(configuration.isPressed, isEnabled: isEnabled, reduceMotion: reduceMotion)
    }
}

struct CompactButtonStyle: ButtonStyle {
    var isProminent = true
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        CompactButtonFace(isProminent: isProminent && isEnabled) { configuration.label }
            .opacity(isEnabled ? 1 : 0.6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .pressFeel(configuration.isPressed, isEnabled: isEnabled, reduceMotion: reduceMotion)
    }
}

struct CompactButtonFace<Label: View>: View {
    var isProminent = true
    @ViewBuilder let label: Label

    var body: some View {
        label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(isProminent ? Theme.onInk : Theme.ink)
            .tint(isProminent ? Theme.onInk : Theme.ink)
            .padding(.horizontal, 17)
            .padding(.vertical, 9)
            .background(isProminent ? Theme.ink : Theme.control, in: ButtonShape.compact)
    }
}

private extension View {
    func pressFeel(_ isPressed: Bool, isEnabled: Bool, reduceMotion: Bool) -> some View {
        scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(isPressed ? 0.8 : 1)
            .sensoryFeedback(.impact(weight: .light), trigger: isPressed) { _, pressed in pressed }
            .animation(Motion.press, value: isPressed)
            .animation(Motion.press, value: isEnabled)
    }
}

struct BusyLabel: View {
    let title: String
    let isBusy: Bool

    @State private var showsSpinner = false

    init(_ title: String, isBusy: Bool) {
        self.title = title
        self.isBusy = isBusy
    }

    var body: some View {
        ZStack {
            Text(title)
                .opacity(showsSpinner ? 0 : 1)
            ProgressView()
                .opacity(showsSpinner ? 1 : 0)
                .accessibilityHidden(true)
        }
        .onChange(of: isBusy, initial: true) { _, isBusy in
            withAnimation(isBusy ? Motion.late : Motion.fade) { showsSpinner = isBusy }
        }
    }
}

struct SectionLabel: View {
    let title: String
    var detail: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        layout {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                if !isStacked { Spacer(minLength: 0) }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(isStacked ? .leading : .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension String {
    var joiningLastWords: String {
        guard split(separator: " ").count > 2, hasSuffix(" you"), let space = lastIndex(of: " ") else { return self }
        return replacingCharacters(in: space...space, with: "\u{00A0}")
    }
}

struct DotText: View {
    let text: String
    let broken: String

    init(_ text: String) {
        self.text = text
        broken = text.replacing(" · ", with: "\n")
    }

    init(sentences text: String) {
        self.text = text
        broken = text.replacing(". ", with: ".\n")
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text).lineLimit(1)
            Text(broken)
        }
        .accessibilityLabel(text)
    }
}

struct DisclosureChevron: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !dynamicTypeSize.isAccessibilitySize {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.tertiary)
                .accessibilityHidden(true)
        }
    }
}

#if !os(watchOS)
private struct BlackPageBar: ViewModifier {
    @State private var isShown = false

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .toolbarColorScheme(isShown ? .dark : nil, for: .navigationBar)
                .onAppear { isShown = true }
        } else {
            content.background { ClearDarkBar() }
        }
    }
}

private struct ClearDarkBar: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            var page: UIViewController = self
            while let parent = page.parent, !(parent is UINavigationController) { page = parent }
            let ink = Theme.inkUI.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            let appearance = UINavigationBarAppearance()
            appearance.configureWithTransparentBackground()
            appearance.backButtonAppearance.normal.titleTextAttributes = [.foregroundColor: ink]
            let chevron = UIImage(
                systemName: "chevron.backward", withConfiguration: UIImage.SymbolConfiguration(weight: .semibold)
            )?.withTintColor(ink, renderingMode: .alwaysOriginal)
            appearance.setBackIndicatorImage(chevron, transitionMaskImage: chevron)
            page.navigationItem.standardAppearance = appearance
            page.navigationItem.scrollEdgeAppearance = appearance
            page.navigationItem.compactAppearance = appearance
            setDark(true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            setDark(false)
        }

        private func setDark(_ isDark: Bool) {
            guard let bar = navigationController?.navigationBar else { return }
            bar.overrideUserInterfaceStyle = isDark ? .dark : .unspecified
            bar.barStyle = isDark ? .black : .default
        }
    }
}
#endif

private struct PageEdge: ViewModifier {
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        if #available(iOS 18, watchOS 11, *) {
            content
                .onScrollGeometryChange(for: Bool.self) {
                    $0.contentOffset.y + $0.contentInsets.top > 8
                } action: { _, scrolled in
                    isScrolled = scrolled
                }
                .overlay(alignment: .top) { ScrolledEdge(isScrolled: isScrolled) }
                .hardSystemEdge(isScrolled: isScrolled)
        } else {
            content
        }
    }
}

private extension View {
    @ViewBuilder
    func hardSystemEdge(isScrolled: Bool) -> some View {
#if compiler(>=6.2)
        if #available(iOS 27, watchOS 27, *) {
            scrollEdgeEffectStyle(isScrolled ? .hard : .automatic, for: .top)
        } else if #available(iOS 26, watchOS 26, *) {
            scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            self
        }
#else
        self
#endif
    }
}

private struct BottomRoom: ViewModifier {
    @State private var hasHomeIndicator = true

    func body(content: Content) -> some View {
        content
            .padding(.bottom, hasHomeIndicator ? 8 : 16)
            .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.bottom > 0 } action: {
                hasHomeIndicator = $0
            }
    }
}

private struct ScrolledEdge: View {
    let isScrolled: Bool

    var body: some View {
        GeometryReader { proxy in
            let bar = proxy.safeAreaInsets.top
            let height = bar + 28
            LinearGradient(
                stops: [
                    .init(color: Theme.ground, location: 0),
                    .init(color: Theme.ground, location: (bar + 4) / height),
                    .init(color: Theme.ground.opacity(0), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: height)
            .offset(y: -bar)
        }
        .opacity(isScrolled ? 1 : 0)
        .animation(Motion.fade, value: isScrolled)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WinnerLight: View {
    var body: some View {
        RadialGradient(
            stops: [
                .init(color: Theme.spotlight.opacity(0.36), location: 0),
                .init(color: Theme.spotlight.opacity(0.15), location: 0.42),
                .init(color: Theme.spotlight.opacity(0), location: 1),
            ],
            center: .center,
            startRadius: 0,
            endRadius: 340
        )
        .frame(width: 680, height: 680)
        .allowsHitTesting(false)
    }
}

struct StageBackground: View {
    var light: UnitPoint?
    var strength = 0.30
    var radius: CGFloat = 210
    var base = Theme.stage

    var body: some View {
        base
            .overlay {
                if let light {
                    RadialGradient(
                        stops: [
                            .init(color: Theme.spotlight.opacity(strength), location: 0),
                            .init(color: Theme.spotlight.opacity(strength * 0.42), location: 0.42),
                            .init(color: Theme.spotlight.opacity(0), location: 1),
                        ],
                        center: light,
                        startRadius: 0,
                        endRadius: radius
                    )
                    .moving(Motion.sweep, value: light)
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    func themeLabel() -> some View {
        font(.themeLabel)
    }

    func themePanel(cornerRadius: CGFloat = Theme.cardRadius) -> some View {
        background(
            Theme.panel,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

#if !os(watchOS)
    func blackPageBar() -> some View { modifier(BlackPageBar()) }
#endif

    func pageEdge() -> some View { modifier(PageEdge()) }

    func pinnedHeader<Header: View>(
        height: Binding<CGFloat>? = nil, @ViewBuilder _ header: () -> Header
    ) -> some View {
        pageEdge()
            .safeAreaInset(edge: .top, spacing: 0) {
                header()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .padding(.bottom, 14)
                    .background { if #unavailable(iOS 18, watchOS 11) { Theme.ground } }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height?.wrappedValue = $0 }
            }
    }

    func blackPageEdge(isScrolled: Bool) -> some View {
        overlay(alignment: .top) { ScrolledEdge(isScrolled: isScrolled) }
    }

    func reportsScroll(_ isScrolled: Binding<Bool>) -> some View {
        onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -24 } action: {
            isScrolled.wrappedValue = $0
        }
    }

    func reportsPassingBar(_ hasPassed: Binding<Bool>) -> some View {
        onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY < 0 } action: {
            hasPassed.wrappedValue = $0
        }
    }

#if !os(watchOS)
    func barTitle(_ title: String, isShown: Bool, isOnBlack: Bool = false) -> some View {
        toolbar {
            ToolbarItem(placement: .principal) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(isOnBlack ? .white : Theme.ink)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .opacity(isShown ? 1 : 0)
                    .moving(Motion.fade, value: isShown)
                    .accessibilityHidden(true)
            }
        }
    }
#endif

    func onReachingView(_ action: @escaping () -> Void) -> some View {
        onGeometryChange(for: Bool.self) { card in
            let frame = card.frame(in: .scrollView), height = card.bounds(of: .scrollView)?.height ?? 0
            return frame.minY < height * 0.92 || frame.maxY <= height
        } action: { isVisible in
            if isVisible { action() }
        }
    }

    func bottomRoom() -> some View { modifier(BottomRoom()) }

    func pinnedFooter() -> some View {
        padding(.horizontal, 16)
            .padding(.top, 32)
            .bottomRoom()
            .frame(maxWidth: .infinity)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 28)
                    .allowsHitTesting(false)
                    Theme.ground
                }
                .ignoresSafeArea()
            }
    }

    func stage(
        light: UnitPoint? = nil,
        strength: Double = 0.30,
        radius: CGFloat = 210,
        cornerRadius: CGFloat = Theme.stageRadius
    ) -> some View {
        environment(\.colorScheme, .dark)
            .background { StageBackground(light: light, strength: strength, radius: radius) }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
