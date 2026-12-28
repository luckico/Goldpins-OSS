// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'safe_write.dart';

/// Reads and replaces a file the user picked in place (iOS document picker, Android storage access).
/// Implemented by the platform plugin; abstract so tests can use memory.
abstract class DocumentIo {
  Future<Uint8List> read(String id);
  Future<void> write(String id, Uint8List bytes);
}

/// Write-back for picked documents (technical design §6.7). The platform grants only the file itself,
/// so backups live in Goldpins's own folder and the replace cannot be an atomic rename:
/// 1. backup of the current contents in [backupRoot], verified, 2. write, 3. reread and compare,
/// 4. on any mismatch the backup is written back and the save is refused.
class DocumentWriter {
  DocumentWriter(this.io, this.backupRoot);

  final DocumentIo io;
  final Directory backupRoot;

  /// Folder holding backups of one document. The ID is platform-opaque; only a hash goes into the path.
  Directory folderFor(String id) => Directory(p.join(backupRoot.path, _hash(id)));

  /// Where backups of [name] are listed by [SafeWriter.backupsOf].
  File anchor(String id, String name) => File(p.join(folderFor(id).path, _safeName(name)));

  Future<SaveBackup> write(String id, String name, Uint8List bytes, {Uint8List? expected, DateTime? now}) async {
    final Uint8List current;
    try {
      current = await io.read(id);
    } on Object catch (e) {
      throw StoreException(StoreErrorCode.writeFailed, 'read original: ${e.runtimeType}');
    }
    if (expected != null && !sameBytes(current, expected)) throw StoreException(StoreErrorCode.sourceChanged);

    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final backup = File('${anchor(id, name).path}$backupMark$stamp');
    try {
      backup.parent.createSync(recursive: true);
      backup.writeAsBytesSync(current, flush: true);
      if (!sameBytes(backup.readAsBytesSync(), current)) throw const FileSystemException('reread mismatch');
    } on FileSystemException catch (e) {
      throw StoreException(StoreErrorCode.backupFailed, e.message);
    }

    try {
      await io.write(id, bytes);
      final after = await io.read(id);
      if (!sameBytes(after, bytes)) throw StoreException(StoreErrorCode.verifyFailed);
    } on Object catch (e) {
      try {
        await io.write(id, current);
      } on Object {
        // The verified backup still holds the original.
      }
      if (e is StoreException) rethrow;
      throw StoreException(StoreErrorCode.writeFailed, e.runtimeType.toString());
    }
    return SaveBackup(backup, DateTime.fromMillisecondsSinceEpoch(stamp));
  }

  List<SaveBackup> backupsOf(String id, String name) => SafeWriter.backupsOf(anchor(id, name));

  /// Keeps the newest [keep] backups of the document; [keep] <= 0 keeps all.
  int prune(String id, String name, int keep) => SafeWriter.prune(anchor(id, name), keep);

  /// Writes [backup] back; the current contents are backed up first, so a restore can be undone.
  Future<Uint8List> restore(String id, String name, SaveBackup backup, {DateTime? now}) async {
    final Uint8List bytes;
    try {
      bytes = backup.file.readAsBytesSync();
    } on FileSystemException {
      throw StoreException(StoreErrorCode.backupMissing);
    }
    await write(id, name, bytes, now: now);
    return bytes;
  }

  static String _safeName(String name) {
    final s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
    return s.isEmpty || s.startsWith('.') ? 'save$s' : s;
  }

  // FNV-1a 64-bit; stable across runs, no dependency.
  static String _hash(String s) {
    var h = 0xcbf29ce484222325;
    for (final c in s.codeUnits) {
      h ^= c;
      h *= 0x100000001b3; // wraps at 64 bits
    }
    return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }
}
