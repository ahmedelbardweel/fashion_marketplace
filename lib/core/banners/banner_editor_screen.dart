import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import '../theme/app_design.dart';
import '../utils/media_picker.dart';
import '../utils/snackbar_utils.dart';
import '../utils/validators.dart';
import '../widgets/app_bar_circle_button.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import '../widgets/promo_banner_carousel.dart';
import 'banner_style_config.dart';

/// Selectable target item (product, category, or shop) for banner deep-linking.
class BannerLinkOption {
  const BannerLinkOption({
    required this.id,
    required this.label,
    this.subtitle,
  });

  final String id;
  final String label;
  final String? subtitle;
}

/// Payload emitted when saving a banner from [BannerEditorScreen].
class BannerEditorPayload {
  const BannerEditorPayload({
    required this.title,
    required this.subtitle,
    required this.imagePath,
    required this.ctaLabel,
    required this.isActive,
    required this.sortOrder,
    required this.styleConfig,
    required this.targetType,
    required this.targetId,
    required this.audienceStyle,
    required this.startsAt,
    required this.endsAt,
  });

  final String title;
  final String? subtitle;
  final String? imagePath;
  final String? ctaLabel;
  final bool isActive;
  final int sortOrder;
  final BannerStyleConfig styleConfig;
  final BannerTargetType targetType;
  final String? targetId;
  final BannerAudienceStyle audienceStyle;
  final DateTime? startsAt;
  final DateTime? endsAt;
}

typedef BannerImageUploader = Future<String> Function(PickedBytes picked);
typedef BannerSaveCallback =
    Future<String?> Function(BannerEditorPayload payload);
typedef BannerDeleteCallback = Future<String?> Function();

/// Opens the dedicated full-screen Banner Studio page shared between Shop & Admin.
Future<void> openBannerEditorScreen({
  required BuildContext context,
  AdminBanner? banner,
  required String defaultTitle,
  required String defaultCtaLabel,
  required String fallbackBadgeLabel,
  bool isShopContext = false,
  bool showSortOrder = false,
  String? currentShopId,
  List<BannerLinkOption> products = const [],
  List<BannerLinkOption> categories = const [],
  List<BannerLinkOption> shops = const [],
  required BannerImageUploader onUploadImage,
  required BannerSaveCallback onSave,
  BannerDeleteCallback? onDelete,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => BannerEditorScreen(
        banner: banner,
        defaultTitle: defaultTitle,
        defaultCtaLabel: defaultCtaLabel,
        fallbackBadgeLabel: fallbackBadgeLabel,
        isShopContext: isShopContext,
        showSortOrder: showSortOrder,
        currentShopId: currentShopId,
        products: products,
        categories: categories,
        shops: shops,
        onUploadImage: onUploadImage,
        onSave: onSave,
        onDelete: onDelete,
      ),
    ),
  );
}

enum _EditorTab { design, typography, targeting }

class BannerEditorScreen extends StatefulWidget {
  const BannerEditorScreen({
    super.key,
    this.banner,
    required this.defaultTitle,
    required this.defaultCtaLabel,
    required this.fallbackBadgeLabel,
    this.isShopContext = false,
    this.showSortOrder = false,
    this.currentShopId,
    this.products = const [],
    this.categories = const [],
    this.shops = const [],
    required this.onUploadImage,
    required this.onSave,
    this.onDelete,
  });

  final AdminBanner? banner;
  final String defaultTitle;
  final String defaultCtaLabel;
  final String fallbackBadgeLabel;
  final bool isShopContext;
  final bool showSortOrder;
  final String? currentShopId;
  final List<BannerLinkOption> products;
  final List<BannerLinkOption> categories;
  final List<BannerLinkOption> shops;
  final BannerImageUploader onUploadImage;
  final BannerSaveCallback onSave;
  final BannerDeleteCallback? onDelete;

  @override
  State<BannerEditorScreen> createState() => _BannerEditorScreenState();
}

