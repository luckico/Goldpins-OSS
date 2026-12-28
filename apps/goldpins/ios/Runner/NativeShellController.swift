// SPDX-License-Identifier: GPL-3.0-or-later
import CoreText
import Flutter
import UIKit

@available(iOS 26.0, *)
private final class GoldpinsContentViewController: UIViewController {
  var onLayout: (() -> Void)?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    view.isOpaque = false
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    onLayout?()
  }
}

@available(iOS 26.0, *)
private final class GoldpinsNavController: UINavigationController {
  var onLayout: (() -> Void)?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    setNavigationBarHidden(true, animated: false)
    setToolbarHidden(true, animated: false)
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    onLayout?()
  }
}

/// Renders glyphs from the bundled `MaterialSymbolsSharp.ttf` variable font into template UIImages
/// so native UIKit bars share the exact same icon set, weight, and fill states as Flutter views.
private enum GoldpinsMaterialIcons {
  private static let fontAssetPath = "assets/fonts/material-symbols/MaterialSymbolsSharp.ttf"

  private struct CacheKey: Hashable {
    let codePoint: UInt16
    let pointSize: Int
    let canvas: Int
    let fill: Bool
    let weight: Int
  }

  private static var cache: [CacheKey: UIImage] = [:]

  private static let baseCGFont: CGFont? = {
    let key = FlutterDartProject.lookupKey(forAsset: fontAssetPath)
    let candidates: [URL?] = [
      Bundle.main.url(forResource: key, withExtension: nil),
      Bundle.main.bundleURL
        .appendingPathComponent("Frameworks/App.framework/flutter_assets")
        .appendingPathComponent(fontAssetPath),
    ]
    for url in candidates.compactMap({ $0 }) {
      guard FileManager.default.fileExists(atPath: url.path),
            let provider = CGDataProvider(url: url as CFURL),
            let cgFont = CGFont(provider) else {
        continue
      }
      return cgFont
    }
    return nil
  }()

  private static func fourChar(_ s: String) -> NSNumber {
    var result: UInt32 = 0
    for byte in s.utf8.prefix(4) {
      result = (result << 8) | UInt32(byte)
    }
    return NSNumber(value: result)
  }

  static func image(
    codePoint: UInt16,
    fallbackSystemName: String,
    pointSize: CGFloat = 22.0,
    canvas: CGFloat = 24.0,
    fill: Bool = false,
    weight: CGFloat = 300.0
  ) -> UIImage? {
    let cacheKey = CacheKey(
      codePoint: codePoint,
      pointSize: Int((pointSize * 10).rounded()),
      canvas: Int((canvas * 10).rounded()),
      fill: fill,
      weight: Int(weight.rounded())
    )
    if let hit = cache[cacheKey] {
      return hit
    }

    if let rendered = renderGlyph(
      codePoint: codePoint,
      pointSize: pointSize,
      canvas: canvas,
      fill: fill,
      weight: weight
    ) {
      cache[cacheKey] = rendered
      return rendered
    }

    let config = UIImage.SymbolConfiguration(
      pointSize: pointSize * 0.72,
      weight: fill ? .medium : .regular,
      scale: .medium
    )
    return UIImage(systemName: fallbackSystemName, withConfiguration: config)?
      .withRenderingMode(.alwaysTemplate)
  }

