import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/supabase_config.dart';
import '../../features/auth/domain/models/app_user.dart';
import '../../features/auth/domain/models/user_role.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/customer/domain/models/customer_product.dart';
import '../theme/app_design.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/app_button.dart';
import 'assistant_catalog.dart';
import 'assistant_controller.dart';
import 'assistant_model.dart';
import 'assistant_reply.dart';
import 'assistant_voice.dart';
import 'assistant_cloud.dart';

class AssistantConversation extends ConsumerWidget {
  const AssistantConversation({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth.user;
    if (!auth.isAuthenticated || user == null || !user.isActive) {
      return Padding(padding: AppSpacing.page,
        child: Text(AppLang.isEn ? 'Sign in to use the assistant.' : 'سجّل الدخول لاستخدام المساعد.'));
    }
    // Account/role/language changes destroy all prior conversation state.
    return _ConversationBody(key: ValueKey('${user.id}:${user.role}:${AppLang.isEn}'), user: user);
  }
}

class _ConversationBody extends StatefulWidget {
  const _ConversationBody({super.key, required this.user});
  final AppUser user;
  @override
  State<_ConversationBody> createState() => _ConversationBodyState();
}

class _ConversationBodyState extends State<_ConversationBody> with WidgetsBindingObserver {
  late final AssistantController controller;
  final input = TextEditingController();
  final scroll = ScrollController();
  int _messageCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller = AssistantController(
      cloud: assistantCloudEnabled ? AssistantCloudClient(SupabaseConfig.client, userId: widget.user.id) : null,
      model: LocalAssistantModel(),
      catalog: AssistantCatalog(SupabaseConfig.client, userId: widget.user.id, role: widget.user.role),
      voice: DeviceAssistantVoice(), english: AppLang.isEn,
    );
    controller.addListener(_changed);
    unawaited(controller.initialize());
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_messageCount != controller.messages.length) {
      _messageCount = controller.messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients) {
          scroll.animateTo(scroll.position.maxScrollExtent, duration: AppMotion.normal, curve: AppMotion.curve);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      unawaited(controller.interrupt());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_changed);
    controller.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  String t(String ar, String en) => controller.label(ar, en);
  void _send() {
    final text = input.text;
    if (text.trim().isEmpty || controller.busy) return;
    input.clear();
    unawaited(controller.send(text));
  }

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final status = switch (state) {
      ConversationState.loading => t('جارٍ تشغيل المساعد على هاتفك…', 'Loading your local assistant…'),
      ConversationState.listening => t('بسمعك…', 'Listening…'),
      ConversationState.thinking => t('بفهم طلبك…', 'Understanding your request…'),
      ConversationState.searching => t('بجيب البيانات الحالية…', 'Retrieving current data…'),
      ConversationState.speaking => t('المساعد يتحدث…', 'Speaking…'),
      ConversationState.failed => t('تعذّر تشغيل المساعد', 'Assistant could not start'),
      ConversationState.ready => t('جاهز، احكيلي شو بتدور عليه', 'Ready. What are you looking for?'),
    };
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * AssistantDesign.conversationHeightFactor,
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm), child: Row(children: [
          Icon(AppIcons.voiceAi, color: AppColors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(t('مساعد المنتجات', 'Product assistant'), style: Theme.of(context).textTheme.titleLarge)),
          IconButton(tooltip: t('تشغيل / كتم الرد الصوتي', 'Toggle spoken replies'),
            onPressed: () => unawaited(controller.toggleVoice()),
            icon: Icon(controller.voiceEnabled ? Icons.volume_up_outlined : Icons.volume_off_outlined)),
          IconButton(tooltip: t('إغلاق', 'Close'), onPressed: () => Navigator.of(context).pop(), icon: Icon(AppIcons.close)),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md), child: Row(children: [
          Expanded(
            child: controller.busy
                ? const AppSkeleton(enabled: true, child: Bone.text(words: 3))
                : Semantics(liveRegion: true, child: Text(status, style: TextStyle(color: AppColors.textSecondary))),
          ),
          if (state == ConversationState.speaking || state == ConversationState.thinking || state == ConversationState.searching)
            IconButton(tooltip: t('إيقاف', 'Stop'), onPressed: () => unawaited(controller.interrupt()), icon: const Icon(Icons.stop_circle_outlined)),
        ])),
        const Divider(),
        Expanded(child: ListView(controller: scroll, padding: AppSpacing.page, children: [
          if (controller.messages.isEmpty) ...[
            Text(widget.user.role == UserRole.shop
              ? t('اسأل عن منتجات محلك، أسعارها ومخزونها.', 'Ask about your shop’s products, prices and stock.')
              : widget.user.role == UserRole.admin
              ? t('ابحث في منتجات المنصة وراجع تفاصيلها وحالتها.', 'Search platform products and review their details and status.')
              : t('احكي نوع القطعة واللون والمقاس والسعر، وبجيبلك الخيارات.', 'Tell me the item, color, size and budget to find matching products.')),
            const SizedBox(height: AppSpacing.md),
            Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
              for (final example in [t('بدي جاكيت أسود تحت ١٥٠ شيكل', 'Find a black jacket under 150 shekels'),
                if (widget.user.role != UserRole.customer) t('شو المنتجات اللي مخزونها قليل؟', 'Which products have low stock?')])
                ActionChip(label: Text(example), onPressed: controller.busy ? null : () => unawaited(controller.send(example))),
            ]),
          ],
          for (final message in controller.messages)
            Align(alignment: message.isUser ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
              child: Container(margin: const EdgeInsets.only(bottom: AppSpacing.sm), padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(color: message.isUser ? AppColors.primarySoft : AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadii.card), border: Border.all(color: AppColors.border)),
                child: SelectableText(message.text))),
          if (controller.products.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(t('النتائج — اضغط للتفاصيل', 'Results — tap for details'), style: Theme.of(context).textTheme.titleMedium),
            for (var index = 0; index < controller.products.length; index++)
              _ProductResult(product: controller.products[index], index: index + 1, english: controller.english,
                onTap: controller.busy ? null : () => unawaited(controller.selectProduct(controller.products[index]))),
          ],
          if (controller.selected != null) _ProductDetails(product: controller.selected!, english: controller.english),
          if (controller.transcript.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.md), child: Text(controller.transcript)),
          if (controller.error != null) Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm), child: Text(controller.error!, style: TextStyle(color: AppColors.textSecondary))),
          if (controller.voiceNotice != null) Text(controller.voiceNotice!, style: Theme.of(context).textTheme.bodySmall),
          if (state == ConversationState.failed) AppButton(label: t('إعادة المحاولة', 'Retry'), onPressed: () => unawaited(controller.initialize())),
          if (controller.messages.any((m) => !m.isUser)) TextButton.icon(
            onPressed: controller.busy ? null : () => unawaited(controller.replay()), icon: const Icon(Icons.volume_up_outlined), label: Text(t('اسمع الرد مرة ثانية', 'Replay reply'))),
        ])),
        Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: TextField(controller: input, maxLength: 400, minLines: 1, maxLines: 3,
            enabled: !controller.busy && state != ConversationState.failed,
            textInputAction: TextInputAction.send, onSubmitted: (_) => _send(),
            decoration: InputDecoration(hintText: t('اكتب أو احكي طلبك…', 'Type or speak your request…'), counterText: ''),
          )),
          IconButton(tooltip: t('إرسال', 'Send'), onPressed: controller.busy || state == ConversationState.failed ? null : _send, icon: Icon(AppIcons.arrowUp)),
          IconButton.filled(tooltip: state == ConversationState.listening ? t('إنهاء الكلام', 'Finish speaking') : t('تحدث', 'Speak'),
            style: IconButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.onPrimary),
            onPressed: controller.busy || state == ConversationState.failed ? null
              : () => unawaited(state == ConversationState.listening ? controller.finishListening() : controller.startListening()),
            icon: Icon(state == ConversationState.listening ? Icons.stop : Icons.mic_none)),
        ])),
        Padding(padding: const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.md, bottom: AppSpacing.sm),
          child: Text(t('بيانات المنتجات تحتاج الإنترنت. التعرف على الصوت يعتمد على خدمات هاتفك.', 'Product data needs internet. Speech recognition uses your phone’s services.'), style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center)),
      ]),
    );
  }
}

