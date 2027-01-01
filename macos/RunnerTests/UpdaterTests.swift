import XCTest
@testable import SpinRack

final class UpdaterTests: XCTestCase {
    func testPublicKey() {
        XCTAssertTrue(Updater.isPublicKey(Data(repeating: 7, count: 32).base64EncodedString()))
        XCTAssertFalse(Updater.isPublicKey(Data(repeating: 7, count: 64).base64EncodedString()))
        XCTAssertFalse(Updater.isPublicKey(""))
        XCTAssertFalse(Updater.isPublicKey("not a key"))
        XCTAssertFalse(Updater.isPublicKey(nil))
    }

    func testMenuTitle() {
        XCTAssertEqual(Updater.menuTitle(available: nil), "Check for Updates…")
        XCTAssertEqual(Updater.menuTitle(available: "1.2.0"), "Update to LCS 1.2.0…")
    }

    func testSettings() {
        XCTAssertEqual(Updater.settings(automatic: true, last: nil) as NSDictionary, ["automatic": true])
        XCTAssertEqual(Updater.settings(automatic: false, last: Date(timeIntervalSince1970: 5)) as NSDictionary,
                       ["automatic": false, "lastCheck": 5000])
    }

    /// Not on top of first run: only once that is done, or for an LCS from before it.
    func testAsksOnceFirstRunIsDone() {
        let name = "lcs-updater-tests", prefs = UserDefaults(suiteName: name)!
        defer { prefs.removePersistentDomain(forName: name) }
        XCTAssertTrue(Updater.mayAskToCheck(prefs))
        prefs.set("ipad", forKey: "flutter.mac_first_run_step")
        XCTAssertFalse(Updater.mayAskToCheck(prefs))
        prefs.set(true, forKey: "flutter.mac_first_run_done")
        XCTAssertTrue(Updater.mayAskToCheck(prefs))
    }

    func testSharePlace() {
        let page = NSRect(x: 0, y: 0, width: 400, height: 300)
        XCTAssertEqual(ServerChannel.place([10, 20, 80, 30], in: page, flipped: true), NSRect(x: 10, y: 20, width: 80, height: 30))
        XCTAssertEqual(ServerChannel.place([10, 20, 80, 30], in: page, flipped: false), NSRect(x: 10, y: 250, width: 80, height: 30))
    }

    /// Installed copies only ever ask this address, and only take signed answers.
    func testFeed() {
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertEqual(info["SUFeedURL"] as? String,
                       "https://github.com/rthaines211/spinrack/releases/latest/download/appcast.xml")
        XCTAssertEqual(info["SURequireSignedFeed"] as? Bool, true)
        XCTAssertEqual(info["SUVerifyUpdateBeforeExtraction"] as? Bool, true)
    }
}