  private static func renderGlyph(
    codePoint: UInt16,
    pointSize: CGFloat,
    canvas: CGFloat,
    fill: Bool,
    weight: CGFloat
  ) -> UIImage? {
    guard let baseFont = baseCGFont else { return nil }
    let variations: [NSNumber: NSNumber] = [
      fourChar("FILL"): NSNumber(value: fill ? 1.0 : 0.0),
      fourChar("wght"): NSNumber(value: Double(weight)),
      fourChar("GRAD"): NSNumber(value: 0.0),
      fourChar("opsz"): NSNumber(value: Double(pointSize)),
    ]
    let baseCTFont = CTFontCreateWithGraphicsFont(baseFont, pointSize, nil, nil)
    let varDesc = CTFontDescriptorCreateWithAttributes(
      [kCTFontVariationAttribute: variations] as CFDictionary
    )
    let ctFont = CTFontCreateCopyWithAttributes(baseCTFont, pointSize, nil, varDesc)

    var char: UniChar = codePoint
    var glyph: CGGlyph = 0
    guard CTFontGetGlyphsForCharacters(ctFont, &char, &glyph, 1), glyph != 0 else {
      return nil
    }

    var bbox = CGRect.zero
    CTFontGetBoundingRectsForGlyphs(ctFont, .default, &glyph, &bbox, 1)
    guard !bbox.isEmpty else { return nil }

    let size = CGSize(width: canvas, height: canvas)
    let format = UIGraphicsImageRendererFormat()
    format.opaque = false
    format.scale = 0

    let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
      let cg = ctx.cgContext
      cg.saveGState()
      // Flip to standard CoreText coordinates (origin bottom-left, +Y up).
      cg.translateBy(x: 0, y: canvas)
      cg.scaleBy(x: 1, y: -1)
      cg.setFillColor(UIColor.black.cgColor)

      let maxDim = max(bbox.width, bbox.height)
      let limit = canvas - 2.0
      let scale = maxDim > limit ? (limit / maxDim) : 1.0

      if scale < 1.0 {
        let scaledW = bbox.width * scale
        let scaledH = bbox.height * scale
        let dx = (canvas - scaledW) / 2.0 - bbox.origin.x * scale
        let dy = (canvas - scaledH) / 2.0 - bbox.origin.y * scale
        cg.translateBy(x: dx, y: dy)
        cg.scaleBy(x: scale, y: scale)
        var origin = CGPoint.zero
        CTFontDrawGlyphs(ctFont, &glyph, &origin, 1, cg)
      } else {
        var origin = CGPoint(
          x: (canvas - bbox.width) / 2.0 - bbox.origin.x,
          y: (canvas - bbox.height) / 2.0 - bbox.origin.y
        )
        CTFontDrawGlyphs(ctFont, &glyph, &origin, 1, cg)
      }
      cg.restoreGState()
    }
    return img.withRenderingMode(.alwaysTemplate)
  }
}

/// Root host controller for iOS 26/27:
/// Always hosts a single native `UITabBarController` (`.tabBar`) so UIKit owns the floating tab bar
/// across every posture (standard iPhone, iPad, and iPhone Duo vertical-bar edges).
@available(iOS 26.0, *)
final class GoldpinsShellHostController: UIViewController, UITabBarControllerDelegate {
  static let channelName = "com.luckico.goldpins/native_shell"

  let flutterViewController: FlutterViewController
  private var channel: FlutterMethodChannel?

  private let tabController = UITabBarController()
  private var tabNavControllers: [String: GoldpinsNavController] = [:]
  private var tabContentVCs: [String: GoldpinsContentViewController] = [:]
  private var tabsByID: [String: UITab] = [:]

  private struct DestinationSpec {
    let id: String
    let title: String
    let codePoint: UInt16
    let fallbackSymbol: String
  }

  private let destinationSpecs: [DestinationSpec] = [
    DestinationSpec(id: "modules", title: "Modules", codePoint: 0xe9b0, fallbackSymbol: "square.grid.2x2"),
    DestinationSpec(id: "cheats", title: "Cheats", codePoint: 0xe021, fallbackSymbol: "gamecontroller"),
    DestinationSpec(id: "settings", title: "Settings", codePoint: 0xe429, fallbackSymbol: "slider.horizontal.3"),
  ]
  private var destinationOrder: [String] { destinationSpecs.map(\.id) }

  private var currentMode = "hub"
  private var currentDestination = "modules"
  private var currentWorkspaceTab = 0
  private var currentState: [String: Any] = [:]
  private var isSyncingSelection = false
  private var pendingMetricsSync = false
  private var lastMetricsPayload = ""

