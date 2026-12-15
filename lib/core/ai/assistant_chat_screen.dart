import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/domain/models/app_user.dart';
import '../../features/auth/domain/models/user_role.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/customer/domain/models/customer_product.dart';
import '../../features/customer/presentation/providers/customer_providers.dart';
import '../../features/customer/presentation/widgets/product_cart_sheet.dart';
import '../../router/routes.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_bar_circle_button.dart';
import '../widgets/app_button.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/curved_bar_surface.dart';
import '../widgets/loading_fixtures.dart';
import '../widgets/product_grid_card.dart';
import 'assistant_controller.dart';
import 'assistant_cloud.dart';
import 'assistant_reply.dart';
import 'assistant_session.dart';

/// Full-screen "Deep Chat" (التحدث العميق) interface replacing the cramped
/// bottom sheet for multi-turn shopping conversations, comparisons, and details.
class AssistantChatScreen extends ConsumerWidget {
  const AssistantChatScreen({super.key});

  /// Tracks whether the full-screen Deep Chat route is currently open so
  /// floating global overlays (like the magnetic edge pill) hide cleanly.
  static final ValueNotifier<bool> isOpen = ValueNotifier<bool>(false);

  static Future<void> open(BuildContext context, {GoRouter? router}) async {
    final effectiveRouter = router ?? GoRouter.maybeOf(context);
    isOpen.value = true;
    try {
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _DeepChatRouteHost(router: effectiveRouter),
        ),
      );
    } finally {
      isOpen.value = false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _DeepChatRouteHost(router: GoRouter.maybeOf(context));
}

class _DeepChatRouteHost extends ConsumerWidget {
  const _DeepChatRouteHost({required this.router});

  final GoRouter? router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth.user;

    if (!auth.isAuthenticated || user == null || !user.isActive) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppBarDesign.background,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: Padding(
            padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
            child: AppBarCircleButton(
              tooltip: AppLang.isEn ? 'Back' : 'رجوع',
              icon: AppIcons.back,
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
          title: Text(AppLang.isEn ? 'Deep Chat' : 'التحدث العميق'),
        ),
        body: Center(
          child: Padding(
            padding: AppSpacing.page,
            child: Text(
              AppLang.isEn
                  ? 'Sign in to use the assistant.'
                  : 'سجّل الدخول لاستخدام المساعد.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ),
      );
    }

    return _DeepChatBody(
      key: ValueKey('deep:${user.id}:${user.role.value}:${AppLang.isEn}'),
      user: user,
      router: router,
    );
  }
}

class _DeepChatBody extends ConsumerStatefulWidget {
  const _DeepChatBody({super.key, required this.user, required this.router});

  final AppUser user;
  final GoRouter? router;

  @override
  ConsumerState<_DeepChatBody> createState() => _DeepChatBodyState();
}

class _DeepChatBodyState extends ConsumerState<_DeepChatBody> {
  late final AssistantController _controller;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _messageCount = 0;

  @override
  void initState() {
    super.initState();
    _controller = AssistantSessionManager.instance.acquire(
      user: widget.user,
      english: AppLang.isEn,
      quickMode: false,
    );
    _messageCount = _controller.messages.length;
    _controller.addListener(_onChanged);
    unawaited(_controller.initialize());
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
    if (_messageCount != _controller.messages.length ||
        _controller.partialReply.isNotEmpty) {
      _messageCount = _controller.messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: AppMotion.normal,
            curve: AppMotion.curve,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    AssistantSessionManager.instance.release(_controller);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _t(String ar, String en) => _controller.label(ar, en);

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty || _controller.busy) return;
    _input.clear();
    unawaited(_controller.send(text));
  }

  void _openProductPage(CustomerProduct product) {
    final router = widget.router;
    if (widget.user.role == UserRole.customer && router != null) {
      Navigator.of(context).pop();
      router.push(AppRoutes.customerProductDetailsPath(product.id));
    } else {
      unawaited(_controller.selectProduct(product));
    }
  }

