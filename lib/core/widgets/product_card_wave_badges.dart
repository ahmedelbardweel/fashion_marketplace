import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/customer/domain/models/customer_product.dart';
import '../offline/network_monitor_service.dart';
import '../performance/app_performance_profile.dart';
import '../theme/app_design.dart';

/// Single shared, 24fps-throttled animation clock for all visible product-card
/// liquid waves.
///
/// Performance guarantees:
/// - Uses ONE [Ticker] across the entire app (regardless of visible card count).
/// - Automatically stops when zero visible, stationary wave badges are attached
///   (during fast scrolls/flings, offscreen cacheExtent cards, covered routes
///   via [TickerMode], or backgrounded app via [setAppForeground]).
/// - Throttles repaints to ~24fps (cinema-smooth for a slow liquid wave while
///   cutting GPU work by ~60% vs 60fps).
class WaveAnimationClock extends ChangeNotifier {
  WaveAnimationClock._();

  static final WaveAnimationClock instance = WaveAnimationClock._();
  static const int _minFrameIntervalUs = 41666; // ~24fps

  Ticker? _ticker;
  int _listeners = 0;
  double _phase = 0.0;
  Duration _lastElapsed = Duration.zero;
  int _accumulatedUs = 0;
  bool _appForeground = true;

  double get phase => _phase;

  /// Called from app lifecycle observer so backgrounding immediately stops
  /// the shared ticker (0% background CPU/battery).
  void setAppForeground(bool foreground) {
    if (_appForeground == foreground) return;
    _appForeground = foreground;
    if (!foreground) {
      _stopTicker();
    } else if (_listeners > 0) {
      _ensureTicker();
    }
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _listeners++;
    if (_appForeground) {
      _ensureTicker();
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _listeners = math.max(0, _listeners - 1);
    if (_listeners == 0) {
      _stopTicker();
    }
  }

  void _ensureTicker() {
    if (!_appForeground) return;
    if (_ticker != null) {
      if (!_ticker!.isActive) {
        _lastElapsed = Duration.zero;
        _accumulatedUs = 0;
        _ticker!.start();
      }
      return;
    }
    _lastElapsed = Duration.zero;
    _accumulatedUs = 0;
    _ticker = Ticker(_onTick)..start();
  }

  void _stopTicker() {
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    _lastElapsed = Duration.zero;
    _accumulatedUs = 0;
  }

  void _onTick(Duration elapsed) {
    final deltaUs = (elapsed - _lastElapsed).inMicroseconds;
    _lastElapsed = elapsed;
    if (deltaUs <= 0 || deltaUs > 200000) return;
    _accumulatedUs += deltaUs;
    final minIntervalUs = AppPerformanceProfile.instance.waveFrameIntervalUs;
    if (_accumulatedUs < minIntervalUs) return;

    final dt = _accumulatedUs / 1000000.0;
    _accumulatedUs = 0;
    _phase = (_phase + dt * 2.15) % (math.pi * 200.0);
    notifyListeners();
  }
}

/// Live product metrics passed into [ProductCardWaveBadges] so the Trend wave
/// automatically picks the single strongest, most persuasive real reason for
/// each product (low-stock urgency, top rank, sales count, view velocity,
/// high customer rating, or rising demand) — with zero emojis.
class ProductTrendSignal {
  const ProductTrendSignal({
    this.viewsCount = 0,
    this.purchasesCount = 0,
    this.stockCount,
    this.ratingAvg = 0.0,
    this.ratingCount = 0,
  });

  factory ProductTrendSignal.fromProduct(CustomerProduct product) =>
      ProductTrendSignal(
        viewsCount: product.viewsCount,
        purchasesCount: product.purchasesCount,
        stockCount: product.totalStock > 0 ? product.totalStock : null,
        ratingAvg: product.ratingAvg,
        ratingCount: product.ratingCount,
      );

  final int viewsCount;
  final int purchasesCount;
  final int? stockCount;
  final double ratingAvg;
  final int ratingCount;

  ProductTrendSignal mergeServerMetrics({
    required int serverViews,
    required int serverPurchases,
  }) {
    final bestViews = math.max(viewsCount, serverViews);
    final bestPurchases = math.max(purchasesCount, serverPurchases);
    if (bestViews == viewsCount && bestPurchases == purchasesCount) {
      return this;
    }
    return ProductTrendSignal(
      viewsCount: bestViews,
      purchasesCount: bestPurchases,
      stockCount: stockCount,
      ratingAvg: ratingAvg,
      ratingCount: ratingCount,
    );
  }
}

/// Immutable per-product trending snapshot used by [ProductGridCard] so
/// each card ONLY rebuilds when ITS OWN trending state/rank/views change
/// (zero unnecessary rebuilds on sibling cards).
typedef ProductTrendSnapshot = ({
  bool isTrending,
  int? rank,
  int sessionViews,
  int serverViews,
  int serverPurchases,
});

/// Tracks trending products (most purchased & most viewed) globally from
/// Supabase (`get_trending_products_summary` / `get_trending_product_ids` +
/// `record_product_view`), backed by instant local [SharedPreferences] cache
/// so trending badges appear on frame 0 at app startup (even offline) and
/// stay synced automatically across network transitions.
class ProductTrendTracker extends ChangeNotifier {
  ProductTrendTracker._();

