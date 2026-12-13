import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/banners/banner_editor_screen.dart';
import '../../../../core/banners/banner_management_card.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../router/routes.dart';
import '../../../admin/domain/models/catalog_models.dart';
import '../../domain/models/shop.dart';
import '../providers/shop_catalog_providers.dart';
import '../providers/shop_providers.dart';
import '../widgets/shop_components.dart';
import '../widgets/shop_shell.dart';

enum _ShopBannerFilter { all, active, paused }

class ShopBannersScreen extends ConsumerStatefulWidget {
  const ShopBannersScreen({super.key});

  @override
  ConsumerState<ShopBannersScreen> createState() => _ShopBannersScreenState();
}

class _ShopBannersScreenState extends ConsumerState<ShopBannersScreen> {
  _ShopBannerFilter _filter = _ShopBannerFilter.all;
  String _search = '';

  Future<void> _openBannerSheet({AdminBanner? banner}) async {
    final shop = ref.read(myShopProvider).asData?.value;
    final defaultTitle = (shop != null && shop.name.trim().isNotEmpty)
        ? 'عروض ${shop.name.trim()}'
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
          showAppSnackBar(context, 'تم حفظ البنر بنجاح'.tr);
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

  @override
  Widget build(BuildContext context) {
    final shopState = ref.watch(myShopProvider);
    final shop = shopState.valueOrNull;
    final awaitingShop = shopState.isLoading && !shopState.hasValue;
    final approved = shop?.visibleStatus == ShopStatus.approved;
    final bannersAsync = ref.watch(shopBannersProvider);
    final busy = ref.watch(shopCatalogActionProvider).isLoading;

    final loadedBanners = bannersAsync.valueOrNull ?? const [];
    final loadedActiveCount = loadedBanners.where((b) => b.isActive).length;
    final loadedPausedCount = loadedBanners.length - loadedActiveCount;
    final loadedQuery = _search.trim().toLowerCase();
    final loadedFilteredBanners = loadedBanners.where((item) {
      if (_filter == _ShopBannerFilter.active && !item.isActive) return false;
      if (_filter == _ShopBannerFilter.paused && item.isActive) return false;
      if (loadedQuery.isNotEmpty) {
        final haystack =
            '${item.title} ${item.subtitle ?? ''} ${item.styleConfig.badgeText ?? ''}'
                .toLowerCase();
        if (!haystack.contains(loadedQuery)) return false;
      }
      return true;
    }).toList();

    return ShopScaffold(
      title: 'بنرات المتجر'.tr,
      showBack: false,
      showBottomNav: true,
      appBarBottom: !approved || loadedBanners.isEmpty
          ? null
          : AppFilterToolbar(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
              searchValue: _search,
              searchHint: 'ابحث في بنرات متجرك...',
              onSearchChanged: (val) => setState(() => _search = val),
              quickOptions: [
                AppQuickFilterOption(
                  id: 'shop_banner_all',
                  label: 'الكل',
                  count: loadedBanners.length,
                  selected: _filter == _ShopBannerFilter.all,
                  onTap: () => setState(() => _filter = _ShopBannerFilter.all),
                ),
                AppQuickFilterOption(
                  id: 'shop_banner_active',
                  label: 'نشط',
                  count: loadedActiveCount,
                  selected: _filter == _ShopBannerFilter.active,
                  onTap: () =>
                      setState(() => _filter = _ShopBannerFilter.active),
                ),
                AppQuickFilterOption(
                  id: 'shop_banner_paused',
                  label: 'متوقف',
                  count: loadedPausedCount,
                  selected: _filter == _ShopBannerFilter.paused,
                  onTap: () =>
                      setState(() => _filter = _ShopBannerFilter.paused),
                ),
              ],
              totalCount: loadedBanners.length,
              filteredCount: loadedFilteredBanners.length,
              hasActiveCustomization:
                  _filter != _ShopBannerFilter.all || _search.trim().isNotEmpty,
              onClearAll: () => setState(() {
                _filter = _ShopBannerFilter.all;
                _search = '';
              }),
              showCountWhenUnfiltered: true,
            ),
      bottom: approved
          ? AppButton(
              label: 'إضافة بنر جديد'.tr,
              leading: const Icon(AppIcons.add, size: 18),
              isLoading: busy,
              onPressed: () => _openBannerSheet(),
            )
          : null,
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

                final q = _search.trim().toLowerCase();
                final filtered = items.where((item) {
                  if (_filter == _ShopBannerFilter.active && !item.isActive) {
                    return false;
                  }
                  if (_filter == _ShopBannerFilter.paused && item.isActive) {
                    return false;
                  }
                  if (q.isNotEmpty) {
                    final haystack =
                        '${item.title} ${item.subtitle ?? ''} ${item.styleConfig.badgeText ?? ''}'
                            .toLowerCase();
                    if (!haystack.contains(q)) return false;
                  }
                  return true;
                }).toList();

                return filtered.isEmpty
                    ? ShopCenteredEmptyView(
                        onRefresh: () => ref.refresh(shopBannersProvider.future),
                        title: 'لا توجد نتائج مطابقة',
                        message: 'جرّب تغيير البحث أو اختيار عرض الكل.',
                      )
                    : AppRefreshIndicator(
                        onRefresh: () => ref.refresh(shopBannersProvider.future),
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
                            return BannerManagementCard(
                              banner: item,
                              busy: busy,
                              originLabel: item.isAutoOffer
                                  ? 'بنر عروض تلقائي'
                                  : null,
                              fallbackBadgeLabel: item.isAutoOffer
                                  ? 'عروض المحل'
                                  : 'بنر المتجر',
                              onEdit: () => _openBannerSheet(banner: item),
                              onToggleActive: (val) =>
                                  _toggleBannerActive(item, val),
                              onDelete: () => _confirmDeleteBanner(item),
                            );
                          },
                        ),
                      );
              },
            ),
    );
  }
}
