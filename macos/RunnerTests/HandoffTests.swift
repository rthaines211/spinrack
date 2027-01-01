import XCTest
@testable import SpinRack

@MainActor
final class HandoffTests: XCTestCase {
    func testOffersTheOpenComicAndTakesItBack() throws {
        let handoff = Handoff()
        handoff.show(["v": 1, "server": "abc", "comic": "U2FnYQ", "page": 3, "pages": 24, "title": "Saga #1"])
        let first = try XCTUnwrap(handoff.activity)
        XCTAssertEqual(first.activityType, "com.ryanhaines.gutter.reading")
        XCTAssertEqual(first.title, "Saga #1")
        XCTAssertEqual(first.userInfo?["page"] as? Int, 3)
        XCTAssertTrue(first.isEligibleForHandoff)
        XCTAssertFalse(first.isEligibleForSearch)
        XCTAssertFalse(first.isEligibleForPublicIndexing)

        handoff.show(["v": 1, "server": "abc", "comic": "U2FnYQ", "page": 4, "pages": 24, "title": "Saga #1"])
        XCTAssertTrue(handoff.activity === first)
        XCTAssertEqual(first.userInfo?["page"] as? Int, 4)

        handoff.clear()
        XCTAssertNil(handoff.activity)
    }
}