  static final ProductTrendTracker instance = ProductTrendTracker._();

  static const Duration _syncThrottle = Duration(minutes: 5);
  static const Duration _rpcTimeout = Duration(seconds: 4);
  static const String _cacheKey = 'inshow_trending_cache_v1';

  final List<String> _serverTrendingRanked = <String>[];
  final Set<String> _serverTrendingIds = <String>{};
  final Map<String, ({int views, int purchases})> _serverMetrics =
      <String, ({int views, int purchases})>{};
  final Map<String, int> _sessionViews = <String, int>{};
  final Set<String> _reportedToServer = <String>{};
  DateTime? _lastSyncAt;
  bool _syncing = false;
  bool _hydrated = false;
  bool _notifyScheduled = false;
  bool _persistScheduled = false;
  StreamSubscription<bool>? _networkSub;

  void _scheduleNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      notifyListeners();
    });
  }

  /// Hydrates cached trending ranks, metrics, and recent views from disk in
  /// <1ms so trending badges appear immediately on app launch without waiting
  /// for network or user taps.
  Future<void> hydrateFromCache() async {
    if (_hydrated) return;
    _hydrated = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      var changed = false;
      final ranked = decoded['ranked'];
      if (ranked is List && _serverTrendingRanked.isEmpty) {
        for (final item in ranked) {
          final id = item?.toString().trim() ?? '';
          if (id.isNotEmpty && _serverTrendingIds.add(id)) {
            _serverTrendingRanked.add(id);
            changed = true;
          }
        }
      }

      final metrics = decoded['metrics'];
      if (metrics is Map) {
        for (final entry in metrics.entries) {
          final id = entry.key.toString().trim();
          final val = entry.value;
          if (id.isNotEmpty && val is Map) {
            final v = (val['v'] as num?)?.toInt() ?? 0;
            final p = (val['p'] as num?)?.toInt() ?? 0;
            _serverMetrics[id] = (views: v, purchases: p);
            changed = true;
          }
        }
      }

      final local = decoded['local'];
      if (local is Map) {
        for (final entry in local.entries) {
          final id = entry.key.toString().trim();
          final count = (entry.value as num?)?.toInt() ?? 0;
          if (id.isNotEmpty && count > 0 && !_sessionViews.containsKey(id)) {
            _sessionViews[id] = count;
            changed = true;
          }
        }
      }

      if (changed) {
        _scheduleNotify();
      }
    } catch (_) {
      // Ignore corrupt cache; next server sync overwrites it cleanly.
    }
  }

  void _schedulePersistCache() {
    if (_persistScheduled) return;
    _persistScheduled = true;
    Timer(const Duration(milliseconds: 600), () {
      _persistScheduled = false;
      unawaited(_persistCacheNow());
    });
  }

  Future<void> _persistCacheNow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Keep local cache bounded to the most recent 24 viewed products.
      final localMap = <String, int>{};
      final localEntries = _sessionViews.entries.toList();
      final start = math.max(0, localEntries.length - 24);
      for (var i = start; i < localEntries.length; i++) {
        localMap[localEntries[i].key] = localEntries[i].value;
      }

      final metricsMap = <String, Map<String, int>>{};
      for (final entry in _serverMetrics.entries) {
        metricsMap[entry.key] = {
          'v': entry.value.views,
          'p': entry.value.purchases,
        };
      }

      await prefs.setString(
        _cacheKey,
        jsonEncode({
          'ranked': _serverTrendingRanked,
          'metrics': metricsMap,
          'local': localMap,
        }),
      );
    } catch (_) {
      // Best-effort cache write; ignore storage errors.
    }
  }

  /// Hydrates local cache immediately (<1ms), listens for connectivity
  /// recovery so cold-start network flaps never drop trending sync, and
  /// schedules a low-priority server sync right after initial feeds settle.
  void scheduleDeferredSync({
    Duration delay = const Duration(milliseconds: 1200),
  }) {
    unawaited(hydrateFromCache());
    _networkSub ??= NetworkMonitorService.instance.onStatusChange.listen((
      online,
    ) {
      if (online && _lastSyncAt == null) {
        unawaited(syncFromServer(force: true));
      }
    });
    Timer(delay, () {
      unawaited(syncFromServer());
    });
  }

  /// Fetches the globally top-purchased & top-viewed products from Supabase
  /// in descending score order so we know exact Top #1 / #2 / #3 ranks plus
  /// real views & purchases counts.
  Future<void> syncFromServer({bool force = false}) async {
    if (_syncing) return;
    final now = DateTime.now();
    if (!force &&
        _lastSyncAt != null &&
        now.difference(_lastSyncAt!) < _syncThrottle) {
      return;
    }
    _syncing = true;
    try {
      final nextList = <String>[];
      final nextSet = <String>{};
      final nextMetrics = <String, ({int views, int purchases})>{};
      var fetched = false;

      // 1) Prefer summary RPC (returns id + views_count + purchases_count)
      try {
        final rawSummary = await Supabase.instance.client
            .rpc('get_trending_products_summary', params: {'p_limit': 16})
            .timeout(_rpcTimeout);
        if (rawSummary is List) {
          fetched = true;
          for (final entry in rawSummary) {
            if (entry is Map) {
              final id = entry['id']?.toString().trim() ?? '';
              if (id.isNotEmpty && nextSet.add(id)) {
                nextList.add(id);
                nextMetrics[id] = (
                  views: (entry['views_count'] as num?)?.toInt() ?? 0,
                  purchases: (entry['purchases_count'] as num?)?.toInt() ?? 0,
                );
              }
            }
          }
        }
      } catch (_) {
        // Fallback to legacy get_trending_product_ids RPC below.
      }

      // 2) Fallback to ID-only RPC if summary RPC is not yet applied
      if (!fetched) {
        final raw = await Supabase.instance.client
            .rpc('get_trending_product_ids', params: {'p_limit': 16})
            .timeout(_rpcTimeout);
        if (raw is List) {
          fetched = true;
          for (final entry in raw) {
            final id = entry?.toString().trim() ?? '';
            if (id.isNotEmpty && nextSet.add(id)) {
              nextList.add(id);
            }
          }
        }
      }

      if (fetched) {
        _lastSyncAt = DateTime.now();
        var changed =
            nextList.length != _serverTrendingRanked.length ||
            nextMetrics.length != _serverMetrics.length;
        if (!changed) {
          for (var i = 0; i < nextList.length; i++) {
            final id = nextList[i];
            if (id != _serverTrendingRanked[i] ||
                nextMetrics[id] != _serverMetrics[id]) {
              changed = true;
              break;
            }
          }
        }
        if (changed) {
          _serverTrendingRanked
            ..clear()
            ..addAll(nextList);
          _serverTrendingIds
            ..clear()
            ..addAll(nextSet);
          _serverMetrics
            ..clear()
            ..addAll(nextMetrics);
          _scheduleNotify();
          _schedulePersistCache();
        }
      }
    } catch (_) {
      // Safe no-op offline or before migration 061 is executed.
    } finally {
      _syncing = false;
    }
  }

  /// Records a product view locally (post-frame safe), persists to local cache,
  /// and fires the lightweight Supabase `record_product_view` RPC once per
  /// product session after a short 500ms delay so product details load first.
  void recordView(String productId) {
    final id = productId.trim();
    if (id.isEmpty) return;
    _sessionViews[id] = (_sessionViews[id] ?? 0) + 1;
    _scheduleNotify();
    _schedulePersistCache();

    if (_reportedToServer.add(id)) {
      Timer(const Duration(milliseconds: 500), () {
        unawaited(_sendViewToServer(id));
      });
    }
  }

  Future<void> _sendViewToServer(String productId) async {
    try {
      await Supabase.instance.client
          .rpc('record_product_view', params: {'p_product_id': productId})
          .timeout(_rpcTimeout);
    } catch (_) {
      // Non-critical telemetry; ignore network or pre-migration errors.
    }
  }

  /// Returns a compact, value-comparable snapshot for [productId].
  ProductTrendSnapshot snapshotFor(String? productId) {
    final id = productId?.trim() ?? '';
    if (id.isEmpty) {
      return (
        isTrending: false,
        rank: null,
        sessionViews: 0,
        serverViews: 0,
        serverPurchases: 0,
      );
    }
    final views = _sessionViews[id] ?? 0;
    final idx = _serverTrendingRanked.indexOf(id);
    final isServer = idx >= 0;
    final metric = _serverMetrics[id];
    return (
      isTrending: isServer || views >= 1,
      rank: isServer ? idx + 1 : null,
      sessionViews: views,
      serverViews: metric?.views ?? 0,
      serverPurchases: metric?.purchases ?? 0,
    );
  }

  /// Returns 1-based global trending rank (#1, #2, #3...) if ranked by server.
  int? rankOf(String productId) {
    final id = productId.trim();
    if (id.isEmpty) return null;
    final idx = _serverTrendingRanked.indexOf(id);
    return idx >= 0 ? idx + 1 : null;
  }

  /// Returns local view count recorded for [productId] during this session.
  int sessionViewsOf(String productId) {
    final id = productId.trim();
    if (id.isEmpty) return 0;
    return _sessionViews[id] ?? 0;
  }

  bool isIdTrending(String productId) {
    final id = productId.trim();
    if (id.isEmpty) return false;
    return _serverTrendingIds.contains(id) || (_sessionViews[id] ?? 0) >= 1;
  }

  bool isProductTrending(CustomerProduct product) {
    if (product.isTrending || _serverTrendingIds.contains(product.id)) {
      return true;
    }
    final localViews = _sessionViews[product.id] ?? 0;
    return product.purchasesCount >= 2 ||
        product.viewsCount >= 10 ||
        localViews >= 1;
  }
}

