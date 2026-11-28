import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Keep the platform view at a stable element path, including crossing 1x.
/// The zoom transform never rebuilds or reparents the native camera surface.
class TryonVideoViewport extends StatelessWidget {
  const TryonVideoViewport({
    super.key,
    required this.zoom,
    required this.isPinching,
    required this.child,
  });

  final ValueListenable<double> zoom;
  final bool Function() isPinching;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: zoom,
    child: child,
    builder: (context, value, surface) => ClipRect(
      child: AnimatedScale(
        scale: value <= .65 ? .78 : value.clamp(.78, 2.5),
        duration: isPinching()
            ? Duration.zero
            : const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: surface,
      ),
    ),
  );
}
