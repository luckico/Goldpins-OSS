// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/form_files.dart';
import 'package:goldpins/src/form_labels.dart';

void main() {
  test('engine field labels: translated, combined with upstream text, or humanized', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final zh = lookupAppLocalizations(const Locale('zh'));
    expect(fieldLabel(en, 'PokerusStrain', null), 'Pokérus strain');
    expect(fieldLabel(zh, 'MovePP', '撞击'), 'PP · 撞击');
    expect(fieldLabel(en, 'HT_SPE', null), '${en.fldHyperTraining} · ${en.statSpe}');
    expect(fieldLabel(en, 'all.RaidSeed', null), 'Raid Seed');
    expect(fieldLabel(en, 'Ribbon', 'Champion Ribbon'), 'Champion Ribbon');
    expect(fieldLabel(en, 'RibbonCount', 'Contest Memory'), '${en.fldRibbonCount} · Contest Memory');
    expect(sectionTitle(zh, 'raid', '#3'), '团体战 #3');
    expect(sectionTitle(zh, 'relearn_moves', null), '可回忆招式');
    expect(fieldLabel(zh, 'MoveSlot', '2'), '招式 2');
    expect(sectionTitle(en, 'block', 'My Status'), 'My Status');
    expect(humanize('HT_HP'), 'HT HP');
  });

  test('K-31: engine "@" texts are translated; one-thing sections show only their name', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final zh = lookupAppLocalizations(const Locale('zh'));
    expect(translatedText(zh, '@PointRed'), zh.optPointRed);
    expect(translatedText(en, 'Kanto'), 'Kanto');
    expect(translatedText(en, '@SomethingNew'), 'Something New');
    expect(fieldLabel(zh, 'DexForm', '阿罗拉的样子'), '${zh.fldDexForm} · 阿罗拉的样子');
    expect(fieldLabel(en, 'DexLanguage', 'Deutsch'), 'Deutsch');
    expect(fieldLabel(en, 'DexHeight', '@DexMinHeight'), '${en.fldDexHeight} · ${en.fldDexMinHeight}');
    expect(sectionTitle(en, 'country', 'Japan'), 'Japan');
    expect(sectionTitle(zh, 'dex_display', '@DexRegionPaldea'), '${zh.secDexDisplay} ${zh.fldDexRegionPaldea}');
  });

  test('K-31: form files and buttons parse from engine JSON', () {
    final f = FormFileSpec({
      'id': 'cgear',
      'label': 'CGearSkin',
      'name': 'C-Gear',
      'extension': 'cgb',
      'image_width': 256,
      'image_height': 192,
      'empty': true,
    });
    expect(f.isImage, isTrue);
    expect(f.empty, isTrue);
    expect(f.readOnly, isFalse);
    final plain = FormFileSpec({'id': 'v0', 'label': 'BattleVideo', 'name': 'Video', 'extension': 'bv5', 'readonly': true});
    expect(plain.isImage, isFalse);
    expect(plain.readOnly, isTrue);
    final a = FormActionSpec({'id': 'geo_clear', 'label': 'GeonetClear', 'confirm': true});
    expect(a.confirm, isTrue);
  });
}
