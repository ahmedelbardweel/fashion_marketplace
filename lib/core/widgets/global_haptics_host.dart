import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../utils/app_haptics.dart';

enum _HapticHitKind { none, tap, selection }

/// App-wide zero-interference haptic layer: detects genuine taps on ANY enabled
/// interactive control (buttons, custom GestureDetector icons/cards, text
/// inputs, chips, switches, tabs, tiles, links) and delivers a crisp tactile
/// pulse if the widget didn't already trigger its own specialized haptic.
///
/// Never vibrates on blank space, disabled buttons, or scrolling/swiping.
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

    var passedViewport = false;
    for (final entry in result.path) {
      final target = entry.target;
      if (identical(target, ownRender)) break;

      if (target is RenderEditable) {
        return _HapticHitKind.selection;
      }

      if (target is RenderSemanticsAnnotations) {
        final props = target.properties;
        if (props.enabled == false) {
          return _HapticHitKind.none;
        }
        if (props.textField == true ||
            props.toggled != null ||
            props.checked != null ||
            props.selected != null ||
            props.slider == true) {
          return _HapticHitKind.selection;
        }
        if (props.button == true ||
            props.onTap != null ||
            props.link == true) {
          return _HapticHitKind.tap;
        }
      }

      if (target is RenderAbstractViewport || target is RenderSliver) {
        passedViewport = true;
      }

      // Catch custom GestureDetector icons, cards, chips, swatches, and pills
      // that don't emit a RenderSemanticsAnnotations node when screen readers
      // are off — while ignoring Scrollable and full-screen dismiss listeners.
      if (!passedViewport &&
          target is RenderPointerListener &&
          target.onPointerDown != null) {
        final isFullScreenBackdrop =
            target.hasSize &&
            target.size.width > screenSize.width * 0.92 &&
            target.size.height > screenSize.height * 0.55;
        if (!isFullScreenBackdrop) {
          return _HapticHitKind.tap;
        }
      }
    }
    return _HapticHitKind.none;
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

    // Defer by a single microtask so any explicit AppHaptics call inside the
    // widget's own onTap/onPressed runs first and takes priority via throttle.
    scheduleMicrotask(() {
      if (kind == _HapticHitKind.selection) {
        AppHaptics.selection();
      } else {
        AppHaptics.tap();
      }
    });
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _activePointer) {
      _reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      key: _listenerKey,
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}
