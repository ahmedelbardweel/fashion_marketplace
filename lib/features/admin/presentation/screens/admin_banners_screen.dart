import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/banners/banner_editor_screen.dart';
import '../../../../core/banners/banner_management_card.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../core/widgets/promo_banner_carousel.dart';
import '../../domain/models/catalog_models.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_app_bar.dart';
import '../widgets/admin_components.dart';

enum _AdminPromoTab { banners, offers }

enum _AdminBannerFilter { all, pending, active, paused, rejected }

class AdminBannersScreen extends ConsumerStatefulWidget {
  const AdminBannersScreen({super.key});

  @override
  ConsumerState<AdminBannersScreen> createState() => _AdminBannersScreenState();
}

class _AdminBannersScreenState extends ConsumerState<AdminBannersScreen> {
  _AdminPromoTab _tab = _AdminPromoTab.banners;
  _AdminBannerFilter _filter = _AdminBannerFilter.all;
  String _offerSearch = '';

  List<AdminBanner> _applyBannerFilter(List<AdminBanner> items) {
    final sorted = List<AdminBanner>.from(items)
      ..sort((a, b) {
        if (a.isPendingApproval != b.isPendingApproval) {
          return a.isPendingApproval ? -1 : 1;
        }
        return a.sortOrder.compareTo(b.sortOrder);
      });
    return switch (_filter) {
      _AdminBannerFilter.all => sorted,
      _AdminBannerFilter.pending =>
        sorted.where((b) => b.isPendingApproval).toList(),
      _AdminBannerFilter.active =>
        sorted.where((b) => b.isApproved && b.isActive).toList(),
      _AdminBannerFilter.paused =>
        sorted.where((b) => b.isApproved && !b.isActive).toList(),
      _AdminBannerFilter.rejected =>
        sorted.where((b) => b.isRejected).toList(),
    };
  }

  Future<void> _openBannerForm({AdminBanner? banner}) async {
    final productsState = ref.read(adminProductsPaginatedProvider);
    final productOptions = productsState.items
        .map(
          (p) => BannerLinkOption(
            id: p.id,
            label: p.name,
            subtitle: p.shopName,
          ),
        )
        .toList();

    final categories =
        ref.read(adminCategoriesProvider).valueOrNull ?? const [];
    final categoryOptions = categories
        .map((c) => BannerLinkOption(id: c.id, label: c.name))
        .toList();

    final shops = ref.read(adminManagedShopsProvider).valueOrNull ?? const [];
    final shopOptions = shops
        .map((s) => BannerLinkOption(id: s.id, label: s.name, subtitle: s.city))
        .toList();

    final fallbackBadge = banner?.isShopBanner == true
        ? (banner!.isAutoOffer ? 'بنر عروض تلقائي' : 'بنر محل')
        : 'بنر الإدارة';

    await openBannerEditorScreen(
      context: context,
      banner: banner,
      defaultTitle: '',
      defaultCtaLabel: banner?.isShopBanner == true
          ? 'تصفح المحل'.tr
          : 'تسوق الآن'.tr,
      fallbackBadgeLabel: fallbackBadge,
      isShopContext: false,
      showSortOrder: true,
      products: productOptions,
      categories: categoryOptions,
      shops: shopOptions,
      onUploadImage: (picked) => ref
          .read(adminRepositoryProvider)
          .uploadBannerImage(
            fileName: picked.fileName,
            bytes: picked.bytes,
            contentType: picked.contentType,
          ),
      onSave: (payload) async {
        final actions = ref.read(adminActionProvider.notifier);
        final ok = await actions.upsertBanner(
          id: banner?.id,
          title: payload.title,
          subtitle: payload.subtitle,
          imagePath: payload.imagePath,
          ctaLabel: payload.ctaLabel,
          sortOrder: payload.sortOrder,
          isActive: payload.isActive,
          styleConfig: payload.styleConfig,
          targetType: payload.targetType,
          targetId: payload.targetId,
          audienceStyle: payload.audienceStyle,
          startsAt: payload.startsAt,
          endsAt: payload.endsAt,
        );
        if (!ok) {
          final err = ref.read(adminActionProvider).error;
          return err == null ? 'تعذر الحفظ'.tr : actions.errorMessage(err);
        }
        if (mounted) {
          showAppSnackBar(context, 'تم حفظ البنر بنجاح'.tr);
        }
        return null;
      },
      onDelete: banner == null
          ? null
          : () async {
              final actions = ref.read(adminActionProvider.notifier);
              final ok = await actions.deleteBanner(banner.id);
              if (!ok) {
                final err = ref.read(adminActionProvider).error;
                return err == null ? 'تعذر الحذف'.tr : actions.errorMessage(err);
              }
              if (mounted) {
                showAppSnackBar(context, 'تم حذف البنر'.tr);
              }
              return null;
            },
    );
  }

