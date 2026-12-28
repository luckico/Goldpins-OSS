// SPDX-License-Identifier: GPL-3.0-or-later
//
// Exercises the real native library through FFI on the host (run tool/build_engine.sh macos first).
import 'dart:io';
import 'dart:typed_data';

import 'package:goldpins_engine/goldpins_engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Upstream sample, referenced through the PKHeX submodule.
final sunMoon = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/TestData/SM Project 802.main');

void main() {
  const engine = GoldpinsEngine();

  test('version reports ABI 1 and upstream commit', () {
    final v = engine.version();
    expect(v['abi_version'], 1);
    expect(v['upstream_commit'], matches(RegExp(r'^[0-9a-f]{40}$')));
    expect(v['edition'], anyOf('full', 'store'));
  });

  test('identify, open, read box, round-trip', () {
    final bytes = sunMoon.readAsBytesSync();
    final candidates = engine.identify(bytes, hints: {'file_name': 'main'});
    expect((candidates.first as Map)['module'], 'pokemon');

    final opened = engine.open(bytes, 'pokemon');
    final handle = opened['handle'] as int;
    final summary = opened['summary'] as Map;
    expect(summary['save_type'], 'SAV7SM');

    final box = engine.call(handle, {'op': 'box', 'box': 0}) as Map;
    expect((box['slots'] as List).length, summary['box_slot_count']);

    expect(engine.serialize(handle), bytes);
    engine.close(handle);
  });

  test('errors carry stable codes', () {
    expect(
      () => engine.open(Uint8List(1234), 'pokemon'),
      throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.unsupportedSave)),
    );
    expect(
      () => engine.call(424242, {'op': 'summary'}),
      throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.invalidRequest)),
    );
  });

  test('worker runs calls on a background isolate', () async {
    final worker = await EngineWorker.spawn();
    addTearDown(worker.dispose);
    final bytes = sunMoon.readAsBytesSync();
    final species = await worker.run((e) {
      final h = e.open(bytes, 'pokemon')['handle'] as int;
      final box = e.call(h, {'op': 'box', 'box': 0}) as Map;
      e.close(h);
      return (box['slots'] as List).cast<Map>().where((s) => s['empty'] == false).length;
    });
    expect(species, greaterThan(0));
    await expectLater(
      worker.run((e) => e.open(Uint8List(0), 'pokemon')),
      throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.corruptSave)),
    );
  });

  test('game text follows language', () {
    expect(engine.setLanguage('zh_Hant'), 'zh-Hant');
    expect(engine.setLanguage('en'), 'en');
  });
}
