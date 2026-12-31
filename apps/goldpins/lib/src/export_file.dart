// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:goldpins_platform/goldpins_platform.dart';

/// Saves [bytes] as a new file where the user chooses, suggesting [name].
/// Returns false when the user cancels; throws when the file cannot be written.
Future<bool> exportBytes(String? name, Uint8List bytes) async {
  if (Platform.isIOS || Platform.isAndroid || debugForceMobileExport) {
    return ExportHostApi().exportFile(name ?? 'save', bytes);
  }
  final location = await getSaveLocation(suggestedName: name);
  if (location == null) return false;
  await XFile.fromData(bytes).saveTo(location.path);
  return true;
}

/// Accepted type groups for picking any file (including extensionless saves such as `main`).
/// Windows `file_selector` throws [ArgumentError] when `extensions` is empty while other
/// platform filters are set, so Windows passes an empty list to allow all files.
List<XTypeGroup> anyFileTypeGroups(String label) => Platform.isWindows
    ? const []
    : [XTypeGroup(label: label, uniformTypeIdentifiers: const ['public.data'], mimeTypes: const ['*/*'])];

/// Lets widget tests exercise the iOS and Android path on the host.
@visibleForTesting
bool debugForceMobileExport = false;
