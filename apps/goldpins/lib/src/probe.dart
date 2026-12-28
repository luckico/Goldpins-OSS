// SPDX-License-Identifier: GPL-3.0-or-later
//
// SP-02 device probe. Compiled in only with --dart-define=SP_PROBE=true, for devices whose logs
// are hard to read (iOS Release without a debugger). Reads <tmp>/sp-probe-input if present, runs
// identify → open → box → serialize, and writes timings to <tmp>/sp-probe.log. No user data.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:goldpins_engine/goldpins_engine.dart';

const probeEnabled = bool.fromEnvironment('SP_PROBE');

Future<void> runProbe(Duration sinceLaunch) async {
  if (!probeEnabled) return;
  final dir = Directory.systemTemp.path;
  final lines = <String>['launch_to_probe_ms=${sinceLaunch.inMilliseconds}'];
  final worker = await EngineWorker.spawn();
  try {
    final w = Stopwatch()..start();
    final v = await worker.version();
    lines.add('engine_ready_ms=${w.elapsedMilliseconds} abi=${v['abi_version']} upstream=${v['upstream_commit']}');
    final input = File('$dir/sp-probe-input');
    if (input.existsSync()) {
      final bytes = input.readAsBytesSync();
      w.reset();
      final c = await worker.identify(bytes);
      lines.add('identify_ms=${w.elapsedMilliseconds} best=${(c.first as Map)['module']}/${(c.first as Map)['game']}');
      w.reset();
      final opened = await worker.open(bytes, 'pokemon');
      final h = opened['handle'] as int;
      final summary = opened['summary'] as Map;
      lines.add('open_ms=${w.elapsedMilliseconds} type=${summary['save_type']} edit=${(summary['capabilities'] as Map)['edit']}');
      w.reset();
      final box = await worker.call(h, {'op': 'box', 'box': 0}) as Map;
      final filled = (box['slots'] as List).cast<Map>().where((s) => s['empty'] == false).length;
      lines.add('box_ms=${w.elapsedMilliseconds} filled=$filled');
      w.reset();
      final out = await worker.serialize(h);
      lines.add('serialize_ms=${w.elapsedMilliseconds} identical=${listEquals(out, bytes)}');
      await worker.close(h);
    }
    lines.add('rss_bytes=${ProcessInfo.currentRss} max_rss_bytes=${ProcessInfo.maxRss}');
  } on EngineException catch (e) {
    lines.add('error=${e.code} ${e.message}');
  } finally {
    worker.dispose();
  }
  File('$dir/sp-probe.log').writeAsStringSync('${lines.join('\n')}\n');
  debugPrint('SP-PROBE ${lines.join(' ')}');
}
