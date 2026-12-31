// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:goldpins_platform/goldpins_platform.dart';

import 'src/app.dart';
import 'src/incoming.dart';
import 'src/licenses.dart';
import 'src/locale_controller.dart';
import 'src/probe.dart';
import 'src/session.dart';
import 'src/store/document_store.dart';

Future<void> main(List<String> args) async {
  final launch = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  final platform = LinkHostApi();
  // iOS and Android hand out copies from the ordinary picker; edit picked files in place instead.
  final documents = Platform.isIOS || Platform.isAndroid
      ? DocumentWriter(
          PlatformDocumentIo(platform),
          Directory(p.join((await getApplicationSupportDirectory()).path, 'backups')),
        )
      : null;
  final localeController = await AppLocaleController.load();
  final initialLocale =
      localeController.locale ??
      AppLocaleController.resolveLocale(
        WidgetsBinding.instance.platformDispatcher.locales,
        AppLocaleController.supportedLanguages.map((l) => l.locale),
      );
  final controller = await SessionController.start(
    platform: platform,
    documents: documents,
    fileAccess: Platform.isMacOS ? _BookmarkFileAccess(FileAccessHostApi()) : null,
    initialLanguage: AppLocaleController.engineTag(initialLocale),
  );
  controller.backupKeep = localeController.backupKeep;
  _syncWindowAppearance(localeController.appearance);
  localeController.addListener(() {
    controller.backupKeep = localeController.backupKeep;
    _syncWindowAppearance(localeController.appearance);
  });
  final IncomingFiles incoming = Platform.isWindows
      ? WindowsIncomingFiles(initialArgs: args)
      : PlatformIncomingFiles(IncomingFilesHostApi());
  runApp(GoldpinsApp(controller: controller, localeController: localeController, incoming: incoming));
  if (probeEnabled) runProbe(launch.elapsed);
}

/// macOS: security-scoped bookmarks kept by the platform plugin.
class _BookmarkFileAccess implements FileAccess {
  _BookmarkFileAccess(this._api);

  final FileAccessHostApi _api;

  @override
  Future<bool> remember(String path) => _api.rememberFile(path);

  @override
  Future<bool> restore(String path) => _api.restoreFile(path);

  @override
  Future<void> forget(String path) => _api.forgetFile(path);
}

const _windowChannel = MethodChannel('com.luckico.goldpins/window');

void _syncWindowAppearance(AppAppearance appearance) {
  if (!Platform.isMacOS && !Platform.isIOS && !Platform.isWindows) return;
  _windowChannel.invokeMethod<void>('setAppearance', appearance.name).catchError((_) {});
}
