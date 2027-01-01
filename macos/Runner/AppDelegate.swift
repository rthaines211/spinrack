import Cocoa
import FlutterMacOS

class AppDelegate: FlutterAppDelegate {
  /// Under XCTest the real app is only the test host: never touch the real
  /// server, its support dir or keychain item.
  static let underTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

  /// Everything has started, and nothing is being asked (ShortcutActions).
  private(set) static var isReady = false

  private var statusMenu: StatusMenu?
  private var folderService: FolderService?
  private var notifier: Notifier?
  @MainActor private lazy var closedTip = WindowClosedTip()
  /// Folders opened with the app arrive before didFinishLaunching; held until the
  /// LCS migration has looked, or it would see folders and skip the import.
  private var launchFolders: [URL]? = []
  /// A comic file LCS was started with, until there is a window to read it in.
  private var launchComic: URL?

  // No super calls: FlutterAppDelegate doesn't implement these two, and
  // calling super raises an exception AppKit swallows, silently skipping the rest.
  override func applicationDidFinishLaunching(_ notification: Notification) {
    if Self.underTest { return }
    LaunchClock.mark("app")
    // Before anything that runs its own loop: the event is only there now.
    let atLogin = Self.isLoginStart(NSAppleEventManager.shared().currentAppleEvent)
    // Back after a crash: as it was, and never over someone's work.
    let reopened = Reopening.isReopened
    if reopened { Reopening.count(.standard) }
    let quiet = atLogin || (reopened && !Reopening.windowWasOpen(.standard))
    if quiet {
      LaunchClock.skip()
      // No window over someone's work, no Dock icon. macOS may have brought the window back.
      if !UserDefaults.standard.bool(forKey: ServerSupervisor.dockKey) { NSApp.setActivationPolicy(.accessory) }
      mainFlutterWindow?.orderOut(nil)
      (mainFlutterWindow as? MainFlutterWindow)?.seen(false)
    }
    // Early: macOS opens LCS for it, and asks as soon as it can. The folders wait as all do.
    let service = FolderService { [weak self] in self?.addFromFinder($0) }
    folderService = service
    NSApp.servicesProvider = service
    if !TestCopy.isOne, !reopened, ApplicationMover.offer() { return NSApp.terminate(nil) }
    if OneCopy.handOver(quietly: atLogin || reopened) { return NSApp.terminate(nil) }
    // Not before the question: the xib doesn't show the window by itself.
    if !quiet {
      if reopened { mainFlutterWindow?.orderFront(nil) } else { mainFlutterWindow?.makeKeyAndOrderFront(nil) }
      Reopening.windowIs(open: true, .standard)
      LaunchClock.mark("window")
    }
    if reopened { ServerSupervisor.shared.note("LCS had stopped by itself and was opened again") }
    let openWindow: (MenuPanelModel.Place?) -> Void = { [weak self] place in
      guard let self else { return }
      if place != .scan { self.showMainWindow() }
      if let place { (self.mainFlutterWindow as? MainFlutterWindow)?.serverChannel?.open(place) }
    }
    statusMenu = StatusMenu(supervisor: .shared, openWindow: openWindow)
    notifier = Notifier(supervisor: .shared, openWindow: openWindow)
    // Once, before the first start: folder, port and password from the old LCS app.
    if !TestCopy.isOne {
      LCSMigration.run(supervisor: .shared, defaults: .standard, dirs: LCSMigration.oldSupportDirs,
                       oldPassword: { Keychain.password(service: LCSMigration.oldKeychainService) },
                       confirmQuitLCS: LCSMigration.askToQuitLCS)
    }
    let pending = launchFolders ?? []
    launchFolders = nil
    addFolders(pending)
    if let comic = launchComic { openComic(comic) }
    launchComic = nil
    // Started here, not from Dart, so the server runs before Flutter asks.
    ServerSupervisor.shared.boot()
    Self.isReady = true
    LaunchClock.mark("server asked to start")
    // What can wait until the window can be used; without a window, a moment later.
    DispatchQueue.main.asyncAfter(deadline: .now() + (quiet ? 1 : 5)) { Self.afterOpening() }
  }

  @MainActor private static var opened = false
  /// Started when the first page is on screen (MainFlutterWindow), or after a few seconds.
  @MainActor static func afterOpening() {
    if opened || underTest { return }
    opened = true
    OutOfBackups.keep()
    Keychain.nameItems(service: Keychain.appService)
    Updater.shared.start()
    startOverFailed()
  }

  @MainActor private static func startOverFailed() {
    guard let why = UserDefaults.standard.string(forKey: StartOver.failedKey) else { return }
    UserDefaults.standard.removeObject(forKey: StartOver.failedKey)
    let alert = NSAlert()
    alert.messageText = "LCS couldn't start over"
    alert.informativeText = "Your library and settings are as they were. \(why)"
    alert.runModal()
  }

  /// macOS says so in the event that starts the app.
  static func isLoginStart(_ event: NSAppleEventDescriptor?) -> Bool {
    event?.eventID == AEEventID(kAEOpenApplication)
      && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
  }

