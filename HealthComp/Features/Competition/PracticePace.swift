import CompetitionCore
import SwiftUI

struct PracticePace: Identifiable {
    let id: OpponentDifficulty
    let tagline: String
    let bars: [CGFloat]

    static let options: [Self] = [
        .init(id: .chill, tagline: "A little under your usual. Starts slow.", bars: [8, 9, 10, 11, 12, 13, 14]),
        .init(id: .pacer, tagline: "Your usual week, steady every day.", bars: [18, 19, 18, 19, 18, 19, 18]),
        .init(id: .erratic, tagline: "Huge days and off days. Hard to read.", bars: [26, 6, 24, 10, 28, 5, 20]),
        .init(id: .beast, tagline: "Well above your usual, every day.", bars: [24, 25, 26, 26, 27, 28, 28]),
    ]

    var name: String { PracticeMatch.opponentDisplayName(for: id) }
}
