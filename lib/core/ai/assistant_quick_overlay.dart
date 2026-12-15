import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/domain/models/app_user.dart';
import '../../features/auth/domain/models/user_role.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/customer/domain/models/customer_product.dart';
import '../../router/routes.dart';
import '../performance/app_performance_profile.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_skeleton.dart';
import 'assistant_controller.dart';
import 'assistant_reply.dart';
import 'assistant_session.dart';

/// Lightweight floating translucent glass overlay for "Quick Talk" (التحدث السريع).
/// Floats above the Bottom Navigation Bar without blocking the screen behind it.
class AssistantQuickOverlay {
  AssistantQuickOverlay._();

  static OverlayEntry? _entry;
  static final ValueNotifier<bool> isOpen = ValueNotifier<bool>(false);

  static void show(
    BuildContext context, {
    GoRouter? router,
    required void Function(BuildContext overlayContext, GoRouter? router)
    onExpandToDeepChat,
  }) {
    if (_entry != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final effectiveRouter = router ?? GoRouter.maybeOf(context);
    isOpen.value = true;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) => _QuickTalkFloatingCard(
        router: effectiveRouter,
        onClose: dismiss,
        onExpandToDeepChat: () {
          onExpandToDeepChat(overlayContext, effectiveRouter);
          dismiss();
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  static void dismiss() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
    if (isOpen.value) isOpen.value = false;
  }
}

class _QuickTalkFloatingCard extends ConsumerWidget {
  const _QuickTalkFloatingCard({
    required this.router,
    required this.onClose,
    required this.onExpandToDeepChat,
  });

  final GoRouter? router;
  final VoidCallback onClose;
  final VoidCallback onExpandToDeepChat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth.user;
    final bottomInset =
        MediaQuery.paddingOf(context).bottom +
        BottomNavDesign.floatingHeight +
        BottomNavDesign.floatingBottomMargin +
        14;

    if (!auth.isAuthenticated || user == null || !user.isActive) {
      return Positioned(
        left: 14,
        right: 14,
        bottom: bottomInset,
        child: _GlassSurface(
          highlighted: false,
          child: Row(
            children: [
              Icon(AppIcons.voiceAi, color: AppColors.primary, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  AppLang.isEn
                      ? 'Sign in to use the voice assistant.'
                      : 'سجّل الدخول لاستخدام المساعد الصوتي.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onClose,
                icon: Icon(AppIcons.close, size: 20),
              ),
            ],
          ),
        ),
      );
    }

    return Positioned(
      left: 14,
      right: 14,
      bottom: bottomInset,
      child: _QuickTalkBody(
        key: ValueKey('quick:${user.id}:${user.role.value}:${AppLang.isEn}'),
        user: user,
        router: router,
        onClose: onClose,
        onExpandToDeepChat: onExpandToDeepChat,
      ),
    );
  }
}

class _QuickTalkBody extends StatefulWidget {
  const _QuickTalkBody({
    super.key,
    required this.user,
    required this.router,
    required this.onClose,
    required this.onExpandToDeepChat,
  });

  final AppUser user;
  final GoRouter? router;
  final VoidCallback onClose;
  final VoidCallback onExpandToDeepChat;

  @override
  State<_QuickTalkBody> createState() => _QuickTalkBodyState();
}

class _QuickTalkBodyState extends State<_QuickTalkBody>
    with SingleTickerProviderStateMixin {
  late final AssistantController _controller;
  late final AnimationController _enterController;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _enterController = AnimationController(
      vsync: this,
      duration: AppMotion.normal,
    )..forward();
    _fadeAnim = CurvedAnimation(
      parent: _enterController,
      curve: AppMotion.curve,
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.18),
      end: Offset.zero,
    ).animate(_fadeAnim);