  init(flutterViewController: FlutterViewController) {
    self.flutterViewController = flutterViewController
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground

    setupTabController()
    mountTabController()
    setupChannel()
    embedFlutterInActiveContent()
    applyNavigationChrome()

    if #available(iOS 27.1, *) {
      registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) { (self: Self, _) in
        self.applyNavigationChrome()
        self.scheduleMetricsSync()
      }
    }
    registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { (self: Self, _) in
      self.applyNavigationChrome()
      self.scheduleMetricsSync()
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    scheduleMetricsSync()
  }

  private func isVerticalBarActive() -> Bool {
    if #available(iOS 27.1, *) {
      return traitCollection.verticalBarEdge != .unspecified
    }
    return false
  }

  private func setupTabController() {
    tabController.delegate = self
    tabController.mode = .tabBar
    var createdTabs: [UITab] = []
    for spec in destinationSpecs {
      let vc = GoldpinsContentViewController()
      vc.onLayout = { [weak self] in self?.scheduleMetricsSync() }
      let nav = GoldpinsNavController(rootViewController: vc)
      nav.onLayout = { [weak self] in self?.scheduleMetricsSync() }
      tabContentVCs[spec.id] = vc
      tabNavControllers[spec.id] = nav

      let outline = GoldpinsMaterialIcons.image(
        codePoint: spec.codePoint,
        fallbackSystemName: spec.fallbackSymbol,
        pointSize: 22.0,
        canvas: 24.0,
        fill: false
      )
      let filled = GoldpinsMaterialIcons.image(
        codePoint: spec.codePoint,
        fallbackSystemName: spec.fallbackSymbol,
        pointSize: 22.0,
        canvas: 24.0,
        fill: true
      )
      let tab = UITab(title: spec.title, image: outline, identifier: spec.id) { _ in nav }
      if #available(iOS 26.1, *) {
        tab.selectedImage = filled
      }
      tab.allowsHiding = false
      tabsByID[spec.id] = tab
      createdTabs.append(tab)
    }
    tabController.setTabs(createdTabs, animated: false)
    tabController.customizableViewControllers = []
    tabController.sidebar.isHidden = true
    tabController.selectedTab = tabsByID["modules"]
  }

  private func mountTabController() {
    addChild(tabController)
    tabController.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(tabController.view)
    NSLayoutConstraint.activate([
      tabController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      tabController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      tabController.view.topAnchor.constraint(equalTo: view.topAnchor),
      tabController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    tabController.didMove(toParent: self)
  }

  private func activeContentVC() -> GoldpinsContentViewController? {
    tabContentVCs[currentDestination]
  }

  private func activeNavController() -> GoldpinsNavController? {
    tabNavControllers[currentDestination]
  }

  private func embedFlutterInActiveContent() {
    guard let host = activeContentVC() else { return }
    if flutterViewController.parent === host { return }
    UIView.performWithoutAnimation {
      if flutterViewController.parent != nil {
        flutterViewController.willMove(toParent: nil)
        flutterViewController.view.removeFromSuperview()
        flutterViewController.removeFromParent()
      }
      host.addChild(flutterViewController)
      flutterViewController.view.translatesAutoresizingMaskIntoConstraints = false
      host.view.addSubview(flutterViewController.view)
      NSLayoutConstraint.activate([
        flutterViewController.view.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
        flutterViewController.view.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
        flutterViewController.view.topAnchor.constraint(equalTo: host.view.topAnchor),
        flutterViewController.view.bottomAnchor.constraint(equalTo: host.view.bottomAnchor),
      ])
      flutterViewController.didMove(toParent: host)
      host.view.layoutIfNeeded()
    }
  }

  private func setupChannel() {
    let ch = FlutterMethodChannel(name: Self.channelName, binaryMessenger: flutterViewController.binaryMessenger)
    self.channel = ch
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      switch call.method {
      case "getMetrics":
        result(self.buildMetrics())
      case "setState":
        if let args = call.arguments as? [String: Any] {
          self.applyState(args)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - UITabBarControllerDelegate

  func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
    let id = selectedTab.identifier
    currentDestination = id
    embedFlutterInActiveContent()
    if !isSyncingSelection {
      channel?.invokeMethod("onSelectDestination", arguments: id)
    }
    applyNavigationChrome()
    scheduleMetricsSync()
  }

  // MARK: - Dart -> Native state updates

  private func applyState(_ args: [String: Any]) {
    currentState = args
    if let mode = args["mode"] as? String {
      currentMode = mode
    }
    if let dest = args["destination"] as? String, destinationOrder.contains(dest) {
      currentDestination = dest
      if let tab = tabsByID[dest], tabController.selectedTab?.identifier != dest {
        isSyncingSelection = true
        tabController.selectedTab = tab
        embedFlutterInActiveContent()
        isSyncingSelection = false
      }
    }
    if let wsTab = args["workspaceTab"] as? Int {
      currentWorkspaceTab = wsTab
    }
    if let labels = args["labels"] as? [String: String] {
      for id in destinationOrder {
        if let title = labels[id] {
          tabsByID[id]?.title = title
        }
      }
    }
    if let hex = args["accentHex"] as? String, let tint = Self.color(fromHex: hex) {
      view.tintColor = tint
    }
    let appearance = (args["appearance"] as? String) ?? "system"
    let style: UIUserInterfaceStyle = switch appearance {
    case "light": .light
    case "dark": .dark
    default: .unspecified
    }
    overrideUserInterfaceStyle = style
    tabController.overrideUserInterfaceStyle = style
    for nav in tabNavControllers.values {
      nav.overrideUserInterfaceStyle = style
    }
    view.window?.overrideUserInterfaceStyle = style
    applyNavigationChrome()
    scheduleMetricsSync()
  }

  private func navIcon(_ codePoint: UInt16, fallback: String) -> UIImage? {
    GoldpinsMaterialIcons.image(
      codePoint: codePoint,
      fallbackSystemName: fallback,
      pointSize: 20.0,
      canvas: 22.0,
      fill: false
    )
  }

  private func applyNavigationChrome() {
    let isSave = currentMode == "save"
    let isVertical = isVerticalBarActive()

    tabController.setTabBarHidden(isSave, animated: false)

    guard let activeNav = activeNavController(),
          let vc = activeContentVC() else {
      return
    }
    activeNav.setNavigationBarHidden(!isSave, animated: false)
    activeNav.setToolbarHidden(true, animated: false)

    if !isSave {
      vc.navigationItem.leftBarButtonItems = nil
      vc.navigationItem.rightBarButtonItems = nil
      vc.navigationItem.title = nil
      vc.navigationItem.titleView = nil
      return
    }

    let labels = (currentState["labels"] as? [String: String]) ?? [:]
    let title = (currentState["saveTitle"] as? String) ?? ""
    let code = (currentState["gameCode"] as? String) ?? ""
    let busy = (currentState["busy"] as? Bool) ?? false
    let canSave = (currentState["canSave"] as? Bool) ?? false
    let canUndo = (currentState["canUndo"] as? Bool) ?? false
    let canRedo = (currentState["canRedo"] as? Bool) ?? false
    let canNavBack = (currentState["canNavBack"] as? Bool) ?? false
    let canNavForward = (currentState["canNavForward"] as? Bool) ?? false
    let hasGifts = (currentState["hasGifts"] as? Bool) ?? false
    let fromKinkan = (currentState["fromKinkan"] as? Bool) ?? false
    let dirty = (currentState["dirty"] as? Bool) ?? false
    let canSaveInPlace = (currentState["canSaveInPlace"] as? Bool) ?? false
    let editable = (currentState["editable"] as? Bool) ?? false

    let isDark = (currentState["isDark"] as? Bool) ?? (traitCollection.userInterfaceStyle == .dark)
    let titleColor = isDark
      ? UIColor(red: 0xF4 / 255.0, green: 0xF4 / 255.0, blue: 0xF0 / 255.0, alpha: 1.0)
      : UIColor(red: 0x0D / 255.0, green: 0x0E / 255.0, blue: 0x10 / 255.0, alpha: 1.0)
    let navAppearance = UINavigationBarAppearance()
    navAppearance.configureWithTransparentBackground()
    navAppearance.titleTextAttributes = [.foregroundColor: titleColor]
    activeNav.navigationBar.standardAppearance = navAppearance
    activeNav.navigationBar.scrollEdgeAppearance = navAppearance
    activeNav.navigationBar.compactAppearance = navAppearance
    activeNav.navigationBar.titleTextAttributes = [.foregroundColor: titleColor]

    activeNav.navigationBar.prefersLargeTitles = false
    vc.navigationItem.largeTitleDisplayMode = .never
    vc.navigationItem.title = isVertical ? nil : (code.isEmpty ? title : "\(code)  \(title)")
    vc.navigationItem.titleView = isVertical ? UIView() : nil

    let powerIcon = navIcon(0xe8ac, fallback: "power")?
      .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    let closeItem = UIBarButtonItem(
      image: powerIcon,
      primaryAction: UIAction(title: labels["closeSave"] ?? "Close Save") { [weak self] _ in
        self?.emitAction("close")
      }
    )
    closeItem.tintColor = .systemRed
    closeItem.isEnabled = !busy

    let navBackItem = UIBarButtonItem(
      image: navIcon(0xe408, fallback: "chevron.backward"),
      primaryAction: UIAction(title: labels["back"] ?? "Back") { [weak self] _ in
        self?.emitAction("nav_back")
      }
    )
    navBackItem.isEnabled = canNavBack && !busy

    let navForwardItem = UIBarButtonItem(
      image: navIcon(0xe409, fallback: "chevron.forward"),
      primaryAction: UIAction(title: labels["forward"] ?? "Forward") { [weak self] _ in
        self?.emitAction("nav_forward")
      }
    )
    navForwardItem.isEnabled = canNavForward && !busy

    vc.navigationItem.leftBarButtonItems = isVertical
      ? [closeItem]
      : [navBackItem, navForwardItem]

    let saveItem = UIBarButtonItem(
      image: navIcon(0xe161, fallback: "square.and.arrow.down"),
      primaryAction: UIAction(title: labels["save"] ?? "Save") { [weak self] _ in
        self?.emitAction("save")
      }
    )
    saveItem.isEnabled = canSave && !busy

    let undoItem = UIBarButtonItem(
      image: navIcon(0xe166, fallback: "arrow.uturn.backward"),
      primaryAction: UIAction(title: labels["undo"] ?? "Undo") { [weak self] _ in
        self?.emitAction("undo")
      }
    )
    undoItem.isEnabled = editable && canUndo && !busy

    let redoItem = UIBarButtonItem(
      image: navIcon(0xe15a, fallback: "arrow.uturn.forward"),
      primaryAction: UIAction(title: labels["redo"] ?? "Redo") { [weak self] _ in
        self?.emitAction("redo")
      }
    )
    redoItem.isEnabled = editable && canRedo && !busy

    var sectionSpecs: [(Int, String, UInt16, String)] = [
      (0, labels["tabBoxes"] ?? "Boxes", 0xe9b0, "square.grid.2x2"),
      (1, labels["tabTrainer"] ?? "Trainer", 0xea67, "person"),
      (2, labels["tabEncounters"] ?? "Encounters", 0xf20e, "cylinder.split.1x2"),
      (3, labels["tabBatch"] ?? "Batch", 0xf31e, "slider.horizontal.3"),
      (4, labels["tabShowdown"] ?? "Showdown", 0xe873, "doc.on.clipboard"),
    ]
    if hasGifts {
      sectionSpecs.append((5, labels["tabGifts"] ?? "Gifts", 0xef91, "gift"))
    }
    sectionSpecs.append((6, labels["tabLibrary"] ?? "Library", 0xeb2c, "archivebox"))

    let sectionActions = sectionSpecs.map { idx, name, codePoint, fallback in
      UIAction(
        title: name,
        image: navIcon(codePoint, fallback: fallback),
        state: currentWorkspaceTab == idx ? .on : .off
      ) { [weak self] _ in
        self?.currentWorkspaceTab = idx
        self?.channel?.invokeMethod("onSelectWorkspaceTab", arguments: idx)
        self?.applyNavigationChrome()
      }
    }
    let activeSection = sectionSpecs.first(where: { $0.0 == currentWorkspaceTab })
    let sectionItem = UIBarButtonItem(
      image: navIcon(activeSection?.2 ?? 0xe9b0, fallback: activeSection?.3 ?? "square.grid.2x2"),
      menu: UIMenu(children: sectionActions)
    )
    sectionItem.accessibilityLabel = labels["tabBoxes"] ?? "Sections"

    let isCompactHorizontal = !isVertical && traitCollection.horizontalSizeClass == .compact

    var moreActions: [UIMenuElement] = []
    if isCompactHorizontal {
      let undoAction = UIAction(
        title: labels["undo"] ?? "Undo",
        image: navIcon(0xe166, fallback: "arrow.uturn.backward")
      ) { [weak self] _ in
        self?.emitAction("undo")
      }
      if !(editable && canUndo && !busy) {
        undoAction.attributes = .disabled
      }
      let redoAction = UIAction(
        title: labels["redo"] ?? "Redo",
        image: navIcon(0xe15a, fallback: "arrow.uturn.forward")
      ) { [weak self] _ in
        self?.emitAction("redo")
      }
      if !(editable && canRedo && !busy) {
        redoAction.attributes = .disabled
      }
      moreActions.append(UIMenu(options: .displayInline, children: [undoAction, redoAction]))
    }
    if fromKinkan {
      let playTitle = dirty ? (labels["saveAndPlay"] ?? "Save & Play") : (labels["playInKinkan"] ?? "Play in Kinkan")
      let act = UIAction(title: playTitle, image: navIcon(0xe037, fallback: "play.fill")) { [weak self] _ in
        self?.emitAction(dirty ? "save_play" : "play")
      }
      if dirty && (!canSaveInPlace || busy) {
        act.attributes = .disabled
      }
      moreActions.append(act)
    }
    moreActions.append(UIAction(
      title: labels["exportCopy"] ?? "Export copy",
      image: navIcon(0xf3b2, fallback: "square.and.arrow.up")
    ) { [weak self] _ in
      self?.emitAction("export")
    })
    moreActions.append(UIAction(
      title: labels["exportPackage"] ?? "Export backup package",
      image: navIcon(0xeb2c, fallback: "shippingbox")
    ) { [weak self] _ in
      self?.emitAction("export_package")
    })
    let backupAction = UIAction(
      title: labels["backups"] ?? "Backups",
      image: navIcon(0xe28e, fallback: "clock.arrow.circlepath")
    ) { [weak self] _ in
      self?.emitAction("backups")
    }
    if !canSaveInPlace {
      backupAction.attributes = .disabled
    }
    moreActions.append(backupAction)

    let moreItem = UIBarButtonItem(
      image: navIcon(0xe5d3, fallback: "ellipsis"),
      menu: UIMenu(children: moreActions)
    )
    moreItem.isEnabled = !busy
    moreItem.accessibilityLabel = labels["more"] ?? "More"

    if isVertical {
      vc.navigationItem.rightBarButtonItems = [moreItem, saveItem, redoItem, undoItem, sectionItem]
    } else if isCompactHorizontal {
      vc.navigationItem.rightBarButtonItems = [closeItem, .fixedSpace(10), moreItem, saveItem]
    } else {
      vc.navigationItem.rightBarButtonItems = [closeItem, .fixedSpace(10), moreItem, saveItem, redoItem, undoItem]
    }
  }

  private func emitAction(_ name: String) {
    channel?.invokeMethod("onAction", arguments: name)
  }

  // MARK: - Metrics & Fold/Hinge Regions

  func scheduleMetricsSync() {
    guard !pendingMetricsSync else { return }
    pendingMetricsSync = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.pendingMetricsSync = false
      let payload = self.buildMetrics()
      let key = self.serializeMetrics(payload)
      if key != self.lastMetricsPayload {
        self.lastMetricsPayload = key
        self.channel?.invokeMethod("onMetricsChanged", arguments: payload)
      }
    }
  }

  private func buildMetrics() -> [String: Any] {
    var edgeStr = "none"
    var divisionRects: [[String: Double]] = []

    if #available(iOS 27.1, *) {
      switch traitCollection.verticalBarEdge {
      case .leading: edgeStr = "leading"
      case .trailing: edgeStr = "trailing"
      default: edgeStr = "none"
      }
      if let hostView = flutterViewController.view {
        let divisions = hostView.reservedRegions(kind: .division)
        divisionRects = divisions.filter(\.isActive).map { r in
          [
            "x": Double(r.frame.origin.x),
            "y": Double(r.frame.origin.y),
            "width": Double(r.frame.size.width),
            "height": Double(r.frame.size.height),
          ]
        }
      }
    }

    let insets = flutterViewController.view?.safeAreaInsets ?? .zero
    return [
      "active": true,
      "verticalBarEdge": edgeStr,
      "insets": [
        "left": Double(insets.left),
        "top": Double(insets.top),
        "right": Double(insets.right),
        "bottom": Double(insets.bottom),
      ],
      "divisionRegions": divisionRects,
    ]
  }

  private func serializeMetrics(_ m: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: m, options: .sortedKeys),
          let s = String(data: data, encoding: .utf8) else {
      return ""
    }
    return s
  }

  private static func color(fromHex hex: String) -> UIColor? {
    var clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if clean.hasPrefix("#") { clean.removeFirst() }
    guard clean.count == 6, let val = UInt32(clean, radix: 16) else { return nil }
    let r = CGFloat((val >> 16) & 0xFF) / 255.0
    let g = CGFloat((val >> 8) & 0xFF) / 255.0
    let b = CGFloat(val & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: 1.0)
  }
}
