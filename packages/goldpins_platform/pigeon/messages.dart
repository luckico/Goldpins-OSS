// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:pigeon/pigeon.dart';

// Regenerate: dart run pigeon --input pigeon/messages.dart

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'goldpins_platform',
    dartOut: 'lib/src/messages.g.dart',
    cppHeaderOut: 'windows/messages.g.h',
    cppSourceOut: 'windows/messages.g.cpp',
    cppOptions: CppOptions(namespace: 'goldpins_platform'),
    kotlinOut: 'android/src/main/kotlin/com/luckico/goldpins_platform/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.luckico.goldpins_platform'),
    swiftOut: [
      'ios/goldpins_platform/Sources/goldpins_platform/Messages.g.swift',
      'macos/goldpins_platform/Sources/goldpins_platform/Messages.g.swift',
    ],
  ),
)
/// A save file the user picked for in-place editing (technical design §6.7).
class PickedDocument {
  PickedDocument(this.id, this.name);

  /// Opaque, persistable handle (Android content URI; iOS bookmark key).
  final String id;

  /// File name for display and backups.
  final String name;
}

/// Platform access needed for the Kinkan link (technical design §6.5). Kept minimal.
@HostApi()
abstract class LinkHostApi {
  /// Lets the user choose a folder and remembers read-write access to it under [key].
  /// Returns the folder path, or null when cancelled or unsupported.
  @async
  String? pickFolder(String key, String? initialPath);

  /// Restores access remembered under [key]. Returns the path, or null when none or stale.
  String? restoreFolder(String key);

  /// Drops access remembered under [key].
  void forgetFolder(String key);

  /// Whether an app with [appId] (bundle ID / package name) is running. False when unknown.
  bool isAppRunning(String appId);

  /// Brings the app with [appId] to the front, launching it if needed. False when not installed.
  bool launchApp(String appId);

  /// Opens [url] with the app registered for its scheme (`kinkan://`). False when none is.
  bool openUrl(String url);

  /// Lets the user pick one file and keeps read-write access to it in place (not a copy).
  /// Null when cancelled. Unsupported platforms return null (callers use the copy-based picker).
  @async
  PickedDocument? pickDocument();

  /// Whole contents of a picked document.
  @async
  Uint8List readDocument(String id);

  /// Replaces the contents of a picked document.
  @async
  void writeDocument(String id, Uint8List bytes);
}
