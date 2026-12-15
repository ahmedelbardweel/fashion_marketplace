import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only explicitly taught phrases persist. Catalog words live for one chat.
class AssistantVocabulary {
  AssistantVocabulary(String userId, String role)
    : _key = 'assistant.words.v1.${_scope(userId, role)}';

  static String _scope(String id, String role) =>
      sha256.convert(utf8.encode(jsonEncode([id, role]))).toString();

  final String _key;
  final _words = <String, String>{};
  static final _token = RegExp(r'[\p{L}\p{M}]+', unicode: true);
  static final _lesson = RegExp(
    r'^(?:لما (?:احكي|اقول)|when i say) (.+?) (?:قصدي|بقصد|يعني|i mean) (.+)$',
  );

  static String normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll(RegExp(r'[\u064B-\u065Fـ]'), '')
      .replaceAll(RegExp(r'[،,؟?!.]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static (String, String)? lesson(String request) {
    final match = _lesson.firstMatch(normalize(request));
    if (match == null) return null;
    final source = match[1]!, target = match[2]!;
    if (source == target || !valid(source) || !valid(target)) return null;
    return (source, target);
  }

  static bool valid(String text) =>
      text.length >= 2 &&
      text.length <= 40 &&
      text.split(' ').length <= 3 &&
      _token.allMatches(text).map((m) => m[0]).join(' ') == text;

  Future<Map<String, String>> _read() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return {};
    try {
      final values = Map<String, String>.from(jsonDecode(raw) as Map);
      values.removeWhere((k, v) => !valid(k) || !valid(v));
      return values;
    } catch (_) {
      return {};
    }
  }

  Future<bool> teach(String source, String target) async {
    if (!valid(source) || !valid(target)) return false;
    final values = await _read();
    values.remove(source);
    values[source] = target;
    while (values.length > 40) {
      values.remove(values.keys.first);
    }
    return (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode(values),
    );
  }

  Future<bool> forget() async {
    reset();
    return (await SharedPreferences.getInstance()).remove(_key);
  }

  Future<String> expand(String request) async {
    final values = await _read();
    if (values.isEmpty) return request;
    // Preserve original numbers, punctuation and size codes.
    return request.replaceAllMapped(
      RegExp(r'[\p{L}\p{M}]+(?: +[\p{L}\p{M}]+)*', unicode: true),
      (part) {
        final phrase = part[0]!;
        final tokens = _token.allMatches(phrase).toList();
        final out = <String>[];
        for (int i = 0; i < tokens.length;) {
          var count = 1;
          var word = tokens[i][0]!;
          for (var n = 3; n > 0; n--) {
            if (i + n > tokens.length) continue;
            final key = normalize(
              phrase.substring(tokens[i].start, tokens[i + n - 1].end),
            );
            if (values.containsKey(key)) {
              word = values[key]!;
              count = n;
              break;
            }
          }
          out.add(word);
          i += count;
        }
        return out.join(' ');
      },
    );
  }

  void reset() => _words.clear();

  void observe(Iterable<String> names) {
    for (final name in names) {
      for (final token in _token.allMatches(name)) {
        final word = normalize(token[0]!);
        if (word.length < 4 || word.length > 28) continue;
        _words[word] = token[0]!;
        if (_words.length > 250) _words.remove(_words.keys.first);
      }
    }
  }

  // Retry only after an empty search, with one unambiguous single edit.
  String? correction(String query) {
    final parts = query.split(' ');
    final options = <String>{};
    for (var i = 0; i < parts.length; i++) {
      final key = normalize(parts[i]);
      if (key.length < 4 || !valid(key) || _words.containsKey(key)) continue;
      for (final entry in _words.entries) {
        if (!_near(key, entry.key)) continue;
        options.add((parts.toList()..[i] = entry.value).join(' '));
        if (options.length > 1) return null;
      }
    }
    return options.firstOrNull;
  }

  bool _near(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    if (a.length > b.length) return _near(b, a);
    var i = 0;
    while (i < a.length && a[i] == b[i]) {
      i++;
    }
    if (a.length != b.length) return a.substring(i) == b.substring(i + 1);
    return i < a.length &&
        (a.substring(i + 1) == b.substring(i + 1) ||
            (i + 1 < a.length &&
                a[i] == b[i + 1] &&
                a[i + 1] == b[i] &&
                a.substring(i + 2) == b.substring(i + 2)));
  }
}
