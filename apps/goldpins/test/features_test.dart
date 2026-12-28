// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/l10n/app_localizations_en.dart';
import 'package:goldpins/src/app.dart';
import 'package:goldpins/src/controls.dart';
import 'package:goldpins/src/incoming.dart';
import 'package:goldpins/src/locale_controller.dart';
import 'package:goldpins/src/pickers.dart';
import 'package:goldpins/src/pokemon_colors.dart';
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/store/safe_write.dart';
import 'package:goldpins/src/store/zip_writer.dart';
import 'package:goldpins_engine/goldpins_engine.dart';
import 'package:goldpins_platform/goldpins_platform.dart';

final sunMoon = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/TestData/SM Project 802.main');

class _FakeIncoming implements IncomingFiles {
  final _ctrl = StreamController<void>.broadcast();
  final _hover = ValueNotifier(false);
  List<IncomingFile> queue = [];

  @override
  Stream<void> get available => _ctrl.stream;
  @override
  ValueListenable<bool> get hover => _hover;
  @override
  Future<List<IncomingFile>> take() async {
    final out = queue;
    queue = [];
    return out;
  }

  void deliver(IncomingFile f) {
    queue.add(f);
    _ctrl.add(null);
  }
}

void main() {
  final l10n = AppLocalizationsEn();
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('goldpins-features-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('prune keeps the newest backups only (F-04)', () {
    final f = File(p.join(tmp.path, 'game.sav'))..writeAsBytesSync([0]);
    for (var i = 1; i <= 5; i++) {
      SafeWriter.write(f, Uint8List.fromList([i]), now: DateTime.fromMillisecondsSinceEpoch(i * 1000));
    }
    expect(SafeWriter.backupsOf(f), hasLength(5));
    expect(SafeWriter.prune(f, 0), 0);
    expect(SafeWriter.prune(f, 2), 3);
    final left = SafeWriter.backupsOf(f);
    expect(left.map((b) => b.created.millisecondsSinceEpoch), [5000, 4000]);
    expect(f.readAsBytesSync(), [5]);
  });

  test('zip writer: crc and archive layout (F-06)', () {
    expect(crc32('123456789'.codeUnits), 0xCBF43926);
    final zip = ZipWriter()
      ..add('a.sav', Uint8List.fromList(List.filled(4096, 7)))
      ..add('backups/a.sav.before-goldpins-1', Uint8List.fromList([1, 2, 3]));
    final bytes = zip.finish();
    final file = File(p.join(tmp.path, 'pack.zip'))..writeAsBytesSync(bytes);
    expect(bytes.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);
    if (!Platform.isWindows && File('/usr/bin/unzip').existsSync()) {
      final r = Process.runSync('/usr/bin/unzip', ['-t', file.path]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    }
  });

  test('backup retention setting persists (F-31)', () async {
    final file = File(p.join(tmp.path, 'settings.json'));
    final a = await AppLocaleController.load(storageFile: file);
    expect(a.backupKeep, 0);
    await a.setBackupKeep(10);
    final b = await AppLocaleController.load(storageFile: file);
    expect(b.backupKeep, 10);
    await b.setBackupKeep(0);
    expect(file.readAsStringSync().contains('backup_keep'), isFalse);
  });

  test('appearance setting persists; following the system stores nothing', () async {
    final file = File(p.join(tmp.path, 'settings.json'));
    final a = await AppLocaleController.load(storageFile: file);
    expect(a.appearance, AppAppearance.system);
    await a.setAppearance(AppAppearance.dark);
    final b = await AppLocaleController.load(storageFile: file);
    expect(b.appearance, AppAppearance.dark);
    await b.setAppearance(AppAppearance.system);
    expect(file.readAsStringSync().contains('theme'), isFalse);
  });

  test('item pockets come with the choices and drive the category filter', () {
    final ch = Choices({
      'items': [
        [1, 'Potion'],
        [4, 'Poké Ball'],
      ],
      'item_pouches': [
        [
          'Medicine',
          [1],
        ],
        [
          'Balls',
          [4],
        ],
      ],
    });
    expect(ch.itemPouches.map((e) => e.$1), ['Medicine', 'Balls']);
    expect(ch.itemPouches.first.$2, {1});
    expect(pouchName(AppLocalizationsEn(), 'Balls'), 'Poké Balls');
  });

  test('choices carry search aliases', () {
    final ch = Choices({
      'species': [
        [25, '皮卡丘', 'Pikachu'],
        [1, 'Bulbasaur'],
      ],
      'types': [
        [12, 'Electric'],
      ],
    });
    expect(Choices.aliasesOf(ch.species), {25: 'Pikachu'});
    expect(Choices.aliasesOf(ch.moves), isEmpty);
    expect(ch.typeName(12), 'Electric');
  });

  test('colour coding: move types, stat and type colours, readable tag text', () {
    final ch = Choices({
      'move_types': [-1, 0, 9],
    });
    expect(ch.moveType(0), -1);
    expect(ch.moveType(2), 9);
    expect(ch.moveType(99), -1);
    expect(PokemonColors.types, hasLength(18));
    expect(PokemonColors.stats, hasLength(6));
    expect(PokemonColors.type(99), isNot(PokemonColors.type(0)));
    // Tag text picks ink on light colours and paper on dark ones.
    expect(PokemonColors.onColor(PokemonColors.type(12)), const Color(0xFF0D0E10));
    expect(PokemonColors.onColor(PokemonColors.type(15)), const Color(0xFFFAFAF8));
  });

  testWidgets('selection, type filter, event flags, backup package and incoming files', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final save = File(p.join(tmp.path, 'SM Project 802.main'))..writeAsBytesSync(sunMoon.readAsBytesSync());
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);
    final incoming = _FakeIncoming();

    Future<void> waitUi() async {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.pumpWidget(GoldpinsApp(controller: c, incoming: incoming));
    await waitUi();

    // F-01: a file handed over from outside opens.
    incoming.deliver(IncomingFile(name: p.basename(save.path), path: save.path));
    for (var i = 0; i < 30 && !c.isOpen; i++) {
      await waitUi();
    }
    await waitUi();
    expect(c.isOpen, isTrue);
    expect(c.summary!.hasEventFlags, isTrue);

    // F-10: slots carry types.
    final filled = c.box!.slots.where((s) => !s.isEmpty).toList();
    expect(filled.first.types, isNotEmpty);

    // F-12: selection mode and the selection bar.
    final selectMultiple = find.byWidgetPredicate((w) => w is GoldpinsIconButton && w.tooltip == l10n.selectMultiple);
    for (var i = 0; i < 30 && selectMultiple.evaluate().isEmpty; i++) {
      await waitUi();
    }
    await tester.tap(selectMultiple);
    await tester.pump();
    expect(find.text(l10n.selectedCount(0)), findsOneWidget);
    await tester.tap(find.byWidgetPredicate((w) => w is GoldpinsIconButton && w.tooltip == l10n.selectAllInBox));
    await tester.pump();
    expect(find.text(l10n.selectedCount(filled.length)), findsOneWidget);
    await tester.tap(find.byWidgetPredicate((w) => w is GoldpinsIconButton && w.tooltip == l10n.done));
    await tester.pump();

    final target = c.summary!.boxCount - 1;
    final moved = await tester.runAsync(() => c.moveMany([filled[0].loc, filled[1].loc], target));
    expect(moved?['modified'], 2);
    expect(c.canUndo, isTrue);
    await tester.runAsync(c.undo);
    expect(c.box!.slots.where((s) => !s.isEmpty).length, filled.length);

    // F-23: event flags list.
    await tester.tap(find.text(l10n.workspaceTabTrainer));
    await waitUi();
    await tester.tap(find.text(l10n.trainerTabEvents));
    await waitUi();
    expect(find.text(l10n.eventFlagsHint), findsOneWidget);
    final flags = await tester.runAsync(c.getEventFlags);
    expect(flags, isNotEmpty);

    // F-23: named values switch and change.
    await tester.tap(find.text(l10n.eventTabValues));
    await waitUi();
    expect(find.text(l10n.eventValuesHint), findsOneWidget);
    final events = (await tester.runAsync(c.getEvents))!;
    final plain = events.values.first;
    final named = [for (final o in (plain['options'] as List? ?? const [])) (o as Map)['value'] as int];
    final next = named.firstWhere((v) => v != plain['value'], orElse: () => (plain['value'] as int) == 1 ? 2 : 1);
    await tester.runAsync(() => c.setEventValue(plain['id'] as String, next));
    final after = (await tester.runAsync(c.getEvents))!.values.firstWhere((v) => v['id'] == plain['id']);
    expect(after['value'], next);
    await tester.runAsync(c.undo);

    // F-23: battle facility records.
    expect(c.summary!.hasBattleFacilities, isTrue);
    await tester.tap(find.text(l10n.trainerTabBattle));
    await waitUi();
    expect(find.text(l10n.battleFacilityTree), findsOneWidget);
    expect(find.text('${l10n.battleModeDouble} · ${l10n.battleSuper} · ${l10n.battleStatBest}'), findsOneWidget);
    await tester.runAsync(() => c.setBattleRecord('tree.single.best', 12));
    final tree = (await tester.runAsync(c.getBattleFacilities))!.single;
    expect((tree['records'] as List).cast<Map>().firstWhere((r) => r['id'] == 'tree.single.best')['value'], 12);
    await tester.runAsync(c.undo);

    // F-06: backup package holds the save.
    final pack = c.backupPackage()!;
    final zipFile = File(p.join(tmp.path, 'pack.zip'))..writeAsBytesSync(pack);
    if (File('/usr/bin/unzip').existsSync()) {
      final r = Process.runSync('/usr/bin/unzip', ['-l', zipFile.path]);
      expect(r.stdout as String, contains('SM Project 802.main'));
    }
  });

  // K-24: a memory card with several games asks which one to open. Needs the downloaded test saves.
  testWidgets('memory card with several games asks which save to open', (tester) async {
    final root =
        Platform.environment['GOLDPINS_TEST_SAVES'] ??
        p.join(Platform.environment['HOME'] ?? '', 'Work', 'goldpins-test-saves');
    final gcis = [
      for (final n in ['colosseum-us.gci', 'xd-us.gci']) File(p.join(root, 'gc', n)),
    ];
    if (!gcis.every((f) => f.existsSync())) {
      if (Platform.environment['GOLDPINS_REQUIRE_EXTERNAL_SAVES'] == '1') {
        fail('External GameCube fixtures missing under GOLDPINS_REQUIRE_EXTERNAL_SAVES=1.');
      }
      markTestSkipped('External GameCube fixtures missing (set GOLDPINS_TEST_SAVES; see fixtures/EXTERNAL_FIXTURES.md).');
      return;
    }
    final card = File(p.join(tmp.path, 'MemoryCardA.raw'))
      ..writeAsBytesSync(buildMemoryCard([for (final f in gcis) f.readAsBytesSync()]));

    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);
    List<SaveEntryChoice>? offered;
    c.chooseEntry = (choices) async {
      offered = choices;
      return 'xd';
    };
    await tester.runAsync(() => c.openBytes(card.readAsBytesSync(), fileName: 'MemoryCardA.raw', path: card.path));
    expect(c.errorCode, isNull);
    expect(offered?.map((e) => e.entry), ['colosseum', 'xd']);
    expect(c.summary!.gameId, 'XD');
    expect(c.summary!.json['container'], 'memory_card');

    // Undo and redo reopen the same game on the card.
    await tester.runAsync(() => c.setBoxName(0, 'GOLD'));
    await tester.runAsync(c.undo);
    expect(c.summary!.gameId, 'XD');

    // Cancelling keeps the current save open.
    c.chooseEntry = (_) async => null;
    await tester.runAsync(() => c.openBytes(card.readAsBytesSync(), fileName: 'MemoryCardA.raw'));
    expect(c.summary!.gameId, 'XD');

    // Without a chooser the error says to pick one.
    c.chooseEntry = null;
    await tester.runAsync(() => c.openBytes(card.readAsBytesSync(), fileName: 'MemoryCardA.raw'));
    expect(c.errorCode, EngineErrorCode.multipleSaves);
  });
}

