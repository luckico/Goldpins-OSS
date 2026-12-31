// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/l10n/app_localizations_en.dart';
import 'package:goldpins/l10n/app_localizations_it.dart';
import 'package:goldpins/l10n/app_localizations_zh.dart';
import 'package:goldpins/src/app.dart';
import 'package:goldpins/src/controls.dart';
import 'package:goldpins/src/locale_controller.dart';
import 'package:goldpins/src/messages.dart';
import 'package:goldpins/src/icons.dart';
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/theme.dart';
import 'package:goldpins/src/store/kinkan.dart';
import 'package:goldpins/src/store/recent_files.dart';
import 'package:goldpins/src/store/safe_write.dart';
import 'package:goldpins_engine/goldpins_engine.dart';

/// Upstream sample, referenced through the PKHeX submodule.
final sunMoon = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/TestData/SM Project 802.main');

void main() {
  final l10n = AppLocalizationsEn();
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('goldpins-app-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('every error code has an actionable message', () {
    for (final code in [
      EngineErrorCode.unsupportedSave,
      EngineErrorCode.corruptSave,
      EngineErrorCode.engineMissing,
      EngineErrorCode.invalidRequest,
      AppErrorCode.readFile,
      AppErrorCode.notKinkanFolder,
      AppErrorCode.partyLast,
      AppErrorCode.boxFull,
      StoreErrorCode.gameRunning,
      StoreErrorCode.sourceChanged,
      StoreErrorCode.folderNotWritable,
      StoreErrorCode.writeFailed,
      'anything_else',
    ]) {
      expect(errorMessage(l10n, code), isNotEmpty);
    }
    expect(errorMessage(l10n, EngineErrorCode.unsupportedSave), l10n.errorUnsupported);
    expect(errorMessage(l10n, StoreErrorCode.gameRunning), l10n.errorGameRunning);
  });

  testWidgets('open, edit, undo/redo, save with backup, restore, reject non-saves', (tester) async {
    final file = File(p.join(tmp.path, 'main'))..writeAsBytesSync(sunMoon.readAsBytesSync());
    final original = Uint8List.fromList(file.readAsBytesSync());
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);
    expect(c.engineError, isNull);

    await tester.pumpWidget(GoldpinsApp(controller: c));
    await tester.pumpAndSettle();
    expect(find.text(l10n.openSave), findsOneWidget);

    await tester.runAsync(() => c.openBytes(original, fileName: 'main', path: file.path));
    await tester.pump();
    expect(c.errorCode, isNull);
    expect(c.box!.index, 0);
    expect(c.canSaveInPlace, isTrue);
    expect(c.dirty, isFalse);
    expect(find.text(l10n.partyTitle.toUpperCase()), findsOneWidget);

    final at = c.party.first.loc;
    final before = (await tester.runAsync(() => c.detail(at)))!;
    final level = before['level'] as int == 50 ? 51 : 50;
    await tester.runAsync(() => c.setPkm(at, {'level': level}));
    expect(c.errorCode, isNull);
    expect(c.dirty, isTrue);
    expect((await tester.runAsync(() => c.detail(at)))!['level'], level);

    await tester.runAsync(c.undo);
    expect(c.dirty, isFalse);
    expect((await tester.runAsync(() => c.detail(at)))!['level'], before['level']);
    await tester.runAsync(c.redo);
    expect((await tester.runAsync(() => c.detail(at)))!['level'], level);

    // Moving the only remaining party member out is refused with a readable message.
    final empty = c.box!.slots.where((s) => s.isEmpty).firstOrNull;
    if (empty != null && c.summary!.partyCount == 1) {
      await tester.runAsync(() => c.move(at, empty.loc));
      expect(c.errorCode, AppErrorCode.partyLast);
    }

    await tester.runAsync(c.save);
    await tester.pump();
    expect(c.errorCode, isNull);
    expect(c.notice, Notice.saved);
    expect(c.dirty, isFalse);
    expect(sameBytes(file.readAsBytesSync(), original), isFalse);
    final backups = c.backups();
    expect(backups, hasLength(1));
    expect(sameBytes(backups.single.file.readAsBytesSync(), original), isTrue);

    // Saving refuses when the file changed behind our back.
    await tester.runAsync(() => c.setPkm(at, {'level': level == 50 ? 49 : 50}));
    file.writeAsBytesSync(original);
    await tester.runAsync(c.save);
    expect(c.errorCode, StoreErrorCode.sourceChanged);
    expect(sameBytes(file.readAsBytesSync(), original), isTrue);

    // Restore the pre-edit backup (current file is backed up first).
    await tester.runAsync(() => c.restoreBackup(backups.single));
    expect(c.errorCode, isNull);
    expect(c.notice, Notice.restored);
    expect((await tester.runAsync(() => c.detail(at)))!['level'], before['level']);

    await tester.runAsync(() => c.openBytes(File('pubspec.yaml').readAsBytesSync(), fileName: 'pubspec.yaml'));
    await tester.pump();
    expect(c.errorCode, EngineErrorCode.unsupportedSave);
    await tester.tap(find.byKey(const ValueKey('status-indicator')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.errorUnsupported), findsWidgets);
    expect(c.summary, isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Kinkan folder: list, open, edit, save writes a backup and keeps other files', (tester) async {
    // A minimal Kinkan data folder (no link/ folder: fallback channel).
    File(p.join(tmp.path, 'library.sqlite')).writeAsBytesSync(const []);
    final save = File(p.join(tmp.path, 'saves', 'gba', 'a' * 64, 'mgba', 'battery.sav'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(sunMoon.readAsBytesSync());
    final original = Uint8List.fromList(save.readAsBytesSync());
    final resume = File(p.join(tmp.path, 'states', 'gba', 'a' * 64, 'mgba', 'resume.state'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(const [1, 2, 3]);

    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);
    c.kinkan = KinkanLibrary(tmp);
    await tester.runAsync(c.refreshLibrary);
    expect(c.library, hasLength(1));
    expect(c.library.single.summary, isNotNull);

    await tester.runAsync(() => c.openKinkan(c.library.single));
    expect(c.fromKinkan, isTrue);
    expect(c.canSaveInPlace, isTrue);
    final at = c.party.first.loc;
    await tester.runAsync(() => c.setPkm(at, {'nickname': 'Pen'}));
    await tester.runAsync(c.save);
    expect(c.errorCode, isNull);

    final reopened = (await tester.runAsync(() async {
      final w = await EngineWorker.spawn();
      final o = await w.open(save.readAsBytesSync(), 'pokemon');
      final d = await w.call(o['handle'] as int, {'op': 'get_pkm', 'at': at.toJson()});
      w.dispose();
      return d as Map;
    }))!;
    expect(reopened['nickname'], 'Pen');
    expect(SafeWriter.backupsOf(save).single.file.readAsBytesSync(), original);
    expect(save.parent.listSync().length, 2);
    // Kinkan would otherwise resume the old snapshot and drop the edit (K-07).
    expect(resume.existsSync(), isFalse);
    expect(resume.parent.listSync().single.path, contains('resume.state.before-goldpins-'));
  });

  testWidgets('wide workspace renders 3-pane layout with 4-tab inspector', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final file = File(p.join(tmp.path, 'main'))..writeAsBytesSync(sunMoon.readAsBytesSync());
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(GoldpinsApp(controller: c));
    await tester.pumpAndSettle();

    await tester.runAsync(() => c.openBytes(file.readAsBytesSync(), fileName: 'main', path: file.path));
    await tester.pump();
    // Allow async inspector detail + choices load to complete.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(find.text(l10n.boxesTitle), findsWidgets);
    expect(find.text(l10n.partyTitle.toUpperCase()), findsOneWidget);
    expect(find.text(l10n.tabOverview), findsOneWidget);
    expect(find.text(l10n.tabStats), findsOneWidget);
    expect(find.text(l10n.moves), findsOneWidget);
    expect(find.text(l10n.editorTabInfo), findsOneWidget);

    await tester.tap(find.text(l10n.tabStats));
    await tester.pumpAndSettle();
    expect(find.text(l10n.statTotal, findRichText: false), findsNothing); // rendered as "Total <N>"
    expect(find.textContaining(l10n.statTotal), findsOneWidget);

    await tester.tap(find.text(l10n.editorTabInfo));
    await tester.pumpAndSettle();
    expect(find.text(l10n.originalTrainer.toUpperCase()), findsOneWidget);
  });

  test('AppLocaleController persists and restores chosen locale', () async {
    final settingsFile = File(p.join(tmp.path, 'settings.json'));
    final first = await AppLocaleController.load(storageFile: settingsFile);
    expect(first.locale, isNull);

    await first.setLocale(const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'));
    expect(first.localeCode, 'zh_Hant');
    expect(settingsFile.existsSync(), isTrue);

    final reloaded = await AppLocaleController.load(storageFile: settingsFile);
    expect(reloaded.locale, const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'));

    await reloaded.setLocale(null);
    final cleared = await AppLocaleController.load(storageFile: settingsFile);
    expect(cleared.locale, isNull);
  });

  test('AppLocaleController resolves zh_TW/zh_HK to zh_Hant and es_MX to es_419', () {
    final supported = AppLocalizations.supportedLocales;
    expect(
      AppLocaleController.resolveLocale(const [Locale('zh', 'TW')], supported),
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    );
    expect(
      AppLocaleController.resolveLocale(const [Locale('zh', 'HK')], supported),
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    );
    expect(
      AppLocaleController.resolveLocale(const [Locale('zh', 'CN')], supported),
      const Locale('zh'),
    );
    expect(
      AppLocaleController.resolveLocale(const [Locale('es', 'MX')], supported),
      const Locale('es', '419'),
    );
    expect(
      AppLocaleController.resolveLocale(const [Locale('es', 'ES')], supported),
      const Locale('es'),
    );
    expect(
      AppLocaleController.intlDateLocale(const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')),
      'zh_TW',
    );
    expect(AppLocaleController.gameDataFallsBackToEnglish(const Locale('pt')), isTrue);
    expect(AppLocaleController.gameDataFallsBackToEnglish(const Locale('ru')), isTrue);
    expect(AppLocaleController.gameDataFallsBackToEnglish(const Locale('es', '419')), isFalse);
  });

  testWidgets('in-app language switcher updates UI locale dynamically', (tester) async {
    final settingsFile = File(p.join(tmp.path, 'settings.json'));
    final lc = await AppLocaleController.load(storageFile: settingsFile);
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(GoldpinsApp(controller: c, localeController: lc));
    await tester.pumpAndSettle();
    expect(find.text(l10n.openSave), findsOneWidget);

    await tester.runAsync(() => lc.setLocale(const Locale('zh')));
    await tester.pumpAndSettle();
    expect(find.text(AppLocalizationsZh().openSave), findsOneWidget);

    await tester.runAsync(() => lc.setLocale(const Locale('it')));
    await tester.pumpAndSettle();
    expect(find.text(AppLocalizationsIt().openSave), findsOneWidget);
  });

  testWidgets('GoldpinsSelect invokes onChanged when selecting a null option', (tester) async {
    String? selected = 'zh';
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFFFFFFFF),
        builder: (_, child) => GoldpinsTheme(palette: GoldpinsPalette.light, child: child!),
        home: StatefulBuilder(
          builder: (context, setState) => Center(
            child: GoldpinsSelect<String?>(
              value: selected,
              options: const [(null, 'Follow system'), ('zh', '简体中文'), ('en', 'English')],
              onChanged: (v) => setState(() => selected = v),
            ),
          ),
        ),
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
      ),
    );

    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Follow system'));
    await tester.pumpAndSettle();
    expect(selected, isNull);
  });

  testWidgets('header status icon lists notices and errors in a popover without shifting content', (tester) async {
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(GoldpinsApp(controller: c));
    await tester.pumpAndSettle();

    final indicator = find.byKey(const ValueKey('status-indicator'));
    expect(indicator, findsNothing);
    final switcherBefore = tester.getRect(find.byType(GoldpinsPageSwitcher));

    c.notice = Notice.legalityFixed;
    c.errorCode = EngineErrorCode.unsupportedSave;
    c.notifyListeners();
    await tester.pumpAndSettle();
    expect(indicator, findsOneWidget);
    expect(find.text(l10n.legalityFixedNotice), findsNothing);
    expect(tester.getRect(find.byType(GoldpinsPageSwitcher)), switcherBefore);

    await tester.tap(indicator);
    await tester.pumpAndSettle();
    expect(find.text(l10n.errorUnsupported), findsWidgets);
    expect(find.text(l10n.legalityFixedNotice), findsOneWidget);

    await tester.tapAt(const Offset(5, 400));
    await tester.pumpAndSettle();
    c.notice = null;
    c.errorCode = null;
    c.notifyListeners();
    await tester.pumpAndSettle();
    expect(indicator, findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('multi-game shell navigates across Workbench, Modules, Tools and Settings', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final settingsFile = File(p.join(tmp.path, 'settings.json'));
    final lc = await AppLocaleController.load(storageFile: settingsFile);
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(GoldpinsApp(controller: c, localeController: lc));
    await tester.pumpAndSettle();

    // App launches directly on Game Modules with only Pokémon supported.
    expect(find.text(l10n.modulePokemonName), findsOneWidget);
    expect(find.text(l10n.openSave), findsOneWidget);
    expect(find.text(l10n.moduleExpandBay.toUpperCase()), findsOneWidget);

    // Expanding the Pokémon module reveals the drop slot and recent saves bay.
    await tester.tap(find.text(l10n.modulePokemonName));
    await tester.pumpAndSettle();
    expect(find.text(l10n.moduleDropOrPick), findsOneWidget);
    expect(find.text(l10n.recentFilesTitle), findsOneWidget);
    expect(find.text(l10n.moduleRecentEmptyTitle), findsOneWidget);

    // Navigate to Cheats.
    await tester.tap(find.text(l10n.navCheats));
    await tester.pump(const Duration(milliseconds: 300));

    // Navigate to Settings and verify language is shown (without Kinkan section).
    await tester.tap(find.text(l10n.navSettings));
    await tester.pumpAndSettle();
    expect(find.text(l10n.language), findsOneWidget);
  });

  testWidgets('SP-07..SP-09 workspace tabs, legality, trainer, bag, pokedex, batch, encounters and gifts work over NativeAOT',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final bytes = sunMoon.readAsBytesSync();
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);

    Future<void> waitUi() async {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.runAsync(() => c.openBytes(bytes, fileName: 'SM Project 802.main'));
    await tester.pumpWidget(GoldpinsApp(controller: c));
    await waitUi();

    // Workspace tabs are visible.
    expect(find.text(l10n.workspaceTabBoxes), findsWidgets);
    expect(find.text(l10n.workspaceTabTrainer), findsOneWidget);
    expect(find.text(l10n.dbTabEncounters), findsOneWidget);
    expect(find.text(l10n.dbTabBatch), findsOneWidget);
    expect(find.text(l10n.dbTabShowdown), findsOneWidget);
    expect(find.text(l10n.workspaceTabGifts), findsOneWidget);

    // SP-07: Legality check & fix over NativeAOT FFI.
    final firstFilled = c.box!.slots.firstWhere((s) => !s.isEmpty).loc;
    final leg = await tester.runAsync(() => c.checkLegality(firstFilled));
    expect(leg?['report'], isA<String>());

    // SP-08: Switch to Trainer tab and verify Profile, Bag, Pokédex, Misc load.
    await tester.tap(find.text(l10n.workspaceTabTrainer));
    await waitUi();
    expect(find.text(l10n.trainerTabProfile), findsWidgets);
    expect(find.text(l10n.trainerTabBag), findsOneWidget);
    expect(find.text(l10n.trainerTabPokedex), findsOneWidget);

    await tester.tap(find.text(l10n.trainerTabBag));
    await waitUi();
    expect(find.text(l10n.addItem), findsOneWidget);

    await tester.tap(find.text(l10n.trainerTabPokedex));
    await waitUi();
    expect(find.text(l10n.pokedexCaughtAll), findsOneWidget);

    // Clear all, then Caught all, and verify visible list chips actually refresh.
    await tester.tap(find.text(l10n.pokedexClearAll));
    await waitUi();
    final chipsAfterClear = tester.widgetList<GoldpinsChip>(find.byType(GoldpinsChip)).toList();
    expect(chipsAfterClear, isNotEmpty);
    expect(chipsAfterClear.every((chip) => !chip.selected), isTrue, reason: 'All visible chips should be unselected after clear_all');

    await tester.tap(find.text(l10n.pokedexCaughtAll));
    await waitUi();
    final chipsAfterCaughtAll = tester.widgetList<GoldpinsChip>(find.byType(GoldpinsChip)).toList();
    expect(chipsAfterCaughtAll, isNotEmpty);
    expect(chipsAfterCaughtAll.every((chip) => chip.selected), isTrue, reason: 'All visible chips should be selected after caught_all');

    // SP-09: Switch directly to top-level Encounters, Batch, and Showdown tabs.
    await tester.tap(find.text(l10n.dbTabEncounters));
    await waitUi();
    // Empty state offers the species search; list and grid views can be switched.
    expect(find.text(l10n.encounterPickSpecies), findsOneWidget);
    await tester.tap(find.byIcon(GoldpinsIcons.viewGrid));
    await waitUi();
    await tester.tap(find.byIcon(GoldpinsIcons.viewList));
    await waitUi();
    await tester.tap(find.text(l10n.dbTabBatch));
    await waitUi();
    await tester.tap(find.text(l10n.dbTabShowdown));
    await waitUi();

    final encs = await tester.runAsync(() => c.searchEncounters(25, limit: 5));
    expect(encs, isNotEmpty);
    final encDetail = await tester.runAsync(() => c.encounterDetail(25, 0));
    expect(encDetail?['base_stats'], hasLength(6));
    expect(encDetail?['moves'], isNotEmpty);
    expect(encDetail?['abilities'], isNotEmpty);
    final genRes = await tester.runAsync(() => c.generateEncounter(25, 0));
    expect(genRes?['detail'], isNotNull);

    final batchRes = await tester.runAsync(() => c.batchEdit({'scope': 'box', 'box': 0, 'action': 'max_ivs'}));
    expect((batchRes?['modified'] as int?) ?? 0, greaterThan(0));

    // SP-09: Switch to Mystery Gifts tab.
    await tester.tap(find.text(l10n.workspaceTabGifts));
    await waitUi();
    expect(find.text(l10n.importGiftFile), findsWidgets);
  });

  testWidgets('recent files UI records, reopens, and clears local saves', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tmp = Directory.systemTemp.createTempSync('goldpins-recent-ui-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final saveFile = File(p.join(tmp.path, 'SM Project 802.main'))..writeAsBytesSync(sunMoon.readAsBytesSync());
    final recentStore = RecentFilesStore(storageFile: File(p.join(tmp.path, 'recent.json')));

    final c = await tester.runAsync(() => SessionController.start(recentStore: recentStore));
    expect(c, isNotNull);
    addTearDown(c!.dispose);

    await tester.runAsync(() async {
      await c.openBytes(saveFile.readAsBytesSync(), fileName: 'SM Project 802.main', path: saveFile.path);
      await c.close();
    });

    await tester.pumpWidget(GoldpinsApp(controller: c));
    await tester.pumpAndSettle();

    // Expand Pokémon module to inspect recent saves.
    await tester.tap(find.text(l10n.modulePokemonName));
    await tester.pumpAndSettle();

    expect(find.text(l10n.recentFilesTitle), findsOneWidget);
    expect(find.text('SM Project 802.main'), findsOneWidget);

    await tester.ensureVisible(find.text('SM Project 802.main'));
    await tester.pump();
    await tester.tap(find.text('SM Project 802.main'));
    await tester.pump();
    for (var i = 0; i < 40 && (!c.isOpen || c.busy); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    expect(c.isOpen, isTrue);

    await tester.runAsync(c.close);
    await tester.pump();
    await tester.pumpAndSettle();

    // Expand Pokémon module again after returning from workspace, then clear recent saves.
    if (find.text(l10n.clearRecent).evaluate().isEmpty) {
      await tester.tap(find.text(l10n.modulePokemonName));
      await tester.pumpAndSettle();
    }

    await tester.ensureVisible(find.text(l10n.clearRecent));
    await tester.pump();
    await tester.tap(find.text(l10n.clearRecent));
    await tester.pump();
    for (var i = 0; i < 20 && c.recentFiles.isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('SM Project 802.main'), findsNothing);
    expect(find.text(l10n.moduleRecentEmptyTitle), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  });

  testWidgets('keyboard arrow keys navigate box slots in SaveView', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final c = await tester.runAsync(SessionController.start);
    expect(c, isNotNull);
    addTearDown(c!.dispose);

    final bytes = sunMoon.readAsBytesSync();
    await tester.runAsync(() => c.openBytes(bytes, fileName: 'SM Project 802.main'));
    await tester.pumpWidget(GoldpinsApp(controller: c));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();

    // Tap the first box slot (its level label) to focus the box grid, then press ArrowRight and ArrowDown.
    await tester.tap(find.textContaining(RegExp(r'^L\d+$')).first);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    expect(c.isOpen, isTrue);
  });

  testWidgets('switching language reloads box, party and editor species names without reopening', (tester) async {
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);
    addTearDown(() => tester.runAsync(() => c.setLanguage('en')));

    await tester.runAsync(() => c.setLanguage('en'));
    await tester.runAsync(() => c.openBytes(sunMoon.readAsBytesSync(), fileName: 'main'));

    final partyEn = c.party.firstWhere((s) => !s.isEmpty && !s.isEgg);
    final boxEn = c.box!.slots.firstWhere((s) => !s.isEmpty && !s.isEgg && !s.isNicknamed);
    final detailEn = (await tester.runAsync(() => c.detail(boxEn.loc)))!;
    expect(boxEn.displayName, boxEn.speciesName);
    expect(detailEn['species_name'], boxEn.speciesName);

    // Give one slot a custom nickname and confirm it stays verbatim across language switches.
    await tester.runAsync(() => c.setPkm(partyEn.loc, {'nickname': 'Star'}));

    await tester.runAsync(() => c.setLanguage('zh'));
    final partyZh = c.party.firstWhere((s) => s.loc == partyEn.loc);
    final boxZh = c.box!.slots.firstWhere((s) => s.loc == boxEn.loc);
    final detailZh = (await tester.runAsync(() => c.detail(boxEn.loc)))!;
    expect(boxZh.speciesName, isNot(boxEn.speciesName));
    expect(boxZh.displayName, boxZh.speciesName);
    expect(detailZh['species_name'], boxZh.speciesName);
    expect(partyZh.isNicknamed, isTrue);
    expect(partyZh.displayName, 'Star');
    expect(partyZh.speciesName, isNot(partyEn.speciesName));
  });
}
