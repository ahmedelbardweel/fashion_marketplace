import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../domain/models/shop.dart';

/// Shows an exact live preview of how the shop logo appears in all Customer
/// placements (Home shop strip, All Shops directory card, and Public Shop profile).
///
/// Returns:
/// - `true`: when [isConfirmUpload] is true, user confirmed uploading the picked logo;
///   when [isConfirmUpload] is false, user requested changing the existing logo.
/// - `false`: when [isConfirmUpload] is true and user wants to pick a different image.
/// - `null`: dismissed / cancelled.
Future<bool?> showShopLogoCustomerPreviewSheet(
  BuildContext context, {
  Shop? shop,
  Uint8List? pickedLogoBytes,
  String? logoUrl,
  bool isConfirmUpload = false,
  bool canChangeExisting = true,
}) {
  final shopName = (shop?.localizedName.trim().isNotEmpty ?? false)
      ? shop!.localizedName.trim()
      : 'اسم متجرك'.tr;
  final cityText = (shop?.city?.trim().isNotEmpty ?? false)
      ? shop!.city!.trim()
      : 'متجر أزياء'.tr;
  final coverUrl = shop?.coverPath?.trim();

  return AppBottomSheet.show<bool>(
    context: context,
    isScrollControlled: true,
    child: AppBottomSheetScaffold(
      title: 'معاينة الشعار لدى العميل'.tr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'هكذا سيظهر شعار متجرك للعملاء في التطبيق دون تفريغ الخلفية:'.tr,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),

          // 1) Home screen shops strip (rounded rectangle, BoxFit.contain)
          _PreviewSectionLabel(title: '1. الشريط الرئيسي للعميل'.tr),
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _HomeShopTilePreview(
                  shopName: shopName,
                  bytes: pickedLogoBytes,
                  url: logoUrl,
                ),
                const SizedBox(width: HomeDesign.departmentGridGap),
                const _MutedSiblingTilePlaceholder(),
                const SizedBox(width: HomeDesign.departmentGridGap),
                const _MutedSiblingTilePlaceholder(),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // 2) All Shops directory card (56x56 circle, BoxFit.cover)
          _PreviewSectionLabel(title: '2. قائمة المتاجر'.tr),
          const SizedBox(height: AppSpacing.xs),
          AppCard(
            child: Row(
              children: [
                Container(
                  width: ShopProfileDesign.listLogoSize,
                  height: ShopProfileDesign.listLogoSize,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.primaryBorder,
                      width: 1.5,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _LogoVisual(
                    bytes: pickedLogoBytes,
                    url: logoUrl,
                    fit: BoxFit.cover,
                    iconSize: 22,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shopName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: AppFont.bold,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        cityText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: AppFont.semiBold,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(AppIcons.forward, size: 16, color: AppColors.textMuted),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // 3) Public Shop profile header (cover + 84x84 overlapping circle)
          _PreviewSectionLabel(title: '3. صفحة المتجر العامة'.tr),
          const SizedBox(height: AppSpacing.xs),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadii.lg),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    Container(
                      height: 92,
                      width: double.infinity,
                      color: ShopProfileDesign.coverBackground,
                      child: (coverUrl != null && coverUrl.isNotEmpty)
                          ? AppNetworkImage(
                              coverUrl,
                              fit: BoxFit.cover,
                              width: double.infinity,
                              height: 92,
                              errorBuilder: (_, _, _) => Center(
                                child: Icon(
                                  AppIcons.shopActive,
                                  size: 32,
                                  color: AppColors.icon,
                                ),
                              ),
                            )
                          : Center(
                              child: Icon(
                                AppIcons.shopActive,
                                size: 32,
                                color: AppColors.icon,
                              ),
                            ),
                    ),
                    Positioned(
                      bottom: -(ShopProfileDesign.logoSize / 2),
                      child: Container(
                        width: ShopProfileDesign.logoSize,
                        height: ShopProfileDesign.logoSize,
                        decoration: BoxDecoration(
                          color: ShopProfileDesign.logoBackground,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ShopProfileDesign.logoBorder,
                            width: ShopProfileDesign.logoBorderWidth,
                          ),
                          boxShadow: AppShadows.soft,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: _LogoVisual(
                          bytes: pickedLogoBytes,
                          url: logoUrl,
                          fit: BoxFit.cover,
                          iconSize: 32,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: (ShopProfileDesign.logoSize / 2) + 8),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  child: Column(
                    children: [
                      Text(
                        shopName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: ShopProfileDesign.nameWeight,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            AppIcons.location,
                            size: 13,
                            color: AppColors.icon,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            cityText,
                            style: TextStyle(
                              fontSize: 12,
                              color: ShopProfileDesign.metaColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          if (isConfirmUpload) ...[
            AppButton(
              label: 'اعتماد ورفع الشعار'.tr,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'اختيار صورة أخرى'.tr,
              variant: AppButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ] else ...[
            if (canChangeExisting) ...[
              AppButton(
                label: 'تغيير الشعار'.tr,
                onPressed: () => Navigator.of(context).pop(true),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            AppButton(
              label: 'إغلاق'.tr,
              variant: AppButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
    ),
  );
}

class _PreviewSectionLabel extends StatelessWidget {
  const _PreviewSectionLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: AppFont.bold,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _HomeShopTilePreview extends StatelessWidget {
  const _HomeShopTilePreview({
    required this.shopName,
    this.bytes,
    this.url,
  });

  final String shopName;
  final Uint8List? bytes;
  final String? url;

  @override
  Widget build(BuildContext context) {
    const tileWidth = 74.0;
    const tileHeight = 46.0;

    return SizedBox(
      width: tileWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: tileWidth,
            height: tileHeight,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                HomeDesign.departmentCornerRadius,
              ),
              color: AppColors.surfaceAlt,
              border: Border.all(color: AppColors.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                HomeDesign.departmentCornerRadius,
              ),
              child: _LogoVisual(
                bytes: bytes,
                url: url,
                fit: BoxFit.contain,
                iconSize: HomeDesign.departmentIconSize - 2,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            shopName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: HomeDesign.departmentLabelSize,
              fontWeight: FontWeight.w700,
              height: 1.2,
              color: AppColors.text,
            ),
          ),
        ],
      ),
    );
  }
}

class _MutedSiblingTilePlaceholder extends StatelessWidget {
  const _MutedSiblingTilePlaceholder();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 74,
      child: Opacity(
        opacity: 0.42,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 74,
              height: 46,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(
                  HomeDesign.departmentCornerRadius,
                ),
                color: AppColors.surfaceAlt,
                border: Border.all(color: AppColors.border),
              ),
              alignment: Alignment.center,
              child: Icon(
                AppIcons.shopActive,
                size: 20,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Container(
              width: 44,
              height: 8,
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogoVisual extends StatelessWidget {
  const _LogoVisual({
    this.bytes,
    this.url,
    required this.fit,
    required this.iconSize,
  });

  final Uint8List? bytes;
  final String? url;
  final BoxFit fit;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    if (bytes != null && bytes!.isNotEmpty) {
      return Image.memory(
        bytes!,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
      );
    }
    if (url != null && url!.trim().isNotEmpty) {
      return AppNetworkImage(
        url!.trim(),
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => Center(
          child: Icon(
            AppIcons.shopActive,
            size: iconSize,
            color: AppColors.primary,
          ),
        ),
      );
    }
    return Center(
      child: Icon(
        AppIcons.shopActive,
        size: iconSize,
        color: AppColors.primary,
      ),
    );
  }
}
