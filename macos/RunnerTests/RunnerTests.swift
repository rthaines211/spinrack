import Cocoa
import XCTest
@testable import SpinRack

class RunnerTests: XCTestCase {

  @MainActor func testFullScreenItemSaysWhatItDoes() {
    let item = NSMenuItem(
      title: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
    let view = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
    view.submenu = NSMenu(title: "View")
    view.submenu?.addItem(item)
    let bar = NSMenu()
    bar.addItem(view)
    MainFlutterWindow.nameFullScreenItem(in: bar, fullScreen: true)
    XCTAssertEqual(item.title, "Exit Full Screen")
    MainFlutterWindow.nameFullScreenItem(in: bar, fullScreen: false)
    XCTAssertEqual(item.title, "Enter Full Screen")
    XCTAssertEqual(view.title, "View")
  }

  @MainActor func testCopyPagePutsAPictureOnTheClipboard() throws {
    let board = NSPasteboard(name: NSPasteboard.Name("app.spinrack.test"))
    defer { board.releaseGlobally() }
    // A 1x1 PNG.
    let png = try XCTUnwrap(Data(base64Encoded:
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
    XCTAssertTrue(MainFlutterWindow.copy(page: png, to: board))
    XCTAssertTrue(board.canReadObject(forClasses: [NSImage.self]))
    XCTAssertFalse(MainFlutterWindow.copy(page: Data("no".utf8), to: board))
    // What was there stays when there is nothing to copy.
    XCTAssertTrue(board.canReadObject(forClasses: [NSImage.self]))
  }

  @MainActor func testQuitAsksOnlyWhileServingAndOnlyThePerson() {
    for state in [ServerSupervisor.State.running, .scanning, .starting] {
      XCTAssertTrue(AppDelegate.asksBeforeQuit(state: state, byEvent: false))
      XCTAssertFalse(AppDelegate.asksBeforeQuit(state: state, byEvent: true))
    }
    XCTAssertFalse(AppDelegate.asksBeforeQuit(state: .stopped, byEvent: false))
    XCTAssertFalse(AppDelegate.asksBeforeQuit(state: .offline, byEvent: false))
  }

}
