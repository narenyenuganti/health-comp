import CompetitionCore
import XCTest
@testable import HealthComp

final class LocalCompetitionClientTests: XCTestCase {
    func testPublicationHubReplaysLatestRejectsDuplicatesAndCleansUpTermination() async throws {
        let hub = LocalCompetitionPublicationHub()
        hub.publish(makePublication(revision: 1))
        let stream = hub.stream()
        var iterator = stream.makeAsyncIterator()

        let replayedRevision = await iterator.next()?.publicationRevision
        XCTAssertEqual(replayedRevision, 1)
        hub.publish(makePublication(revision: 1))
        hub.publish(makePublication(revision: 0))
        hub.publish(makePublication(revision: 2))
        let nextRevision = await iterator.next()?.publicationRevision
        XCTAssertEqual(nextRevision, 2)

        let heldReader = Task {
            for await _ in hub.stream() {}
        }
        for _ in 0..<100 where hub.subscriberCount < 2 {
            await Task.yield()
        }
        XCTAssertEqual(hub.subscriberCount, 2)
        heldReader.cancel()
        _ = await heldReader.result
        hub.finish()
        for _ in 0..<100 where hub.subscriberCount != 0 {
            await Task.yield()
        }
        XCTAssertEqual(hub.subscriberCount, 0)
    }

    func testPublicationHubConcurrentDeliveryNeverRegressesRevision() async {
        for _ in 0..<20 {
            let hub = LocalCompetitionPublicationHub()
            let stream = hub.stream()
            let publications = (1...1_000).map {
                makePublication(revision: UInt64($0))
            }
            let reader = Task { () -> [UInt64] in
                var revisions: [UInt64] = []
                for await publication in stream {
                    revisions.append(publication.publicationRevision)
                }
                return revisions
            }

            DispatchQueue.concurrentPerform(iterations: 1_000) { index in
                hub.publish(publications[index])
            }
            hub.finish()
            let revisions = await reader.value

            XCTAssertEqual(
                revisions,
                revisions.sorted(),
                "Concurrent delivery must never publish a newer revision "
                    + "before an older one"
            )
            XCTAssertEqual(Set(revisions).count, revisions.count)
        }
    }

    func testPublicationHubRegistrationRaceNeverMissesLatestRevision() async {
        for _ in 0..<100 {
            let hub = LocalCompetitionPublicationHub()
            hub.publish(makePublication(revision: 1))
            let secondPublication = makePublication(revision: 2)
            let registration = Task.detached { hub.stream() }
            let publishing = Task.detached {
                hub.publish(secondPublication)
            }

            let stream = await registration.value
            await publishing.value
            hub.finish()
            var revisions: [UInt64] = []
            for await publication in stream {
                revisions.append(publication.publicationRevision)
            }

            XCTAssertEqual(revisions.last, 2)
            XCTAssertEqual(revisions, revisions.sorted())
        }
    }

    func testTestAndPreviewClientsReportThatTheyDoNothing() async {
        for client in [CompetitionClient.testValue, .previewValue] {
            var iterator = client.start().makeAsyncIterator()
            let publication = await iterator.next()
            XCTAssertEqual(publication?.dashboard.issues, [.unimplemented])
            await client.stop()
        }
    }

    private func makePublication(
        revision: UInt64
    ) -> LocalCompetitionPublication {
        LocalCompetitionPublication(
            publicationRevision: revision,
            dashboard: LocalCompetitionDashboard(
                competitions: [],
                awards: [],
                issues: [],
                hiddenTerminalCompetitionCount: 0
            )
        )
    }
}
