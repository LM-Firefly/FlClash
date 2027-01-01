import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    // The engine covers its empty view only with a launch storyboard, and this
    // app's launch screen is a plist dictionary.
    guard let controller = window?.rootViewController as? FlutterViewController else { return }
    let cover = UIView(frame: controller.view.bounds)
    cover.backgroundColor = .systemBackground
    controller.splashScreenView = cover
    controller.view.addSubview(cover)
  }
}
