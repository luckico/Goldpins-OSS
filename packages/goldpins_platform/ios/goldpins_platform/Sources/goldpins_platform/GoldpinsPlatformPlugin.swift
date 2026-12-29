// SPDX-License-Identifier: GPL-3.0-or-later
import Flutter
import UIKit
import UniformTypeIdentifiers

/// iOS platform access. In-place documents use the document picker without copying, plus a bookmark
/// so the file stays reachable (technical design §6.7). The Kinkan folder link is not implemented (LINK-S6).
/// Saves sent with "Open in Goldpins" open in place as well (F-01).
public class GoldpinsPlatformPlugin: NSObject, FlutterPlugin, LinkHostApi, UIDocumentPickerDelegate,
  IncomingFilesHostApi, ExportHostApi, FlutterSceneLifeCycleDelegate, UIDropInteractionDelegate
{
  private var pendingPick: CheckedContinuation<URL?, Never>?
  private weak var pendingPicker: UIDocumentPickerViewController?
  private var incoming: [IncomingFile] = []
  private var flutterApi: IncomingFilesFlutterApi?
  private weak var dropTargetView: UIView?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = GoldpinsPlatformPlugin()
    LinkHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: plugin)
    IncomingFilesHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: plugin)
    ExportHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: plugin)
    plugin.flutterApi = IncomingFilesFlutterApi(binaryMessenger: registrar.messenger())
    registrar.addSceneDelegate(plugin)
    Task { @MainActor in plugin.attachDropInteraction() }
  }

  // MARK: Incoming files (Open in Goldpins & iPad drag-and-drop)

  public func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    Task { @MainActor in self.attachDropInteraction() }
    guard let contexts = connectionOptions?.urlContexts, !contexts.isEmpty else { return false }
    receive(contexts)
    return true
  }

  public func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    receive(URLContexts)
    return true
  }

  @MainActor
  private func attachDropInteraction() {
    guard dropTargetView == nil,
      let view = Self.topViewController()?.view
    else { return }
    view.addInteraction(UIDropInteraction(delegate: self))
    dropTargetView = view
  }

  private func notifyDropHover(_ active: Bool) {
    guard let api = flutterApi else { return }
    Task { @MainActor in try? await api.dropHover(active: active) }
  }

  public func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
    session.hasItemsConforming(toTypeIdentifiers: [UTType.item.identifier])
  }

  public func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
    notifyDropHover(true)
  }

  public func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
    notifyDropHover(false)
  }

  public func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
    notifyDropHover(false)
  }

  public func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
    UIDropProposal(operation: .copy)
  }

  public func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
    notifyDropHover(false)
    for item in session.items {
      let provider = item.itemProvider
      guard provider.hasItemConformingToTypeIdentifier(UTType.item.identifier) else { continue }
      provider.loadInPlaceFileRepresentation(forTypeIdentifier: UTType.item.identifier) { [weak self] url, inPlace, _ in
        guard let self, let url else { return }
        if inPlace {
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          if let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            let id = UUID().uuidString
            UserDefaults.standard.set(bookmark, forKey: Self.defaultsKey(id))
            let file = IncomingFile(name: url.lastPathComponent, path: nil, documentId: id)
            Task { @MainActor in
              self.incoming.append(file)
              self.notifyIncoming()
            }
            return
          }
        }
        // Fallback: copy transient representation into a temp file before the callback returns.
        let destDir = FileManager.default.temporaryDirectory
          .appendingPathComponent("goldpins-drop-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let dest = destDir.appendingPathComponent(url.lastPathComponent)
        if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
          let file = IncomingFile(name: url.lastPathComponent, path: dest.path, documentId: nil)
          Task { @MainActor in
            self.incoming.append(file)
            self.notifyIncoming()
          }
        }
      }
    }
  }

  private func notifyIncoming() {
    guard let api = flutterApi else { return }
    Task { @MainActor in try? await api.incomingFilesAvailable() }
  }

  func takeIncomingFiles() throws -> [IncomingFile] {
    defer { incoming.removeAll() }
    return incoming
  }

  private func receive(_ contexts: Set<UIOpenURLContext>) {
    for context in contexts where context.url.isFileURL {
      let url = context.url
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      guard let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
      else { continue }
      let id = UUID().uuidString
      UserDefaults.standard.set(bookmark, forKey: Self.defaultsKey(id))
      incoming.append(IncomingFile(name: url.lastPathComponent, path: nil, documentId: id))
    }
    if !incoming.isEmpty { notifyIncoming() }
  }

  // MARK: Folder link (LINK-S6, not implemented)

  func pickFolder(key: String, initialPath: String?) async throws -> String? { nil }
  func restoreFolder(key: String) throws -> String? { nil }
  func forgetFolder(key: String) throws {}
  func isAppRunning(appId: String) throws -> Bool { false }
  func launchApp(appId: String) throws -> Bool { false }
  func openUrl(url: String) throws -> Bool { false }

  // MARK: In-place documents

  private static func defaultsKey(_ id: String) -> String { "goldpins.document.\(id)" }

  @MainActor
  func pickDocument() async throws -> PickedDocument? {
    guard let presenter = Self.topViewController() else { return nil }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
    picker.allowsMultipleSelection = false
    guard let url = await present(picker, from: presenter) else { return nil }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    let id = UUID().uuidString
    UserDefaults.standard.set(bookmark, forKey: Self.defaultsKey(id))
    return PickedDocument(id: id, name: url.lastPathComponent)
  }

  // MARK: Export (save a new file)

  @MainActor
  func exportFile(name: String, bytes: FlutterStandardTypedData) async throws -> Bool {
    guard let presenter = Self.topViewController() else {
      throw PigeonError(code: "export_failed", message: nil, details: nil)
    }
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("goldpins-export-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent((name as NSString).lastPathComponent)
    try bytes.data.write(to: file)
    let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    return await present(picker, from: presenter) != nil
  }

  @MainActor
  private func present(_ picker: UIDocumentPickerViewController, from presenter: UIViewController) async -> URL? {
    // Only one picker at a time; a newer request cancels the older one.
    finishPick(nil)
    picker.delegate = self
    return await withCheckedContinuation { c in
      pendingPick = c
      pendingPicker = picker
      presenter.present(picker, animated: true)
    }
  }

  private func finishPick(_ url: URL?) {
    pendingPick?.resume(returning: url)
    pendingPick = nil
    pendingPicker = nil
  }

  public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard controller === pendingPicker else { return }
    finishPick(urls.first)
  }

  public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard controller === pendingPicker else { return }
    finishPick(nil)
  }

  func readDocument(id: String) async throws -> FlutterStandardTypedData {
    let data = try withDocument(id) { url -> Data in
      var result: Result<Data, Error> = .failure(PigeonError(code: "read_failed", message: nil, details: nil))
      var coordError: NSError?
      NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
        result = Result { try Data(contentsOf: u) }
      }
      if let coordError { throw coordError }
      return try result.get()
    }
    return FlutterStandardTypedData(bytes: data)
  }

  func writeDocument(id: String, bytes: FlutterStandardTypedData) async throws {
    try withDocument(id) { url in
      var result: Result<Void, Error> = .failure(PigeonError(code: "write_failed", message: nil, details: nil))
      var coordError: NSError?
      NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { u in
        result = Result {
          do {
            try bytes.data.write(to: u, options: .atomic)
          } catch {
            // Some locations only grant the file itself, not a sibling temp file.
            try bytes.data.write(to: u)
          }
        }
      }
      if let coordError { throw coordError }
      try result.get()
    }
  }

  private func withDocument<T>(_ id: String, _ body: (URL) throws -> T) throws -> T {
    let key = Self.defaultsKey(id)
    guard let bookmark = UserDefaults.standard.data(forKey: key) else {
      throw PigeonError(code: "document_missing", message: nil, details: nil)
    }
    var stale = false
    let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
      UserDefaults.standard.set(fresh, forKey: key)
    }
    return try body(url)
  }

  @MainActor
  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }
}