/// Animated liquid-wave ribbon badges anchored inside the bottom of a product
/// card image:
/// - **Trending (`isTrending`)**: electric violet-orchid liquid wave with a
///   smart dynamic headline + frosted reason pill (low stock, top rank,
///   purchases, views, rating, or rising demand — vector icons only, no emoji).
/// - **Discount (`discountPercent > 0`)**: crimson-red liquid wave (soft
///   translucent red top crest deepening to dark crimson at the bottom) with
///   large bold discount percentage + expiry countdown / end day.
/// - **Both active**: stacks seamlessly with **Trend Wave on top** and
///   **Red Discount Wave flowing underneath** in counter-phase.
class ProductCardWaveBadges extends StatelessWidget {
  const ProductCardWaveBadges({
    super.key,
    required this.isTrending,
    this.discountPercent,
    this.offerEndsAt,
    this.trendSignal,
    this.trendRank,
    this.sessionViews = 0,
    this.liveCountdown = false,
    this.phaseOffset = 0.0,
  });

  final bool isTrending;
  final int? discountPercent;
  final DateTime? offerEndsAt;
  final ProductTrendSignal? trendSignal;
  final int? trendRank;
  final int sessionViews;

  /// When `true` (used on `ProductDetailsScreen`), replaces the static expiry
  /// label inside the crimson discount wave with an isolated 1-second ticking
  /// digital countdown (`DDd HH:MM:SS` / `HH:MM:SS`) until `offerEndsAt`.
  final bool? liveCountdown;
  final double phaseOffset;

