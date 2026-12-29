// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/src/export_file.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel =
      'dev.flutter.pigeon.goldpins_platform.ExportHostApi.exportFile';
  const codec = StandardMessageCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => debugForceMobileExport = true);
  tearDown(() {
    debugForceMobileExport = false;
    messenger.setMockMessageHandler(channel, null);
  });

  void reply(List<Object?> value, [void Function(List<Object?>)? seen]) =>
      messenger.setMockMessageHandler(channel, (message) async {
        seen?.call(codec.decodeMessage(message)! as List<Object?>);
        return codec.encodeMessage(value);
      });

  test('mobile export sends the name and bytes to the platform', () async {
    List<Object?>? args;
    reply([true], (a) => args = a);
    expect(await exportBytes('a.pk7', Uint8List.fromList([1, 2, 3])), isTrue);
    expect(args, [
      'a.pk7',
      Uint8List.fromList([1, 2, 3]),
    ]);
  });

  test('cancelling reports false', () async {
    reply([false]);
    expect(await exportBytes(null, Uint8List(0)), isFalse);
  });

  test('a platform failure is thrown', () async {
    reply(['export_failed', null, null]);
    await expectLater(
      exportBytes('a', Uint8List(0)),
      throwsA(isA<PlatformException>()),
    );
  });
}