class _BannerEditorScreenState extends State<BannerEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;
  late final TextEditingController _ctaCtrl;
  late final TextEditingController _badgeCtrl;
  late final TextEditingController _sortCtrl;

  _EditorTab _tab = _EditorTab.design;
  late String _imagePath;
  late bool _isActive;
  late BannerStyleConfig _styleConfig;
  late BannerTargetType _targetType;
  String? _targetId;
  late BannerAudienceStyle _audienceStyle;
  DateTime? _startsAt;
  DateTime? _endsAt;

  bool _uploading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final b = widget.banner;
    _titleCtrl = TextEditingController(
      text: b != null ? b.title : widget.defaultTitle,
    );
    _subtitleCtrl = TextEditingController(text: b?.subtitle ?? '');
    _ctaCtrl = TextEditingController(
      text: (b?.ctaLabel?.trim().isNotEmpty ?? false)
          ? b!.ctaLabel!.trim()
          : widget.defaultCtaLabel,
    );
    _styleConfig = b?.styleConfig ?? BannerStyleConfig.defaults;
    _badgeCtrl = TextEditingController(text: _styleConfig.badgeText ?? '');
    _sortCtrl = TextEditingController(text: (b?.sortOrder ?? 0).toString());
    _imagePath = b?.imagePath ?? '';
    _isActive = b?.isActive ?? true;
    _targetType = b?.targetType ?? BannerTargetType.defaultAction;
    _targetId = b?.targetId;
    _audienceStyle = b?.audienceStyle ?? BannerAudienceStyle.all;
    _startsAt = b?.startsAt;
    _endsAt = b?.endsAt;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    _ctaCtrl.dispose();
    _badgeCtrl.dispose();
    _sortCtrl.dispose();
    super.dispose();
  }

  AdminBanner _buildDraftBanner() {
    final trimmedTitle = _titleCtrl.text.trim();
    final trimmedSubtitle = _subtitleCtrl.text.trim();
    final trimmedCta = _ctaCtrl.text.trim();
    final trimmedBadge = _badgeCtrl.text.trim();
    final effectiveStyle = _styleConfig.copyWith(
      badgeText: trimmedBadge.isEmpty ? null : trimmedBadge,
      clearBadgeText: trimmedBadge.isEmpty,
    );

    return AdminBanner(
      id: widget.banner?.id ?? 'preview',
      title: trimmedTitle.isEmpty ? 'عنوان البنر الرئيسي'.tr : trimmedTitle,
      subtitle: trimmedSubtitle.isEmpty ? null : trimmedSubtitle,
      imagePath: _imagePath.trim().isEmpty ? null : _imagePath.trim(),
      isActive: _isActive,
      sortOrder: int.tryParse(_sortCtrl.text.trim()) ?? 0,
      shopId:
          widget.banner?.shopId ??
          (widget.isShopContext ? (widget.currentShopId ?? 'shop') : null),
      isAutoOffer: widget.banner?.isAutoOffer ?? false,
      ctaLabel: trimmedCta.isEmpty ? widget.defaultCtaLabel : trimmedCta,
      styleConfig: effectiveStyle,
      targetType: _targetType,
      targetId: _targetId,
      audienceStyle: _audienceStyle,
      startsAt: _startsAt,
      endsAt: _endsAt,
    );
  }

  Future<void> _pickAndUploadImage() async {
    final picked = await MediaPicker.pickImage();
    if (picked == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final url = await widget.onUploadImage(picked);
      if (!mounted) return;
      setState(() {
        _imagePath = url;
        _uploading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _uploading = false);
      showAppSnackBar(context, error.toString(), isError: true);
    }
  }

  Future<void> _pickScheduleDate({required bool isStart}) async {
    final now = DateTime.now();
    final initial = isStart
        ? (_startsAt ?? now)
        : (_endsAt ??
              (_startsAt != null
                  ? _startsAt!.add(const Duration(days: 7))
                  : now.add(const Duration(days: 7))));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startsAt = DateTime(picked.year, picked.month, picked.day, 0, 0);
      } else {
        _endsAt = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      }
    });
  }

  Future<void> _handleSave() async {
    FocusScope.of(context).unfocus();

    final isImageOnly = _styleConfig.layout == BannerLayoutStyle.imageOnly;
    if (!isImageOnly && _titleCtrl.text.trim().isEmpty) {
      setState(() => _tab = _EditorTab.typography);
      showAppSnackBar(context, 'عنوان البنر مطلوب'.tr, isError: true);
      return;
    }
    if (isImageOnly && _imagePath.trim().isEmpty) {
      setState(() => _tab = _EditorTab.design);
      showAppSnackBar(
        context,
        'يرجى اختيار صورة لنمط الصورة الكاملة'.tr,
        isError: true,
      );
      return;
    }
    if (_startsAt != null &&
        _endsAt != null &&
        !_endsAt!.isAfter(_startsAt!)) {
      setState(() => _tab = _EditorTab.targeting);
      showAppSnackBar(
        context,
        'تاريخ الانتهاء يجب أن يكون بعد تاريخ البداية'.tr,
        isError: true,
      );
      return;
    }

    final needsTargetId =
        _targetType == BannerTargetType.product ||
        _targetType == BannerTargetType.category ||
        (_targetType == BannerTargetType.shop && !widget.isShopContext);
    if (needsTargetId && (_targetId == null || _targetId!.trim().isEmpty)) {
      setState(() => _tab = _EditorTab.targeting);
      showAppSnackBar(
        context,
        'يرجى اختيار الوجهة المطلوبة للبنر'.tr,
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    final trimmedBadge = _badgeCtrl.text.trim();
    final effectiveStyle = _styleConfig.copyWith(
      badgeText: trimmedBadge.isEmpty ? null : trimmedBadge,
      clearBadgeText: trimmedBadge.isEmpty,
    );
    final resolvedTargetId =
        _targetType == BannerTargetType.shop && widget.isShopContext
        ? widget.currentShopId
        : (needsTargetId ? _targetId : null);

    final errorMessage = await widget.onSave(
      BannerEditorPayload(
        title: _titleCtrl.text.trim().isEmpty
            ? (widget.defaultTitle.trim().isEmpty
                  ? 'بنر إعلاني'.tr
                  : widget.defaultTitle.trim())
            : _titleCtrl.text.trim(),
        subtitle: _subtitleCtrl.text.trim().isEmpty
            ? null
            : _subtitleCtrl.text.trim(),
        imagePath: _imagePath.trim().isEmpty ? null : _imagePath.trim(),
        ctaLabel: _ctaCtrl.text.trim().isEmpty
            ? widget.defaultCtaLabel
            : _ctaCtrl.text.trim(),
        isActive: _isActive,
        sortOrder: int.tryParse(_sortCtrl.text.trim()) ?? 0,
        styleConfig: effectiveStyle,
        targetType: _targetType,
        targetId: resolvedTargetId,
        audienceStyle: _audienceStyle,
        startsAt: _startsAt,
        endsAt: _endsAt,
      ),
    );

    if (!mounted) return;
    if (errorMessage != null) {
      setState(() => _saving = false);
      showAppSnackBar(context, errorMessage, isError: true);
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _confirmAndDelete() async {
    if (widget.onDelete == null) return;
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

    setState(() => _saving = true);
    final errorMessage = await widget.onDelete!();
    if (!mounted) return;
    if (errorMessage != null) {
      setState(() => _saving = false);
      showAppSnackBar(context, errorMessage, isError: true);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final draft = _buildDraftBanner();
    final isFramed = _styleConfig.layout == BannerLayoutStyle.framed;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppBarDesign.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleSpacing: AppSpacing.sm,
        leadingWidth: 56,
        leading: AppBarCircleButton(
          tooltip: 'رجوع'.tr,
          icon: AppIcons.back,
          onTap: _saving ? null : () => Navigator.of(context).maybePop(),
          margin: const EdgeInsetsDirectional.only(start: AppSpacing.md),
        ),
        title: Text(
          (widget.banner == null ? 'تخصيص بنر جديد' : 'تخصيص البنر').tr,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: AppFont.bold,
            color: AppColors.text,
          ),
        ),
        actions: [
          if (widget.banner != null && widget.onDelete != null)
            AppBarCircleButton(
              tooltip: 'حذف البنر'.tr,
              icon: AppIcons.delete,
              iconColor: AppColors.textSecondary,
              onTap: _saving || _uploading ? null : _confirmAndDelete,
              margin: const EdgeInsetsDirectional.only(end: AppSpacing.md),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Pinned Live WYSIWYG Preview Studio Canvas
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm + 2,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'معاينة مباشرة'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: AppFont.bold,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            _styleConfig.layout == BannerLayoutStyle.imageOnly
                                ? _styleConfig.layout.labelAr.tr
                                : '${_styleConfig.layout.labelAr.tr} · ${_styleConfig.titleSize.labelAr.tr} · ${_styleConfig.titleWeight.labelAr.tr}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: AppFont.semiBold,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                AnimatedContainer(
                  duration: AppMotion.fast,
                  padding: isFramed ? const EdgeInsets.all(6) : EdgeInsets.zero,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.lg),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: PromoBannerSlideCard(
                    banner: draft,
                    height: 164,
                    fallbackBadgeLabel: widget.fallbackBadgeLabel,
                    borderRadius: BorderRadius.circular(
                      isFramed ? AppRadii.md : AppRadii.lg - 1,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Clean 3-tab segmented switcher
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      _TabPill(
                        label: 'التصميم'.tr,
                        selected: _tab == _EditorTab.design,
                        onTap: () => setState(() => _tab = _EditorTab.design),
                      ),
                      _TabPill(
                        label: 'النص والخط'.tr,
                        selected: _tab == _EditorTab.typography,
                        onTap: () =>
                            setState(() => _tab = _EditorTab.typography),
                      ),
                      _TabPill(
                        label: 'الوجهة والجدولة'.tr,
                        selected: _tab == _EditorTab.targeting,
                        onTap: () =>
                            setState(() => _tab = _EditorTab.targeting),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border),

          // Scrollable customization workspace
          Expanded(
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.xl,
                ),
                child: switch (_tab) {
                  _EditorTab.design => _buildDesignTab(context),
                  _EditorTab.typography => _buildTypographyTab(context),
                  _EditorTab.targeting => _buildTargetingTab(context),
                },
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm + 2,
              AppSpacing.md,
              AppSpacing.sm + 2,
            ),
            child: AppButton(
              label: 'حفظ البنر'.tr,
              isLoading: _saving,
              onPressed: _uploading ? null : _handleSave,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesignTab(BuildContext context) {
    final hasImage = _imagePath.trim().isNotEmpty;
    final isImageOnly = _styleConfig.layout == BannerLayoutStyle.imageOnly;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionLabel(title: 'صورة البنر'.tr),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: hasImage
                          ? 'تغيير صورة البنر'.tr
                          : 'اختيار صورة من الجهاز'.tr,
                      variant: AppButtonVariant.secondary,
                      leading: const Icon(AppIcons.addPhoto, size: 18),
                      isLoading: _uploading,
                      onPressed: _saving ? null : _pickAndUploadImage,
                    ),
                  ),
                  if (hasImage) ...[
                    const SizedBox(width: AppSpacing.sm),
                    InkWell(
                      onTap: _saving || _uploading
                          ? null
                          : AppHaptics.action(
                              () => setState(() => _imagePath = ''),
                            ),
                      borderRadius: BorderRadius.circular(ButtonDesign.radius),
                      child: Container(
                        width: ButtonDesign.height,
                        height: ButtonDesign.height,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(
                            ButtonDesign.radius,
                          ),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Icon(
                          AppIcons.delete,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        _StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionLabel(title: 'نمط العرض'.tr),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: BannerLayoutStyle.values.map((layout) {
                  final selected = _styleConfig.layout == layout;
                  return _OptionChip(
                    label: layout.labelAr.tr,
                    selected: selected,
                    onTap: () => setState(() {
                      _styleConfig = _styleConfig.copyWith(layout: layout);
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              _SectionLabel(
                title: 'لوحة الألوان'.tr,
                trailing: _styleConfig.colorPreset.labelAr.tr,
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: BannerColorPreset.values.map((preset) {
                  final selected = _styleConfig.colorPreset == preset;
                  final colors = preset.gradientColors();
                  return GestureDetector(
                    onTap: AppHaptics.action(() {
                      setState(() {
                        _styleConfig = _styleConfig.copyWith(
                          colorPreset: preset,
                        );
                      });
                    }),
                    child: AnimatedContainer(
                      duration: AppMotion.fast,
                      width: 42,
                      height: 42,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected
                              ? AppColors.primary
                              : AppColors.border,
                          width: selected ? 2.2 : 1,
                        ),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: colors,
                          ),
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),

        if (hasImage) ...[
          const SizedBox(height: AppSpacing.md),
          _StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SectionLabel(title: 'تركيز الصورة'.tr),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: BannerImageFocus.values.map((focus) {
                    final selected = _styleConfig.imageFocus == focus;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: focus == BannerImageFocus.values.last ? 0 : 8,
                        ),
                        child: _OptionChip(
                          label: focus.labelAr.tr,
                          selected: selected,
                          expand: true,
                          onTap: () => setState(() {
                            _styleConfig = _styleConfig.copyWith(
                              imageFocus: focus,
                            );
                          }),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                if (!isImageOnly) ...[
                  const SizedBox(height: AppSpacing.md),
                  _SectionLabel(title: 'تعتيم الخلفية لوضوح النص'.tr),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: BannerOverlayStrength.values.map((strength) {
                      final selected = _styleConfig.overlayStrength == strength;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: strength == BannerOverlayStrength.values.last
                                ? 0
                                : 6,
                          ),
                          child: _OptionChip(
                            label: strength.labelAr.tr,
                            selected: selected,
                            expand: true,
                            onTap: () => setState(() {
                              _styleConfig = _styleConfig.copyWith(
                                overlayStrength: strength,
                              );
                            }),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTypographyTab(BuildContext context) {
    final isImageOnly = _styleConfig.layout == BannerLayoutStyle.imageOnly;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isImageOnly) ...[
          _StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      AppIcons.info,
                      size: 18,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'نمط الصورة الكاملة يعرض تصميمك الجاهز بدون نصوص أو أزرار فوق الصورة.'
                            .tr,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _titleCtrl,
                  label: 'اسم مرجعي للبنر (للوحة التحكم فقط)'.tr,
                  hint: 'مثال: بنر تخفيضات الصيف'.tr,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
        ] else ...[
          // Text inputs card
          _StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: _titleCtrl,
                  label: 'العنوان الرئيسي'.tr,
                  hint: 'مثال: خصم 30% على تشكيلة الموسم'.tr,
                  validator: (v) => Validators.required(v, field: 'العنوان'.tr),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _subtitleCtrl,
                  label: 'النص الفرعي (اختياري)'.tr,
                  hint: 'مثال: تسوق أحدث الأزياء مع توصيل سريع'.tr,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Typography Studio Card: Title size, weight, subtitle size, color, shadow
          _StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SectionLabel(
                  title: 'حجم العنوان'.tr,
                  trailing:
                      '${_styleConfig.titleSize.fontSize.toInt()} px',
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                Row(
                  children: BannerTitleSize.values.map((size) {
                    final selected = _styleConfig.titleSize == size;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: size == BannerTitleSize.values.last ? 0 : 6,
                        ),
                        child: _OptionChip(
                          label: size.labelAr.tr,
                          selected: selected,
                          expand: true,
                          dense: true,
                          onTap: () => setState(() {
                            _styleConfig = _styleConfig.copyWith(
                              titleSize: size,
                            );
                          }),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.md),

                _SectionLabel(
                  title: 'سماكة خط العنوان'.tr,
                  trailing: _styleConfig.titleWeight.labelAr.tr,
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                Row(
                  children: BannerFontWeightStyle.values.map((weight) {
                    final selected = _styleConfig.titleWeight == weight;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: weight == BannerFontWeightStyle.values.last
                              ? 0
                              : 6,
                        ),
                        child: _OptionChip(
                          label: weight.labelAr.tr,
                          selected: selected,
                          expand: true,
                          dense: true,
                          previewWeight: weight.fontWeight,
                          onTap: () => setState(() {
                            _styleConfig = _styleConfig.copyWith(
                              titleWeight: weight,
                            );
                          }),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.md),

                _SectionLabel(
                  title: 'حجم النص الفرعي'.tr,
                  trailing:
                      '${_styleConfig.subtitleSize.fontSize.toStringAsFixed(0)} px',
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                Row(
                  children: BannerSubtitleSize.values.map((size) {
                    final selected = _styleConfig.subtitleSize == size;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: size == BannerSubtitleSize.values.last ? 0 : 8,
                        ),
                        child: _OptionChip(
                          label: size.labelAr.tr,
                          selected: selected,
                          expand: true,
                          dense: true,
                          onTap: () => setState(() {
                            _styleConfig = _styleConfig.copyWith(
                              subtitleSize: size,
                            );
                          }),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.md),

                _SectionLabel(
                  title: 'لون النص'.tr,
                  trailing: _styleConfig.textColor.labelAr.tr,
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                Row(
                  children: BannerTextColorPreset.values.map((colorPreset) {
                    final selected = _styleConfig.textColor == colorPreset;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: colorPreset == BannerTextColorPreset.values.last
                              ? 0
                              : 8,
                        ),
                        child: GestureDetector(
                          onTap: AppHaptics.action(() {
                            setState(() {
                              _styleConfig = _styleConfig.copyWith(
                                textColor: colorPreset,
                              );
                            });
                          }),
                          child: AnimatedContainer(
                            duration: AppMotion.fast,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.primarySoft
                                  : AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(AppRadii.sm),
                              border: Border.all(
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.border,
                                width: selected ? 1.3 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: colorPreset.titleColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: AppColors.border),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    colorPreset.labelAr.tr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: selected
                                          ? AppFont.bold
                                          : AppFont.medium,
                                      color: selected
                                          ? AppColors.primary
                                          : AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.md),
                Divider(height: 1, color: AppColors.border),
                const SizedBox(height: AppSpacing.xs),

                _CompactSwitchRow(
                  title: 'نص فرعي عريض'.tr,
                  value: _styleConfig.subtitleBold,
                  onChanged: (v) => setState(() {
                    _styleConfig = _styleConfig.copyWith(subtitleBold: v);
                  }),
                ),
                _CompactSwitchRow(
                  title: 'إضافة ظل خفيف للنص'.tr,
                  subtitle: 'يزيد وضوح الكتابة فوق الصور الفاتحة أو المزدحمة.'.tr,
                  value: _styleConfig.textShadow,
                  onChanged: (v) => setState(() {
                    _styleConfig = _styleConfig.copyWith(textShadow: v);
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Badge customization card
          _StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CompactSwitchRow(
                  title: 'إظهار شارة أعلى البنر'.tr,
                  value: _styleConfig.showBadge,
                  onChanged: (v) => setState(() {
                    _styleConfig = _styleConfig.copyWith(showBadge: v);
                  }),
                ),
                if (_styleConfig.showBadge) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kBannerQuickBadges.map((preset) {
                      final active = _badgeCtrl.text.trim() == preset;
                      return _OptionChip(
                        label: preset.tr,
                        selected: active,
                        dense: true,
                        onTap: () => setState(() {
                          _badgeCtrl.text = active ? '' : preset;
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(
                    controller: _badgeCtrl,
                    label: 'نص الشارة (اختياري)'.tr,
                    hint: widget.fallbackBadgeLabel.tr,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // CTA customization card
          _StudioCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CompactSwitchRow(
                  title: 'إظهار زر الإجراء'.tr,
                  value: _styleConfig.showCta,
                  onChanged: (v) => setState(() {
                    _styleConfig = _styleConfig.copyWith(showCta: v);
                  }),
                ),
                if (_styleConfig.showCta) ...[
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(
                    controller: _ctaCtrl,
                    label: 'نص زر الإجراء'.tr,
                    hint: widget.defaultCtaLabel,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: BannerCtaStyle.values.map((style) {
                      final selected = _styleConfig.ctaStyle == style;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: style == BannerCtaStyle.values.last ? 0 : 8,
                          ),
                          child: _OptionChip(
                            label: style.labelAr.tr,
                            selected: selected,
                            expand: true,
                            dense: true,
                            onTap: () => setState(() {
                              _styleConfig = _styleConfig.copyWith(
                                ctaStyle: style,
                              );
                            }),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ],

        if (widget.showSortOrder) ...[
          const SizedBox(height: AppSpacing.md),
          _StudioCard(
            child: AppTextField(
              controller: _sortCtrl,
              label: 'ترتيب الظهور (الرقم الأصغر يظهر أولاً)'.tr,
              keyboardType: TextInputType.number,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTargetingTab(BuildContext context) {
    final targetChoices = <BannerTargetType>[
      BannerTargetType.defaultAction,
      BannerTargetType.offers,
      BannerTargetType.catalog,
      if (!widget.isShopContext || widget.currentShopId != null)
        BannerTargetType.shop,
      if (widget.categories.isNotEmpty) BannerTargetType.category,
      if (widget.products.isNotEmpty) BannerTargetType.product,
    ];

    List<BannerLinkOption> activeTargetOptions() => switch (_targetType) {
      BannerTargetType.product => widget.products,
      BannerTargetType.category => widget.categories,
      BannerTargetType.shop => widget.isShopContext ? const [] : widget.shops,
      _ => const [],
    };

    final options = activeTargetOptions();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionLabel(title: 'وجهة الضغط على البنر'.tr),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: targetChoices.map((type) {
                  final selected = _targetType == type;
                  return _OptionChip(
                    label: type.labelAr.tr,
                    selected: selected,
                    onTap: () => setState(() {
                      _targetType = type;
                      _targetId = null;
                    }),
                  );
                }).toList(),
              ),
              if (options.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: options.any((o) => o.id == _targetId)
                          ? _targetId
                          : null,
                      hint: Text(
                        'اختر الوجهة...'.tr,
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13.5,
                        ),
                      ),
                      dropdownColor: AppColors.surface,
                      items: options
                          .map(
                            (o) => DropdownMenuItem<String>(
                              value: o.id,
                              child: Text(
                                o.subtitle != null && o.subtitle!.isNotEmpty
                                    ? '${o.label} — ${o.subtitle}'
                                    : o.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.text,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _targetId = v),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        _StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionLabel(title: 'الجمهور المستهدف'.tr),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: BannerAudienceStyle.values.map((aud) {
                  final selected = _audienceStyle == aud;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: aud == BannerAudienceStyle.values.last ? 0 : 8,
                      ),
                      child: _OptionChip(
                        label: aud.labelAr.tr,
                        selected: selected,
                        expand: true,
                        onTap: () => setState(() => _audienceStyle = aud),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              _SectionLabel(
                title: 'جدولة العرض (اختياري)'.tr,
                trailing: (_startsAt != null || _endsAt != null)
                    ? 'مجدول'.tr
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: _DatePickBox(
                      label: 'تاريخ البداية'.tr,
                      value: _startsAt,
                      onTap: () => _pickScheduleDate(isStart: true),
                      onClear: _startsAt == null
                          ? null
                          : () => setState(() => _startsAt = null),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _DatePickBox(
                      label: 'تاريخ الانتهاء'.tr,
                      value: _endsAt,
                      onTap: () => _pickScheduleDate(isStart: false),
                      onClear: _endsAt == null
                          ? null
                          : () => setState(() => _endsAt = null),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        _StudioCard(
          child: _CompactSwitchRow(
            title: 'تفعيل البنر للعملاء'.tr,
            subtitle: 'يظهر للعملاء في الصفحة الرئيسية ضمن الجدول المحدد.'.tr,
            value: _isActive,
            onChanged: (v) => setState(() => _isActive = v),
          ),
        ),
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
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
              fontSize: 12.5,
              fontWeight: selected ? AppFont.bold : AppFont.medium,
              color: selected ? AppColors.text : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: AppFont.bold,
              color: AppColors.text,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: AppFont.semiBold,
              color: AppColors.textMuted,
            ),
          ),
      ],
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.expand = false,
    this.dense = false,
    this.previewWeight,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool expand;
  final bool dense;
  final FontWeight? previewWeight;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: AppHaptics.action(onTap),
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: EdgeInsets.symmetric(
          horizontal: dense ? 8 : 12,
          vertical: dense ? 8 : 9,
        ),
        alignment: expand ? Alignment.center : null,
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadii.sm),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.3 : 1,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: dense ? 11.5 : 12.5,
            fontWeight:
                previewWeight ?? (selected ? AppFont.bold : AppFont.medium),
            color: selected ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _StudioCard extends StatelessWidget {
  const _StudioCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(CardDesign.radius),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}

class _CompactSwitchRow extends StatelessWidget {
  const _CompactSwitchRow({
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: AppFont.bold,
                  color: AppColors.text,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ],
            ],
          ),
        ),
        Switch.adaptive(
          value: value,
          activeThumbColor: AppColors.primary,
          onChanged: AppHaptics.change(onChanged),
        ),
      ],
    );
  }
}

class _DatePickBox extends StatelessWidget {
  const _DatePickBox({
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  String _format(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$d/$m/${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: AppHaptics.action(onTap),
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(
            color: value != null ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value != null ? _format(value!) : 'غير محدد'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: value != null
                          ? AppFont.bold
                          : AppFont.medium,
                      color: value != null
                          ? AppColors.text
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (onClear != null)
              GestureDetector(
                onTap: AppHaptics.action(onClear!),
                child: Icon(
                  AppIcons.close,
                  size: 16,
                  color: AppColors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
