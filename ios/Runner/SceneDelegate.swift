import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  /// A tap on a widget, or a comic opened with the app, that starts the app
  /// comes with the scene, and one while it runs comes to `openURLContexts`.
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    WidgetBridge.shared.open(connectionOptions.urlContexts)
    OpenedComics.shared.open(connectionOptions.urlContexts)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    WidgetBridge.shared.open(URLContexts)
    OpenedComics.shared.open(URLContexts)
  }
}
