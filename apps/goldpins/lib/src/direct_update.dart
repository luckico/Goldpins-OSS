// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'store/app_data_dir.dart';

/// Enabled only for direct-download FULL builds (`--dart-define=GOLDPINS_DIRECT_UPDATE=true`).
/// Store builds (App Store / Google Play) keep this `false` so no network update UI or code is active.
const bool kDirectUpdateEnabled = bool.fromEnvironment('GOLDPINS_DIRECT_UPDATE', defaultValue: false);

const String kAppVersion = String.fromEnvironment('GOLDPINS_APP_VERSION', defaultValue: '2026.12.1');
const int kAppBuild = int.fromEnvironment('GOLDPINS_APP_BUILD', defaultValue: 6);

const String kDirectUpdateManifestUrl =
    'https://github.com/luckico/Goldpins-OSS/releases/latest/download/latest.json';

/// Describes one downloadable direct-release artifact in `latest.json`.
@immutable
class UpdateAsset {
  const UpdateAsset({required this.url, required this.sha256, this.size});

  final Uri url;
  final String sha256;
  final int? size;

  static final _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  static UpdateAsset? tryParse(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    final urlStr = raw['url'];
    final sha = raw['sha256'];
    final sizeRaw = raw['size'];
    if (urlStr is! String || sha is! String) return null;
    final uri = Uri.tryParse(urlStr);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    if (!_hex64.hasMatch(sha)) return null;
    final size = sizeRaw is int && sizeRaw > 0 ? sizeRaw : null;
    return UpdateAsset(url: uri, sha256: sha.toLowerCase(), size: size);
  }
}

/// Parsed `latest.json` release manifest.
@immutable
class UpdateManifest {
  const UpdateManifest({
    required this.version,
    required this.build,
    required this.assets,
    this.releaseUrl,
  });

  final String version;
  final int build;
  final Uri? releaseUrl;
  final Map<String, UpdateAsset> assets;

  static UpdateManifest? tryParseJson(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final version = decoded['version'];
    final build = decoded['build'];
    final rawAssets = decoded['assets'];
    if (version is! String || version.trim().isEmpty || build is! int || build < 0) return null;
    if (rawAssets is! Map<String, Object?>) return null;

    final assets = <String, UpdateAsset>{};
    for (final entry in rawAssets.entries) {
      final parsed = UpdateAsset.tryParse(entry.value);
      if (parsed != null) assets[entry.key] = parsed;
    }

    Uri? releaseUrl;
    if (decoded['releaseUrl'] case final String s) {
      final u = Uri.tryParse(s);
      if (u != null && u.scheme == 'https' && u.host.isNotEmpty) releaseUrl = u;
    }
    return UpdateManifest(
      version: version.trim(),
      build: build,
      releaseUrl: releaseUrl,
      assets: assets,
    );
  }

  UpdateAsset? assetForPlatform({bool? isMacOS, bool? isAndroid, bool? isWindows}) {
    final mac = isMacOS ?? (!kIsWeb && Platform.isMacOS);
    final droid = isAndroid ?? (!kIsWeb && Platform.isAndroid);
    final win = isWindows ?? (!kIsWeb && Platform.isWindows);
    if (mac) return assets['macos-arm64'];
    if (droid) return assets['android'];
    if (win) return assets['windows-x64'];
    return null;
  }
}

/// Returns true when [remoteBuild] is strictly greater than [currentBuild].
/// Goldpins compares build numbers only (matching the `year.month.n+build` scheme).
bool isNewerVersion({
  required String currentVersion,
  required int currentBuild,
  required String remoteVersion,
  required int remoteBuild,
}) => remoteBuild > currentBuild;

enum UpdateErrorCode { network, invalidManifest, unsupportedPlatform, checksumMismatch, downloadFailed, installFailed }

sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

final class UpdateUpToDate extends UpdateCheckResult {
  const UpdateUpToDate(this.version);
  final String version;
}

final class UpdateAvailable extends UpdateCheckResult {
  const UpdateAvailable({required this.manifest, required this.asset});
  final UpdateManifest manifest;
  final UpdateAsset asset;
}

final class UpdateCheckFailed extends UpdateCheckResult {
  const UpdateCheckFailed(this.code);
  final UpdateErrorCode code;
}

/// Checks `latest.json` from GitHub Releases, downloads with SHA-256 verification,
/// and hands the verified installer file to the platform handler (DMG open / APK install).
class DirectUpdateService {
  DirectUpdateService({
    Uri? manifestUrl,
    String? currentVersion,
    int? currentBuild,
    bool? isPortableMode,
    HttpClient Function()? httpClientFactory,
    Future<Directory> Function()? tempDirProvider,
    Future<bool> Function(String path)? installerOpener,
    Future<bool> Function(Uri url)? urlOpener,
  }) : manifestUrl = manifestUrl ?? Uri.parse(kDirectUpdateManifestUrl),
       currentVersion = currentVersion ?? kAppVersion,
       currentBuild = currentBuild ?? kAppBuild,
       isPortableMode = isPortableMode ?? isWindowsPortableMode(),
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
       _installerOpener = installerOpener ?? _defaultOpenInstaller,
       _urlOpener = urlOpener ?? _defaultOpenUrl;

  static const _channel = MethodChannel('com.luckico.goldpins/direct_update');
  static const _timeout = Duration(seconds: 15);
  static final Uri defaultReleasePageUrl = Uri.parse(
    'https://github.com/luckico/Goldpins-OSS/releases/latest',
  );

