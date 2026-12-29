import AVFoundation
import Flutter
import UIKit
import Vision
import VisionKit

/// Scans the QR code LCS shows (channel `app.comic_reader/scan`) with Apple's
/// own scanner, so there is no scanner package and no camera code here.
///
/// `scanCode`: shows the camera full screen and returns the first QR code's
/// text, or nil on Cancel. Dart decides whether the text is a server address
/// (`scannedServerUrl`). Errors: `denied` (camera access is off for the app)
/// and `unavailable` (no usable camera, or Screen Time blocks it).
/// `openSettings`: this app's page in Settings, where camera access is.
@MainActor
final class ServerCodeScanner: NSObject, DataScannerViewControllerDelegate {
  private let channel: FlutterMethodChannel
  /// Set while a scan is up; answered exactly once, by `finish`.
  private var pending: FlutterResult?
  private var scanner: DataScannerViewController?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.comic_reader/scan", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "scanCode":
        self?.scan(result)
      case "openSettings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func scan(_ result: @escaping FlutterResult) {
    guard pending == nil else {
      result(FlutterError(code: "busy", message: "The scanner is already open", details: nil))
      return
    }
    pending = result
    guard DataScannerViewController.isSupported else {
      finish(Self.unavailable)
      return
    }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      present()
    case .notDetermined:
      Task { @MainActor in
        if await AVCaptureDevice.requestAccess(for: .video) {
          self.present()
        } else {
          self.finish(Self.denied)
        }
      }
    case .denied:
      finish(Self.denied)
    default:
      finish(Self.unavailable)  // restricted (Screen Time): Settings can't turn it on
    }
  }

  private func present() {
    guard DataScannerViewController.isAvailable, let top = UIApplication.shared.topViewController else {
      finish(Self.unavailable)
      return
    }
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])],
      isGuidanceEnabled: true,
      isHighlightingEnabled: true
    )
    scanner.delegate = self
    scanner.title = "Scan the code in LCS"
    scanner.navigationItem.leftBarButtonItem = UIBarButtonItem(
      systemItem: .cancel,
      primaryAction: UIAction { [weak self] _ in self?.finish(nil) }
    )
    self.scanner = scanner
    let nav = UINavigationController(rootViewController: scanner)
    // Full screen, so Cancel is the only way out and `finish` always runs.
    nav.modalPresentationStyle = .fullScreen
    top.present(nav, animated: true) { [weak self] in
      do {
        try scanner.startScanning()
      } catch {
        self?.finish(Self.unavailable)
      }
    }
  }

  func dataScanner(
    _ dataScanner: DataScannerViewController,
    didAdd addedItems: [RecognizedItem],
    allItems: [RecognizedItem]
  ) {
    for case .barcode(let code) in addedItems {
      if let text = code.payloadStringValue {
        finish(text)
        return
      }
    }
  }

  func dataScanner(
    _ dataScanner: DataScannerViewController,
    becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
  ) {
    finish(Self.unavailable)
  }

  /// Closes the scanner if it is up, then answers Dart.
  private func finish(_ value: Any?) {
    guard let result = pending else { return }
    pending = nil
    guard let scanner else {
      result(value)
      return
    }
    self.scanner = nil
    scanner.stopScanning()
    scanner.dismiss(animated: true) { result(value) }
  }

  private static var denied: FlutterError {
    FlutterError(code: "denied", message: "Camera access is off", details: nil)
  }

  private static var unavailable: FlutterError {
    FlutterError(code: "unavailable", message: "The camera isn't available", details: nil)
  }
}

private extension UIApplication {
  /// What to present the scanner from: the key window's topmost view
  /// controller, nil when there is no window.
  var topViewController: UIViewController? {
    let windows = connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}
