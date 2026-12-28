import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    // Closing only hides the window; the Dock icon reopens it (AppDelegate).
    self.isReleasedWhenClosed = false

    // Unified transparent macOS titlebar so Flutter's Liquid Glass toolbar merges with the window chrome.
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    // Empty unified toolbar: makes the title bar as tall as the app's top bar (52 pt), so the
    // window buttons sit vertically centred on the same row as the Flutter toolbar content.
    let toolbar = NSToolbar(identifier: "GoldpinsToolbar")
    toolbar.showsBaselineSeparator = false
    self.toolbar = toolbar
    self.toolbarStyle = .unified
    self.titlebarSeparatorStyle = .none
    self.minSize = NSSize(width: 780, height: 560)

    let defaultSize = NSSize(width: 1200, height: 760)
    if let screen = self.screen ?? NSScreen.main {
      let visible = screen.visibleFrame
      let width = min(defaultSize.width, visible.width - 48)
      let height = min(defaultSize.height, visible.height - 48)
      let x = visible.origin.x + (visible.width - width) / 2
      let y = visible.origin.y + (visible.height - height) / 2
      self.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    } else {
      self.setContentSize(defaultSize)
      self.center()
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    let windowChannel = FlutterMethodChannel(
      name: "com.luckico.goldpins/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    windowChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setAppearance" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let mode = call.arguments as? String ?? "system"
      let appearance: NSAppearance?
      switch mode {
      case "light":
        appearance = NSAppearance(named: .aqua)
      case "dark":
        appearance = NSAppearance(named: .darkAqua)
      default:
        appearance = nil
      }
      NSApp.appearance = appearance
      self?.appearance = appearance
      result(nil)
    }

    let directUpdateChannel = FlutterMethodChannel(
      name: "com.luckico.goldpins/direct_update",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    directUpdateChannel.setMethodCallHandler { call, result in
      guard call.method == "openInstaller", let path = call.arguments as? String, !path.isEmpty else {
        result(FlutterMethodNotImplemented)
        return
      }
      let url = URL(fileURLWithPath: path)
      let ok = NSWorkspace.shared.open(url)
      result(ok)
    }

    super.awakeFromNib()
  }
}
