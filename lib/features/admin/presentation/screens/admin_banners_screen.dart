import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/banners/banner_editor_screen.dart';
import '../../../../core/banners/banner_management_card.dart';
import '../../../../core/filtering/filter_models.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../domain/models/catalog_models.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_app_bar.dart';
import '../widgets/admin_components.dart';

enum _AdminPromoTab { banners, offers }

class AdminBannersScreen extends ConsumerStatefulWidget {
  const AdminBannersScreen({super.key});

  @override
  ConsumerState<AdminBannersScreen> createState() => _AdminBannersScreenState();
}

class _AdminBannersScreenState extends ConsumerState<AdminBannersScreen> {
  _AdminPromoTab _tab = _AdminPromoTab.banners;
  CatalogListFilterState _filter = CatalogListFilterState.empty;
  String _offerSearch = '';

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

  @override
  Widget build(BuildContext context) {
    final bannersAsync = ref.watch(adminBannersProvider);
    final offersAsync = ref.watch(adminActiveOffersProvider);
    final busy = ref.watch(adminActionProvider).isLoading;

    final bannersCount = bannersAsync.asData?.value.length ?? 0;
    final offersCount = offersAsync.asData?.value.length ?? 0;

    final loadedBanners = bannersAsync.valueOrNull ?? const [];
    final loadedFilteredBanners = filterAdminBanners(loadedBanners, _filter);
    final loadedActiveBanners = loadedBanners.where((b) => b.isActive).length;
    final loadedInactiveBanners = loadedBanners.length - loadedActiveBanners;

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

    return AdminScaffold(
      title: 'العروض والبنرات'.tr,
      showBack: false,
      actions: [
        if (_tab == _AdminPromoTab.banners)
          AppBarCircleButton(
            tooltip: 'إضافة بنر إعلاني'.tr,
            icon: AppIcons.add,
            onTap: busy ? null : () => _openBannerForm(),
          ),
      ],
      appBarBottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadii.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  _AdminSegmentTab(
                    label: '${'البنرات'.tr} ($bannersCount)',
                    selected: _tab == _AdminPromoTab.banners,
                    onTap: () =>
                        setState(() => _tab = _AdminPromoTab.banners),
                  ),
                  _AdminSegmentTab(
                    label: '${'عروض المحلات'.tr} ($offersCount)',
                    selected: _tab == _AdminPromoTab.offers,
                    onTap: () =>
                        setState(() => _tab = _AdminPromoTab.offers),
                  ),
                ],
              ),
            ),
          ),
          if (_tab == _AdminPromoTab.banners && loadedBanners.isNotEmpty)
            AppFilterToolbar(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
              searchValue: _filter.search,
              searchHint: 'ابحث في عنوان البنر أو الوصف...',
              onSearchChanged: (val) =>
                  setState(() => _filter = _filter.copyWith(search: val)),
              quickOptions: [
                AppQuickFilterOption(
                  id: 'adm_banner_all',
                  label: 'الكل',
                  count: loadedBanners.length,
                  selected: _filter.activeFilter == ActiveStateFilter.all,
                  onTap: () => setState(
                    () => _filter = _filter.copyWith(
                      activeFilter: ActiveStateFilter.all,
                    ),
                  ),
                ),
                AppQuickFilterOption(
                  id: 'adm_banner_active',
                  label: 'نشط',
                  count: loadedActiveBanners,
                  selected: _filter.activeFilter == ActiveStateFilter.active,
                  onTap: () => setState(
                    () => _filter = _filter.copyWith(
                      activeFilter: ActiveStateFilter.active,
                    ),
                  ),
                ),
                AppQuickFilterOption(
                  id: 'adm_banner_inactive',
                  label: 'متوقف',
                  count: loadedInactiveBanners,
                  selected: _filter.activeFilter == ActiveStateFilter.inactive,
                  onTap: () => setState(
                    () => _filter = _filter.copyWith(
                      activeFilter: ActiveStateFilter.inactive,
                    ),
                  ),
                ),
              ],
              totalCount: loadedBanners.length,
              filteredCount: loadedFilteredBanners.length,
              hasActiveCustomization: _filter.hasActiveFilters,
              onClearAll: () =>
                  setState(() => _filter = CatalogListFilterState.empty),
              showCountWhenUnfiltered: true,
            )
          else if (_tab == _AdminPromoTab.offers && loadedOffers.isNotEmpty)
            AppFilterToolbar(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
              searchValue: _offerSearch,
              searchHint: 'ابحث باسم المنتج أو المحل أو المنطقة...',
              onSearchChanged: (v) => setState(() => _offerSearch = v),
              totalCount: loadedOffers.length,
              filteredCount: loadedFilteredOffers.length,
              hasActiveCustomization: _offerSearch.trim().isNotEmpty,
              onClearAll: () => setState(() => _offerSearch = ''),
              showCountWhenUnfiltered: true,
            ),
        ],
      ),
      body: _tab == _AdminPromoTab.banners
          ? _buildBannersTab(bannersAsync, busy)
          : _buildOffersTab(offersAsync, busy),
    );
  }

  Widget _buildBannersTab(
    AsyncValue<List<AdminBanner>> bannersAsync,
    bool busy,
  ) {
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

        final filtered = filterAdminBanners(items, _filter);

        return filtered.isEmpty
            ? AdminCenteredEmptyView(
                      onRefresh: () => ref.refresh(adminBannersProvider.future),
                      title: 'لا توجد بنرات مطابقة',
                      message: 'جرّب تغيير البحث أو إزالة الفلتر.',
                    )
                  : AppRefreshIndicator(
                      onRefresh: () => ref.refresh(adminBannersProvider.future),
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: AppSpacing.withBottomClearance(
                          context,
                          AppSpacing.page,
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.md),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final originLabel = item.isShopBanner
                              ? (item.isAutoOffer
                                    ? 'بنر عروض تلقائي'
                                    : 'بنر محل')
                              : 'بنر الإدارة';
                          return BannerManagementCard(
                            banner: item,
                            busy: busy,
                            originLabel: originLabel,
                            fallbackBadgeLabel: originLabel,
                            showSortOrder: true,
                            onEdit: () => _openBannerForm(banner: item),
                            onToggleActive: (v) =>
                                _toggleBannerActive(item, v),
                            onDelete: () => _confirmDeleteBanner(item),
                          );
                        },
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

class _AdminSegmentTab extends StatelessWidget {
  const _AdminSegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: AppHaptics.action(onTap),
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadii.sm),
            border: selected ? Border.all(color: AppColors.border) : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? AppFont.bold : AppFont.medium,
              color: selected ? AppColors.text : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
