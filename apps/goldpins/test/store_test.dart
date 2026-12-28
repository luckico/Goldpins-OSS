// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/src/store/kinkan.dart';
import 'package:goldpins/src/store/recent_files.dart';
import 'package:goldpins/src/store/safe_write.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('goldpins-store-'));
  tearDown(() {
    // Restore permissions changed by a test before deleting.
    Process.runSync('chmod', ['-R', 'u+rwx', tmp.path]);
    tmp.deleteSync(recursive: true);
  });

  Uint8List bytes(int seed, [int n = 64]) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + seed) & 0xFF));

  group('SafeWriter', () {
    test('backs up, replaces atomically and verifies', () {
      final f = File(p.join(tmp.path, 'battery.sav'))..writeAsBytesSync(bytes(1));
      final backup = SafeWriter.write(f, bytes(2), expected: bytes(1), now: DateTime.fromMillisecondsSinceEpoch(1000));
      expect(f.readAsBytesSync(), bytes(2));
      expect(p.basename(backup.file.path), 'battery.sav.before-goldpins-1000');
      expect(backup.file.readAsBytesSync(), bytes(1));
      // No temp files are left behind.
      expect(tmp.listSync().map((e) => p.basename(e.path)).toSet(), {'battery.sav', 'battery.sav.before-goldpins-1000'});
    });

    test('refuses when the file changed since it was read', () {
      final f = File(p.join(tmp.path, 'battery.sav'))..writeAsBytesSync(bytes(3));
      expect(() => SafeWriter.write(f, bytes(2), expected: bytes(1)),
          throwsA(isA<StoreException>().having((e) => e.code, 'code', StoreErrorCode.sourceChanged)));
      expect(f.readAsBytesSync(), bytes(3));
      expect(SafeWriter.backupsOf(f), isEmpty);
    });

    test('refuses a folder it cannot write and leaves the file alone', () {
      final dir = Directory(p.join(tmp.path, 'locked'))..createSync();
      final f = File(p.join(dir.path, 'battery.sav'))..writeAsBytesSync(bytes(1));
      Process.runSync('chmod', ['555', dir.path]);
      expect(() => SafeWriter.write(f, bytes(2)),
          throwsA(isA<StoreException>().having((e) => e.code, 'code', StoreErrorCode.folderNotWritable)));
      expect(f.readAsBytesSync(), bytes(1));
    });

    test('a failed temp write keeps the original and the backup', () {
      final f = File(p.join(tmp.path, 'battery.sav'))..writeAsBytesSync(bytes(1));
      final now = DateTime.fromMillisecondsSinceEpoch(5000);
      // Occupy the temp path with a directory so the write fails mid-way.
      Directory(p.join(tmp.path, '.battery.sav.goldpins-5000.tmp')).createSync();
      expect(() => SafeWriter.write(f, bytes(2), now: now),
          throwsA(isA<StoreException>().having((e) => e.code, 'code', StoreErrorCode.writeFailed)));
      expect(f.readAsBytesSync(), bytes(1));
      expect(SafeWriter.backupsOf(f).single.file.readAsBytesSync(), bytes(1));
    });

    test('lists backups newest first and restores one (backing up the current file)', () {
      final f = File(p.join(tmp.path, 'battery.sav'))..writeAsBytesSync(bytes(1));
      SafeWriter.write(f, bytes(2), now: DateTime.fromMillisecondsSinceEpoch(1000));
      SafeWriter.write(f, bytes(3), now: DateTime.fromMillisecondsSinceEpoch(2000));
      final list = SafeWriter.backupsOf(f);
      expect(list.map((b) => b.created.millisecondsSinceEpoch), [2000, 1000]);
      SafeWriter.restore(f, list.last, now: DateTime.fromMillisecondsSinceEpoch(3000));
      expect(f.readAsBytesSync(), bytes(1));
      expect(SafeWriter.backupsOf(f).first.file.readAsBytesSync(), bytes(3));
    });

    test('crash mid-write recovery: leftover temp file ignored and corrupted target restored from backup', () {
      final f = File(p.join(tmp.path, 'battery.sav'))..writeAsBytesSync(bytes(1, 256));
      final backup = SafeWriter.write(f, bytes(2, 256), expected: bytes(1, 256), now: DateTime.fromMillisecondsSinceEpoch(1000));
      // Simulate a crash mid-write leaving a partial .tmp file and a truncated target.
      File(p.join(tmp.path, '.battery.sav.goldpins-2000.tmp')).writeAsBytesSync(bytes(9, 32));
      f.writeAsBytesSync(bytes(9, 16));
      final backups = SafeWriter.backupsOf(f);
      expect(backups.length, 1);
      expect(backups.single.file.path, backup.file.path);

      SafeWriter.restore(f, backups.single, now: DateTime.fromMillisecondsSinceEpoch(3000));
      expect(f.readAsBytesSync(), bytes(1, 256));
    });
  });

  group('RecentFilesStore', () {
    test('records, deduplicates, limits, removes and clears entries', () async {
      final storeFile = File(p.join(tmp.path, 'recent_files.json'));
      final store = RecentFilesStore(storageFile: storeFile, maxItems: 3);
      expect(await store.load(), isEmpty);

      await store.record(RecentSaveEntry(path: '/a.sav', name: 'a.sav', openedAt: DateTime.utc(2026, 12, 1), gameTitle: 'Emerald', sprite: 'b_6'));
      await store.record(RecentSaveEntry(path: '/b.sav', name: 'b.sav', openedAt: DateTime.utc(2026, 12, 2)));
      await store.record(RecentSaveEntry(path: '/c.sav', name: 'c.sav', openedAt: DateTime.utc(2026, 12, 3)));
      await store.record(RecentSaveEntry(path: '/d.sav', name: 'd.sav', openedAt: DateTime.utc(2026, 12, 4)));
      var loaded = await store.load();
      expect(loaded.map((e) => e.path).toList(), ['/d.sav', '/c.sav', '/b.sav']);
      // The lead sprite survives a reload.
      final roundTrip = RecentSaveEntry.fromJson(
        RecentSaveEntry(path: '/a.sav', name: 'a.sav', openedAt: DateTime.utc(2026), sprite: 'b_6').toJson(),
      );
      expect(roundTrip?.sprite, 'b_6');

      // Re-recording /c.sav moves it to the top without duplicating.
      await store.record(RecentSaveEntry(path: '/c.sav', name: 'c.sav', openedAt: DateTime.utc(2026, 12, 5)));
      loaded = await store.load();
      expect(loaded.map((e) => e.path).toList(), ['/c.sav', '/d.sav', '/b.sav']);

      await store.remove('/d.sav');
      expect((await store.load()).map((e) => e.path).toList(), ['/c.sav', '/b.sav']);

      await store.clear();
      expect(await store.load(), isEmpty);
    });
  });

  group('KinkanLibrary', () {
    File save(String system, String sha, String core, Uint8List data) {
      final f = File(p.join(tmp.path, 'saves', system, sha, core, 'battery.sav'));
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data);
      return f;
    }

    test('finds battery saves without the link folder (fallback channel)', () {
      File(p.join(tmp.path, 'library.sqlite')).writeAsBytesSync(const []);
      save('gba', 'a' * 64, 'mgba', bytes(1));
      save('gb', 'b' * 64, 'sameboy', bytes(2));
      Directory(p.join(tmp.path, 'saves', 'shared', 'azahar')).createSync(recursive: true);
      File(p.join(tmp.path, 'states', 'gba', 'a' * 64, 'mgba', 'slot1.state'))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes(3));
      expect(KinkanLibrary.looksLikeKinkan(tmp), isTrue);
      final lib = KinkanLibrary(tmp);
      expect(lib.hasLink, isFalse);
      final saves = lib.scan();
      expect(saves.map((s) => s.system).toSet(), {'gba', 'gb'});
      final gba = saves.firstWhere((s) => s.system == 'gba');
      expect(gba.hasStates, isTrue);
      expect(gba.title, isNull);
      expect(lib.contains(gba.file), isTrue);
      expect(lib.contains(File(p.join(tmp.path, 'saves', '..', 'evil.sav'))), isFalse);
      expect(lib.acquireLease(gba), isFalse);

      // The auto-resume snapshot is renamed aside, never deleted.
      final resume = lib.resumeState(gba)..writeAsBytesSync(bytes(4));
      final moved = lib.setAsideResume(gba, now: DateTime.fromMillisecondsSinceEpoch(7000))!;
      expect(resume.existsSync(), isFalse);
      expect(p.basename(moved.path), 'resume.state.before-goldpins-7000');
      expect(moved.readAsBytesSync(), bytes(4));
      expect(lib.setAsideResume(gba), isNull);
    });

    test('uses link/index.json for titles and running state, ignoring unsafe paths', () {
      final f = save('gba', 'c' * 64, 'mgba', bytes(1));
      final rel = p.relative(f.path, from: tmp.path);
      File(p.join(tmp.path, 'link', 'index.json'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({
          'schema': 1,
          'games': [
            {'game_id': 'g1', 'title': 'Emerald', 'running': true, 'save': {'kind': 'file', 'path': rel}},
            {'game_id': 'g2', 'title': 'Bad', 'save': {'kind': 'file', 'path': '../outside.sav'}},
          ],
        }));
      final s = KinkanLibrary(tmp).scan().single;
      expect(s.title, 'Emerald');
      expect(s.running, isTrue);
      expect(s.key, 'g1');
    });

    test('game key matches Kinkan game_id with and without the index (goldpins://open?game=)', () {
      save('gba', 'e' * 64, 'mgba', bytes(1));
      // Kinkan uses "<system>-<rom sha256>" as game_id; the fallback key is the same.
      expect(KinkanLibrary(tmp).scan().single.key, 'gba-${'e' * 64}');
    });

    test('lease: held by another owner is refused; own lease is written and released', () {
      final f = save('gba', 'd' * 64, 'mgba', bytes(1));
      Directory(p.join(tmp.path, 'link')).createSync();
      final lib = KinkanLibrary(tmp);
      final s = lib.scan().single;
      final now = DateTime.utc(2026, 12, 2, 12);
      final lease = File(p.join(tmp.path, 'link', 'leases', '${s.key}.json'))..parent.createSync(recursive: true);
      lease.writeAsStringSync(jsonEncode({'owner': 'kinkan', 'heartbeat': now.toIso8601String()}));
      expect(() => lib.acquireLease(s, now: now.add(const Duration(seconds: 5))),
          throwsA(isA<StoreException>().having((e) => e.code, 'code', StoreErrorCode.leaseHeld)));
      // Expired lease is taken over.
      expect(lib.acquireLease(s, now: now.add(const Duration(minutes: 1))), isTrue);
      expect(jsonDecode(lease.readAsStringSync())['owner'], 'goldpins');
      lib.writeEditReceipt(s, f.readAsBytesSync());
      expect(File(p.join(tmp.path, 'link', 'edits', '${s.key}.json')).existsSync(), isTrue);
      lib.releaseLease(s);
      expect(lease.existsSync(), isFalse);
    });
  });

  test('RecentSaveEntry keeps game id and generation, and reads older entries without them', () {
    final e = RecentSaveEntry(
      path: '/x/main',
      name: 'main',
      openedAt: DateTime.fromMillisecondsSinceEpoch(1000),
      gameTitle: 'Moon',
      gameId: 'MN',
      generation: 7,
    );
    final back = RecentSaveEntry.fromJson(jsonDecode(jsonEncode(e.toJson())))!;
    expect(back.gameId, 'MN');
    expect(back.generation, 7);
    final old = RecentSaveEntry.fromJson({'path': '/x/main', 'name': 'main', 'opened_at': 1000})!;
    expect(old.gameId, isNull);
    expect(old.generation, 0);
  });
}
