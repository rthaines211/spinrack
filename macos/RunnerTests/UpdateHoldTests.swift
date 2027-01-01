import XCTest
@testable import SpinRack

@MainActor
final class UpdateHoldTests: XCTestCase {
    func testWords() {
        XCTAssertNotNil(UpdateHold.words("reading"))
        XCTAssertNotNil(UpdateHold.words("scanning"))
        XCTAssertNil(UpdateHold.words(""))
        XCTAssertNil(UpdateHold.words(nil), "an older server, or none")
    }

    /// Sparkle asks by name, and goes on without asking when nobody answers to it.
    func testSparkleFindsIt() {
        XCTAssertTrue(Updater.shared.responds(
            to: NSSelectorFromString("updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:")))
    }

    func testQuietInstallsAtOnce() async {
        let done = expectation(description: "installed")
        let hold = UpdateHold(busy: { "" }, say: { _ in XCTFail("nothing to say"); return false })
        hold.hold { done.fulfill() }
        await fulfillment(of: [done], timeout: 2)
        XCTAssertFalse(hold.isHolding)
    }

    func testWaitsForTheReaderAndTheScan() async {
        var answers = ["reading", "reading", "scanning", ""]
        var said: [String] = []
        let done = expectation(description: "installed once")
        let hold = UpdateHold(busy: { answers.removeFirst() },
                              say: { said.append($0.title); return false }, every: 0.01)
        hold.hold {
            XCTAssertTrue(answers.isEmpty)
            done.fulfill()
        }
        XCTAssertTrue(hold.isHolding)
        await fulfillment(of: [done], timeout: 5)
        XCTAssertEqual(said, ["Someone is reading on another device"], "said once")
    }

    func testUpdateNow() async {
        let done = expectation(description: "installed")
        let hold = UpdateHold(busy: { "reading" }, say: { _ in true }, every: 60)
        hold.hold { done.fulfill() }
        await fulfillment(of: [done], timeout: 2)
    }

    func testAskedAgain() async {
        var now = false
        let told = expectation(description: "told"), done = expectation(description: "installed")
        let hold = UpdateHold(busy: { "scanning" }, say: { _ in
            if !now { told.fulfill() }
            return now
        }, every: 60)
        hold.hold { done.fulfill() }
        await fulfillment(of: [told], timeout: 2)
        now = true
        hold.askAgain()
        await fulfillment(of: [done], timeout: 2)
    }

    func testOnlyTheConnectLinkIsSent() {
        XCTAssertNotNil(ServerChannel.connectLink("lcs://connect?url=http%3A%2F%2F10.0.0.2%3A8081&password=k"))
        XCTAssertNil(ServerChannel.connectLink("https://example.com"))
        XCTAssertNil(ServerChannel.connectLink("lcs://other"))
        XCTAssertNil(ServerChannel.connectLink(""))
    }

    func testKeyFromTheServer() {
        XCTAssertEqual(MenuPanelModel.access(Data(#"{"id":"a","key":"lcs-abc"}"#.utf8), status: 201, password: "pw"), "lcs-abc")
        XCTAssertEqual(MenuPanelModel.access(Data(), status: 404, password: "pw"), "pw", "a server without keys")
        XCTAssertNil(MenuPanelModel.access(Data(), status: 500, password: "pw"))
        XCTAssertNil(MenuPanelModel.access(Data("{}".utf8), status: 201, password: "pw"))
    }
}
