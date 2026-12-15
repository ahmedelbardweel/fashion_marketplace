import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../core/brands/fashion_brands.dart';
import '../../../../core/performance/app_performance_profile.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/app_haptics.dart';

/// Smooth, minimal, infinite auto-scrolling global fashion brand LOGOS strip.
/// All vector marks are parsed once and cached for 60/120fps offline rendering.
class GlobalBrandsMarquee extends StatefulWidget {
  const GlobalBrandsMarquee({
    super.key,
    required this.onBrandTap,
    this.startIndex = 0,
    this.reverse = false,
  });

  final ValueChanged<String> onBrandTap;
  final int startIndex;
  final bool reverse;

  @override
  State<GlobalBrandsMarquee> createState() => _GlobalBrandsMarqueeState();
}

class _GlobalBrandsMarqueeState extends State<GlobalBrandsMarquee>
    with SingleTickerProviderStateMixin {
  static const double _speedPxPerSec = 34.0;

  late final ScrollController _scrollController;
  late final Ticker _ticker;
  ScrollPosition? _parentScroll;
  Duration _lastElapsed = Duration.zero;
  int _accumulatedUs = 0;
  int _visibilityCounter = 0;
  bool _cachedOnScreen = true;
  bool _userTouching = false;
  bool _parentScrolling = false;
  bool _disableAnimations = false;
  bool _tickerEnabled = true;
  double _viewportHeight = 900.0;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.of(context);
    _viewportHeight = MediaQuery.sizeOf(context).height;

    final nextParent = Scrollable.maybeOf(context)?.position;
    if (nextParent != _parentScroll) {
      _parentScroll?.isScrollingNotifier.removeListener(_onParentScrollChanged);
      _parentScroll = nextParent;
      _parentScroll?.isScrollingNotifier.addListener(_onParentScrollChanged);
      _parentScrolling = _parentScroll?.isScrollingNotifier.value ?? false;
    }
    _syncTickerState();
  }

  void _onParentScrollChanged() {
    _parentScrolling = _parentScroll?.isScrollingNotifier.value ?? false;
    _visibilityCounter = 0;
    _syncTickerState();
  }

  void _syncTickerState() {
    final shouldRun =
        !_disableAnimations && _tickerEnabled && !_parentScrolling;
    if (shouldRun && !_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _accumulatedUs = 0;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  bool _isOnScreen() {
    if (!mounted) return false;
    final renderObj = context.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.attached || !renderObj.hasSize) {
      return false;
    }
    final top = renderObj.localToGlobal(Offset.zero).dy;
    final bottom = top + renderObj.size.height;
    return bottom >= -24.0 && top <= _viewportHeight + 24.0;
  }

  void _onTick(Duration elapsed) {
    final dtMicros = (elapsed - _lastElapsed).inMicroseconds;
    _lastElapsed = elapsed;
    if (_userTouching ||
        _disableAnimations ||
        _parentScrolling ||
        dtMicros <= 0 ||
        dtMicros > 200000 ||
        !_scrollController.hasClients) {
      return;
    }

    _accumulatedUs += dtMicros;
    final targetIntervalUs = AppPerformanceProfile.instance.marqueeFrameIntervalUs;
    if (_accumulatedUs < targetIntervalUs) return;

    // Sample RenderBox viewport visibility periodically instead of every tick.
    if (_visibilityCounter == 0) {
      _cachedOnScreen = _isOnScreen();
    }
    _visibilityCounter = (_visibilityCounter + 1) % 15;
    if (!_cachedOnScreen) {
      _accumulatedUs = 0;
      return;
    }

    final dt = (_accumulatedUs / 1000000.0).clamp(0.0, 0.08);
    _accumulatedUs = 0;
    final nextOffset = _scrollController.offset + (_speedPxPerSec * dt);
    _scrollController.jumpTo(nextOffset);
  }

  @override
  void dispose() {
    _parentScroll?.isScrollingNotifier.removeListener(_onParentScrollChanged);
    _ticker.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logoColor = AppColors.text;
    final dotColor = AppColors.textMuted.withValues(alpha: 0.35);

    return RepaintBoundary(
      child: Material(
        color: AppColors.surfaceAlt,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(color: AppColors.border),
            ),
          ),
          child: Listener(
            onPointerDown: (_) => _userTouching = true,
            onPointerUp: (_) => _userTouching = false,
            onPointerCancel: (_) => _userTouching = false,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ListView.builder(
                  controller: _scrollController,
                  scrollDirection: Axis.horizontal,
                  reverse: widget.reverse,
                  physics: const BouncingScrollPhysics(),
                  itemBuilder: (context, index) {
                    final brand = kMarqueeBrandLogos[
                        (index + widget.startIndex) % kMarqueeBrandLogos.length];
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () {
                            AppHaptics.selection();
                            widget.onBrandTap(brand.searchQuery);
                          },
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            child: BrandLogoMark(
                              brand: brand,
                              color: logoColor,
                            ),
                          ),
                        ),
                        Container(
                          width: 3,
                          height: 3,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                // Zero-saveLayer edge fades (replaces expensive ShaderMask!)
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: 0,
                  width: 24,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            AppColors.surfaceAlt,
                            AppColors.surfaceAlt.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: 24,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerRight,
                          end: Alignment.centerLeft,
                          colors: [
                            AppColors.surfaceAlt,
                            AppColors.surfaceAlt.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
