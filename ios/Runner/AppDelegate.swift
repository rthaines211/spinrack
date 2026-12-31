import AudioToolbox
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var panelBridge: PanelBridge?
  private var pdfBridge: PdfBridge?
  private var filmBridge: FilmBridge?
  private var purchaseIntentBridge: PurchaseIntentBridge?
  private var serverCodeScanner: ServerCodeScanner?
  private var deviceLock: DeviceLock?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Set before launch finishes so a tap that cold-starts the app is delivered.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    PushBridge.shared.didRegister(deviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    NSLog("push: APNs registration failed: \(error)")
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    PushBridge.shared.didTap(screen: response.notification.request.content.userInfo["screen"] as? String)
    completionHandler()
  }

  private var pageSoundId: SystemSoundID = 0

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    panelBridge = PanelBridge(messenger: engineBridge.applicationRegistrar.messenger())
    pdfBridge = PdfBridge(messenger: engineBridge.applicationRegistrar.messenger())
    filmBridge = FilmBridge(messenger: engineBridge.applicationRegistrar.messenger())
    purchaseIntentBridge = PurchaseIntentBridge(messenger: engineBridge.applicationRegistrar.messenger())
    serverCodeScanner = ServerCodeScanner(messenger: engineBridge.applicationRegistrar.messenger())
    deviceLock = DeviceLock(messenger: engineBridge.applicationRegistrar.messenger())
    PushBridge.shared.attach(messenger: engineBridge.applicationRegistrar.messenger())
    WidgetBridge.shared.attach(messenger: engineBridge.applicationRegistrar.messenger())
    OpenedComics.shared.attach(messenger: engineBridge.applicationRegistrar.messenger())
    // Sleep timer -> Shortcuts app (shortcuts:// run-shortcut URL).
    FlutterMethodChannel(
      name: "app.comic_reader/open_url",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "open", let s = call.arguments as? String, let url = URL(string: s) else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.open(url) { result($0) }
    }
    // Downloads are re-fetchable: keep them (GBs) out of iCloud backup.
    // Excluding a directory excludes everything under it, so Dart flags each
    // server's directory and leaves imported comics (the local source) in.
    // The handler keeps the picker (and so its pending result) alive.
    let comicPicker = ComicPicker()
    FlutterMethodChannel(
      name: "app.comic_reader/files",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      // Free space as iOS counts it for user-initiated saves (it can purge
      // caches to make room), in bytes.
      if call.method == "freeSpace" {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        result(values?.volumeAvailableCapacityForImportantUsage.map { Int($0) })
        return
      }
      if call.method == "pageSound", let asset = call.arguments as? String {
        if self.pageSoundId == 0,
           let path = Bundle.main.path(forResource: FlutterDartProject.lookupKey(forAsset: asset), ofType: nil) {
          AudioServicesCreateSystemSoundID(URL(fileURLWithPath: path) as CFURL, &self.pageSoundId)
        }
        if self.pageSoundId != 0 { AudioServicesPlaySystemSound(self.pageSoundId) }
        result(nil)
        return
      }
      if comicPicker.handle(call, result) { return }
      // Arguments: a path (exclude it), or ["path": String, "exclude": Bool]
      // where false puts the directory back into the backup.
      let args = call.arguments as? [String: Any]
      let pathArg = (call.arguments as? String) ?? (args?["path"] as? String)
      guard call.method == "excludeFromBackup", let path = pathArg else {
        result(FlutterMethodNotImplemented)
        return
      }
      var url = URL(fileURLWithPath: path, isDirectory: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = (args?["exclude"] as? Bool) ?? true
      do {
        try url.setResourceValues(values)
        result(nil)
      } catch {
        result(FlutterError(code: "io", message: "\(error)", details: nil))
      }
    }
  }
}