  Future<void> _toggleFavorite(CustomerProduct product) async {
    final nextFav = !product.isFavorite;
    syncFavoriteAcrossProductLists(ref, product, nextFav);
    try {
      await ref.read(customerRepositoryProvider).toggleFavorite(product.id);
      ref.invalidate(customerProductDetailsProvider(product.id));
    } catch (_) {
      syncFavoriteAcrossProductLists(ref, product, product.isFavorite);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final isListening = state == ConversationState.listening;
    final isSpeaking = state == ConversationState.speaking;
    final isBusy = _controller.busy;
    final isFailed = state == ConversationState.failed;
    final hasHistory =
        _controller.messages.isNotEmpty || _controller.products.isNotEmpty;

    final status = switch (state) {
      ConversationState.loading => _t(
        'جارٍ تشغيل النموذج المحلي…',
        'Loading local model…',
      ),
      ConversationState.listening => _t('بسمعك الآن…', 'Listening…'),
      ConversationState.thinking => _t('بفهم طلبك…', 'Thinking…'),
      ConversationState.searching => _t(
        'بجيب البيانات الحالية…',
        'Searching live catalog…',
      ),
      ConversationState.speaking => _t('المساعد يتحدث…', 'Speaking…'),
      ConversationState.failed => _t('تعذّر التشغيل', 'Failed to start'),
      ConversationState.ready => _t(
        'جاهز لاستقبال رسالتك',
        'Ready for your message',
      ),
    };

    final overlayStyle = AppColors.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        toolbarHeight: AppBarDesign.height,
        backgroundColor: AppBarDesign.background,
        foregroundColor: AppBarDesign.titleColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: overlayStyle,
        automaticallyImplyLeading: false,
        shape: Border(bottom: BorderSide(color: AppBarDesign.borderColor)),
        leadingWidth: 56,
        leading: Padding(
          padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
          child: AppBarCircleButton(
            tooltip: _t('رجوع', 'Back'),
            icon: AppIcons.back,
            onTap: () => Navigator.of(context).maybePop(),
          ),
        ),
        titleSpacing: AppSpacing.xs,
        centerTitle: false,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.primaryBorder),
              ),
              alignment: Alignment.center,
              child: Icon(AppIcons.voiceAi, color: AppColors.primary, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _t('التحدث العميق', 'Deep Chat'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: AppFont.bold,
                      color: AppBarDesign.titleColor,
                    ),
                  ),
                  Text(
                    isBusy ? _t('يكتب…', 'Typing…') : status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isListening || isSpeaking
                          ? AppColors.primaryDark
                          : AppColors.textMuted,
                      fontWeight: AppFont.medium,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (hasHistory) ...[
            AppBarCircleButton(
              tooltip: _t('محادثة جديدة', 'New chat'),
              icon: AppIcons.refresh,
              onTap: isBusy
                  ? null
                  : () => unawaited(_controller.resetConversation()),
            ),
            const SizedBox(width: 6),
          ],
          AppBarCircleButton(
            tooltip: _t('تشغيل / كتم الصوت', 'Toggle voice'),
            icon: _controller.voiceEnabled
                ? Icons.volume_up_outlined
                : Icons.volume_off_outlined,
            isActive: _controller.voiceEnabled,
            onTap: () => unawaited(_controller.toggleVoice()),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: ListView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                96 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (_controller.messages.isEmpty)
                  _DeepEmptyWelcome(
                    role: widget.user.role,
                    english: _controller.english,
                    busy: isBusy || isFailed,
                    onSelectPrompt: (prompt) =>
                        unawaited(_controller.send(prompt)),
                  ),

                for (final message in _controller.messages)
                  _ChatBubble(message: message),
                if (_controller.partialReply.isNotEmpty)
                  _ChatBubble(
                    message: ConversationMessage(_controller.partialReply),
                  ),

                if (isBusy) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (_controller.partialReply.isEmpty)
                            Flexible(
                              child: AppSkeleton(
                                enabled: true,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxWidth: 240,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceAlt,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.card,
                                    ),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: const Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Bone.text(words: 4),
                                      SizedBox(height: 6),
                                      Bone.text(words: 2),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          InkWell(
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            onTap: () => unawaited(_controller.interrupt()),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                Icons.stop_circle_outlined,
                                size: 20,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (state == ConversationState.searching &&
                      _controller.partialReply.isEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    AppSkeleton(
                      enabled: true,
                      child: GridView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: 2,
                        gridDelegate: ProductGridDelegate(
                          textScale:
                              MediaQuery.textScalerOf(context).scale(14) / 14,
                        ),
                        itemBuilder: (context, index) {
                          final sample = LoadingFixtures.products[index];
                          return ProductGridCard(
                            imageUrl: sample.coverImage,
                            meta: AppFormat.price(sample.price),
                            inStock: true,
                            isFavorite: false,
                            showFavorite: widget.user.role == UserRole.customer,
                            onTap: () {},
                          );
                        },
                      ),
                    ),
                  ],
                ],

                if (_controller.products.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _t('النتائج', 'Results'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  GridView.builder(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _controller.products.length,
                    gridDelegate: ProductGridDelegate(
                      textScale:
                          MediaQuery.textScalerOf(context).scale(14) / 14,
                    ),
                    itemBuilder: (context, index) {
                      final product = _controller.products[index];
                      final isCustomer = widget.user.role == UserRole.customer;
                      return ProductGridCard(
                        productId: product.id,
                        imageUrl: product.coverImage,
                        meta: AppFormat.price(product.price),
                        originalMeta: product.hasOffer
                            ? AppFormat.price(product.originalPrice!)
                            : null,
                        discountPercent: product.hasOffer
                            ? product.discountPercent
                            : null,
                        offerEndsAt: product.hasOffer
                            ? product.offerEndsAt
                            : null,
                        isTrending: product.isTrending,
                        trendSignal: ProductTrendSignal.fromProduct(product),
                        inStock: product.totalStock > 0,
                        isFavorite: product.isFavorite,
                        showFavorite: isCustomer,
                        onToggleFavorite: isCustomer
                            ? () => _toggleFavorite(product)
                            : null,
                        onAddToCart: isCustomer
                            ? () => showProductCartSheet(context, product.id)
                            : null,
                        onTap: () => _openProductPage(product),
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],

                if (_controller.selected != null)
                  _DeepProductDetailsCard(
                    product: _controller.selected!,
                    english: _controller.english,
                    canOpenPage:
                        widget.user.role == UserRole.customer &&
                        widget.router != null,
                    onOpenPage: () => _openProductPage(_controller.selected!),
                  ),

                if (_controller.transcript.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(AppRadii.card),
                          border: Border.all(color: AppColors.primaryBorder),
                        ),
                        child: Text(
                          _controller.transcript,
                          style: TextStyle(color: AppColors.text),
                        ),
                      ),
                    ),
                  ),

                if (_controller.error != null)
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.errorSoft,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                    child: Text(
                      _controller.error!,
                      style: TextStyle(color: AppColors.error, fontSize: 13),
                    ),
                  ),

                if (_controller.voiceNotice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      _controller.voiceNotice!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),

                if (isFailed) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppButton(
                    label: _t('إعادة المحاولة', 'Retry'),
                    onPressed: () => unawaited(_controller.initialize()),
                  ),
                ],

                if (_controller.messages.any((m) => !m.isUser))
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: isBusy
                          ? null
                          : () => unawaited(_controller.replay()),
                      icon: const Icon(Icons.volume_up_outlined, size: 18),
                      label: Text(_t('اسمع الرد مرة ثانية', 'Replay reply')),
                    ),
                  ),
              ],
            ),
          ),

          // Bottom Composer Bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: CurvedBarSurface(
              edge: CurvedBarEdge.top,
              radius: BottomNavDesign.topRadius,
              backgroundColor: AppColors.surface,
              borderColor: AppColors.border,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          maxLength: 2000,
                          minLines: 1,
                          maxLines: 4,
                          enabled: !isBusy && !isFailed,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: _t(
                              'اكتب سؤالك أو احكي طلبك…',
                              'Type or speak your question…',
                            ),
                            counterText: '',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide(color: AppColors.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide(
                                color: AppColors.primaryBorder,
                                width: 1.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: AppColors.surfaceAlt,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: (isBusy || isFailed)
                              ? null
                              : AppHaptics.action(_send),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.border),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              AppIcons.arrowUp,
                              size: 20,
                              color: (isBusy || isFailed)
                                  ? AppColors.iconMuted
                                  : AppColors.icon,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Material(
                        color: AppColors.primary,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: (isBusy || isFailed)
                              ? null
                              : AppHaptics.action(
                                  () => unawaited(
                                    isListening
                                        ? _controller.finishListening()
                                        : isSpeaking
                                        ? _controller.interrupt()
                                        : _controller.startListening(),
                                  ),
                                ),
                          child: SizedBox.square(
                            dimension: 44,
                            child: Icon(
                              (isListening || isSpeaking)
                                  ? Icons.stop_rounded
                                  : Icons.mic_none_rounded,
                              size: 21,
                              color: AppColors.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeepEmptyWelcome extends StatelessWidget {
  const _DeepEmptyWelcome({
    required this.role,
    required this.english,
    required this.busy,
    required this.onSelectPrompt,
  });

  final UserRole role;
  final bool english;
  final bool busy;
  final ValueChanged<String> onSelectPrompt;

  String _t(String ar, String en) => english ? en : ar;

  @override
  Widget build(BuildContext context) {
    final prompts = [
      _t('بدي بوت نايك تحت ٣٠٠ شيكل', 'Find Nike shoes under 300 shekels'),
      _t('بدي بوت أديداس أسود', 'Find black Adidas sneakers'),
      _t('بدي أرخص حذاء متوفر', 'Find the cheapest available shoes'),
      if (role != UserRole.customer)
        _t('شو المنتجات اللي مخزونها قليل؟', 'Which products have low stock?'),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.md),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primaryBorder),
            ),
            alignment: Alignment.center,
            child: Icon(AppIcons.voiceAi, size: 32, color: AppColors.primary),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            _t('يا هلا! كيف بقدر أساعدك اليوم؟', 'How can I help you today?'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            role == UserRole.shop
                ? _t(
                    'اسألني عن منتجات متجرك، قديش أسعارها والمقاسات والمخزون.',
                    'Ask about your shop products, prices, sizes and stock.',
                  )
                : role == UserRole.admin
                ? _t(
                    'دوّر في كل منتجات المنصة وراجع تفاصيلها وحالتها.',
                    'Search platform products and review their details and status.',
                  )
                : _t(
                    'احكيلي شو بتدوّر عليه واللون والنمرة والميزانية، وهسّا بجيبلك أحلى خيارات.',
                    'Tell me the item, color, size and budget to find matching options.',
                  ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (!assistantCloudEnabled) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _t(
                'علّمني كلماتك بقولك «لما أحكي كندرة قصدي حذاء». بحفظها على هالجهاز. للحذف احكي «امسح كلماتي».',
                'Teach me with “When I say kicks I mean shoes”. Words are saved on this device. Say “Forget my words” to clear them.',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in prompts)
                ActionChip(
                  label: Text(p),
                  onPressed: busy ? null : () => onSelectPrompt(p),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.message});

  final ConversationMessage message;

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    return Align(
      alignment: isUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isUser ? AppColors.primary : AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(18),
          border: isUser ? null : Border.all(color: AppColors.border),
        ),
        child: SelectableText(
          message.text,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: isUser ? AppColors.onPrimary : AppColors.text,
          ),
        ),
      ),
    );
  }
}

class _DeepProductDetailsCard extends StatelessWidget {
  const _DeepProductDetailsCard({
    required this.product,
    required this.english,
    required this.canOpenPage,
    required this.onOpenPage,
  });

  final CustomerProduct product;
  final bool english;
  final bool canOpenPage;
  final VoidCallback onOpenPage;

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => english ? en : ar;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t('تفاصيل المنتج الحالية', 'Current product details'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (canOpenPage)
                TextButton(
                  onPressed: AppHaptics.action(onOpenPage),
                  child: Text(t('فتح الصفحة', 'Open page')),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          SelectableText(AssistantReply.details(product, english: english)),
          SelectableText(
            AssistantReply.details(
              product,
              english: english,
              field: 'description',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final variant in product.variants)
            Text(
              '${variant.color} · ${variant.size} · ${variant.stock > 0 ? t('متوفر', 'Available') : t('غير متوفر', 'Unavailable')} (${variant.stock})',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (product.variants.isEmpty)
            Text(
              t('لا توجد مقاسات أو ألوان مسجلة.', 'No variants are listed.'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
