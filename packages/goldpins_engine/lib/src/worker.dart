// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'engine.dart';

/// Runs engine calls on a background isolate so parsing and legality checks never block the UI.
/// One worker per open save session (technical design §4.2).
class EngineWorker {
  EngineWorker._(this._isolate, this._commands);

  final Isolate _isolate;
  final SendPort _commands;

  static Future<EngineWorker> spawn() async {
    final ready = ReceivePort();
    final isolate = await Isolate.spawn(_main, ready.sendPort, debugName: 'goldpins-engine');
    final commands = await ready.first as SendPort;
    ready.close();
    return EngineWorker._(isolate, commands);
  }

  /// Runs [task] with the engine on the worker isolate. [task] must be a sendable closure.
  Future<T> run<T>(T Function(GoldpinsEngine engine) task) async {
    final reply = ReceivePort();
    _commands.send((task, reply.sendPort));
    final (ok, value, code, message) = await reply.first as (bool, Object?, String?, String?);
    reply.close();
    if (!ok) throw EngineException(code!, message!);
    return value as T;
  }

  // Typed calls. Tasks are built in static functions so closures never capture caller state
  // (an instance method's closures may capture `this`, which is often unsendable).

  Future<Map<String, Object?>> version() => run(_version);

  Future<List<Object?>> listModules() => run(_listModules);

  Future<List<Object?>> identify(Uint8List data, {Map<String, Object?>? hints}) => run(_identify(data, hints));

  Future<Map<String, Object?>> open(Uint8List data, String module, {Map<String, Object?>? hints}) =>
      run(_open(data, module, hints));

  Future<Object?> call(int handle, Map<String, Object?> request) => run(_call(handle, request));

  Future<void> close(int handle) => run(_close(handle));

  Future<Uint8List> serialize(int handle) => run(_serialize(handle));

  Future<String> setLanguage(String code) => run(_setLanguage(code));

  static Map<String, Object?> _version(GoldpinsEngine e) => e.version();
  static List<Object?> _listModules(GoldpinsEngine e) => e.listModules();
  static List<Object?> Function(GoldpinsEngine) _identify(Uint8List d, Map<String, Object?>? h) =>
      (e) => e.identify(d, hints: h);
  static Map<String, Object?> Function(GoldpinsEngine) _open(Uint8List d, String m, Map<String, Object?>? h) =>
      (e) => e.open(d, m, hints: h);
  static Object? Function(GoldpinsEngine) _call(int handle, Map<String, Object?> r) => (e) => e.call(handle, r);
  static void Function(GoldpinsEngine) _close(int handle) => (e) => e.close(handle);
  static Uint8List Function(GoldpinsEngine) _serialize(int handle) => (e) => e.serialize(handle);
  static String Function(GoldpinsEngine) _setLanguage(String code) => (e) => e.setLanguage(code);

  void dispose() => _isolate.kill(priority: Isolate.beforeNextEvent);

  static void _main(SendPort ready) {
    final port = ReceivePort();
    ready.send(port.sendPort);
    const engine = GoldpinsEngine();
    port.listen((message) {
      final (task, reply) = message as (Object? Function(GoldpinsEngine), SendPort);
      try {
        reply.send((true, task(engine), null, null));
      } on EngineException catch (e) {
        reply.send((false, null, e.code, e.message));
      } on ArgumentError catch (e) {
        // Symbol lookup failure: the native library is not bundled for this device.
        reply.send((false, null, EngineErrorCode.engineMissing, e.toString()));
      } catch (e) {
        reply.send((false, null, EngineErrorCode.internal, e.toString()));
      }
    });
  }
}