  Future<void> _confirmDeleteBanner(AdminBanner banner) async {
    AppHaptics.warning();
    final confirmed = await AppBottomSheet.show<bool>(
      context: context,
      child: AppBottomSheetScaffold(
        title: 'حذف البنر'.tr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'هل تريد حذف هذا البنر نهائياً؟ لن يظهر للعملاء بعد الحذف.'.tr,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'تأكيد الحذف'.tr,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'إلغاء'.tr,
              variant: AppButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final actions = ref.read(adminActionProvider.notifier);
    final ok = await actions.deleteBanner(banner.id);
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر الحذف'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(context, 'تم حذف البنر'.tr);
  }

  Future<void> _toggleBannerActive(AdminBanner item, bool active) async {
    final actions = ref.read(adminActionProvider.notifier);
    final ok = await actions.upsertBanner(
      id: item.id,
      title: item.title,
      subtitle: item.subtitle,
      imagePath: item.imagePath,
      ctaLabel: item.ctaLabel,
      sortOrder: item.sortOrder,
      isActive: active,
      styleConfig: item.styleConfig,
      targetType: item.targetType,
      targetId: item.targetId,
      audienceStyle: item.audienceStyle,
      startsAt: item.startsAt,
      endsAt: item.endsAt,
    );
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر التحديث'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(
      context,
      active ? 'تم تفعيل البنر'.tr : 'تم إيقاف البنر'.tr,
    );
  }

  Future<void> _confirmCancelOffer(AdminProduct offer) async {
    AppHaptics.warning();
    final confirmed = await AppBottomSheet.show<bool>(
      context: context,
      child: AppBottomSheetScaffold(
        title: 'إلغاء عرض المنتج'.tr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'سيتم إيقاف خصم -${offer.discountPercent}% على "${offer.name}" وإعادة سعره الأصلي، وتحديث بنر المتجر تلقائياً.'
                  .tr,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'تأكيد إلغاء العرض'.tr,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'تراجع'.tr,
              variant: AppButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final actions = ref.read(adminActionProvider.notifier);
    final ok = await actions.cancelProductOffer(offer.id);
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر إلغاء العرض'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(context, 'تم إلغاء العرض بنجاح'.tr);
  }

  Future<void> _openBannerActions(AdminBanner banner) async {
    if (ref.read(adminActionProvider).isLoading) return;
    final originLabel = banner.isShopBanner
        ? (banner.isAutoOffer ? 'بنر عروض تلقائي' : 'بنر محل')
        : 'بنر الإدارة';
    final canReview = banner.isShopBanner;
    await showBannerManagementActionsSheet(
      context: context,
      banner: banner,
      originLabel: originLabel,
      showSortOrder: true,
      onEdit: () => _openBannerForm(banner: banner),
      onToggleActive: (val) => _toggleBannerActive(banner, val),
      onDelete: () => _confirmDeleteBanner(banner),
      onApprove: canReview && !banner.isApproved
          ? () => _reviewBanner(banner, BannerApprovalStatus.approved)
          : null,
      onReject: canReview && !banner.isRejected
          ? () => _openRejectBannerSheet(banner)
          : null,
    );
  }

  Future<void> _reviewBanner(
    AdminBanner banner,
    BannerApprovalStatus status, {
    String? reason,
  }) async {
    final actions = ref.read(adminActionProvider.notifier);
    final ok = await actions.reviewBanner(
      id: banner.id,
      status: status,
      rejectionReason: reason,
    );
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر التحديث'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(
      context,
      status == BannerApprovalStatus.approved
          ? 'تمت الموافقة على البنر ونشره للعملاء'.tr
          : 'تم رفض البنر وإبلاغ المتجر'.tr,
    );
  }

  Future<void> _openRejectBannerSheet(AdminBanner banner) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await AppBottomSheet.show<bool>(
      context: context,
      isScrollControlled: true,
      child: AppBottomSheetScaffold(
        title: 'رفض البنر'.tr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: reasonCtrl,
              label: 'سبب الرفض (اختياري)'.tr,
              maxLines: 3,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'تأكيد الرفض'.tr,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'إلغاء'.tr,
              variant: AppButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed != true || !mounted) return;
    await _reviewBanner(
      banner,
      BannerApprovalStatus.rejected,
      reason: reason.isEmpty ? null : reason,
    );
  }

  Future<void> _openFilterSheet({
    required int totalCount,
    required int pendingCount,
    required int activeCount,
    required int inactiveCount,
    required int rejectedCount,
  }) async {
    await AppBottomSheet.show<void>(
      context: context,
      child: AppBottomSheetScaffold(
        title: 'فلترة البنرات'.tr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _AdminBannerFilterRow(
              label: 'الكل'.tr,
              count: totalCount,
              selected: _filter == _AdminBannerFilter.all,
              onTap: () {
                setState(() => _filter = _AdminBannerFilter.all);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _AdminBannerFilterRow(
              label: 'بانتظار الموافقة'.tr,
              count: pendingCount,
              dotColor: AppColors.warning,
              selected: _filter == _AdminBannerFilter.pending,
              onTap: () {
                setState(() => _filter = _AdminBannerFilter.pending);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _AdminBannerFilterRow(
              label: 'نشط'.tr,
              count: activeCount,
              dotColor: AppColors.success,
              selected: _filter == _AdminBannerFilter.active,
              onTap: () {
                setState(() => _filter = _AdminBannerFilter.active);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _AdminBannerFilterRow(
              label: 'متوقف'.tr,
              count: inactiveCount,
              dotColor: AppColors.textMuted,
              selected: _filter == _AdminBannerFilter.paused,
              onTap: () {
                setState(() => _filter = _AdminBannerFilter.paused);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _AdminBannerFilterRow(
              label: 'مرفوض'.tr,
              count: rejectedCount,
              dotColor: AppColors.error,
              selected: _filter == _AdminBannerFilter.rejected,
              onTap: () {
                setState(() => _filter = _AdminBannerFilter.rejected);
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bannersAsync = ref.watch(adminBannersProvider);
    final offersAsync = ref.watch(adminActiveOffersProvider);
    final busy = ref.watch(adminActionProvider).isLoading;

    final bannersCount = bannersAsync.asData?.value.length ?? 0;
    final offersCount = offersAsync.asData?.value.length ?? 0;

    final loadedBanners = bannersAsync.valueOrNull ?? const [];
    final loadedFilteredBanners = _applyBannerFilter(loadedBanners);
    final loadedPendingBanners = loadedBanners
        .where((b) => b.isPendingApproval)
        .length;
    final loadedActiveBanners = loadedBanners
        .where((b) => b.isApproved && b.isActive)
        .length;
    final loadedInactiveBanners = loadedBanners
        .where((b) => b.isApproved && !b.isActive)
        .length;
    final loadedRejectedBanners = loadedBanners
        .where((b) => b.isRejected)
        .length;

    final loadedOffers = offersAsync.valueOrNull ?? const [];
    final offerQ = _offerSearch.trim().toLowerCase();
    final loadedFilteredOffers = offerQ.isEmpty
        ? loadedOffers
        : loadedOffers.where((p) {
            final text =
                '${p.name} ${p.shopName ?? ''} ${p.shopCity ?? ''} ${p.offerTitle ?? ''}'
                    .toLowerCase();
            return text.contains(offerQ);
          }).toList();

    final isBannersTab = _tab == _AdminPromoTab.banners;
    final hasHeroBanner = isBannersTab && loadedFilteredBanners.isNotEmpty;
    final heroTopBarHeight =
        MediaQuery.paddingOf(context).top + AppBarDesign.height;

    return AdminScaffold(
      title: isBannersTab ? 'البنرات'.tr : 'عروض المحلات'.tr,
      showBack: false,
      extendBodyUnderTopCorners: !hasHeroBanner,
      extendBodyBehindTopBar: hasHeroBanner,
      actions: [
        if (isBannersTab) ...[
          AppBarCircleButton(
            tooltip: 'عروض المحلات'.tr,
            icon: AppIcons.offers,
            badgeCount: offersCount,
            onTap: () => setState(() => _tab = _AdminPromoTab.offers),
          ),
          if (loadedBanners.isNotEmpty)
            AppBarCircleButton(
              tooltip: 'فلترة البنرات'.tr,
              icon: AppIcons.filter,
              isActive: _filter != _AdminBannerFilter.all,
              badgeCount: _filter != _AdminBannerFilter.all
                  ? 1
                  : loadedPendingBanners,
              onTap: () => _openFilterSheet(
                totalCount: loadedBanners.length,
                pendingCount: loadedPendingBanners,
                activeCount: loadedActiveBanners,
                inactiveCount: loadedInactiveBanners,
                rejectedCount: loadedRejectedBanners,
              ),
            ),
          AppBarCircleButton(
            tooltip: 'إضافة بنر إعلاني'.tr,
            icon: AppIcons.add,
            onTap: busy ? null : () => _openBannerForm(),
          ),
        ] else
          AppBarCircleButton(
            tooltip: 'البنرات'.tr,
            icon: AppIcons.banners,
            badgeCount: bannersCount,
            onTap: () => setState(() => _tab = _AdminPromoTab.banners),
          ),
      ],
      appBarBottom: (!isBannersTab && loadedOffers.isNotEmpty)
          ? AppFilterToolbar(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
              searchValue: _offerSearch,
              searchHint: 'ابحث باسم المنتج أو المحل أو المنطقة...',
              onSearchChanged: (v) => setState(() => _offerSearch = v),
              totalCount: loadedOffers.length,
              filteredCount: loadedFilteredOffers.length,
              hasActiveCustomization: _offerSearch.trim().isNotEmpty,
              onClearAll: () => setState(() => _offerSearch = ''),
              showCountWhenUnfiltered: true,
            )
          : null,
      body: isBannersTab
          ? _buildBannersTab(
              bannersAsync,
              hasHeroBanner: hasHeroBanner,
              heroTopBarHeight: heroTopBarHeight,
            )
          : _buildOffersTab(offersAsync, busy),
    );
  }

  Widget _buildBannersTab(
    AsyncValue<List<AdminBanner>> bannersAsync, {
    required bool hasHeroBanner,
    required double heroTopBarHeight,
  }) {
    return bannersAsync.skeletonWhen(
      onRetry: () => ref.invalidate(adminBannersProvider),
      placeholder: LoadingFixtures.banners,
      error: (err, _) => ListView(
        padding: AppSpacing.page,
        children: [
          AdminNoticeBanner(
            title: 'تعذر تحميل البنرات',
            message: ref.read(adminRepositoryProvider).mapError(err),
            tone: BadgeTone.error,
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(adminBannersProvider),
          ),
        ],
      ),
      data: (items) {
        if (items.isEmpty) {
          return AdminCenteredEmptyView(
            onRefresh: () => ref.refresh(adminBannersProvider.future),
            title: 'لا توجد بنرات بعد',
            message:
                'أضف بنراً إعلانياً مخصصاً للمنصة بألوان وأنماط وجدولة واستهداف ذكي.',
          );
        }

        final filtered = _applyBannerFilter(items);
        final pendingCount = items.where((b) => b.isPendingApproval).length;

        if (filtered.isEmpty) {
          final emptyMsg = switch (_filter) {
            _AdminBannerFilter.pending => 'لا توجد بنرات بانتظار الموافقة حالياً'.tr,
            _AdminBannerFilter.paused => 'لا توجد بنرات متوقفة حالياً'.tr,
            _AdminBannerFilter.rejected => 'لا توجد بنرات مرفوضة حالياً'.tr,
            _ => 'لا توجد بنرات نشطة حالياً'.tr,
          };
          return AppRefreshIndicator(
            onRefresh: () => ref.refresh(adminBannersProvider.future),
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: AppEmpty(
                      icon: AppIcons.banners,
                      message: emptyMsg,
                      actionLabel: 'عرض الكل'.tr,
                      onAction: () =>
                          setState(() => _filter = _AdminBannerFilter.all),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return AppRefreshIndicator(
          inlineSlot: hasHeroBanner,
          edgeOffset: hasHeroBanner ? 0 : AppBarDesign.bottomRadius,
          onRefresh: () => ref.refresh(adminBannersProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.withBottomClearance(context),
            children: [
              PromoBannerCarousel(
                key: ValueKey('admin_banners_hero_${_filter.name}'),
                banners: filtered,
                topOverlap: hasHeroBanner
                    ? heroTopBarHeight
                    : AppBarDesign.bottomRadius,
                onBannerTap: _openBannerActions,
              ),
              if (hasHeroBanner) const AppRefreshInlineSlot(),
              if (pendingCount > 0 && _filter != _AdminBannerFilter.pending)
                Padding(
                  padding: AppSpacing.page,
                  child: AdminNoticeBanner(
                    title: '${'بنرات محلات بانتظار الموافقة'.tr} ($pendingCount)',
                    message:
                        'اضغط على أي بنر معلّق للموافقة عليه ونشره أو رفضه مع توضيح السبب.',
                    tone: BadgeTone.warning,
                    actionLabel: 'عرض المعلّقة',
                    onAction: () =>
                        setState(() => _filter = _AdminBannerFilter.pending),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOffersTab(
    AsyncValue<List<AdminProduct>> offersAsync,
    bool busy,
  ) {
    return offersAsync.skeletonWhen(
      onRetry: () => ref.invalidate(adminActiveOffersProvider),
      placeholder: LoadingFixtures.adminProducts,
      error: (err, _) => ListView(
        padding: AppSpacing.page,
        children: [
          AdminNoticeBanner(
            title: 'تعذر تحميل العروض النشطة',
            message: ref.read(adminRepositoryProvider).mapError(err),
            tone: BadgeTone.error,
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(adminActiveOffersProvider),
          ),
        ],
      ),
      data: (offers) {
        if (offers.isEmpty) {
          return AdminCenteredEmptyView(
            onRefresh: () => ref.refresh(adminActiveOffersProvider.future),
            title: 'لا توجد عروض نشطة حالياً',
            message:
                'ستظهر هنا جميع منتجات المحلات التي عليها خصومات حالياً للمراجعة والرقابة.',
          );
        }

        final q = _offerSearch.trim().toLowerCase();
        final filtered = q.isEmpty
            ? offers
            : offers.where((p) {
                final text =
                    '${p.name} ${p.shopName ?? ''} ${p.shopCity ?? ''} ${p.offerTitle ?? ''}'
                        .toLowerCase();
                return text.contains(q);
              }).toList();

        return filtered.isEmpty
            ? AdminCenteredEmptyView(
                      onRefresh: () =>
                          ref.refresh(adminActiveOffersProvider.future),
                      title: 'لا توجد عروض مطابقة',
                      message: 'جرّب تعديل كلمة البحث.',
                    )
                  : AppRefreshIndicator(
                      onRefresh: () =>
                          ref.refresh(adminActiveOffersProvider.future),
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: AppSpacing.withBottomClearance(
                          context,
                          AppSpacing.page,
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) {
                          final offer = filtered[index];
                          return Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(
                                CardDesign.radius,
                              ),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    if (offer.coverImage != null &&
                                        offer.coverImage!.isNotEmpty) ...[
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.sm,
                                        ),
                                        child: AppNetworkImage(
                                          offer.coverImage!,
                                          width: 54,
                                          height: 54,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              const SizedBox.shrink(),
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.md),
                                    ],
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            offer.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: AppFont.bold,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            [
                                              if (offer.shopName != null)
                                                offer.shopName!,
                                              if (offer.shopCity != null &&
                                                  offer.shopCity!.isNotEmpty)
                                                offer.shopCity!,
                                            ].join(' · '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: AppColors.textMuted,
                                                ),
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Text(
                                                AppFormat.price(offer.price),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          AppFont.extraBold,
                                                      color: AppColors.text,
                                                    ),
                                              ),
                                              if (offer.originalPrice !=
                                                  null) ...[
                                                const SizedBox(width: 6),
                                                Text(
                                                  AppFormat.price(
                                                    offer.originalPrice!,
                                                  ),
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        color:
                                                            AppColors.textMuted,
                                                        decoration:
                                                            TextDecoration
                                                                .lineThrough,
                                                      ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    AppStatusBadge(
                                      label: '-${offer.discountPercent}%',
                                      tone: BadgeTone.primary,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                AppButton(
                                  label: 'إلغاء هذا العرض'.tr,
                                  variant: AppButtonVariant.secondary,
                                  onPressed: busy
                                      ? null
                                      : () => _confirmCancelOffer(offer),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    );
      },
    );
  }
}

class _AdminBannerFilterRow extends StatelessWidget {
  const _AdminBannerFilterRow({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Row(
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: AppFont.bold,
                    color: selected ? AppColors.onPrimary : AppColors.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.onPrimary.withValues(alpha: 0.16)
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: AppFont.bold,
                    color: selected
                        ? AppColors.onPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