    _controller = AssistantSessionManager.instance.acquire(
      user: widget.user,
      english: AppLang.isEn,
      quickMode: true,
    );
    _controller.addListener(_onChanged);
    unawaited(_controller.initialize(autoListen: true));
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    AssistantSessionManager.instance.release(_controller);
    _enterController.dispose();
    super.dispose();
  }

  String _t(String ar, String en) => _controller.label(ar, en);

  void _openProduct(CustomerProduct product) {
    final router = widget.router;
    if (widget.user.role == UserRole.customer && router != null) {
      widget.onClose();
      router.push(AppRoutes.customerProductDetailsPath(product.id));
      return;
    }
    unawaited(_controller.selectProduct(product));
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final isListening = state == ConversationState.listening;
    final isSpeaking = state == ConversationState.speaking;
    final isBusy = _controller.busy;
    final isFailed = state == ConversationState.failed;

    final status = switch (state) {
      ConversationState.loading => _t('جارٍ التجهيز…', 'Preparing…'),
      ConversationState.listening => _t('بسمعك…', 'Listening…'),
      ConversationState.thinking => _t('لحظة…', 'One moment…'),
      ConversationState.searching => _t('ببحث لك…', 'Searching…'),
      ConversationState.speaking => _t('يتحدث…', 'Speaking…'),
      ConversationState.failed => _t('تعذّر التشغيل', 'Failed'),
      ConversationState.ready => _t('اضغط وتحدث…', 'Tap to speak…'),
    };

    final replies = _controller.messages.where((m) => !m.isUser);
    final lastReply = replies.isEmpty ? null : replies.last.text;
    final headlineText = _controller.transcript.isNotEmpty
        ? _controller.transcript
        : _controller.error ?? lastReply ?? status;

    return FadeTransition(
      opacity: _fadeAnim,
      child: SlideTransition(
        position: _slideAnim,
        child: _GlassSurface(
          highlighted: isListening || isSpeaking,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Single ultra-clean compact row: Mic + Text + Mute + Close
              if (_controller.voiceNotice != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    _controller.voiceNotice!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              Row(
                children: [
                  _LightweightMicButton(
                    isListening: isListening,
                    isSpeaking: isSpeaking,
                    isBusy: isBusy,
                    isFailed: isFailed,
                    onTap: isFailed
                        ? () => unawaited(
                            _controller.initialize(autoListen: true),
                          )
                        : isListening
                        ? () => unawaited(_controller.finishListening())
                        : (isSpeaking || isBusy)
                        ? () => unawaited(_controller.interrupt())
                        : () => unawaited(_controller.startListening()),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: isBusy && _controller.partialReply.isEmpty
                        ? const AppSkeleton(
                            enabled: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Bone.text(words: 3),
                                SizedBox(height: 5),
                                Bone.text(words: 2),
                              ],
                            ),
                          )
                        : Text(
                            _controller.partialReply.isEmpty
                                ? headlineText
                                : _controller.partialReply,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.35,
                              fontWeight: _controller.transcript.isNotEmpty
                                  ? AppFont.semiBold
                                  : AppFont.medium,
                              color: _controller.error != null
                                  ? AppColors.error
                                  : AppColors.text,
                            ),
                          ),
                  ),
                  const SizedBox(width: 6),
                  _TinyGlassIcon(
                    tooltip: _t('الصوت', 'Voice'),
                    icon: _controller.voiceEnabled
                        ? Icons.volume_up_outlined
                        : Icons.volume_off_outlined,
                    onTap: () => unawaited(_controller.toggleVoice()),
                  ),
                  const SizedBox(width: 4),
                  _TinyGlassIcon(
                    tooltip: _t('إغلاق', 'Close'),
                    icon: AppIcons.close,
                    onTap: widget.onClose,
                  ),
                ],
              ),

              // Compact horizontal mini-cards (or shimmer placeholders while searching)
              if (state == ConversationState.searching &&
                  _controller.products.isEmpty) ...[
                const SizedBox(height: 10),
                AppSkeleton(
                  enabled: true,
                  child: SizedBox(
                    height: 56,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: 2,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, _) => Container(
                        width: 170,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Bone.square(
                              size: 40,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Bone.text(words: 2),
                                  SizedBox(height: 4),
                                  Bone.text(words: 1),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ] else if (_controller.products.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 56,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _controller.products.take(5).length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final product = _controller.products[index];
                      return _QuickProductChip(
                        product: product,
                        english: _controller.english,
                        onTap: () => _openProduct(product),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// GPU-friendly frosted glass container: BackdropFilter is clipped strictly to
/// the small floating card and isolated inside a RepaintBoundary.
class _GlassSurface extends StatelessWidget {
  const _GlassSurface({required this.highlighted, required this.child});

  final bool highlighted;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AssistantDesign.quickCardRadius);
    final fill = AppColors.surface.withValues(
      alpha: AppColors.isDark ? 0.78 : 0.86,
    );
    final surfaceContent = Material(
      color: AppPerformanceProfile.instance.allowBlur
          ? fill
          : AppColors.surface.withValues(alpha: 0.96),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: highlighted ? AppColors.primaryBorder : AppColors.border,
            width: highlighted ? 1.3 : 1,
          ),
        ),
        child: child,
      ),
    );
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppShadows.floating,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: AppPerformanceProfile.instance.allowBlur
              ? BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: AssistantDesign.quickBlurSigma,
                    sigmaY: AssistantDesign.quickBlurSigma,
                  ),
                  child: surfaceContent,
                )
              : surfaceContent,
        ),
      ),
    );
  }
}