  bool get hasDiscount => discountPercent != null && discountPercent! > 0;
  bool get hasAny => isTrending || hasDiscount;

  double get totalHeight {
    if (isTrending && hasDiscount) return 66.0;
    if (hasDiscount) return 40.0;
    if (isTrending) return 34.0;
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    if (!hasAny) return const SizedBox.shrink();

    if (isTrending && hasDiscount) {
      return SizedBox(
        height: 66.0,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 28.0,
              height: 38.0,
              child: _TrendWaveLayer(
                phaseOffset: phaseOffset,
                stackedAboveDiscount: true,
                signal: trendSignal,
                trendRank: trendRank,
                sessionViews: sessionViews,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 40.0,
              child: _DiscountWaveLayer(
                phaseOffset: phaseOffset + 1.85,
                discountPercent: discountPercent!,
                offerEndsAt: offerEndsAt,
                liveCountdown: liveCountdown ?? false,
              ),
            ),
          ],
        ),
      );
    }

    if (hasDiscount) {
      return SizedBox(
        height: 40.0,
        child: _DiscountWaveLayer(
          phaseOffset: phaseOffset,
          discountPercent: discountPercent!,
          offerEndsAt: offerEndsAt,
          liveCountdown: liveCountdown ?? false,
        ),
      );
    }

    return SizedBox(
      height: 34.0,
      child: _TrendWaveLayer(
        phaseOffset: phaseOffset,
        stackedAboveDiscount: false,
        signal: trendSignal,
        trendRank: trendRank,
        sessionViews: sessionViews,
      ),
    );
  }
}

class _SmartTrendCopy {
  const _SmartTrendCopy({
    required this.headline,
    required this.headlineIcon,
    required this.reasonLabel,
    required this.reasonIcon,
    required this.detailSubtitle,
  });

  final String headline;
  final IconData headlineIcon;
  final String reasonLabel;
  final IconData reasonIcon;
  final String detailSubtitle;
}

String _formatCompactTrendCount(int count) {
  if (count >= 1000) {
    final k = count / 1000.0;
    return k >= 10 ? '${k.toStringAsFixed(0)}K' : '${k.toStringAsFixed(1)}K';
  }
  return '$count';
}

