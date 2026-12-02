import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists recent searches locally so every search bar can show instant
/// one-tap history chips without network round-trips.
class SearchHistoryService {
  SearchHistoryService._();

  static final SearchHistoryService instance = SearchHistoryService._();

  static const String _prefsKey = 'recent_searches_v1';
  static const int _maxItems = 8;

  static const List<String> popularFashionTerms = [
    'فستان',
    'قميص',
    'جينز',
    'حذاء',
    'حقيبة',
    'عباية',
  ];

  final ValueNotifier<List<String>> history = ValueNotifier<List<String>>(
    const [],
  );

  bool _loaded = false;
  Future<void>? _loading;

  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_prefsKey) ?? const <String>[];
      history.value = List<String>.unmodifiable(saved.take(_maxItems));
    } catch (_) {
      // Ignore storage errors in tests/restricted environments.
    } finally {
      _loaded = true;
      _loading = null;
    }
  }

  Future<void> record(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.length < 2) return;
    await ensureLoaded();
    final lower = trimmed.toLowerCase();
    final next = <String>[
      trimmed,
      ...history.value.where((item) => item.toLowerCase() != lower),
    ].take(_maxItems).toList();
    history.value = List<String>.unmodifiable(next);
    unawaited(_persist(next));
  }

  Future<void> remove(String query) async {
    await ensureLoaded();
    final next = history.value.where((item) => item != query).toList();
    history.value = List<String>.unmodifiable(next);
    unawaited(_persist(next));
  }

  Future<void> clear() async {
    history.value = const [];
    unawaited(_persist(const []));
  }

  Future<void> _persist(List<String> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, items);
    } catch (_) {}
  }
}
