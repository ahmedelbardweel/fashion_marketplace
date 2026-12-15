import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../performance/app_performance_profile.dart';
import '../theme/app_design.dart';

/// App-wide card. Every visual value comes from [CardDesign].
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.borderColor,
    this.backgroundColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(CardDesign.radius);
    final isLowEnd = AppPerformanceProfile.instance.isLowEnd;
    final decoration = BoxDecoration(
      color: backgroundColor ?? CardDesign.background,
      borderRadius: radius,
      boxShadow: isLowEnd ? null : CardDesign.shadow,
      border: Border.all(
        color: borderColor ?? CardDesign.border,
        width: CardDesign.borderWidth,
      ),
    );
    final pad = padding ?? CardDesign.padding;

    if (onTap == null) {
      return RepaintBoundary(
        child: Container(
          width: double.infinity,
          padding: pad,
          decoration: decoration,
          child: Material(type: MaterialType.transparency, child: child),
        ),
      );
    }

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: decoration,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: AppHaptics.action(onTap),
            borderRadius: radius,
            child: SizedBox(
              width: double.infinity,
              child: Padding(padding: pad, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