  /// Once: says that LCS goes on, and points at where it is.
  @MainActor func windowClosed() {
    // The icon has its place, and the window is gone, a moment later.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
      guard let self, self.mainFlutterWindow?.isVisible != true, let button = self.statusMenu?.button,
            WindowClosedTip.isDue(ServerSupervisor.shared.state, defaults: .standard) else { return }
      self.closedTip.show(under: button)
    }
  }

  @MainActor private func addFolders(_ urls: [URL]) {
    ServerChannel.addAndSay(urls, to: .shared)
  }

  override func applicationWillTerminate(_ notification: Notification) {
    // Quit never leaves the helper holding the port.
    if Self.underTest { return }
    Reopening.windowIs(open: false, .standard)
    ServerSupervisor.shared.stop(quitting: true)
  }

  /// Whether quitting asks first. Only for ⌘Q, the menus and the sidebar: a quit that
  /// arrives as an Apple event (logging out, shutting down, an update relaunching LCS, the
  /// Dock) must not be held up.
  static func asksBeforeQuit(state: ServerSupervisor.State, byEvent: Bool) -> Bool {
    if byEvent { return false }
    switch state {
    case .running, .scanning, .starting: return true
    case .stopped, .offline: return false
    }
  }

  // Quitting cuts every device off from this Mac; closing the window doesn't.
  // Not super: it asks Dart, which has nothing to say, and quits a second time, by then
  // no longer inside the Apple event.
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    let event = NSAppleEventManager.shared().currentAppleEvent
    let byEvent = event?.eventID == AEEventID(kAEQuitApplication)
    guard !Self.underTest,
          Self.asksBeforeQuit(state: ServerSupervisor.shared.state, byEvent: byEvent) else { return saveReading(sender) }
    let window = mainFlutterWindow?.isVisible == true
    let alert = NSAlert()
    alert.messageText = "Quit LCS?"
    alert.informativeText = window
      ? "Your iPad and iPhone can't read from this Mac while LCS is closed. Close the window instead, and LCS keeps running in the menu bar."
      : "Your iPad and iPhone can't read from this Mac until you open LCS again."
    if window { alert.addButton(withTitle: "Close Window") }
    alert.addButton(withTitle: "Quit")
    alert.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true) // from the menu bar item the app is in the background
    let answer = alert.runModal()
    if window, answer == .alertFirstButtonReturn {
      // Once the quit is off, or the window would still be closing under it.
      DispatchQueue.main.async { [weak self] in self?.mainFlutterWindow?.performClose(nil) }
      return .terminateCancel
    }
    return answer == (window ? .alertSecondButtonReturn : .alertFirstButtonReturn) ? saveReading(sender) : .terminateCancel
  }

  /// A comic open in the window saves its page and the reading time first. Dart answers in
  /// a moment (`didRequestAppExit` in reader_screen.dart); LCS quits after two seconds even
  /// if it doesn't. The server stops only after this, in applicationWillTerminate.
  private func saveReading(_ app: NSApplication) -> NSApplication.TerminateReply {
    guard !Self.underTest,
          let flutter = mainFlutterWindow?.contentViewController as? FlutterViewController else { return .terminateNow }
    var answered = false
    let quit: () -> Void = {
      if answered { return }
      answered = true
      app.reply(toApplicationShouldTerminate: true)
    }
    // Flutter's own channel and question, which Dart always listens to. Only asked here: the
    // engine keeps its handler for what Dart asks.
    FlutterMethodChannel(name: "flutter/platform", binaryMessenger: flutter.engine.binaryMessenger,
                         codec: FlutterJSONMethodCodec.sharedInstance())
      .invokeMethod("System.requestAppExit", arguments: nil) { _ in quit() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { quit() }
    return .terminateLater
  }

  // Closing the window keeps the server running behind the menu bar item.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  // Finder or Dock reopen while the window is closed.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag { showMainWindow() }
    return true
  }

  // Folders opened with the app (Finder "Open With", `open -a`) become comics folders, and a
  // comic file is read, whether it's in the library or not. One at a time: there is one reader.
  // Anything else still goes to Flutter's plugins.
  override func application(_ application: NSApplication, open urls: [URL]) {
    let isDir = { (u: URL) in (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    let others = urls.filter { !$0.isFileURL }
    if !others.isEmpty { super.application(application, open: others) }
    if Self.underTest { return }
    let dirs = urls.filter { $0.isFileURL && isDir($0) }
    if let comic = urls.first(where: { $0.isFileURL && !isDir($0) }) {
      if launchFolders != nil { launchComic = comic } else { openComic(comic) }
    }
    if launchFolders != nil { launchFolders! += dirs } else { addFolders(dirs) }
  }

  /// From Finder's menu, maybe with LCS nowhere on screen: the Server page shows that it worked.
  @MainActor private func addFromFinder(_ folders: [URL]) {
    showMainWindow()
    (mainFlutterWindow as? MainFlutterWindow)?.serverChannel?.open(.server)
    if launchFolders != nil { launchFolders! += folders } else { addFolders(folders) }
  }

  @MainActor private func openComic(_ file: URL) {
    showMainWindow()
    (mainFlutterWindow as? MainFlutterWindow)?.serverChannel?.openComic(file.path)
  }

  func showMainWindow() {
    Reopening.windowIs(open: true, .standard)
    NSApp.setActivationPolicy(.regular)
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