  final Uri manifestUrl;
  final String currentVersion;
  final int currentBuild;
  final bool isPortableMode;
  final HttpClient Function() _httpClientFactory;
  final Future<Directory> Function() _tempDirProvider;
  final Future<bool> Function(String path) _installerOpener;
  final Future<bool> Function(Uri url) _urlOpener;

  Future<UpdateCheckResult> checkForUpdate({bool? isMacOS, bool? isAndroid, bool? isWindows}) async {
    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(manifestUrl).timeout(_timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        return const UpdateCheckFailed(UpdateErrorCode.network);
      }
      final body = await response.transform(utf8.decoder).join().timeout(_timeout);
      final manifest = UpdateManifest.tryParseJson(body);
      if (manifest == null) return const UpdateCheckFailed(UpdateErrorCode.invalidManifest);
      final asset = manifest.assetForPlatform(isMacOS: isMacOS, isAndroid: isAndroid, isWindows: isWindows);
      if (asset == null) return const UpdateCheckFailed(UpdateErrorCode.unsupportedPlatform);

      if (!isNewerVersion(
        currentVersion: currentVersion,
        currentBuild: currentBuild,
        remoteVersion: manifest.version,
        remoteBuild: manifest.build,
      )) {
        return UpdateUpToDate(manifest.version);
      }
      return UpdateAvailable(manifest: manifest, asset: asset);
    } on Object {
      return const UpdateCheckFailed(UpdateErrorCode.network);
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads [asset] to a temporary directory, verifies SHA-256 (and size if declared),
  /// and returns the verified file. Throws [UpdateErrorCode] on failure.
  Future<File> downloadAndVerify(
    UpdateAsset asset, {
    void Function(int receivedBytes, int? totalBytes)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final root = await _tempDirProvider();
    final dir = Directory(p.join(root.path, 'goldpins-update'));
    await dir.create(recursive: true);

    final fileName = _safeFileName(asset.url);
    final partFile = File(p.join(dir.path, '$fileName.part'));
    final finalFile = File(p.join(dir.path, fileName));
    if (await partFile.exists()) await partFile.delete();
    if (await finalFile.exists()) await finalFile.delete();

    final client = _httpClientFactory()..connectionTimeout = _timeout;
    IOSink? sink;
    try {
      final request = await client.getUrl(asset.url).timeout(_timeout);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw UpdateErrorCode.downloadFailed;
      }

      final total = response.contentLength > 0 ? response.contentLength : asset.size;
      sink = partFile.openWrite();
      final digestSink = _DigestSink();
      final hashSink = sha256.startChunkedConversion(digestSink);
      var received = 0;

      await for (final chunk in response) {
        if (isCancelled?.call() == true) {
          throw UpdateErrorCode.downloadFailed;
        }
        sink.add(chunk);
        hashSink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }

      await sink.flush();
      await sink.close();
      sink = null;
      hashSink.close();

      final digestHex = digestSink.value?.toString().toLowerCase();
      if (digestHex != asset.sha256) {
        await partFile.delete();
        throw UpdateErrorCode.checksumMismatch;
      }
      if (asset.size != null && received != asset.size) {
        await partFile.delete();
        throw UpdateErrorCode.checksumMismatch;
      }

      return await partFile.rename(finalFile.path);
    } on UpdateErrorCode {
      await sink?.close();
      if (await partFile.exists()) await partFile.delete();
      rethrow;
    } on Object {
      await sink?.close();
      if (await partFile.exists()) await partFile.delete();
      throw UpdateErrorCode.downloadFailed;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> openInstaller(File file) {
    if (isPortableMode) return Future.value(false);
    return _installerOpener(file.path);
  }

  /// Opens the release page in the system browser (used in Windows portable mode
  /// so the Inno Setup installer does not install a separate copy).
  Future<bool> openReleasePage(Uri? url) {
    final target = (url != null && url.scheme == 'https' && url.host.isNotEmpty)
        ? url
        : defaultReleasePageUrl;
    return _urlOpener(target);
  }

  static Future<bool> _defaultOpenUrl(Uri url) async {
    if (url.scheme != 'https' || url.host.isEmpty) return false;
    if (!kIsWeb && Platform.isWindows) {
      try {
        await Process.start('explorer.exe', [url.toString()], mode: ProcessStartMode.detached);
        return true;
      } on ProcessException {
        return false;
      }
    }
    if (!kIsWeb && Platform.isMacOS) {
      try {
        await Process.start('open', [url.toString()], mode: ProcessStartMode.detached);
        return true;
      } on ProcessException {
        return false;
      }
    }
    return false;
  }

  static Future<bool> _defaultOpenInstaller(String path) async {
    if (!kIsWeb && Platform.isWindows) {
      try {
        await Process.start(
          path,
          const ['/SILENT', '/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
          mode: ProcessStartMode.detached,
        );
        return true;
      } on ProcessException {
        return false;
      }
    }
    try {
      return await _channel.invokeMethod<bool>('openInstaller', path) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static String _safeFileName(Uri url) {
    final seg = url.pathSegments.isNotEmpty ? url.pathSegments.last : 'Goldpins-update';
    final sanitized = seg.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return sanitized.isEmpty ? 'Goldpins-update' : sanitized;
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