class _TinyGlassIcon extends StatelessWidget {
  const _TinyGlassIcon({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.surfaceAlt.withValues(alpha: 0.75),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: AppHaptics.action(onTap),
          child: SizedBox.square(
            dimension: 30,
            child: Icon(icon, size: 15, color: AppColors.icon),
          ),
        ),
      ),
    );
  }
}

/// Pulsing mic button that ONLY runs its animation while listening (0% CPU
/// when idle) and stays isolated inside its own RepaintBoundary.
class _LightweightMicButton extends StatefulWidget {
  const _LightweightMicButton({
    required this.isListening,
    required this.isSpeaking,
    required this.isBusy,
    required this.isFailed,
    required this.onTap,
  });

  final bool isListening;
  final bool isSpeaking;
  final bool isBusy;
  final bool isFailed;
  final VoidCallback onTap;

  @override
  State<_LightweightMicButton> createState() => _LightweightMicButtonState();
}

class _LightweightMicButtonState extends State<_LightweightMicButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    if (widget.isListening || widget.isBusy) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _LightweightMicButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldPulse = widget.isListening || widget.isBusy;
    if (shouldPulse && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!shouldPulse && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.isFailed ? AppColors.error : AppColors.primary;
    return RepaintBoundary(
      child: GestureDetector(
        onTap: AppHaptics.action(widget.onTap),
        child: SizedBox.square(
          dimension: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.isListening || widget.isBusy)
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, _) => Transform.scale(
                    scale: 1.0 + (_pulse.value * 0.24),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: bg.withValues(alpha: 0.28 * (1 - _pulse.value)),
                      ),
                    ),
                  ),
                ),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(
                  widget.isFailed
                      ? AppIcons.refresh
                      : (widget.isListening ||
                            widget.isSpeaking ||
                            widget.isBusy)
                      ? Icons.stop_rounded
                      : Icons.mic_none_rounded,
                  size: 20,
                  color: AppColors.onPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickProductChip extends StatelessWidget {
  const _QuickProductChip({
    required this.product,
    required this.english,
    required this.onTap,
  });

  final CustomerProduct product;
  final bool english;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = english ? (product.nameEn ?? product.name) : product.name;
    return Material(
      color: AppColors.surfaceAlt.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: AppHaptics.action(onTap),
        child: Container(
          width: 196,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.sm),
                child: SizedBox.square(
                  dimension: AssistantDesign.quickThumbSize,
                  child: product.coverImage == null
                      ? Container(
                          color: AppColors.surface,
                          child: Icon(AppIcons.garment, size: 18),
                        )
                      : Image.network(
                          product.coverImage!,
                          fit: BoxFit.cover,
                          cacheWidth: AssistantDesign.quickThumbCacheSize,
                          errorBuilder: (_, _, _) =>
                              Icon(AppIcons.imageBroken, size: 18),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: AppFont.bold,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AssistantReply.price(product, english),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: AppFont.semiBold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
