import 'dart:async';

import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import '../theme/app_design.dart';
import '../utils/background_removal_service.dart';
import '../utils/media_picker.dart';
import '../utils/snackbar_utils.dart';
import '../widgets/app_bar_circle_button.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import 'banner_studio_canvas.dart';
import 'banner_studio_models.dart';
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

/// Opens the dedicated full-screen Photoshop Banner Studio shared between Shop & Admin.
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

enum _StudioDockTool { templates, background, add, publish }

enum _LayerInspectorTab { style, transform, align }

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
  static const int _maxHistory = 30;

  late BannerStudioScene _scene;
  final List<BannerStudioScene> _undoStack = [];
  final List<BannerStudioScene> _redoStack = [];

  String? _selectedLayerId;
  _StudioDockTool _activeTool = _StudioDockTool.templates;
  _LayerInspectorTab _layerTab = _LayerInspectorTab.style;
  bool _showSafeGrid = false;

  late bool _isActive;
  late BannerTargetType _targetType;
  String? _targetId;
  late BannerAudienceStyle _audienceStyle;
  DateTime? _startsAt;
  DateTime? _endsAt;
  late final TextEditingController _sortCtrl;
  final TextEditingController _inlineTextCtrl = TextEditingController();

  bool _uploading = false;
  String? _uploadingLabel;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final b = widget.banner;
    if (b != null) {
      _scene = BannerStudioTemplates.fromLegacyBanner(
        banner: b,
        fallbackBadgeLabel: widget.fallbackBadgeLabel,
        defaultCtaLabel: widget.defaultCtaLabel,
      );
      _activeTool = _StudioDockTool.background;
    } else {
      final presets = BannerStudioTemplates.presets(
        defaultTitle: widget.defaultTitle,
        defaultCta: widget.defaultCtaLabel,
      );
      _scene = presets.first.scene;
      _activeTool = _StudioDockTool.templates;
    }

    _isActive = b?.isActive ?? true;
    _targetType = b?.targetType ?? BannerTargetType.defaultAction;
    _targetId = b?.targetId;
    _audienceStyle = b?.audienceStyle ?? BannerAudienceStyle.all;
    _startsAt = b?.startsAt;
    _endsAt = b?.endsAt;
    _sortCtrl = TextEditingController(text: (b?.sortOrder ?? 0).toString());
  }

  @override
  void dispose() {
    _sortCtrl.dispose();
    _inlineTextCtrl.dispose();
    super.dispose();
  }

  BannerCanvasLayer? get _selectedLayer {
    final id = _selectedLayerId;
    if (id == null) return null;
    for (final l in _scene.layers) {
      if (l.id == id) return l;
    }
    return null;
  }

  void _pushUndoSnapshot() {
    _undoStack.add(_scene);
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _commitScene(BannerStudioScene next, {bool recordHistory = true}) {
    if (recordHistory) _pushUndoSnapshot();
    setState(() => _scene = next);
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    AppHaptics.selection();
    _redoStack.add(_scene);
    final prev = _undoStack.removeLast();
    setState(() {
      _scene = prev;
      if (_selectedLayerId != null &&
          !_scene.layers.any((l) => l.id == _selectedLayerId)) {
        _selectedLayerId = null;
      }
      _syncInlineText();
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    AppHaptics.selection();
    _undoStack.add(_scene);
    final next = _redoStack.removeLast();
    setState(() {
      _scene = next;
      if (_selectedLayerId != null &&
          !_scene.layers.any((l) => l.id == _selectedLayerId)) {
        _selectedLayerId = null;
      }
      _syncInlineText();
    });
  }

  void _selectLayer(String? id) {
    setState(() {
      _selectedLayerId = id;
      _syncInlineText();
    });
  }

  void _syncInlineText() {
    final layer = _selectedLayer;
    final nextText = layer?.text ?? '';
    if (_inlineTextCtrl.text != nextText) {
      _inlineTextCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      );
    }
  }

  void _updateLayer(
    String id,
    BannerCanvasLayer updated, {
    bool recordHistory = true,
  }) {
    final nextLayers = [
      for (final l in _scene.layers) if (l.id == id) updated else l,
    ];
    _commitScene(
      _scene.copyWith(layers: nextLayers),
      recordHistory: recordHistory,
    );
  }

  void _addLayer(BannerCanvasLayer layer) {
    AppHaptics.selection();
    _commitScene(_scene.copyWith(layers: [..._scene.layers, layer]));
    _selectLayer(layer.id);
    setState(() => _layerTab = _LayerInspectorTab.style);
  }

  void _duplicateLayer(BannerCanvasLayer layer) {
    AppHaptics.selection();
    final copy = layer.copyWith(
      id: BannerStudioTemplates.newLayerId(layer.type.key),
      x: (layer.x + 0.05).clamp(0.08, 0.92),
      y: (layer.y + 0.07).clamp(0.08, 0.92),
      locked: false,
      isPrimaryTitle: false,
    );
    _commitScene(_scene.copyWith(layers: [..._scene.layers, copy]));
    _selectLayer(copy.id);
  }

  void _deleteLayer(String id) {
    AppHaptics.selection();
    final next = _scene.layers.where((l) => l.id != id).toList();
    _commitScene(_scene.copyWith(layers: next));
    if (_selectedLayerId == id) _selectLayer(null);
  }

  void _moveLayerZ(String id, int delta) {
    final idx = _scene.layers.indexWhere((l) => l.id == id);
    if (idx < 0) return;
    final target = (idx + delta).clamp(0, _scene.layers.length - 1);
    if (target == idx) return;
    AppHaptics.selection();
    final list = List<BannerCanvasLayer>.from(_scene.layers);
    final item = list.removeAt(idx);
    list.insert(target, item);
    _commitScene(_scene.copyWith(layers: list));
  }

  void _moveLayerToEdge(String id, {required bool toFront}) {
    final idx = _scene.layers.indexWhere((l) => l.id == id);
    if (idx < 0) return;
    final target = toFront ? _scene.layers.length - 1 : 0;
    if (target == idx) return;
    AppHaptics.selection();
    final list = List<BannerCanvasLayer>.from(_scene.layers);
    final item = list.removeAt(idx);
    list.insert(target, item);
    _commitScene(_scene.copyWith(layers: list));
  }

  Future<void> _pickBackgroundPhoto() async {
    final picked = await MediaPicker.pickImage();
    if (picked == null || !mounted) return;
    setState(() {
      _uploading = true;
      _uploadingLabel = 'جاري رفع الخلفية...'.tr;
    });
    try {
      final url = await widget.onUploadImage(picked);
      if (!mounted) return;
      _commitScene(
        _scene.copyWith(
          background: _scene.background.copyWith(
            kind: BannerBgKind.image,
            imagePath: url,
            imageScale: 1.0,
            imageOffsetX: 0.0,
            imageOffsetY: 0.0,
          ),
        ),
      );
    } catch (error) {
      if (mounted) showAppSnackBar(context, error.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadingLabel = null;
        });
      }
    }
  }

  Future<void> _addOrReplaceImageLayer({
    required bool removeBackground,
    String? replaceLayerId,
  }) async {
    final picked = await MediaPicker.pickImage();
    if (picked == null || !mounted) return;
    setState(() {
      _uploading = true;
      _uploadingLabel = removeBackground
          ? 'جاري قص الخلفية بالذكاء الاصطناعي...'.tr
          : 'جاري رفع الصورة...'.tr;
    });
    try {
      PickedBytes toUpload = picked;
      if (removeBackground) {
        final cutoutBytes = await BackgroundRemovalService.instance
            .removeBackground(picked.bytes);
        final baseName = picked.fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
        toUpload = PickedBytes(
          bytes: cutoutBytes,
          fileName: '${baseName}_cutout.png',
          contentType: 'image/png',
        );
      }
      if (!mounted) return;
      if (removeBackground) {
        setState(() => _uploadingLabel = 'جاري رفع الصورة المفرّغة...'.tr);
      }
      final url = await widget.onUploadImage(toUpload);
      if (!mounted) return;
      if (replaceLayerId != null) {
        final existing = _scene.layers.firstWhere(
          (l) => l.id == replaceLayerId,
        );
        _updateLayer(
          replaceLayerId,
          existing.copyWith(
            imageUrl: url,
            borderRadius: removeBackground ? 0.0 : existing.borderRadius,
          ),
        );
      } else {
        _addLayer(
          BannerCanvasLayer(
            id: BannerStudioTemplates.newLayerId('img'),
            type: BannerLayerType.image,
            x: 0.24,
            y: 0.50,
            widthFactor: 0.34,
            heightFactor: 0.78,
            imageUrl: url,
            borderRadius: removeBackground ? 0.0 : 12.0,
            hasShadow: removeBackground,
          ),
        );
      }
    } catch (error) {
      if (mounted) showAppSnackBar(context, error.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadingLabel = null;
        });
      }
    }
  }

  Future<void> _openQuickTextDialog(BannerCanvasLayer layer) async {
    final ctrl = TextEditingController(text: layer.text);
    final result = await AppBottomSheet.show<String>(
      context: context,
      child: AppBottomSheetScaffold(
        title: 'تعديل النص'.tr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: ctrl,
              label: 'محتوى النص'.tr,
              maxLines: layer.type == BannerLayerType.text ? 3 : 1,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              label: 'تطبيق'.tr,
              onPressed: () => Navigator.of(context).pop(ctrl.text),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (result == null || !mounted) return;
    _updateLayer(layer.id, layer.copyWith(text: result.trim()));
    _syncInlineText();
  }

  Future<void> _openLayersSheet() async {
    await AppBottomSheet.show<void>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          // Photoshop order: top of list = frontmost (highest index in _scene.layers)
          final reversed = _scene.layers.reversed.toList();
          return AppBottomSheetScaffold(
            title: '${'الطبقات'.tr} (${_scene.layers.length})',
            child: reversed.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: Text(
                      'لا توجد طبقات بعد. أضف نصاً أو ملصقاً أو صورة من الشريط السفلي.'
                          .tr,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  )
                : SizedBox(
                    height: (reversed.length * 60.0 + 16).clamp(120.0, 340.0),
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      itemCount: reversed.length,
                      onReorderItem: (oldIndex, newIndex) {
                        final list = List<BannerCanvasLayer>.from(reversed);
                        final moved = list.removeAt(oldIndex);
                        list.insert(newIndex, moved);
                        _commitScene(
                          _scene.copyWith(layers: list.reversed.toList()),
                        );
                        setSheetState(() {});
                      },
                      itemBuilder: (context, index) {
                        final layer = reversed[index];
                        final selected = layer.id == _selectedLayerId;
                        return Container(
                          key: ValueKey(layer.id),
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: selected
                                ? AppColors.primary.withValues(alpha: 0.14)
                                : AppColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(AppRadii.md),
                            border: Border.all(
                              color: selected
                                  ? AppColors.primary
                                  : AppColors.border,
                            ),
                          ),
                          child: ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                            ),
                            onTap: () {
                              _selectLayer(layer.id);
                              Navigator.of(ctx).pop();
                            },
                            leading: ReorderableDragStartListener(
                              index: index,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: AppColors.border),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  _iconForLayer(layer.type),
                                  size: 16,
                                  color: AppColors.text,
                                ),
                              ),
                            ),
                            title: Text(
                              layer.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: AppFont.bold,
                                color: layer.visible
                                    ? AppColors.text
                                    : AppColors.textMuted,
                              ),
                            ),
                            subtitle: Text(
                              layer.type.labelAr.tr,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    layer.visible
                                        ? AppIcons.eye
                                        : AppIcons.eyeOff,
                                    size: 17,
                                    color: layer.visible
                                        ? AppColors.text
                                        : AppColors.textMuted,
                                  ),
                                  onPressed: () {
                                    _updateLayer(
                                      layer.id,
                                      layer.copyWith(visible: !layer.visible),
                                    );
                                    setSheetState(() {});
                                  },
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    layer.locked
                                        ? AppIcons.lock
                                        : IconsaxPlusLinear.unlock,
                                    size: 17,
                                    color: layer.locked
                                        ? AppColors.warning
                                        : AppColors.textMuted,
                                  ),
                                  onPressed: () {
                                    _updateLayer(
                                      layer.id,
                                      layer.copyWith(locked: !layer.locked),
                                    );
                                    setSheetState(() {});
                                  },
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    AppIcons.delete,
                                    size: 17,
                                    color: AppColors.error,
                                  ),
                                  onPressed: () {
                                    _deleteLayer(layer.id);
                                    setSheetState(() {});
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          );
        },
      ),
    );
  }

  IconData _iconForLayer(BannerLayerType type) => switch (type) {
    BannerLayerType.text => IconsaxPlusLinear.text,
    BannerLayerType.badge => AppIcons.offers,
    BannerLayerType.cta => IconsaxPlusLinear.link_2,
    BannerLayerType.image => AppIcons.banners,
    BannerLayerType.shape => IconsaxPlusLinear.shapes,
  };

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

    if (_startsAt != null &&
        _endsAt != null &&
        !_endsAt!.isAfter(_startsAt!)) {
      _selectLayer(null);
      setState(() => _activeTool = _StudioDockTool.publish);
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
      _selectLayer(null);
      setState(() => _activeTool = _StudioDockTool.publish);
      showAppSnackBar(
        context,
        'يرجى اختيار الوجهة المطلوبة للبنر'.tr,
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    final extractedTitle = _scene.extractTitle(
      fallback: widget.defaultTitle.trim().isNotEmpty
          ? widget.defaultTitle.trim()
          : 'بنر إعلاني'.tr,
    );
    final extractedCta = _scene.extractCtaLabel() ?? widget.defaultCtaLabel;
    final bgImagePath = _scene.background.hasImage
        ? _scene.background.imagePath
        : null;
    final baseStyle = widget.banner?.styleConfig ?? BannerStyleConfig.defaults;
    final effectiveStyle = baseStyle.copyWith(studioScene: _scene);
    final resolvedTargetId =
        _targetType == BannerTargetType.shop && widget.isShopContext
        ? widget.currentShopId
        : (needsTargetId ? _targetId : null);

    final errorMessage = await widget.onSave(
      BannerEditorPayload(
        title: extractedTitle,
        subtitle: null,
        imagePath: bgImagePath,
        ctaLabel: extractedCta,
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
    final selected = _selectedLayer;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1) Pro Photoshop Top Studio Bar
            _buildTopStudioBar(),

            // 2) Pinned Live Interactive Photoshop Canvas Stage
            _buildCanvasStage(selected),

            // 3) Contextual Inspector OR Active Dock Panel
            Expanded(
              child: selected != null
                  ? _buildSelectedLayerInspector(selected)
                  : _buildDockToolPanel(),
            ),

            // 4) Bottom Photoshop Tool Dock
            _buildBottomToolDock(selected),
          ],
        ),
      ),
    );
  }

  Widget _buildTopStudioBar() {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          AppBarCircleButton(
            tooltip: 'رجوع'.tr,
            icon: AppIcons.back,
            size: 36,
            iconSize: 17,
            onTap: _saving ? null : () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 6),
          AppBarCircleButton(
            tooltip: 'تراجع'.tr,
            icon: IconsaxPlusLinear.undo,
            size: 36,
            iconSize: 17,
            onTap: _undoStack.isEmpty || _saving ? null : _undo,
          ),
          const SizedBox(width: 4),
          AppBarCircleButton(
            tooltip: 'إعادة'.tr,
            icon: IconsaxPlusLinear.redo,
            size: 36,
            iconSize: 17,
            onTap: _redoStack.isEmpty || _saving ? null : _redo,
          ),
          const SizedBox(width: 4),
          AppBarCircleButton(
            tooltip: 'شبكة المحاذاة'.tr,
            icon: AppIcons.grid,
            size: 36,
            iconSize: 17,
            isActive: _showSafeGrid,
            onTap: () => setState(() => _showSafeGrid = !_showSafeGrid),
          ),
          const SizedBox(width: 4),
          AppBarCircleButton(
            tooltip: 'الطبقات'.tr,
            icon: IconsaxPlusLinear.layer,
            size: 36,
            iconSize: 17,
            badgeCount: _scene.layers.length,
            onTap: _openLayersSheet,
          ),
          const Spacer(),
          Material(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            child: InkWell(
              onTap: (_saving || _uploading)
                  ? null
                  : AppHaptics.action(_handleSave),
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                child: _saving
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onPrimary,
                        ),
                      )
                    : Text(
                        'حفظ'.tr,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: AppFont.bold,
                          color: AppColors.onPrimary,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasStage(BannerCanvasLayer? selected) {
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadii.lg),
                  border: Border.all(color: AppColors.border),
                ),
                child: InteractiveBannerStudioCanvas(
                  scene: _scene,
                  selectedLayerId: _selectedLayerId,
                  showSafeAreaGuide: _showSafeGrid,
                  onSelectLayer: _selectLayer,
                  onLayerGestureStart: _pushUndoSnapshot,
                  onLayerTransform: (id, updated) =>
                      _updateLayer(id, updated, recordHistory: false),
                  onLayerGestureEnd: () {},
                  onDoubleTapLayer: (layer) {
                    if (layer.locked) return;
                    if (layer.type == BannerLayerType.image) {
                      _addOrReplaceImageLayer(
                        removeBackground: false,
                        replaceLayerId: layer.id,
                      );
                    } else if (layer.type != BannerLayerType.shape) {
                      _openQuickTextDialog(layer);
                    }
                  },
                ),
              ),
              if (_uploading)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        ),
                        if (_uploadingLabel != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _uploadingLabel!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: AppFont.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (selected != null)
            _buildSelectedLayerQuickBar(selected)
          else
            Row(
              children: [
                Icon(AppIcons.sparkles, size: 13, color: AppColors.textMuted),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'اضغط على أي عنصر لتحريكه وتعديله · بإصبعين للتكبير والتدوير'
                        .tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSelectedLayerQuickBar(BannerCanvasLayer layer) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _QuickMiniPill(
            icon: AppIcons.close,
            label: 'إلغاء التحديد'.tr,
            onTap: () => _selectLayer(null),
          ),
          const SizedBox(width: 6),
          if (layer.type == BannerLayerType.image) ...[
            _QuickMiniPill(
              icon: AppIcons.banners,
              label: 'تغيير'.tr,
              onTap: () => _addOrReplaceImageLayer(
                removeBackground: false,
                replaceLayerId: layer.id,
              ),
            ),
            const SizedBox(width: 6),
            _QuickMiniPill(
              icon: AppIcons.sparkles,
              label: 'قص الخلفية AI'.tr,
              onTap: () => _addOrReplaceImageLayer(
                removeBackground: true,
                replaceLayerId: layer.id,
              ),
            ),
            const SizedBox(width: 6),
          ] else if (layer.type != BannerLayerType.shape) ...[
            _QuickMiniPill(
              icon: AppIcons.edit,
              label: 'النص'.tr,
              onTap: () => _openQuickTextDialog(layer),
            ),
            const SizedBox(width: 6),
          ],
          _QuickMiniPill(
            icon: IconsaxPlusLinear.copy,
            label: 'نسخ'.tr,
            onTap: () => _duplicateLayer(layer),
          ),
          const SizedBox(width: 6),
          _QuickMiniPill(
            icon: AppIcons.arrowUp,
            label: 'أمام'.tr,
            onTap: () => _moveLayerZ(layer.id, 1),
          ),
          const SizedBox(width: 6),
          _QuickMiniPill(
            icon: AppIcons.arrowDown,
            label: 'خلف'.tr,
            onTap: () => _moveLayerZ(layer.id, -1),
          ),
          const SizedBox(width: 6),
          _QuickMiniPill(
            icon: layer.locked ? AppIcons.lock : IconsaxPlusLinear.unlock,
            label: layer.locked ? 'مقفول'.tr : 'قفل'.tr,
            active: layer.locked,
            onTap: () =>
                _updateLayer(layer.id, layer.copyWith(locked: !layer.locked)),
          ),
          const SizedBox(width: 6),
          _QuickMiniPill(
            icon: AppIcons.delete,
            label: 'حذف'.tr,
            destructive: true,
            onTap: () => _deleteLayer(layer.id),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  //  SELECTED LAYER INSPECTOR (Style / Transform / Align)
  // ===========================================================================

  Widget _buildSelectedLayerInspector(BannerCanvasLayer layer) {
    return Column(
      children: [
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
          child: Row(
            children: [
              _InspectorSubTab(
                label: 'الأسلوب'.tr,
                selected: _layerTab == _LayerInspectorTab.style,
                onTap: () =>
                    setState(() => _layerTab = _LayerInspectorTab.style),
              ),
              const SizedBox(width: 6),
              _InspectorSubTab(
                label: 'التحويل'.tr,
                selected: _layerTab == _LayerInspectorTab.transform,
                onTap: () =>
                    setState(() => _layerTab = _LayerInspectorTab.transform),
              ),
              const SizedBox(width: 6),
              _InspectorSubTab(
                label: 'المحاذاة والترتيب'.tr,
                selected: _layerTab == _LayerInspectorTab.align,
                onTap: () =>
                    setState(() => _layerTab = _LayerInspectorTab.align),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: AppColors.border),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
            children: switch (_layerTab) {
              _LayerInspectorTab.style => _buildLayerStyleControls(layer),
              _LayerInspectorTab.transform => _buildLayerTransformControls(
                layer,
              ),
              _LayerInspectorTab.align => _buildLayerAlignControls(layer),
            },
          ),
        ),
      ],
    );
  }

  List<Widget> _buildLayerStyleControls(BannerCanvasLayer layer) {
    final isTextual =
        layer.type == BannerLayerType.text ||
        layer.type == BannerLayerType.badge ||
        layer.type == BannerLayerType.cta;

    return [
      if (isTextual) ...[
        _SectionLabel('محتوى النص'.tr),
        TextField(
          controller: _inlineTextCtrl,
          maxLines: layer.type == BannerLayerType.text ? 2 : 1,
          onChanged: (val) => _updateLayer(
            layer.id,
            layer.copyWith(text: val),
            recordHistory: false,
          ),
          style: TextStyle(fontSize: 13.5, color: AppColors.text),
          decoration: InputDecoration(
            filled: true,
            fillColor: AppColors.surfaceAlt,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.md),
              borderSide: BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.md),
              borderSide: BorderSide(color: AppColors.border),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _SectionLabel('لون النص'.tr),
        _ColorSwatchBar(
          selectedHex: layer.colorHex,
          onPick: (hex) => _updateLayer(layer.id, layer.copyWith(colorHex: hex)),
        ),
        const SizedBox(height: 12),
        _SectionLabel('خلفية العنصر'.tr),
        _ColorSwatchBar(
          selectedHex: layer.bgColorHex,
          allowClear: true,
          onClear: () =>
              _updateLayer(layer.id, layer.copyWith(clearBgColor: true)),
          onPick: (hex) => _updateLayer(
            layer.id,
            layer.copyWith(bgColorHex: hex),
          ),
        ),
        if (layer.bgColorHex != null) ...[
          const SizedBox(height: 8),
          _StudioSliderRow(
            label: 'شفافية الخلفية'.tr,
            value: layer.bgOpacity,
            min: 0.08,
            max: 1.0,
            displayValue: '${(layer.bgOpacity * 100).round()}%',
            onChanged: (v) => _updateLayer(
              layer.id,
              layer.copyWith(bgOpacity: v),
              recordHistory: false,
            ),
          ),
          _StudioSliderRow(
            label: 'تدوير الحواف'.tr,
            value: layer.borderRadius.clamp(0.0, 40.0),
            min: 0.0,
            max: 40.0,
            displayValue: '${layer.borderRadius.round()}px',
            onChanged: (v) => _updateLayer(
              layer.id,
              layer.copyWith(borderRadius: v),
              recordHistory: false,
            ),
          ),
        ],
        const SizedBox(height: 10),
        _SectionLabel('سماكة الخط'.tr),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final w in const [
              (400, 'عادي'),
              (600, 'متوسط'),
              (700, 'عريض'),
              (900, 'ضخم'),
            ])
              _StudioChoiceChip(
                label: w.$2.tr,
                selected: layer.fontWeight == w.$1,
                onTap: () =>
                    _updateLayer(layer.id, layer.copyWith(fontWeight: w.$1)),
              ),
          ],
        ),
        if (layer.type == BannerLayerType.text) ...[
          const SizedBox(height: 10),
          _SectionLabel('محاذاة النص'.tr),
          Wrap(
            spacing: 6,
            children: [
              for (final a in BannerLayerAlign.values)
                _StudioChoiceChip(
                  label: a.labelAr.tr,
                  selected: layer.textAlign == a,
                  onTap: () =>
                      _updateLayer(layer.id, layer.copyWith(textAlign: a)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _StudioChoiceChip(
              label: 'ظل النص'.tr,
              selected: layer.hasShadow,
              onTap: () => _updateLayer(
                layer.id,
                layer.copyWith(hasShadow: !layer.hasShadow),
              ),
            ),
            if (layer.type == BannerLayerType.cta)
              _StudioChoiceChip(
                label: 'إظهار السهم'.tr,
                selected: layer.showArrow,
                onTap: () => _updateLayer(
                  layer.id,
                  layer.copyWith(showArrow: !layer.showArrow),
                ),
              ),
          ],
        ),
      ],

      if (layer.type == BannerLayerType.shape) ...[
        _SectionLabel('نوع الشكل'.tr),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final sk in BannerShapeKind.values)
              _StudioChoiceChip(
                label: sk.labelAr.tr,
                selected: layer.shapeKind == sk,
                onTap: () =>
                    _updateLayer(layer.id, layer.copyWith(shapeKind: sk)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _SectionLabel('لون الشكل'.tr),
        _ColorSwatchBar(
          selectedHex: layer.colorHex,
          onPick: (hex) => _updateLayer(layer.id, layer.copyWith(colorHex: hex)),
        ),
        const SizedBox(height: 10),
        _StudioSliderRow(
          label: 'سماكة الإطار'.tr,
          value: layer.strokeWidth,
          min: 0.0,
          max: 6.0,
          displayValue: '${layer.strokeWidth.toStringAsFixed(1)}px',
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(strokeWidth: v),
            recordHistory: false,
          ),
        ),
        _StudioSliderRow(
          label: 'تدوير الحواف'.tr,
          value: layer.borderRadius.clamp(0.0, 40.0),
          min: 0.0,
          max: 40.0,
          displayValue: '${layer.borderRadius.round()}px',
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(borderRadius: v),
            recordHistory: false,
          ),
        ),
      ],

      if (layer.type == BannerLayerType.image) ...[
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: 'تغيير الصورة'.tr,
                variant: AppButtonVariant.secondary,
                onPressed: _uploading
                    ? null
                    : () => _addOrReplaceImageLayer(
                        removeBackground: false,
                        replaceLayerId: layer.id,
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppButton(
                label: 'قص الخلفية AI'.tr,
                leading: Icon(
                  AppIcons.sparkles,
                  size: 16,
                  color: AppColors.onPrimary,
                ),
                onPressed: _uploading
                    ? null
                    : () => _addOrReplaceImageLayer(
                        removeBackground: true,
                        replaceLayerId: layer.id,
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _StudioSliderRow(
          label: 'تدوير الحواف'.tr,
          value: layer.borderRadius.clamp(0.0, 40.0),
          min: 0.0,
          max: 40.0,
          displayValue: '${layer.borderRadius.round()}px',
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(borderRadius: v),
            recordHistory: false,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            _StudioChoiceChip(
              label: 'ظل الصورة'.tr,
              selected: layer.hasShadow,
              onTap: () => _updateLayer(
                layer.id,
                layer.copyWith(hasShadow: !layer.hasShadow),
              ),
            ),
            _StudioChoiceChip(
              label: 'قلب أفقي'.tr,
              selected: layer.flipX,
              onTap: () =>
                  _updateLayer(layer.id, layer.copyWith(flipX: !layer.flipX)),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _buildLayerTransformControls(BannerCanvasLayer layer) {
    final isTextual =
        layer.type == BannerLayerType.text ||
        layer.type == BannerLayerType.badge ||
        layer.type == BannerLayerType.cta;

    return [
      if (isTextual)
        _StudioSliderRow(
          label: 'حجم الخط'.tr,
          value: layer.fontSize,
          min: 10.0,
          max: 44.0,
          displayValue: '${layer.fontSize.round()}px',
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(fontSize: v),
            recordHistory: false,
          ),
        )
      else ...[
        _StudioSliderRow(
          label: 'العرض'.tr,
          value: layer.widthFactor,
          min: 0.10,
          max: 0.96,
          displayValue: '${(layer.widthFactor * 100).round()}%',
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(widthFactor: v),
            recordHistory: false,
          ),
        ),
        _StudioSliderRow(
          label: 'الارتفاع'.tr,
          value: layer.heightFactor,
          min: 0.08,
          max: 0.96,
          displayValue: '${(layer.heightFactor * 100).round()}%',
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(heightFactor: v),
            recordHistory: false,
          ),
        ),
      ],
      if (layer.type == BannerLayerType.text)
        _StudioSliderRow(
          label: 'عرض الصندوق'.tr,
          value: layer.widthFactor,
          min: 0.25,
          max: 0.94,
          displayValue: '${(layer.widthFactor * 100).round()}%',
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(widthFactor: v),
            recordHistory: false,
          ),
        ),
      _StudioSliderRow(
        label: 'التكبير'.tr,
        value: layer.scale,
        min: 0.4,
        max: 2.2,
        displayValue: '${(layer.scale * 100).round()}%',
        onReset: () => _updateLayer(layer.id, layer.copyWith(scale: 1.0)),
        onChanged: (v) => _updateLayer(
          layer.id,
          layer.copyWith(scale: v),
          recordHistory: false,
        ),
      ),
      _StudioSliderRow(
        label: 'الدوران'.tr,
        value: layer.rotationDeg,
        min: -180.0,
        max: 180.0,
        displayValue: '${layer.rotationDeg.round()}°',
        onReset: () =>
            _updateLayer(layer.id, layer.copyWith(rotationDeg: 0.0)),
        onChanged: (v) => _updateLayer(
          layer.id,
          layer.copyWith(rotationDeg: v),
          recordHistory: false,
        ),
      ),
      _StudioSliderRow(
        label: 'الشفافية'.tr,
        value: layer.opacity,
        min: 0.05,
        max: 1.0,
        displayValue: '${(layer.opacity * 100).round()}%',
        onReset: () => _updateLayer(layer.id, layer.copyWith(opacity: 1.0)),
        onChanged: (v) => _updateLayer(
          layer.id,
          layer.copyWith(opacity: v),
          recordHistory: false,
        ),
      ),
      if (isTextual)
        _StudioSliderRow(
          label: 'تباعد الأحرف'.tr,
          value: layer.letterSpacing,
          min: -1.0,
          max: 6.0,
          displayValue: layer.letterSpacing.toStringAsFixed(1),
          onReset: () =>
              _updateLayer(layer.id, layer.copyWith(letterSpacing: 0.0)),
          onChanged: (v) => _updateLayer(
            layer.id,
            layer.copyWith(letterSpacing: v),
            recordHistory: false,
          ),
        ),
    ];
  }

  List<Widget> _buildLayerAlignControls(BannerCanvasLayer layer) {
    return [
      _SectionLabel('محاذاة سريعة على اللوحة'.tr),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          _StudioChoiceChip(
            label: 'توسيط كامل'.tr,
            selected: (layer.x - 0.5).abs() < 0.01 &&
                (layer.y - 0.5).abs() < 0.01,
            onTap: () =>
                _updateLayer(layer.id, layer.copyWith(x: 0.5, y: 0.5)),
          ),
          _StudioChoiceChip(
            label: 'وسط أفقي'.tr,
            selected: (layer.x - 0.5).abs() < 0.01,
            onTap: () => _updateLayer(layer.id, layer.copyWith(x: 0.5)),
          ),
          _StudioChoiceChip(
            label: 'وسط عمودي'.tr,
            selected: (layer.y - 0.5).abs() < 0.01,
            onTap: () => _updateLayer(layer.id, layer.copyWith(y: 0.5)),
          ),
          _StudioChoiceChip(
            label: 'يمين'.tr,
            selected: false,
            onTap: () => _updateLayer(layer.id, layer.copyWith(x: 0.78)),
          ),
          _StudioChoiceChip(
            label: 'يسار'.tr,
            selected: false,
            onTap: () => _updateLayer(layer.id, layer.copyWith(x: 0.22)),
          ),
          _StudioChoiceChip(
            label: 'أعلى'.tr,
            selected: false,
            onTap: () => _updateLayer(layer.id, layer.copyWith(y: 0.20)),
          ),
          _StudioChoiceChip(
            label: 'أسفل'.tr,
            selected: false,
            onTap: () => _updateLayer(layer.id, layer.copyWith(y: 0.80)),
          ),
        ],
      ),
      const SizedBox(height: 14),
      _SectionLabel('ترتيب الطبقات (Z-Order)'.tr),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          _StudioChoiceChip(
            label: 'للمقدمة تماماً'.tr,
            selected: false,
            onTap: () => _moveLayerToEdge(layer.id, toFront: true),
          ),
          _StudioChoiceChip(
            label: 'طبقة للأمام'.tr,
            selected: false,
            onTap: () => _moveLayerZ(layer.id, 1),
          ),
          _StudioChoiceChip(
            label: 'طبقة للخلف'.tr,
            selected: false,
            onTap: () => _moveLayerZ(layer.id, -1),
          ),
          _StudioChoiceChip(
            label: 'للخلفية تماماً'.tr,
            selected: false,
            onTap: () => _moveLayerToEdge(layer.id, toFront: false),
          ),
        ],
      ),
    ];
  }

  // ===========================================================================
  //  DOCK TOOL PANELS (Templates / Background / Add / Publish)
  // ===========================================================================

  Widget _buildDockToolPanel() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      children: switch (_activeTool) {
        _StudioDockTool.templates => _buildTemplatesPanel(),
        _StudioDockTool.background => _buildBackgroundPanel(),
        _StudioDockTool.add => _buildAddElementsPanel(),
        _StudioDockTool.publish => _buildPublishPanel(),
      },
    );
  }

  List<Widget> _buildTemplatesPanel() {
    final presets = BannerStudioTemplates.presets(
      defaultTitle: widget.defaultTitle,
      defaultCta: widget.defaultCtaLabel,
    );
    return [
      _SectionLabel('قوالب احترافية جاهزة للتعديل'.tr),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.48,
        ),
        itemCount: presets.length,
        itemBuilder: (context, index) {
          final tpl = presets[index];
          return Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.md),
            child: InkWell(
              onTap: AppHaptics.action(() {
                _commitScene(tpl.scene);
                _selectLayer(null);
              }),
              borderRadius: BorderRadius.circular(AppRadii.md),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: IgnorePointer(
                        child: FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: 340,
                            height: HomeDesign.bannerHeight,
                            child: BannerStudioCanvasRenderer(scene: tpl.scene),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tpl.nameAr.tr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: AppFont.bold,
                                color: AppColors.text,
                              ),
                            ),
                          ),
                          Text(
                            tpl.subtitleAr.tr,
                            style: TextStyle(
                              fontSize: 10,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _buildBackgroundPanel() {
    final bg = _scene.background;
    void setBg(BannerStudioBackground next, {bool recordHistory = true}) {
      _commitScene(_scene.copyWith(background: next), recordHistory: recordHistory);
    }

    return [
      _SectionLabel('نوع الخلفية'.tr),
      Wrap(
        spacing: 6,
        children: [
          for (final k in BannerBgKind.values)
            _StudioChoiceChip(
              label: k.labelAr.tr,
              selected: bg.kind == k,
              onTap: () {
                if (k == BannerBgKind.image && !bg.hasImage) {
                  _pickBackgroundPhoto();
                } else {
                  setBg(bg.copyWith(kind: k));
                }
              },
            ),
        ],
      ),
      const SizedBox(height: 12),

      if (bg.kind == BannerBgKind.solid) ...[
        _SectionLabel('لون الخلفية'.tr),
        _ColorSwatchBar(
          selectedHex: bg.colorHex,
          onPick: (hex) => setBg(bg.copyWith(colorHex: hex)),
        ),
      ] else if (bg.kind == BannerBgKind.gradient) ...[
        _SectionLabel('اللون الأول'.tr),
        _ColorSwatchBar(
          selectedHex: bg.gradientStartHex,
          onPick: (hex) => setBg(bg.copyWith(gradientStartHex: hex)),
        ),
        const SizedBox(height: 10),
        _SectionLabel('اللون الثاني'.tr),
        _ColorSwatchBar(
          selectedHex: bg.gradientEndHex,
          onPick: (hex) => setBg(bg.copyWith(gradientEndHex: hex)),
        ),
        const SizedBox(height: 10),
        _StudioSliderRow(
          label: 'زاوية التدرج'.tr,
          value: bg.gradientAngleDeg,
          min: 0.0,
          max: 360.0,
          displayValue: '${bg.gradientAngleDeg.round()}°',
          onChanged: (v) =>
              setBg(bg.copyWith(gradientAngleDeg: v), recordHistory: false),
        ),
      ] else ...[
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: bg.hasImage ? 'تغيير صورة الخلفية'.tr : 'رفع صورة خلفية'.tr,
                leading: Icon(
                  AppIcons.banners,
                  size: 16,
                  color: AppColors.onPrimary,
                ),
                onPressed: _uploading ? null : _pickBackgroundPhoto,
              ),
            ),
            if (bg.hasImage) ...[
              const SizedBox(width: 8),
              AppBarCircleButton(
                tooltip: 'حذف الصورة'.tr,
                icon: AppIcons.delete,
                iconColor: AppColors.error,
                onTap: () => setBg(
                  bg.copyWith(
                    kind: BannerBgKind.gradient,
                    clearImagePath: true,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (bg.hasImage) ...[
          const SizedBox(height: 12),
          _SectionLabel('فلاتر الألوان (LUTs)'.tr),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in BannerPhotoFilter.values)
                _StudioChoiceChip(
                  label: f.labelAr.tr,
                  selected: bg.filter == f,
                  onTap: () => setBg(bg.copyWith(filter: f)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _StudioSliderRow(
            label: 'تقريب الصورة (Zoom)'.tr,
            value: bg.imageScale,
            min: 1.0,
            max: 2.4,
            displayValue: '${bg.imageScale.toStringAsFixed(1)}x',
            onReset: () => setBg(bg.copyWith(imageScale: 1.0)),
            onChanged: (v) =>
                setBg(bg.copyWith(imageScale: v), recordHistory: false),
          ),
          _StudioSliderRow(
            label: 'إزاحة عمودية'.tr,
            value: bg.imageOffsetY,
            min: -1.0,
            max: 1.0,
            displayValue: '${(bg.imageOffsetY * 100).round()}%',
            onReset: () => setBg(bg.copyWith(imageOffsetY: 0.0)),
            onChanged: (v) =>
                setBg(bg.copyWith(imageOffsetY: v), recordHistory: false),
          ),
          _StudioSliderRow(
            label: 'الإضاءة'.tr,
            value: bg.brightness,
            min: -0.35,
            max: 0.35,
            displayValue: '${(bg.brightness * 100).round()}%',
            onReset: () => setBg(bg.copyWith(brightness: 0.0)),
            onChanged: (v) =>
                setBg(bg.copyWith(brightness: v), recordHistory: false),
          ),
          _StudioSliderRow(
            label: 'التباين'.tr,
            value: bg.contrast,
            min: 0.70,
            max: 1.40,
            displayValue: '${(bg.contrast * 100).round()}%',
            onReset: () => setBg(bg.copyWith(contrast: 1.0)),
            onChanged: (v) =>
                setBg(bg.copyWith(contrast: v), recordHistory: false),
          ),
          _StudioSliderRow(
            label: 'ضبابية الخلفية (Blur)'.tr,
            value: bg.blur,
            min: 0.0,
            max: 10.0,
            displayValue: bg.blur.toStringAsFixed(1),
            onReset: () => setBg(bg.copyWith(blur: 0.0)),
            onChanged: (v) =>
                setBg(bg.copyWith(blur: v), recordHistory: false),
          ),
        ],
      ],

      const SizedBox(height: 12),
      _SectionLabel('طبقة التعتيم لوضوح النصوص (Scrim)'.tr),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final d in BannerScrimDirection.values)
            _StudioChoiceChip(
              label: d.labelAr.tr,
              selected: bg.scrimDirection == d,
              onTap: () => setBg(bg.copyWith(scrimDirection: d)),
            ),
        ],
      ),
      if (bg.scrimDirection != BannerScrimDirection.none) ...[
        const SizedBox(height: 8),
        _StudioSliderRow(
          label: 'قوة التعتيم'.tr,
          value: bg.scrimOpacity,
          min: 0.0,
          max: 0.85,
          displayValue: '${(bg.scrimOpacity * 100).round()}%',
          onChanged: (v) =>
              setBg(bg.copyWith(scrimOpacity: v), recordHistory: false),
        ),
      ],
    ];
  }

  List<Widget> _buildAddElementsPanel() {
    return [
      _SectionLabel('إضافة عناصر جديدة للوحة'.tr),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.25,
        children: [
          _AddElementCard(
            icon: IconsaxPlusLinear.text,
            label: 'عنوان رئيسي'.tr,
            onTap: () => _addLayer(
              BannerCanvasLayer(
                id: BannerStudioTemplates.newLayerId('txt'),
                type: BannerLayerType.text,
                x: 0.55,
                y: 0.45,
                widthFactor: 0.68,
                text: 'عنوان بارز'.tr,
                fontSize: 24,
                fontWeight: 900,
                colorHex: '#FFFFFF',
                hasShadow: true,
              ),
            ),
          ),
          _AddElementCard(
            icon: AppIcons.notes,
            label: 'نص فرعي'.tr,
            onTap: () => _addLayer(
              BannerCanvasLayer(
                id: BannerStudioTemplates.newLayerId('sub'),
                type: BannerLayerType.text,
                x: 0.55,
                y: 0.64,
                widthFactor: 0.68,
                text: 'وصف قصير للعرض'.tr,
                fontSize: 13.5,
                fontWeight: 500,
                colorHex: '#F5F0E8',
                opacity: 0.9,
              ),
            ),
          ),
          _AddElementCard(
            icon: AppIcons.sparkles,
            label: 'قص منتج AI'.tr,
            highlight: true,
            onTap: () => _addOrReplaceImageLayer(removeBackground: true),
          ),
          _AddElementCard(
            icon: AppIcons.banners,
            label: 'صورة مضافة'.tr,
            onTap: () => _addOrReplaceImageLayer(removeBackground: false),
          ),
          _AddElementCard(
            icon: IconsaxPlusLinear.link_2,
            label: 'زر إجراء'.tr,
            onTap: () => _addLayer(
              BannerCanvasLayer(
                id: BannerStudioTemplates.newLayerId('cta'),
                type: BannerLayerType.cta,
                x: 0.72,
                y: 0.80,
                text: widget.defaultCtaLabel,
                fontSize: 12,
                fontWeight: 800,
                colorHex: '#111318',
                bgColorHex: '#FFFFFF',
                borderRadius: 99,
              ),
            ),
          ),
          _AddElementCard(
            icon: IconsaxPlusLinear.shapes,
            label: 'هالة ضوئية'.tr,
            onTap: () => _addLayer(
              BannerCanvasLayer(
                id: BannerStudioTemplates.newLayerId('shp'),
                type: BannerLayerType.shape,
                shapeKind: BannerShapeKind.glowOrb,
                x: 0.22,
                y: 0.35,
                widthFactor: 0.42,
                heightFactor: 0.80,
                colorHex: '#FFFFFF',
                opacity: 0.22,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      _SectionLabel('ملصقات وشارات سريعة'.tr),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final st in const [
            ('-50%', '#EF4444', '#FFFFFF', 18.0),
            ('-30%', '#F59E0B', '#111318', 18.0),
            ('NEW', '#FFFFFF', '#111318', 11.5),
            ('عرض خاص', '#FFFFFF', '#111318', 11.0),
            ('توصيل مجاني', '#10B981', '#FFFFFF', 11.0),
            ('كمية محدودة', '#FDE68A', '#111318', 11.0),
          ])
            _StudioChoiceChip(
              label: st.$1.tr,
              selected: false,
              onTap: () => _addLayer(
                BannerCanvasLayer(
                  id: BannerStudioTemplates.newLayerId('bdg'),
                  type: BannerLayerType.badge,
                  x: 0.24,
                  y: 0.26,
                  text: st.$1.tr,
                  fontSize: st.$4,
                  fontWeight: 900,
                  bgColorHex: st.$2,
                  colorHex: st.$3,
                  borderRadius: st.$4 > 14 ? 14 : 99,
                  hasShadow: true,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 14),
      _SectionLabel('أشكال هندسية'.tr),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final sk in BannerShapeKind.values)
            _StudioChoiceChip(
              label: sk.labelAr.tr,
              selected: false,
              onTap: () => _addLayer(
                BannerCanvasLayer(
                  id: BannerStudioTemplates.newLayerId('shp'),
                  type: BannerLayerType.shape,
                  shapeKind: sk,
                  x: 0.5,
                  y: 0.5,
                  widthFactor: sk == BannerShapeKind.frame ? 0.90 : 0.30,
                  heightFactor: sk == BannerShapeKind.frame ? 0.82 : 0.55,
                  colorHex: '#FFFFFF',
                  opacity: sk == BannerShapeKind.frame ? 0.30 : 0.16,
                  strokeWidth: sk == BannerShapeKind.frame ? 1.5 : 0.0,
                  rotationDeg: sk == BannerShapeKind.diagonalStripe ? 18 : 0,
                  borderRadius: 16,
                ),
              ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _buildPublishPanel() {
    String fmtDate(DateTime? dt) => dt == null
        ? 'غير محدد'.tr
        : '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}';

    final targetOptions = switch (_targetType) {
      BannerTargetType.product => widget.products,
      BannerTargetType.category => widget.categories,
      BannerTargetType.shop => widget.shops,
      _ => const <BannerLinkOption>[],
    };
    final needsTargetPicker =
        _targetType == BannerTargetType.product ||
        _targetType == BannerTargetType.category ||
        (_targetType == BannerTargetType.shop && !widget.isShopContext);
    BannerLinkOption? selectedOption;
    if (_targetId != null) {
      for (final opt in targetOptions) {
        if (opt.id == _targetId) {
          selectedOption = opt;
          break;
        }
      }
    }

    return [
      if (widget.isShopContext)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                AppIcons.shieldTick,
                size: 18,
                color: AppColors.warning,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مراجعة الإدارة مطلوبة قبل النشر'.tr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: AppFont.bold,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'عند حفظ البنر أو تعديله سيُرسل تلقائياً للإدارة للموافقة عليه قبل ظهوره للعملاء.'
                          .tr,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        )
      else
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'تفعيل البنر للعملاء'.tr,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: AppFont.bold,
                    color: AppColors.text,
                  ),
                ),
              ),
              Switch(
                value: _isActive,
                activeThumbColor: AppColors.onPrimary,
                activeTrackColor: AppColors.primary,
                onChanged: (v) => setState(() => _isActive = v),
              ),
            ],
          ),
        ),
      const SizedBox(height: 14),
      _SectionLabel('وجهة الضغط على البنر'.tr),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final t in BannerTargetType.values)
            if (!(widget.isShopContext && t == BannerTargetType.shop && widget.currentShopId == null))
              _StudioChoiceChip(
                label: t.labelAr.tr,
                selected: _targetType == t,
                onTap: () => setState(() {
                  _targetType = t;
                  _targetId = null;
                }),
              ),
        ],
      ),
      if (needsTargetPicker) ...[
        const SizedBox(height: 10),
        Material(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(AppRadii.md),
          child: InkWell(
            onTap: () async {
              if (targetOptions.isEmpty) {
                showAppSnackBar(context, 'لا توجد خيارات متاحة حالياً'.tr);
                return;
              }
              final chosen = await AppBottomSheet.show<String>(
                context: context,
                child: AppBottomSheetScaffold(
                  title: _targetType.labelAr.tr,
                  child: SizedBox(
                    height: 320,
                    child: ListView.separated(
                      itemCount: targetOptions.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: AppColors.border),
                      itemBuilder: (ctx, i) {
                        final opt = targetOptions[i];
                        final active = opt.id == _targetId;
                        return ListTile(
                          dense: true,
                          title: Text(
                            opt.label,
                            style: TextStyle(
                              fontWeight: active
                                  ? AppFont.bold
                                  : AppFont.medium,
                              color: AppColors.text,
                            ),
                          ),
                          subtitle: opt.subtitle == null
                              ? null
                              : Text(
                                  opt.subtitle!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                          trailing: active
                              ? Icon(
                                  AppIcons.check,
                                  size: 18,
                                  color: AppColors.primary,
                                )
                              : null,
                          onTap: () => Navigator.of(ctx).pop(opt.id),
                        );
                      },
                    ),
                  ),
                ),
              );
              if (chosen != null && mounted) {
                setState(() => _targetId = chosen);
              }
            },
            borderRadius: BorderRadius.circular(AppRadii.md),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadii.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      selectedOption?.label ?? 'اختر الوجهة...'.tr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selectedOption != null
                            ? AppFont.bold
                            : AppFont.medium,
                        color: selectedOption != null
                            ? AppColors.text
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                  Icon(AppIcons.forward, size: 15, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 14),
      _SectionLabel('جدولة العرض (اختياري)'.tr),
      Row(
        children: [
          Expanded(
            child: _DatePickChip(
              label: 'تاريخ البداية'.tr,
              value: fmtDate(_startsAt),
              hasValue: _startsAt != null,
              onTap: () => _pickScheduleDate(isStart: true),
              onClear: () => setState(() => _startsAt = null),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _DatePickChip(
              label: 'تاريخ الانتهاء'.tr,
              value: fmtDate(_endsAt),
              hasValue: _endsAt != null,
              onTap: () => _pickScheduleDate(isStart: false),
              onClear: () => setState(() => _endsAt = null),
            ),
          ),
        ],
      ),
      if (widget.showSortOrder) ...[
        const SizedBox(height: 14),
        AppTextField(
          controller: _sortCtrl,
          label: 'ترتيب الظهور (الرقم الأصغر يظهر أولاً)'.tr,
          keyboardType: TextInputType.number,
        ),
      ],
      if (widget.banner != null && widget.onDelete != null) ...[
        const SizedBox(height: 18),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.error,
            side: BorderSide(color: AppColors.error.withValues(alpha: 0.4)),
            minimumSize: const Size(double.infinity, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.md),
            ),
          ),
          onPressed: _saving ? null : AppHaptics.action(_confirmAndDelete),
          icon: Icon(AppIcons.delete, size: 17, color: AppColors.error),
          label: Text(
            'حذف البنر'.tr,
            style: const TextStyle(fontWeight: AppFont.bold),
          ),
        ),
      ],
    ];
  }

  Widget _buildBottomToolDock(BannerCanvasLayer? selected) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          _DockTabButton(
            icon: AppIcons.grid,
            label: 'قوالب'.tr,
            selected: selected == null &&
                _activeTool == _StudioDockTool.templates,
            onTap: () {
              _selectLayer(null);
              setState(() => _activeTool = _StudioDockTool.templates);
            },
          ),
          _DockTabButton(
            icon: AppIcons.banners,
            label: 'خلفية'.tr,
            selected: selected == null &&
                _activeTool == _StudioDockTool.background,
            onTap: () {
              _selectLayer(null);
              setState(() => _activeTool = _StudioDockTool.background);
            },
          ),
          _DockTabButton(
            icon: AppIcons.add,
            label: 'إضافة'.tr,
            selected: selected == null && _activeTool == _StudioDockTool.add,
            onTap: () {
              _selectLayer(null);
              setState(() => _activeTool = _StudioDockTool.add);
            },
          ),
          _DockTabButton(
            icon: IconsaxPlusLinear.link_2,
            label: 'الوجهة'.tr,
            selected: selected == null &&
                _activeTool == _StudioDockTool.publish,
            onTap: () {
              _selectLayer(null);
              setState(() => _activeTool = _StudioDockTool.publish);
            },
          ),
        ],
      ),
    );
  }
}

