import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../features/auth/domain/models/user_role.dart';
import '../theme/app_design.dart';
import 'assistant_controller.dart';

/// Live step-by-step progress indicator for Deep Chat & Quick Talk so the user
/// always sees exactly what the assistant is doing ("Understanding request...",
/// "Searching store catalog...", "Comparing colors & prices...") instead of a
/// blank skeleton bubble.
class AssistantLiveStatusBubble extends StatefulWidget {
  const AssistantLiveStatusBubble({
    super.key,
    required this.state,
    required this.english,
    this.role = UserRole.customer,
    this.onStop,
    this.compact = false,
  });

  final ConversationState state;
  final bool english;
  final UserRole role;
  final VoidCallback? onStop;
  final bool compact;

  @override
  State<AssistantLiveStatusBubble> createState() =>
      _AssistantLiveStatusBubbleState();
}

class _AssistantLiveStatusBubbleState extends State<AssistantLiveStatusBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dotsController;
  Timer? _phaseTimer;
  int _phaseIndex = 0;

  @override
  void initState() {
    super.initState();
    _dotsController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
    _startPhaseProgression();
  }

  @override
  void didUpdateWidget(covariant AssistantLiveStatusBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      if (widget.state == ConversationState.searching && _phaseIndex < 1) {
        setState(() => _phaseIndex = 1);
      } else if (widget.state == ConversationState.loading) {
        setState(() => _phaseIndex = 0);
      }
    }
  }

  void _startPhaseProgression() {
    _phaseTimer?.cancel();
    _phaseIndex = widget.state == ConversationState.searching ? 1 : 0;
    // Smoothly advance narrative stages while waiting on cloud/local inference
    // so the user always sees reassuring, meaningful progress.
    _phaseTimer = Timer.periodic(const Duration(milliseconds: 2200), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (widget.state == ConversationState.loading) return;
      if (_phaseIndex < 3) {
        setState(() => _phaseIndex++);
      } else {
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _phaseTimer?.cancel();
    _dotsController.dispose();
    super.dispose();
  }

  ({IconData icon, String label}) _currentStage() {
    final en = widget.english;
    if (widget.state == ConversationState.loading) {
      return (
        icon: Icons.auto_awesome_rounded,
        label: en ? 'Preparing assistant...' : 'أجهّز المساعد الآن...',
      );
    }

    if (widget.role == UserRole.shop) {
      if (widget.state == ConversationState.searching && _phaseIndex < 2) {
        return (
          icon: Icons.storefront_rounded,
          label: en ? 'Checking your store data...' : 'أراجع بيانات متجرك...',
        );
      }
      return switch (_phaseIndex) {
        0 => (
          icon: Icons.auto_awesome_rounded,
          label: en ? 'Understanding your request...' : 'أفهم طلبك الآن...',
        ),
        1 => (
          icon: Icons.storefront_rounded,
          label: en ? 'Checking your store data...' : 'أراجع بيانات متجرك...',
        ),
        2 => (
          icon: Icons.analytics_outlined,
          label: en ? 'Analyzing numbers & actions...' : 'أجهّز الأرقام والإجراء...',
        ),
        _ => (
          icon: Icons.check_circle_outline_rounded,
          label: en ? 'Preparing your reply...' : 'أجهّز لك الرد الآن...',
        ),
      };
    }

    if (widget.role == UserRole.admin) {
      return switch (_phaseIndex) {
        0 => (
          icon: Icons.auto_awesome_rounded,
          label: en ? 'Understanding your request...' : 'أفهم طلبك الآن...',
        ),
        1 => (
          icon: Icons.search_rounded,
          label: en ? 'Checking platform catalog...' : 'أراجع منتجات المنصة...',
        ),
        _ => (
          icon: Icons.check_circle_outline_rounded,
          label: en ? 'Preparing summary...' : 'أجهّز لك الملخص...',
        ),
      };
    }

    if (widget.state == ConversationState.searching && _phaseIndex < 2) {
      return (
        icon: Icons.search_rounded,
        label: en ? 'Searching store catalog...' : 'أبحث في منتجات المتجر...',
      );
    }
    return switch (_phaseIndex) {
      0 => (
        icon: Icons.auto_awesome_rounded,
        label: en ? 'Understanding your request...' : 'أفهم طلبك الآن...',
      ),
      1 => (
        icon: Icons.search_rounded,
        label: en ? 'Searching store catalog...' : 'أبحث في منتجات المتجر...',
      ),
      2 => (
        icon: Icons.tune_rounded,
        label: en
            ? 'Comparing colors, sizes & prices...'
            : 'أقارن الألوان والمقاسات والأسعار...',
      ),
      _ => (
        icon: Icons.check_circle_outline_rounded,
        label: en
            ? 'Preparing your best matches...'
            : 'أجهّز لك أفضل الخيارات...',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final stage = _currentStage();

    if (widget.compact) {
      return RepaintBoundary(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _WaveDots(controller: _dotsController, size: 5.5),
            const SizedBox(width: 8),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                child: Text(
                  stage.label,
                  key: ValueKey(stage.label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: AppFont.semiBold,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RepaintBoundary(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _WaveDots(controller: _dotsController, size: 5.5),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                stage.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: AppFont.semiBold,
                  color: AppColors.text,
                  height: 1.25,
                ),
              ),
            ),
            if (widget.onStop != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: widget.onStop,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.stop_circle_outlined,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WaveDots extends StatelessWidget {
  const _WaveDots({required this.controller, this.size = 6});

  final AnimationController controller;
  final double size;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final phase = controller.value * 2 * math.pi;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final wave = (math.sin(phase - (i * 0.9)) + 1) / 2;
            final opacity = 0.28 + (wave * 0.72);
            final dy = -2.2 * wave;
            return Padding(
              padding: EdgeInsetsDirectional.only(end: i < 2 ? 4 : 0),
              child: Transform.translate(
                offset: Offset(0, dy),
                child: Opacity(
                  opacity: opacity,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: AppColors.text,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}
