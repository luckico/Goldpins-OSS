// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins_platform/goldpins_platform.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/store/recent_files.dart';

final _sunMoon = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/TestData/SM Project 802.main');

void _chmod(String mode, String path) => Process.runSync('chmod', [mode, path]);

/// Stands in for the sandbox: a folder becomes writable only once it is granted or its grant restored.
class _FakeFolders extends LinkHostApi {
  String? answer;
  final granted = <String, String>{};
  final forgotten = <String>[];

  @override
  Future<String?> pickFolder(String key, String? initialPath) async {
    final picked = answer;
    if (picked == null) return null;
    granted[key] = picked;
    _chmod('755', p.join(picked, 'saves'));
    return picked;
  }

  @override
  Future<String?> restoreFolder(String key) async {
    final dir = granted[key];
    if (dir != null) _chmod('755', p.join(dir, 'saves'));
    return dir;
  }

  @override
  Future<void> forgetFolder(String key) async {
    granted.remove(key);
    forgotten.add(key);
  }
}

void main() {
  test('granting the save folder enables saving in place and survives reopening', () async {
    final tmp = Directory.systemTemp.createTempSync('goldpins-folder-grant-');
    final dir = Directory(p.join(tmp.path, 'saves'))..createSync();
    final save = File(p.join(dir.path, 'main'))..writeAsBytesSync(_sunMoon.readAsBytesSync());
    _chmod('555', dir.path);
    addTearDown(() {
      _chmod('755', dir.path);
      tmp.deleteSync(recursive: true);
    });
    final folders = _FakeFolders();
    final c = await SessionController.start(
      platform: folders,
      recentStore: RecentFilesStore(storageFile: File(p.join(tmp.path, 'recent.json'))),
    );
    addTearDown(c.dispose);

    await c.openBytes(save.readAsBytesSync(), fileName: 'main', path: save.path);
    expect(c.canSaveInPlace, isFalse);
    expect(c.canGrantSaveFolder, isTrue);

    // A folder that does not hold the save is refused and not kept.
    final other = Directory(p.join(tmp.path, 'other'))..createSync();
    folders.answer = other.path;
    await c.grantSaveFolder();
    expect(c.errorCode, AppErrorCode.folderMismatch);
    expect(c.canSaveInPlace, isFalse);
    expect(folders.granted, isEmpty);

    // An enclosing folder is accepted.
    folders.answer = tmp.path;
    await c.grantSaveFolder();
    expect(c.errorCode, isNull);
    expect(c.canSaveInPlace, isTrue);
    expect(c.canGrantSaveFolder, isFalse);

    // Next launch: the folder is locked again until the remembered grant is restored on open.
    await c.close();
    _chmod('555', dir.path);
    await c.openBytes(save.readAsBytesSync(), fileName: 'main', path: save.path);
    expect(c.canSaveInPlace, isTrue);
  }, skip: !Platform.isMacOS);

  // K-33: the panel and the opened file can name one folder differently (/tmp and /private/tmp).
  test('granting works when the save was opened through a symbolic link', () async {
    final tmp = Directory(Directory.systemTemp.createTempSync('goldpins-folder-link-').resolveSymbolicLinksSync());
    final real = Directory(p.join(tmp.path, 'real'))..createSync();
    final dir = Directory(p.join(real.path, 'saves'))..createSync();
    File(p.join(dir.path, 'main')).writeAsBytesSync(_sunMoon.readAsBytesSync());
    final link = Link(p.join(tmp.path, 'link'))..createSync(real.path);
    _chmod('555', dir.path);
    addTearDown(() {
      _chmod('755', dir.path);
      tmp.deleteSync(recursive: true);
    });
    final folders = _FakeFolders();
    final c = await SessionController.start(
      platform: folders,
      recentStore: RecentFilesStore(storageFile: File(p.join(tmp.path, 'recent.json'))),
    );
    addTearDown(c.dispose);

    final opened = p.join(link.path, 'saves', 'main');
    await c.openBytes(File(opened).readAsBytesSync(), fileName: 'main', path: opened);
    expect(c.canSaveInPlace, isFalse);

    // Another folder is still refused.
    folders.answer = (Directory(p.join(tmp.path, 'other'))..createSync()).path;
    await c.grantSaveFolder();
    expect(c.errorCode, AppErrorCode.folderMismatch);
    expect(folders.granted, isEmpty);

    folders.answer = real.path;
    await c.grantSaveFolder();
    expect(c.errorCode, isNull);
    expect(c.canSaveInPlace, isTrue);
  }, skip: !Platform.isMacOS);
}
