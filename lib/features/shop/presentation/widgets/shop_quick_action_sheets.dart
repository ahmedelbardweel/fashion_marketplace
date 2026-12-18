import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/banners/banner_editor_screen.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../domain/models/shop.dart';
import '../../domain/models/shop_product.dart';
import '../providers/shop_catalog_providers.dart';
import '../providers/shop_providers.dart';
import 'shop_components.dart';

/// Opens the full Banner Editor directly from the Dashboard to create a new
/// shop banner without navigating to the Banners management screen.
Future<void> showShopQuickBannerEditor(
  BuildContext context,
  WidgetRef ref,
) async {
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
    banner: null,
    defaultTitle: defaultTitle,
    defaultCtaLabel: 'تصفح المحل'.tr,
    fallbackBadgeLabel: 'بنر المتجر',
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
        id: null,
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
      if (context.mounted) {
        showAppSnackBar(
          context,
          'تم إرسال البنر لمراجعة الإدارة — سيظهر للعملاء فور الموافقة'.tr,
        );
      }
      return null;
    },
  );
}

/// Opens a quick Send Notification sheet directly from the Shop Dashboard.
Future<void> showShopQuickSendNotificationSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final formKey = GlobalKey<FormState>();
  final titleCtrl = TextEditingController();
  final bodyCtrl = TextEditingController();
  var scope = 'shop_customers';
  var sending = false;

  await AppBottomSheet.show<void>(
    context: context,
    isScrollControlled: true,
    child: StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        Future<void> submit() async {
          FocusScope.of(sheetCtx).unfocus();
          if (formKey.currentState?.validate() != true) return;
          setSheetState(() => sending = true);
          final actions = ref.read(shopCatalogActionProvider.notifier);
          final ok = await actions.sendNotification(
            title: titleCtrl.text.trim(),
            body: bodyCtrl.text.trim(),
            scope: scope,
          );
          if (!context.mounted) return;
          if (!ok) {
            if (sheetCtx.mounted) setSheetState(() => sending = false);
            final err = ref.read(shopCatalogActionProvider).error;
            showAppSnackBar(
              context,
              err == null ? 'تعذر إرسال الإشعار'.tr : actions.errorMessage(err),
              isError: true,
            );
            return;
          }
          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
          showAppSnackBar(context, 'تم إرسال الإشعار للعملاء بنجاح'.tr);
        }

        return AppBottomSheetScaffold(
          title: 'إرسال إشعار للعملاء'.tr,
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: titleCtrl,
                  label: 'العنوان'.tr,
                  enabled: !sending,
                  validator: (v) => Validators.required(v, field: 'العنوان'.tr),
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: bodyCtrl,
                  label: 'المحتوى'.tr,
                  maxLines: 3,
                  enabled: !sending,
                  validator: (v) => Validators.required(v, field: 'المحتوى'.tr),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'الجمهور'.tr,
                  style: Theme.of(sheetCtx).textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final option in [
                      ('shop_customers', 'عملاء المحل'.tr),
                      ('all_customers', 'جميع العملاء'.tr),
                    ])
                      ChoiceChip(
                        label: Text(option.$2),
                        selected: scope == option.$1,
                        onSelected: sending
                            ? null
                            : AppHaptics.change(
                                (_) => setSheetState(() => scope = option.$1),
                              ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: 'إرسال الإشعار'.tr,
                  isLoading: sending,
                  onPressed: submit,
                ),
              ],
            ),
          ),
        );
      },
    ),
  ).whenComplete(() {
    titleCtrl.dispose();
    bodyCtrl.dispose();
  });
}

