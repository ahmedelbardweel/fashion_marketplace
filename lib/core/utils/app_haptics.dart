import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum HapticCue {
  tap,
  soft,
  selection,
  medium,
  heavy,
  favorite,
  success,
  cart,
  reveal,
  order,
  warning,
  error;

  bool get result => switch (this) {
    success || cart || reveal || order || warning || error => true,
    _ => false,
  };
}

class AppHaptics {
  AppHaptics._();
  static const _channel = MethodChannel('fashion/haptics');
  static final _clock = Stopwatch()..start();
  static int _last = -1000;
  static int _lastResult = -1000;
  static HapticCue? _pending;
  static int _priority = -1;

  // Coalesce nested button, pointer and result callbacks before dispatch.
  static void play(HapticCue cue, {int? priority}) {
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
  }

  static void _flush() {
    final cue = _pending;
    final rank = _priority;
    _pending = null;
    _priority = -1;
    if (cue == null || rank == 6) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final now = _clock.elapsedMilliseconds;
    if (now - _last < 55 || (cue.result && now - _lastResult < 240)) return;
    _last = now;
    if (cue.result) _lastResult = now;
    unawaited(_deliver(cue));
  }

  static Future<void> _deliver(HapticCue cue) async {
    try {
      if (await _channel.invokeMethod<bool>(cue.name, 'strong') == true) return;
    } on MissingPluginException {
      // Use Flutter's platform channel when the custom host is unavailable.
    } on PlatformException {
      // Retry only this event through Flutter.
    }
    try {
      await HapticFeedback.heavyImpact();
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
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
    _last = _lastResult = -1000;
    _pending = null;
    _priority = -1;
  }
}
