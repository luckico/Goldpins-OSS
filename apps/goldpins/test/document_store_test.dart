// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/src/store/document_store.dart';
import 'package:goldpins/src/store/safe_write.dart';

/// In-memory document provider; [corruptWrites] simulates a provider that stores something else.
class _MemoryIo implements DocumentIo {
  final docs = <String, Uint8List>{};
  bool failWrites = false;
  bool corruptWrites = false;

  @override
  Future<Uint8List> read(String id) async => Uint8List.fromList(docs[id]!);

  @override
  Future<void> write(String id, Uint8List bytes) async {
    if (failWrites) throw const FileSystemException('denied');
    docs[id] = corruptWrites ? Uint8List.fromList([...bytes.take(bytes.length - 1), 0]) : Uint8List.fromList(bytes);
  }
}

void main() {
  late Directory tmp;
  late _MemoryIo io;
  late DocumentWriter w;
  const id = 'content://provider/document/42';

  Uint8List bytes(int seed) => Uint8List.fromList(List.generate(32, (i) => (i * 5 + seed) & 0xFF));

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('goldpins-doc-');
    io = _MemoryIo()..docs[id] = bytes(1);
    w = DocumentWriter(io, tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('backs up into its own folder, writes and verifies', () async {
    final b = await w.write(id, 'pokemon.sav', bytes(2), expected: bytes(1), now: DateTime.fromMillisecondsSinceEpoch(5));
    expect(io.docs[id], bytes(2));
    expect(p.basename(b.file.path), 'pokemon.sav.before-goldpins-5');
    expect(p.isWithin(tmp.path, b.file.path), isTrue);
    expect(b.file.path.contains('content'), isFalse); // only a hash of the ID goes into the path
    expect(b.file.readAsBytesSync(), bytes(1));
    expect(w.backupsOf(id, 'pokemon.sav').single.file.path, b.file.path);
  });

  test('refuses when the document changed since it was read', () async {
    await expectLater(w.write(id, 'a.sav', bytes(2), expected: bytes(9)),
        throwsA(isA<StoreException>().having((e) => e.code, 'code', StoreErrorCode.sourceChanged)));
    expect(io.docs[id], bytes(1));
  });

  test('a write that does not read back is undone', () async {
    io.corruptWrites = true;
    await expectLater(w.write(id, 'a.sav', bytes(2)),
        throwsA(isA<StoreException>().having((e) => e.code, 'code', StoreErrorCode.verifyFailed)));
    io.corruptWrites = false;
    // The restore write also went through the corrupting provider; the backup holds the original.
    expect(w.backupsOf(id, 'a.sav').single.file.readAsBytesSync(), bytes(1));
  });

  test('a refused write leaves the original', () async {
    io.failWrites = true;
    await expectLater(w.write(id, 'a.sav', bytes(2)),
        throwsA(isA<StoreException>().having((e) => e.code, 'code', StoreErrorCode.writeFailed)));
    expect(io.docs[id], bytes(1));
  });

  test('restore writes the backup back and keeps the replaced contents', () async {
    final first = await w.write(id, 'a.sav', bytes(2), now: DateTime.fromMillisecondsSinceEpoch(1));
    final restored = await w.restore(id, 'a.sav', first, now: DateTime.fromMillisecondsSinceEpoch(2));
    expect(restored, bytes(1));
    expect(io.docs[id], bytes(1));
    expect(w.backupsOf(id, 'a.sav').map((b) => b.file.readAsBytesSync()), [bytes(2), bytes(1)]);
  });

  test('unsafe names stay inside the backup folder', () async {
    final b = await w.write(id, '../../x/..sav', bytes(2));
    expect(p.isWithin(tmp.path, b.file.path), isTrue);
  });
}
