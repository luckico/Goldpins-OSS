// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Returns true when Goldpins is running in Windows portable mode (`portable.txt`
/// or a `user_data` folder next to `goldpins.exe`).
bool isWindowsPortableMode({bool? isWindows, String? executablePath}) {
  if (!(isWindows ?? Platform.isWindows)) return false;
  final exeDir = p.dirname(executablePath ?? Platform.resolvedExecutable);
  return File(p.join(exeDir, 'portable.txt')).existsSync() ||
      Directory(p.join(exeDir, 'user_data')).existsSync();
}

/// Resolves the directory where Goldpins stores settings, layout preferences,
/// and recent file metadata.
///
/// On Windows, portable mode activates when either `portable.txt` or a
/// `user_data` folder exists next to `goldpins.exe` and the folder is writable.
/// Otherwise (and on all other platforms), falls back to the OS application
/// support directory.
Future<Directory> resolveAppDataDir({
  bool? isWindows,
  String? executablePath,
  Future<Directory> Function()? fallbackProvider,
}) async {
  if (isWindowsPortableMode(isWindows: isWindows, executablePath: executablePath)) {
    final exeDir = p.dirname(executablePath ?? Platform.resolvedExecutable);
    final portableDir = Directory(p.join(exeDir, 'user_data'));
    if (_ensureWritableDir(portableDir)) return portableDir;
  }
  return (fallbackProvider ?? getApplicationSupportDirectory)();
}

bool _ensureWritableDir(Directory dir) {
  try {
    dir.createSync(recursive: true);
    final probe = File(p.join(dir.path, '.goldpins-write-test-$pid'));
    probe.writeAsBytesSync(const [], flush: true);
    probe.deleteSync();
    return true;
  } on FileSystemException {
    return false;
  }
}
