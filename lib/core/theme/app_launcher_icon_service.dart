import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_design.dart';

/// Synchronizes the native phone home-screen launcher icon (Android
/// `<activity-alias>` and iOS `setAlternateIconName`) with [AppBrandStyle].
///
/// On Android, icon changes are queued while the user interacts with the app
/// and applied silently when the app transitions to background (`paused`) so
/// launchers that restart the process on alias toggle never interrupt browsing.
class AppLauncherIconService {
  AppLauncherIconService._();

  static final AppLauncherIconService instance = AppLauncherIconService._();
  static const MethodChannel _channel = MethodChannel('fashion/app_icon');

  AppBrandStyle? _pendingStyle;
  AppBrandStyle? _lastAppliedStyle;

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;
  bool get _isIos => !kIsWeb && Platform.isIOS;

  /// Records the desired launcher icon for [style].
  /// Applies immediately on iOS; defers until background on Android.
  void scheduleIcon(AppBrandStyle style) {
    if (kIsWeb) return;
    if (_isIos) {
      unawaited(_applyNative(style));
      return;
    }
    if (_isAndroid) {
      if (_lastAppliedStyle == style) {
        _pendingStyle = null;
        return;
      }
      _pendingStyle = style;
    }
  }

  /// Flushes any pending Android launcher icon switch when the app is paused.
  Future<void> flushPendingIfNeeded() async {
    final target = _pendingStyle;
    if (target == null || !_isAndroid) return;
    _pendingStyle = null;
    await _applyNative(target);
  }

  Future<void> _applyNative(AppBrandStyle style) async {
    if (_lastAppliedStyle == style) return;
    try {
      await _channel.invokeMethod<bool>('setIcon', {'style': style.name});
      _lastAppliedStyle = style;
    } catch (_) {
      // Safe no-op on desktop/tests or unsupported launchers.
    }
  }
}
