import Cocoa
import XCTest
@testable import SpinRack

class RunnerTests: XCTestCase {

  @MainActor func testFinderSelectsEveryComicThatIsThere() {
    let there: Set = ["/c/1.cbz", "/c/3.cbz"]
    func targets(_ paths: [String]) -> [String] {
      ServerChannel.finderTargets(paths) { there.contains($0) }.map(\.path)
    }
    XCTAssertEqual(targets(["/c/1.cbz", "/c/2.cbz", "/c/3.cbz"]), ["/c/1.cbz", "/c/3.cbz"])
    XCTAssertEqual(targets(["/c/2.cbz", "/d/9.cbz"]), ["/c"])
    XCTAssertEqual(targets([]), [])
  }

  @MainActor func testThreeFingerSwipes() {
    XCTAssertEqual(MainFlutterWindow.swipe(deltaX: 1), "back")
    XCTAssertEqual(MainFlutterWindow.swipe(deltaX: -1), "forward")
    XCTAssertNil(MainFlutterWindow.swipe(deltaX: 0))
  }

  @MainActor func testTheWindowIsNamedAfterTheOpenComic() {
    XCTAssertEqual(MainFlutterWindow.title(comic: "Saga #1", own: "LCS"), "Saga #1")
    XCTAssertEqual(MainFlutterWindow.title(comic: "", own: "LCS"), "LCS")
    XCTAssertEqual(MainFlutterWindow.title(comic: nil, own: "LCS"), "LCS")
  }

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

  @MainActor func testViewMenuTicks() {
    let view = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    view.submenu = NSMenu(title: "View")
    let single = NSMenuItem(title: "Single Page", action: nil, keyEquivalent: "1")
    let two = NSMenuItem(title: "Two Pages", action: nil, keyEquivalent: "2")
    let guided = NSMenuItem(title: "Guided View", action: nil, keyEquivalent: "4")
    for item in [single, two, guided] { view.submenu?.addItem(item) }
    let bar = NSMenu()
    bar.addItem(view)
    MainFlutterWindow.tick(["Single Page", "Guided View"], in: bar)
    XCTAssertEqual([single, two, guided].map(\.state), [.on, .off, .on])
    // No comic open: no ticks.
    MainFlutterWindow.tick([], in: bar)
    XCTAssertEqual([single, two, guided].map(\.state), [.off, .off, .off])
    // A menu in the menu: two of them can have an item of the same name.
    let choices = ["Cover Size", "Text Size"].map { title -> NSMenuItem in
      let sizes = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      sizes.submenu = NSMenu(title: title)
      view.submenu?.addItem(sizes)
      let large = NSMenuItem(title: "Large", action: nil, keyEquivalent: "")
      sizes.submenu?.addItem(large)
      return large
    }
    MainFlutterWindow.tick(["Two Pages", "Text Size/Large"], in: bar)
    XCTAssertEqual([single, two, guided].map(\.state), [.off, .on, .off])
    XCTAssertEqual(choices.map(\.state), [.off, .on])
  }

  @MainActor func testWindowOpensWhereItWas() {
    let least = NSSize(width: 960, height: 640)
    let main = NSRect(x: 0, y: 70, width: 1512, height: 875)
    let second = NSRect(x: 1512, y: 0, width: 2560, height: 1415)
    func open(_ saved: NSRect?, _ screens: [NSRect]) -> NSRect {
      MainFlutterWindow.openingFrame(saved: saved, screens: screens, least: least)
    }
    // The first time: in the middle of the main screen.
    XCTAssertEqual(open(nil, [main]), NSRect(x: 116, y: 92, width: 1280, height: 832))
    // As it was left, also on the second screen or partly outside one.
    let there = NSRect(x: 1700, y: 200, width: 1800, height: 1100)
    XCTAssertEqual(open(there, [main, second]), there)
    let partly = NSRect(x: 1300, y: 100, width: 1000, height: 700)
    XCTAssertEqual(open(partly, [main]), partly)
    // The second screen is gone: whole, on the one that's left.
    let back = open(there, [main])
    XCTAssertTrue(main.contains(back))
    XCTAssertEqual(back.size, main.size)
    // The title bar above every screen can't be grabbed.
    XCTAssertTrue(main.contains(open(NSRect(x: 0, y: 600, width: 1000, height: 700), [main])))
    // A smaller screen: the title bar stays, the window becomes shorter.
    let small = NSRect(x: 0, y: 0, width: 1280, height: 720)
    let fits = open(NSRect(x: 0, y: -280, width: 1400, height: 1000), [small])
    XCTAssertEqual(fits, NSRect(x: 0, y: 0, width: 1280, height: 720))
    // Nonsense in the preferences.
    XCTAssertEqual(open(.zero, [main]).size, NSSize(width: 1280, height: 832))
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
