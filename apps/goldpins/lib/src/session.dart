// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins_engine/goldpins_engine.dart';
import 'package:goldpins_platform/goldpins_platform.dart';

import 'store/document_store.dart';
import 'store/kinkan.dart';
import 'store/recent_files.dart';
import 'store/safe_write.dart';
import 'store/zip_writer.dart';

/// Engine identity shown on the About page.
class EngineInfo {
  const EngineInfo({required this.upstreamCommit, this.systems = const []});
  final String? upstreamCommit;

  /// Consoles whose saves this build edits, as engine ids (`gb`, `3ds`); depends on the edition of the engine.
  final List<String> systems;
}

class SaveSummary {
  SaveSummary(this.json);
  final Map<String, Object?> json;

  String get module => json['module'] as String;
  String get sessionKind => (json['session_kind'] as String?) ?? 'save';
  bool get isSinglePkm => sessionKind == 'pkm';
  bool get isPkmBundle => sessionKind == 'pkm_bundle';
  bool get isPkmSession => isSinglePkm || isPkmBundle;
  int get pkmCount => (json['pkm_count'] as int?) ?? 0;
  int get skippedCount => (json['skipped_count'] as int?) ?? 0;
  String get gameId => (json['game'] as String?) ?? '';
  String get gameName => (json['game_name'] as String?) ?? (json['game'] as String);
  String get saveType => (json['save_type'] as String?) ?? '';
  int get generation => (json['generation'] as int?) ?? 0;
  String? get trainerName => json['trainer_name'] as String?;
  String? get playTime => json['play_time'] as String?;
  int get boxCount => (json['box_count'] as int?) ?? 0;
  int get boxSlotCount => (json['box_slot_count'] as int?) ?? 30;
  bool get hasBox => (json['has_box'] as bool?) ?? (boxCount > 0);
  bool get hasParty => (json['has_party'] as bool?) ?? true;
  int get partyCount => (json['party_count'] as int?) ?? 0;
  int get maxIv => (json['max_iv'] as int?) ?? 31;
  int get maxEv => (json['max_ev'] as int?) ?? 252;
  bool get hasNature => (json['has_nature'] as bool?) ?? true;
  bool get hasAbility => (json['has_ability'] as bool?) ?? true;
  bool get hasHeldItem => (json['has_held_item'] as bool?) ?? true;
  bool get hasFriendship => (json['has_friendship'] as bool?) ?? true;
  bool get hasBall => (json['has_ball'] as bool?) ?? true;
  bool get hasPokedex => (json['has_pokedex'] as bool?) ?? false;
  bool get hasBag => (json['has_bag'] as bool?) ?? false;
  bool get hasMysteryGifts => (json['has_mystery_gifts'] as bool?) ?? false;
  bool get canRenameBoxes => (json['can_rename_boxes'] as bool?) ?? false;
  bool get hasDaycare => (json['has_daycare'] as bool?) ?? false;
  bool get hasEventFlags => (json['has_event_flags'] as bool?) ?? false;
  bool get hasHallOfFame => (json['has_hall_of_fame'] as bool?) ?? false;
  bool get hasBattleFacilities => (json['has_battle_facilities'] as bool?) ?? false;
  List<String> get issues => (json['issues'] as List).cast<String>();
  bool get editable => ((json['capabilities'] as Map)['edit'] as bool?) ?? false;
}

/// A storage location; [box] is [partyBox] for the party.
@immutable
class Loc {
  const Loc(this.box, this.slot);
  const Loc.party(this.slot) : box = partyBox;
  static const partyBox = -1;

  final int box;
  final int slot;
  bool get isParty => box == partyBox;
  Map<String, Object?> toJson() => {'box': box, 'slot': slot};

  @override
  bool operator ==(Object other) => other is Loc && other.box == box && other.slot == slot;
  @override
  int get hashCode => Object.hash(box, slot);
}

class Slot {
  Slot(this.loc, this.json);
  final Loc loc;
  final Map<String, Object?> json;

  bool get isEmpty => json['empty'] == true;
  String get speciesName => json['species_name'] as String;
  String? get nickname => json['nickname'] as String?;
  bool get isNicknamed => json['is_nicknamed'] == true;
  String get displayName => isNicknamed && (nickname?.isNotEmpty ?? false) ? nickname! : speciesName;
  int get level => json['level'] as int;
  bool get isEgg => json['is_egg'] == true;
  bool get isShiny => json['is_shiny'] == true;
  bool get isLegal => json['is_legal'] != false;
  int get gender => (json['gender'] as int?) ?? 2;
  List<int> get types => [for (final t in (json['types'] as List? ?? const [])) t as int];

  /// Current and maximum HP; only party members carry them.
  int? get hp => json['hp'] as int?;
  int? get hpMax => json['hp_max'] as int?;
  bool get locked => json['locked'] == true;
  String get sprite => json['sprite'] as String;
  String get spriteFallback => json['sprite_fallback'] as String;
}

/// One save inside a container file that holds several (a GameCube memory card, K-24).
@immutable
class SaveEntryChoice {
  const SaveEntryChoice({required this.entry, required this.gameId, required this.title});
  final String entry;
  final String gameId;

  /// Game name from the engine, in the app language.
  final String title;
}

class BoxPage {
  BoxPage(this.index, this.name, this.slots);
  final int index;
  final String? name;
  final List<Slot> slots;
}

/// Picker contents for the open game: `[id, text]` pairs.
class Choices {
  Choices(Map<String, Object?> json)
    : species = _pairs(json['species']),
      moves = _pairs(json['moves']),
      items = _pairs(json['items']),
      natures = _pairs(json['natures']),
      balls = _pairs(json['balls']),
      abilities = _pairs(json['abilities']),
      types = _pairs(json['types']),
      moveTypes = [for (final t in (json['move_types'] as List? ?? const [])) t as int],
      itemPouches = [
        for (final e in (json['item_pouches'] as List? ?? const []))
          ((e as List)[0] as String, {for (final id in e[1] as List) id as int}),
      ],
      speciesInfo = [
        for (final e in (json['species_info'] as List? ?? const [])) [for (final v in e as List) v as int],
      ];

  /// Per species id: [type1, type2, generation]; empty when the game lacks the species.
  final List<List<int>> speciesInfo;

  List<int> speciesTypes(int species) {
    final e = species >= 0 && species < speciesInfo.length ? speciesInfo[species] : const <int>[];
    if (e.length < 2) return const [];
    return e[0] == e[1] ? [e[0]] : [e[0], e[1]];
  }

  int speciesGeneration(int species) {
    final e = species >= 0 && species < speciesInfo.length ? speciesInfo[species] : const <int>[];
    return e.length > 2 ? e[2] : 0;
  }

  final List<(int, String)> species, moves, items, natures, balls, abilities, types;

  /// Bag pockets of the game in bag order: pocket type (`Medicine`, `Balls`, …) and the item ids it holds.
  final List<(String, Set<int>)> itemPouches;

  /// Type id of each move id; -1 when unknown.
  final List<int> moveTypes;

  int moveType(int move) => move > 0 && move < moveTypes.length ? moveTypes[move] : -1;

  static final _aliases = Expando<Map<int, String>>('aliases');

  /// Second names to search by (English when the app shows another language); empty when none.
  static Map<int, String> aliasesOf(List<(int, String)> list) => _aliases[list] ?? const {};

  static List<(int, String)> _pairs(Object? list) {
    final out = <(int, String)>[];
    final alias = <int, String>{};
    for (final e in (list as List? ?? const [])) {
      final row = e as List;
      out.add((row[0] as int, row[1] as String));
      if (row.length > 2) alias[row[0] as int] = row[2] as String;
    }
    if (alias.isNotEmpty) _aliases[out] = alias;
    return out;
  }

  String typeName(int id) => types.firstWhere((t) => t.$1 == id, orElse: () => (id, '#$id')).$2;
}

/// Where the open save came from and how it may be written back.
sealed class SaveSource {
  String get displayName;
}

class KinkanSource extends SaveSource {
  KinkanSource(this.library, this.save);
  final KinkanLibrary library;
  final KinkanSave save;
  @override
  String get displayName => save.title ?? p.basename(save.file.path);
}

class FileSource extends SaveSource {
  FileSource(this.name, this.path);
  final String name;

  /// Null when the platform gives no path (e.g. content URIs); then only export is possible.
  final String? path;
  @override
  String get displayName => name;
}

