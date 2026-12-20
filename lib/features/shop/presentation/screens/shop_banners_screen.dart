import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/banners/banner_editor_screen.dart';
import '../../../../core/banners/banner_management_card.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../core/widgets/promo_banner_carousel.dart';
import '../../../../router/routes.dart';
import '../../../admin/domain/models/catalog_models.dart';
import '../../domain/models/shop.dart';
import '../providers/shop_catalog_providers.dart';
import '../providers/shop_providers.dart';
import '../widgets/shop_components.dart';
import '../widgets/shop_shell.dart';

enum _ShopBannerFilter { all, pending, active, paused, rejected }

class ShopBannersScreen extends ConsumerStatefulWidget {
  const ShopBannersScreen({super.key});

  @override
  ConsumerState<ShopBannersScreen> createState() => _ShopBannersScreenState();
}

class _ShopBannersScreenState extends ConsumerState<ShopBannersScreen> {
  _ShopBannerFilter _filter = _ShopBannerFilter.all;

  List<AdminBanner> _applyFilter(List<AdminBanner> items) {
    return switch (_filter) {
      _ShopBannerFilter.all => items,
      _ShopBannerFilter.pending =>
        items.where((b) => b.isPendingApproval).toList(),
      _ShopBannerFilter.active =>
        items.where((b) => b.isApproved && b.isActive).toList(),
      _ShopBannerFilter.paused =>
        items.where((b) => b.isApproved && !b.isActive).toList(),
      _ShopBannerFilter.rejected => items.where((b) => b.isRejected).toList(),
    };
  }