/// Opens the Shop Delivery Fee editor sheet directly from the Dashboard.
Future<void> showShopQuickDeliveryFeeSheet(
  BuildContext context,
  WidgetRef ref,
  Shop shop,
) async {
  final feeCtrl = TextEditingController(
    text: shop.deliveryFee > 0
        ? shop.deliveryFee.toStringAsFixed(
            shop.deliveryFee.truncateToDouble() == shop.deliveryFee ? 0 : 2,
          )
        : '0',
  );
  var saving = false;

  await AppBottomSheet.show<void>(
    context: context,
    isScrollControlled: true,
    child: StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        Future<void> save() async {
          FocusScope.of(sheetCtx).unfocus();
          final raw = feeCtrl.text.trim().replaceAll('٫', '.');
          final fee = double.tryParse(raw);
          if (fee == null || fee < 0 || fee > 5000) {
            showAppSnackBar(
              context,
              'يرجى إدخال قيمة توصيل صحيحة (0 أو أكثر)'.tr,
              isError: true,
            );
            return;
          }
          setSheetState(() => saving = true);
          final actions = ref.read(shopCatalogActionProvider.notifier);
          final ok = await actions.updateDeliveryFee(fee);
          if (!context.mounted) return;
          if (!ok) {
            if (sheetCtx.mounted) setSheetState(() => saving = false);
            final err = ref.read(shopCatalogActionProvider).error;
            showAppSnackBar(
              context,
              err == null
                  ? 'تعذر حفظ قيمة التوصيل'.tr
                  : actions.errorMessage(err),
              isError: true,
            );
            return;
          }
          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
          showAppSnackBar(context, 'تم تحديث رسوم التوصيل بنجاح'.tr);
        }

        return AppBottomSheetScaffold(
          title: 'سعر التوصيل الخاص بالمحل'.tr,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [0, 10, 15, 20, 25, 30].map((preset) {
                  return ActionChip(
                    label: Text(
                      preset == 0 ? 'مجاناً (0 ₪)'.tr : '$preset ₪',
                    ),
                    onPressed: saving
                        ? null
                        : () {
                            AppHaptics.selection();
                            setSheetState(() => feeCtrl.text = '$preset');
                          },
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: feeCtrl,
                label: 'قيمة التوصيل بالشيكل (₪)'.tr,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                prefixIcon: IconsaxPlusLinear.truck_fast,
                enabled: !saving,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: 'حفظ قيمة التوصيل'.tr,
                isLoading: saving,
                onPressed: save,
              ),
            ],
          ),
        );
      },
    ),
  ).whenComplete(feeCtrl.dispose);
}

/// Opens the Edit Shop Profile sheet directly from the Dashboard.
Future<void> showShopQuickEditProfileSheet(
  BuildContext context,
  WidgetRef ref,
  Shop shop,
) async {
  final user = ref.read(authControllerProvider).user;
  final nameCtrl = TextEditingController(text: shop.name);
  final descCtrl = TextEditingController(text: shop.description ?? '');
  final cityCtrl = TextEditingController(text: shop.city ?? '');
  final addressCtrl = TextEditingController(text: shop.address ?? '');
  final regCtrl = TextEditingController(text: shop.commercialRegister ?? '');
  final ownerCtrl = TextEditingController(
    text: user?.fullName ?? shop.ownerName ?? '',
  );
  final phoneCtrl = TextEditingController(
    text: user?.phone ?? shop.ownerPhone ?? '',
  );
  final formKey = GlobalKey<FormState>();
  var saving = false;

  await AppBottomSheet.show<void>(
    context: context,
    isScrollControlled: true,
    child: StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        Future<void> save() async {
          FocusScope.of(sheetCtx).unfocus();
          if (formKey.currentState?.validate() != true) return;
          setSheetState(() => saving = true);
          final actions = ref.read(shopCatalogActionProvider.notifier);
          final ok = await actions.updateProfile(
            shopName: nameCtrl.text,
            description: descCtrl.text,
            city: cityCtrl.text,
            address: addressCtrl.text,
            commercialRegister: regCtrl.text,
            ownerName: ownerCtrl.text,
            phone: phoneCtrl.text,
          );
          if (!context.mounted) return;
          if (!ok) {
            if (sheetCtx.mounted) setSheetState(() => saving = false);
            final err = ref.read(shopCatalogActionProvider).error;
            showAppSnackBar(
              context,
              err == null ? 'تعذر حفظ الملف'.tr : actions.errorMessage(err),
              isError: true,
            );
            return;
          }
          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
          showAppSnackBar(context, 'تم تحديث بيانات المتجر بنجاح'.tr);
        }

        return AppBottomSheetScaffold(
          title: 'تعديل بيانات المتجر'.tr,
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ShopDetailsFormFields(
                  shopNameController: nameCtrl,
                  descriptionController: descCtrl,
                  cityController: cityCtrl,
                  addressController: addressCtrl,
                  registerController: regCtrl,
                  ownerNameController: ownerCtrl,
                  phoneController: phoneCtrl,
                  enabled: shop.canEdit && !saving,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: 'حفظ التعديلات'.tr,
                  isLoading: saving,
                  onPressed: shop.canEdit ? save : null,
                ),
              ],
            ),
          ),
        );
      },
    ),
  ).whenComplete(() {
    nameCtrl.dispose();
    descCtrl.dispose();
    cityCtrl.dispose();
    addressCtrl.dispose();
    regCtrl.dispose();
    ownerCtrl.dispose();
    phoneCtrl.dispose();
  });
}

