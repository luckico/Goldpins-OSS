// SPDX-License-Identifier: GPL-3.0-or-later
//
// Checks the app's ARB files: same keys in every language, same placeholders, no unused keys.
//   dart run tool/check_l10n.dart
import 'dart:convert';
import 'dart:io';

const languages = ['en', 'zh', 'zh_Hant', 'ja', 'ko', 'de', 'es', 'es_419', 'fr', 'it', 'pt', 'ru'];
const appleBundleLocalizations = ['en', 'zh-Hans', 'zh-Hant', 'ja', 'ko', 'de', 'es', 'es-419', 'fr', 'it', 'pt', 'ru'];

void main() {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final dir = '$root/apps/goldpins/lib/l10n';
  final errors = <String>[];

  Map<String, Object?> load(String lang) {
    final f = File('$dir/app_$lang.arb');
    if (!f.existsSync()) {
      errors.add('missing app_$lang.arb');
      return {};
    }
    return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
  }

  Set<String> keys(Map<String, Object?> arb) => arb.keys.where((k) => !k.startsWith('@')).toSet();
  final placeholder = RegExp(r'\{(\w+)\}');
  // A select message's branches (`usa{United States}`) are text, not placeholders.
  final selectCase = RegExp(r'\b\w+\{[^{}]*\}');
  Set<String> holders(Object? s) {
    var text = s as String;
    if (text.contains(', select,')) text = text.replaceAll(selectCase, '');
    return placeholder.allMatches(text).map((m) => m[1]!).toSet();
  }


  final en = load('en');
  final enKeys = keys(en);
  for (final lang in languages.skip(1)) {
    final arb = load(lang);
    final k = keys(arb);
    for (final m in enKeys.difference(k)) {
      errors.add('$lang: missing "$m"');
    }
    for (final x in k.difference(enKeys)) {
      errors.add('$lang: extra "$x"');
    }
    for (final key in enKeys.intersection(k)) {
      final a = holders(en[key]), b = holders(arb[key]);
      if (a.length != b.length || !a.containsAll(b)) {
        errors.add('$lang: "$key" placeholders $b, expected $a');
      }
    }
  }
  final extraFiles = Directory(dir)
      .listSync()
      .map((e) => e.uri.pathSegments.last)
      .where((n) => n.endsWith('.arb'))
      .map((n) => n.substring(4, n.length - 4))
      .where((l) => !languages.contains(l));
  for (final l in extraFiles) {
    errors.add('unexpected language file app_$l.arb');
  }

  // Unused keys: every key must be referenced as l10n.<key> somewhere in lib/.
  final source = Directory('$root/apps/goldpins/lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.contains('/l10n/'))
      .map((f) => f.readAsStringSync())
      .join('\n');
  for (final key in enKeys) {
    if (!RegExp('\\b$key\\b').hasMatch(source)) errors.add('unused key "$key"');
  }

  // Apple Info.plist CFBundleLocalizations check so system locale auto-detection stays in sync.
  for (final plistPath in [
    '$root/apps/goldpins/macos/Runner/Info.plist',
    '$root/apps/goldpins/ios/Runner/Info.plist',
  ]) {
    final plistFile = File(plistPath);
    if (!plistFile.existsSync()) {
      errors.add('missing $plistPath');
      continue;
    }
    final content = plistFile.readAsStringSync();
    final match = RegExp(r'<key>CFBundleLocalizations</key>\s*<array>([\s\S]*?)</array>').firstMatch(content);
    if (match == null) {
      errors.add('$plistPath: missing CFBundleLocalizations');
      continue;
    }
    final declared = RegExp(r'<string>([^<]+)</string>').allMatches(match.group(1)!).map((m) => m[1]!).toSet();
    for (final loc in appleBundleLocalizations) {
      if (!declared.contains(loc)) errors.add('$plistPath: missing "$loc" in CFBundleLocalizations');
    }
  }

  if (errors.isEmpty) {
    stdout.writeln('l10n OK: ${enKeys.length} keys x ${languages.length} languages');
    return;
  }
  errors.forEach(stderr.writeln);
  exitCode = 1;
}
