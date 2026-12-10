import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Premium native system haptics across iOS (pre-warmed UIImpactFeedbackGenerator
/// `.rigid`/`.light` + UINotificationFeedbackGenerator via `fashion/haptics`)
/// and Android (VibrationEffect predefined click/tick/double-click/heavy-click
/// via `fashion/haptics`), with automatic Flutter `HapticFeedback` fallback.
class AppHaptics {
  AppHaptics._();

  static const MethodChannel _nativeChannel = MethodChannel('fashion/haptics');

  static final _clock = Stopwatch()..start();
  static int _lastTap = -1000;
  static int _lastResult = -1000;
  static bool? _nativeChannelSupported;

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static void _emit(
    String nativeName,
    Future<void> Function() fallback, {
    bool result = false,
  }) {
    if (!_supported) return;
    final now = _clock.elapsedMilliseconds;
    if (now - (result ? _lastResult : _lastTap) < (result ? 220 : 60)) return;
    if (result) {
      _lastResult = now;
      // Prevent a trailing global tap microtask from overriding a result haptic.
      _lastTap = now;
    } else {
      _lastTap = now;
    }
    unawaited(_tryEffect(nativeName, fallback));
  }

  static Future<void> _tryEffect(
    String nativeName,
    Future<void> Function() fallback,
  ) async {
    if (_nativeChannelSupported == true) {
      unawaited(
        _nativeChannel
            .invokeMethod<bool>(nativeName)
            .catchError((Object _) => false),
      );
      return;
    }

    if (_nativeChannelSupported == null) {
      unawaited(
        _nativeChannel
            .invokeMethod<bool>(nativeName)
            .then((handled) {
              _nativeChannelSupported = handled == true;
            })
            .catchError((Object _) {
              _nativeChannelSupported = false;
            }),
      );
    }

    try {
      await fallback();
    } on PlatformException {
      /* Unsupported device/engine. */
    } on MissingPluginException {
      /* Desktop tests and unavailable native host. */
    }
  }

  /// Crisp tactile click for buttons, cards, and navigation taps.
  static void tap() => _emit('tap', HapticFeedback.lightImpact);

  /// Delicate tick for switches, chips, filters, tabs, and text inputs.
  static void selection() => _emit('selection', HapticFeedback.selectionClick);

  /// Rich confirmation pulse for saves, cart adds, and completed actions.
  static void success() =>
      _emit('success', HapticFeedback.mediumImpact, result: true);

  /// Firm feedback pulse for errors, validation issues, or destructive actions.
  static void error() =>
      _emit('error', HapticFeedback.heavyImpact, result: true);

  static VoidCallback? action(VoidCallback? callback) => callback == null
      ? null
      : () {
          tap();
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
    _lastTap = -1000;
    _lastResult = -1000;
    _nativeChannelSupported = null;
  }
}