  Future<void> _openBannerSheet({AdminBanner? banner}) async {
    final shop = ref.read(myShopProvider).asData?.value;
    final defaultTitle = (shop != null && shop.name.trim().isNotEmpty)
        ? (AppLang.isEn
              ? '${shop.name.trim()} Offers'
              : 'عروض ${shop.name.trim()}')
        : '';

    final productsState = ref.read(shopProductsPaginatedProvider);
    final productOptions = productsState.items
        .map(
          (p) => BannerLinkOption(
            id: p.id,
            label: p.name,
            subtitle: AppFormat.price(p.price),
          ),
        )
        .toList();

    final categories = ref.read(shopCategoriesProvider).valueOrNull ?? const [];
    final categoryOptions = categories
        .map((c) => BannerLinkOption(id: c.id, label: c.name))
        .toList();

    await openBannerEditorScreen(
      context: context,
      banner: banner,
      defaultTitle: defaultTitle,
      defaultCtaLabel: 'تصفح المحل'.tr,
      fallbackBadgeLabel: (banner?.isAutoOffer ?? false)
          ? 'عروض المحل'
          : 'بنر المتجر',
      isShopContext: true,
      showSortOrder: false,
      currentShopId: shop?.id,
      products: productOptions,
      categories: categoryOptions,
      onUploadImage: (picked) => ref
          .read(shopStorageRepositoryProvider)
          .uploadBytes(
            bucket: 'shop-media',
            folder: 'banners',
            fileName: picked.fileName,
            bytes: picked.bytes,
            contentType: picked.contentType,
          ),
      onSave: (payload) async {
        final actions = ref.read(shopCatalogActionProvider.notifier);
        final ok = await actions.upsertBanner(
          id: banner?.id,
          title: payload.title,
          subtitle: payload.subtitle,
          imagePath: payload.imagePath,
          ctaLabel: payload.ctaLabel,
          isActive: payload.isActive,
          styleConfig: payload.styleConfig,
          targetType: payload.targetType,
          targetId: payload.targetId,
          audienceStyle: payload.audienceStyle,
          startsAt: payload.startsAt,
          endsAt: payload.endsAt,
        );
        if (!ok) {
          final err = ref.read(shopCatalogActionProvider).error;
          return err == null ? 'تعذر حفظ البنر'.tr : actions.errorMessage(err);
        }
        if (mounted) {
          showAppSnackBar(
            context,
            'تم إرسال البنر لمراجعة الإدارة — سيظهر للعملاء فور الموافقة'.tr,
          );
        }
        return null;
      },
      onDelete: banner == null
          ? null
          : () async {
              final actions = ref.read(shopCatalogActionProvider.notifier);
              final ok = await actions.deleteBanner(banner.id);
              if (!ok) {
                final err = ref.read(shopCatalogActionProvider).error;
                return err == null
                    ? 'تعذر حذف البنر'.tr
                    : actions.errorMessage(err);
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
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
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
    final actions = ref.read(shopCatalogActionProvider.notifier);
    final ok = await actions.deleteBanner(banner.id);
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(shopCatalogActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر حذف البنر'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(context, 'تم حذف البنر'.tr);
  }

  Future<void> _toggleBannerActive(AdminBanner banner, bool nextActive) async {
    final actions = ref.read(shopCatalogActionProvider.notifier);
    final ok = await actions.upsertBanner(
      id: banner.id,
      title: banner.title,
      subtitle: banner.subtitle,
      imagePath: banner.imagePath,
      ctaLabel: banner.ctaLabel,
      isActive: nextActive,
      styleConfig: banner.styleConfig,
      targetType: banner.targetType,
      targetId: banner.targetId,
      audienceStyle: banner.audienceStyle,
      startsAt: banner.startsAt,
      endsAt: banner.endsAt,
    );
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(shopCatalogActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر تحديث حالة البنر'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(
      context,
      nextActive ? 'تم تفعيل البنر'.tr : 'تم إيقاف البنر'.tr,
    );
  }

  Future<void> _openBannerActions(AdminBanner banner) async {
    if (ref.read(shopCatalogActionProvider).isLoading) return;
    await showBannerManagementActionsSheet(
      context: context,
      banner: banner,
      originLabel: banner.isAutoOffer ? 'بنر عروض تلقائي' : null,
      allowToggleActive: banner.isApproved,
      onEdit: () => _openBannerSheet(banner: banner),
      onToggleActive: (val) => _toggleBannerActive(banner, val),
      onDelete: () => _confirmDeleteBanner(banner),
    );
  }

  Future<void> _openFilterSheet({
    required int totalCount,
    required int pendingCount,
    required int activeCount,
    required int pausedCount,
    required int rejectedCount,
  }) async {
    await AppBottomSheet.show<void>(
      context: context,
      child: AppBottomSheetScaffold(
        title: 'فلترة البنرات'.tr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BannerFilterOptionRow(
              label: 'الكل'.tr,
              count: totalCount,
              selected: _filter == _ShopBannerFilter.all,
              onTap: () {
                setState(() => _filter = _ShopBannerFilter.all);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _BannerFilterOptionRow(
              label: 'قيد مراجعة الإدارة'.tr,
              count: pendingCount,
              dotColor: AppColors.warning,
              selected: _filter == _ShopBannerFilter.pending,
              onTap: () {
                setState(() => _filter = _ShopBannerFilter.pending);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _BannerFilterOptionRow(
              label: 'نشط'.tr,
              count: activeCount,
              dotColor: AppColors.success,
              selected: _filter == _ShopBannerFilter.active,
              onTap: () {
                setState(() => _filter = _ShopBannerFilter.active);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _BannerFilterOptionRow(
              label: 'متوقف'.tr,
              count: pausedCount,
              dotColor: AppColors.textMuted,
              selected: _filter == _ShopBannerFilter.paused,
              onTap: () {
                setState(() => _filter = _ShopBannerFilter.paused);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            _BannerFilterOptionRow(
              label: 'مرفوض'.tr,
              count: rejectedCount,
              dotColor: AppColors.error,
              selected: _filter == _ShopBannerFilter.rejected,
              onTap: () {
                setState(() => _filter = _ShopBannerFilter.rejected);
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
    final shopState = ref.watch(myShopProvider);
    final shop = shopState.valueOrNull;
    final awaitingShop = shopState.isLoading && !shopState.hasValue;
    final approved = shop?.visibleStatus == ShopStatus.approved;
    final bannersAsync = ref.watch(shopBannersProvider);
    final busy = ref.watch(shopCatalogActionProvider).isLoading;

    final loadedBanners = bannersAsync.valueOrNull ?? const [];
    final loadedPendingCount = loadedBanners
        .where((b) => b.isPendingApproval)
        .length;
    final loadedActiveCount = loadedBanners
        .where((b) => b.isApproved && b.isActive)
        .length;
    final loadedPausedCount = loadedBanners
        .where((b) => b.isApproved && !b.isActive)
        .length;
    final loadedRejectedCount = loadedBanners
        .where((b) => b.isRejected)
        .length;
    final loadedFilteredBanners = _applyFilter(loadedBanners);

    final hasHeroBanner = approved && loadedFilteredBanners.isNotEmpty;
    final heroTopBarHeight =
        MediaQuery.paddingOf(context).top + AppBarDesign.height;

    return ShopScaffold(
      title: 'بنرات المتجر'.tr,
      showBack: false,
      showBottomNav: true,
      extendBodyUnderTopCorners: !hasHeroBanner,
      extendBodyBehindTopBar: hasHeroBanner,
      actions: [
        if (approved && loadedBanners.isNotEmpty)
          AppBarCircleButton(
            tooltip: 'فلترة البنرات'.tr,
            icon: AppIcons.filter,
            isActive: _filter != _ShopBannerFilter.all,
            badgeCount: _filter == _ShopBannerFilter.all ? 0 : 1,
            onTap: () => _openFilterSheet(
              totalCount: loadedBanners.length,
              pendingCount: loadedPendingCount,
              activeCount: loadedActiveCount,
              pausedCount: loadedPausedCount,
              rejectedCount: loadedRejectedCount,
            ),
          ),
        if (approved)
          AppBarCircleButton(
            tooltip: 'إضافة بنر جديد'.tr,
            icon: AppIcons.add,
            onTap: busy ? null : () => _openBannerSheet(),
          ),
      ],
      body: shopState.hasError && !shopState.hasValue
          ? AppEmpty(
              icon: AppIcons.error,
              message: ref
                  .read(shopRepositoryProvider)
                  .mapError(shopState.error!),
              actionLabel: 'إعادة المحاولة'.tr,
              onAction: () => ref.invalidate(myShopProvider),
            )
          : !approved && !awaitingShop
          ? ListView(
              padding: AppSpacing.page,
              children: [
                ShopNoticeBanner(
                  title: 'البنرات غير مفعّلة بعد',
                  message:
                      'يمكنك التحكم في بنرات متجرك بعد موافقة الإدارة على طلب الانضمام.',
                  tone: BadgeTone.warning,
                  actionLabel: 'متابعة حالة الطلب',
                  onAction: () => context.push(AppRoutes.shopStatus),
                ),
              ],
            )
          : bannersAsync.skeletonWhen(
              onRetry: () => ref.invalidate(shopBannersProvider),
              placeholder: LoadingFixtures.banners,
              error: (error, _) => ListView(
                padding: AppSpacing.page,
                children: [
                  ShopNoticeBanner(
                    title: 'تعذر تحميل البنرات',
                    message: ref
                        .read(shopCatalogRepositoryProvider)
                        .mapError(error),
                    tone: BadgeTone.error,
                    actionLabel: 'إعادة المحاولة',
                    onAction: () => ref.invalidate(shopBannersProvider),
                  ),
                ],
              ),
              data: (items) {
                if (items.isEmpty) {
                  return ShopCenteredEmptyView(
                    onRefresh: () => ref.refresh(shopBannersProvider.future),
                    title: 'لا توجد بنرات لمتجرك بعد',
                    message:
                        'صمّم بنر إعلاني احترافي لمتجرك بألوان وأنماط مخصصة ووجهه مباشرة لمنتجاتك أو عروضك.',
                  );
                }

                final filtered = _applyFilter(items);
                final pendingCount = items
                    .where((b) => b.isPendingApproval)
                    .length;
                final rejectedCount = items.where((b) => b.isRejected).length;

                if (filtered.isEmpty) {
                  final emptyMsg = switch (_filter) {
                    _ShopBannerFilter.pending =>
                      'لا توجد بنرات قيد مراجعة الإدارة حالياً'.tr,
                    _ShopBannerFilter.paused => 'لا توجد بنرات متوقفة حالياً'.tr,
                    _ShopBannerFilter.rejected =>
                      'لا توجد بنرات مرفوضة حالياً'.tr,
                    _ => 'لا توجد بنرات نشطة حالياً'.tr,
                  };
                  return AppRefreshIndicator(
                    onRefresh: () => ref.refresh(shopBannersProvider.future),
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Center(
                            child: AppEmpty(
                              icon: AppIcons.banners,
                              message: emptyMsg,
                              actionLabel: 'عرض الكل'.tr,
                              onAction: () => setState(
                                () => _filter = _ShopBannerFilter.all,
                              ),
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
                  onRefresh: () => ref.refresh(shopBannersProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: AppSpacing.withBottomClearance(context),
                    children: [
                      PromoBannerCarousel(
                        key: ValueKey('shop_banners_hero_${_filter.name}'),
                        banners: filtered,
                        topOverlap: hasHeroBanner
                            ? heroTopBarHeight
                            : AppBarDesign.bottomRadius,
                        onBannerTap: _openBannerActions,
                      ),
                      if (hasHeroBanner) const AppRefreshInlineSlot(),
                      if (rejectedCount > 0 &&
                          _filter != _ShopBannerFilter.rejected)
                        Padding(
                          padding: AppSpacing.page,
                          child: ShopNoticeBanner(
                            title:
                                '${'بنرات تحتاج تعديل'.tr} ($rejectedCount)',
                            message:
                                'اضغط على البنر المرفوض لمعرفة سبب الرفض وتعديله وإعادة إرساله للمراجعة.',
                            tone: BadgeTone.error,
                            actionLabel: 'عرض المرفوضة',
                            onAction: () => setState(
                              () => _filter = _ShopBannerFilter.rejected,
                            ),
                          ),
                        )
                      else if (pendingCount > 0 &&
                          _filter != _ShopBannerFilter.pending)
                        Padding(
                          padding: AppSpacing.page,
                          child: ShopNoticeBanner(
                            title:
                                '${'بنرات بانتظار موافقة الإدارة'.tr} ($pendingCount)',
                            message:
                                'سيظهر البنر للعملاء تلقائياً فور موافقة الإدارة عليه.',
                            tone: BadgeTone.warning,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _BannerFilterOptionRow extends StatelessWidget {
  const _BannerFilterOptionRow({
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
