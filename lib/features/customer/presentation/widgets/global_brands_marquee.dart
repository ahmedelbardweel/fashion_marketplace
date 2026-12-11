import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../core/brands/fashion_brands.dart';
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
  Duration _lastElapsed = Duration.zero;
  bool _userTouching = false;
  bool _disableAnimations = false;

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
  }

  void _onTick(Duration elapsed) {
    final dtMicros = (elapsed - _lastElapsed).inMicroseconds;
    _lastElapsed = elapsed;
    if (_userTouching ||
        _disableAnimations ||
        dtMicros <= 0 ||
        !_scrollController.hasClients) {
      return;
    }
    final dt = (dtMicros / 1000000.0).clamp(0.0, 0.05);
    final nextOffset = _scrollController.offset + (_speedPxPerSec * dt);
    _scrollController.jumpTo(nextOffset);
  }

  @override
  void dispose() {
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
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: [0.0, 0.06, 0.94, 1.0],
                colors: [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: ListView.builder(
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
            ),
          ),
        ),
      ),
    );
  }
}
