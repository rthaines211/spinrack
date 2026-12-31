import Flutter
import LocalAuthentication
import UIKit

/// Face ID for locked series, and a cover over the app in the app switcher
/// (channel `app.comic_reader/lock`).
///
/// `authenticate` (argument: why, shown by Touch ID and the passcode screen):
/// Face ID or Touch ID, then the device passcode. Answers `ok`, `no` or
/// `noPasscode`.
/// `name`: what the device has, in words ("Face ID").
/// `coverWhenLeft` (Bool): cover the app when it goes to the background, before
/// iOS takes its picture for the app switcher. Flutter can't draw in time.
/// `uncover`: takes the cover off, once Dart has hidden what it should.
final class DeviceLock: NSObject {
  private let channel: FlutterMethodChannel
  private var coverWhenLeft = false
  private var covers: [UIView] = []

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.comic_reader/lock", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "authenticate":
        self?.authenticate(call.arguments as? String ?? "", result)
      case "name":
        result(Self.name())
      case "coverWhenLeft":
        self?.coverWhenLeft = call.arguments as? Bool ?? false
        result(nil)
      case "uncover":
        self?.uncover()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(left), name: UIScene.didEnterBackgroundNotification, object: nil)
    center.addObserver(
      self, selector: #selector(back), name: UIScene.didActivateNotification, object: nil)
  }

  private func authenticate(_ reason: String, _ result: @escaping FlutterResult) {
    let context = LAContext()
    // Not the biometrics-only policy: this one goes on to the passcode when
    // Face ID is off, not allowed for the app, or doesn't recognize the face.
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, error in
      DispatchQueue.main.async {
        if ok {
          result("ok")
        } else if (error as? LAError)?.code == .passcodeNotSet {
          result("noPasscode")
        } else {
          result("no")
        }
      }
    }
  }

  private static func name() -> String {
    let context = LAContext()
    // biometryType is only known after this.
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
      return "your passcode"
    }
    switch context.biometryType {
    case .faceID: return "Face ID"
    case .touchID: return "Touch ID"
    default: return "your passcode"
    }
  }

  @objc private func left() {
    guard coverWhenLeft, covers.isEmpty else { return }
    for scene in UIApplication.shared.connectedScenes {
      guard let scene = scene as? UIWindowScene else { continue }
      for window in scene.windows {
        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = .systemBackground
        window.addSubview(cover)
        covers.append(cover)
      }
    }
  }

  /// Dart takes the cover off. Should it never answer, the app must not stay
  /// blank.
  @objc private func back() {
    guard !covers.isEmpty else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      self?.uncover()
    }
  }

  private func uncover() {
    covers.forEach { $0.removeFromSuperview() }
    covers.removeAll()
  }
}