/// A file picked in place on iOS or Android; written back through the platform (technical design §6.7).
class DocumentSource extends SaveSource {
  DocumentSource(this.id, this.name);
  final String id;
  final String name;
  @override
  String get displayName => name;
}

/// Multiple Pokémon files or a folder opened together as a bundle; saves write back each changed file in place.
class BundleFolderSource extends SaveSource {
  BundleFolderSource(this.displayName, this.filesByKey, this.originalByKey, {this.rootDir});
  @override
  final String displayName;
  final String? rootDir;
  final Map<String, File?> filesByKey;
  final Map<String, Uint8List> originalByKey;
}

/// [DocumentIo] backed by the platform plugin.
class PlatformDocumentIo implements DocumentIo {
  PlatformDocumentIo(this.api);
  final LinkHostApi api;
  @override
  Future<Uint8List> read(String id) => api.readDocument(id);
  @override
  Future<void> write(String id, Uint8List bytes) => api.writeDocument(id, bytes);
}

/// A Kinkan save with what the engine recognized in it.
class LibraryEntry {
  LibraryEntry(this.save, this.summary);
  final KinkanSave save;

  /// Null when no specialized module recognizes the save.
  final SaveSummary? summary;
}

/// App-side error codes that are not engine or store codes.
abstract final class AppErrorCode {
  static const readFile = 'read_file';
  static const reopenFile = 'reopen_file';
  static const folderMismatch = 'folder_mismatch';
  static const notKinkanFolder = 'not_kinkan_folder';
  static const kinkanMissing = 'kinkan_missing';
  static const kinkanNotConnected = 'kinkan_not_connected';
  static const kinkanSaveNotFound = 'kinkan_save_not_found';
  static const partyLast = 'party_last';
  static const boxFull = 'box_full';
}

/// Keeps access to files opened by path so recent entries reopen after relaunch (macOS sandbox).
abstract interface class FileAccess {
  /// Remembers access while the file is still readable. False when nothing could be kept.
  Future<bool> remember(String path);

  /// Restores remembered access for this launch. False when none is remembered or it is stale.
  Future<bool> restore(String path);

  Future<void> forget(String path);
}

/// What a finished action wants the UI to tell the user.
enum Notice { saved, restored, exported, legalityFixed, batchDone, encounterGenerated, giftReceived, imported }

/// Owns the engine worker, the Kinkan library, the one open save and its undo history.
class SessionController extends ChangeNotifier {
  SessionController._(
    this._worker,
    this._platform,
    this.engineInfo,
    this.engineError,
    this._documents,
    RecentFilesStore? recentStore,
    this._fileAccess,
  ) : _recentStore = recentStore ?? RecentFilesStore();

  static const _kinkanKey = 'kinkan';
  static const _historyLimit = 50;

  final EngineWorker _worker;
  final LinkHostApi? _platform;
  final DocumentWriter? _documents;
  final RecentFilesStore _recentStore;
  final FileAccess? _fileAccess;
  final EngineInfo? engineInfo;

  /// Set when the engine could not start on this device.
  final String? engineError;

  // Library.
  KinkanLibrary? kinkan;
  List<LibraryEntry> library = const [];
  List<RecentSaveEntry> recentFiles = const [];

  /// Whether this platform can authorize a Kinkan folder (false until implemented there).
  bool linkSupported = false;

  // Open save.
  int? _handle;
  SaveSource? source;
  SaveSummary? summary;
  BoxPage? box;
  List<String?> boxNames = const [];
  List<Slot> party = const [];
  int viewRevision = 0;
  Choices? _choices;
  final Map<Loc, Choices> _slotChoices = {};
  Uint8List? _onDisk; // bytes as read from the source
  Uint8List? _current; // bytes of the current edited state
  final List<Uint8List> _undo = [];
  final List<Uint8List> _redo = [];
  bool canSaveInPlace = false;
  Map<String, Object?> _openHints = const {}; // reused when reopening snapshots (undo, redo)

  /// Asks which save to open when a file holds several; null cancels. Set by the UI.
  Future<String?> Function(List<SaveEntryChoice> choices)? chooseEntry;

  /// How many backups to keep per save after each write; 0 keeps all (F-04).
  int backupKeep = 0;

  /// Clipboard: stored-format entity of the open save type.
  String? clipboard;

  bool busy = false;

  /// Last error code (engine, store or [AppErrorCode]); cleared on the next action.
  String? errorCode;

  /// Last success notice; cleared on the next action.
  Notice? notice;

  bool get isOpen => _handle != null;
  bool get dirty => _current != null && _onDisk != null && !sameBytes(_current!, _onDisk!);
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool get editable => summary?.editable ?? false;
  bool get fromKinkan => source is KinkanSource;

  /// Shown after saving a Kinkan save that has save states (K-07).
  bool get warnStates => switch (source) {
    KinkanSource(:final save) => save.hasStates,
    _ => false,
  };

  /// [documents] enables in-place editing of picked files (iOS, Android); without it files open as copies.
  static Future<SessionController> start({
    LinkHostApi? platform,
    DocumentWriter? documents,
    RecentFilesStore? recentStore,
    FileAccess? fileAccess,
    String? initialLanguage,
  }) async {
    final worker = await EngineWorker.spawn();
    final watch = Stopwatch()..start();
    SessionController c;
    try {
      final v = await worker.version();
      final systems = [
        for (final m in (await worker.listModules()).cast<Map>())
          if (m['id'] == 'pokemon') ...(m['systems'] as List).cast<String>(),
      ];
      if (initialLanguage != null) {
        await worker.setLanguage(initialLanguage);
      }
      // Probe line for SP-02 measurements; contains no user data.
      debugPrint(
        'SP-PROBE engine_ready ms=${watch.elapsedMilliseconds} '
        'abi=${v['abi_version']} upstream=${v['upstream_commit']}',
      );
      c = SessionController._(
        worker,
        platform,
        EngineInfo(upstreamCommit: v['upstream_commit'] as String?, systems: systems),
        null,
        documents,
        recentStore,
        fileAccess,
      );
    } on EngineException catch (e) {
      debugPrint('SP-PROBE engine_failed code=${e.code} ${e.message}');
      return SessionController._(worker, platform, null, e.code, documents, recentStore, fileAccess);
    }
    c.recentFiles = await c._recentStore.load();
    await c._restoreKinkan();
    return c;
  }

  // ---- Kinkan library ----

  Future<void> _restoreKinkan() async {
    final api = _platform;
    if (api == null) return;
    linkSupported = Platform.isMacOS;
    try {
      final path = await api.restoreFolder(_kinkanKey);
      if (path != null && KinkanLibrary.looksLikeKinkan(Directory(path))) {
        kinkan = KinkanLibrary(Directory(path));
        await _scan();
      }
    } on Exception catch (e) {
      debugPrint('restore kinkan folder failed: ${e.runtimeType}');
    }
  }

  /// Asks the user for Kinkan' data folder (fallback channel, technical design §6.5).
  Future<void> connectKinkan() => _guard(() async {
    final api = _platform;
    if (api == null) return;
    final path = await api.pickFolder(_kinkanKey, _kinkanGuess());
    if (path == null) return;
    if (!KinkanLibrary.looksLikeKinkan(Directory(path))) {
      await api.forgetFolder(_kinkanKey);
      throw _AppError(AppErrorCode.notKinkanFolder);
    }
    kinkan = KinkanLibrary(Directory(path));
    await _scan();
  });

  Future<void> disconnectKinkan() => _guard(() async {
    await _platform?.forgetFolder(_kinkanKey);
    kinkan = null;
    library = const [];
  });

  Future<void> refreshLibrary() => _guard(_scan);

  /// Kinkan' default macOS data root, derived from this app's sandbox home. Null elsewhere.
  static String? _kinkanGuess() {
    if (!Platform.isMacOS) return null;
    final home = Platform.environment['HOME'] ?? '';
    final i = home.indexOf('/Library/Containers/');
    final user = i < 0 ? home : home.substring(0, i);
    return p.join(user, 'Library', 'Containers', Kinkan.appId, 'Data', 'Library', 'Application Support', Kinkan.appId);
  }

