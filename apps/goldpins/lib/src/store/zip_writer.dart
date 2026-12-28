// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Minimal ZIP writer (deflate, no ZIP64): enough for a save and its backups (F-06).
class ZipWriter {
  final _entries = <_Entry>[];
  final _out = BytesBuilder(copy: false);

  /// Adds [data] as [name] (forward slashes for folders) with modification time [modified].
  void add(String name, Uint8List data, {DateTime? modified}) {
    final nameBytes = utf8.encode(name);
    final compressed = Uint8List.fromList(ZLibEncoder(raw: true, level: 6).convert(data));
    final useDeflate = compressed.length < data.length;
    final body = useDeflate ? compressed : data;
    final crc = crc32(data);
    final (time, date) = _dosTime(modified ?? DateTime.now());
    final offset = _out.length;
    _out.add(_header(0x04034b50, [
      _u16(20), _u16(0x0800), _u16(useDeflate ? 8 : 0), _u16(time), _u16(date),
      _u32(crc), _u32(body.length), _u32(data.length), _u16(nameBytes.length), _u16(0),
    ]));
    _out.add(nameBytes);
    _out.add(body);
    _entries.add(_Entry(nameBytes, crc, body.length, data.length, useDeflate, time, date, offset));
  }

  /// The finished archive.
  Uint8List finish() {
    final dirStart = _out.length;
    for (final e in _entries) {
      _out.add(_header(0x02014b50, [
        _u16(20), _u16(20), _u16(0x0800), _u16(e.deflate ? 8 : 0), _u16(e.time), _u16(e.date),
        _u32(e.crc), _u32(e.compressed), _u32(e.size), _u16(e.name.length), _u16(0), _u16(0),
        _u16(0), _u16(0), _u32(0), _u32(e.offset),
      ]));
      _out.add(e.name);
    }
    final dirSize = _out.length - dirStart;
    _out.add(_header(0x06054b50, [
      _u16(0), _u16(0), _u16(_entries.length), _u16(_entries.length), _u32(dirSize), _u32(dirStart), _u16(0),
    ]));
    return _out.takeBytes();
  }

  static Uint8List _header(int signature, List<Uint8List> fields) {
    final b = BytesBuilder(copy: false)..add(_u32(signature));
    for (final f in fields) {
      b.add(f);
    }
    return b.takeBytes();
  }

  static Uint8List _u16(int v) => Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);
  static Uint8List _u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);

  static (int, int) _dosTime(DateTime t) {
    final y = t.year < 1980 ? 1980 : t.year;
    return ((t.hour << 11) | (t.minute << 5) | (t.second ~/ 2), ((y - 1980) << 9) | (t.month << 5) | t.day);
  }
}

class _Entry {
  _Entry(this.name, this.crc, this.compressed, this.size, this.deflate, this.time, this.date, this.offset);
  final List<int> name;
  final int crc, compressed, size, time, date, offset;
  final bool deflate;
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}
