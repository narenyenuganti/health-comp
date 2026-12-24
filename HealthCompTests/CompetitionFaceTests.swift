#if DEBUG
import CompetitionCore
import os
import UIKit
import XCTest
@testable import HealthComp

final class CompetitionFaceTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testFacesFollowTheMatchesAndReloadOnlyWhenAFileChanges() async throws {
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let writer = CompetitionFaceWriter(directory: directory) { reloads.withLock { $0 += 1 } }
        let me = UUID(), sam = UUID(), friend = UUID()
        var images = ProfilePhotoImages(
            ownID: me, photos: [me: try photo(.red), sam: try photo(.blue), friend: try photo(.green)]
        )
        let own = CompetitionFaceFiles.name(CompetitionFaceFiles.you)
        let samID = CompetitionFaceFiles.id(for: sam)
        let theirs = CompetitionFaceFiles.name(samID)

        await writer.show(images)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path), "Nothing is written before the matches are known")
        await writer.use([samID])
        XCTAssertEqual(try files(), [own, theirs], "Only your picture and the people you play")
        XCTAssertEqual(reloads.withLock { $0 }, 1)

        await writer.show(images)
        await writer.use([samID])
        XCTAssertEqual(reloads.withLock { $0 }, 1, "The same photos write nothing")

        await writer.show(ProfilePhotoImages(ownID: me))
        XCTAssertEqual(try files(), [own, theirs], "A photo that has not loaded yet keeps its copy")
        XCTAssertEqual(reloads.withLock { $0 }, 1)

        images.photos[sam] = nil
        images.withoutPhoto = [sam]
        await writer.show(images)
        XCTAssertEqual(try files(), [own], "A photo that is gone leaves no copy")
        XCTAssertEqual(reloads.withLock { $0 }, 2)

        images.photos[sam] = try photo(.blue)
        images.withoutPhoto = []
        await writer.show(images)
        XCTAssertEqual(try files(), [own, theirs])
        await writer.use([])
        XCTAssertEqual(try files(), [own], "A person you no longer play leaves no copy")

        await writer.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        await writer.show(images)
        await writer.use([samID])
        XCTAssertEqual(try files(), [own, theirs], "Signing in again writes the same photos again")

        let face = CompetitionFaceFiles.image(samID, pixels: 63, in: directory)
        XCTAssertEqual(face?.size, CGSize(width: 63, height: 63), "A larger image shows as a grey block in a Live Activity")
    }

    func testFaceFileNamesCarryNoProfileIDAndNoPath() {
        let id = UUID()
        let name = CompetitionFaceFiles.name(CompetitionFaceFiles.id(for: id))
        XCTAssertFalse(name.lowercased().contains(id.uuidString.lowercased().prefix(8)))
        XCTAssertTrue(CompetitionFaceFiles.isName(name))
        XCTAssertTrue(CompetitionFaceFiles.isName("you.jpg"))
        for name in ["../you.jpg", "you.png", "a/b.jpg", "..jpg", "you.jpg.jpg"] {
            XCTAssertFalse(CompetitionFaceFiles.isName(name), name)
        }
    }

    func testEveryIntroPutsYouFirstAndNamesTheScoreboardsSeats() throws {
        let duel = VersusScene(CompetitionVersusIntroContent(
            id: CompetitionID(UUID()), you: "Alex", them: "Sam", yourTape: "2–1", theirTape: "1–2",
            holder: .them, headline: "Title on the line", dayLine: "Day 1 starts now"
        ))
        XCTAssertEqual(duel.sides.map(\.title), ["You", "Sam"])
        XCTAssertEqual(duel.sides.flatMap(\.people).map(\.id), ["you", "them"])
        XCTAssertEqual(duel.sides.flatMap(\.people).map(\.holdsBelt), [false, true])
        XCTAssertTrue(duel.isForTheBelt)

        let match = try XCTUnwrap(GroupMatchFixtures.routed(.versusDoubles))
        let content = try XCTUnwrap(groupMatchVersusIntroContent(match, source: .remoteParticipants))
        let doubles = VersusScene(content)
        XCTAssertEqual(doubles.sides.map(\.title), ["You and Priya", "Sam and Leo"])
        XCTAssertEqual(doubles.sides[0].people[0].id, match.viewerSeatID.uuidString)
        XCTAssertFalse(doubles.isForTheBelt, "The belt is one-on-one only")
    }

    private func files() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
    }

    private func photo(_ color: UIColor) throws -> ProfilePhoto {
        let size = CGSize(width: 512, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) {
            color.setFill()
            $0.fill(CGRect(origin: .zero, size: size))
        }
        return try XCTUnwrap(ProfilePhoto(jpeg: jpeg, version: UUID()))
    }
}
#endif