  Future<void> _scan() async {
    final lib = kinkan;
    if (lib == null || _disposed) return;
    final out = <LibraryEntry>[];
    for (final s in lib.scan()) {
      if (_disposed) return;
      SaveSummary? summary;
      try {
        final bytes = await s.file.readAsBytes();
        if (_disposed) return;
        final hints = {'system': s.system, 'rom_sha256': s.romSha256, 'file_name': p.basename(s.file.path)};
        final best = (await _worker.identify(bytes, hints: hints)).cast<Map>().first;
        if (_disposed) return;
        if (best['module'] != 'raw') {
          // For a card with several games the list shows the first one.
          final entry = best['entry'];
          final opened = await _worker.open(
            bytes,
            best['module'] as String,
            hints: entry is String ? {...hints, 'entry': entry} : hints,
          );
          summary = SaveSummary((opened['summary'] as Map).cast());
          await _worker.close(opened['handle'] as int);
        }
      } on Object catch (e) {
        if (_disposed) return;
        debugPrint('scan entry failed: ${e.runtimeType}');
      }
      out.add(LibraryEntry(s, summary));
    }
    if (_disposed) return;
    // Recognized saves first, each group newest first.
    out.sort((a, b) => (a.summary == null ? 1 : 0) - (b.summary == null ? 1 : 0));
    library = out;
  }

  // ---- Open / close ----

  Future<void> openKinkan(LibraryEntry entry) => _guard(() => _openKinkanSave(kinkan!, entry.save));

  Future<void> _openKinkanSave(KinkanLibrary lib, KinkanSave save) async {
    if (!lib.contains(save.file)) throw _AppError(AppErrorCode.readFile);
    final Uint8List bytes;
    try {
      bytes = await save.file.readAsBytes();
    } on FileSystemException {
      throw _AppError(AppErrorCode.readFile);
    }
    await _openSource(KinkanSource(lib, save), bytes, {
      'system': save.system,
      'rom_sha256': save.romSha256,
      'file_name': p.basename(save.file.path),
    });
  }

  /// Opens the save `goldpins://open?game=<id>` names (technical design §6.6). Only opens; never writes.
  Future<void> openKinkanLink(String link) => _guard(() async {
    final uri = Uri.tryParse(link);
    final id = uri?.queryParameters['game'];
    if (uri == null || uri.scheme != 'goldpins' || uri.host != 'open' || id == null || id.isEmpty) return;
    final lib = kinkan;
    if (lib == null) throw _AppError(AppErrorCode.kinkanNotConnected);
    final save = lib.scan().where((s) => s.key == id).firstOrNull;
    if (save == null) throw _AppError(AppErrorCode.kinkanSaveNotFound);
    await _openKinkanSave(lib, save);
  });

  // ---- Edit lease while a Kinkan save is open (technical design §6.3) ----

  Timer? _leaseBeat;
  KinkanSource? _leased;

  void _startLease(KinkanSource src) {
    _stopLease();
    if (!src.library.hasLink) return;
    try {
      if (!src.library.acquireLease(src.save)) return;
    } on StoreException {
      return; // Held by someone else; saving checks again.
    }
    _leased = src;
    _leaseBeat = Timer.periodic(KinkanLibrary.leaseHeartbeat, (_) {
      try {
        src.library.acquireLease(src.save);
      } on Object catch (e) {
        debugPrint('lease heartbeat failed: ${e.runtimeType}');
      }
    });
  }

  void _stopLease() {
    _leaseBeat?.cancel();
    _leaseBeat = null;
    final src = _leased;
    _leased = null;
    if (src != null) src.library.releaseLease(src.save);
  }

  /// Whether files are picked in place (writable) rather than as copies.
  bool get picksInPlace => _documents != null && _platform != null;

  /// Lets the user pick a file in place and opens it. Does nothing when cancelled.
  Future<void> pickAndOpenDocument() => _guard(() async {
    final api = _platform!;
    final picked = await api.pickDocument();
    if (picked == null) return;
    final Uint8List bytes;
    try {
      bytes = await api.readDocument(picked.id);
    } on Exception catch (e) {
      debugPrint('read document failed: ${e.runtimeType}');
      throw _AppError(AppErrorCode.readFile);
    }
    await _openSource(DocumentSource(picked.id, picked.name), bytes, {'file_name': picked.name});
  });

  Future<void> openBytes(Uint8List bytes, {String? fileName, String? path}) => _guard(() async {
    await _openSource(FileSource(fileName ?? 'save', path), bytes, {'file_name': fileName});
  });

  /// Opens a save dropped on the window or sent with "Open with" (F-01).
  Future<void> openIncoming(IncomingFile file) async {
    final link = file.link;
    if (link != null) return openKinkanLink(link);
    return _openIncomingFile(file);
  }

  static const _maxBundleFileBytes = 16 * 1024 * 1024;
  static const _maxBundleFiles = 4096;

  /// Opens one or more files/folders dropped on the window or sent with "Open with".
  Future<void> openIncomingFiles(List<IncomingFile> files) async {
    if (files.isEmpty) return;
    final link = files.where((f) => f.link != null).lastOrNull;
    if (link != null) return openKinkanLink(link.link!);
    if (files.length == 1) {
      final only = files.first;
      if (only.path != null && FileSystemEntity.isDirectorySync(only.path!)) {
        return openFolder(only.path!);
      }
      return _openIncomingFile(only);
    }
    return _guard(() => _openIncomingBundle(files));
  }

  /// Opens multiple picked files as a Pokémon bundle (or a single file directly when [items] has length 1).
  Future<void> openPickedFiles(List<(String name, String? path, Uint8List bytes)> items) => _guard(() async {
    if (items.isEmpty) return;
    if (items.length == 1) {
      final (name, path, bytes) = items.first;
      await _openSource(FileSource(name, path), bytes, {'file_name': name});
      return;
    }
    final filesByKey = <String, File?>{};
    final originalByKey = <String, Uint8List>{};
    final zip = ZipWriter();
    final usedNames = <String>{};
    for (final (rawName, path, bytes) in items) {
      if (bytes.isEmpty || bytes.length > _maxBundleFileBytes) continue;
      final key = _uniqueKey(rawName, usedNames);
      filesByKey[key] = path == null ? null : File(path);
      originalByKey[key] = bytes;
      zip.add(key, bytes);
    }
    if (originalByKey.isEmpty) throw _AppError(AppErrorCode.readFile);
    final label = '${items.first.$1} (+${items.length - 1})';
    final src = BundleFolderSource(label, filesByKey, originalByKey);
    await _openSource(src, zip.finish(), {'file_name': '$label.zip'});
  });

