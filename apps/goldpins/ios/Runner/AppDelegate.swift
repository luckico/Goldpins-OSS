import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let windowChannel = FlutterMethodChannel(
      name: "com.luckico.goldpins/window",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    windowChannel.setMethodCallHandler { call, result in
      guard call.method == "setAppearance" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let mode = call.arguments as? String ?? "system"
      let style: UIUserInterfaceStyle = switch mode {
      case "light": .light
      case "dark": .dark
      default: .unspecified
      }
      DispatchQueue.main.async {
        for scene in UIApplication.shared.connectedScenes {
          if let windowScene = scene as? UIWindowScene {
            for window in windowScene.windows {
              window.overrideUserInterfaceStyle = style
            }
          }
        }
      }
      result(nil)
    }
  }
}
