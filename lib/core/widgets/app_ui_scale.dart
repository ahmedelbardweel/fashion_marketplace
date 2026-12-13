import 'package:flutter/material.dart';

/// Broadcasts the app's global UI zoom-out scale factor so opt-out chrome
/// (like the floating bottom navigation bar) can counter-scale back to 1.0x.
class AppUiScaleScope extends InheritedWidget {
  const AppUiScaleScope({
    super.key,
    required this.scale,
    required super.child,
  });

  /// Global zoom-out factor applied across all screens (0.88 = 12% zoom out).
  static const double defaultScale = 0.88;

  final double scale;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppUiScaleScope>()?.scale ??
      1.0;

  @override
  bool updateShouldNotify(AppUiScaleScope oldWidget) =>
      oldWidget.scale != scale;
}

/// Applies a uniform, pixel-accurate viewport zoom-out across the entire app
/// while preserving exact physical SafeArea insets, keyboard viewInsets, and
/// touch hit-testing.
class AppUiScaleHost extends StatelessWidget {
  const AppUiScaleHost({
    super.key,
    this.scale = AppUiScaleScope.defaultScale,
    required this.child,
  });

  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if ((scale - 1.0).abs() < 0.001) {
      return AppUiScaleScope(scale: 1.0, child: child);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final realW = constraints.maxWidth;
        final realH = constraints.maxHeight;
        if (!realW.isFinite || !realH.isFinite || realW <= 0 || realH <= 0) {
          return AppUiScaleScope(scale: 1.0, child: child);
        }

        final virtualW = realW / scale;
        final virtualH = realH / scale;
        final mq = MediaQuery.of(context);

        return AppUiScaleScope(
          scale: scale,
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: virtualW,
              height: virtualH,
              child: MediaQuery(
                data: mq.copyWith(
                  size: Size(virtualW, virtualH),
                  devicePixelRatio: mq.devicePixelRatio * scale,
                  padding: mq.padding / scale,
                  viewPadding: mq.viewPadding / scale,
                  viewInsets: mq.viewInsets / scale,
                  systemGestureInsets: mq.systemGestureInsets / scale,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Counter-scales its [child] back to 1.0x native physical size inside an
/// [AppUiScaleHost], keeping edge-to-edge width and exact physical SafeArea.
class AppUiUnscaledBox extends StatelessWidget {
  const AppUiUnscaledBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scale = AppUiScaleScope.of(context);
    if ((scale - 1.0).abs() < 0.001) {
      return child;
    }

    final mq = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final virtualW = constraints.maxWidth;
        if (!virtualW.isFinite || virtualW <= 0) {
          return child;
        }
        final physicalW = virtualW * scale;
        return FittedBox(
          fit: BoxFit.fitWidth,
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: physicalW,
            child: MediaQuery(
              data: mq.copyWith(
                size: Size(mq.size.width * scale, mq.size.height * scale),
                devicePixelRatio: mq.devicePixelRatio / scale,
                padding: mq.padding * scale,
                viewPadding: mq.viewPadding * scale,
                viewInsets: mq.viewInsets * scale,
                systemGestureInsets: mq.systemGestureInsets * scale,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
