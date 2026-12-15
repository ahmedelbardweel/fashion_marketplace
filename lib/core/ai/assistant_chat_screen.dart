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
import '../widgets/product_grid_card.dart';
import 'assistant_controller.dart';
import 'assistant_live_status.dart';
import 'assistant_reply.dart';
import 'assistant_session.dart';

/// Full-screen "Deep Chat" (التحدث العميق) interface:
/// - Pinned collapsible top results strip (isolated from chat rebuilds)
/// - Bottom-anchored WhatsApp-style lazy `ListView.builder` conversation
/// - Ultra-light flat composer bar (no ClipRRect/CustomPaint overhead)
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

class _ShelfState {
  const _ShelfState({required this.products, required this.expanded});
  final List<CustomerProduct> products;
  final bool expanded;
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
  late final ValueNotifier<_ShelfState> _shelf;
  int _messageCount = 0;
  String _lastProductsSignature = '';

  @override
  void initState() {
    super.initState();
    _controller = AssistantSessionManager.instance.acquire(
      user: widget.user,
      english: AppLang.isEn,
      quickMode: false,
    );
    _messageCount = _controller.messages.length;
    final initialProducts = List<CustomerProduct>.unmodifiable(
      _controller.products,
    );
    _lastProductsSignature = _productsSig(initialProducts);
    _shelf = ValueNotifier<_ShelfState>(
      _ShelfState(products: initialProducts, expanded: true),
    );
    _controller.addListener(_onChanged);
    unawaited(_controller.initialize());
  }

  static String _productsSig(List<CustomerProduct> items) => items
      .map((p) => '${p.id}:${p.isFavorite ? 1 : 0}')
      .join(',');