/// Formats a 251-block GameCube memory card and copies `.gci` files onto it (test helper for K-24).
Uint8List buildMemoryCard(List<Uint8List> gcis) {
  const block = 0x2000, blocks = 256, reserved = 5;
  final card = Uint8List(block * blocks)..fillRange(0, block * blocks, 0xFF);
  final v = ByteData.sublistView(card);
  card.fillRange(0, 0x200, 0);
  v.setUint16(0x22, blocks * block ~/ block ~/ 0x10);
  v.setUint16(1 * block + 0x1FFA, 1);
  for (var b = 3; b <= 4; b++) {
    card.fillRange(b * block, (b + 1) * block, 0);
  }
  var next = reserved;
  for (var e = 0; e < gcis.length; e++) {
    final g = gcis[e];
    final count = (g.length - 0x40) ~/ block;
    final entry = Uint8List.fromList(g.sublist(0, 0x40));
    ByteData.sublistView(entry)
      ..setUint16(0x36, next)
      ..setUint16(0x38, count);
    card.setRange(next * block, next * block + count * block, g, 0x40);
    for (var b = 1; b <= 2; b++) {
      card.setRange(b * block + e * 0x40, b * block + (e + 1) * 0x40, entry);
    }
    for (var b = 3; b <= 4; b++) {
      for (var i = 0; i < count; i++) {
        final at = next + i;
        v.setUint16(b * block + 0x0A + (at - reserved) * 2, i == count - 1 ? 0xFFFF : at + 1);
      }
      v.setUint16(b * block + 0x08, next + count - 1);
    }
    next += count;
  }
  void checksum(int start, int length, int at) {
    var sum = 0, inv = 0;
    for (var i = 0; i < length; i += 2) {
      final x = v.getUint16(start + i);
      sum = (sum + x) & 0xFFFF;
      inv = (inv + (~x & 0xFFFF)) & 0xFFFF;
    }
    v.setUint16(at, sum == 0xFFFF ? 0 : sum);
    v.setUint16(at + 2, inv == 0xFFFF ? 0 : inv);
  }

  checksum(0, 0x1FC, 0x1FC);
  for (var b = 1; b <= 2; b++) {
    checksum(b * block, 0x1FFC, b * block + 0x1FFC);
  }
  for (var b = 3; b <= 4; b++) {
    v.setUint16(b * block + 0x04, 1);
    v.setUint16(b * block + 0x06, blocks - next);
    checksum(b * block + 4, 0x1FFC, b * block);
  }
  return card;
}
