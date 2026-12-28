// SPDX-License-Identifier: GPL-3.0-or-later
//
// Bundles the prebuilt engine library from native/<target>/ (produced by tool/build_engine.sh).
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final arch = code.targetArchitecture;
    if (code.targetOS == OS.macOS && arch == Architecture.x64) {
      // macOS is Apple silicon only; Flutter still asks for an Intel slice of universal builds.
      stderr.writeln('goldpins_engine: macOS x64 is not supported; skipping.');
      return;
    }
    if (code.targetOS == OS.iOS && code.iOS.targetSdk == IOSSdk.iPhoneSimulator && arch == Architecture.x64) {
      // Simulator builds also ask for an Intel slice; development Macs are Apple silicon only.
      stderr.writeln('goldpins_engine: iOS simulator x64 is not supported; skipping.');
      return;
    }
    final archName = switch (arch) {
      Architecture.arm64 => 'arm64',
      Architecture.x64 => 'x64',
      _ => null,
    };
    final (target, file) = switch (code.targetOS) {
      OS.macOS => ('macos-$archName', 'libgoldpins_engine.dylib'),
      OS.iOS when code.iOS.targetSdk == IOSSdk.iPhoneSimulator => ('ios-sim-$archName', 'libgoldpins_engine.dylib'),
      OS.iOS => ('ios-$archName', 'libgoldpins_engine.dylib'),
      OS.android => ('android-$archName', 'libgoldpins_engine.so'),
      OS.windows => ('windows-$archName', 'goldpins_engine.dll'),
      _ => (null, null),
    };
    if (archName == null || target == null || file == null) {
      // NativeAOT has no target here (e.g. 32-bit Android). The app reports the engine as unavailable.
      stderr.writeln('goldpins_engine: no engine for ${code.targetOS} $arch; skipping.');
      return;
    }
    final lib = input.packageRoot.resolve('native/$target/$file');
    if (!File.fromUri(lib).existsSync()) {
      final platform = target.split('-').first;
      throw StateError('Missing ${lib.toFilePath()}. Run: tool/build_engine.sh $platform');
    }
    output.assets.code.add(CodeAsset(
      package: input.packageName,
      name: 'src/bindings.dart',
      linkMode: DynamicLoadingBundled(),
      file: lib,
    ));
    output.dependencies.add(lib);
  });
}