  void _onChanged() {
    if (!mounted) return;
    final nextSig = _productsSig(_controller.products);
    if (nextSig != _lastProductsSignature) {
      final hadProducts = _lastProductsSignature.isNotEmpty;
      final isNewSet =
          _controller.products.isNotEmpty &&
          (!hadProducts ||
              _controller.products.map((p) => p.id).join(',') !=
                  _shelf.value.products.map((p) => p.id).join(','));
      _lastProductsSignature = nextSig;
      _shelf.value = _ShelfState(
        products: List<CustomerProduct>.unmodifiable(_controller.products),
        expanded: isNewSet ? true : _shelf.value.expanded,
      );
    }
    setState(() {});
    if (_messageCount != _controller.messages.length ||
        _controller.partialReply.isNotEmpty ||
        _controller.busy) {
      _messageCount = _controller.messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients && _scroll.offset > 0) {
          _scroll.animateTo(
            0,
            duration: AppMotion.normal,
            curve: AppMotion.curve,
          );
        }
      });
    }
  }

  void _toggleShelfExpanded() {
    final current = _shelf.value;
    _shelf.value = _ShelfState(
      products: current.products,
      expanded: !current.expanded,
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    AssistantSessionManager.instance.release(_controller);
    _shelf.dispose();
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

  void _copyMessage(String text) {
    Clipboard.setData(ClipboardData(text: text));
    AppHaptics.selection();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(_t('تم نسخ النص', 'Text copied')),
        duration: const Duration(milliseconds: 1400),
      ),
    );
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
      ConversationState.loading => _t('جارٍ التجهيز…', 'Preparing…'),
      ConversationState.listening => _t('بسمعك الآن…', 'Listening…'),
      ConversationState.thinking => _t('أفهم طلبك…', 'Thinking…'),
      ConversationState.searching => _t('أبحث في المتجر…', 'Searching…'),
      ConversationState.speaking => _t('المساعد يتحدث…', 'Speaking…'),
      ConversationState.failed => _t('تعذّر التشغيل', 'Failed to start'),
      ConversationState.ready => _t('متصل وجاهز', 'Online & ready'),
    };

    final overlayStyle = AppColors.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    // Build chronological chat entries (lightweight value list; reversed for
    // WhatsApp-style bottom-anchored lazy ListView.builder).
    final lastAssistantIndex = _controller.messages.lastIndexWhere(
      (m) => !m.isUser,
    );
    final chatItems = <Widget>[
      for (var i = 0; i < _controller.messages.length; i++)
        _ChatBubble(
          message: _controller.messages[i],
          showReplay:
              !_controller.messages[i].isUser &&
              !isBusy &&
              i == lastAssistantIndex,
          replayLabel: _t('اسمع الرد', 'Listen'),
          onReplay: () => unawaited(_controller.replay()),
          onLongPressCopy: () => _copyMessage(_controller.messages[i].text),
        ),
      if (_controller.partialReply.isNotEmpty)
        _ChatBubble(message: ConversationMessage(_controller.partialReply)),
      if (isBusy)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _controller.partialReply.isEmpty
                ? AssistantLiveStatusBubble(
                    state: state,
                    english: AppLang.isEn,
                    onStop: () => unawaited(_controller.interrupt()),
                  )
                : IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(_controller.interrupt()),
                    icon: Icon(
                      Icons.stop_circle_outlined,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ),
          ),
        ),
      if (_controller.selected != null)
        _CompactProductDetailsCard(
          product: _controller.selected!,
          english: _controller.english,
          canOpenPage:
              widget.user.role == UserRole.customer && widget.router != null,
          onOpenPage: () => _openProductPage(_controller.selected!),
        ),
      if (_controller.transcript.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  _controller.transcript,
                  style: TextStyle(color: AppColors.text),
                ),
              ),
            ),
          ),
        ),
      if (_controller.error != null)
        Container(
          margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.errorSoft,
            borderRadius: BorderRadius.circular(16),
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
            style: TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
        ),
      if (isFailed)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: AppButton(
            label: _t('إعادة المحاولة', 'Retry'),
            onPressed: () => unawaited(_controller.initialize()),
          ),
        ),
    ];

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
        title: Column(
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
      body: Column(
        children: [
          // 1) Isolated Pinned Top Results Shelf (only rebuilds when products
          //    or expanded state actually change — never on chat streaming!)
          RepaintBoundary(
            child: ValueListenableBuilder<_ShelfState>(
              valueListenable: _shelf,
              builder: (context, shelf, _) => _PinnedResultsShelf(
                products: shelf.products,
                expanded: shelf.expanded,
                english: AppLang.isEn,
                isCustomer: widget.user.role == UserRole.customer,
                onToggleExpanded: _toggleShelfExpanded,
                onToggleFavorite: _toggleFavorite,
                onAddToCart: (product) =>
                    showProductCartSheet(context, product.id),
                onOpenProduct: _openProductPage,
              ),
            ),
          ),

          // 2) Lazy Bottom-Anchored Scrolling Chat
          Expanded(
            child: chatItems.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      _DeepEmptyWelcome(
                        role: widget.user.role,
                        english: _controller.english,
                        busy: isBusy || isFailed,
                        onSelectPrompt: (prompt) =>
                            unawaited(_controller.send(prompt)),
                      ),
                    ],
                  )
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    addAutomaticKeepAlives: false,
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.sm,
                    ),
                    itemCount: chatItems.length,
                    itemBuilder: (_, index) =>
                        chatItems[chatItems.length - 1 - index],
                  ),
          ),

          // 3) Lightweight Flat Bottom Composer Bar
          RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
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
                            filled: true,
                            fillColor: AppColors.surfaceSubtle,
                            hintText: _t(
                              'اكتب سؤالك أو احكي طلبك…',
                              'Type or speak your question…',
                            ),
                            counterText: '',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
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
                                width: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _ComposerIconButton(
                        background: AppColors.surfaceAlt,
                        borderColor: AppColors.border,
                        icon: AppIcons.arrowUp,
                        iconColor: (isBusy || isFailed)
                            ? AppColors.iconMuted
                            : AppColors.icon,
                        onTap: (isBusy || isFailed) ? null : _send,
                      ),
                      const SizedBox(width: 6),
                      _ComposerIconButton(
                        background: AppColors.primary,
                        icon: (isListening || isSpeaking)
                            ? Icons.stop_rounded
                            : Icons.mic_none_rounded,
                        iconColor: AppColors.onPrimary,
                        onTap: (isBusy || isFailed)
                            ? null
                            : () => unawaited(
                                isListening
                                    ? _controller.finishListening()
                                    : isSpeaking
                                    ? _controller.interrupt()
                                    : _controller.startListening(),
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

class _ComposerIconButton extends StatelessWidget {
  const _ComposerIconButton({
    required this.background,
    required this.icon,
    required this.iconColor,
    required this.onTap,
    this.borderColor,
  });

  final Color background;
  final Color? borderColor;
  final IconData icon;
  final Color iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: CircleBorder(
        side: borderColor != null
            ? BorderSide(color: borderColor!)
            : BorderSide.none,
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap == null ? null : AppHaptics.action(onTap!),
        child: SizedBox.square(
          dimension: 42,
          child: Icon(icon, size: 20, color: iconColor),
        ),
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
      _t('ورجيني أقوى العروض تحت ٢٠٠ شيكل', 'Show top offers under 200 ILS'),
      _t('بدي هودي كاجوال مقاس ميديم', 'Find a casual medium hoodie'),
      _t('بدي تيشيرت قطن لارج متوفر', 'Find an in-stock large cotton T-shirt'),
      if (role != UserRole.customer)
        _t('شو المنتجات اللي مخزونها قليل؟', 'Which products have low stock?'),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.md),
      child: Column(
        children: [
          Icon(AppIcons.voiceAi, size: 34, color: AppColors.primary),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _t('كيف بقدر أساعدك اليوم؟', 'How can I help you today?'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            role == UserRole.shop
                ? _t(
                    'اسألني عن منتجات متجرك، أسعارها والمقاسات والمخزون.',
                    'Ask about your shop products, prices, sizes and stock.',
                  )
                : role == UserRole.admin
                ? _t(
                    'دوّر في منتجات المنصة وراجع تفاصيلها وحالتها.',
                    'Search platform products and review their details.',
                  )
                : _t(
                    'احكيلي شو بتدوّر عليه واللون والمقاس والميزانية.',
                    'Tell me the item, color, size and budget.',
                  ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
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

/// Sticky top Results Shelf anchored right underneath the AppBar.
/// Zero nested animations and zero skeleton bloat — renders only when results exist.
class _PinnedResultsShelf extends StatelessWidget {
  const _PinnedResultsShelf({
    required this.products,
    required this.expanded,
    required this.english,
    required this.isCustomer,
    required this.onToggleExpanded,
    required this.onToggleFavorite,
    required this.onAddToCart,
    required this.onOpenProduct,
  });

  final List<CustomerProduct> products;
  final bool expanded;
  final bool english;
  final bool isCustomer;
  final VoidCallback onToggleExpanded;
  final Future<void> Function(CustomerProduct) onToggleFavorite;
  final ValueChanged<CustomerProduct> onAddToCart;
  final ValueChanged<CustomerProduct> onOpenProduct;

  String _t(String ar, String en) => english ? en : ar;

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) return const SizedBox.shrink();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 10, 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _t(
                      'النتائج (${products.length})',
                      'Results (${products.length})',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: AppFont.bold,
                      color: AppColors.text,
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  onTap: AppHaptics.action(onToggleExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          expanded
                              ? _t('إخفاء', 'Hide')
                              : _t('عرض', 'Show'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: AppFont.semiBold,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (expanded)
            SizedBox(
              height: 254,
              child: ListView.separated(
                key: ValueKey(products.map((p) => p.id).join(',')),
                scrollDirection: Axis.horizontal,
                cacheExtent: 180,
                addAutomaticKeepAlives: false,
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                itemCount: products.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final product = products[index];
                  return RepaintBoundary(
                    key: ValueKey(product.id),
                    child: SizedBox(
                      width: 174,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ProductGridCard(
                              key: ValueKey('card_${product.id}'),
                              productId: product.id,
                              imageUrl: product.coverImage,
                              meta: AppFormat.price(product.effectivePrice),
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
                              trendSignal: ProductTrendSignal.fromProduct(
                                product,
                              ),
                              inStock: product.totalStock > 0,
                              isFavorite: product.isFavorite,
                              showFavorite: isCustomer,
                              onToggleFavorite: isCustomer
                                  ? () => onToggleFavorite(product)
                                  : null,
                              onAddToCart: isCustomer
                                  ? () => onAddToCart(product)
                                  : null,
                              onTap: () => onOpenProduct(product),
                            ),
                          ),
                          Positioned(
                            top: 11,
                            right: isCustomer ? 42 : 9,
                            child: IgnorePointer(
                              child: Container(
                                width: 22,
                                height: 22,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  '${index + 1}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    this.showReplay = false,
    this.replayLabel = '',
    this.onReplay,
    this.onLongPressCopy,
  });

  final ConversationMessage message;
  final bool showReplay;
  final String replayLabel;
  final VoidCallback? onReplay;
  final VoidCallback? onLongPressCopy;

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.84;

    if (isUser) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: GestureDetector(
          onLongPress: onLongPressCopy,
          child: Container(
            constraints: BoxConstraints(maxWidth: maxBubbleWidth),
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              message.text,
              style: TextStyle(
                fontSize: 14,
                height: 1.48,
                color: AppColors.onPrimary,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onLongPress: onLongPressCopy,
              child: Container(
                constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text.rich(
                  _buildFormattedSpan(
                    message.text,
                    TextStyle(
                      fontSize: 14,
                      height: 1.48,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ),
            ),
            if (showReplay && onReplay != null)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  onTap: AppHaptics.action(onReplay!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.volume_up_outlined,
                          size: 14,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          replayLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: AppFont.semiBold,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static final RegExp _boldPattern = RegExp(r'\*\*(.+?)\*\*');

  static TextSpan _buildFormattedSpan(String raw, TextStyle baseStyle) {
    if (!raw.contains('**')) {
      return TextSpan(text: raw, style: baseStyle);
    }
    final children = <InlineSpan>[];
    var cursor = 0;
    for (final match in _boldPattern.allMatches(raw)) {
      if (match.start > cursor) {
        children.add(TextSpan(text: raw.substring(cursor, match.start)));
      }
      children.add(
        TextSpan(
          text: match.group(1),
          style: baseStyle.copyWith(fontWeight: AppFont.bold),
        ),
      );
      cursor = match.end;
    }
    if (cursor < raw.length) {
      children.add(TextSpan(text: raw.substring(cursor)));
    }
    return TextSpan(style: baseStyle, children: children);
  }
}

class _CompactProductDetailsCard extends StatelessWidget {
  const _CompactProductDetailsCard({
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
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t('تفاصيل المنتج', 'Product details'),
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
          Text(AssistantReply.details(product, english: english)),
          const SizedBox(height: AppSpacing.xs),
          for (final variant in product.variants.take(8))
            Text(
              '${variant.color} · ${variant.size} · ${variant.stock > 0 ? t('متوفر', 'Available') : t('غير متوفر', 'Unavailable')} (${variant.stock})',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