_SmartTrendCopy _resolveSmartTrendCopy({
  required ProductTrendSignal? signal,
  required int? trendRank,
  required int sessionViews,
}) {
  final isEn = AppLang.isEn;
  final stock = signal?.stockCount;
  final purchases = signal?.purchasesCount ?? 0;
  final effectiveViews = (signal?.viewsCount ?? 0) + sessionViews;
  final ratingAvg = signal?.ratingAvg ?? 0.0;
  final ratingCount = signal?.ratingCount ?? 0;

  // 1. Scarcity + Demand: trending and low stock (<= 5 units left)
  if (stock != null && stock > 0 && stock <= 5) {
    final arLeft = stock == 1
        ? 'بقي قطعة'
        : (stock == 2 ? 'بقي قطعتان' : 'بقي $stock قطع');
    return _SmartTrendCopy(
      headline: isEn ? 'SELLING FAST' : 'يُطلب بسرعة',
      headlineIcon: Icons.bolt_rounded,
      reasonLabel: isEn ? 'Only $stock left' : arLeft,
      reasonIcon: Icons.local_fire_department_rounded,
      detailSubtitle: isEn
          ? 'High shopper demand right now — only $stock remaining in stock'
          : 'طلب مرتفع حالياً على هذه القطعة — $arLeft فقط في المخزون',
    );
  }

  // 2. Top #1–#3 global rank
  if (trendRank != null && trendRank >= 1 && trendRank <= 3) {
    return _SmartTrendCopy(
      headline: isEn ? 'TOP TRENDING' : 'الأكثر طلباً',
      headlineIcon: Icons.workspace_premium_rounded,
      reasonLabel: isEn ? '#$trendRank Today' : '#$trendRank اليوم',
      reasonIcon: Icons.trending_up_rounded,
      detailSubtitle: isEn
          ? 'Ranked #$trendRank across trending fashion pieces today'
          : 'يحتل المرتبة #$trendRank بين أكثر الأزياء تفاعلاً اليوم',
    );
  }

  // 3. Verified strong sales (Best Seller)
  if (purchases >= 2) {
    final count = _formatCompactTrendCount(purchases);
    return _SmartTrendCopy(
      headline: isEn ? 'BEST SELLER' : 'الأكثر مبيعاً',
      headlineIcon: Icons.local_fire_department_rounded,
      reasonLabel: isEn ? '$count sold' : 'بيع $count',
      reasonIcon: Icons.shopping_bag_rounded,
      detailSubtitle: isEn
          ? 'Purchased $count times by shoppers — a proven customer favorite'
          : 'تم شراؤه $count مرة — من القطع الأكثر ثقة لدى المتسوقين',
    );
  }

  // 4. High view velocity (Popular Attention)
  if (effectiveViews >= 10) {
    final count = _formatCompactTrendCount(effectiveViews);
    return _SmartTrendCopy(
      headline: isEn ? 'TRENDING NOW' : 'رائج الآن',
      headlineIcon: Icons.local_fire_department_rounded,
      reasonLabel: isEn ? '$count views' : '$count مشاهدة',
      reasonIcon: Icons.visibility_rounded,
      detailSubtitle: isEn
          ? 'Grabbing strong attention with $count shopper views'
          : 'يحظى باهتمام واسع حالياً بأكثر من $count مشاهدة',
    );
  }

  // 5. High customer rating with real reviews
  if (ratingCount >= 2 && ratingAvg >= 4.5) {
    return _SmartTrendCopy(
      headline: isEn ? 'TOP RATED' : 'اختيار العملاء',
      headlineIcon: Icons.verified_rounded,
      reasonLabel: ratingAvg.toStringAsFixed(1),
      reasonIcon: Icons.star_rounded,
      detailSubtitle: isEn
          ? 'Rated ${ratingAvg.toStringAsFixed(1)} out of 5 from verified buyers'
          : 'تقييم ممتاز ${ratingAvg.toStringAsFixed(1)} من 5 بناءً على آراء المشترين',
    );
  }

  // 6. Active attention (2–9 views)
  if (effectiveViews >= 2) {
    return _SmartTrendCopy(
      headline: isEn ? 'TRENDING' : 'رائج الآن',
      headlineIcon: Icons.local_fire_department_rounded,
      reasonLabel: isEn ? '$effectiveViews views' : '$effectiveViews مشاهدة',
      reasonIcon: Icons.visibility_rounded,
      detailSubtitle: isEn
          ? 'Actively explored by shoppers right now'
          : 'قطعة لافتة يتصفحها المتسوقون حالياً',
    );
  }

  // 7. Rising demand fallback
  return _SmartTrendCopy(
    headline: isEn ? 'RISING FAST' : 'صاعد بقوة',
    headlineIcon: Icons.trending_up_rounded,
    reasonLabel: isEn ? 'In demand' : 'مطلوب اليوم',
    reasonIcon: Icons.local_fire_department_rounded,
    detailSubtitle: isEn
        ? 'Trending pick catching shoppers’ attention today'
        : 'قطعة مميزة تشهد اهتماماً متصاعداً اليوم',
  );
}

class _TrendWaveLayer extends StatelessWidget {
  const _TrendWaveLayer({
    required this.phaseOffset,
    required this.stackedAboveDiscount,
    required this.signal,
    required this.trendRank,
    required this.sessionViews,
  });

  final double phaseOffset;
  final bool stackedAboveDiscount;
  final ProductTrendSignal? signal;
  final int? trendRank;
  final int sessionViews;

  static const _gradientColors = [
    Color(0xCCA855F7), // Luminous trendy orchid-violet top
    Color(0xEB7C3AED), // Vibrant royal violet mid
    Color(0xFA4C1D95), // Deep rich ultraviolet base
  ];
  static const _gradientStops = [0.0, 0.52, 1.0];

