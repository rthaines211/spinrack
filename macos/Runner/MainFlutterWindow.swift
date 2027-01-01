import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow {
  private(set) var serverChannel: ServerChannel?
  private var panelBridge: PanelBridge?

  override func awakeFromNib() {
    // No Dart under XCTest: its keychain reads would prompt and hang the test host.
    if AppDelegate.underTest { super.awakeFromNib(); return }
    let flutterViewController = FlutterViewController()
    // The desktop library layouts need room: 960x640 minimum.
    let minSize = NSSize(width: 960, height: 640)
    self.contentViewController = flutterViewController
    self.contentMinSize = minSize
    self.setFrame(
      Self.openingFrame(
        saved: UserDefaults.standard.string(forKey: Self.frameKey).map(NSRectFromString),
        screens: NSScreen.screens.map(\.visibleFrame), least: minSize),
      display: true)
    rememberPlace()

    RegisterGeneratedPlugins(registry: flutterViewController)
    serverChannel = ServerChannel(messenger: flutterViewController.engine.binaryMessenger, supervisor: .shared)
    serverChannel?.catchDrops(over: flutterViewController.view)
    // Guided view: the iOS Core ML panel model, same `app.comic_reader/panels` channel.
    panelBridge = PanelBridge(messenger: flutterViewController.engine.binaryMessenger)

    // Two-finger double tap: the reader toggles fit and 100% at that point.
    let readerChannel = FlutterMethodChannel(
      name: "app.spinrack/reader", binaryMessenger: flutterViewController.engine.binaryMessenger)
    smartMagnifyMonitor = NSEvent.addLocalMonitorForEvents(matching: .smartMagnify) {
      [weak self, weak flutterViewController] event in
      if let self, event.window === self, let view = flutterViewController?.view {
        let p = view.convert(event.locationInWindow, from: nil)
        let y = view.isFlipped ? p.y : view.bounds.height - p.y
        readerChannel.invokeMethod("smartZoom", arguments: ["x": Double(p.x), "y": Double(y)])
      }
      return event
    }

    handoff = Handoff(messenger: flutterViewController.engine.binaryMessenger)

    // Swipes between pages (Dart's `SwipeBack`): Flutter hears two fingers itself and asks
    // here whether they may; three fingers come as one event that Flutter doesn't know.
    let swipeChannel = FlutterMethodChannel(
      name: "app.spinrack/swipe", binaryMessenger: flutterViewController.engine.binaryMessenger)
    swipeChannel.setMethodCallHandler { call, result in
      guard call.method == "twoFingers" else { return result(FlutterMethodNotImplemented) }
      result(NSEvent.isSwipeTrackingFromScrollEventsEnabled)
    }
    swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .swipe) { [weak self] event in
      if let self, event.window === self, let way = Self.swipe(deltaX: event.deltaX) {
        swipeChannel.invokeMethod("swiped", arguments: way)
      }
      return event
    }

    // Closed, minimised, on another desktop or covered: the reader stops its clock and lets
    // the screen sleep. Flutter's own "hidden" is about the whole app, which the menu bar
    // item keeps visible.
    self.readerChannel = readerChannel
    // Copy Page and Save Page…, with the page's own file as LCS sent it.
    readerChannel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      switch call.method {
      case "isFullScreen": return result(self.styleMask.contains(.fullScreen))
      case "toggleFullScreen":
        self.toggleFullScreen(nil)
        return result(nil)
      default: break
      }
      guard let args = call.arguments as? [String: Any],
        let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data
      else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "copyPage": result(Self.copy(page: bytes, to: .general))
      case "savePage": self.save(page: bytes, as: args["name"] as? String ?? "Page.jpg", result)
      default: result(FlutterMethodNotImplemented)
      }
    }
    for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(visibilityChanged), name: name, object: self)
    }

    // The page's colours continue into the title bar (Dart's `MacTitleBar`).
    // The content still starts below it, so the bar drags as usual.
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    let windowChannel = FlutterMethodChannel(
      name: "app.spinrack/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    windowChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "reduceMotion" {
        return result(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
      }
      if call.method == "increaseContrast" {
        return result(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
      }
      if call.method == "menuTicks" {
        self?.menuTicks = call.arguments as? [String] ?? []
        return result(nil)
      }
      if call.method == "launched" {
        LaunchClock.mark("page code")
        return result(nil)
      }
      if call.method == "usable" {
        if let line = LaunchClock.finish() { ServerSupervisor.shared.note(line) }
        AppDelegate.afterOpening()
        return result(nil)
      }
      if call.method == "title" {
        self?.say(comic: call.arguments as? String)
        return result(nil)
      }
      guard call.method == "titleBar", let args = call.arguments as? [String: Any] else {
        return result(FlutterMethodNotImplemented)
      }
      self?.paintTitleBar(args)
      result(nil)
    }
    self.windowChannel = windowChannel
    // Flutter doesn't tell of these on the Mac.
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(displayOptionsChanged),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)

    NotificationCenter.default.addObserver(
      self, selector: #selector(menuBarOpened), name: NSMenu.didBeginTrackingNotification,
      object: nil)

    super.awakeFromNib()
  }

  /// LCS's own name, as the nib has it.
  private lazy var ownTitle = title

  /// Names the window after the open comic, for the Window menu, Mission Control and
  /// VoiceOver (the title bar shows no words); nil or empty is LCS's own name again.
  func say(comic: String?) {
    let own = ownTitle  // read before the first change
    title = Self.title(comic: comic, own: own)
  }

  static func title(comic: String?, own: String) -> String {
    let name = (comic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return name.isEmpty ? own : name
  }

  /// The View menu's items that have a tick (Dart's `menuTicks`).
  private var menuTicks: [String] = []
  private var windowChannel: FlutterMethodChannel?
  private var readerChannel: FlutterMethodChannel?

  @objc private func displayOptionsChanged() {
    windowChannel?.invokeMethod(
      "reduceMotion", arguments: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    windowChannel?.invokeMethod(
      "increaseContrast",
      arguments: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
  }

  // MARK: where the window was

  static let frameKey = "windowFrame"
  private var fillsScreen = false

  /// Where the window opens: where it was left while its title bar can still be
  /// grabbed there, or else in the middle of the first of `screens` (their
  /// parts without menu bar and Dock).
  static func openingFrame(saved: NSRect?, screens: [NSRect], least: NSSize) -> NSRect {
    let first = screens.first ?? NSRect(x: 0, y: 0, width: 1280, height: 832)
    var frame = NSRect(x: 0, y: 0, width: 1280, height: 832)
    var screen = first
    var stays = false
    if let saved, saved.width >= least.width, saved.height >= least.height {
      frame = saved
      let bar = NSRect(x: saved.minX, y: saved.maxY - 28, width: saved.width, height: 28)
      if let on = screens.first(where: {
        let seen = $0.intersection(bar)
        return seen.width >= 100 && seen.height >= 14
      }) {
        screen = on
        stays = true
      }
    }
    // The title bar stays where it is when the screen has become smaller.
    let top = frame.maxY
    frame.size.width = max(least.width, min(frame.width, screen.width))
    frame.size.height = max(least.height, min(frame.height, screen.height))
    frame.origin.y = top - frame.height
    if !stays {
      frame.origin.x = (screen.midX - frame.width / 2).rounded()
      // The top is what must be in reach on a small screen.
      frame.origin.y = min(
        (screen.midY - frame.height / 2).rounded(), screen.maxY - frame.height)
    }
    return frame
  }

  /// Saved as it moves, so that it's kept however LCS ends. Not while it fills
  /// the screen: a window comes back as a window.
  private func rememberPlace() {
    let center = NotificationCenter.default
    for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
      center.addObserver(self, selector: #selector(placeChanged), name: name, object: self)
    }
    center.addObserver(
      self, selector: #selector(entersFullScreen), name: NSWindow.willEnterFullScreenNotification,
      object: self)
    center.addObserver(
      self, selector: #selector(leftFullScreen), name: NSWindow.didExitFullScreenNotification,
      object: self)
    center.addObserver(
      self, selector: #selector(enteredFullScreen), name: NSWindow.didEnterFullScreenNotification,
      object: self)
  }

  @objc private func placeChanged() {
    if fillsScreen || styleMask.contains(.fullScreen) { return }
    UserDefaults.standard.set(NSStringFromRect(frame), forKey: Self.frameKey)
  }

  @objc private func entersFullScreen() { fillsScreen = true }

  @objc private func enteredFullScreen() {
    readerChannel?.invokeMethod("fullScreen", arguments: true)
  }

  @objc private func leftFullScreen() {
    fillsScreen = false
    placeChanged()
    readerChannel?.invokeMethod("fullScreen", arguments: false)
  }

  /// Puts a page's picture on the clipboard, for any app that takes one. False
  /// when macOS can't read it.
  static func copy(page: Data, to pasteboard: NSPasteboard) -> Bool {
    guard let image = NSImage(data: page), image.isValid else { return false }
    pasteboard.clearContents()
    return pasteboard.writeObjects([image])
  }

  /// Asks where to keep a page. Answers whether it was saved: false is Cancel.
  private func save(page: Data, as name: String, _ result: @escaping FlutterResult) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = name
    if let type = UTType(filenameExtension: (name as NSString).pathExtension) {
      panel.allowedContentTypes = [type]
    }
    panel.canCreateDirectories = true
    FilePanel.show(panel) { chosen in
      guard chosen, let url = panel.url else { return result(false) }
      do {
        try page.write(to: url, options: .atomic)
        result(true)
      } catch {
        result(FlutterError(code: "savePage", message: error.localizedDescription, details: nil))
      }
    }
  }

  @objc private func visibilityChanged(_ note: Notification) {
    let visible = note.name == NSWindow.didBecomeKeyNotification || occlusionState.contains(.visible)
    seen(visible)
  }

  /// Tells the reader, the window's own checks of the server, and the Mac's side of LCS.
  func seen(_ visible: Bool) {
    readerChannel?.invokeMethod("visible", arguments: visible)
    windowChannel?.invokeMethod("visible", arguments: visible)
    if !AppDelegate.underTest { ServerSupervisor.shared.sees(.window, visible) }
  }

  /// Flutter's menus don't validate their items, so AppKit never renames
  /// "Enter Full Screen". Done as the menu bar opens, since Dart rebuilds it.
  @objc private func menuBarOpened(_ note: Notification) {
    Self.nameFullScreenItem(in: NSApp.mainMenu, fullScreen: styleMask.contains(.fullScreen))
    Self.tick(menuTicks, in: NSApp.mainMenu)
  }

  /// Flutter's menu items have no tick of their own. One in a menu in View is
  /// named with that menu: "Sort By/Name".
  static func tick(_ titles: [String], in menu: NSMenu?) {
    let view = menu?.items.first { ($0.submenu?.title ?? $0.title) == "View" }?.submenu
    for item in view?.items ?? [] {
      item.state = titles.contains(item.title) ? .on : .off
      guard let inner = item.submenu else { continue }
      for choice in inner.items {
        choice.state = titles.contains("\(inner.title)/\(choice.title)") ? .on : .off
      }
    }
  }

  static func nameFullScreenItem(in menu: NSMenu?, fullScreen: Bool) {
    for item in menu?.items ?? [] {
      if item.action == #selector(NSWindow.toggleFullScreen(_:)) {
        item.title = fullScreen ? "Exit Full Screen" : "Enter Full Screen"
      }
      nameFullScreenItem(in: item.submenu, fullScreen: fullScreen)
    }
  }

  /// `split` points of `left` at the leading edge, `right` after it. A
  /// transparent title bar shows the window's background.
  private func paintTitleBar(_ args: [String: Any]) {
    func color(_ key: String) -> NSColor {
      let argb = (args[key] as? NSNumber)?.uint32Value ?? 0xFF00_0000
      return NSColor(
        srgbRed: CGFloat((argb >> 16) & 0xFF) / 255, green: CGFloat((argb >> 8) & 0xFF) / 255,
        blue: CGFloat(argb & 0xFF) / 255, alpha: 1)
    }
    let split = (args["split"] as? NSNumber)?.doubleValue ?? 0
    let left = color("left")
    let right = color("right")
    // The bar's own controls follow the page, not the system setting.
    appearance = NSAppearance(named: args["dark"] as? Bool == true ? .darkAqua : .aqua)
    guard split > 0 else {
      backgroundColor = right
      return
    }
    // A pattern starts at the window's left edge. This one is wider than any
    // window, so it never repeats.
    let pattern = NSImage(size: NSSize(width: 16384, height: 8), flipped: false) { rect in
      right.setFill()
      rect.fill()
      left.setFill()
      NSRect(x: 0, y: 0, width: split, height: rect.height).fill()
      return true
    }
    backgroundColor = NSColor(patternImage: pattern)
  }

  /// Where a three-finger swipe leads; nil for one up or down.
  static func swipe(deltaX: CGFloat) -> String? {
    deltaX > 0 ? "back" : deltaX < 0 ? "forward" : nil
  }

  private var smartMagnifyMonitor: Any?
  private var handoff: Handoff?
  private var swipeMonitor: Any?

  deinit {
    if let swipeMonitor { NSEvent.removeMonitor(swipeMonitor) }
    if let smartMagnifyMonitor { NSEvent.removeMonitor(smartMagnifyMonitor) }
  }

  // Not released (releasedWhenClosed="NO"), so Flutter keeps running; without
  // a window the app lives only in the menu bar, with no Dock icon.
  override func close() {
    super.close()
    seen(false)
    // Dart lets go of the pictures it keeps for quick scrolling.
    windowChannel?.invokeMethod("windowClosed", arguments: nil)
    if AppDelegate.underTest { return }
    Reopening.windowIs(open: false, .standard)
    if !UserDefaults.standard.bool(forKey: ServerSupervisor.dockKey) { NSApp.setActivationPolicy(.accessory) }
    (NSApp.delegate as? AppDelegate)?.windowClosed()
  }
}
