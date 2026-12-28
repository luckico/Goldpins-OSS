// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/save_view.dart';
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/store/safe_write.dart';
import 'package:goldpins/src/theme.dart';
import 'package:goldpins_platform/goldpins_platform.dart';
import 'package:path/path.dart' as p;

void main() {
  final externalRoot = Platform.environment['GOLDPINS_TEST_SAVES']?.trim();
  final sampleRoot = Directory(
    p.join(
      (externalRoot != null && externalRoot.isNotEmpty)
          ? externalRoot
          : p.join(Platform.environment['HOME'] ?? '', 'Work', 'goldpins-test-saves'),
      'pk-samples',
    ),
  );

  Future<SessionController> startController() async {
    final c = await SessionController.start();
    addTearDown(() async {
      await c.close();
      c.dispose();
    });
    return c;
  }

  Directory copyToTemp(Directory src) {
    final tmp = Directory.systemTemp.createTempSync('goldpins-pk-it-');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    for (final e in src.listSync(recursive: true, followLinks: false)) {
      final rel = p.relative(e.path, from: src.path);
      final dstPath = p.join(tmp.path, rel);
      if (e is Directory) {
        Directory(dstPath).createSync(recursive: true);
      } else if (e is File) {
        File(dstPath)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(e.readAsBytesSync());
      }
    }
    return tmp;
  }

  test('single .pk3 opens, edits, saves with backup, and undoes', () async {
    if (!sampleRoot.existsSync()) return;
    final tmp = copyToTemp(Directory(p.join(sampleRoot.path, 'single')));
    final pk3 = File(p.join(tmp.path, 'RSEFL - 10 ANIV Celebi (0BF5) (ENG).pk3'));
    final orig = pk3.readAsBytesSync();

    final c = await startController();
    await c.openBytes(orig, fileName: p.basename(pk3.path), path: pk3.path);
    expect(c.errorCode, isNull);
    expect(c.isOpen, isTrue);
    expect(c.summary!.isSinglePkm, isTrue);
    expect(c.canSaveInPlace, isTrue);

    final d0 = await c.detail(const Loc(0, 0));
    final beforeLv = d0['level'] as int;
    final nextLv = beforeLv == 100 ? 99 : 100;

    await c.setPkm(const Loc(0, 0), {'level': nextLv});
    expect(c.dirty, isTrue);
    await c.save();
    expect(c.errorCode, isNull);
    expect(c.dirty, isFalse);

    // Backup created beside file and original updated with same byte length.
    expect(SafeWriter.backupsOf(pk3).length, 1);
    final saved = pk3.readAsBytesSync();
    expect(saved.length, orig.length);
    expect(sameBytes(saved, orig), isFalse);

    // Undo restores previous level.
    await c.undo();
    final dUndo = await c.detail(const Loc(0, 0));
    expect(dUndo['level'], beforeLv);
  });

  test('folder bundle opens mixed gens, batch edits, deletes, and saves in place with backups', () async {
    if (!sampleRoot.existsSync()) return;
    final tmp = copyToTemp(Directory(p.join(sampleRoot.path, 'folder')));
    final c = await startController();

    await c.openFolder(tmp.path);
    expect(c.errorCode, isNull);
    expect(c.summary!.isPkmBundle, isTrue);
    expect(c.summary!.pkmCount, 28);
    expect(c.summary!.boxCount, 7);
    expect(c.canSaveInPlace, isTrue);

    // Per-slot choices match different generations in the same bundle.
    final cGen1 = await c.choices(at: const Loc(0, 0));
    final cGen7 = await c.choices(at: const Loc(5, 0));
    expect(cGen7.species.length, greaterThan(cGen1.species.length));

    // Batch edit level across all 28 files.
    final res = await c.batchEdit({'scope': 'all', 'action': 'set_level', 'level': 77});
    expect(res?['matched'], 28);
    expect(res?['modified'], 28);

    // Delete first entry.
    await c.delete(const Loc(0, 0));
    await c.save();
    expect(c.errorCode, isNull);
    expect(c.dirty, isFalse);

    // Verify 28 backups created (27 modified + 1 deleted) and 27 live .pk* remain.
    final allFiles = tmp.listSync(recursive: true).whereType<File>().toList();
    final backups = allFiles.where((f) => p.basename(f.path).contains(backupMark)).toList();
    final live = allFiles.where((f) => !p.basename(f.path).contains(backupMark)).toList();
    expect(backups.length, 28);
    expect(live.length, 27);
  });

  test('ZIP packs (events-pack.zip and usum-807-pack.zip) open, batch edit, and save with backup', () async {
    if (!sampleRoot.existsSync()) return;
    final tmp = Directory.systemTemp.createTempSync('goldpins-zip-it-');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    for (final (name, expectedCount) in [('events-pack.zip', 28), ('usum-807-pack.zip', 947)]) {
      final dst = File(p.join(tmp.path, name))..writeAsBytesSync(File(p.join(sampleRoot.path, name)).readAsBytesSync());
      final c = await startController();
      await c.openBytes(dst.readAsBytesSync(), fileName: name, path: dst.path);
      expect(c.errorCode, isNull);
      expect(c.summary!.isPkmBundle, isTrue);
      expect(c.summary!.pkmCount, expectedCount);

      final res = await c.batchEdit({'scope': 'all', 'action': 'max_ivs'});
      expect(res?['matched'], expectedCount);
      expect(res?['modified'], expectedCount);

      await c.save();
      expect(c.errorCode, isNull);
      expect(SafeWriter.backupsOf(dst).length, 1);
    }
  });

  test('multiple picked .pk* files open as bundle and save modified files in place', () async {
    if (!sampleRoot.existsSync()) return;
    final tmp = copyToTemp(Directory(p.join(sampleRoot.path, 'single')));
    final files = tmp.listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path));
    final items = [(p.basename(files[0].path), files[0].path, files[0].readAsBytesSync()),
      (p.basename(files[1].path), files[1].path, files[1].readAsBytesSync())];

    final c = await startController();
    await c.openPickedFiles(items);
    expect(c.errorCode, isNull);
    expect(c.summary!.isPkmBundle, isTrue);
    expect(c.summary!.pkmCount, 2);

    // Modify only the first file; second file must remain untouched with no backup.
    await c.setPkm(const Loc(0, 0), {'level': 88});
    await c.save();
    expect(c.errorCode, isNull);
    expect(SafeWriter.backupsOf(files[0]).length, 1);
    expect(SafeWriter.backupsOf(files[1]), isEmpty);
  });

  test('batch import & drag-to-box into an open save imports .pk*, ZIP, folder and leaves full saves alone', () async {
    if (!sampleRoot.existsSync()) return;
    final savFile = File(p.join(sampleRoot.path, 'saves', 'Gen 7 - USUM Project 807.main'));
    final c = await startController();
    await c.openBytes(savFile.readAsBytesSync(), fileName: p.basename(savFile.path));
    expect(c.errorCode, isNull);
    expect(c.summary!.isPkmSession, isFalse);

    // Clear 5 slots in box 0 so we have room to import into box 0.
    for (var s = 0; s < 5; s++) {
      await c.delete(Loc(0, s));
    }

    // 1. Dropping a single .pk3 into an open Gen 7 save imports & converts it directly into box 0.
    final pk3Path = p.join(sampleRoot.path, 'single', 'RSEFL - 10 ANIV Celebi (0BF5) (ENG).pk3');
    final r1 = await c.tryImportDroppedIntoOpenSave(
      [IncomingFile(name: p.basename(pk3Path), path: pk3Path)],
      box: 0,
    );
    expect(r1, isNotNull);
    expect(r1!['imported'], 1);
    expect(r1['converted'], 1);

    // 2. Dropping a full .sav returns null so HomePage switches saves instead of importing.
    final emPath = p.join(sampleRoot.path, 'saves', 'Gen 3 - E Project 386.sav');
    final rSav = await c.tryImportDroppedIntoOpenSave(
      [IncomingFile(name: p.basename(emPath), path: emPath)],
      box: 0,
    );
    expect(rSav, isNull);

    // 3. Batch import from a ZIP pack fills remaining free slots.
    final zipBytes = File(p.join(sampleRoot.path, 'events-pack.zip')).readAsBytesSync();
    final rZip = await c.importPkmBatch([('events-pack.zip', zipBytes)], box: 0, startSlot: 1);
    expect(rZip, isNotNull);
    expect((rZip!['imported'] as int), greaterThanOrEqualTo(4));
  });

  testWidgets('SaveView renders single-PKM and bundle modes without save-only tabs', (tester) async {
    if (!sampleRoot.existsSync()) return;
    final c = (await tester.runAsync(() => SessionController.start()))!;
    addTearDown(() async {
      await tester.runAsync(() async {
        await c.close();
        c.dispose();
      });
    });
    final pk3 = File(p.join(sampleRoot.path, 'single', 'RSEFL - 10 ANIV Celebi (0BF5) (ENG).pk3'));
    await tester.runAsync(() => c.openBytes(pk3.readAsBytesSync(), fileName: p.basename(pk3.path)));

    Widget wrap(Widget child) => WidgetsApp(
      color: GoldpinsPalette.dark.surface,
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
        settings: settings,
        pageBuilder: (context, _, _) => builder(context),
      ),
      home: GoldpinsTheme(palette: GoldpinsPalette.dark, child: child),
    );

    await tester.pumpWidget(wrap(SaveView(controller: c, summary: c.summary!, box: c.box!)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('训练家'), findsNothing);
    expect(find.text('宝可梦库'), findsNothing);
    expect(find.text('批量编辑'), findsNothing);

    final zip = File(p.join(sampleRoot.path, 'events-pack.zip'));
    await tester.runAsync(() => c.openBytes(zip.readAsBytesSync(), fileName: 'events-pack.zip'));
    await tester.pumpWidget(wrap(SaveView(controller: c, summary: c.summary!, box: c.box!)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('盒子'), findsOneWidget);
    expect(find.text('批量编辑'), findsOneWidget);
    expect(find.text('训练家'), findsNothing);
    expect(find.text('宝可梦库'), findsNothing);
  });
}