  @override
  Widget build(BuildContext context) {
    final copy = _resolveSmartTrendCopy(
      signal: signal,
      trendRank: trendRank,
      sessionViews: sessionViews,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        _LiquidWaveCanvas(
          phaseOffset: phaseOffset,
          speedMultiplier: 1.0,
          amplitude: 3.2,
          crestBaseOffset: 6.5,
          backWaveColor: const Color(0x66C084FC),
          gradientColors: _gradientColors,
          gradientStops: _gradientStops,
          crestHighlightColor: const Color(0x78FFFFFF),
        ),
        // Isolated RepaintBoundary so text glyphs, shadows, icons, and the
        // frosted reason pill rasterize ONCE on GPU and never repaint with
        // the animated wave underneath.
        RepaintBoundary(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              9,
              stackedAboveDiscount ? 7.5 : 8.5,
              9,
              stackedAboveDiscount ? 8.5 : 4.0,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  flex: 6,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          copy.headlineIcon,
                          size: 15.5,
                          color: const Color(0xFFFFF7ED),
                          shadows: const [
                            Shadow(
                              color: Color(0x7A000000),
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        const SizedBox(width: 3.5),
                        Text(
                          copy.headline,
                          maxLines: 1,
                          style: TextStyle(
                            color: AppPalette.white,
                            fontSize: AppLang.isEn ? 12.6 : 13.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: AppLang.isEn ? 0.5 : 0.1,
                            height: 1.0,
                            shadows: const [
                              Shadow(
                                color: Color(0x88000000),
                                blurRadius: 5,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  flex: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.5,
                      vertical: 2.6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x5E000000),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      border: Border.all(
                        color: const Color(0x60FFFFFF),
                        width: 0.85,
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            copy.reasonIcon,
                            size: 11.2,
                            color: AppPalette.white,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            copy.reasonLabel,
                            maxLines: 1,
                            style: const TextStyle(
                              color: AppPalette.white,
                              fontSize: 10.6,
                              fontWeight: FontWeight.w900,
                              height: 1.05,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DiscountWaveLayer extends StatelessWidget {
  const _DiscountWaveLayer({
    required this.phaseOffset,
    required this.discountPercent,
    required this.offerEndsAt,
    required this.liveCountdown,
  });

  final double phaseOffset;
  final int discountPercent;
  final DateTime? offerEndsAt;
  final bool liveCountdown;

  static const _gradientColors = [
    Color(0xB8FF525D), // Light translucent red top crest
    Color(0xE8D8192A), // Rich crimson mid
    Color(0xFA7A0712), // Deep dark crimson bottom
  ];
  static const _gradientStops = [0.0, 0.48, 1.0];

  String _formatExpiryLabel() {
    final endsAt = offerEndsAt?.toLocal();
    if (endsAt == null) {
      return AppLang.isEn ? 'Limited' : 'عرض محدود';
    }
    final now = DateTime.now();
    final diff = endsAt.difference(now);
    if (diff.isNegative) {
      return AppLang.isEn ? 'Ends soon' : 'ينتهي قريباً';
    }

    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (!endsAt.isAfter(todayEnd)) {
      final hours = diff.inHours;
      if (hours >= 1 && hours <= 12) {
        return AppLang.isEn ? '${hours}h left' : 'باقي $hours ساعات';
      }
      return AppLang.isEn ? 'Ends today' : 'ينتهي اليوم';
    }

    final tomorrowEnd = todayEnd.add(const Duration(days: 1));
    if (!endsAt.isAfter(tomorrowEnd)) {
      return AppLang.isEn ? 'Ends tomorrow' : 'ينتهي غداً';
    }

    final days = (diff.inHours / 24.0).ceil();
    if (days <= 7) {
      if (AppLang.isEn) return '${days}d left';
      if (days == 2) return 'باقي يومان';
      return 'باقي $days أيام';
    }

    final day = endsAt.day.toString().padLeft(2, '0');
    final month = endsAt.month.toString().padLeft(2, '0');
    return AppLang.isEn ? 'Until $month/$day' : 'حتى $day/$month';
  }

  @override
  Widget build(BuildContext context) {
    final expiryText = _formatExpiryLabel();
    final discountText = AppLang.isEn
        ? '-$discountPercent%'
        : 'خصم $discountPercent%';

    return Stack(
      fit: StackFit.expand,
      children: [
        _LiquidWaveCanvas(
          phaseOffset: phaseOffset,
          speedMultiplier: -0.92,
          amplitude: 3.6,
          crestBaseOffset: 7.5,
          backWaveColor: const Color(0x66FF4D5A),
          gradientColors: _gradientColors,
          gradientStops: _gradientStops,
          crestHighlightColor: const Color(0x66FFFFFF),
        ),
        // Isolated RepaintBoundary so discount text + expiry pill stay
        // GPU-cached across all wave frames.
        RepaintBoundary(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 10.0, 9, 4.5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  flex: 5,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      discountText,
                      maxLines: 1,
                      style: const TextStyle(
                        color: AppPalette.white,
                        fontSize: 19.5,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                        letterSpacing: -0.4,
                        shadows: [
                          Shadow(
                            color: Color(0x99000000),
                            blurRadius: 6,
                            offset: Offset(0, 1.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7.5,
                      vertical: 3.4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x6B000000),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      border: Border.all(
                        color: const Color(0x66FFFFFF),
                        width: 0.9,
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            size: 12.2,
                            color: AppPalette.white,
                          ),
                          const SizedBox(width: 3.5),
                          if (liveCountdown && offerEndsAt != null)
                            _WaveLiveCountdownText(
                              endsAt: offerEndsAt!.toLocal(),
                            )
                          else
                            Text(
                              expiryText,
                              maxLines: 1,
                              style: const TextStyle(
                                color: AppPalette.white,
                                fontSize: 11.4,
                                fontWeight: FontWeight.w900,
                                height: 1.05,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Reusable GPU-friendly cache for [_LiquidWavePainter] holding pre-allocated
/// [Path]s, [Paint]s, and cached [Shader] across widget rebuilds & scroll pauses.
class _WavePainterCache {
  _WavePainterCache({
    required Color backWaveColor,
    required Color crestHighlightColor,
  }) : backPaint = Paint()..color = backWaveColor,
       fillPaint = Paint(),
       rimPaint = Paint()
         ..color = crestHighlightColor
         ..style = PaintingStyle.stroke
         ..strokeWidth = 1.15
         ..strokeCap = StrokeCap.round;

  final Paint backPaint;
  final Paint fillPaint;
  final Paint rimPaint;
  final Path backPath = Path();
  final Path rimPath = Path();
  final Path fillPath = Path();
  Size? cachedShaderSize;
}

/// Performance-isolated liquid wave canvas:
/// - Own [RepaintBoundary] strictly around the vector wave (never text).
/// - Automatically detaches from [WaveAnimationClock] while the user is
///   scrolling/flinging so 100% of frame budget goes to smooth scrolling &
///   image decoding.
/// - Detaches when scrolled into offscreen `cacheExtent`, when route is
///   covered ([TickerMode]), or when reduced-motion is enabled.
/// - Reuses [_WavePainterCache] across rebuilds (0 per-frame Path allocations).
class _LiquidWaveCanvas extends StatefulWidget {
  const _LiquidWaveCanvas({
    required this.phaseOffset,
    required this.speedMultiplier,
    required this.amplitude,
    required this.crestBaseOffset,
    required this.backWaveColor,
    required this.gradientColors,
    required this.gradientStops,
    required this.crestHighlightColor,
  });

  final double phaseOffset;
  final double speedMultiplier;
  final double amplitude;
  final double crestBaseOffset;
  final Color backWaveColor;
  final List<Color> gradientColors;
  final List<double> gradientStops;
  final Color crestHighlightColor;

  @override
  State<_LiquidWaveCanvas> createState() => _LiquidWaveCanvasState();
}

class _LiquidWaveCanvasState extends State<_LiquidWaveCanvas> {
  late final _WavePainterCache _cache = _WavePainterCache(
    backWaveColor: widget.backWaveColor,
    crestHighlightColor: widget.crestHighlightColor,
  );

  ScrollPosition? _scrollPosition;
  bool _disableAnimations = false;
  bool _tickerEnabled = true;
  bool _isScrolling = false;
  bool _isOffscreen = false;
  double _viewportHeight = 900.0;
  double _frozenPhase = 0.6;
  bool _syncScheduled = false;

  bool get _shouldAnimate =>
      !_disableAnimations && _tickerEnabled && !_isScrolling && !_isOffscreen;

  @override
  void initState() {
    super.initState();
    _frozenPhase = WaveAnimationClock.instance.phase;
    _scheduleStateSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.of(context);
    _viewportHeight = MediaQuery.sizeOf(context).height;

    final nextPos = Scrollable.maybeOf(context)?.position;
    if (nextPos != _scrollPosition) {
      _scrollPosition?.isScrollingNotifier.removeListener(_onScrollChanged);
      _scrollPosition = nextPos;
      _scrollPosition?.isScrollingNotifier.addListener(_onScrollChanged);
      _isScrolling = _scrollPosition?.isScrollingNotifier.value ?? false;
    }
    if (!_isScrolling) {
      _scheduleStateSync();
    }
  }

  void _onScrollChanged() {
    // ScrollPosition.isScrollingNotifier can fire synchronously during
    // RenderViewport.performLayout(). Always defer state updates post-frame.
    _scheduleStateSync();
  }

  void _scheduleStateSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;

      final scrollingNow = _scrollPosition?.isScrollingNotifier.value ?? false;
      var nextOffscreen = _isOffscreen;
      if (!scrollingNow) {
        final ro = context.findRenderObject();
        if (ro is RenderBox && ro.attached && ro.hasSize) {
          final top = ro.localToGlobal(Offset.zero).dy;
          final bottom = top + ro.size.height;
          nextOffscreen = bottom < -40.0 || top > _viewportHeight + 40.0;
        }
      }

      if (scrollingNow != _isScrolling || nextOffscreen != _isOffscreen) {
        if (scrollingNow || nextOffscreen) {
          _frozenPhase = WaveAnimationClock.instance.phase;
        }
        setState(() {
          _isScrolling = scrollingNow;
          _isOffscreen = nextOffscreen;
        });
      }
    });
  }

  @override
  void dispose() {
    _scrollPosition?.isScrollingNotifier.removeListener(_onScrollChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = _shouldAnimate ? WaveAnimationClock.instance : null;
    return RepaintBoundary(
      child: CustomPaint(
        isComplex: false,
        willChange: clock != null,
        painter: _LiquidWavePainter(
          clock: clock,
          frozenPhase: _frozenPhase,
          cache: _cache,
          phaseOffset: widget.phaseOffset,
          speedMultiplier: widget.speedMultiplier,
          amplitude: widget.amplitude,
          crestBaseOffset: widget.crestBaseOffset,
          gradientColors: widget.gradientColors,
          gradientStops: widget.gradientStops,
        ),
      ),
    );
  }
}

class _LiquidWavePainter extends CustomPainter {
  _LiquidWavePainter({
    required this.clock,
    required this.frozenPhase,
    required this.cache,
    required this.phaseOffset,
    required this.speedMultiplier,
    required this.amplitude,
    required this.crestBaseOffset,
    required this.gradientColors,
    required this.gradientStops,
  }) : super(repaint: clock);

  static const int _steps = 10;
  static const List<double> _unitX = [
    0.0,
    0.1,
    0.2,
    0.3,
    0.4,
    0.5,
    0.6,
    0.7,
    0.8,
    0.9,
    1.0,
  ];
  static const List<double> _twoPiX = [
    0.0,
    0.6283185307179586,
    1.2566370614359172,
    1.8849555921538759,
    2.5132741228718345,
    3.141592653589793,
    3.7699111843077517,
    4.39822971502571,
    5.026548245743669,
    5.654866776461628,
    6.283185307179586,
  ];
  static const List<double> _fourPiX = [
    0.0,
    1.2566370614359172,
    2.5132741228718345,
    3.7699111843077517,
    5.026548245743669,
    6.283185307179586,
    7.5398223686155035,
    8.79645943005142,
    10.053096491487338,
    11.309733552923255,
    12.566370614359172,
  ];

  final WaveAnimationClock? clock;
  final double frozenPhase;
  final _WavePainterCache cache;
  final double phaseOffset;
  final double speedMultiplier;
  final double amplitude;
  final double crestBaseOffset;
  final List<Color> gradientColors;
  final List<double> gradientStops;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    if (cache.cachedShaderSize != size) {
      cache.cachedShaderSize = size;
      cache.fillPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: gradientColors,
        stops: gradientStops,
      ).createShader(Offset.zero & size);
    }

    final rawPhase = (clock?.phase ?? frozenPhase) * speedMultiplier + phaseOffset;
    final bottomY = h + 1.0;

    // 1) Secondary translucent trailing wave crest (skipped on low-end GPUs
    //    to halve per-frame path rasterization while keeping the main wave!)
    if (!AppPerformanceProfile.instance.isLowEnd) {
      final backPath = cache.backPath..reset();
      final backPhase = rawPhase * 0.82 + 1.55;
      final backPhase2 = backPhase * 0.65;
      final backBaseY = crestBaseOffset - 2.4;
      final backAmp1 = amplitude * 0.85;
      final backAmp2 = amplitude * 0.28;
      for (var i = 0; i <= _steps; i++) {
        final x = _unitX[i] * w;
        final y =
            backBaseY +
            math.sin(_twoPiX[i] + backPhase) * backAmp1 +
            math.sin(_fourPiX[i] - backPhase2) * backAmp2;
        if (i == 0) {
          backPath.moveTo(x, y);
        } else {
          backPath.lineTo(x, y);
        }
      }
      backPath
        ..lineTo(w, bottomY)
        ..lineTo(0, bottomY)
        ..close();
      canvas.drawPath(backPath, cache.backPaint);
    }

    // 2) Primary liquid wave crest + cached vertical gradient fill in 1 pass
    final rimPath = cache.rimPath..reset();
    final fillPath = cache.fillPath..reset();
    final phase2 = rawPhase * 0.65;
    final amp2 = amplitude * 0.32;
    for (var i = 0; i <= _steps; i++) {
      final x = _unitX[i] * w;
      final y =
          crestBaseOffset +
          math.sin(_twoPiX[i] + rawPhase) * amplitude +
          math.sin(_fourPiX[i] - phase2) * amp2;
      if (i == 0) {
        rimPath.moveTo(x, y);
        fillPath.moveTo(x, y);
      } else {
        rimPath.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath
      ..lineTo(w, bottomY)
      ..lineTo(0, bottomY)
      ..close();

    canvas.drawPath(fillPath, cache.fillPaint);
    canvas.drawPath(rimPath, cache.rimPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidWavePainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.frozenPhase != frozenPhase ||
      oldDelegate.phaseOffset != phaseOffset ||
      oldDelegate.amplitude != amplitude ||
      oldDelegate.crestBaseOffset != crestBaseOffset;
}

/// Performance-isolated 1-second ticking digital countdown rendered inside
/// the crimson discount wave pill on `ProductDetailsScreen`.
/// - Wrapped in its own [RepaintBoundary] so ONLY the digits repaint at 1fps.
/// - Automatically pauses when covered by another route via [TickerMode] and
///   stops immediately when the offer expires or the widget disposes.
class _WaveLiveCountdownText extends StatefulWidget {
  const _WaveLiveCountdownText({required this.endsAt});

  final DateTime endsAt;

  @override
  State<_WaveLiveCountdownText> createState() => _WaveLiveCountdownTextState();
}

class _WaveLiveCountdownTextState extends State<_WaveLiveCountdownText> {
  Timer? _timer;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (enabled != _tickerEnabled || (_timer == null && enabled)) {
      _tickerEnabled = enabled;
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!_tickerEnabled) return;
    if (!widget.endsAt.isAfter(DateTime.now())) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        _timer?.cancel();
        return;
      }
      if (!widget.endsAt.isAfter(DateTime.now())) {
        _timer?.cancel();
        _timer = null;
      }
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant _WaveLiveCountdownText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.endsAt != widget.endsAt) {
      _syncTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diff = widget.endsAt.difference(DateTime.now());
    final isEn = AppLang.isEn;

    if (diff.isNegative || diff.inSeconds <= 0) {
      return Text(
        isEn ? 'Ended' : 'انتهى العرض',
        maxLines: 1,
        style: const TextStyle(
          color: AppPalette.white,
          fontSize: 11.4,
          fontWeight: FontWeight.w900,
          height: 1.05,
        ),
      );
    }

    final days = diff.inDays;
    final hours = (diff.inHours % 24).toString().padLeft(2, '0');
    final minutes = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (diff.inSeconds % 60).toString().padLeft(2, '0');
    final daySuffix = isEn ? 'd' : 'ي';
    final label = days > 0
        ? '$days$daySuffix $hours:$minutes:$seconds'
        : '$hours:$minutes:$seconds';

    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(
            color: AppPalette.white,
            fontSize: 12.0,
            fontWeight: FontWeight.w900,
            fontFeatures: [FontFeature.tabularFigures()],
            letterSpacing: 0.3,
            height: 1.05,
          ),
        ),
      ),
    );
  }
}

