// SPDX-License-Identifier: GPL-3.0-or-later
import Cocoa
import FlutterMacOS

/// Folder and file access via security-scoped bookmarks, plus app presence and launch (technical design §6.5).
/// Also receives saves dropped on the window or opened with Goldpins from Finder (F-01).
public class GoldpinsPlatformPlugin: NSObject, FlutterPlugin, LinkHostApi, FileAccessHostApi,
  IncomingFilesHostApi, FlutterAppLifecycleDelegate
{
  private var active: [String: URL] = [:]
  private var activeFiles: [String: URL] = [:]
  private var incoming: [IncomingFile] = []
  private var flutterApi: IncomingFilesFlutterApi?
  private var dropTarget: FileDropTarget?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = GoldpinsPlatformPlugin()
    LinkHostApiSetup.setUp(binaryMessenger: registrar.messenger, api: plugin)
    FileAccessHostApiSetup.setUp(binaryMessenger: registrar.messenger, api: plugin)
    IncomingFilesHostApiSetup.setUp(binaryMessenger: registrar.messenger, api: plugin)
    plugin.flutterApi = IncomingFilesFlutterApi(binaryMessenger: registrar.messenger)
    registrar.addApplicationDelegate(plugin)
    plugin.installDropTarget(registrar)
  }

  // MARK: Incoming files (drop, Open With)

  @objc(handleOpenURLs:)
  public func handleOpen(_ urls: [URL]) -> Bool {
    receive(urls)
    return true
  }

  private func notifyIncoming() {
    guard let api = flutterApi else { return }
    Task { @MainActor in try? await api.incomingFilesAvailable() }
  }

  func takeIncomingFiles() throws -> [IncomingFile] {
    defer { incoming.removeAll() }
    return incoming
  }

  private func receive(_ urls: [URL]) {
    let files = urls.filter { $0.isFileURL }
    // goldpins://open?game=<id> from Kinkan (technical design §6.6).
    let links = urls.filter { $0.scheme?.lowercased() == "goldpins" }
    guard !files.isEmpty || !links.isEmpty else { return }
    incoming.append(contentsOf: files.map { IncomingFile(name: $0.lastPathComponent, path: $0.path, documentId: nil) })
    incoming.append(contentsOf: links.map { IncomingFile(name: "", path: nil, documentId: nil, link: $0.absoluteString) })
    // "Open With" while the window is closed (the app keeps running): bring the window back.
    if let window = NSApp.windows.first(where: { $0.contentViewController is FlutterViewController }), !window.isVisible {
      window.makeKeyAndOrderFront(nil)
    }
    notifyIncoming()
  }

  private func installDropTarget(_ registrar: FlutterPluginRegistrar) {
    guard let view = registrar.view else {
      // The view may not exist yet during registration; try again on the next run loop turn.
      DispatchQueue.main.async { [weak self] in
        guard let self, self.dropTarget == nil, let view = registrar.view else { return }
        self.attachDropTarget(to: view)
      }
      return
    }
    attachDropTarget(to: view)
  }

  private func attachDropTarget(to view: NSView) {
    let target = FileDropTarget(frame: view.bounds)
    target.autoresizingMask = [.width, .height]
    target.onHover = { [weak self] active in
      guard let api = self?.flutterApi else { return }
      Task { @MainActor in try? await api.dropHover(active: active) }
    }
    target.onDrop = { [weak self] urls in self?.receive(urls) }
    view.addSubview(target)
    dropTarget = target
  }

  private static func defaultsKey(_ key: String) -> String { "goldpins.folder.\(key)" }

  @MainActor
  func pickFolder(key: String, initialPath: String?) async throws -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = false
    if let initialPath { panel.directoryURL = URL(fileURLWithPath: initialPath, isDirectory: true) }
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    UserDefaults.standard.set(data, forKey: Self.defaultsKey(key))
    return start(key: key, url: url)
  }

  func restoreFolder(key: String) throws -> String? {
    if let url = active[key] { return url.path }
    guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey(key)) else { return nil }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else {
      return nil
    }
    guard let path = start(key: key, url: url) else { return nil }
    if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
      UserDefaults.standard.set(fresh, forKey: Self.defaultsKey(key))
    }
    return path
  }

  func forgetFolder(key: String) throws {
    active.removeValue(forKey: key)?.stopAccessingSecurityScopedResource()
    UserDefaults.standard.removeObject(forKey: Self.defaultsKey(key))
  }

  func isAppRunning(appId: String) throws -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: appId).isEmpty
  }

  func launchApp(appId: String) throws -> Bool {
    if let app = NSRunningApplication.runningApplications(withBundleIdentifier: appId).first {
      return app.activate()
    }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appId) else { return false }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    return true
  }

  func openUrl(url: String) throws -> Bool {
    guard let target = URL(string: url), NSWorkspace.shared.urlForApplication(toOpen: target) != nil else { return false }
    return NSWorkspace.shared.open(target)
  }

  // macOS opens files by path; the copy-free picker is only needed on iOS and Android.
  func pickDocument() async throws -> PickedDocument? { nil }

  func readDocument(id: String) async throws -> FlutterStandardTypedData {
    throw PigeonError(code: "unsupported", message: nil, details: nil)
  }

  func writeDocument(id: String, bytes: FlutterStandardTypedData) async throws {
    throw PigeonError(code: "unsupported", message: nil, details: nil)
  }

  // MARK: Files opened by path (recent files survive relaunch)

  private static func fileKey(_ path: String) -> String { "goldpins.file.\(path)" }

  func rememberFile(path: String) throws -> Bool {
    let url = URL(fileURLWithPath: path)
    guard let data = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) else {
      return false
    }
    UserDefaults.standard.set(data, forKey: Self.fileKey(path))
    return true
  }

  func restoreFile(path: String) throws -> Bool {
    if activeFiles[path] != nil { return true }
    guard let data = UserDefaults.standard.data(forKey: Self.fileKey(path)) else { return false }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale),
      url.startAccessingSecurityScopedResource()
    else { return false }
    activeFiles[path] = url
    if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
      UserDefaults.standard.set(fresh, forKey: Self.fileKey(path))
    }
    return true
  }

  func forgetFile(path: String) throws {
    activeFiles.removeValue(forKey: path)?.stopAccessingSecurityScopedResource()
    UserDefaults.standard.removeObject(forKey: Self.fileKey(path))
  }

  private func start(key: String, url: URL) -> String? {
    active.removeValue(forKey: key)?.stopAccessingSecurityScopedResource()
    guard url.startAccessingSecurityScopedResource() else { return nil }
    active[key] = url
    return url.path
  }
}

/// Transparent overlay that accepts file drops and lets every mouse event through to Flutter.
final class FileDropTarget: NSView {
  var onHover: ((Bool) -> Void)?
  var onDrop: (([URL]) -> Void)?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    registerForDraggedTypes([.fileURL])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  private func urls(_ info: NSDraggingInfo) -> [URL] {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
    return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !urls(sender).isEmpty else { return [] }
    onHover?(true)
    return .copy
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    urls(sender).isEmpty ? [] : .copy
  }

  override func draggingExited(_ sender: NSDraggingInfo?) { onHover?(false) }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    onHover?(false)
    let list = urls(sender)
    guard !list.isEmpty else { return false }
    onDrop?(list)
    return true
  }
}
