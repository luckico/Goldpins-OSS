// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:intl/date_symbol_data_local.dart' as intl_date;
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;

import '../l10n/app_localizations.dart';
import 'home_page.dart';
import 'incoming.dart';
import 'keyboard_dismiss.dart';
import 'locale_controller.dart';
import 'session.dart';
import 'icons.dart';
import 'theme.dart';

class GoldpinsApp extends StatelessWidget {
  const GoldpinsApp({super.key, required this.controller, this.localeController, this.incoming});

  final SessionController controller;
  final AppLocaleController? localeController;
  final IncomingFiles? incoming;

  @override
  Widget build(BuildContext context) {
    Widget buildApp(Locale? locale, AppAppearance appearance) {
      GoldpinsPalette paletteFor(BuildContext context) => switch (appearance) {
        AppAppearance.light => GoldpinsPalette.light,
        AppAppearance.dark => GoldpinsPalette.dark,
        AppAppearance.system =>
          MediaQuery.platformBrightnessOf(context) == Brightness.dark ? GoldpinsPalette.dark : GoldpinsPalette.light,
      };

      return WidgetsApp(
        title: 'Goldpins',
        debugShowCheckedModeBanner: false,
        color: GoldpinsPalette.light.signal,
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          _IntlDateDelegate(),
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: AppLocaleController.resolveLocale,
        pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
          transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
        ),
        // The palette lives under the app so it can follow the system light/dark setting live;
        // the navigator and every overlay (dialogs, menus) inherit it.
        builder: (context, child) {
          final palette = paletteFor(context);
          final overlayStyle = SystemUiOverlayStyle(
            statusBarColor: const Color(0x00000000),
            statusBarBrightness: palette.isDark ? Brightness.dark : Brightness.light,
            statusBarIconBrightness: palette.isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: palette.rail,
            systemNavigationBarDividerColor: const Color(0x00000000),
            systemNavigationBarIconBrightness: palette.isDark ? Brightness.light : Brightness.dark,
          );
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: GoldpinsTheme(
              palette: palette,
              child: ColoredBox(
                color: palette.canvas,
                child: DefaultTextStyle(
                  style: TextStyle(
                    fontSize: 13.5,
                    color: palette.ink,
                    decoration: TextDecoration.none,
                    fontFamilyFallback: _fontFallbackFor(Localizations.maybeLocaleOf(context) ?? locale),
                  ),
                  child: DefaultSelectionStyle(
                    cursorColor: palette.accent,
                    selectionColor: palette.accent.withValues(alpha: 0.24),
                    child: IconTheme(
                      data: GoldpinsIcons.theme,
                      child: KeyboardDismiss(child: child ?? const SizedBox.shrink()),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        home: HomePage(controller: controller, localeController: localeController, incoming: incoming),
      );
    }

    final lc = localeController;
    if (lc == null) return buildApp(null, AppAppearance.system);
    return ListenableBuilder(listenable: lc, builder: (_, _) => buildApp(lc.locale, lc.appearance));
  }
}

List<String> _fontFallbackFor(Locale? locale) {
  if (!Platform.isWindows) {
    return const ['.AppleSystemUIFont', 'SF Pro Text', 'Segoe UI', 'Roboto', 'sans-serif'];
  }
  if (locale?.languageCode == 'zh') {
    if (locale?.scriptCode == 'Hant') {
      return const ['Segoe UI', 'Microsoft JhengHei UI', 'Microsoft JhengHei', 'Microsoft YaHei UI', 'sans-serif'];
    }
    return const ['Segoe UI', 'Microsoft YaHei UI', 'Microsoft YaHei', 'sans-serif'];
  }
  if (locale?.languageCode == 'ja') {
    return const ['Segoe UI', 'Yu Gothic UI', 'Meiryo UI', 'Microsoft YaHei UI', 'sans-serif'];
  }
  if (locale?.languageCode == 'ko') {
    return const ['Segoe UI', 'Malgun Gothic', 'Microsoft YaHei UI', 'sans-serif'];
  }
  return const ['Segoe UI', 'Microsoft YaHei UI', 'Microsoft JhengHei UI', 'Yu Gothic UI', 'Malgun Gothic', 'sans-serif'];
}

class _IntlDateDelegate extends LocalizationsDelegate<void> {
  const _IntlDateDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<void> load(Locale locale) => intl_date.initializeDateFormatting(AppLocaleController.intlDateLocale(locale));

  @override
  bool shouldReload(covariant LocalizationsDelegate<void> old) => false;
}