// =============================================================================
//  STUDIO COMPACT UI COMPONENTS
// =============================================================================

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: AppFont.bold,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}

class _DockTabButton extends StatelessWidget {
  const _DockTabButton({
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
    return Expanded(
      child: Material(
        color: selected ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: InkWell(
          onTap: AppHaptics.action(onTap),
          borderRadius: BorderRadius.circular(AppRadii.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected ? AppColors.onPrimary : AppColors.text,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: AppFont.bold,
                    color: selected
                        ? AppColors.onPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InspectorSubTab extends StatelessWidget {
  const _InspectorSubTab({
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
      child: Material(
        color: selected ? AppColors.primary : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: InkWell(
          onTap: AppHaptics.action(onTap),
          borderRadius: BorderRadius.circular(AppRadii.pill),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: AppFont.bold,
                color: selected ? AppColors.onPrimary : AppColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickMiniPill extends StatelessWidget {
  const _QuickMiniPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fg = destructive
        ? AppColors.error
        : active
        ? AppColors.warning
        : AppColors.text;
    return Material(
      color: destructive
          ? AppColors.error.withValues(alpha: 0.12)
          : AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: destructive
                  ? AppColors.error.withValues(alpha: 0.32)
                  : active
                  ? AppColors.warning.withValues(alpha: 0.5)
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: AppFont.bold,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioChoiceChip extends StatelessWidget {
  const _StudioChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: AppFont.bold,
              color: selected ? AppColors.onPrimary : AppColors.text,
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorSwatchBar extends StatelessWidget {
  const _ColorSwatchBar({
    required this.selectedHex,
    required this.onPick,
    this.allowClear = false,
    this.onClear,
  });

  final String? selectedHex;
  final ValueChanged<String> onPick;
  final bool allowClear;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final normSelected = selectedHex?.trim().toUpperCase();
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (allowClear) ...[
            GestureDetector(
              onTap: onClear == null ? null : AppHaptics.action(onClear!),
              child: Container(
                width: 32,
                height: 32,
                margin: const EdgeInsetsDirectional.only(end: 7),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: normSelected == null
                        ? AppColors.primary
                        : AppColors.border,
                    width: normSelected == null ? 2 : 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  AppIcons.close,
                  size: 14,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
          for (final hex in kStudioColorSwatches)
            GestureDetector(
              onTap: AppHaptics.action(() => onPick(hex)),
              child: Container(
                width: 32,
                height: 32,
                margin: const EdgeInsetsDirectional.only(end: 7),
                decoration: BoxDecoration(
                  color: studioHexToColor(hex),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: normSelected == hex.toUpperCase()
                        ? const Color(0xFF38BDF8)
                        : AppColors.border,
                    width: normSelected == hex.toUpperCase() ? 2.4 : 1.0,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StudioSliderRow extends StatelessWidget {
  const _StudioSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.displayValue,
    required this.onChanged,
    this.onReset,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String displayValue;
  final ValueChanged<double> onChanged;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: AppFont.semiBold,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            GestureDetector(
              onTap: onReset == null ? null : AppHaptics.action(onReset!),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  displayValue,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: AppFont.bold,
                    color: AppColors.text,
                  ),
                ),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
            activeTrackColor: AppColors.primary,
            inactiveTrackColor: AppColors.border,
            thumbColor: AppColors.primary,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _AddElementCard extends StatelessWidget {
  const _AddElementCard({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlight ? AppColors.primary : AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(
              color: highlight ? AppColors.primary : AppColors.border,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 20,
                color: highlight ? AppColors.onPrimary : AppColors.text,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: AppFont.bold,
                  color: highlight ? AppColors.onPrimary : AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DatePickChip extends StatelessWidget {
  const _DatePickChip({
    required this.label,
    required this.value,
    required this.hasValue,
    required this.onTap,
    required this.onClear,
  });

  final String label;
  final String value;
  final bool hasValue;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: AppFont.bold,
                        color: AppColors.text,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasValue)
                GestureDetector(
                  onTap: AppHaptics.action(onClear),
                  child: Icon(
                    AppIcons.close,
                    size: 16,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
