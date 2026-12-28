// SPDX-License-Identifier: GPL-3.0-or-later
import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    guard #available(iOS 26.0, *),
          let window = window,
          let flutterVC = window.rootViewController as? FlutterViewController else {
      return
    }
    window.rootViewController = GoldpinsShellHostController(flutterViewController: flutterVC)
  }
}
