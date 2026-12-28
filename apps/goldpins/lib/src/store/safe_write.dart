// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Store failure codes; the UI maps them to localized, actionable text.
abstract final class StoreErrorCode {
  static const folderNotWritable = 'folder_not_writable';
  static const backupFailed = 'backup_failed';
  static const writeFailed = 'write_failed';
  static const verifyFailed = 'verify_failed';
  static const sourceChanged = 'source_changed';
  static const gameRunning = 'game_running';
  static const leaseHeld = 'lease_held';
  static const backupMissing = 'backup_missing';
}

class StoreException implements Exception {
  StoreException(this.code, [this.detail = '']);
  final String code;

  /// Technical detail for logs; never contains save contents.
  final String detail;

  @override
  String toString() => 'StoreException($code) $detail';
}

/// Backup marker shared with Kinkan' `.before-import-` / `.before-sync-` naming (technical design §6.3).
const backupMark = '.before-goldpins-';

/// One backup next to a save.
class SaveBackup {
  SaveBackup(this.file, this.created);
  final File file;
  final DateTime created;
}

/// Writes saves following save write safety rules:
/// 1. timestamped backup in the same folder, 2. temp file + reread + atomic rename,
/// 4. callers only pass bytes from a self-checked serialize, 5. any failure leaves the original intact.
/// Rule 3 (game running / lease) is enforced by the caller before calling [write].
abstract final class SafeWriter {
  /// Whether [dir] accepts new files (sandboxed hosts may grant access to a single file only).
  static bool canWriteIn(Directory dir) {
    final probe = File(p.join(dir.path, '.goldpins-probe-${pid}_${DateTime.now().microsecondsSinceEpoch}'));
    try {
      probe.writeAsBytesSync(const [], flush: true);
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Replaces [file] with [bytes]. When [expected] is given, refuses if the file changed since it was read.
  /// Returns the backup created.
  static SaveBackup write(File file, Uint8List bytes, {Uint8List? expected, DateTime? now}) {
    final dir = file.parent;
    if (!canWriteIn(dir)) throw StoreException(StoreErrorCode.folderNotWritable);

    final Uint8List current;
    try {
      current = file.readAsBytesSync();
    } on FileSystemException catch (e) {
      throw StoreException(StoreErrorCode.writeFailed, 'read original: ${e.osError?.message}');
    }
    if (expected != null && !sameBytes(current, expected)) throw StoreException(StoreErrorCode.sourceChanged);

    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final backup = File('${file.path}$backupMark$stamp');
    _writeVerified(backup, current, StoreErrorCode.backupFailed);

    final temp = File(p.join(dir.path, '.${p.basename(file.path)}.goldpins-$stamp.tmp'));
    try {
      _writeVerified(temp, bytes, StoreErrorCode.writeFailed);
      try {
        temp.renameSync(file.path);
      } on FileSystemException catch (e) {
        throw StoreException(StoreErrorCode.writeFailed, 'rename: ${e.osError?.message}');
      }
    } finally {
      if (temp.existsSync()) {
        try {
          temp.deleteSync();
        } on FileSystemException {
          // Leftover temp files are harmless and hidden.
        }
      }
    }
    final after = file.readAsBytesSync();
    if (!sameBytes(after, bytes)) {
      // Should be impossible after an atomic rename; put the original back.
      _restoreBytes(file, current);
      throw StoreException(StoreErrorCode.verifyFailed);
    }
    return SaveBackup(backup, DateTime.fromMillisecondsSinceEpoch(stamp));
  }

  /// Creates a timestamped backup next to [file] and removes the original.
  static SaveBackup deleteWithBackup(File file, {Uint8List? expected, DateTime? now}) {
    final dir = file.parent;
    if (!canWriteIn(dir)) throw StoreException(StoreErrorCode.folderNotWritable);

    final Uint8List current;
    try {
      current = file.readAsBytesSync();
    } on FileSystemException catch (e) {
      throw StoreException(StoreErrorCode.writeFailed, 'read original: ${e.osError?.message}');
    }
    if (expected != null && !sameBytes(current, expected)) throw StoreException(StoreErrorCode.sourceChanged);

    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final backup = File('${file.path}$backupMark$stamp');
    _writeVerified(backup, current, StoreErrorCode.backupFailed);
    try {
      file.deleteSync();
    } on FileSystemException catch (e) {
      throw StoreException(StoreErrorCode.writeFailed, 'delete: ${e.osError?.message}');
    }
    return SaveBackup(backup, DateTime.fromMillisecondsSinceEpoch(stamp));
  }

  /// Backups of [file], newest first.
  static List<SaveBackup> backupsOf(File file) {
    final dir = file.parent;
    final prefix = '${p.basename(file.path)}$backupMark';
    final out = <SaveBackup>[];
    if (!dir.existsSync()) return out;
    for (final e in dir.listSync(followLinks: false)) {
      if (e is! File) continue;
      final name = p.basename(e.path);
      if (!name.startsWith(prefix)) continue;
      final ms = int.tryParse(name.substring(prefix.length));
      if (ms == null) continue;
      out.add(SaveBackup(e, DateTime.fromMillisecondsSinceEpoch(ms)));
    }
    out.sort((a, b) => b.created.compareTo(a.created));
    return out;
  }

  /// Deletes the oldest backups of [file] beyond the newest [keep]; [keep] <= 0 keeps all.
  /// Returns how many were deleted. Failures are skipped: a kept backup is never harmful.
  static int prune(File file, int keep) {
    if (keep <= 0) return 0;
    var deleted = 0;
    for (final b in backupsOf(file).skip(keep)) {
      try {
        b.file.deleteSync();
        deleted++;
      } on FileSystemException {
        // Leave it; the next save tries again.
      }
    }
    return deleted;
  }

  /// Restores [backup] over [file]. The current file is backed up first, so a restore can be undone.
  static SaveBackup restore(File file, SaveBackup backup, {DateTime? now}) {
    final Uint8List bytes;
    try {
      bytes = backup.file.readAsBytesSync();
    } on FileSystemException {
      throw StoreException(StoreErrorCode.backupMissing);
    }
    return write(file, bytes, now: now);
  }

  static void _writeVerified(File f, Uint8List bytes, String code) {
    try {
      final raf = f.openSync(mode: FileMode.writeOnly);
      try {
        raf.writeFromSync(bytes);
        raf.flushSync();
      } finally {
        raf.closeSync();
      }
      if (!sameBytes(f.readAsBytesSync(), bytes)) throw StoreException(code, 'reread mismatch');
    } on FileSystemException catch (e) {
      try {
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // Best effort.
      }
      throw StoreException(code, e.osError?.message ?? e.message);
    }
  }

  static void _restoreBytes(File file, Uint8List bytes) {
    try {
      file.writeAsBytesSync(bytes, flush: true);
    } on FileSystemException {
      // The timestamped backup still holds the original.
    }
  }
}

bool sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
