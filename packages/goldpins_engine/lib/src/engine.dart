// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'bindings.dart';

/// Stable engine error codes (technical design §4.2). Map these to localized messages in the UI.
abstract final class EngineErrorCode {
  static const unsupportedSave = 'unsupported_save';
  static const corruptSave = 'corrupt_save';
  static const badChecksum = 'bad_checksum';
  static const invalidRequest = 'invalid_request';
  static const notAvailable = 'not_available';
  /// The file holds several saves; open again with one candidate's `entry` hint.
  static const multipleSaves = 'multiple_saves';
  static const serializeSelfCheckFailed = 'serialize_selfcheck_failed';
  static const internal = 'internal';

  /// Dart-side: the native library could not be loaded on this device.
  static const engineMissing = 'engine_missing';
}

class EngineException implements Exception {
  EngineException(this.code, this.message);
  final String code;

  /// Technical detail for logs; not for display.
  final String message;

  @override
  String toString() => 'EngineException($code): $message';
}

/// Synchronous engine access. Calls block; run them off the UI isolate (see [EngineWorker]).
class GoldpinsEngine {
  const GoldpinsEngine();

  Map<String, Object?> version() => _take(spVersion()) as Map<String, Object?>;

  List<Object?> listModules() => _take(spListModules()) as List<Object?>;

  List<Object?> identify(Uint8List data, {Map<String, Object?>? hints}) => using((arena) {
        final buf = _bytes(arena, data);
        return _take(spIdentify(buf, data.length, _str(arena, hints == null ? null : jsonEncode(hints))))
            as List<Object?>;
      });

  /// Returns `{handle, summary}`.
  Map<String, Object?> open(Uint8List data, String module, {Map<String, Object?>? hints}) => using((arena) {
        final buf = _bytes(arena, data);
        return _take(spOpen(buf, data.length, _str(arena, module), _str(arena, hints == null ? null : jsonEncode(hints))))
            as Map<String, Object?>;
      });

  void close(int handle) => _take(spClose(handle));

  Object? call(int handle, Map<String, Object?> request) =>
      using((arena) => _take(spCall(handle, _str(arena, jsonEncode(request)))));

  Uint8List serialize(int handle) => using((arena) {
        final outData = arena<Pointer<Uint8>>();
        final outLen = arena<Int32>();
        _take(spSerialize(handle, outData, outLen));
        final p = outData.value;
        try {
          return Uint8List.fromList(p.asTypedList(outLen.value));
        } finally {
          spFree(p.cast());
        }
      });

  String setLanguage(String code) =>
      (using((arena) => _take(spSetLanguage(_str(arena, code)))) as Map<String, Object?>)['language'] as String;

  static Pointer<Uint8> _bytes(Arena arena, Uint8List data) {
    final p = arena<Uint8>(data.isEmpty ? 1 : data.length);
    p.asTypedList(data.length).setAll(0, data);
    return p;
  }

  static Pointer<Uint8> _str(Arena arena, String? s) =>
      s == null ? nullptr : s.toNativeUtf8(allocator: arena).cast();

  /// Decodes and frees an envelope; throws [EngineException] on failure.
  static Object? _take(Pointer<Uint8> p) {
    final String json;
    try {
      json = p.cast<Utf8>().toDartString();
    } finally {
      spFree(p.cast());
    }
    final env = jsonDecode(json) as Map<String, Object?>;
    if (env['ok'] == true) return env['result'];
    final err = env['error'] as Map<String, Object?>;
    throw EngineException(err['code'] as String, err['message'] as String);
  }
}
