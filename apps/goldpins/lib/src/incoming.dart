// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:goldpins_platform/goldpins_platform.dart';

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
