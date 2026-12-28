// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Remembers layout sizes (pane widths) in `layout.json` in app support storage. Failures are silent:
/// the layout falls back to its defaults.
class LayoutPrefs {
  LayoutPrefs({this.storageFile});

  final File? storageFile;

  /// Values of this run, so a pane keeps its width even when storage is unavailable.
  static final Map<String, double> _memory = {};

  static double? cached(String key) => _memory[key];

  Future<File?> _resolveFile() async {
    if (storageFile != null) return storageFile;
    try {
      final dir = await getApplicationSupportDirectory();
      return File(p.join(dir.path, 'layout.json'));
    } on Exception catch (e) {
      debugPrint('layout prefs path unavailable: ${e.runtimeType}');
      return null;
    }
  }

  Future<Map<String, double>> load() async {
    final file = await _resolveFile();
    if (file == null || !file.existsSync()) return Map.of(_memory);
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        for (final MapEntry(:key, :value) in decoded.entries) {
          if (key is String && value is num && value.isFinite) _memory.putIfAbsent(key, () => value.toDouble());
        }
      }
    } on Exception catch (e) {
      debugPrint('layout prefs read failed: ${e.runtimeType}');
    }
    return Map.of(_memory);
  }

  Future<void> save(Map<String, double> values) async {
    _memory.addAll(values);
    final file = await _resolveFile();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(_memory));
    } on Exception catch (e) {
      debugPrint('layout prefs write failed: ${e.runtimeType}');
    }
  }
}
