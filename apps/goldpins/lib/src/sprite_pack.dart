// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// In-memory index over `assets/sprites/sprites.pak`, serving zero-copy PNG slices by sprite name.
class SpritePack {
  SpritePack._(this._data, this._entries);

  static const assetPath = 'assets/sprites/sprites.pak';
  static const _magic0 = 0x47; // G
  static const _magic1 = 0x50; // P
  static const _magic2 = 0x53; // S
  static const _magic3 = 0x50; // P
  static const _formatVersion = 1;

  final Uint8List _data;
  final Map<String, ({int offset, int length})> _entries;

  static Future<SpritePack>? _loading;
  static SpritePack? _loaded;

  /// Returns the already-loaded pack, or null if [load] has not completed yet.
  static SpritePack? get loaded => _loaded;

  /// Loads and caches the bundled `sprites.pak` archive once.
  static Future<SpritePack> load({AssetBundle? bundle}) {
    if (_loaded != null) return SynchronousFuture<SpritePack>(_loaded!);
    return _loading ??= _loadFromBundle(bundle ?? rootBundle).then((pack) {
      _loaded = pack;
      return pack;
    }, onError: (Object e, StackTrace st) {
      _loading = null;
      Error.throwWithStackTrace(e, st);
    });
  }

  static Future<SpritePack> _loadFromBundle(AssetBundle bundle) async {
    final data = await bundle.load(assetPath);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return parse(bytes);
  }

  /// Parses a `sprites.pak` binary buffer into an indexed [SpritePack].
  @visibleForTesting
  static SpritePack parse(Uint8List data) {
    if (data.length < 12 ||
        data[0] != _magic0 ||
        data[1] != _magic1 ||
        data[2] != _magic2 ||
        data[3] != _magic3) {
      throw const FormatException('Invalid sprites.pak magic header');
    }
    final bd = ByteData.sublistView(data);
    final version = bd.getUint32(4, Endian.little);
    if (version != _formatVersion) {
      throw FormatException('Unsupported sprites.pak version: $version');
    }
    final count = bd.getUint32(8, Endian.little);
    final entries = <String, ({int offset, int length})>{};
    var pos = 12;
    for (var i = 0; i < count; i++) {
      if (pos + 2 > data.length) throw const FormatException('Truncated sprites.pak index');
      final nameLen = bd.getUint16(pos, Endian.little);
      pos += 2;
      if (pos + nameLen + 8 > data.length) throw const FormatException('Truncated sprites.pak entry');
      final name = utf8.decode(Uint8List.sublistView(data, pos, pos + nameLen));
      pos += nameLen;
      final offset = bd.getUint32(pos, Endian.little);
      final length = bd.getUint32(pos + 4, Endian.little);
      pos += 8;
      if (offset + length > data.length) {
        throw FormatException('Sprite "$name" points past end of sprites.pak');
      }
      entries[name] = (offset: offset, length: length);
    }
    return SpritePack._(data, entries);
  }

  int get count => _entries.length;
  bool contains(String name) => _entries.containsKey(name);

  /// Returns a zero-copy view of the raw PNG bytes for [name], or null if absent.
  Uint8List? bytesOf(String name) {
    final e = _entries[name];
    if (e == null) return null;
    return Uint8List.sublistView(_data, e.offset, e.offset + e.length);
  }
}

/// [ImageProvider] that decodes a named sprite from [SpritePack] and keys Flutter's
/// [ImageCache] by sprite [name] and [scale] so sprites are never re-decoded on rebuild.
@immutable
class SpritePackImage extends ImageProvider<SpritePackImage> {
  const SpritePackImage(this.name, {this.scale = 1.0});

  final String name;
  final double scale;

  @override
  Future<SpritePackImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<SpritePackImage>(this);

  @override
  ImageStreamCompleter loadImage(SpritePackImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: key.scale,
      debugLabel: 'SpritePackImage(${key.name})',
      informationCollector: () => <DiagnosticsNode>[
        ErrorDescription('Sprite name: ${key.name}'),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(SpritePackImage key, ImageDecoderCallback decode) async {
    final pack = await SpritePack.load();
    final bytes = pack.bytesOf(key.name);
    if (bytes == null) {
      throw StateError('Sprite "${key.name}" not found in ${SpritePack.assetPath}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SpritePackImage && other.name == name && other.scale == scale;

  @override
  int get hashCode => Object.hash(name, scale);

  @override
  String toString() => 'SpritePackImage("$name", scale: $scale)';
}
