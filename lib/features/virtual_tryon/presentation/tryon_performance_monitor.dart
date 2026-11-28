import 'dart:async';

import 'package:flutter/services.dart';

/// Samples OS pressure only while the room is open. No camera frames or
/// continuous CPU polling cross the platform channel.
class TryonPerformanceMonitor {
  TryonPerformanceMonitor({
    required this.onConstrained,
    required this.onCritical,
    Future<Map<Object?, Object?>?> Function()? readBudget,
  }) : _readBudget = readBudget ?? _readNativeBudget;

  static const _channel = MethodChannel('fashion/tryon_performance');
  static Future<Map<Object?, Object?>?> _readNativeBudget() =>
      _channel.invokeMapMethod<Object?, Object?>('budget');

  final void Function() onConstrained;
  final void Function() onCritical;
  final Future<Map<Object?, Object?>?> Function() _readBudget;
  Timer? _timer;
  bool _reading = false;
  int _generation = 0;

  Future<void> start() async {
    stop();
    final gen = _generation;
    await sample();
    if (gen != _generation) return;
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(sample());
    });
  }

  Future<void> sample() async {
    if (_reading) return;
    final gen = _generation;
    _reading = true;
    try {
      final budget = await _readBudget().timeout(const Duration(seconds: 2));
      if (gen != _generation || budget == null) return;
      if (budget['critical'] == true) {
        onCritical();
      } else if (budget['constrained'] == true) {
        onConstrained();
      }
    } on MissingPluginException {
      // Older clients keep the conservative default profile.
    } on PlatformException {
      // Monitoring is optional; camera setup reports its own failures.
    } on TimeoutException {
      // Never block rendering/startup on diagnostics.
    } finally {
      _reading = false;
    }
  }

  void stop() {
    ++_generation;
    _timer?.cancel();
    _timer = null;
  }
}
