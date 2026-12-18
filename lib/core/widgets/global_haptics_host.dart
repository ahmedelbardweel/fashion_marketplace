import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../utils/app_haptics.dart';

enum _HapticHitKind { none, tap, selection }

/// Fallback for interactive controls without explicit feedback.
class GlobalHapticsHost extends StatefulWidget {
  const GlobalHapticsHost({super.key, required this.child});

  final Widget child;

  @override
  State<GlobalHapticsHost> createState() => _GlobalHapticsHostState();
}

class _GlobalHapticsHostState extends State<GlobalHapticsHost> {
  static const Duration _maxTapDuration = Duration(milliseconds: 550);

  final GlobalKey _listenerKey = GlobalKey();
  int? _activePointer;
  Offset _downPosition = Offset.zero;
  Duration _downTime = Duration.zero;
  bool _isTapCandidate = false;
  _HapticHitKind _hitKind = _HapticHitKind.none;

  void _reset() {
    _activePointer = null;
    _isTapCandidate = false;
    _hitKind = _HapticHitKind.none;
  }

  _HapticHitKind _classifyHit(PointerDownEvent event) {
    final screenSize = MediaQuery.sizeOf(context);
    final ownRender = _listenerKey.currentContext?.findRenderObject();
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, event.position, event.viewId);

    var customTap = false;
    var insideViewport = false;
    for (final entry in result.path) {
      final target = entry.target;
      if (identical(target, ownRender)) break;

      if (target is RenderEditable) {
        return _HapticHitKind.none;
      }

      if (target is RenderSemanticsAnnotations) {
        final props = target.properties;
        if (props.enabled == false) {
          return _HapticHitKind.none;
        }
        if (props.textField == true) return _HapticHitKind.none;
        if (props.toggled != null ||
            props.checked != null ||
            props.selected != null ||
            props.slider == true) {
          return _HapticHitKind.selection;
        }
        if (props.button == true || props.onTap != null || props.link == true) {
          return _HapticHitKind.tap;
        }
      }

      if (target is RenderAbstractViewport || target is RenderSliver) {
        insideViewport = true;
      }
      // ExcludeSemantics and custom pointer widgets may expose no tap action.
      // Keep scanning for disabled controls and text fields before accepting.
      if (!insideViewport &&
          target is RenderPointerListener &&
          target.onPointerDown != null &&
          target.hasSize &&
          (target.size.width < screenSize.width * .92 ||
              target.size.height < screenSize.height * .55)) {
        customTap = true;
      }
      if (target is RenderSemanticsGestureHandler && target.onTap != null) {
        if (target.hasSize &&
            target.size.width > screenSize.width * .92 &&
            target.size.height > screenSize.height * .55) {
          continue;
        }
        return _HapticHitKind.tap;
      }
    }
    return customTap ? _HapticHitKind.tap : _HapticHitKind.none;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null) {
      // Multi-touch gesture (e.g., pinch zoom) -> never fire tap haptic.
      _isTapCandidate = false;
      return;
    }
    _activePointer = event.pointer;
    _downPosition = event.position;
    _downTime = event.timeStamp;
    _hitKind = _classifyHit(event);
    _isTapCandidate = _hitKind != _HapticHitKind.none;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer || !_isTapCandidate) return;
    if ((event.position - _downPosition).distance > kTouchSlop) {
      _isTapCandidate = false;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    final shouldFire =
        _isTapCandidate &&
        _hitKind != _HapticHitKind.none &&
        (event.timeStamp - _downTime) <= _maxTapDuration;
    final kind = _hitKind;
    _reset();

    if (!shouldFire) return;

    AppHaptics.automatic(kind == _HapticHitKind.selection);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _activePointer) {
      _reset();
    }
  }

  // Only tick after a user drag settles on a different page.
  final _starts = <BuildContext, int>{};
  bool _pages(ScrollNotification n) {
    final m = n.metrics;
    final source = n.context;
    if (m is! PageMetrics || source == null || m.page == null) return false;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _starts[source] = m.page!.round();
    } else if (n is ScrollEndNotification) {
      final start = _starts.remove(source);
      if (start != null && start != m.page!.round() && source.mounted) {
        AppHaptics.soft();
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _pages,
      child: Listener(
        key: _listenerKey,
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerCancel,
        child: widget.child,
      ),
    );
  }
}
