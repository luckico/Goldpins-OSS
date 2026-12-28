// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/store/recent_files.dart';

final _sunMoon = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/TestData/SM Project 802.main');

class _FakeAccess implements FileAccess {
  bool grant = true;
  final remembered = <String>{};
  final forgotten = <String>[];

  @override
  Future<bool> remember(String path) async => remembered.add(path);

  @override
  Future<bool> restore(String path) async => grant && remembered.contains(path);

  @override
  Future<void> forget(String path) async {
    remembered.remove(path);
    forgotten.add(path);
  }
}

void main() {
  test('recent files keep access across launches and are not dropped when access is missing', () async {
    final tmp = Directory.systemTemp.createTempSync('goldpins-recent-access-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final save = File(p.join(tmp.path, 'main'))..writeAsBytesSync(_sunMoon.readAsBytesSync());
    final access = _FakeAccess();
    final c = await SessionController.start(
      recentStore: RecentFilesStore(storageFile: File(p.join(tmp.path, 'recent.json'))),
      fileAccess: access,
    );
    addTearDown(c.dispose);

    await c.openBytes(save.readAsBytesSync(), fileName: 'main', path: save.path);
    await c.close();
    expect(access.remembered, {save.path});

    // Access lost (as after a relaunch without a bookmark) and the file unreadable: keep the entry.
    save.renameSync('${save.path}.moved');
    access.grant = false;
    await c.openRecent(c.recentFiles.single);
    expect(c.errorCode, AppErrorCode.reopenFile);
    expect(c.recentFiles, hasLength(1));

    // Access restored but the file is really gone: drop the entry and its bookmark.
    access.grant = true;
    await c.openRecent(c.recentFiles.single);
    expect(c.errorCode, AppErrorCode.readFile);
    expect(c.recentFiles, isEmpty);
    expect(access.forgotten, [save.path]);
  });
}
