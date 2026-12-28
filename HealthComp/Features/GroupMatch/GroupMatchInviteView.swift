import ComposableArchitecture
import SwiftUI

struct GroupMatchInviteView: View {
    let match: GroupMatchPresentation
    let store: StoreOf<GroupMatchFeature>

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @State private var confirmsDecline = false

    var body: some View {
        GroupMatchPage {
            GroupMatchLineupStage(
                match: match, title: host.isEmpty ? match.format.title : "\(host) challenged you", detail: detail
            )
            Text("Seven days. \(match.format.rule) Day 1 is the day after everyone accepts. Everyone in the match sees each other’s name, photo and daily rings.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            CompetitionMetricTagStrip(metrics: match.metrics)
            VStack(alignment: .leading, spacing: 12) {
                GroupMatchLineupPanels(match: match, identifier: "competition.group.invite.seat", title: "Who’s in")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("competition.group.invite.lineup")
        } actions: {
            if let line = store.state.failureLine(
                [.accept(match.id), .decline(match.id), .block(match.id)],
                otherwise: "Couldn’t complete that. Check your connection and try again."
            ) {
                GroupMatchErrorLine(line)
            }
            SleepCheckedButton(countsSleep: match.metrics.includesSleep, anyway: "Accept Anyway") {
                store.send(.commandTapped(.accept(match.id)))
            } label: {
                BusyLabel("Accept", isBusy: store.inFlight.contains(.accept(match.id)))
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isAnswering)
            .accessibilityIdentifier("competition.group.invite.accept")
            Button(role: .destructive) {
                confirmsDecline = true
            } label: {
                BusyLabel(
                    "Decline",
                    isBusy: store.inFlight.contains(.decline(match.id)) || store.inFlight.contains(.block(match.id))
                )
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(isAnswering)
            .accessibilityIdentifier("competition.group.invite.decline")
        }
        .navigationTitle("Challenge")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Decline this match?", isPresented: $confirmsDecline, titleVisibility: .visible) {
            Button("Decline Match", role: .destructive) {
                store.send(.commandTapped(.decline(match.id)))
            }
            .accessibilityIdentifier("competition.group.invite.decline.confirm")
            if !host.isEmpty {
                Button("Decline and Block \(host)", role: .destructive) {
                    store.send(.commandTapped(.block(match.id)))
                }
                .accessibilityIdentifier("competition.group.invite.decline-block")
            }
            Button("Keep Challenge", role: .cancel) {}
        } message: {
            Text("It won’t start for anyone. If you block \(host.isEmpty ? "the host" : host), they can’t challenge you again. To block or report anyone else, tap their name.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("competition.group.invite")
    }

    private var host: String {
        match.seats.first { $0.number == 1 }?.name ?? ""
    }

    private var isAnswering: Bool {
        store.inFlight.contains(.accept(match.id)) || store.inFlight.contains(.decline(match.id))
            || store.inFlight.contains(.block(match.id))
    }

    private var detail: String {
        guard case let .pending(_, createdAt, expiresAt?) = match.lifecycle else { return match.format.title }
        let moment = competitionMomentText(expiresAt, now: createdAt, locale: locale, timeZone: timeZone)
        return "\(match.format.title) · Answer by \(moment)"
    }
}
