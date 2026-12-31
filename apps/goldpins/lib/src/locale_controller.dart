// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:path/path.dart' as p;

import 'store/app_data_dir.dart';

/// A supported UI language with its locale and native display name.
class AppLanguage {
  const AppLanguage({required this.code, required this.locale, required this.nativeName});

  final String code;
  final Locale locale;
  final String nativeName;
}

/// Light or dark interface; [system] follows the device setting.
enum AppAppearance { system, light, dark }

/// App settings in `settings.json`: the UI language (`null` follows the system locale), appearance and
/// backup retention.
class AppLocaleController extends ChangeNotifier {
  AppLocaleController({
    Locale? initialLocale,
    this.storageFile,
    this._backupKeep = 0,
    this._appearance = AppAppearance.system,
    this._autoCheckUpdates = false,
  }) : _locale = initialLocale;

  AppAppearance _appearance;
  AppAppearance get appearance => _appearance;

  bool _autoCheckUpdates;

  /// Whether direct-download builds check for updates once on launch (default: false).
  bool get autoCheckUpdates => _autoCheckUpdates;

  Future<void> setAutoCheckUpdates(bool value) async {
    if (_autoCheckUpdates == value) return;
    _autoCheckUpdates = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setAppearance(AppAppearance value) async {
    if (_appearance == value) return;
    _appearance = value;
    notifyListeners();
    await _persist();
  }

  /// Choices for how many backups to keep per save; 0 keeps all.
  static const backupKeepOptions = [0, 5, 10, 20, 50];

  /// All mainstream languages supported by Goldpins (keep in sync with tool/check_l10n.dart).
  static const supportedLanguages = <AppLanguage>[
    AppLanguage(code: 'en', locale: Locale('en'), nativeName: 'English'),
    AppLanguage(code: 'zh', locale: Locale('zh'), nativeName: '简体中文'),
    AppLanguage(
      code: 'zh_Hant',
      locale: Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      nativeName: '繁體中文',
    ),
    AppLanguage(code: 'ja', locale: Locale('ja'), nativeName: '日本語'),
    AppLanguage(code: 'ko', locale: Locale('ko'), nativeName: '한국어'),
    AppLanguage(code: 'de', locale: Locale('de'), nativeName: 'Deutsch'),
    AppLanguage(code: 'es', locale: Locale('es'), nativeName: 'Español'),
    AppLanguage(code: 'es_419', locale: Locale('es', '419'), nativeName: 'Español (Latinoamérica)'),
    AppLanguage(code: 'fr', locale: Locale('fr'), nativeName: 'Français'),
    AppLanguage(code: 'it', locale: Locale('it'), nativeName: 'Italiano'),
    AppLanguage(code: 'pt', locale: Locale('pt'), nativeName: 'Português'),
    AppLanguage(code: 'ru', locale: Locale('ru'), nativeName: 'Русский'),
  ];

  final File? storageFile;
  Locale? _locale;
  int _backupKeep;

  /// Backups kept per save after each write; 0 keeps all (F-04).
  int get backupKeep => _backupKeep;

  Future<void> setBackupKeep(int value) async {
    if (_backupKeep == value || value < 0) return;
    _backupKeep = value;
    notifyListeners();
    await _persist();
  }

  /// Current override locale, or `null` to follow the system language.
  Locale? get locale => _locale;

  /// Encoded code of [locale], or `null` when following the system language.
  String? get localeCode => encodeLocale(_locale);

  static const _hantCountries = {'TW', 'HK', 'MO'};
  static const _latamCountries = {
    '419', 'AR', 'BO', 'CL', 'CO', 'CR', 'CU', 'DO', 'EC', 'GT', 'HN',
    'MX', 'NI', 'PA', 'PE', 'PR', 'PY', 'SV', 'US', 'UY', 'VE',
  };

  /// Resolves system locales to a supported locale, preserving Traditional Chinese for TW/HK/MO
  /// even without a script subtag and mapping Latin American Spanish regions to `es_419`.
  static Locale resolveLocale(List<Locale>? preferred, Iterable<Locale> supported) {
    final supportedList = supported.toList(growable: false);
    if (preferred != null) {
      for (final p in preferred) {
        if (p.languageCode == 'zh') {
          final isHant = p.scriptCode == 'Hant' || _hantCountries.contains(p.countryCode?.toUpperCase());
          final target = isHant
              ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
              : const Locale('zh');
          if (supportedList.contains(target)) return target;
        }
        if (p.languageCode == 'es') {
          final isLatam = _latamCountries.contains(p.countryCode?.toUpperCase());
          final target = isLatam ? const Locale('es', '419') : const Locale('es');
          if (supportedList.contains(target)) return target;
        }
        for (final s in supportedList) {
          if (s == p) return s;
        }
        for (final s in supportedList) {
          if (s.languageCode == p.languageCode && s.scriptCode == null && s.countryCode == null) return s;
        }
        for (final s in supportedList) {
          if (s.languageCode == p.languageCode) return s;
        }
      }
    }
    return supportedList.first;
  }

  /// Locale tag passed to the native engine (`en`, `zh_Hant`, `es_419`, ...).
  static String engineTag(Locale locale) => [
        locale.languageCode,
        if (locale.scriptCode != null) locale.scriptCode,
        if (locale.countryCode != null) locale.countryCode,
      ].join('_');

  /// Canonical locale identifier for `package:intl` date formatting.
  static String intlDateLocale(Locale locale) {
    if (locale.languageCode == 'zh' &&
        (locale.scriptCode == 'Hant' || _hantCountries.contains(locale.countryCode?.toUpperCase()))) {
      return 'zh_TW';
    }
    return engineTag(locale);
  }

  /// Whether upstream game names and legality messages fall back to English for [locale].
  static bool gameDataFallsBackToEnglish(Locale locale) =>
      locale.languageCode == 'pt' || locale.languageCode == 'ru';

  static String? encodeLocale(Locale? locale) {
    if (locale == null) return null;
    for (final lang in supportedLanguages) {
      if (lang.locale == locale) return lang.code;
    }
    return null;
  }

  static Locale? decodeLocale(String? code) {
    if (code == null || code.isEmpty) return null;
    for (final lang in supportedLanguages) {
      if (lang.code == code) return lang.locale;
    }
    return null;
  }

  /// Loads persisted preferences from [storageFile] or app support directory.
  static Future<AppLocaleController> load({File? storageFile}) async {
    File? file = storageFile;
    if (file == null) {
      try {
        final dir = await resolveAppDataDir();
        file = File(p.join(dir.path, 'settings.json'));
      } on Exception catch (e) {
        debugPrint('settings path unavailable: ${e.runtimeType}');
      }
    }
    Locale? initialLocale;
    var backupKeep = 0;
    var appearance = AppAppearance.system;
    var autoCheckUpdates = false;
    if (file != null && file.existsSync()) {
      try {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, Object?>) {
          initialLocale = decodeLocale(raw['locale'] as String?);
          final keep = raw['backup_keep'];
          if (keep is int && backupKeepOptions.contains(keep)) backupKeep = keep;
          appearance = switch (raw['theme']) {
            'light' => AppAppearance.light,
            'dark' => AppAppearance.dark,
            _ => AppAppearance.system,
          };
          autoCheckUpdates = raw['auto_check_updates'] == true;
        }
      } on Exception catch (e) {
        debugPrint('settings read failed: ${e.runtimeType}');
      }
    }
    return AppLocaleController(
      initialLocale: initialLocale,
      storageFile: file,
      backupKeep: backupKeep,
      appearance: appearance,
      autoCheckUpdates: autoCheckUpdates,
    );
  }

  /// Updates the active locale (`null` for system default) and persists it.
  Future<void> setLocale(Locale? locale) async {
    if (_locale == locale) return;
    _locale = locale;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    final file = storageFile;
    if (file == null) return;
    try {
      Map<String, Object?> data = {};
      if (file.existsSync()) {
        final existing = jsonDecode(await file.readAsString());
        if (existing is Map<String, Object?>) data = Map.of(existing);
      }
      final code = encodeLocale(_locale);
      if (code == null) {
        data.remove('locale');
      } else {
        data['locale'] = code;
      }
      if (_appearance == AppAppearance.system) {
        data.remove('theme');
      } else {
        data['theme'] = _appearance.name;
      }
      if (_backupKeep == 0) {
        data.remove('backup_keep');
      } else {
        data['backup_keep'] = _backupKeep;
      }
      if (_autoCheckUpdates) {
        data['auto_check_updates'] = true;
      } else {
        data.remove('auto_check_updates');
      }
      await file.parent.create(recursive: true);
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    } on Exception catch (e) {
      debugPrint('settings write failed: ${e.runtimeType}');
    }
  }
}
