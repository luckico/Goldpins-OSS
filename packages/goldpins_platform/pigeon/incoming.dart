// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:pigeon/pigeon.dart';

// Regenerate: dart run pigeon --input pigeon/incoming.dart

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'goldpins_platform',
    dartOut: 'lib/src/incoming.g.dart',
    kotlinOut: 'android/src/main/kotlin/com/luckico/goldpins_platform/Incoming.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.luckico.goldpins_platform', includeErrorClass: false),
    swiftOut: [
      'ios/goldpins_platform/Sources/goldpins_platform/Incoming.g.swift',
      'macos/goldpins_platform/Sources/goldpins_platform/Incoming.g.swift',
    ],
    // Messages.g.swift in the same module already declares PigeonError.
    swiftOptions: SwiftOptions(includeErrorClass: false),
  ),
)
/// A save handed to Goldpins from outside: dropped on the window or sent with "Open with" (F-01).
class IncomingFile {
  IncomingFile(this.name, this.path, this.documentId, this.link);

  final String name;

  /// File path the app may read (macOS).
  final String? path;

  /// In-place document handle, as from the document picker (iOS, Android).
  final String? documentId;

  /// A `goldpins://` link from Kinkan instead of a file (technical design §6.6).
  final String? link;
}

@HostApi()
abstract class IncomingFilesHostApi {
  /// Files received since the last call, oldest first. The queue is emptied.
  List<IncomingFile> takeIncomingFiles();
}

@FlutterApi()
abstract class IncomingFilesFlutterApi {
  /// New files are waiting in [IncomingFilesHostApi.takeIncomingFiles].
  void incomingFilesAvailable();

  /// A drag with files is over the window (true) or left it (false).
  void dropHover(bool active);
}
