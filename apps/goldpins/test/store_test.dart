// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/src/incoming.dart';
import 'package:goldpins/src/store/app_data_dir.dart';
import 'package:goldpins/src/store/kinkan.dart';
import 'package:goldpins/src/store/recent_files.dart';
import 'package:goldpins/src/store/safe_write.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('goldpins-store-'));
  tearDown(() {
    // Restore permissions changed by a test before deleting.
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['-R', 'u+rwx', tmp.path]);
    }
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
    }, skip: Platform.isWindows ? 'chmod is POSIX-only' : false);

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
      final rel = p.relative(f.path, from: tmp.path).replaceAll(r'\', '/');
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

  group('resolveAppDataDir', () {
    test('uses fallback on Windows when neither portable.txt nor user_data exists', () async {
      final exeDir = Directory(p.join(tmp.path, 'app'))..createSync();
      final fallback = Directory(p.join(tmp.path, 'appdata'))..createSync();
      final dir = await resolveAppDataDir(
        isWindows: true,
        executablePath: p.join(exeDir.path, 'goldpins.exe'),
        fallbackProvider: () async => fallback,
      );
      expect(dir.path, fallback.path);
    });

    test('activates portable user_data on Windows when portable.txt exists', () async {
      final exeDir = Directory(p.join(tmp.path, 'app'))..createSync();
      final fallback = Directory(p.join(tmp.path, 'appdata'))..createSync();
      File(p.join(exeDir.path, 'portable.txt')).writeAsStringSync('');
      final dir = await resolveAppDataDir(
        isWindows: true,
        executablePath: p.join(exeDir.path, 'goldpins.exe'),
        fallbackProvider: () async => fallback,
      );
      expect(dir.path, p.join(exeDir.path, 'user_data'));
      expect(dir.existsSync(), isTrue);
    });

    test('activates portable user_data on Windows when user_data folder already exists', () async {
      final exeDir = Directory(p.join(tmp.path, 'app'))..createSync();
      final userData = Directory(p.join(exeDir.path, 'user_data'))..createSync();
      final fallback = Directory(p.join(tmp.path, 'appdata'))..createSync();
      final dir = await resolveAppDataDir(
        isWindows: true,
        executablePath: p.join(exeDir.path, 'goldpins.exe'),
        fallbackProvider: () async => fallback,
      );
      expect(dir.path, userData.path);
    });

    test('always uses fallback on non-Windows even if portable.txt exists', () async {
      final exeDir = Directory(p.join(tmp.path, 'app'))..createSync();
      final fallback = Directory(p.join(tmp.path, 'appdata'))..createSync();
      File(p.join(exeDir.path, 'portable.txt')).writeAsStringSync('');
      final dir = await resolveAppDataDir(
        isWindows: false,
        executablePath: p.join(exeDir.path, 'goldpins'),
        fallbackProvider: () async => fallback,
      );
      expect(dir.path, fallback.path);
    });
    test('isWindowsPortableMode reflects marker presence', () {
      final exeDir = Directory(p.join(tmp.path, 'portable-check'))..createSync();
      final exe = p.join(exeDir.path, 'goldpins.exe');
      expect(isWindowsPortableMode(isWindows: true, executablePath: exe), isFalse);
      File(p.join(exeDir.path, 'portable.txt')).writeAsStringSync('');
      expect(isWindowsPortableMode(isWindows: true, executablePath: exe), isTrue);
      expect(isWindowsPortableMode(isWindows: false, executablePath: exe), isFalse);
    });
  });

  test('WindowsIncomingFiles delivers existing CLI args once and reads dropped files', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final saveFile = File(p.join(tmp.path, 'emerald.sav'))..writeAsBytesSync(const [1, 2, 3]);
    final droppedFile = File(p.join(tmp.path, 'moon.sav'))..writeAsBytesSync(const [4, 5, 6]);
    const channel = MethodChannel('com.luckico.goldpins/windows_incoming_test');
    final queued = <String>[droppedFile.path];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        if (call.method == 'takeIncomingFiles') {
          final out = List<String>.from(queued);
          queued.clear();
          return out;
        }
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final incoming = WindowsIncomingFiles(
      initialArgs: ['--flag', p.join(tmp.path, 'missing.sav'), saveFile.path],
      channel: channel,
    );
    final first = await incoming.take();
    expect(first.map((f) => f.path).toList(), [saveFile.path, droppedFile.path]);
    expect(first.map((f) => f.name).toList(), ['emerald.sav', 'moon.sav']);

    final second = await incoming.take();
    expect(second, isEmpty);
  });
}
