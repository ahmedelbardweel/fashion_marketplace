import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../config/supabase_config.dart';
import '../network/network_guard.dart';
import '../network/tryon_bandwidth_guard.dart';
import '../cache/app_memory_cache.dart';

/// High-level connectivity & backend health state observed by UI shells.
enum NetworkServiceState { online, offline, serverError }

/// Real-time network connectivity monitor with active Supabase reachability probe.
/// Distinguishes between mere Wi-Fi association, offline state, and server (5xx) outages.
class NetworkMonitorService {
  NetworkMonitorService._();

  static final NetworkMonitorService instance = NetworkMonitorService._();

  final Connectivity _connectivity = Connectivity();
  final StreamController<bool> _statusController =
      StreamController<bool>.broadcast();

  /// Lightweight ValueNotifier for UI scaffolds — zero polling, zero rebuilds
  /// unless transitioning between [NetworkServiceState] values.
  final ValueNotifier<NetworkServiceState> stateNotifier =
      ValueNotifier<NetworkServiceState>(NetworkServiceState.online);

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _periodicCheckTimer;

  bool _isOnline = true;
  bool _initialized = false;
  DateTime? _lastVerifiedAt;
  Future<void>? _failureVerification;

  bool get isOnline => _isOnline;
  bool get hasServerError =>
      stateNotifier.value == NetworkServiceState.serverError;

  Stream<bool> get onStatusChange => _statusController.stream;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    await checkNow(force: true);

    _connectivitySub = _connectivity.onConnectivityChanged.listen((results) {
      final hasInterface = results.any((r) => r != ConnectivityResult.none);
      if (!hasInterface) {
        _updateOnlineStatus(false);
      } else {
        unawaited(checkNow(force: true));
      }
    });

    // Low-frequency fallback verification (every 75s) so captive portal /
    // restored ISP routing is detected without spamming Supabase with HEAD
    // probes while normal traffic is already confirming reachability.
    _periodicCheckTimer = Timer.periodic(const Duration(seconds: 75), (_) {
      if (TryonNetworkFocus.instance.isActive) return;
      if (_isOnline &&
          _lastVerifiedAt != null &&
          DateTime.now().difference(_lastVerifiedAt!) <
              const Duration(seconds: 60)) {
        return;
      }
      unawaited(checkNow());
    });
  }

  /// Fast OS-level check for whether any network interface (Wi-Fi / Cellular / Ethernet) is active.
  Future<bool> hasNetworkInterface() async {
    try {
      final results = await _connectivity.checkConnectivity().timeout(
        const Duration(seconds: 2),
      );
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return _isOnline;
    }
  }

  /// Ensures real connectivity before executing an online-only action.
  /// Throws [AppNetworkException.noInternet] if interfaces are OFF, or
  /// [AppNetworkException.unreachable] if interface is UP but Supabase cannot be reached.
  Future<void> ensureConnected({bool forceProbe = false}) async {
    final hasInterface = await hasNetworkInterface();
    if (!hasInterface) {
      _lastVerifiedAt = DateTime.now();
      _updateOnlineStatus(false);
      throw AppNetworkException.noInternet();
    }

    // If recently verified online within the last 10 seconds and not forced, avoid extra latency.
    if (!forceProbe &&
        _isOnline &&
        _lastVerifiedAt != null &&
        DateTime.now().difference(_lastVerifiedAt!) <
            const Duration(seconds: 10)) {
      return;
    }

    final probeState = await _probeSupabaseState();
    _lastVerifiedAt = DateTime.now();
    _applyServiceState(probeState);
    if (probeState == NetworkServiceState.serverError) {
      throw AppNetworkException.serverUnavailable(statusCode: 503);
    }
    if (probeState == NetworkServiceState.offline) {
      throw AppNetworkException.unreachable();
    }
  }

  /// Performs an active check of network interfaces and Supabase REST endpoint reachability.
  Future<bool> checkNow({bool force = false}) async {
    if (!force &&
        _lastVerifiedAt != null &&
        DateTime.now().difference(_lastVerifiedAt!) <
            const Duration(seconds: 10)) {
      return _isOnline && !hasServerError;
    }

    try {
      final hasInterface = await hasNetworkInterface();
      if (!hasInterface) {
        _lastVerifiedAt = DateTime.now();
        _applyServiceState(NetworkServiceState.offline);
        return false;
      }

      final probeState = await _probeSupabaseState();
      _lastVerifiedAt = DateTime.now();
      _applyServiceState(probeState);
      return probeState == NetworkServiceState.online;
    } catch (_) {
      _lastVerifiedAt = DateTime.now();
      _applyServiceState(NetworkServiceState.offline);
      return false;
    }
  }

  /// A slow endpoint is not proof that the whole device is offline. Verify once
  /// in the background; independent reads may still succeed in the meantime.
  void reportNetworkFailure() {
    if (_failureVerification != null) return;
    _failureVerification = checkNow(force: true)
        .then<void>((_) {})
        .whenComplete(() {
          _failureVerification = null;
        });
  }

  /// Marks backend as experiencing a 5xx server outage so shells display the
  /// unified server-error view until a retry or subsequent request succeeds.
  void reportServerError() {
    _lastVerifiedAt = DateTime.now();
    _applyServiceState(NetworkServiceState.serverError);
  }

  /// Marks network and server as healthy immediately when any HTTP <500 succeeds.
  void reportNetworkSuccess() {
    _lastVerifiedAt = DateTime.now();
    _applyServiceState(NetworkServiceState.online);
  }

  Future<NetworkServiceState> _probeSupabaseState() async {
    try {
      final baseUrl = SupabaseConfig.url.trim();
      final anonKey = SupabaseConfig.anonKey.trim();
      if (baseUrl.isEmpty) return NetworkServiceState.offline;

      final uri = Uri.parse('$baseUrl/rest/v1/');
      final response = await http
          .head(uri, headers: {if (anonKey.isNotEmpty) 'apikey': anonKey})
          .timeout(AppTimeouts.connectivityProbe);

      // Any HTTP 1xx-4xx response from Supabase gateway confirms internet + healthy server
      if (response.statusCode > 0 && response.statusCode < 500) {
        return NetworkServiceState.online;
      }
      if (response.statusCode >= 500) {
        return NetworkServiceState.serverError;
      }
      return NetworkServiceState.offline;
    } catch (_) {
      return NetworkServiceState.offline;
    }
  }

  void _applyServiceState(NetworkServiceState next) {
    if (stateNotifier.value != next) {
      stateNotifier.value = next;
    }
    _updateOnlineStatus(next != NetworkServiceState.offline);
  }

  void _updateOnlineStatus(bool nextStatus) {
    if (!nextStatus && stateNotifier.value == NetworkServiceState.online) {
      stateNotifier.value = NetworkServiceState.offline;
    }
    if (_isOnline == nextStatus) return;
    // Offline fallback entries must not mask the reconnect revalidation.
    if (nextStatus) AppMemoryCache.instance.clear();
    _isOnline = nextStatus;
    debugPrint(
      '[NetworkMonitorService] Connectivity changed -> ${nextStatus ? "ONLINE" : "OFFLINE"}',
    );
    if (!_statusController.isClosed) {
      _statusController.add(nextStatus);
    }
  }

  void dispose() {
    _connectivitySub?.cancel();
    _periodicCheckTimer?.cancel();
    stateNotifier.dispose();
  }
}