  /// Opens a folder of Pokémon files recursively as a bundle.
  Future<void> openFolder(String dirPath) => _guard(() async {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) throw _AppError(AppErrorCode.readFile);
    final filesByKey = <String, File?>{};
    final originalByKey = <String, Uint8List>{};
    final zip = ZipWriter();
    final entries = <File>[];
    try {
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        final len = await e.length();
        if (len <= 0 || len > _maxBundleFileBytes) continue;
        entries.add(e);
        if (entries.length >= _maxBundleFiles) break;
      }
    } on FileSystemException {
      throw _AppError(AppErrorCode.readFile);
    }
    entries.sort((a, b) => a.path.compareTo(b.path));
    for (final f in entries) {
      final rel = p.relative(f.path, from: dirPath).replaceAll('\\', '/');
      try {
        final bytes = await f.readAsBytes();
        filesByKey[rel] = f;
        originalByKey[rel] = bytes;
        zip.add(rel, bytes);
      } on FileSystemException {
        // Skip unreadable entries.
      }
    }
    if (originalByKey.isEmpty) throw EngineException(EngineErrorCode.unsupportedSave, 'No Pokémon files in folder.');
    final label = p.basename(dirPath);
    final src = BundleFolderSource(label, filesByKey, originalByKey, rootDir: dirPath);
    await _openSource(src, zip.finish(), {'file_name': '$label.zip'});
  });

  Future<void> _openIncomingBundle(List<IncomingFile> incoming) async {
    final filesByKey = <String, File?>{};
    final originalByKey = <String, Uint8List>{};
    final zip = ZipWriter();
    final usedNames = <String>{};
    String? rootDir;

    for (final item in incoming) {
      if (item.documentId != null) {
        final api = _platform;
        if (api == null) continue;
        try {
          final bytes = await api.readDocument(item.documentId!);
          if (bytes.isEmpty || bytes.length > _maxBundleFileBytes) continue;
          final key = _uniqueKey(item.name, usedNames);
          filesByKey[key] = null;
          originalByKey[key] = bytes;
          zip.add(key, bytes);
        } on Exception {
          // Skip unreadable document.
        }
        continue;
      }
      final path = item.path;
      if (path == null) continue;
      if (FileSystemEntity.isDirectorySync(path)) {
        rootDir ??= path;
        final dirName = p.basename(path);
        final list = <File>[];
        try {
          await for (final e in Directory(path).list(recursive: true, followLinks: false)) {
            if (e is! File) continue;
            if (p.basename(e.path).startsWith('.')) continue;
            final len = await e.length();
            if (len <= 0 || len > _maxBundleFileBytes) continue;
            list.add(e);
            if (list.length + originalByKey.length >= _maxBundleFiles) break;
          }
        } on FileSystemException {
          continue;
        }
        list.sort((a, b) => a.path.compareTo(b.path));
        for (final f in list) {
          final rel = '$dirName/${p.relative(f.path, from: path).replaceAll('\\', '/')}';
          final key = _uniqueKey(rel, usedNames);
          try {
            final bytes = await f.readAsBytes();
            filesByKey[key] = f;
            originalByKey[key] = bytes;
            zip.add(key, bytes);
          } on FileSystemException {
            // Skip unreadable file.
          }
        }
      } else {
        final f = File(path);
        try {
          final len = await f.length();
          if (len <= 0 || len > _maxBundleFileBytes) continue;
          final bytes = await f.readAsBytes();
          final key = _uniqueKey(item.name, usedNames);
          filesByKey[key] = f;
          originalByKey[key] = bytes;
          zip.add(key, bytes);
        } on FileSystemException {
          // Skip unreadable file.
        }
      }
    }
    if (originalByKey.isEmpty) throw _AppError(AppErrorCode.readFile);
    final label = incoming.length == 1 ? incoming.first.name : '${incoming.first.name} (+${incoming.length - 1})';
    final src = BundleFolderSource(label, filesByKey, originalByKey, rootDir: rootDir);
    await _openSource(src, zip.finish(), {'file_name': '$label.zip'});
  }

  static String _uniqueKey(String raw, Set<String> used) {
    final clean = raw.replaceAll('\\', '/');
    if (used.add(clean)) return clean;
    final dir = p.posix.dirname(clean);
    final stem = p.posix.basenameWithoutExtension(clean);
    final ext = p.posix.extension(clean);
    for (var i = 2; ; i++) {
      final candidate = dir == '.' ? '$stem ($i)$ext' : '$dir/$stem ($i)$ext';
      if (used.add(candidate)) return candidate;
    }
  }

  Future<void> _openIncomingFile(IncomingFile file) => _guard(() async {
    final id = file.documentId;
    final path = file.path;
    final Uint8List bytes;
    if (id != null) {
      final api = _platform;
      if (api == null) throw _AppError(AppErrorCode.readFile);
      try {
        bytes = await api.readDocument(id);
      } on Exception catch (e) {
        debugPrint('read incoming document failed: ${e.runtimeType}');
        throw _AppError(AppErrorCode.readFile);
      }
      await _openSource(DocumentSource(id, file.name), bytes, {'file_name': file.name});
    } else if (path != null) {
      try {
        bytes = await File(path).readAsBytes();
      } on FileSystemException {
        throw _AppError(AppErrorCode.readFile);
      }
      await _openSource(FileSource(file.name, path), bytes, {'file_name': file.name});
    }
  });

  Future<void> openRecent(RecentSaveEntry entry) => _guard(() async {
    if (entry.isDocument) {
      final api = _platform;
      if (api == null) throw _AppError(AppErrorCode.readFile);
      final Uint8List bytes;
      try {
        bytes = await api.readDocument(entry.path);
      } on Exception catch (e) {
        debugPrint('reopen document failed: ${e.runtimeType}');
        throw _AppError(AppErrorCode.reopenFile);
      }
      await _openSource(DocumentSource(entry.path, entry.name), bytes, {'file_name': entry.name});
      return;
    }
    final file = File(entry.path);
    final access = _fileAccess;
    // Without restored access the sandbox hides the file, so a failed read says nothing about whether it exists.
    final granted = access == null || await _try(() => access.restore(entry.path), false);
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException {
      if (!granted) throw _AppError(AppErrorCode.reopenFile);
      if (!file.existsSync()) {
        recentFiles = await _recentStore.remove(entry.path);
        await _forgetAccess(entry.path);
      }
      throw _AppError(AppErrorCode.readFile);
    }
    await _openSource(FileSource(entry.name, entry.path), bytes, {'file_name': entry.name});
  });

  // ---- Folder access for saving in place (macOS sandbox) ----

  static const _saveFolderKey = 'save-folder:';

  /// The open file's folder can be granted so saves land in place with their backups beside them.
  bool get canGrantSaveFolder =>
      Platform.isMacOS && _platform != null && !canSaveInPlace && source is FileSource && (source as FileSource).path != null;

  /// Whether the folder of [path] is writable, restoring a folder grant (its own or an ancestor's) first.
  Future<bool> _canWriteBeside(String path) async {
    final dir = File(path).parent;
    if (SafeWriter.canWriteIn(dir)) return true;
    final api = _platform;
    if (!Platform.isMacOS || api == null) return false;
    for (var d = dir.path; ; d = p.dirname(d)) {
      final granted = await _try(() => api.restoreFolder('$_saveFolderKey$d'), null);
      if (granted != null && SafeWriter.canWriteIn(dir)) return true;
      if (p.dirname(d) == d) return false;
    }
  }

  /// [path] with symbolic links resolved, so /tmp and /private/tmp compare equal (K-33).
  static String _realPath(String path) {
    try {
      return Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return path;
    }
  }

  /// Asks the user for access to the open file's folder; on success later saves go in place.
  Future<void> grantSaveFolder() => _guard(() async {
    final src = source;
    final api = _platform;
    if (src is! FileSource || src.path == null || api == null) return;
    final dir = File(src.path!).parent.path;
    final key = '$_saveFolderKey$dir';
    final picked = await api.pickFolder(key, dir);
    if (picked == null) return;
    final pickedReal = _realPath(picked);
    final dirReal = _realPath(dir);
    if (!p.equals(pickedReal, dirReal) && !p.isWithin(pickedReal, dirReal)) {
      await api.forgetFolder(key);
      throw _AppError(AppErrorCode.folderMismatch);
    }
    canSaveInPlace = SafeWriter.canWriteIn(Directory(dir));
    if (!canSaveInPlace) {
      await api.forgetFolder(key);
      throw StoreException(StoreErrorCode.folderNotWritable);
    }
  });

  Future<void> removeRecent(RecentSaveEntry entry) async {
    recentFiles = await _recentStore.remove(entry.path);
    await _forgetAccess(entry.path);
    notifyListeners();
  }

  Future<void> clearRecent() async {
    final paths = [for (final r in recentFiles) r.path];
    recentFiles = await _recentStore.clear();
    for (final path in paths) {
      await _forgetAccess(path);
    }
    notifyListeners();
  }

  Future<void> _forgetAccess(String path) async {
    final access = _fileAccess;
    if (access == null) return;
    await _try(() async {
      await access.forget(path);
      return true;
    }, false);
  }

  static Future<T> _try<T>(Future<T> Function() f, T fallback) async {
    try {
      return await f();
    } on Exception catch (e) {
      debugPrint('file access failed: ${e.runtimeType}');
      return fallback;
    }
  }

  Future<void> _openSource(SaveSource src, Uint8List bytes, Map<String, Object?> hints) async {
    final watch = Stopwatch()..start();
    final candidates = (await _worker.identify(bytes, hints: hints)).cast<Map>();
    final best = candidates.first;
    // Only the Pokémon module has a screen so far; other saves are not supported yet.
    if (best['module'] != 'pokemon') {
      await _closeCurrent();
      throw EngineException(EngineErrorCode.unsupportedSave, 'best candidate: ${best['module']}');
    }
    // A memory card can hold several games; ask before closing the current save.
    final entries = [
      for (final c in candidates)
        if (c['module'] == 'pokemon' && c['entry'] is String)
          SaveEntryChoice(
            entry: c['entry'] as String,
            gameId: c['game'] as String,
            title: (c['title'] as String?) ?? c['game'] as String,
          ),
    ];
    if (entries.length > 1) {
      final choose = chooseEntry;
      if (choose == null) throw EngineException(EngineErrorCode.multipleSaves, 'no chooser');
      final picked = await choose(entries);
      if (picked == null) return;
      hints = {...hints, 'entry': picked};
    }
    await _closeCurrent();
    final opened = await _worker.open(bytes, 'pokemon', hints: hints);
    _openHints = hints;
    _handle = opened['handle'] as int;
    summary = SaveSummary((opened['summary'] as Map).cast());
    source = src;
    if (src is KinkanSource) _startLease(src);
    _onDisk = bytes;
    _current = bytes;
    _undo.clear();
    _redo.clear();
    canSaveInPlace = switch (src) {
      KinkanSource(:final save) => SafeWriter.canWriteIn(save.file.parent),
      FileSource(:final path) => path != null && await _canWriteBeside(path),
      DocumentSource() => _documents != null,
      BundleFolderSource(:final filesByKey) => await _canWriteBundle(filesByKey),
    };
    await _loadView(0);
    await _recordRecentSource(src);
    debugPrint('SP-PROBE open_ms=${watch.elapsedMilliseconds} bytes=${bytes.length}');
  }

  Future<void> _recordRecentSource(SaveSource src) async {
    if (src case FileSource(:final path?, :final displayName)) {
      final access = _fileAccess;
      if (access != null) await _try(() => access.remember(path), false);
      recentFiles = await _recentStore.record(
        RecentSaveEntry(
          path: path,
          name: displayName,
          openedAt: DateTime.now(),
          gameTitle: summary?.gameName,
          gameId: summary?.gameId,
          generation: summary?.generation ?? 0,
          sprite: leadSprite,
          partySprites: partySprites,
        ),
      );
    } else if (src case DocumentSource(:final id, :final displayName)) {
      recentFiles = await _recentStore.record(
        RecentSaveEntry(
          path: id,
          name: displayName,
          openedAt: DateTime.now(),
          gameTitle: summary?.gameName,
          gameId: summary?.gameId,
          generation: summary?.generation ?? 0,
          sprite: leadSprite,
          partySprites: partySprites,
          isDocument: true,
        ),
      );
    }
  }

  Future<void> close() => _guard(_closeCurrent);

  Future<void> _closeCurrent() async {
    _stopLease();
    final h = _handle;
    _handle = null;
    summary = null;
    box = null;
    boxNames = const [];
    party = const [];
    viewRevision++;
    source = null;
    _choices = null;
    _slotChoices.clear();
    _onDisk = null;
    _current = null;
    _undo.clear();
    _redo.clear();
    canSaveInPlace = false;
    if (h != null) await _worker.close(h);
  }

  // ---- Browsing ----

  Future<void> showBox(int index) => _guard(() => _loadView(index));

  Future<void> setLanguage(String code) async {
    if (engineInfo == null) return;
    await _worker.setLanguage(code);
    _choices = null;
    _slotChoices.clear();
    if (_handle != null || kinkan != null) {
      await _guard(() async {
        final h = _handle;
        if (h != null) {
          final sum = await _worker.call(h, {'op': 'summary'}) as Map;
          summary = SaveSummary(sum.cast());
          await _loadView(box?.index ?? 0);
        }
        if (kinkan != null) {
          await _scan();
        }
      });
    }
  }

  Future<void> _loadView(int index) async {
    final h = _handle!;
    final sum = summary;
    final namesRaw = (await _worker.call(h, {'op': 'box_names'})) as List;
    boxNames = [for (final n in namesRaw) n as String?];
    if (sum == null || sum.hasBox || sum.isSinglePkm) {
      final safeIndex = sum != null && sum.boxCount > 0 ? index.clamp(0, sum.boxCount - 1) : 0;
      final json = await _worker.call(h, {'op': 'box', 'box': safeIndex}) as Map;
      final slots = json['slots'] as List;
      box = BoxPage(safeIndex, json['name'] as String?, [
        for (var i = 0; i < slots.length; i++) Slot(Loc(safeIndex, i), (slots[i] as Map).cast()),
      ]);
    } else {
      box = BoxPage(0, null, const []);
    }
    if (sum == null || sum.hasParty) {
      final pj = (await _worker.call(h, {'op': 'party'}) as Map)['slots'] as List;
      party = [
        for (var i = 0; i < 6; i++) Slot(Loc.party(i), i < pj.length ? (pj[i] as Map).cast() : const {'empty': true}),
      ];
    } else {
      party = const [];
    }
    viewRevision++;
  }

  /// Sprite of the first creature in the party, else in the open box; null when there is none.
  String? get leadSprite =>
      [...party, ...?box?.slots].where((s) => !s.isEmpty && !s.isEgg).map((s) => s.sprite).firstOrNull;

  /// Sprites of the active party (up to 6); falls back to up to 4 open-box creatures for storage saves.
  List<String> get partySprites {
    final active = party.where((s) => !s.isEmpty && !s.isEgg).map((s) => s.sprite).take(6).toList();
    if (active.isNotEmpty) return active;
    return [for (final s in (box?.slots ?? const <Slot>[]).where((s) => !s.isEmpty && !s.isEgg).take(4)) s.sprite];
  }

  Future<Map<String, Object?>> detail(Loc at) async =>
      ((await _worker.call(_handle!, {'op': 'get_pkm', 'at': at.toJson()})) as Map).cast();

  Future<Choices> choices({Loc? at}) async {
    if (at != null && (summary?.isPkmBundle ?? false)) {
      final cached = _slotChoices[at];
      if (cached != null) return cached;
      final loaded = Choices(((await _worker.call(_handle!, {'op': 'choices', 'at': at.toJson()})) as Map).cast());
      _slotChoices[at] = loaded;
      return loaded;
    }
    return _choices ??= Choices(((await _worker.call(_handle!, {'op': 'choices'})) as Map).cast());
  }

  Future<bool> _canWriteBundle(Map<String, File?> filesByKey) async {
    final dirs = <String>{};
    var hasFile = false;
    for (final f in filesByKey.values) {
      if (f == null) return false;
      hasFile = true;
      dirs.add(f.parent.path);
    }
    if (!hasFile) return false;
    for (final d in dirs) {
      if (!await _canWriteBeside(p.join(d, '_'))) return false;
    }
    return true;
  }

  // ---- Editing (each step is undoable) ----

  Future<void> setPkm(Loc at, Map<String, Object?> changes) =>
      _mutate({'op': 'set_pkm', 'at': at.toJson(), 'changes': changes});

  Future<void> move(Loc from, Loc to) =>
      from == to ? Future.value() : _mutate({'op': 'move', 'from': from.toJson(), 'to': to.toJson()});

  Future<void> delete(Loc at) => _mutate({'op': 'delete', 'at': at.toJson()});

  Future<void> copy(Loc at) => _guard(() async {
    clipboard = ((await _worker.call(_handle!, {'op': 'export_pkm', 'at': at.toJson()})) as Map)['data'] as String;
  });

  Future<void> paste(Loc at) {
    final data = clipboard;
    if (data == null) return Future.value();
    return _mutate({'op': 'import_pkm', 'at': at.toJson(), 'data': data});
  }

  // ---- SP-07: Legality ----

  Future<Map<String, Object?>> checkLegality(Loc at) async =>
      ((await _worker.call(_handle!, {'op': 'check_legality', 'at': at.toJson()})) as Map).cast();

  Future<Map<String, Object?>?> fixLegality(Loc at, {bool regenerate = false}) => _mutateResult({
    'op': 'fix_legality',
    'at': at.toJson(),
    'regenerate': regenerate,
  }, successNotice: Notice.legalityFixed);

  // ---- SP-08: Trainer, Bag, Pokédex, Misc ----

  Future<Map<String, Object?>> getTrainer() async =>
      ((await _worker.call(_handle!, {'op': 'get_trainer'})) as Map).cast();

  Future<Map<String, Object?>?> setTrainer(Map<String, Object?> changes) =>
      _mutateResult({'op': 'set_trainer', 'changes': changes});

  Future<Map<String, Object?>> getBag() async => ((await _worker.call(_handle!, {'op': 'get_bag'})) as Map).cast();

  Future<Map<String, Object?>?> setBagPouch(int pouch, List<Map<String, Object?>> items) =>
      _mutateResult({'op': 'set_bag_pouch', 'pouch': pouch, 'items': items});

  Future<Map<String, Object?>?> giveAllPouchItems(int pouch, {int count = 0}) =>
      _mutateResult({'op': 'give_all_pouch_items', 'pouch': pouch, 'count': count});

  Future<Map<String, Object?>> getPokedex() async =>
      ((await _worker.call(_handle!, {'op': 'get_pokedex'})) as Map).cast();

  Future<Map<String, Object?>?> setPokedexEntry(int species, {required bool seen, required bool caught}) =>
      _mutateResult({'op': 'set_pokedex_entry', 'species': species, 'seen': seen, 'caught': caught});

  Future<Map<String, Object?>?> pokedexBatch(String action) => _mutateResult({'op': 'pokedex_batch', 'action': action});

  Future<Map<String, Object?>> getMisc() async => ((await _worker.call(_handle!, {'op': 'get_misc'})) as Map).cast();

  Future<Map<String, Object?>?> setBoxName(int box, String name) =>
      _mutateResult({'op': 'set_box_name', 'box': box, 'name': name});

  // ---- F-11 advanced fields and F-23 game-specific editors (engine forms) ----

  Future<Map<String, Object?>> getPkmFields(Loc at) async =>
      ((await _worker.call(_handle!, {'op': 'get_pkm_fields', 'at': at.toJson()})) as Map).cast();

  Future<Map<String, Object?>?> setPkmFields(Loc at, Map<String, Object?> changes) =>
      _mutateResult({'op': 'set_pkm_fields', 'at': at.toJson(), 'changes': changes});

  /// Editors this save offers: `{id, title, text}`; ids starting with `block:` are raw save blocks.
  Future<List<Map<String, Object?>>> listEditors() async {
    final res = (await _worker.call(_handle!, {'op': 'list_editors'})) as Map;
    return [for (final e in (res['editors'] as List? ?? const [])) (e as Map).cast<String, Object?>()];
  }

  Future<Map<String, Object?>> getEditor(String id) async =>
      ((await _worker.call(_handle!, {'op': 'get_editor', 'id': id})) as Map).cast();

  Future<Map<String, Object?>?> setEditor(String id, Map<String, Object?> changes) =>
      _mutateResult({'op': 'set_editor', 'id': id, 'changes': changes});

  /// Runs one of an editor's buttons (fill, clear, move a pass); returns the editor's form.
  Future<Map<String, Object?>?> editorAction(String id, String action) =>
      _mutateResult({'op': 'editor_action', 'id': id, 'action': action});

  /// A file of an editor: `{name, extension, data}` and, for pictures, `{width, height, rgba}` (base64).
  Future<Map<String, Object?>> editorExport(String id, String file) async =>
      ((await _worker.call(_handle!, {'op': 'editor_export', 'id': id, 'file': file})) as Map).cast();

  Future<Map<String, Object?>?> editorImport(String id, String file, Uint8List data) => _mutateResult({
    'op': 'editor_import',
    'id': id,
    'file': file,
    'data': base64Encode(data),
  }, successNotice: Notice.imported);

  Future<Map<String, Object?>?> editorImportImage(String id, String file, Uint8List rgba, int width, int height) =>
      _mutateResult({
        'op': 'editor_import_image',
        'id': id,
        'file': file,
        'rgba': base64Encode(rgba),
        'width': width,
        'height': height,
      }, successNotice: Notice.imported);

  // ---- K-31: Pokédex details, Pokémon library, box export ----

  /// Whether this save records more than seen and caught for each species.
  Future<bool> hasDexDetail() async =>
      (((await _worker.call(_handle!, {'op': 'has_dex_detail'})) as Map)['supported'] as bool?) ?? false;

  Future<Map<String, Object?>> getDexDetail(int species) async =>
      ((await _worker.call(_handle!, {'op': 'get_dex_detail', 'species': species})) as Map).cast();

  Future<Map<String, Object?>?> setDexDetail(int species, Map<String, Object?> changes) =>
      _mutateResult({'op': 'set_dex_detail', 'species': species, 'changes': changes});

  Future<Map<String, Object?>?> dexDetailAction(int species, String action) =>
      _mutateResult({'op': 'dex_detail_action', 'species': species, 'action': action});

  /// Pokémon found in [files] (single Pokémon files or other saves): `{items, skipped}`.
  Future<Map<String, Object?>> libraryRead(List<(String, Uint8List)> files) async =>
      ((await _worker.call(_handle!, {
                'op': 'library_read',
                'files': [
                  for (final (name, data) in files) {'name': name, 'data': base64Encode(data)},
                ],
              }))
              as Map)
          .cast();

  /// Copies a gathered Pokémon (its `data`) into the first free box slot.
  Future<Map<String, Object?>?> libraryTake(String data) =>
      _mutateResult({'op': 'library_take', 'data': data}, successNotice: Notice.imported);

  /// Every occupied box slot as a file, one folder per box: `[(path, bytes)]`. [box] limits it to one box.
  Future<List<(String, Uint8List)>> exportBoxes({int? box}) async {
    final res = (await _worker.call(_handle!, {'op': 'export_boxes', 'box': ?box})) as Map;
    return [
      for (final f in (res['files'] as List? ?? const []))
        ((f as Map)['name'] as String, base64Decode(f['data'] as String)),
    ];
  }

  // ---- F-23: Event flags and values, Hall of Fame, battle facilities ----

  /// Named flags and values of the open save. Each entry has a stable `id` to send back.
  Future<({List<Map<String, Object?>> flags, List<Map<String, Object?>> values})> getEvents() async {
    final res = (await _worker.call(_handle!, {'op': 'get_event_flags'})) as Map;
    List<Map<String, Object?>> list(Object? l) => [
      for (final e in (l as List? ?? const [])) (e as Map).cast<String, Object?>(),
    ];
    return (flags: list(res['flags']), values: list(res['values']));
  }

  Future<List<Map<String, Object?>>> getEventFlags() async => (await getEvents()).flags;

  Future<Map<String, Object?>?> setEventFlag(String id, bool value) => _mutateResult({
    'op': 'set_event_flags',
    'changes': [
      {'id': id, 'value': value},
    ],
  });

  Future<Map<String, Object?>?> setEventValue(String id, int value) => _mutateResult({
    'op': 'set_event_flags',
    'changes': [
      {'id': id, 'value': value},
    ],
  });

  Future<List<Map<String, Object?>>> getBattleFacilities() async {
    final res = (await _worker.call(_handle!, {'op': 'get_battle_facilities'})) as Map;
    return [for (final e in (res['facilities'] as List? ?? const [])) (e as Map).cast<String, Object?>()];
  }

  Future<Map<String, Object?>?> setBattleRecord(String id, int value) => _mutateResult({
    'op': 'set_battle_records',
    'changes': [
      {'id': id, 'value': value},
    ],
  });

  Future<List<Map<String, Object?>>> getHallOfFame() async {
    final res = (await _worker.call(_handle!, {'op': 'get_hall_of_fame'})) as Map;
    return [for (final e in (res['teams'] as List? ?? const [])) (e as Map).cast<String, Object?>()];
  }

  // ---- SP-09: Single PKM / Showdown, Batch Edit, Encounters, Mystery Gifts ----

  Future<Map<String, Object?>> exportPkmFile(Loc at) async =>
      ((await _worker.call(_handle!, {'op': 'export_pkm_file', 'at': at.toJson()})) as Map).cast();

  Future<Map<String, Object?>?> importPkmFile(Loc at, Uint8List bytes) => _mutateResult({
    'op': 'import_pkm_file',
    'at': at.toJson(),
    'data': base64Encode(bytes),
  }, successNotice: Notice.imported);

  /// Batch-imports Pokémon files (and/or ZIP archives) into free box slots starting at ([box], [startSlot]).
  Future<Map<String, Object?>?> importPkmBatch(
    List<(String name, Uint8List bytes)> files, {
    required int box,
    int startSlot = 0,
    bool sameGenOnly = false,
  }) => _mutateResult({
    'op': 'import_pkm_batch',
    'box': box,
    'start_slot': startSlot,
    'same_gen_only': sameGenOnly,
    'files': [
      for (final (name, data) in files) {'name': name, 'data': base64Encode(data)},
    ],
  }, successNotice: Notice.imported);

  /// Recursively reads files in [dirPath] and batch-imports all supported Pokémon into [box].
  Future<Map<String, Object?>?> importPkmFromFolder(String dirPath, {required int box, int startSlot = 0}) async {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      reportError(AppErrorCode.readFile);
      return null;
    }
    final list = <(String, Uint8List)>[];
    final entries = <File>[];
    try {
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        if (p.basename(e.path).startsWith('.')) continue;
        final len = await e.length();
        if (len <= 0 || len > _maxBundleFileBytes) continue;
        entries.add(e);
        if (entries.length >= _maxBundleFiles) break;
      }
    } on FileSystemException {
      reportError(AppErrorCode.readFile);
      return null;
    }
    entries.sort((a, b) => a.path.compareTo(b.path));
    for (final f in entries) {
      try {
        list.add((p.relative(f.path, from: dirPath), await f.readAsBytes()));
      } on FileSystemException {
        // Skip unreadable files.
      }
    }
    if (list.isEmpty) return {'imported': 0, 'skipped': 0, 'converted': 0, 'box_full': false};
    return importPkmBatch(list, box: box, startSlot: startSlot);
  }

  /// When a full editable save is open, tries to import dropped Pokémon file(s) / ZIP / folder directly into [box].
  /// Returns the batch import result when handled, or null if the drop is a full save that should open normally.
  Future<Map<String, Object?>?> tryImportDroppedIntoOpenSave(List<IncomingFile> incoming, {required int box}) async {
    final sum = summary;
    if (!isOpen || sum == null || sum.isPkmSession || !editable || !sum.hasBox) return null;
    if (incoming.isEmpty || incoming.any((f) => f.link != null)) return null;

    // Single non-directory file: only intercept if the engine identifies it as a PKM file or PKM ZIP (not a full save).
    if (incoming.length == 1) {
      final only = incoming.first;
      final isDir = only.path != null && FileSystemEntity.isDirectorySync(only.path!);
      if (!isDir) {
        final bytes = await _readIncomingBytes(only);
        if (bytes == null) return null;
        final candidates = await _worker.identify(bytes, hints: {'file_name': only.name});
        final reasons = [
          for (final c in candidates)
            if (c is Map && c['module'] == 'pokemon') (c['reason'] as String? ?? ''),
        ];
        final isPkmDrop = reasons.isNotEmpty && reasons.every((r) => r == 'pkm' || r == 'pkm_bundle');
        if (!isPkmDrop) return null;
        return importPkmBatch([(only.name, bytes)], box: box);
      }
      return importPkmFromFolder(only.path!, box: box);
    }

    // Multiple files / folders dropped onto an open save: collect all files and batch-import into the box.
    final items = <(String, Uint8List)>[];
    for (final item in incoming) {
      if (item.path != null && FileSystemEntity.isDirectorySync(item.path!)) {
        final dir = Directory(item.path!);
        final list = <File>[];
        try {
          await for (final e in dir.list(recursive: true, followLinks: false)) {
            if (e is! File || p.basename(e.path).startsWith('.')) continue;
            final len = await e.length();
            if (len <= 0 || len > _maxBundleFileBytes) continue;
            list.add(e);
            if (list.length + items.length >= _maxBundleFiles) break;
          }
        } on FileSystemException {
          continue;
        }
        list.sort((a, b) => a.path.compareTo(b.path));
        for (final f in list) {
          try {
            items.add((p.basename(f.path), await f.readAsBytes()));
          } on FileSystemException {
            // Skip unreadable file.
          }
        }
      } else {
        final bytes = await _readIncomingBytes(item);
        if (bytes != null) items.add((item.name, bytes));
      }
    }
    if (items.isEmpty) return null;
    return importPkmBatch(items, box: box);
  }

  Future<Uint8List?> _readIncomingBytes(IncomingFile item) async {
    try {
      if (item.documentId != null) {
        final api = _platform;
        if (api == null) return null;
        return await api.readDocument(item.documentId!);
      }
      if (item.path != null) {
        final f = File(item.path!);
        final len = await f.length();
        if (len <= 0 || len > _maxBundleFileBytes) return null;
        return await f.readAsBytes();
      }
    } on Object {
      return null;
    }
    return null;
  }

  Future<String> exportShowdown(Loc at) async =>
      (((await _worker.call(_handle!, {'op': 'export_showdown', 'at': at.toJson()})) as Map)['text'] as String?) ?? '';

  Future<Map<String, Object?>?> importShowdown(Loc at, String text) =>
      _mutateResult({'op': 'import_showdown', 'at': at.toJson(), 'text': text}, successNotice: Notice.imported);

  Future<Map<String, Object?>?> batchEdit(Map<String, Object?> request) =>
      _mutateResult({'op': 'batch_edit', ...request}, successNotice: Notice.batchDone);

  /// Moves the selected Pokémon into the free slots of [box] as one undo step (F-12).
  /// Null when nothing moved, with [errorCode] set ([AppErrorCode.boxFull] when [box] has no free slot).
  Future<Map<String, Object?>?> moveMany(List<Loc> locs, int box) async {
    final h = _handle;
    if (h == null) return null;
    final slots = ((await _worker.call(h, {'op': 'box', 'box': box})) as Map)['slots'] as List;
    if (!slots.any((s) => (s as Map)['empty'] == true && s['locked'] != true)) {
      reportError(AppErrorCode.boxFull);
      return null;
    }
    return _mutateResult({
      'op': 'move_many',
      'locs': [for (final l in locs) l.toJson()],
      'box': box,
    }, successNotice: Notice.batchDone);
  }

  /// Deletes the selected Pokémon as one undo step; the last party member stays (F-12).
  Future<Map<String, Object?>?> deleteMany(List<Loc> locs) => _mutateResult({
    'op': 'batch_edit',
    'scope': 'selection',
    'locs': [for (final l in locs) l.toJson()],
    'action': 'delete',
    'filter': {'exclude_eggs': false},
  }, successNotice: Notice.batchDone);

  Future<List<Map<String, Object?>>> searchEncounters(int species, {int limit = 30}) async {
    final res =
        ((await _worker.call(_handle!, {'op': 'search_encounters', 'species': species, 'limit': limit})) as Map);
    return [for (final e in (res['encounters'] as List? ?? const [])) (e as Map).cast<String, Object?>()];
  }

  /// Fixed traits, starting moves, possible abilities and base stats of one search result (read-only).
  Future<Map<String, Object?>> encounterDetail(int species, int encounterIndex) async => ((await _worker.call(
    _handle!,
    {'op': 'encounter_detail', 'species': species, 'encounter_index': encounterIndex},
  )) as Map).cast();

  Future<Map<String, Object?>?> generateEncounter(int species, int encounterIndex, {Loc? at, bool shiny = false}) =>
      _mutateResult({
        'op': 'generate_encounter',
        'species': species,
        'encounter_index': encounterIndex,
        if (at != null) 'at': at.toJson(),
        'shiny': shiny,
      }, successNotice: Notice.encounterGenerated);

  Future<Map<String, Object?>?> createPokemon(Loc at, int species, {bool shiny = false}) => _mutateResult({
    'op': 'create_pokemon',
    'species': species,
    'at': at.toJson(),
    'shiny': shiny,
  }, successNotice: Notice.encounterGenerated);

  Future<Map<String, Object?>> getMysteryGifts() async =>
      ((await _worker.call(_handle!, {'op': 'get_mystery_gifts'})) as Map).cast();

  Future<Map<String, Object?>?> importMysteryGift(int index, Uint8List bytes, {String? extension}) => _mutateResult({
    'op': 'import_mystery_gift',
    'index': index,
    'data': base64Encode(bytes),
    'extension': ?extension,
  }, successNotice: Notice.imported);

  Future<Map<String, Object?>?> deleteMysteryGift(int index) =>
      _mutateResult({'op': 'delete_mystery_gift', 'index': index});

  Future<Map<String, Object?>?> receiveMysteryGift(int index, {Loc? at}) => _mutateResult({
    'op': 'receive_mystery_gift',
    'index': index,
    if (at != null) 'at': at.toJson(),
  }, successNotice: Notice.giftReceived);

  Future<Map<String, Object?>?> _mutateResult(Map<String, Object?> request, {Notice? successNotice}) async {
    Map<String, Object?>? out;
    await _guard(() async {
      final h = _handle!;
      final before = _current!;
      try {
        final raw = await _worker.call(h, request);
        if (raw is Map) out = raw.cast<String, Object?>();
        final after = await _worker.serialize(h);
        _undo.add(before);
        if (_undo.length > _historyLimit) _undo.removeAt(0);
        _redo.clear();
        _current = after;
        summary = SaveSummary((await _worker.call(h, {'op': 'summary'}) as Map).cast());
      } on EngineException catch (e) {
        await _reopen(before);
        if (e.message == AppErrorCode.partyLast) throw _AppError(AppErrorCode.partyLast);
        rethrow;
      }
      await _loadView(box?.index ?? 0);
      if (successNotice != null) notice = successNotice;
    });
    return out;
  }

  Future<void> _mutate(Map<String, Object?> request) => _guard(() async {
    final h = _handle!;
    final before = _current!;
    try {
      await _worker.call(h, request);
      final after = await _worker.serialize(h);
      _undo.add(before);
      if (_undo.length > _historyLimit) _undo.removeAt(0);
      _redo.clear();
      _current = after;
    } on EngineException catch (e) {
      // The engine state may be partly changed: go back to the last good bytes.
      await _reopen(before);
      if (e.message == AppErrorCode.partyLast) throw _AppError(AppErrorCode.partyLast);
      rethrow;
    }
    await _loadView(box?.index ?? 0);
  });

  Future<void> undo() => _guard(() async {
    if (_undo.isEmpty) return;
    _redo.add(_current!);
    await _reopen(_undo.removeLast());
  });

  Future<void> redo() => _guard(() async {
    if (_redo.isEmpty) return;
    _undo.add(_current!);
    await _reopen(_redo.removeLast());
  });

  Future<void> _reopen(Uint8List bytes) async {
    final old = _handle;
    final opened = await _worker.open(bytes, summary!.module, hints: _openHints);
    _handle = opened['handle'] as int;
    summary = SaveSummary((opened['summary'] as Map).cast());
    _current = bytes;
    if (old != null) await _worker.close(old);
    await _loadView(box?.index ?? 0);
  }

  // ---- Saving, backups, export ----

  /// Writes the current state back to its source following save write safety rules.
  Future<void> save() => _guard(_saveNow);

  /// Saves, then opens Kinkan on this game from the in-game save (LINK-S4).
  Future<void> saveAndPlayInKinkan() => _guard(() async {
    await _saveNow();
    await _playInKinkan(edited: true);
  });

  Future<void> _saveNow() async {
    final src = source!;
    final bytes = _current!;
    switch (src) {
      case KinkanSource(:final library, :final save):
        await _checkNotRunning(library, save);
        // The open save already holds the lease; take it only for this write otherwise.
        final leased = _leased == null && library.acquireLease(save);
        try {
          SafeWriter.write(save.file, bytes, expected: _onDisk);
          library.writeEditReceipt(save, bytes);
          // Without the link protocol Kinkan can't know about the edit; set its resume snapshot aside.
          if (!library.hasLink) library.setAsideResume(save);
        } finally {
          if (leased) library.releaseLease(save);
        }
      case FileSource(:final path):
        if (path == null) throw StoreException(StoreErrorCode.folderNotWritable);
        SafeWriter.write(File(path), bytes, expected: _onDisk);
      case DocumentSource(:final id, :final name):
        await _documents!.write(id, name, bytes, expected: _onDisk);
      case BundleFolderSource(:final filesByKey, :final originalByKey):
        await _saveBundleFolder(filesByKey, originalByKey);
    }
    _onDisk = bytes;
    _pruneBackups();
    await _recordRecentSource(src);
    notice = Notice.saved;
    if (fromKinkan) {
      unawaited(
        _scan().then((_) {
          if (!_disposed) notifyListeners();
        }, onError: (_) {}),
      );
    }
  }

  Future<void> _checkNotRunning(KinkanLibrary library, KinkanSave save) async {
    final fresh = library.scan().where((s) => s.file.path == save.file.path).firstOrNull;
    if (fresh?.running ?? false) throw StoreException(StoreErrorCode.gameRunning);
    // Fallback without link/index.json: Kinkan holds the save in memory while open, so require it quit.
    if (!library.hasLink && (await _platform?.isAppRunning(Kinkan.appId) ?? false)) {
      throw StoreException(StoreErrorCode.gameRunning);
    }
  }

  File? get _sourceFile => switch (source) {
    KinkanSource(:final save) => save.file,
    FileSource(:final path) => path == null ? null : File(path),
    DocumentSource() || BundleFolderSource() || null => null,
  };

  Future<void> _saveBundleFolder(Map<String, File?> filesByKey, Map<String, Uint8List> originalByKey) async {
    final res = (await _worker.call(_handle!, {'op': 'bundle_entries'})) as Map;
    final alive = <String, Uint8List>{};
    for (final item in (res['files'] as List? ?? const [])) {
      final m = item as Map;
      alive[m['name'] as String] = base64Decode(m['data'] as String);
    }
    // Write modified entries.
    for (final e in alive.entries) {
      final file = filesByKey[e.key];
      final orig = originalByKey[e.key];
      if (file == null || orig == null) continue;
      if (sameBytes(orig, e.value)) continue;
      SafeWriter.write(file, e.value, expected: orig);
      originalByKey[e.key] = e.value;
    }
    // Backup and remove deleted entries.
    final removedKeys = [
      for (final k in originalByKey.keys)
        if (!alive.containsKey(k)) k,
    ];
    for (final k in removedKeys) {
      final file = filesByKey[k];
      final orig = originalByKey[k];
      if (file == null || orig == null || !file.existsSync()) continue;
      SafeWriter.deleteWithBackup(file, expected: orig);
      originalByKey.remove(k);
    }
  }

  void _pruneBackups() {
    final keep = backupKeep;
    if (keep <= 0) return;
    if (source case DocumentSource(:final id, :final name)) {
      _documents?.prune(id, name, keep);
      return;
    }
    final f = _sourceFile;
    if (f != null) SafeWriter.prune(f, keep);
  }

  List<SaveBackup> backups() {
    if (source case DocumentSource(:final id, :final name)) return _documents?.backupsOf(id, name) ?? const [];
    final f = _sourceFile;
    return f == null ? const [] : SafeWriter.backupsOf(f);
  }

  /// Restores [backup] over the source and reopens it. Unsaved edits are dropped.
  Future<void> restoreBackup(SaveBackup backup) => _guard(() async {
    final src = source!;
    final Uint8List bytes;
    if (src case DocumentSource(:final id, :final name)) {
      bytes = await _documents!.restore(id, name, backup);
    } else {
      final f = _sourceFile!;
      if (src case KinkanSource(:final library, :final save)) await _checkNotRunning(library, save);
      SafeWriter.restore(f, backup);
      if (src case KinkanSource(:final library, :final save) when !library.hasLink) library.setAsideResume(save);
      bytes = await f.readAsBytes();
    }
    _onDisk = bytes;
    _pruneBackups();
    _undo.clear();
    _redo.clear();
    await _reopen(bytes);
    notice = Notice.restored;
  });

  /// Current bytes for "Export copy"; the caller writes them where the user chose.
  Uint8List? get exportBytes => _current;

  /// Backup package (F-06): the save as it stands now plus every backup of it, as a ZIP archive.
  Uint8List? backupPackage() {
    final bytes = _current;
    final src = source;
    if (bytes == null || src == null) return null;
    final name = _safeEntryName(src.displayName);
    final zip = ZipWriter()..add(name, bytes);
    for (final b in backups()) {
      try {
        zip.add('backups/${p.basename(b.file.path)}', b.file.readAsBytesSync(), modified: b.created);
      } on FileSystemException {
        // A backup that vanished is left out.
      }
    }
    return zip.finish();
  }

  static String _safeEntryName(String name) {
    final s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
    return s.isEmpty ? 'save' : s;
  }

  void reportExported() {
    notice = Notice.exported;
    notifyListeners();
  }

  /// Brings Kinkan forward so the user can continue from the edited in-game save.
  Future<void> playInKinkan() => _guard(_playInKinkan);

  /// Opens this game in Kinkan (`kinkan://play`, §6.6); older Kinkan builds just come forward.
  /// [edited]: start from the in-game save, skipping Kinkan's resume point.
  Future<void> _playInKinkan({bool edited = false}) async {
    final api = _platform;
    if (api == null) throw _AppError(AppErrorCode.kinkanMissing);
    if (source case KinkanSource(:final save)) {
      final link = Uri(
        scheme: 'kinkan',
        host: 'play',
        queryParameters: {'game': save.key, if (edited) 'boot': 'battery'},
      );
      if (await _try(() => api.openUrl(link.toString()), false)) return;
    }
    if (!await api.launchApp(Kinkan.appId)) throw _AppError(AppErrorCode.kinkanMissing);
  }

  // ---- Plumbing ----

  Future<void> _guard(Future<void> Function() body) async {
    busy = true;
    errorCode = null;
    notice = null;
    notifyListeners();
    try {
      await body();
    } on EngineException catch (e) {
      debugPrint('engine error ${e.code}: ${e.message}');
      errorCode = e.message == AppErrorCode.partyLast ? AppErrorCode.partyLast : e.code;
    } on StoreException catch (e) {
      debugPrint('store error $e');
      errorCode = e.code;
    } on _AppError catch (e) {
      errorCode = e.code;
    } on FileSystemException catch (e) {
      debugPrint('file error ${e.osError?.errorCode}');
      errorCode = StoreErrorCode.writeFailed;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool _disposed = false;

  void reportError(String code) {
    errorCode = code;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopLease();
    _worker.dispose();
    super.dispose();
  }
}

class _AppError implements Exception {
  _AppError(this.code);
  final String code;
}
