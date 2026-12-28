// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'safe_write.dart';

/// Kinkan identifiers. The macOS/iOS bundle ID and Android application ID are the same.
abstract final class Kinkan {
  static const appId = 'com.luckico.kinkan';
}

/// One battery save in a Kinkan data folder (`saves/<system>/<rom-sha256>/<core>/battery.sav`).
class KinkanSave {
  KinkanSave({
    required this.system,
    required this.romSha256,
    required this.core,
    required this.file,
    required this.modified,
    required this.size,
    required this.hasStates,
    this.title,
    this.gameId,
    this.running = false,
  });

  final String system;
  final String romSha256;
  final String core;
  final File file;
  final DateTime modified;
  final int size;

  /// Save states exist; loading one after an edit would discard the edit (K-07).
  final bool hasStates;

  /// From `link/index.json` when Kinkan provides it.
  final String? title;
  final String? gameId;
  final bool running;

  /// Stable key for leases and receipts: index game ID, else system + ROM hash.
  String get key => gameId ?? '$system-$romSha256';
}

/// Reads a Kinkan data folder the user authorized (fallback channel, technical design §6.5).
/// Works without any Kinkan change; uses `link/index.json` and leases only when Kinkan provides `link/`.
class KinkanLibrary {
  KinkanLibrary(this.root);

  final Directory root;

  static const _batteryName = 'battery.sav';
  static const leaseTtl = Duration(seconds: 30);
  static const leaseHeartbeat = Duration(seconds: 10);
  static const leaseOwner = 'goldpins';

  Directory get _saves => Directory(p.join(root.path, 'saves'));
  Directory get _link => Directory(p.join(root.path, 'link'));

  /// Whether Kinkan implements the link protocol in this folder.
  bool get hasLink => _link.existsSync();

  /// A folder looks like a Kinkan data root when it has `saves/` and a library or settings marker.
  static bool looksLikeKinkan(Directory dir) {
    bool has(String name) => FileSystemEntity.typeSync(p.join(dir.path, name)) != FileSystemEntityType.notFound;
    return has('saves') && (has('library.sqlite') || has('kinkan.json') || has('goldpins.json') || has('roms'));
  }

  /// Battery saves, newest first.
  List<KinkanSave> scan() {
    final index = _readIndex();
    final out = <KinkanSave>[];
    if (!_saves.existsSync()) return out;
    for (final sys in _dirs(_saves)) {
      if (p.basename(sys.path) == 'shared') continue;
      for (final rom in _dirs(sys)) {
        for (final core in _dirs(rom)) {
          final f = File(p.join(core.path, _batteryName));
          if (!f.existsSync()) continue;
          final stat = f.statSync();
          if (stat.size == 0) continue;
          final rel = p.relative(f.path, from: root.path).replaceAll(r'\', '/');
          final entry = index[rel];
          out.add(KinkanSave(
            system: p.basename(sys.path),
            romSha256: p.basename(rom.path),
            core: p.basename(core.path),
            file: f,
            modified: stat.modified,
            size: stat.size,
            hasStates: _hasStates(p.basename(sys.path), p.basename(rom.path), p.basename(core.path)) ||
                entry?['states_present'] == true,
            title: entry?['title'] as String?,
            gameId: entry?['game_id'] as String?,
            running: entry?['running'] == true,
          ));
        }
      }
    }
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  }

  /// Whether [file] is a battery save inside this folder's `saves/` (rejects `..` and outside paths).
  bool contains(File file) {
    final norm = p.normalize(p.absolute(file.path));
    return p.isWithin(p.normalize(p.absolute(_saves.path)), norm) && !file.path.split(RegExp(r'[\\/]')).contains('..');
  }

  /// Takes the edit lease for [save] (technical design §6.3) when Kinkan supports `link/`.
  /// Returns false when there is no link folder (nothing to coordinate with).
  bool acquireLease(KinkanSave save, {DateTime? now}) {
    if (!hasLink) return false;
    final t = now ?? DateTime.now().toUtc();
    final f = _leaseFile(save);
    if (f.existsSync()) {
      try {
        final o = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
        final beat = DateTime.tryParse(o['heartbeat'] as String? ?? '');
        if (o['owner'] != leaseOwner && beat != null && t.difference(beat) < leaseTtl) {
          throw StoreException(StoreErrorCode.leaseHeld);
        }
      } on FormatException {
        // Unreadable lease: treat as expired.
      }
    }
    f.parent.createSync(recursive: true);
    final body = jsonEncode({'owner': leaseOwner, 'started': t.toIso8601String(), 'heartbeat': t.toIso8601String()});
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(body, flush: true);
    tmp.renameSync(f.path);
    return true;
  }

  void releaseLease(KinkanSave save) {
    final f = _leaseFile(save);
    try {
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // Expires on its own.
    }
  }

  /// Receipt Kinkan merges into its index to bump `external_edit_epoch` (§6.3 step 5).
  void writeEditReceipt(KinkanSave save, List<int> newBytes, {DateTime? now}) {
    if (!hasLink) return;
    final f = File(p.join(_link.path, 'edits', '${_safe(save.key)}.json'));
    f.parent.createSync(recursive: true);
    final rel = p.relative(save.file.path, from: root.path).replaceAll(r'\', '/');
    final body = jsonEncode({
      'writer': leaseOwner,
      'path': rel,
      'size': newBytes.length,
      'edited_at': (now ?? DateTime.now().toUtc()).toIso8601String(),
    });
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(body, flush: true);
    tmp.renameSync(f.path);
  }

  /// Kinkan' auto-resume snapshot for [save] (`states/<system>/<rom>/<core>/resume.state`).
  File resumeState(KinkanSave save) =>
      File(p.join(root.path, 'states', save.system, save.romSha256, save.core, 'resume.state'));

  /// Moves the auto-resume snapshot aside after an external edit, as Kinkan does when it imports
  /// a battery save: resuming the snapshot would restore the old in-memory save and drop the edit (K-07).
  /// Renamed, never deleted. Returns the new path, or null when there was no snapshot.
  File? setAsideResume(KinkanSave save, {DateTime? now}) {
    final f = resumeState(save);
    if (!f.existsSync()) return null;
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return f.renameSync('${f.path}$backupMark$stamp');
  }

  File _leaseFile(KinkanSave save) => File(p.join(_link.path, 'leases', '${_safe(save.key)}.json'));

  static String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

  bool _hasStates(String system, String rom, String core) {
    final d = Directory(p.join(root.path, 'states', system, rom, core));
    if (!d.existsSync()) return false;
    return d.listSync().any((e) => e is File && !p.basename(e.path).startsWith('.'));
  }

  /// `link/index.json` games keyed by relative save path. Missing or malformed → empty (fallback mode).
  Map<String, Map<String, Object?>> _readIndex() {
    final f = File(p.join(_link.path, 'index.json'));
    if (!f.existsSync()) return const {};
    try {
      final o = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      if (o['schema'] != 1) return const {};
      final out = <String, Map<String, Object?>>{};
      for (final g in (o['games'] as List? ?? const [])) {
        final game = (g as Map).cast<String, Object?>();
        final save = (game['save'] as Map?)?.cast<String, Object?>();
        final path = save?['path'] as String?;
        if (path == null || path.startsWith('/') || path.split('/').contains('..') || !path.startsWith('saves/')) continue;
        out[path] = game;
      }
      return out;
    } on Object {
      return const {};
    }
  }

  static Iterable<Directory> _dirs(Directory d) sync* {
    for (final e in d.listSync(followLinks: false)) {
      if (e is Directory && !p.basename(e.path).startsWith('.')) yield e;
    }
  }
}
