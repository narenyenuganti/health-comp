import SwiftUI

struct CompetitionDayBar: View {
    let outcome: CompetitionDayOutcome
    var share: Double? = nil

    var body: some View {
        switch outcome {
        case .today:
            if let share {
                CompetitionSplitBar(share: share, leading: Theme.youFill, trailing: Theme.ink, gap: 2)
            } else {
                SlantedBar().fill(Theme.ink.opacity(0.34))
            }
        case .upcoming:
            SlantedBar().fill(Theme.ink.opacity(0.16))
        case .noData:
            HatchBar()
        case .won:
            SlantedBar().fill(Theme.youFill)
        case .lost:
            SlantedBar().fill(Theme.ink)
        case .tied:
            SlantedBar().fill(Theme.tertiary)
        }
    }
}

struct CompetitionSplitBar: View {
    let share: Double
    let leading: Color
    let trailing: Color
    var gap: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            let room = max(0, proxy.size.width - gap)
            HStack(spacing: gap) {
                SlantedBar().fill(leading).frame(width: room * share)
                SlantedBar().fill(trailing)
            }
        }
        .moving(Motion.settle, value: share)
    }
}

struct CompetitionMatchStrip<Bar: View>: View {
    let match: CompetitionWidgetSnapshot.Match
    let date: Date
    let height: CGFloat
    let spacing: CGFloat
    @ViewBuilder let decorate: (Int, CompetitionDayOutcome, CompetitionDayBar) -> Bar

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Array(match.dayOutcomes(at: date).enumerated()), id: \.offset) { index, outcome in
                decorate(index, outcome, CompetitionDayBar(outcome: outcome, share: todayShare))
                    .frame(height: height)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var todayShare: Double? {
        guard case let .live(day) = match.state(at: date),
              match.userDayPoints.indices.contains(day - 1),
              match.opponentDayPoints.indices.contains(day - 1)
        else { return nil }
        let you = match.userDayPoints[day - 1] ?? 0
        let them = match.opponentDayPoints[day - 1] ?? 0
        return you + them > 0 ? you / (you + them) : nil
    }
}

extension CompetitionMatchStrip where Bar == CompetitionDayBar {
    init(match: CompetitionWidgetSnapshot.Match, date: Date, height: CGFloat, spacing: CGFloat) {
        self.init(match: match, date: date, height: height, spacing: spacing) { _, _, bar in bar }
    }
}

struct HatchFill: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX + 0.5
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            x += 3
        }
        return path
    }
}

struct HatchBar: View {
    var body: some View {
        HatchFill()
            .stroke(Theme.faint, lineWidth: 1)
            .clipShape(SlantedBar())
    }
}

struct CompetitionRing: Equatable {
    let color: Color
    let progress: Double
}
