import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_text_field.dart';
import 'fashion_brands.dart';

/// Effortless 1-tap fashion brand picker for Shop product forms:
/// - Popular global brand chips with crisp offline vector logos
/// - "All Brands" searchable bottom sheet (46+ global brands, AR & EN search)
/// - "Other" chip that smoothly reveals a custom text field for any other brand
class BrandPickerField extends StatefulWidget {
  const BrandPickerField({
    super.key,
    required this.controller,
    required this.isCustom,
    required this.onCustomChanged,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool isCustom;
  final ValueChanged<bool> onCustomChanged;
  final VoidCallback onChanged;

  @override
  State<BrandPickerField> createState() => _BrandPickerFieldState();
}

class _BrandPickerFieldState extends State<BrandPickerField> {
  final FocusNode _customFocusNode = FocusNode();

  @override
  void dispose() {
    _customFocusNode.dispose();
    super.dispose();
  }

  void _selectPreset(FashionBrand brand) {
    AppHaptics.selection();
    final currentMatch = FashionBrands.findByName(widget.controller.text);
    if (!widget.isCustom && currentMatch?.id == brand.id) {
      // Tap again to deselect (brand is optional)
      widget.controller.clear();
      widget.onChanged();
      return;
    }
    widget.onCustomChanged(false);
    widget.controller.text = brand.name;
    widget.onChanged();
  }

  void _activateOther() {
    AppHaptics.selection();
    if (widget.isCustom) {
      widget.onCustomChanged(false);
      widget.controller.clear();
      widget.onChanged();
      return;
    }
    if (FashionBrands.findByName(widget.controller.text) != null) {
      widget.controller.clear();
    }
    widget.onCustomChanged(true);
    widget.onChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _customFocusNode.requestFocus();
    });
  }

  Future<void> _openAllBrandsSheet() async {
    AppHaptics.tap();
    final selected = await AppBottomSheet.show<_BrandSheetResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      maxHeightFactor: 0.78,
      child: _AllBrandsPickerSheet(
        currentBrand: FashionBrands.findByName(widget.controller.text),
      ),
    );
    if (!mounted || selected == null) return;
    if (selected.chooseOther) {
      if (!widget.isCustom) {
        if (FashionBrands.findByName(widget.controller.text) != null) {
          widget.controller.clear();
        }
        widget.onCustomChanged(true);
        widget.onChanged();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _customFocusNode.requestFocus();
      });
    } else if (selected.brand != null) {
      widget.onCustomChanged(false);
      widget.controller.text = selected.brand!.name;
      widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentText = widget.controller.text.trim();
    final matchedBrand = widget.isCustom
        ? null
        : FashionBrands.findByName(currentText);

    // Build visible chips: popular brands + selected brand if picked from full list
    final chips = <FashionBrand>[
      ...kPopularShopBrands,
      if (matchedBrand != null &&
          !kPopularShopBrands.any((b) => b.id == matchedBrand.id))
        matchedBrand,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'العلامة التجارية / الماركة'.tr,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: AppFont.bold,
                  color: AppColors.text,
                ),
              ),
            ),
            if (currentText.isNotEmpty)
              InkWell(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                onTap: () {
                  AppHaptics.selection();
                  widget.onCustomChanged(false);
                  widget.controller.clear();
                  widget.onChanged();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(color: AppColors.primaryBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (matchedBrand != null &&
                          matchedBrand.hasVectorLogo) ...[
                        BrandLogoMark(
                          brand: matchedBrand,
                          width: 16,
                          height: 12,
                          color: AppColors.primaryDark,
                        ),
                        const SizedBox(width: 5),
                      ],
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          currentText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: AppFont.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        AppIcons.close,
                        size: 13,
                        color: AppColors.primaryDark,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final brand in chips)
              _BrandChip(
                brand: brand,
                selected: !widget.isCustom && matchedBrand?.id == brand.id,
                onTap: () => _selectPreset(brand),
              ),
            // Searchable full global brand directory
            _ActionBrandChip(
              icon: AppIcons.search,
              label: 'كل الماركات'.tr,
              selected: false,
              onTap: _openAllBrandsSheet,
            ),
            // "Other" chip opening custom brand text input
            _ActionBrandChip(
              icon: widget.isCustom ? Icons.edit_rounded : AppIcons.add,
              label: 'أخرى'.tr,
              selected: widget.isCustom,
              onTap: _activateOther,
            ),
          ],
        ),
        AnimatedSize(
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          alignment: Alignment.topCenter,
          child: widget.isCustom
              ? Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: AppTextField(
                    controller: widget.controller,
                    focusNode: _customFocusNode,
                    label: 'اكتب اسم الماركة'.tr,
                    hint: 'مثال: اسم علامتك الخاصة أو ماركة أخرى'.tr,
                    onChanged: (_) => widget.onChanged(),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _BrandChip extends StatelessWidget {
  const _BrandChip({
    required this.brand,
    required this.selected,
    required this.onTap,
  });

  final FashionBrand brand;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.primaryDark : AppColors.text;
    return Material(
      color: selected ? AppColors.primarySoft : AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (brand.hasVectorLogo) ...[
                BrandLogoMark(
                  brand: brand,
                  width: 18,
                  height: 13,
                  color: fg,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                brand.name,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? AppFont.bold : AppFont.semiBold,
                  color: fg,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionBrandChip extends StatelessWidget {
  const _ActionBrandChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onPrimary : AppColors.primary;
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.primaryBorder,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: AppFont.bold,
                  color: fg,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandSheetResult {
  const _BrandSheetResult({this.brand, this.chooseOther = false});
  final FashionBrand? brand;
  final bool chooseOther;
}

class _AllBrandsPickerSheet extends StatefulWidget {
  const _AllBrandsPickerSheet({this.currentBrand});

  final FashionBrand? currentBrand;

  @override
  State<_AllBrandsPickerSheet> createState() => _AllBrandsPickerSheetState();
}

class _AllBrandsPickerSheetState extends State<_AllBrandsPickerSheet> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = kFashionBrands
        .where((b) => b.matchesQuery(_query))
        .toList(growable: false);

    return AppBottomSheetScaffold(
      title: 'اختر العلامة التجارية'.tr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller: _searchCtrl,
            hint: 'ابحث عن ماركة...'.tr,
            prefixIcon: AppIcons.search,
            onChanged: (val) => setState(() => _query = val),
          ),
          const SizedBox(height: AppSpacing.md),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                'لا توجد ماركة مطابقة'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final brand in filtered)
                  _BrandChip(
                    brand: brand,
                    selected: widget.currentBrand?.id == brand.id,
                    onTap: () {
                      AppHaptics.selection();
                      Navigator.of(context).pop(_BrandSheetResult(brand: brand));
                    },
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1),
          const SizedBox(height: AppSpacing.sm),
          InkWell(
            borderRadius: BorderRadius.circular(AppRadii.md),
            onTap: () {
              AppHaptics.selection();
              Navigator.of(
                context,
              ).pop(const _BrandSheetResult(chooseOther: true));
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadii.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(AppIcons.add, size: 17, color: AppColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    'إضافة ماركة أخرى'.tr,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: AppFont.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
