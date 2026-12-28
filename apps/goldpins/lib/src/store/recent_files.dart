// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A recently opened local save file entry (F-07).
class RecentSaveEntry {
  const RecentSaveEntry({
    required this.path,
    required this.name,
    required this.openedAt,
    this.gameTitle,
    this.gameId,
    this.generation = 0,
    this.sprite,
    this.partySprites = const [],
    this.isDocument = false,
  });

  final String path;
  final String name;
  final DateTime openedAt;
  final String? gameTitle;

  /// Engine game id and generation; used to draw the save card in its game's style.
  final String? gameId;
  final int generation;

  /// Sprite of the save's lead creature, shown on the save card.
  final String? sprite;

  /// Sprites of the save's active party (up to 6), shown on the Pokémon module stage.
  final List<String> partySprites;

  /// True when [path] is a platform document identifier (iOS bookmark ID or Android SAF URI).
  final bool isDocument;

  Map<String, Object?> toJson() => {
        'path': path,
        'name': name,
        'opened_at': openedAt.millisecondsSinceEpoch,
        if (gameTitle != null && gameTitle!.isNotEmpty) 'game_title': gameTitle,
        if (gameId != null && gameId!.isNotEmpty) 'game_id': gameId,
        if (generation > 0) 'generation': generation,
        if (sprite != null && sprite!.isNotEmpty) 'sprite': sprite,
        if (partySprites.isNotEmpty) 'party_sprites': partySprites,
        if (isDocument) 'is_document': true,
      };

  static RecentSaveEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['path'];
    final name = raw['name'];
    final ms = raw['opened_at'];
    if (path is! String || path.isEmpty || name is! String || name.isEmpty || ms is! int) {
      return null;
    }
    final title = raw['game_title'];
    final rawParty = raw['party_sprites'];
    final partySprites = rawParty is List
        ? [for (final s in rawParty) if (s is String && s.isNotEmpty) s]
        : const <String>[];
    return RecentSaveEntry(
      path: path,
      name: name,
      openedAt: DateTime.fromMillisecondsSinceEpoch(ms),
      gameTitle: title is String && title.isNotEmpty ? title : null,
      gameId: raw['game_id'] is String ? raw['game_id'] as String : null,
      generation: raw['generation'] is int ? raw['generation'] as int : 0,
      sprite: raw['sprite'] is String ? raw['sprite'] as String : null,
      partySprites: partySprites,
      isDocument: raw['is_document'] == true,
    );
  }
}

/// Persists recently opened save files to `recent_files.json` in app support storage.
class RecentFilesStore {
  RecentFilesStore({this.storageFile, this.maxItems = 8});

  final File? storageFile;
  final int maxItems;

  Future<File?> _resolveFile() async {
    if (storageFile != null) return storageFile;
    try {
      final dir = await getApplicationSupportDirectory();
      return File(p.join(dir.path, 'recent_files.json'));
    } on Exception catch (e) {
      debugPrint('recent files path unavailable: ${e.runtimeType}');
      return null;
    }
  }

  Future<List<RecentSaveEntry>> load() async {
    final file = await _resolveFile();
    if (file == null || !file.existsSync()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return const [];
      final out = <RecentSaveEntry>[];
      for (final item in decoded) {
        final entry = RecentSaveEntry.fromJson(item);
        if (entry != null) out.add(entry);
      }
      return out.take(maxItems).toList();
    } on Exception catch (e) {
      debugPrint('recent files read failed: ${e.runtimeType}');
      return const [];
    }
  }

  Future<List<RecentSaveEntry>> record(RecentSaveEntry entry) async {
    final current = await load();
    final next = <RecentSaveEntry>[
      entry,
      ...current.where((e) => e.path != entry.path),
    ].take(maxItems).toList();
    await _save(next);
    return next;
  }

  Future<List<RecentSaveEntry>> remove(String path) async {
    final current = await load();
    final next = current.where((e) => e.path != path).toList();
    await _save(next);
    return next;
  }

  Future<List<RecentSaveEntry>> clear() async {
    await _save(const []);
    return const [];
  }

  Future<void> _save(List<RecentSaveEntry> entries) async {
    final file = await _resolveFile();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode([for (final e in entries) e.toJson()]));
    } on Exception catch (e) {
      debugPrint('recent files write failed: ${e.runtimeType}');
    }
  }
}
