import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// Listens to incoming iOS & Android deep links (`inshow://product/<id>`,
/// `https://.../p/<id>`, or `.../functions/v1/product-share?id=<id>`) for both
/// cold-start launches and warm app resumes.
class DeepLinkService {
  DeepLinkService._();

  static final DeepLinkService instance = DeepLinkService._();

  final AppLinks _appLinks = AppLinks();
  final StreamController<String> _productIdController =
      StreamController<String>.broadcast();

  StreamSubscription<Uri>? _uriSub;
  bool _initialized = false;
  String? _pendingProductId;
  String? _lastDeliveredId;
  DateTime _lastDeliveredAt = DateTime.fromMillisecondsSinceEpoch(0);

  Stream<String> get onProductId => _productIdController.stream;

  /// Consumes any product deep link that cold-launched the app.
  String? consumePendingProductId() {
    final id = _pendingProductId;
    _pendingProductId = null;
    return id;
  }

  /// Parses a product ID from any supported Inshow deep link or web share URL.
  /// Returns `null` for non-product links (e.g. Supabase OAuth callbacks).
  static String? extractProductId(Uri uri) {
    final scheme = uri.scheme.toLowerCase();

    // Never touch Supabase OAuth callback redirects.
    if (scheme == 'io.supabase.shopy') return null;

    // 1) Custom URL scheme: inshow://product/<id> or inshow://p/<id>
    if (scheme == 'inshow') {
      final host = uri.host.toLowerCase();
      if (host == 'product' || host == 'products' || host == 'p') {
        if (uri.pathSegments.isNotEmpty) {
          final id = uri.pathSegments.first.trim();
          if (id.isNotEmpty) return id;
        }
        final qId =
            (uri.queryParameters['id'] ?? uri.queryParameters['product_id'])
                ?.trim();
        if (qId != null && qId.isNotEmpty) return qId;
      }
      return null;
    }

    // 2) HTTPS Universal Link / App Link / Supabase Edge Function share URL
    if (scheme == 'https' || scheme == 'http') {
      final segments = uri.pathSegments
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      // e.g. /p/<id>, /product/<id>, /products/<id>, /customer/products/<id>
      for (var i = 0; i < segments.length - 1; i++) {
        final seg = segments[i].toLowerCase();
        if (seg == 'p' || seg == 'product' || seg == 'products') {
          final id = segments[i + 1];
          if (id.isNotEmpty) return id;
        }
      }

      // e.g. /functions/v1/product-share?id=<id>
      if (segments.any((s) => s.toLowerCase() == 'product-share')) {
        final qId =
            (uri.queryParameters['id'] ?? uri.queryParameters['product_id'])
                ?.trim();
        if (qId != null && qId.isNotEmpty) return qId;
      }
    }

    return null;
  }

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    _initialized = true;

    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        _handleIncomingUri(initialUri, isInitial: true);
      }
    } catch (e) {
      debugPrint('[DeepLinkService] Initial link check skipped: $e');
    }

    _uriSub = _appLinks.uriLinkStream.listen(
      (uri) => _handleIncomingUri(uri, isInitial: false),
      onError: (Object err) {
        debugPrint('[DeepLinkService] Stream warning: $err');
      },
    );
  }

  void _handleIncomingUri(Uri uri, {required bool isInitial}) {
    final productId = extractProductId(uri);
    if (productId == null || productId.isEmpty) return;

    final now = DateTime.now();
    if (_lastDeliveredId == productId &&
        now.difference(_lastDeliveredAt).inMilliseconds < 1500) {
      return;
    }
    _lastDeliveredId = productId;
    _lastDeliveredAt = now;

    if (isInitial) {
      _pendingProductId = productId;
    }
    _productIdController.add(productId);
  }

  Future<void> dispose() async {
    await _uriSub?.cancel();
    _uriSub = null;
    _initialized = false;
  }
}
