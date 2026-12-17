import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HapticGroup { navigation, selection, success, alerts }

enum HapticStrength { light, balanced, strong }

enum HapticCue {
  tap(HapticGroup.navigation),
  soft(HapticGroup.navigation),
  selection(HapticGroup.selection),
  medium(HapticGroup.selection),
  heavy(HapticGroup.selection),
  favorite(HapticGroup.selection),
  success(HapticGroup.success),
  cart(HapticGroup.success),
  reveal(HapticGroup.success),
  order(HapticGroup.success),
  warning(HapticGroup.alerts),
  error(HapticGroup.alerts);

  const HapticCue(this.group);
  final HapticGroup group;
  bool get result =>
      group == HapticGroup.success || group == HapticGroup.alerts;
}

class AppHaptics {
  AppHaptics._();
  static const _channel = MethodChannel('fashion/haptics');
  static const _key = 'interaction_haptics.v1';
  static final revision = ValueNotifier(0);
  static bool _enabled = true;
  static bool get enabled => _enabled;
  static HapticStrength _strength = HapticStrength.balanced;
  static HapticStrength get strength => _strength;
  static final _muted = <HapticGroup>{};
  static bool active(HapticGroup group) => !_muted.contains(group);
  static SharedPreferences? _prefs;

  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final values = _prefs!.getStringList(_key) ?? const [];
      _enabled = !values.contains('off');
      _strength = HapticStrength.values.firstWhere(
        (s) => values.contains(s.name),
        orElse: () => HapticStrength.balanced,
      );
      _muted
        ..clear()
        ..addAll(HapticGroup.values.where((g) => values.contains(g.name)));
      revision.value++;
    } catch (_) {
      /* Storage unavailable. Keep session preferences. */
    }
  }

  static Future<void> configure({
    bool? enabled,
    HapticStrength? strength,
    HapticGroup? toggle,
  }) async {
    _enabled = enabled ?? _enabled;
    _strength = strength ?? _strength;
    if (toggle != null && !_muted.remove(toggle)) _muted.add(toggle);
    revision.value++;
    try {
      await _prefs?.setStringList(_key, [
        if (!_enabled) 'off',
        _strength.name,
        for (final g in _muted) g.name,
      ]);
    } catch (_) {
      /* Keep this session's preferences. */
    }
  }

  static final _clock = Stopwatch()..start();
  static int _last = -1000;
  static int _quiet = 65;
  static HapticCue? _pending;
  static int _priority = -1;
  static bool _preview = false;

  // Resolve nested callbacks and the global pointer listener together.
  // Muted cues still claim the gesture so a generic tap cannot leak.
  static void play(HapticCue cue, {int? priority, bool preview = false}) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }
    final rank =
        priority ?? (cue.result ? (cue == HapticCue.success ? 4 : 5) : 3);
    if (rank <= _priority) return;
    if (_pending == null) scheduleMicrotask(_flush);
    _pending = cue;
    _priority = rank;
    _preview = preview;
  }

  static void _flush() {
    final cue = _pending;
    final rank = _priority;
    _pending = null;
    _priority = -1;
    if (cue == null ||
        rank == 6 ||
        !_enabled ||
        (!_preview && !active(cue.group))) {
      return;
    }
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final now = _clock.elapsedMilliseconds;
    if (now - _last < _quiet) return;
    _last = now;
    _quiet = cue.result ? 240 : 65;
    unawaited(_deliver(cue, _strength));
  }

  static Future<void> _deliver(HapticCue cue, HapticStrength level) async {
    try {
      if (await _channel.invokeMethod<bool>(cue.name, level.name) == true) {
        return;
      }
    } on MissingPluginException {
      // Flutter feedback is still available without the custom bridge.
    } on PlatformException {
      // Retry only this event through Flutter.
    }
    if (!_enabled) return;
    try {
      if (level == HapticStrength.light ||
          (level != HapticStrength.strong && (cue == HapticCue.selection ||
          cue == HapticCue.soft))) {
        await HapticFeedback.selectionClick();
      } else if (cue.group == HapticGroup.alerts ||
          cue == HapticCue.heavy ||
          level == HapticStrength.strong) {
        await HapticFeedback.heavyImpact();
      } else if (cue == HapticCue.tap) {
        await HapticFeedback.lightImpact();
      } else {
        await HapticFeedback.mediumImpact();
      }
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  static int _lastPreview = -1000;

  static Future<String?> testVibration() async {
    if (!_enabled) return null;
    if (defaultTargetPlatform != TargetPlatform.android) {
      play(HapticCue.medium, preview: true);
      return null;
    }
    silenceTap();
    final now = _clock.elapsedMilliseconds;
    if (now - _lastPreview < 450) return null;
    _lastPreview = _last = now;
    _quiet = 420;
    try {
      final status = await _channel.invokeMethod<Object?>('testVibration', _strength.name);
      if(status is String && status != 'failed') return status;
    } on PlatformException {
      // Fall back once when the native channel cannot dispatch the test.
    } on MissingPluginException {
      // Older host.
    }
    if (_enabled) await _deliver(HapticCue.heavy, _strength);
    return 'failed';
  }

  static Future<bool> openSoundSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openSoundSettings') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static void automatic(bool selection) =>
      play(selection ? HapticCue.selection : HapticCue.tap, priority: 1);
  static void silenceTap() => play(HapticCue.tap, priority: 6);
  static void tap() => play(HapticCue.tap, priority: 2);
  static void selection() => play(HapticCue.selection);
  static void success() => play(HapticCue.success);
  static void error() => play(HapticCue.error);
  static void warning() => play(HapticCue.warning);
  static void medium() => play(HapticCue.medium);
  static void soft() => play(HapticCue.soft);
  static void heavy() => play(HapticCue.heavy);

  static VoidCallback? action(
    VoidCallback? callback, {
    HapticCue cue = HapticCue.tap,
  }) => callback == null
      ? null
      : () {
          play(cue, priority: cue == HapticCue.tap ? 2 : null);
          callback();
        };

  static ValueChanged<T>? change<T>(ValueChanged<T>? callback) =>
      callback == null
      ? null
      : (value) {
          selection();
          callback(value);
        };

  static Future<void> Function() refresh(Future<void> Function() callback) =>
      () async {
        selection();
        await callback();
      };

  @visibleForTesting
  static void resetThrottle() {
    _last = _lastPreview = -1000;
    _pending = null;
    _priority = -1;
  }
}