/// Opens a fast 1-tap New Offer sheet right from the Shop Dashboard:
/// pick any product from your shop, choose discount % + duration + optional
/// title, preview the final price, and publish the offer immediately.
Future<void> showShopQuickOfferSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final percentCtrl = TextEditingController(text: '20');
  final titleCtrl = TextEditingController();
  ShopProduct? selectedProduct;
  var durationDays = 7;
  var saving = false;

  // Ensure products are loaded so the shop owner immediately sees their items.
  if (ref.read(shopProductsPaginatedProvider).items.isEmpty) {
    ref.read(shopProductsPaginatedProvider.notifier).refresh();
  }

  await AppBottomSheet.show<void>(
    context: context,
    isScrollControlled: true,
    child: Consumer(
      builder: (sheetCtx, sheetRef, _) {
        final productsState = sheetRef.watch(shopProductsPaginatedProvider);
        final items = productsState.items;
        if (selectedProduct == null && items.isNotEmpty) {
          selectedProduct = items.first;
        }

        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final pct =
                double.tryParse(percentCtrl.text.trim().replaceAll('٫', '.')) ??
                0;
            final basePrice = selectedProduct?.basePrice ?? 0;
            final discountAmount = (basePrice > 0 && pct > 0 && pct <= 90)
                ? ((basePrice * pct / 100) * 100).round() / 100
                : 0.0;
            final finalPrice = (basePrice - discountAmount).clamp(0.0, basePrice);

            Future<void> applyOffer() async {
              final target = selectedProduct;
              if (target == null) {
                showAppSnackBar(
                  context,
                  'أضف منتجاً أولاً لتفعيل عرض عليه'.tr,
                  isError: true,
                );
                return;
              }
              if (pct < 1 || pct > 90 || discountAmount <= 0) {
                showAppSnackBar(
                  context,
                  'يرجى إدخال نسبة خصم بين 1% و 90%'.tr,
                  isError: true,
                );
                return;
              }
              setSheetState(() => saving = true);
              final now = DateTime.now();
              final actions = ref.read(shopCatalogActionProvider.notifier);
              final ok = await actions.setProductOffer(
                productId: target.id,
                discountAmount: discountAmount,
                startsAt: now,
                endsAt: now.add(Duration(days: durationDays)),
                offerTitle: titleCtrl.text.trim().isEmpty
                    ? null
                    : titleCtrl.text.trim(),
              );
              if (!context.mounted) return;
              if (!ok) {
                if (ctx.mounted) setSheetState(() => saving = false);
                final err = ref.read(shopCatalogActionProvider).error;
                showAppSnackBar(
                  context,
                  err == null ? 'تعذر تفعيل العرض'.tr : actions.errorMessage(err),
                  isError: true,
                );
                return;
              }
              if (ctx.mounted) Navigator.of(ctx).pop();
              showAppSnackBar(
                context,
                AppLang.isEn
                    ? '${pct.round()}% discount activated on "${target.localizedName}"'
                    : 'تم تفعيل خصم ${pct.round()}% على «${target.name}» بنجاح',
              );
            }

            return AppBottomSheetScaffold(
              title: 'إضافة عرض جديد'.tr,
              child: items.isEmpty && !productsState.isInitialLoading
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.md,
                      ),
                      child: Text(
                        'لا توجد منتجات في متجرك بعد. أضف منتجاً أولاً ثم فعّل عليه عرضاً.'
                            .tr,
                        textAlign: TextAlign.center,
                        style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'اختر المنتج'.tr,
                          style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                            fontWeight: AppFont.bold,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        SizedBox(
                          height: 62,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, index) {
                              final p = items[index];
                              final active = selectedProduct?.id == p.id;
                              return InkWell(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.md,
                                ),
                                onTap: saving
                                    ? null
                                    : () {
                                        AppHaptics.selection();
                                        setSheetState(
                                          () => selectedProduct = p,
                                        );
                                      },
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxWidth: 190,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? AppColors.primary
                                        : AppColors.surfaceAlt,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.md,
                                    ),
                                    border: Border.all(
                                      color: active
                                          ? AppColors.primary
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: AppFont.bold,
                                          color: active
                                              ? AppColors.onPrimary
                                              : AppColors.text,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        AppFormat.price(p.basePrice),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: AppFont.semiBold,
                                          color: active
                                              ? AppColors.onPrimary.withValues(
                                                  alpha: 0.78,
                                                )
                                              : AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'نسبة الخصم (%)'.tr,
                          style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                            fontWeight: AppFont.bold,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [10, 15, 20, 25, 30, 50].map((p) {
                            return ChoiceChip(
                              label: Text('$p%'),
                              selected: pct.round() == p,
                              onSelected: saving
                                  ? null
                                  : (_) {
                                      AppHaptics.selection();
                                      setSheetState(
                                        () => percentCtrl.text = '$p',
                                      );
                                    },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        AppTextField(
                          controller: percentCtrl,
                          label: 'نسبة الخصم %'.tr,
                          keyboardType: TextInputType.number,
                          prefixIcon: AppIcons.offers,
                          enabled: !saving,
                          onChanged: (_) => setSheetState(() {}),
                        ),
                        if (basePrice > 0 && discountAmount > 0) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            '${'السعر بعد الخصم:'.tr} ${AppFormat.price(basePrice)} ← ${AppFormat.price(finalPrice)}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: AppFont.bold,
                              color: AppColors.text,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'مدة العرض'.tr,
                          style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                            fontWeight: AppFont.bold,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            for (final d in [
                              (1, '24 ساعة'.tr),
                              (3, '3 أيام'.tr),
                              (7, 'أسبوع'.tr),
                              (14, 'أسبوعين'.tr),
                              (30, 'شهر'.tr),
                            ])
                              ChoiceChip(
                                label: Text(d.$2),
                                selected: durationDays == d.$1,
                                onSelected: saving
                                    ? null
                                    : (_) {
                                        AppHaptics.selection();
                                        setSheetState(
                                          () => durationDays = d.$1,
                                        );
                                      },
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppTextField(
                          controller: titleCtrl,
                          label: 'عنوان العرض (اختياري)'.tr,
                          hint: 'مثال: عرض نهاية الأسبوع'.tr,
                          enabled: !saving,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AppButton(
                          label: 'تفعيل العرض الآن'.tr,
                          isLoading: saving,
                          onPressed: applyOffer,
                        ),
                      ],
                    ),
            );
          },
        );
      },
    ),
  ).whenComplete(() {
    percentCtrl.dispose();
    titleCtrl.dispose();
  });
}

/// Opens a clean monochrome overview sheet of the shop's customer ratings &
/// product likes (top-rated & most-liked products) right from the Dashboard AppBar.
Future<void> showShopQuickRatingsSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  if (ref.read(shopProductsPaginatedProvider).items.isEmpty) {
    ref.read(shopProductsPaginatedProvider.notifier).refresh();
  }

  await AppBottomSheet.show<void>(
    context: context,
    isScrollControlled: true,
    child: Consumer(
      builder: (sheetCtx, sheetRef, _) {
        final state = sheetRef.watch(shopProductsPaginatedProvider);
        final items = state.items;

        final totalReviews = items.fold<int>(
          0,
          (sum, p) => sum + p.ratingCount,
        );
        final totalLikes = items.fold<int>(
          0,
          (sum, p) => sum + p.favoritesCount,
        );
        final weightedSum = items.fold<double>(
          0,
          (sum, p) => sum + (p.displayRating * p.ratingCount),
        );
        final avgRating = totalReviews > 0 ? weightedSum / totalReviews : 0.0;

        final ranked = [...items]
          ..sort((a, b) {
            final scoreA = a.displayRating * 10 + a.favoritesCount;
            final scoreB = b.displayRating * 10 + b.favoritesCount;
            final cmp = scoreB.compareTo(scoreA);
            if (cmp != 0) return cmp;
            return b.ratingCount.compareTo(a.ratingCount);
          });

        return AppBottomSheetScaffold(
          title: 'تقييمات وإعجابات المتجر'.tr,
          child: state.isInitialLoading && items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Text(
                    'لا توجد منتجات في متجرك بعد لعرض تقييماتها وإعجاباتها.'.tr,
                    textAlign: TextAlign.center,
                    style: Theme.of(sheetCtx).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(AppRadii.md),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      AppIcons.starFilled,
                                      size: 16,
                                      color: AppColors.text,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      totalReviews > 0
                                          ? avgRating.toStringAsFixed(1)
                                          : '—',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: AppFont.extraBold,
                                        color: AppColors.text,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$totalReviews ${'تقييم'.tr}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary,
                                    fontWeight: AppFont.semiBold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(AppRadii.md),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      AppIcons.heartFilled,
                                      size: 16,
                                      color: AppColors.text,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '$totalLikes',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: AppFont.extraBold,
                                        color: AppColors.text,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'إجمالي الإعجابات'.tr,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary,
                                    fontWeight: AppFont.semiBold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'أفضل منتجاتك تفاعلاً'.tr,
                      style: Theme.of(sheetCtx).textTheme.titleSmall?.copyWith(
                        fontWeight: AppFont.bold,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    for (final product in ranked.take(8))
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadii.md),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    product.localizedName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: AppFont.bold,
                                      color: AppColors.text,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    AppFormat.price(product.price),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textMuted,
                                      fontWeight: AppFont.semiBold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceAlt,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    AppIcons.starFilled,
                                    size: 12,
                                    color: AppColors.text,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    product.hasRatings
                                        ? '${product.displayRating.toStringAsFixed(1)} (${product.ratingCount})'
                                        : '0',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: AppFont.bold,
                                      color: AppColors.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceAlt,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    AppIcons.heartFilled,
                                    size: 12,
                                    color: AppColors.text,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '${product.favoritesCount}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: AppFont.bold,
                                      color: AppColors.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        );
      },
    ),
  );
}
