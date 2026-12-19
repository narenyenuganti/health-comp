import CompetitionCore
import SwiftUI

struct PracticePace: Identifiable {
    let id: OpponentDifficulty
    let tagline: String
    let bars: [CGFloat]
    let tint: Color

    static let options: [Self] = [
        .init(id: .chill, tagline: "A little under your usual. Starts slow.", bars: [8, 9, 10, 11, 12, 13, 14],
              tint: Color(hex: 0x64BBE7)),
        .init(id: .pacer, tagline: "Your usual week, steady every day.", bars: [18, 19, 18, 19, 18, 19, 18],
              tint: Color(hex: 0xB1A0FF)),
        .init(id: .erratic, tagline: "Huge days and off days. Hard to read.", bars: [26, 6, 24, 10, 28, 5, 20],
              tint: Color(hex: 0x91D7A1)),
        .init(id: .beast, tagline: "Well above your usual, every day.", bars: [24, 25, 26, 26, 27, 28, 28],
              tint: Color(hex: 0xFF8394)),
    ]

    var name: String { PracticeMatch.opponentDisplayName(for: id) }
}

struct PracticePaceArt: View {
    let pace: PracticePace

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                pace.tint
                SlantedBar()
                    .fill(.white.opacity(0.17))
                    .frame(width: proxy.size.width * 0.52)
                PracticePaceBars(heights: pace.bars)
                    .fill(.black.opacity(0.84))
                    .frame(width: side * 0.77, height: side * 0.69)
            }
            .clipped()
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
