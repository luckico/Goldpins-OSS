// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/src/direct_update.dart';
import 'package:goldpins/src/locale_controller.dart';

void main() {
  group('isNewerVersion', () {
    test('compares build numbers only', () {
      expect(
        isNewerVersion(currentVersion: '2026.12.1', currentBuild: 6, remoteVersion: '2026.12.1', remoteBuild: 6),
        isFalse,
      );
      expect(
        isNewerVersion(currentVersion: '2026.12.1', currentBuild: 6, remoteVersion: '2026.12.2', remoteBuild: 7),
        isTrue,
      );
      expect(
        isNewerVersion(currentVersion: '1.0.0', currentBuild: 5, remoteVersion: '2026.12.1', remoteBuild: 6),
        isTrue,
      );
      expect(
        isNewerVersion(currentVersion: '2026.12.1', currentBuild: 6, remoteVersion: '2027.1.1', remoteBuild: 5),
        isFalse,
      );
    });
  });

  group('UpdateManifest.tryParseJson', () {
    final validSha = 'a' * 64;

    test('parses valid manifest and selects platform asset', () {
      final json = jsonEncode({
        'version': '1.1.0',
        'build': 5,
        'releaseUrl': 'https://github.com/luckico/Goldpins-OSS/releases/tag/v1.1.0-5',
        'assets': {
          'macos-arm64': {
            'url': 'https://github.com/luckico/Goldpins-OSS/releases/download/v1.1.0-5/Goldpins.dmg',
            'sha256': validSha.toUpperCase(),
            'size': 1234,
          },
          'android': {
            'url': 'https://github.com/luckico/Goldpins-OSS/releases/download/v1.1.0-5/Goldpins.apk',
            'sha256': validSha,
            'size': 5678,
          },
          'windows-x64': {
            'url': 'https://github.com/luckico/Goldpins-OSS/releases/download/v1.1.0-5/Goldpins-1.1.0-windows-x64-setup.exe',
            'sha256': validSha,
            'size': 9012,
          },
        },
      });
      final m = UpdateManifest.tryParseJson(json);
      expect(m, isNotNull);
      expect(m!.version, '1.1.0');
      expect(m.build, 5);
      expect(m.assetForPlatform(isMacOS: true, isAndroid: false, isWindows: false)?.sha256, validSha);
      expect(m.assetForPlatform(isMacOS: false, isAndroid: true, isWindows: false)?.size, 5678);
      expect(m.assetForPlatform(isMacOS: false, isAndroid: false, isWindows: true)?.size, 9012);
      expect(m.assetForPlatform(isMacOS: false, isAndroid: false, isWindows: false), isNull);
    });

    test('rejects insecure URL or invalid checksum', () {
      final json = jsonEncode({
        'version': '1.1.0',
        'build': 5,
        'assets': {
          'android': {
            'url': 'http://example.com/Goldpins.apk',
            'sha256': validSha,
          },
          'macos-arm64': {
            'url': 'https://example.com/Goldpins.dmg',
            'sha256': 'not-a-hash',
          },
        },
      });
      final m = UpdateManifest.tryParseJson(json);
      expect(m, isNotNull);
      expect(m!.assets, isEmpty);
    });

    test('returns null on malformed JSON', () {
      expect(UpdateManifest.tryParseJson('{broken'), isNull);
    });
  });

  group('DirectUpdateService (local HTTP server)', () {
    late HttpServer server;
    late Directory tempDir;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      tempDir = await Directory.systemTemp.createTemp('goldpins-update-test-');
    });

    tearDown(() async {
      await server.close(force: true);
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('checkForUpdate detects available update', () async {
      final sha = 'b' * 64;
      server.listen((req) {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'version': '1.0.1',
              'build': 5,
              'assets': {
                'macos-arm64': {
                  'url': 'https://example.com/Goldpins-1.0.1-5-macos-arm64.dmg',
                  'sha256': sha,
                  'size': 42,
                },
              },
            }),
          )
          ..close();
      });

      final service = DirectUpdateService(
        manifestUrl: Uri.parse('http://${server.address.address}:${server.port}/latest.json'),
        currentVersion: '1.0.0',
        currentBuild: 4,
        tempDirProvider: () async => tempDir,
      );
      final res = await service.checkForUpdate(isMacOS: true, isAndroid: false);
      expect(res, isA<UpdateAvailable>());
      expect((res as UpdateAvailable).manifest.version, '1.0.1');
    });

    test('checkForUpdate reports upToDate when remote is same', () async {
      server.listen((req) {
        req.response
          ..statusCode = HttpStatus.ok
          ..write(
            jsonEncode({
              'version': '1.0.0',
              'build': 4,
              'assets': {
                'android': {
                  'url': 'https://example.com/Goldpins.apk',
                  'sha256': 'c' * 64,
                },
              },
            }),
          )
          ..close();
      });

      final service = DirectUpdateService(
        manifestUrl: Uri.parse('http://${server.address.address}:${server.port}/latest.json'),
        currentVersion: '1.0.0',
        currentBuild: 4,
        tempDirProvider: () async => tempDir,
      );
      final res = await service.checkForUpdate(isMacOS: false, isAndroid: true);
      expect(res, isA<UpdateUpToDate>());
    });

    test('downloadAndVerify succeeds on valid SHA-256 and rejects mismatch', () async {
      final payload = utf8.encode('goldpins-installer-bytes');
      final goodSha = sha256.convert(payload).toString();
      server.listen((req) {
        req.response
          ..statusCode = HttpStatus.ok
          ..add(payload)
          ..close();
      });

      final url = Uri.parse('http://${server.address.address}:${server.port}/Goldpins.dmg');
      final service = DirectUpdateService(
        currentVersion: '1.0.0',
        currentBuild: 4,
        tempDirProvider: () async => tempDir,
      );

      final verified = await service.downloadAndVerify(
        UpdateAsset(url: url, sha256: goodSha, size: payload.length),
      );
      expect(await verified.exists(), isTrue);
      expect(await verified.readAsBytes(), payload);

      await expectLater(
        service.downloadAndVerify(UpdateAsset(url: url, sha256: 'd' * 64, size: payload.length)),
        throwsA(UpdateErrorCode.checksumMismatch),
      );
      final part = File('${verified.path}.part');
      expect(await part.exists(), isFalse);
    });
  });

  test('DirectUpdateService blocks silent installer in portable mode and opens release page', () async {
    var installerCalled = false;
    Uri? openedUrl;
    final service = DirectUpdateService(
      currentVersion: '2026.12.1',
      currentBuild: 8,
      isPortableMode: true,
      installerOpener: (_) async {
        installerCalled = true;
        return true;
      },
      urlOpener: (url) async {
        openedUrl = url;
        return true;
      },
    );

    expect(await service.openInstaller(File('Goldpins-setup.exe')), isFalse);
    expect(installerCalled, isFalse);

    final custom = Uri.parse('https://github.com/luckico/Goldpins-OSS/releases/tag/v2026.12.1-9');
    expect(await service.openReleasePage(custom), isTrue);
    expect(openedUrl, custom);

    expect(await service.openReleasePage(null), isTrue);
    expect(openedUrl, DirectUpdateService.defaultReleasePageUrl);
  });

  test('AppLocaleController persists autoCheckUpdates (default false)', () async {
    final tmp = await Directory.systemTemp.createTemp('goldpins-settings-test-');
    try {
      final file = File('${tmp.path}/settings.json');
      final initial = await AppLocaleController.load(storageFile: file);
      expect(initial.autoCheckUpdates, isFalse);

      await initial.setAutoCheckUpdates(true);
      final reloaded = await AppLocaleController.load(storageFile: file);
      expect(reloaded.autoCheckUpdates, isTrue);

      await reloaded.setAutoCheckUpdates(false);
      final reverted = await AppLocaleController.load(storageFile: file);
      expect(reverted.autoCheckUpdates, isFalse);
    } finally {
      await tmp.delete(recursive: true);
    }
  });
}
