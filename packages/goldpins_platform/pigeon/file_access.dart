// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:pigeon/pigeon.dart';

// Regenerate: dart run pigeon --input pigeon/file_access.dart

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'goldpins_platform',
    dartOut: 'lib/src/file_access.g.dart',
    swiftOut: 'macos/goldpins_platform/Sources/goldpins_platform/FileAccess.g.swift',
    // Messages.g.swift in the same module already declares PigeonError.
    swiftOptions: SwiftOptions(includeErrorClass: false),
  ),
)
/// Keeps access to files the user opened by path, across launches (macOS sandbox only).
/// Other platforms do not implement it; callers check the platform first.
@HostApi()
abstract class FileAccessHostApi {
  /// Remembers access to [path] while the app can still read it. False when no access could be kept.
  bool rememberFile(String path);

  /// Restores remembered access to [path] for this launch. False when none is remembered or it is stale.
  bool restoreFile(String path);

  /// Drops remembered access to [path].
  void forgetFile(String path);
}
