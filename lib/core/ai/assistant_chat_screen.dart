import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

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
import 'assistant_shop_action.dart';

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
  bool _runningShopAction = false;
  bool _actionShelfExpanded = true;
  AssistantShopAction? _lastShopActionRef;
  final List<ShopActionPickedPhoto> _actionPhotos = [];
  final ImagePicker _imagePicker = ImagePicker();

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
    if (!identical(_controller.pendingShopAction, _lastShopActionRef)) {
      _lastShopActionRef = _controller.pendingShopAction;
      _actionPhotos.clear();
      _actionShelfExpanded = true;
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
    AppHaptics.tap();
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
    AppHaptics.play(
      product.isFavorite ? HapticCue.selection : HapticCue.favorite,
    );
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

  Future<void> _pickActionPhotos(ImageSource source) async {
    if (_runningShopAction) return;
    final remaining = 6 - _actionPhotos.length;
    if (remaining <= 0) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            _t('الحد الأقصى 6 صور للمنتج', 'Maximum 6 photos per product'),
          ),
        ),
      );
      return;
    }
    try {
      final List<XFile> picked;
      if (source == ImageSource.gallery) {
        picked = await _imagePicker.pickMultiImage(
          imageQuality: 90,
          maxWidth: 1600,
        );
      } else {
        final single = await _imagePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 90,
          maxWidth: 1600,
        );
        picked = single == null ? const [] : [single];
      }
      if (!mounted || picked.isEmpty) return;
      final added = <ShopActionPickedPhoto>[];
      for (final file in picked.take(remaining)) {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        final name = file.name.trim().isEmpty ? 'product.jpg' : file.name;
        final lower = name.toLowerCase();
        final contentType = lower.endsWith('.png')
            ? 'image/png'
            : lower.endsWith('.webp')
            ? 'image/webp'
            : 'image/jpeg';
        added.add(
          ShopActionPickedPhoto(
            bytes: bytes,
            fileName: name,
            contentType: contentType,
          ),
        );
      }
      if (mounted && added.isNotEmpty) {
        AppHaptics.selection();
        setState(() => _actionPhotos.addAll(added));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            _t('تعذّر اختيار الصورة، حاول مرة أخرى.', 'Could not pick image.'),
          ),
        ),
      );
    }
  }

  void _removeActionPhoto(int index) {
    if (_runningShopAction || index < 0 || index >= _actionPhotos.length) {
      return;
    }
    AppHaptics.selection();
    setState(() => _actionPhotos.removeAt(index));
  }

  Future<void> _executeShopAction(
    AssistantShopAction action, {
    bool publishCreatedProduct = true,
  }) async {
    if (_runningShopAction || widget.user.role != UserRole.shop) return;
    if (action.type == ShopActionType.createProduct && _actionPhotos.isEmpty) {
      AppHaptics.error();
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'لازم ترفع صورة واحدة على الأقل للمنتج قبل الحفظ.',
              'Please upload at least one product photo first.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _runningShopAction = true);
    try {
      final result = await AssistantShopActionExecutor.execute(
        ref: ref,
        action: action,
        english: AppLang.isEn,
        photos: List<ShopActionPickedPhoto>.unmodifiable(_actionPhotos),
        publishCreatedProduct: publishCreatedProduct,
      );
      if (!mounted) return;
      AppHaptics.success();
      _actionPhotos.clear();
      _controller.completeShopAction(result.message);
    } catch (err) {
      if (!mounted) return;
      AppHaptics.error();
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'تعذّر تنفيذ الإجراء. تأكد من الاتصال وحاول مرة أخرى.',
              'Could not execute action. Check connection and retry.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _runningShopAction = false);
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
                    role: widget.user.role,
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
          // 1) Top Pinned Area: Shop Action Confirmation Card takes priority
          //    in the exact top slot where results live; otherwise shows the
          //    isolated Pinned Top Results Shelf.
          if (widget.user.role == UserRole.shop &&
              _controller.pendingShopAction != null)
            _PinnedShopActionShelf(
              action: _controller.pendingShopAction!,
              english: AppLang.isEn,
              expanded: _actionShelfExpanded,
              busy: _runningShopAction,
              photos: _actionPhotos,
              onToggleExpanded: () => setState(
                () => _actionShelfExpanded = !_actionShelfExpanded,
              ),
              onPickGallery: () =>
                  unawaited(_pickActionPhotos(ImageSource.gallery)),
              onPickCamera: () =>
                  unawaited(_pickActionPhotos(ImageSource.camera)),
              onRemovePhoto: _removeActionPhoto,
              onConfirmPrimary: () => unawaited(
                _executeShopAction(
                  _controller.pendingShopAction!,
                  publishCreatedProduct: true,
                ),
              ),
              onSaveDraft: () => unawaited(
                _executeShopAction(
                  _controller.pendingShopAction!,
                  publishCreatedProduct: false,
                ),
              ),
              onCancel: () {
                _actionPhotos.clear();
                _controller.dismissShopAction();
              },
            )
          else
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
    final prompts = switch (role) {
      UserRole.shop => [
        _t('اعطيني إحصائيات متجري اليوم', 'Show my shop analytics today'),
        _t(
          'ضيفلي هودي قطن أسود مقاس M و L كل مقاس 10 قطع بسعر 160 شيكل',
          'Add a black cotton hoodie sizes M & L, 10 stock each, 160 ILS',
        ),
        _t('شو المنتجات اللي مخزونها قليل؟', 'Which products have low stock?'),
        _t(
          'اعمل خصم 20% على أول منتج لمدة 5 أيام',
          'Apply 20% discount on the first product for 5 days',
        ),
      ],
      UserRole.admin => [
        _t('شو المنتجات اللي مخزونها قليل؟', 'Which products have low stock?'),
        _t('ورجيني أحدث المنتجات بالمنصة', 'Show latest platform products'),
      ],
      UserRole.customer => [
        _t('ورجيني أقوى العروض تحت ٢٠٠ شيكل', 'Show top offers under 200 ILS'),
        _t('بدي هودي كاجوال مقاس ميديم', 'Find a casual medium hoodie'),
        _t('بدي تيشيرت قطن لارج متوفر', 'Find an in-stock large cotton T-shirt'),
      ],
    };

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.md),
      child: Column(
        children: [
          Icon(AppIcons.voiceAi, size: 34, color: AppColors.primary),
          const SizedBox(height: AppSpacing.sm),
          Text(
            role == UserRole.shop
                ? _t('مساعد متجرك الذكي جاهز', 'Your Shop Co-Pilot is ready')
                : _t('كيف بقدر أساعدك اليوم؟', 'How can I help you today?'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            role == UserRole.shop
                ? _t(
                    'أضف منتجات بالصوت أو الكتابة، فعّل العروض، عدّل الأسعار والمخزون، وتابع إحصائيات متجرك.',
                    'Add products by voice or text, launch offers, update prices/stock, and check shop analytics.',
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

/// Pinned top monochrome confirmation shelf for Shop AI Co-Pilot actions
/// styled with INSHOW's native Black & White editorial design system
/// (Iconsax Plus icons, AppRadii, soft card elevation, and mandatory product
/// photo slot when creating a new product).
class _PinnedShopActionShelf extends StatelessWidget {
  const _PinnedShopActionShelf({
    required this.action,
    required this.english,
    required this.expanded,
    required this.busy,
    required this.photos,
    required this.onToggleExpanded,
    required this.onPickGallery,
    required this.onPickCamera,
    required this.onRemovePhoto,
    required this.onConfirmPrimary,
    required this.onSaveDraft,
    required this.onCancel,
  });

  final AssistantShopAction action;
  final bool english;
  final bool expanded;
  final bool busy;
  final List<ShopActionPickedPhoto> photos;
  final VoidCallback onToggleExpanded;
  final VoidCallback onPickGallery;
  final VoidCallback onPickCamera;
  final ValueChanged<int> onRemovePhoto;
  final VoidCallback onConfirmPrimary;
  final VoidCallback onSaveDraft;
  final VoidCallback onCancel;

  String _t(String ar, String en) => english ? en : ar;

  @override
  Widget build(BuildContext context) {
    final isCreate = action.type == ShopActionType.createProduct;
    final missingPhoto = isCreate && photos.isEmpty;

    final (IconData icon, String badgeTitle, String confirmLabel) =
        switch (action.type) {
          ShopActionType.createProduct => (
            AppIcons.garment,
            _t('إضافة منتج جديد', 'New Product'),
            _t('تأكيد ونشر المنتج', 'Confirm & Publish'),
          ),
          ShopActionType.setOffer => (
            AppIcons.offers,
            _t('تفعيل عرض جديد', 'Apply Offer'),
            _t('تأكيد العرض', 'Apply Offer'),
          ),
          ShopActionType.clearOffer => (
            AppIcons.offers,
            _t('إيقاف العرض', 'Remove Offer'),
            _t('تأكيد الإيقاف', 'Clear Offer'),
          ),
          ShopActionType.updatePrice => (
            AppIcons.wallet,
            _t('تعديل السعر', 'Update Price'),
            _t('تأكيد السعر', 'Update Price'),
          ),
          ShopActionType.updateStock => (
            AppIcons.inbox,
            _t('تعديل المخزون', 'Update Stock'),
            _t('تأكيد المخزون', 'Update Stock'),
          ),
          ShopActionType.setStatus => (
            action.status == 'published' ? AppIcons.eye : AppIcons.eyeOff,
            action.status == 'published'
                ? _t('نشر المنتج', 'Publish Product')
                : _t('إخفاء كمسودة', 'Hide as Draft'),
            action.status == 'published'
                ? _t('تأكيد النشر', 'Publish')
                : _t('تأكيد الإخفاء', 'Hide'),
          ),
        };

    final maxCardBodyHeight = MediaQuery.sizeOf(context).height * 0.44;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: AppColors.border, width: AppBorders.width),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header bar matching INSHOW AppBar/Card chrome
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 10, 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.border),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 17, color: AppColors.text),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          badgeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: AppFont.bold,
                            color: AppColors.text,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          missingPhoto
                              ? _t(
                                  'أضف صورة للمنتج ثم اضغط تأكيد',
                                  'Add a product photo then confirm',
                                )
                              : _t(
                                  'راجع التفاصيل واضغط تأكيد',
                                  'Review details and confirm',
                                ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: AppFont.medium,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    onTap: AppHaptics.action(onToggleExpanded),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            expanded
                                ? _t('إخفاء', 'Hide')
                                : _t('عرض', 'Show'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: AppFont.semiBold,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            expanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 15,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    onTap: busy ? null : AppHaptics.action(onCancel),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.border),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: AppMotion.fast,
              curve: AppMotion.curve,
              alignment: Alignment.topCenter,
              child: expanded
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: AppColors.divider,
                        ),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: maxCardBodyHeight,
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isCreate)
                                  _buildCreateProductPreview(missingPhoto)
                                else
                                  _buildCompactSummaryCard(),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 44,
                                        child: ElevatedButton(
                                          onPressed: busy
                                              ? null
                                              : AppHaptics.action(
                                                  onConfirmPrimary,
                                                ),
                                          style: ElevatedButton.styleFrom(
                                            elevation: 0,
                                            backgroundColor: missingPhoto
                                                ? AppColors.primary.withValues(
                                                    alpha: 0.42,
                                                  )
                                                : AppColors.primary,
                                            foregroundColor:
                                                AppColors.onPrimary,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppRadii.button,
                                                  ),
                                            ),
                                          ),
                                          child: busy
                                              ? Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    SizedBox.square(
                                                      dimension: 15,
                                                      child:
                                                          CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                            color: AppColors
                                                                .onPrimary,
                                                          ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      isCreate
                                                          ? _t(
                                                              'جارٍ رفع الصور والحفظ...',
                                                              'Uploading & saving...',
                                                            )
                                                          : _t(
                                                              'جارٍ التنفيذ...',
                                                              'Applying...',
                                                            ),
                                                      style: const TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            AppFont.bold,
                                                      ),
                                                    ),
                                                  ],
                                                )
                                              : Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      AppIcons.checkCircle,
                                                      size: 16,
                                                      color:
                                                          AppColors.onPrimary,
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Flexible(
                                                      child: Text(
                                                        confirmLabel,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              AppFont.bold,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                        ),
                                      ),
                                    ),
                                    if (isCreate) ...[
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        height: 44,
                                        child: OutlinedButton(
                                          onPressed: busy
                                              ? null
                                              : AppHaptics.action(onSaveDraft),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: AppColors.text,
                                            backgroundColor: AppColors.surface,
                                            side: BorderSide(
                                              color: AppColors.border,
                                              width: AppBorders.width,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppRadii.button,
                                                  ),
                                            ),
                                          ),
                                          child: Text(
                                            _t('مسودة', 'Draft'),
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: AppFont.semiBold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCreateProductPreview(bool missingPhoto) {
    final hasCover = photos.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Editorial Product Preview Header (Cover Photo Slot + Title/Price/Tags)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: busy ? null : AppHaptics.action(onPickGallery),
              child: Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadii.image),
                  border: Border.all(
                    color: missingPhoto
                        ? AppColors.borderStrong
                        : AppColors.border,
                    width: missingPhoto
                        ? AppBorders.widthStrong
                        : AppBorders.width,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: hasCover
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(photos.first.bytes, fit: BoxFit.cover),
                          Positioned(
                            bottom: 4,
                            left: 4,
                            right: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.68),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${photos.length}/6',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: AppFont.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            AppIcons.addPhoto,
                            size: 22,
                            color: AppColors.text,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _t('صورة *', 'Photo *'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: AppFont.bold,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (action.name != null)
                    Text(
                      action.name!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: AppFont.bold,
                        color: AppColors.text,
                        height: 1.25,
                      ),
                    ),
                  if (action.price != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      AppFormat.price(action.price!),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: AppFont.extraBold,
                        color: AppColors.text,
                      ),
                    ),
                  ],
                  if (action.material != null ||
                      action.categoryName != null ||
                      action.brand != null) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        if (action.categoryName != null)
                          _metaChip(action.categoryName!),
                        if (action.material != null)
                          _metaChip(action.material!),
                        if (action.brand != null) _metaChip(action.brand!),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),

        // Variant pills
        if (action.variants.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in action.variants.take(10))
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${v.color}  ·  ${v.size}  ·  ${v.stock} ${_t('قطعة', 'pcs')}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: AppFont.semiBold,
                      color: AppColors.text,
                    ),
                  ),
                ),
            ],
          ),
        ],

        // Sleek monochrome photo upload bar
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    AppIcons.banners,
                    size: 16,
                    color: AppColors.text,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      missingPhoto
                          ? _t('صور المنتج (مطلوب صورة واحدة على الأقل)', 'Product photos (min 1 required)')
                          : _t(
                              'صور المنتج (${photos.length}/6)',
                              'Product photos (${photos.length}/6)',
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: AppFont.semiBold,
                        color: missingPhoto
                            ? AppColors.text
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _photoActionPill(
                    icon: AppIcons.addPhoto,
                    label: _t('المعرض', 'Gallery'),
                    onTap: busy ? null : onPickGallery,
                  ),
                  const SizedBox(width: 6),
                  _photoActionPill(
                    icon: AppIcons.camera,
                    label: _t('كاميرا', 'Camera'),
                    onTap: busy ? null : onPickCamera,
                  ),
                ],
              ),
              if (photos.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 56,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: photos.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                            border: Border.all(color: AppColors.border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.memory(
                            photos[index].bytes,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: 3,
                          right: 3,
                          child: GestureDetector(
                            onTap: busy ? null : () => onRemovePhoto(index),
                            child: Container(
                              width: 19,
                              height: 19,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.76),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.close_rounded,
                                size: 12,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _metaChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(AppRadii.xs),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: AppFont.semiBold,
        color: AppColors.textSecondary,
      ),
    ),
  );

  Widget _photoActionPill({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.pill),
      onTap: onTap == null ? null : AppHaptics.action(onTap),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.text),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: AppFont.semiBold,
                color: AppColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactSummaryCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: _buildSummaryLines(),
      ),
    );
  }

  List<Widget> _buildSummaryLines() {
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: AppFont.semiBold,
              color: AppColors.textSecondary,
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: AppFont.bold,
                color: AppColors.text,
              ),
            ),
          ),
        ],
      ),
    );

    return switch (action.type) {
      ShopActionType.createProduct => [
        if (action.name != null) row(_t('الاسم', 'Name'), action.name!),
        if (action.price != null)
          row(_t('السعر', 'Price'), AppFormat.price(action.price!)),
        if (action.material != null)
          row(_t('الخامة', 'Material'), action.material!),
        if (action.brand != null) row(_t('الماركة', 'Brand'), action.brand!),
        if (action.categoryName != null)
          row(_t('التصنيف', 'Category'), action.categoryName!),
        if (action.variants.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in action.variants.take(10))
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${v.color} · ${v.size} (${v.stock})',
                    style: TextStyle(fontSize: 11.5, color: AppColors.text),
                  ),
                ),
            ],
          ),
        ],
      ],
      ShopActionType.setOffer => [
        if (action.productName != null)
          row(_t('المنتج', 'Product'), action.productName!),
        if (action.discountPercent != null)
          row(_t('الخصم', 'Discount'), '${action.discountPercent}%'),
        if (action.originalPrice != null && action.finalPrice != null)
          row(
            _t('السعر', 'Price'),
            '${AppFormat.price(action.originalPrice!)} ← ${AppFormat.price(action.finalPrice!)}',
          ),
        if (action.offerTitle != null)
          row(_t('عنوان العرض', 'Title'), action.offerTitle!),
        if (action.durationDays != null)
          row(
            _t('المدة', 'Duration'),
            _t('${action.durationDays} أيام', '${action.durationDays} days'),
          ),
      ],
      ShopActionType.clearOffer => [
        if (action.productName != null)
          row(_t('المنتج', 'Product'), action.productName!),
        if (action.restoredPrice != null)
          row(
            _t('السعر بعد الإيقاف', 'Restored price'),
            AppFormat.price(action.restoredPrice!),
          ),
      ],
      ShopActionType.updatePrice => [
        if (action.productName != null)
          row(_t('المنتج', 'Product'), action.productName!),
        if (action.currentPrice != null && action.newPrice != null)
          row(
            _t('السعر', 'Price'),
            '${AppFormat.price(action.currentPrice!)} ← ${AppFormat.price(action.newPrice!)}',
          ),
      ],
      ShopActionType.updateStock => [
        if (action.productName != null)
          row(_t('المنتج', 'Product'), action.productName!),
        for (final v in action.variants.take(8))
          row('${v.color} · ${v.size}', '${v.stock} ${_t('قطعة', 'pcs')}'),
      ],
      ShopActionType.setStatus => [
        if (action.productName != null)
          row(_t('المنتج', 'Product'), action.productName!),
        row(
          _t('الحالة الجديدة', 'New status'),
          action.status == 'published'
              ? _t('منشور للعملاء', 'Published')
              : _t('مسودة (مخفي)', 'Draft (Hidden)'),
        ),
      ],
    };
  }
}