class _ProductResult extends StatelessWidget {
  const _ProductResult({required this.product, required this.index, required this.english, this.onTap});
  final CustomerProduct product;
  final int index;
  final bool english;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.surfaceAlt, elevation: 0,
    child: ListTile(onTap: onTap,
      leading: SizedBox.square(dimension: AssistantDesign.thumbnailSize,
        child: ClipRRect(borderRadius: BorderRadius.circular(AppRadii.sm), child: product.coverImage == null
          ? Icon(AppIcons.garment)
          : Image.network(product.coverImage!, fit: BoxFit.cover,
              cacheWidth: AssistantDesign.thumbnailCacheSize, errorBuilder: (_, _, _) => Icon(AppIcons.imageBroken)))),
      title: Text('$index. ${english ? product.nameEn ?? product.name : product.name}', maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text('${AssistantReply.price(product, english)} · ${product.shopName}'),
      trailing: Icon(AppIcons.forward),
    ),
  );
}

class _ProductDetails extends StatelessWidget {
  const _ProductDetails({required this.product, required this.english});
  final CustomerProduct product;
  final bool english;
  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => english ? en : ar;
    return Container(margin: const EdgeInsets.only(top: AppSpacing.md), padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadii.card), border: Border.all(color: AppColors.primaryBorder)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t('تفاصيل المنتج الحالية', 'Current product details'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        SelectableText(AssistantReply.details(product, english: english)),
        SelectableText(AssistantReply.details(product, english: english, field: 'description')),
        const SizedBox(height: AppSpacing.sm),
        for (final variant in product.variants)
          Text('${variant.color} · ${variant.size} · ${variant.stock > 0 ? t('متوفر', 'Available') : t('غير متوفر', 'Unavailable')} (${variant.stock})'),
        if (product.variants.isEmpty) Text(t('لا توجد مقاسات أو ألوان مسجلة.', 'No variants are listed.')),
      ]));
  }
}
