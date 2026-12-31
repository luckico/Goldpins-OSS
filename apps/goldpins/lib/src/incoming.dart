// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:goldpins_platform/goldpins_platform.dart';
import 'package:path/path.dart' as p;

/// Saves handed to the app from outside: dropped on the window or sent with "Open with" (F-01).
abstract interface class IncomingFiles {
  /// Fires when [take] has files.
  Stream<void> get available;

  /// True while a file drag is over the window.
  ValueListenable<bool> get hover;

  /// Files received since the last call, oldest first.
  Future<List<IncomingFile>> take();
}

/// [IncomingFiles] backed by the platform plugin.
class PlatformIncomingFiles implements IncomingFiles, IncomingFilesFlutterApi {
  PlatformIncomingFiles(this._host) {
    IncomingFilesFlutterApi.setUp(this);
  }

  final IncomingFilesHostApi _host;
  final _available = StreamController<void>.broadcast();
  final _hover = ValueNotifier(false);

  @override
  Stream<void> get available => _available.stream;

  @override
  ValueListenable<bool> get hover => _hover;

  @override
  Future<List<IncomingFile>> take() async {
    try {
      return await _host.takeIncomingFiles();
    } on Exception catch (e) {
      debugPrint('incoming files unavailable: ${e.runtimeType}');
      return const [];
    }
  }

  @override
  void incomingFilesAvailable() => _available.add(null);

  @override
  void dropHover(bool active) => _hover.value = active;
}

/// [IncomingFiles] for Windows: combines command-line paths ("Open with" /
/// dropping onto `goldpins.exe`) with OLE file drag-and-drop over the window.
class WindowsIncomingFiles implements IncomingFiles {
  WindowsIncomingFiles({
    List<String> initialArgs = const [],
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel('com.luckico.goldpins/windows_incoming'),
       _pendingInitial = _parseInitialArgs(initialArgs) {
    _channel.setMethodCallHandler(_handleCall);
  }

  final MethodChannel _channel;
  final List<IncomingFile> _pendingInitial;
  final _available = StreamController<void>.broadcast();
  final _hover = ValueNotifier(false);

  @override
  Stream<void> get available => _available.stream;

  @override
  ValueListenable<bool> get hover => _hover;

  Future<void> _handleCall(MethodCall call) async {
    switch (call.method) {
      case 'dropHover':
        _hover.value = call.arguments == true;
      case 'incomingFilesAvailable':
        _available.add(null);
    }
  }

  @override
  Future<List<IncomingFile>> take() async {
    final result = <IncomingFile>[];
    if (_pendingInitial.isNotEmpty) {
      result.addAll(_pendingInitial);
      _pendingInitial.clear();
    }
    try {
      final raw = await _channel.invokeListMethod<String>('takeIncomingFiles');
      if (raw != null) {
        for (final path in raw) {
          final file = _toIncomingFile(path);
          if (file != null) result.add(file);
        }
      }
    } on PlatformException catch (e) {
      debugPrint('windows incoming files unavailable: ${e.code}');
    } on MissingPluginException {
      // Running in widget tests or without the Windows runner channel.
    }
    return result;
  }

  static List<IncomingFile> _parseInitialArgs(List<String> args) {
    final files = <IncomingFile>[];
    for (final raw in args) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.startsWith('-')) continue;
      final type = FileSystemEntity.typeSync(trimmed);
      if (type == FileSystemEntityType.notFound) continue;
      final file = _toIncomingFile(trimmed);
      if (file != null) files.add(file);
    }
    return files;
  }

  static IncomingFile? _toIncomingFile(String path) {
    final cleaned = path.trim();
    if (cleaned.isEmpty) return null;
    final name = p.basename(cleaned);
    return IncomingFile(name: name.isEmpty ? cleaned : name, path: cleaned);
  }
}
