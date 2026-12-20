import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/network_guard.dart';
import '../../../../core/notifications/push_notification_settings_card.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/theme/app_launcher_icon_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/gaza_region_picker_sheet.dart';
import '../../../../router/routes.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../customer/presentation/providers/customer_providers.dart';
import '../../domain/models/catalog_models.dart';
import '../../domain/models/decart_settings_status.dart';
import '../../domain/models/gaza_region.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_app_bar.dart';
import '../widgets/admin_components.dart';
import '../widgets/admin_logout.dart';
import '../widgets/decart_credits_badge.dart';
import '../widgets/decart_settings_card.dart';
import '../widgets/tryon_cost_controls_card.dart';
import '../widgets/vidu_settings_card.dart';

class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  ConsumerState<AdminSettingsScreen> createState() =>
      _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends ConsumerState<AdminSettingsScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _cityController = TextEditingController();
  final _addressController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _cityController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _populateFields() {
    final user = ref.read(authControllerProvider).user;
    if (user == null) return;
    _nameController.text = user.fullName ?? '';
    _phoneController.text = user.phone ?? '';
    _cityController.text = user.city ?? '';
    _addressController.text = user.address ?? '';
  }

  void _openEditAdminProfileSheet() {
    _populateFields();
    var isSaving = false;

    AppBottomSheet.show(
      context: context,
      isScrollControlled: true,
      child: StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          Future<void> save() async {
            final name = _nameController.text.trim();
            final phone = _phoneController.text.trim();
            final city = _cityController.text.trim();
            final address = _addressController.text.trim();

            if (name.isEmpty) {
              showAppSnackBar(
                context,
                'يرجى كتابة الاسم الكامل'.tr,
                isError: true,
              );
              return;
            }
            if (city.isNotEmpty) {
              final regions =
                  ref.read(adminGazaRegionsProvider).asData?.value ??
                  kDefaultGazaRegions;
              if (!isValidGazaRegionSelection(city, regions)) {
                showAppSnackBar(
                  context,
                  'يرجى اختيار المدينة من مناطق قطاع غزة المعتمدة'.tr,
                  isError: true,
                );
                return;
              }
            }

            setSheetState(() => isSaving = true);
            try {
              final updated = await ref
                  .read(customerRepositoryProvider)
                  .updateProfile(
                    fullName: name,
                    phone: phone,
                    city: city,
                    address: address,
                  );
              ref.read(authControllerProvider.notifier).setUser(updated);
              if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
              if (mounted) {
                showAppSnackBar(context, 'تم حفظ بيانات حساب الإدارة بنجاح'.tr);
              }
            } catch (error) {
              if (sheetCtx.mounted) setSheetState(() => isSaving = false);
              if (mounted) {
                showAppSnackBar(
                  context,
                  AppErrorMapper.message(
                    error,
                    fallback: 'تعذر تحديث البيانات',
                  ),
                  isError: true,
                );
              }
            }
          }

          return AppBottomSheetScaffold(
            title: 'تعديل بيانات حساب الإدارة'.tr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: _nameController,
                  label: 'الاسم الكامل'.tr,
                  prefixIcon: AppIcons.user,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _phoneController,
                  label: 'رقم الهاتف'.tr,
                  prefixIcon: AppIcons.phone,
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: AppSpacing.md),
                GazaRegionFormField(
                  controller: _cityController,
                  enabled: !isSaving,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _addressController,
                  label: 'العنوان التفصيلي'.tr,
                  prefixIcon: AppIcons.location,
                  maxLines: 2,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: 'حفظ التعديلات'.tr,
                  isLoading: isSaving,
                  onPressed: save,
                ),
                const SizedBox(height: AppSpacing.xs),
                AppButton(
                  label: 'إلغاء'.tr,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openDecartSheet() {
    AppBottomSheet.show(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      maxHeightFactor: 0.88,
      child: AppBottomSheetScaffold(
        title: 'تجربة الملابس — Decart API'.tr,
        child: const DecartSettingsCard(embedded: true),
      ),
    );
  }

  void _openViduSheet() {
    AppBottomSheet.show(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      maxHeightFactor: 0.88,
      child: AppBottomSheetScaffold(
        title: 'تجربة الملابس — Vidu API'.tr,
        child: const ViduSettingsCard(embedded: true),
      ),
    );
  }

  void _openTryonControlsSheet() {
    AppBottomSheet.show(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      maxHeightFactor: 0.88,
      child: AppBottomSheetScaffold(
        title: 'التحكم في تكلفة التجربة الافتراضية'.tr,
        child: const TryonCostControlsCard(embedded: true),
      ),
    );
  }

  Future<void> _openSeasonalAppIconSheet() async {
    var current = AppLauncherIconService.instance.activeConfig.value;
    var selectedIcon = current.icon;
    DateTime? startsAt = current.startsAt;
    DateTime? endsAt = current.endsAt;
    var saving = false;
    var loadingFresh = true;

    String formatDate(DateTime dt) {
      final y = dt.year.toString().padLeft(4, '0');
      final m = dt.month.toString().padLeft(2, '0');
      final d = dt.day.toString().padLeft(2, '0');
      return '$y/$m/$d';
    }

    await AppBottomSheet.show<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      maxHeightFactor: 0.92,
      child: StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          if (loadingFresh) {
            loadingFresh = false;
            ref.read(adminRepositoryProvider).fetchSeasonalAppIconConfig().then(
              (fresh) {
                if (!sheetCtx.mounted) return;
                setSheetState(() {
                  current = fresh;
                  selectedIcon = fresh.icon;
                  startsAt = fresh.startsAt;
                  endsAt = fresh.endsAt;
                });
              },
            );
          }

          Future<void> pickDate({required bool isStart}) async {
            final now = DateTime.now();
            final initial = (isStart ? startsAt : endsAt) ?? now;
            final picked = await showDatePicker(
              context: sheetCtx,
              initialDate: initial.isBefore(DateTime(2024)) ? now : initial,
              firstDate: DateTime(2024),
              lastDate: DateTime(2035),
            );
            if (picked == null || !sheetCtx.mounted) return;
            setSheetState(() {
              if (isStart) {
                startsAt = DateTime(picked.year, picked.month, picked.day);
                if (endsAt != null && !endsAt!.isAfter(startsAt!)) {
                  endsAt = null;
                }
              } else {
                endsAt = DateTime(
                  picked.year,
                  picked.month,
                  picked.day,
                  23,
                  59,
                  59,
                );
              }
            });
          }

          Future<void> applySelection({bool resetToDefault = false}) async {
            if (saving) return;
            final targetIcon = resetToDefault
                ? SeasonalAppIcon.defaultIcon
                : selectedIcon;
            final targetStart = resetToDefault ? null : startsAt;
            final targetEnd = resetToDefault ? null : endsAt;

            if (targetStart != null &&
                targetEnd != null &&
                !targetEnd.isAfter(targetStart)) {
              showAppSnackBar(
                context,
                'تاريخ النهاية يجب أن يكون بعد تاريخ البداية'.tr,
                isError: true,
              );
              return;
            }

            setSheetState(() => saving = true);
            try {
              final saved = await ref
                  .read(adminRepositoryProvider)
                  .saveSeasonalAppIcon(
                    icon: targetIcon,
                    startsAt: targetStart,
                    endsAt: targetEnd,
                  );
              if (!mounted) return;
              if (sheetCtx.mounted) {
                Navigator.of(sheetCtx).pop();
              }
              showAppSnackBar(
                context,
                '${'تم تفعيل أيقونة'.tr} "${saved.icon.localizedLabel}" ${'لجميع المستخدمين بنجاح'.tr}',
              );
            } catch (e) {
              if (mounted) {
                showAppSnackBar(
                  context,
                  ref.read(adminRepositoryProvider).mapError(e),
                  isError: true,
                );
              }
              if (sheetCtx.mounted) {
                setSheetState(() => saving = false);
              }
            }
          }

          return AppBottomSheetScaffold(
            title: 'أيقونة التطبيق والمواسم'.tr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'اختر أيقونة الموسم لتتغير تلقائياً على Android و iOS بدون تحديث للتطبيق'
                      .tr,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                // Preview banner of currently selected icon
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(0),
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(0),
                            border: Border.all(color: AppColors.borderStrong),
                          ),
                          child: Image.asset(
                            selectedIcon.assetPath,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              selectedIcon.localizedLabel,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: AppFont.bold,
                                color: AppColors.text,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              selectedIcon.localizedSubtitle,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.md),

                // 3-column Seasonal Icon Gallery
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: SeasonalAppIcon.values.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.82,
                  ),
                  itemBuilder: (_, index) {
                    final item = SeasonalAppIcon.values[index];
                    final isSelected = item == selectedIcon;
                    final isLive = item == current.effectiveIcon;
                    return GestureDetector(
                      onTap: saving
                          ? null
                          : () => setSheetState(() => selectedIcon = item),
                      child: AnimatedContainer(
                        duration: AppMotion.fast,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primarySoft
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadii.md),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.border,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(0),
                                  child: Container(
                                    width: 58,
                                    height: 58,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(0),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: Image.asset(
                                      item.assetPath,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  PositionedDirectional(
                                    top: -5,
                                    end: -5,
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: AppColors.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.surface,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.check_rounded,
                                        size: 13,
                                        color: AppColors.onPrimary,
                                      ),
                                    ),
                                  )
                                else if (isLive)
                                  PositionedDirectional(
                                    top: -5,
                                    end: -5,
                                    child: Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: AppColors.success,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.surface,
                                          width: 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.localizedLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? AppFont.bold
                                    : AppFont.semiBold,
                                color: AppColors.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),

                const SizedBox(height: AppSpacing.md),

                // Optional Schedule Range
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.calendar_today_rounded,
                            size: 16,
                            color: AppColors.icon,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'جدولة تلقائية للموسم (اختياري)'.tr,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: AppFont.bold,
                                color: AppColors.text,
                              ),
                            ),
                          ),
                          if (startsAt != null || endsAt != null)
                            TextButton(
                              onPressed: saving
                                  ? null
                                  : () => setSheetState(() {
                                      startsAt = null;
                                      endsAt = null;
                                    }),
                              child: Text('مسح'.tr),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: saving
                                  ? null
                                  : () => pickDate(isStart: true),
                              icon: const Icon(
                                Icons.calendar_today_rounded,
                                size: 15,
                              ),
                              label: Text(
                                startsAt != null
                                    ? '${'من'.tr}: ${formatDate(startsAt!)}'
                                    : 'تاريخ البداية'.tr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: saving
                                  ? null
                                  : () => pickDate(isStart: false),
                              icon: const Icon(
                                Icons.calendar_today_rounded,
                                size: 15,
                              ),
                              label: Text(
                                endsAt != null
                                    ? '${'إلى'.tr}: ${formatDate(endsAt!)}'
                                    : 'تاريخ النهاية'.tr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.md),

                AppButton(
                  label: 'تطبيق الأيقونة لجميع المستخدمين'.tr,
                  isLoading: saving,
                  onPressed: () => applySelection(),
                ),
                if (selectedIcon != SeasonalAppIcon.defaultIcon ||
                    current.icon != SeasonalAppIcon.defaultIcon) ...[
                  const SizedBox(height: AppSpacing.xs),
                  AppButton(
                    label: 'العودة للأيقونة الأساسية'.tr,
                    variant: AppButtonVariant.outlined,
                    onPressed: saving
                        ? null
                        : () => applySelection(resetToDefault: true),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  void _openPlatformSettingsSheet() {
    AppBottomSheet.show(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      maxHeightFactor: 0.88,
      child: Consumer(
        builder: (sheetCtx, sheetRef, _) {
          final settingsAsync = sheetRef.watch(adminSettingsProvider);
          final busy = sheetRef.watch(adminActionProvider).isLoading;
          return AppBottomSheetScaffold(
            title: 'إعدادات المنصة العامة'.tr,
            child: settingsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Column(
                  children: [
                    AppSkeleton(
                      enabled: true,
                      child: SizedBox(height: 56, width: double.infinity),
                    ),
                    SizedBox(height: AppSpacing.sm),
                    AppSkeleton(
                      enabled: true,
                      child: SizedBox(height: 56, width: double.infinity),
                    ),
                  ],
                ),
              ),
              error: (_, _) => AppButton(
                label: 'إعادة تحميل إعدادات المنصة'.tr,
                variant: AppButtonVariant.secondary,
                onPressed: () => sheetRef.invalidate(adminSettingsProvider),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return const AdminEmptyState(
                    title: 'لا توجد إعدادات عامة بعد',
                    message: 'ستظهر هنا ثوابت وإعدادات المنصة بمجرد إضافتها.',
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in items) ...[
                      AdminFeatureTile(
                        title: item.label,
                        subtitle: item.key,
                        trailingValue: item.value,
                        onTap: busy ? () {} : () => _editSetting(item),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  void _openThemeSheet() {
    AppBottomSheet.show(
      context: context,
      child: Consumer(
        builder: (sheetCtx, sheetRef, _) {
          final currentMode = sheetRef.watch(themeModeProvider);
          return AppBottomSheetScaffold(
            title: 'مظهر التطبيق'.tr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminPreferenceTile(
                  icon: AppIcons.sun,
                  title: 'الوضع النهاري (Light Mode)',
                  subtitle: 'خلفية فاتحة ومريحة للإضاءة العالية',
                  selected: currentMode == ThemeMode.light,
                  onTap: () {
                    sheetRef.read(themeModeProvider.notifier).state =
                        ThemeMode.light;
                    Navigator.of(sheetCtx).pop();
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                AdminPreferenceTile(
                  icon: IconsaxPlusLinear.moon,
                  title: 'الوضع الليلي (Dark Mode)',
                  subtitle: 'ألوان داكنة مريحة للعين في الإضاءة الخافتة',
                  selected: currentMode == ThemeMode.dark,
                  onTap: () {
                    sheetRef.read(themeModeProvider.notifier).state =
                        ThemeMode.dark;
                    Navigator.of(sheetCtx).pop();
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openLanguageSheet() {
    AppBottomSheet.show(
      context: context,
      child: Consumer(
        builder: (sheetCtx, sheetRef, _) {
          final currentLocale = sheetRef.watch(appLocaleProvider);
          return AppBottomSheetScaffold(
            title: 'لغة التطبيق'.tr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminPreferenceTile(
                  icon: IconsaxPlusLinear.global,
                  title: 'العربية',
                  subtitle: 'اللغة الافتراضية للتطبيق (RTL)',
                  selected: currentLocale.languageCode == 'ar',
                  onTap: () {
                    sheetRef.read(appLocaleProvider.notifier).state =
                        const Locale('ar');
                    Navigator.of(sheetCtx).pop();
                    showAppSnackBar(context, 'تم اختيار اللغة العربية'.tr);
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                AdminPreferenceTile(
                  icon: IconsaxPlusLinear.global,
                  title: 'English',
                  subtitle: 'Switch interface direction to English (LTR)',
                  selected: currentLocale.languageCode == 'en',
                  onTap: () {
                    sheetRef.read(appLocaleProvider.notifier).state =
                        const Locale('en');
                    Navigator.of(sheetCtx).pop();
                    showAppSnackBar(context, 'Language switched to English');
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _editSetting(PlatformSetting setting) async {
    final controller = TextEditingController(text: setting.value);
    final formKey = GlobalKey<FormState>();

    final saved = await AppBottomSheet.show<bool>(
      context: context,
      child: AppBottomSheetScaffold(
        title: setting.label.tr,
        child: Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: controller,
                label: 'القيمة'.tr,
                hint: 'أدخل قيمة الإعداد'.tr,
                prefixIcon: AppIcons.settings,
                validator: (value) =>
                    Validators.required(value, field: 'القيمة'.tr),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: 'حفظ'.tr,
                onPressed: () {
                  if (formKey.currentState?.validate() != true) return;
                  Navigator.of(context).pop(true);
                },
              ),
              const SizedBox(height: AppSpacing.xs),
              AppButton(
                label: 'إلغاء'.tr,
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ),
    );

    final value = controller.text;
    controller.dispose();
    if (saved != true || !mounted) return;

    final actions = ref.read(adminActionProvider.notifier);
    final ok = await actions.updateSetting(key: setting.key, value: value);
    if (!mounted) return;
    if (!ok) {
      final error = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        error == null ? 'تعذر الحفظ'.tr : actions.errorMessage(error),
        isError: true,
      );
      return;
    }
    showAppSnackBar(context, 'تم تحديث الإعداد'.tr);
  }

  Future<void> _openBackfillTranslationsSheet() async {
    var running = false;
    var done = 0;
    var total = 0;
    String? summary;
    String? errorMsg;

    await AppBottomSheet.show<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      child: StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          Future<void> runBackfill() async {
            setSheetState(() {
              running = true;
              done = 0;
              total = 0;
              summary = null;
              errorMsg = null;
            });
            try {
              final res = await ref
                  .read(adminRepositoryProvider)
                  .backfillMissingTranslations(
                    onProgress: (d, t) {
                      if (!sheetCtx.mounted) return;
                      setSheetState(() {
                        done = d;
                        total = t;
                      });
                    },
                  );
              if (!sheetCtx.mounted) return;
              ref.invalidate(adminCategoriesProvider);
              ref.invalidate(adminBannersProvider);
              ref.invalidate(adminManagedShopsProvider);
              ref.invalidate(adminNotificationsProvider);
              setSheetState(() {
                running = false;
                summary = res.translated == 0
                    ? 'جميع العناصر مترجمة بالفعل ولا يوجد محتوى ناقص.'.tr
                    : '${'تمت ترجمة وحفظ'.tr} ${res.translated} ${'عنصر بنجاح'.tr}';
              });
            } catch (e) {
              if (!sheetCtx.mounted) return;
              setSheetState(() {
                running = false;
                errorMsg = ref.read(adminRepositoryProvider).mapError(e);
              });
            }
          }

          final progress = total > 0 ? (done / total).clamp(0.0, 1.0) : null;

          return AppBottomSheetScaffold(
            title: 'الترجمة التلقائية للمحتوى القديم'.tr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'يقوم هذا الإجراء بترجمة المنتجات والتصنيفات والمتاجر والبنرات والإشعارات القديمة التي لا تحتوي على ترجمة إنجليزية بعد، وحفظها نهائياً في قاعدة البيانات.'
                      .tr,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (running) ...[
                  LinearProgressIndicator(
                    value: progress,
                    color: AppColors.primary,
                    backgroundColor: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    total > 0
                        ? '${'جاري الترجمة...'.tr} ($done / $total)'
                        : 'جاري فحص المحتوى...'.tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: AppFont.semiBold,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (summary != null) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      border: Border.all(color: AppColors.primaryBorder),
                    ),
                    child: Text(
                      summary!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: AppFont.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (errorMsg != null) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.errorSoft,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                    child: Text(
                      errorMsg!,
                      style: TextStyle(fontSize: 12.5, color: AppColors.error),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                AppButton(
                  label: running
                      ? 'جاري الترجمة...'.tr
                      : 'بدء الترجمة التلقائية'.tr,
                  isLoading: running,
                  onPressed: running ? null : runBackfill,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authControllerProvider).user;
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(appLocaleProvider);
    final decartStatus = ref.watch(adminDecartStatusProvider).asData?.value;
    final decartCredits = ref.watch(adminDecartCreditsProvider).asData?.value;
    final viduStatus = ref.watch(adminViduStatusProvider).asData?.value;
    final viduCredits = ref.watch(adminViduCreditsProvider).asData?.value;
    final tryonControls = ref.watch(adminTryonControlsProvider).asData?.value;
    final settingsCount =
        ref.watch(adminSettingsProvider).asData?.value.length ?? 0;

    final name = user?.displayName ?? 'الإدارة'.tr;
    final initial = name.characters.first.toUpperCase();
    final contactLine = [
      if (user?.phone != null && user!.phone!.trim().isNotEmpty)
        user.phone!.trim(),
      if (user?.city != null && user!.city!.trim().isNotEmpty)
        user.city!.trim(),
    ].join(' · ');

    final activeProvider =
        tryonControls?.activeProvider ?? TryonProvider.decart;

    final decartSubtitle = decartCredits?.hasBalance == true
        ? '${'المتبقي'.tr}: ${decartCredits!.formattedCredits} ${'توكن'.tr}${decartCredits.hasUsd ? ' (${decartCredits.formattedUsd})' : ''}'
        : (decartStatus == null
              ? 'مفتاح ربط خدمة تجربة الملابس المباشرة (Live)'
              : (decartStatus.configured
                    ? 'مفتاح محفوظ ومشفّر بأمان — اضغط للإدارة'
                    : 'لم يتم إعداد مفتاح Decart بعد'));

    final decartBadge = decartCredits?.hasBalance == true
        ? '${decartCredits!.formattedCredits} ${'توكن'.tr}'
        : null;

    final viduSubtitle = viduCredits?.hasBalance == true
        ? '${'المتبقي'.tr}: ${viduCredits!.formattedCredits} ${'توكن'.tr} · ${'بث مباشر (Vidu Live)'.tr}'
        : (viduStatus == null
              ? 'مفتاح ربط خدمة تجربة الملابس المباشرة (Vidu Stream)'
              : (viduStatus.configured
                    ? 'مفتاح محفوظ ومشفّر بأمان — اضغط للإدارة'
                    : 'لم يتم إعداد مفتاح Vidu بعد'));

    final viduBadge = viduCredits?.hasBalance == true
        ? '${viduCredits!.formattedCredits} ${'توكن'.tr}'
        : null;

    final tryonSubtitle = tryonControls == null
        ? 'المحرك النشط، مدة الجلسة، والحد اليومي'
        : (tryonControls.enabled
              ? '${activeProvider.displayName} · ${tryonControls.sessionDurationSeconds} ${'ثانية'.tr} · ${tryonControls.dailyAttemptsLimit} ${'محاولة/يوم'.tr}'
              : 'الخدمة متوقفة مؤقتاً لتوفير التكلفة');

    return AdminScaffold(
      title: 'حساب الإدارة'.tr,
      showBack: false,
      body: AppRefreshIndicator(
        onRefresh: () => Future.wait([
          ref.read(authControllerProvider.notifier).refreshProfile(),
          ref.refresh(adminSettingsProvider.future),
          ref.refresh(adminDecartStatusProvider.future),
          ref.refresh(adminDecartCreditsProvider.future),
          ref.refresh(adminViduStatusProvider.future),
          ref.refresh(adminViduCreditsProvider.future),
          ref.refresh(adminTryonControlsProvider.future),
        ]),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppSpacing.withBottomClearance(
            context,
            const EdgeInsets.all(AppSpacing.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1) Admin Header Card (100% matching Shop & Customer Profile)
              AppCard(
                onTap: _openEditAdminProfileSheet,
                child: Row(
                  children: [
                    Container(
                      width: ProfileDesign.avatarSize,
                      height: ProfileDesign.avatarSize,
                      decoration: BoxDecoration(
                        color: ProfileDesign.avatarBackground,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initial,
                        style: TextStyle(
                          color: ProfileDesign.avatarText,
                          fontSize: 26,
                          fontWeight: AppFont.extraBold,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: ProfileDesign.nameSize,
                              fontWeight: ProfileDesign.nameWeight,
                              color: AppColors.text,
                            ),
                          ),
                          if (user?.email.isNotEmpty ?? false) ...[
                            const SizedBox(height: 2),
                            Text(
                              user!.email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                          const SizedBox(height: 2),
                          Text(
                            contactLine.isNotEmpty
                                ? contactLine
                                : 'إدارة المنصة'.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(AppRadii.sm),
                      ),
                      child: Icon(
                        AppIcons.edit,
                        size: 18,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.md),

              // 2) AI & Virtual Try-On (Compact 3-row group + live engine switcher)
              Text(
                'الذكاء الاصطناعي والتجربة الافتراضية'.tr,
                style: TextStyle(
                  fontSize: SectionDesign.titleSize,
                  fontWeight: SectionDesign.titleWeight,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: SectionDesign.spacingBelow),

              const TryonProviderSwitcherWidget(),
              const SizedBox(height: AppSpacing.sm),

              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    AdminProfileMenuRow(
                      icon: AppIcons.sparkles,
                      title: 'تجربة الملابس — Decart API',
                      subtitle: decartSubtitle,
                      trailingBadge: decartBadge,
                      onTap: _openDecartSheet,
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: IconsaxPlusLinear.video_play,
                      title: 'تجربة الملابس — Vidu API',
                      subtitle: viduSubtitle,
                      trailingBadge: viduBadge,
                      onTap: _openViduSheet,
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.tryOn,
                      title: 'التحكم في تكلفة التجربة الافتراضية',
                      subtitle: tryonSubtitle,
                      onTap: _openTryonControlsSheet,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.md),

              // 3) Marketplace Management (4 compact rows — excluding bottom-nav tabs)
              Text(
                'إدارة السوق'.tr,
                style: TextStyle(
                  fontSize: SectionDesign.titleSize,
                  fontWeight: SectionDesign.titleWeight,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: SectionDesign.spacingBelow),

              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    AdminProfileMenuRow(
                      icon: AppIcons.orders,
                      title: 'طلبات الانضمام',
                      subtitle: 'إدارة طلبات الانضمام',
                      onTap: () =>
                          context.push(AppRoutes.adminShopApplications),
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.user,
                      title: 'العملاء',
                      subtitle: 'إدارة العملاء',
                      onTap: () => context.push(AppRoutes.adminUsers),
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.catalog,
                      title: 'التصنيفات',
                      subtitle: 'إدارة التصنيفات',
                      onTap: () => context.push(AppRoutes.adminCategories),
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.dashboard,
                      title: 'التقارير',
                      subtitle: 'تقارير الأداء والمبيعات',
                      onTap: () => context.push(AppRoutes.adminReports),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.md),

              // 4) Subscriptions & Payments (4 compact rows)
              Text(
                'الاشتراكات والمدفوعات'.tr,
                style: TextStyle(
                  fontSize: SectionDesign.titleSize,
                  fontWeight: SectionDesign.titleWeight,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: SectionDesign.spacingBelow),

              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    AdminProfileMenuRow(
                      icon: AppIcons.payment,
                      title: 'اشتراكات المحلات',
                      subtitle: 'مراجعة إشعارات الاشتراك وحالة اشتراكات المتاجر',
                      onTap: () => context.push(AppRoutes.adminRevenue),
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.wallet,
                      title: 'باقات اشتراك المحلات',
                      subtitle: 'إدارة أسعار ومدد باقات اشتراك المتاجر',
                      onTap: () =>
                          context.push(AppRoutes.adminSubscriptionPlans),
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: IconsaxPlusLinear.bank,
                      title: 'طرق الدفع والحوالات (غزة)',
                      subtitle:
                          'أرقام بنك فلسطين والمحافظ الإلكترونية وتفعيلها وإيقافها',
                      onTap: () => context.push(AppRoutes.adminPaymentMethods),
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.location,
                      title: 'مناطق قطاع غزة والتوصيل',
                      subtitle: 'إدارة المحافظات الخمس والأحياء ورسوم التوصيل',
                      onTap: () => context.push(AppRoutes.adminRegions),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.md),

              // 4) Platform & Content (Compact 4-row group)
              Text(
                'المنصة والمحتوى'.tr,
                style: TextStyle(
                  fontSize: SectionDesign.titleSize,
                  fontWeight: SectionDesign.titleWeight,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: SectionDesign.spacingBelow),

              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ValueListenableBuilder<SeasonalAppIconConfig>(
                      valueListenable:
                          AppLauncherIconService.instance.activeConfig,
                      builder: (context, iconConfig, _) {
                        return AdminProfileMenuRow(
                          icon: AppIcons.grid,
                          title: 'أيقونة التطبيق والمواسم',
                          subtitle:
                              'تبديل أيقونة التطبيق الخارجية (رمضان، العيد، بلاك فرايدي...) تلقائياً بدون تحديث',
                          trailingBadge:
                              iconConfig.effectiveIcon.localizedLabel,
                          onTap: _openSeasonalAppIconSheet,
                        );
                      },
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.bell,
                      title: 'الإشعارات الجماعية والموجهة',
                      subtitle: 'إرسال تنبيهات للعملاء والمحلات ومناطق غزة',
                      onTap: () => context.push(AppRoutes.adminNotifications),
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: IconsaxPlusLinear.translate,
                      title: 'الترجمة التلقائية للمحتوى القديم',
                      subtitle:
                          'ترجمة المنتجات والتصنيفات والمتاجر والبنرات إلى الإنجليزية وحفظها',
                      onTap: _openBackfillTranslationsSheet,
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.settings,
                      title: 'إعدادات المنصة العامة',
                      subtitle: settingsCount > 0
                          ? '${'تعديل الثوابت والقيم العامة'.tr} ($settingsCount)'
                          : 'تعديل الثوابت والقيم العامة للتطبيق',
                      onTap: _openPlatformSettingsSheet,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.md),

              // 5) App Settings (1:1 parity with Shop Profile)
              Text(
                'إعدادات التطبيق'.tr,
                style: TextStyle(
                  fontSize: SectionDesign.titleSize,
                  fontWeight: SectionDesign.titleWeight,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: SectionDesign.spacingBelow),

              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    AdminProfileMenuRow(
                      icon: themeMode == ThemeMode.dark
                          ? IconsaxPlusLinear.moon
                          : AppIcons.sun,
                      title: 'مظهر التطبيق (الوضع الليلي / النهاري)',
                      subtitle: themeMode == ThemeMode.dark
                          ? 'الوضع الليلي (Dark Mode)'
                          : 'الوضع النهاري (Light Mode)',
                      onTap: _openThemeSheet,
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: IconsaxPlusLinear.global,
                      title: 'لغة التطبيق',
                      subtitle: locale.languageCode == 'en'
                          ? 'English'
                          : 'العربية',
                      onTap: _openLanguageSheet,
                    ),
                    const Divider(height: 1),
                    const PushNotificationSettingsRow(),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.md),

              // 6) Account Management (2 compact rows)
              Text(
                'إدارة الحساب'.tr,
                style: TextStyle(
                  fontSize: SectionDesign.titleSize,
                  fontWeight: SectionDesign.titleWeight,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: SectionDesign.spacingBelow),

              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    AdminProfileMenuRow(
                      icon: AppIcons.edit,
                      title: 'تعديل بيانات حساب الإدارة',
                      subtitle: 'الاسم الكامل، رقم الهاتف، المنطقة، والعنوان',
                      onTap: _openEditAdminProfileSheet,
                    ),
                    const Divider(height: 1),
                    AdminProfileMenuRow(
                      icon: AppIcons.logout,
                      title: 'تسجيل الخروج',
                      subtitle: 'الخروج من حساب الإدارة على هذا الجهاز',
                      onTap: () => confirmAdminLogout(context, ref),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
