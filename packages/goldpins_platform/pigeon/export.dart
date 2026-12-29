// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:pigeon/pigeon.dart';

// Regenerate: dart run pigeon --input pigeon/export.dart

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'goldpins_platform',
    dartOut: 'lib/src/export.g.dart',
    kotlinOut: 'android/src/main/kotlin/com/luckico/goldpins_platform/Export.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.luckico.goldpins_platform', includeErrorClass: false),
    swiftOut: 'ios/goldpins_platform/Sources/goldpins_platform/Export.g.swift',
    // Messages.g.swift in the same module already declares PigeonError.
    swiftOptions: SwiftOptions(includeErrorClass: false),
  ),
)
/// Saves a new file where the user chooses. iOS and Android only: the file
/// selection plugin has no save dialog there; desktop platforms use it directly.
@HostApi()
abstract class ExportHostApi {
  /// Shows the system "save to" dialog with [name] suggested and writes [bytes].
  /// False when the user cancelled.
  @async
  bool exportFile(String name, Uint8List bytes);
}
