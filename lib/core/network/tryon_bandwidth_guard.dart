import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../notifications/push_notification_service.dart';
import '../offline/offline_image_cache_service.dart';
import '../offline/offline_sync_engine.dart';

/// Bandwidth profile for live Virtual Try-On sessions.
///
/// [dataSaver] is the default so weak/metered networks and mid-range phones
/// request less encoding and upload work. Actual resource use is device-dependent.
enum TryonBandwidthMode {
  dataSaver(maxBitrate: 650000, maxFramerate: 15, connectTimeoutMs: 60000),
  highQuality(maxBitrate: 1200000, maxFramerate: 20, connectTimeoutMs: 45000);

  const TryonBandwidthMode({
    required this.maxBitrate,
    required this.maxFramerate,
    required this.connectTimeoutMs,
  });

  final int maxBitrate;
  final int maxFramerate;
  final int connectTimeoutMs;
}

/// Coordinates exclusive in-app network priority while a live Virtual Try-On
/// WebRTC session is running.
///
/// While active:
/// - Background image prefetching ([OfflineImageCacheService]) pauses.
/// - Periodic connectivity probes ([NetworkMonitorService]) pause.
/// - Background offline DB preloading ([BackgroundPreloaderService]) pauses.
/// - Background outbox sync ([OfflineSyncEngine]) pauses.
/// - Supabase Realtime notification channel pauses temporarily and resumes
///   automatically once the session ends.
class TryonNetworkFocus {
  TryonNetworkFocus._();

  static final TryonNetworkFocus instance = TryonNetworkFocus._();

  int _activeCount = 0;
  bool _pausedRealtime = false;
  String? _realtimeUserId;
  String? _realtimeRole;
  bool _deviceConstrained = false;

  final ValueNotifier<TryonBandwidthMode> bandwidthMode =
      ValueNotifier<TryonBandwidthMode>(TryonBandwidthMode.dataSaver);

  bool get isActive => _activeCount > 0;

  /// Start conservatively. A quick HTTP ping cannot establish sustained
  /// upload capacity, encoder capability, or thermal headroom.
  Future<TryonBandwidthMode> autoDetectBandwidthMode({
    bool resetManualOverride = false,
  }) async {
    if (resetManualOverride && !isActive) {
      _deviceConstrained = false;
      bandwidthMode.value = TryonBandwidthMode.dataSaver;
    }
    return bandwidthMode.value;
  }

  void constrainForDevicePressure() {
    // Latch for this room visit; avoid quality oscillation under pressure.
    _deviceConstrained = true;
    bandwidthMode.value = TryonBandwidthMode.dataSaver;
  }

  void setManualBandwidthMode(TryonBandwidthMode mode) {
    bandwidthMode.value = _deviceConstrained
        ? TryonBandwidthMode.dataSaver
        : mode;
  }

  /// Grants exclusive in-app bandwidth focus to the active Try-On session.
  void acquire({String? userId, String? userRole}) {
    _activeCount++;
    if (_activeCount > 1) return;

    // Temporarily pause Supabase Realtime WebSocket so all upload/download
    // packets go strictly to the live Decart WebRTC stream.
    if (userId != null && userId.isNotEmpty) {
      try {
        final client = Supabase.instance.client;
        _realtimeUserId = userId;
        _realtimeRole = userRole;
        _pausedRealtime = true;
        unawaited(
          PushNotificationService.instance.stopRealtimeListener(client),
        );
      } catch (_) {
        _pausedRealtime = false;
      }
    }
  }

  /// Releases bandwidth focus and smoothly resumes background app services.
  void release() {
    if (_activeCount <= 0) return;
    _activeCount--;
    if (_activeCount > 0) return;

    if (_pausedRealtime && _realtimeUserId != null) {
      final uid = _realtimeUserId!;
      final role = _realtimeRole ?? 'customer';
      _pausedRealtime = false;
      _realtimeUserId = null;
      _realtimeRole = null;
      try {
        final client = Supabase.instance.client;
        PushNotificationService.instance.startRealtimeListener(
          client,
          userId: uid,
          role: role,
          showForegroundBanner: true,
        );
      } catch (_) {}
    }

    // Defer resuming background sync/prefetch slightly so leaving Try-On
    // never drops frames during screen navigation transitions.
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      if (isActive) return;
      OfflineImageCacheService.instance.resumePrefetch();
      unawaited(OfflineSyncEngine.instance.syncPendingActions());
    });
  }
}
