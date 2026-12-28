// SPDX-License-Identifier: GPL-3.0-or-later

/// Translates the pack's English cheat names from a glossary (tool/cheat_names). A name is translated only
/// when every part of it is understood; otherwise the caller shows the English one.
class NameTranslator {
  NameTranslator(Map<String, Object?> glossary)
    : _terms = _lower(glossary['terms']),
      _exact = _lower(glossary['exact']),
      _prefix = _longestFirst(glossary['prefix']),
      _suffix = _longestFirst(glossary['suffix']),
      _pressed = glossary['press']! as String,
      _noted = glossary['note']! as String;

  final Map<String, String> _terms;
  final Map<String, String> _exact;
  final List<(String, String)> _prefix;
  final List<(String, String)> _suffix;

  /// "Press {}" and "{0} ({1})" as the language writes them.
  final String _pressed;
  final String _noted;

  static Map<String, String> _lower(Object? m) => {
    for (final e in (m! as Map<String, Object?>).entries) e.key.toLowerCase(): e.value! as String,
  };

  static List<(String, String)> _longestFirst(Object? m) =>
      [for (final e in (m! as Map<String, Object?>).entries) (e.key.toLowerCase(), e.value! as String)]
        ..sort((a, b) => b.$1.length.compareTo(a.$1.length));

  static final _decoration = RegExp(r'^[_\s]*\[>*|<*\][_\s]*$|^_+|_+$');
  static final _trailingNote = RegExp(r'^(.+?)\s*[\(\[]([^()\[\]]+)[\)\]]$');
  static final _trailingTag = RegExp(r'^(.+?)\s+(v\d+|[Pp][1-4]|\d+)$');

  /// Only button names may follow "press"; a longer sentence is left in English.
  static final _press = RegExp(
    r'^press ((?:(?:l|r|a|b|x|y|select|start|up|down|left|right)(?:[ +]+|$))+)$',
    caseSensitive: false,
  );

  String? translate(String name) => _translate(name.replaceAll(_decoration, '').trim());

  String? _translate(String s) {
    if (s.isEmpty) return null;
    final key = s.toLowerCase();
    final known = _exact[key] ?? _terms[key];
    if (known != null) return known;

    final note = _trailingNote.firstMatch(s);
    if (note != null) {
      final base = _translate(note[1]!);
      return base == null
          ? null
          : _noted.replaceFirst('{0}', base).replaceFirst('{1}', _translate(note[2]!) ?? note[2]!);
    }
    final dash = s.indexOf(' - ');
    if (dash > 0) {
      final left = _translate(s.substring(0, dash)), right = _translate(s.substring(dash + 3));
      return left == null || right == null ? null : '$left - $right';
    }
    final press = _press.firstMatch(s);
    if (press != null) return _pressed.replaceFirst('{}', press[1]!);
    for (final (word, template) in _suffix) {
      if (key.endsWith(' $word')) {
        final inner = _translate(s.substring(0, s.length - word.length - 1));
        if (inner != null) return template.replaceFirst('{}', inner);
      }
    }
    for (final (word, template) in _prefix) {
      if (key.startsWith('$word ')) {
        final inner = _translate(s.substring(word.length + 1));
        if (inner != null) return template.replaceFirst('{}', inner);
      }
    }
    final tag = _trailingTag.firstMatch(s);
    if (tag != null) {
      final base = _translate(tag[1]!);
      return base == null ? null : '$base ${tag[2]}';
    }
    return null;
  }
}
