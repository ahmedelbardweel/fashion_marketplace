import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import '../filtering/filter_models.dart';
import '../search/search_history_service.dart';
import '../search/search_suggestions.dart';
import '../search/smart_search_sheets.dart';
import '../search/visual_search_service.dart';
import '../search/voice_search_service.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import 'app_bottom_sheet.dart';
import 'app_button.dart';
import 'app_empty.dart';
import 'app_skeleton.dart';
import 'auto_hide_bars_scaffold.dart';

/// Quick pill option rendered inside [AppFilterToolbar].
class AppQuickFilterOption {
  const AppQuickFilterOption({
    required this.id,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.icon,
    this.swatchColor,
  });

  final String id;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;
  final IconData? icon;
  final Color? swatchColor;
}

/// Active removable filter tag rendered below the toolbar.
class AppActiveFilterTag {
  const AppActiveFilterTag({
    required this.label,
    required this.onRemove,
    this.swatchColor,
  });

  final String label;
  final VoidCallback onRemove;
  final Color? swatchColor;
}

/// Option item used in [showAppSortSheet].
class AppSortChoice<T> {
  const AppSortChoice({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Opens a unified bottom sheet to choose a sort order.
Future<T?> showAppSortSheet<T>({
  required BuildContext context,
  required T current,
  required List<AppSortChoice<T>> options,
  String title = 'ترتيب النتائج',
}) {
  return AppBottomSheet.show<T>(
    context: context,
    child: AppBottomSheetScaffold(
      title: title.tr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final isSelected = opt.value == current;
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadii.md),
              onTap: AppHaptics.action(
                () => Navigator.of(context).pop(opt.value),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primarySoft
                      : AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.primaryBorder
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    if (opt.icon != null) ...[
                      Icon(
                        opt.icon,
                        size: 18,
                        color: isSelected ? AppColors.primaryDark : AppColors.icon,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Expanded(
                      child: Text(
                        opt.label.tr,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: isSelected
                              ? AppFont.bold
                              : AppFont.medium,
                          color: isSelected
                              ? AppColors.primaryDark
                              : AppColors.text,
                        ),
                      ),
                    ),
                    if (isSelected)
                      Icon(
                        AppIcons.checkCircleFilled,
                        size: 20,
                        color: AppColors.primaryDark,
                      ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    ),
  );
}

/// Search box styled with [InputDesign] search tokens and external sync support.
class AppSearchField extends StatefulWidget {
  const AppSearchField({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint = 'بحث...',
    this.onSubmitted,
    this.autofocus = false,
    this.focusNode,
    this.handleTapOutside = true,
    this.trailing,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String hint;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final FocusNode? focusNode;
  final bool handleTapOutside;
  final Widget? trailing;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  late final TextEditingController _controller;
  FocusNode? _internalFocusNode;
  bool _focused = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  void _handleFocusChange() {
    if (!mounted) return;
    final next = _effectiveFocusNode.hasFocus;
    if (next != _focused) {
      setState(() => _focused = next);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _focused = _effectiveFocusNode.hasFocus;
    _effectiveFocusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant AppSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocusNode)?.removeListener(
        _handleFocusChange,
      );
      _focused = _effectiveFocusNode.hasFocus;
      _effectiveFocusNode.addListener(_handleFocusChange);
    }
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_handleFocusChange);
    _internalFocusNode?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.isNotEmpty;
    final heroScope = HeroTopBarOverlayScope.maybeOf(context);
    final overHero = heroScope?.useHeroForeground ?? false;
    final onWhiteBar = heroScope?.useLightSurfaceForeground ?? false;

    final resolvedFill = overHero
        ? const Color(0x45000000)
        : onWhiteBar
        ? AppPalette.gray100
        : AppBarDesign.searchBackground;
    final resolvedBorder = overHero
        ? const Color(0x40FFFFFF)
        : onWhiteBar
        ? (_focused ? AppPalette.ink : AppPalette.gray200)
        : (_focused ? AppColors.primaryBorder : AppColors.border);
    final resolvedText = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : AppColors.text;
    final resolvedHint = overHero
        ? const Color(0xCCFFFFFF)
        : onWhiteBar
        ? AppPalette.gray500
        : AppBarDesign.searchHint;
    final resolvedIcon = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : AppBarDesign.searchIcon;
    final resolvedCursor = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : InputDesign.cursor;

    return Container(
      height: AppBarDesign.searchHeight,
      decoration: BoxDecoration(
        color: resolvedFill,
        borderRadius: BorderRadius.circular(AppBarDesign.searchRadius),
        border: Border.all(color: resolvedBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _effectiveFocusNode,
              autofocus: widget.autofocus,
              onTapOutside: widget.handleTapOutside
                  ? (_) => FocusManager.instance.primaryFocus?.unfocus()
                  : null,
              onChanged: (text) {
                if (text.isEmpty) {
                  ActiveVisualSearchStore.instance.clear();
                }
                setState(() {});
                widget.onChanged(text);
              },
              onSubmitted: (value) {
                FocusManager.instance.primaryFocus?.unfocus();
                widget.onSubmitted?.call(value);
              },
              textInputAction: TextInputAction.search,
              cursorColor: resolvedCursor,
              style: TextStyle(
                fontSize: 14,
                fontWeight: AppFont.medium,
                color: resolvedText,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 11,
                ),
                hintText: widget.hint.tr,
                hintStyle: TextStyle(
                  fontSize: 13.5,
                  color: resolvedHint,
                ),
                prefixIcon: Icon(
                  AppIcons.search,
                  size: 19,
                  color: resolvedIcon,
                ),
                suffixIcon: hasText
                    ? IconButton(
                        tooltip: 'مسح البحث'.tr,
                        onPressed: AppHaptics.action(() {
                          ActiveVisualSearchStore.instance.clear();
                          _controller.clear();
                          setState(() {});
                          widget.onChanged('');
                        }),
                        icon: Icon(
                          AppIcons.close,
                          size: 18,
                          color: resolvedHint,
                        ),
                      )
                    : null,
              ),
            ),
          ),
          if (widget.trailing != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: widget.trailing!,
            ),
        ],
      ),
    );
  }
}

/// Unified toolbar combining live search, quick pills, sort selector,
/// advanced filter button with badge count, active filter chips, and result stats.
class AppFilterToolbar extends StatefulWidget {
  const AppFilterToolbar({
    super.key,
    required this.searchValue,
    required this.onSearchChanged,
    this.searchHint = 'بحث...',
    this.quickOptions = const [],
    this.subQuickOptions = const [],
    this.activeTags = const [],
    this.onOpenAdvancedFilter,
    this.activeFacetCount = 0,
    this.sortLabel,
    this.isDefaultSort = true,
    this.onOpenSort,
    this.totalCount,
    this.filteredCount,
    this.hasActiveCustomization = false,
    this.onClearAll,
    this.padding,
    this.showCountWhenUnfiltered = false,
    this.showingSimilarFallback = false,
    this.enableSearchHistory = false,
    this.showPopularSearches = false,
    this.onFetchSuggestions,
    this.onProductSuggestionTap,
    this.onCategorySuggestionTap,
    this.onShopSuggestionTap,
    this.onVoiceIntent,
  });

  final String searchValue;
  final ValueChanged<String> onSearchChanged;
  final String searchHint;
  final List<AppQuickFilterOption> quickOptions;
  final List<AppQuickFilterOption> subQuickOptions;
  final List<AppActiveFilterTag> activeTags;
  final VoidCallback? onOpenAdvancedFilter;
  final int activeFacetCount;
  final String? sortLabel;
  final bool isDefaultSort;
  final VoidCallback? onOpenSort;
  final int? totalCount;
  final int? filteredCount;
  final bool hasActiveCustomization;
  final VoidCallback? onClearAll;
  final EdgeInsetsGeometry? padding;
  final bool showCountWhenUnfiltered;
  final bool showingSimilarFallback;
  final bool enableSearchHistory;
  final bool showPopularSearches;
  final Future<SearchSuggestionsResult> Function(String query)?
  onFetchSuggestions;
  final ValueChanged<SearchProductSuggestion>? onProductSuggestionTap;
  final ValueChanged<SearchCategorySuggestion>? onCategorySuggestionTap;
  final ValueChanged<SearchShopSuggestion>? onShopSuggestionTap;
  final ValueChanged<VoiceSearchIntent>? onVoiceIntent;

  @override
  State<AppFilterToolbar> createState() => _AppFilterToolbarState();
}

class _AppFilterToolbarState extends State<AppFilterToolbar> {
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _suggestDebounce;
  int _suggestGen = 0;
  bool _isSearchFocused = false;
  bool _loadingSuggestions = false;
  SearchSuggestionsResult _suggestions = SearchSuggestionsResult.empty;

  bool get _hasSuggestionPanel =>
      widget.enableSearchHistory ||
      widget.showPopularSearches ||
      widget.onFetchSuggestions != null;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onFocusChanged);
    if (widget.enableSearchHistory) {
      unawaited(SearchHistoryService.instance.ensureLoaded());
    }
  }

  @override
  void didUpdateWidget(covariant AppFilterToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchValue != widget.searchValue && _isSearchFocused) {
      _scheduleSuggestions(widget.searchValue);
    }
  }

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _searchFocusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!mounted) return;
    final focused = _searchFocusNode.hasFocus;
    if (focused == _isSearchFocused) return;
    setState(() => _isSearchFocused = focused);
    if (focused) {
      if (widget.enableSearchHistory) {
        unawaited(SearchHistoryService.instance.ensureLoaded());
      }
      _scheduleSuggestions(widget.searchValue);
    } else {
      _suggestDebounce?.cancel();
    }
  }

  void _scheduleSuggestions(String rawQuery) {
    final fetcher = widget.onFetchSuggestions;
    if (fetcher == null) return;
    _suggestDebounce?.cancel();
    final trimmed = rawQuery.trim();
    if (trimmed.length < 2) {
      _suggestGen++;
      if (_loadingSuggestions || !_suggestions.isEmpty) {
        setState(() {
          _loadingSuggestions = false;
          _suggestions = SearchSuggestionsResult.empty;
        });
      }
      return;
    }
    final gen = ++_suggestGen;
    setState(() => _loadingSuggestions = true);
    _suggestDebounce = Timer(const Duration(milliseconds: 160), () async {
      final result = await fetcher(trimmed);
      if (!mounted || gen != _suggestGen) return;
      setState(() {
        _loadingSuggestions = false;
        _suggestions = result;
      });
    });
  }

  void _commitSearch(String query) {
    final trimmed = query.trim();
    if (widget.enableSearchHistory && trimmed.length >= 2) {
      unawaited(SearchHistoryService.instance.record(trimmed));
    }
    widget.onSearchChanged(trimmed);
    _searchFocusNode.unfocus();
  }

  Future<void> _handleVisualSearch(
    BuildContext context, {
    VisualSearchQuery? initialQuery,
  }) async {
    final visualResult = await showVisualSearchSheet(
      context,
      initialQuery: initialQuery,
    );
    if (!context.mounted || visualResult == null) return;
    ActiveVisualSearchStore.instance.setQuery(visualResult);
    _commitSearch(visualResult.searchQueryText);
  }

  void _handleVoiceSearch(BuildContext context) {
    VoiceSearchFloatingOverlay.show(
      context: context,
      onResult: (spoken) {
        if (spoken.trim().isEmpty) return;
        ActiveVisualSearchStore.instance.clear();
        _commitSearch(spoken.trim());
      },
      onIntentResult: (intent) {
        if (intent.isEmpty) return;
        ActiveVisualSearchStore.instance.clear();
        final historyTerm = intent.buildQueryText(
          includeColor: true,
          includeSize: true,
        );
        if (widget.onVoiceIntent != null && intent.hasStructuredFilters) {
          if (widget.enableSearchHistory && historyTerm.trim().length >= 2) {
            unawaited(SearchHistoryService.instance.record(historyTerm.trim()));
          }
          widget.onVoiceIntent!(intent);
          _searchFocusNode.unfocus();
        } else {
          _commitSearch(historyTerm);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final showStatsRow =
        widget.activeTags.isNotEmpty ||
        widget.hasActiveCustomization ||
        (widget.showCountWhenUnfiltered && widget.totalCount != null);
    final dockedActions = DockedToolbarActionsScope.of(context);
    final topCollapse = TopBarScrollCollapseScope.of(context);

    return Padding(
      padding:
          widget.padding ??
          const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xs,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TapRegion(
            onTapOutside: (_) {
              if (_searchFocusNode.hasFocus) {
                _searchFocusNode.unfocus();
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AppSearchField(
                        value: widget.searchValue,
                        hint: widget.searchHint,
                        focusNode: _searchFocusNode,
                        handleTapOutside: false,
                        trailing: widget.onOpenAdvancedFilter == null
                            ? null
                            : _FilterTriggerButton(
                                activeCount: widget.activeFacetCount,
                                onTap: widget.onOpenAdvancedFilter!,
                              ),
                        onChanged: (text) {
                          widget.onSearchChanged(text);
                          if (_isSearchFocused) {
                            _scheduleSuggestions(text);
                          }
                        },
                        onSubmitted: _commitSearch,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    ValueListenableBuilder<bool>(
                      valueListenable:
                          VoiceSearchFloatingOverlay.isActiveNotifier,
                      builder: (context, isVoiceActive, _) {
                        return _CircleToolbarButton(
                          tooltip: 'بحث صوتي'.tr,
                          icon: IconsaxPlusLinear.microphone_2,
                          isActive: isVoiceActive,
                          onTap: () => _handleVoiceSearch(context),
                        );
                      },
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    ValueListenableBuilder<VisualSearchQuery?>(
                      valueListenable:
                          ActiveVisualSearchStore.instance.currentQuery,
                      builder: (context, visualQuery, _) {
                        return _CircleToolbarButton(
                          tooltip: 'بحث بالصورة'.tr,
                          icon: AppIcons.camera,
                          isActive:
                              visualQuery != null &&
                              widget.searchValue.trim().isNotEmpty,
                          onTap: () => _handleVisualSearch(context),
                        );
                      },
                    ),
                    if (dockedActions.isNotEmpty)
                      _DockedToolbarActions(
                        actions: dockedActions,
                        collapse: topCollapse,
                      ),
                    if (widget.onOpenSort != null &&
                        widget.quickOptions.isEmpty &&
                        widget.onOpenAdvancedFilter == null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      _SortActionButton(
                        label: widget.sortLabel,
                        isDefaultSort: widget.isDefaultSort,
                        onTap: widget.onOpenSort!,
                      ),
                    ],
                  ],
                ),
                if (_hasSuggestionPanel)
                  AnimatedSize(
                    duration: AppMotion.fast,
                    curve: AppMotion.curve,
                    alignment: Alignment.topCenter,
                    child: _isSearchFocused
                        ? _InlineSearchSuggestionsPanel(
                            query: widget.searchValue,
                            enableHistory: widget.enableSearchHistory,
                            showPopular: widget.showPopularSearches,
                            hasRemoteFetcher: widget.onFetchSuggestions != null,
                            loading: _loadingSuggestions,
                            suggestions: _suggestions,
                            onSelectQuery: _commitSearch,
                            onSelectCategory: (cat) {
                              _searchFocusNode.unfocus();
                              if (widget.onCategorySuggestionTap != null) {
                                widget.onCategorySuggestionTap!(cat);
                              } else {
                                _commitSearch(cat.name);
                              }
                            },
                            onSelectShop: (shop) {
                              _searchFocusNode.unfocus();
                              if (widget.onShopSuggestionTap != null) {
                                widget.onShopSuggestionTap!(shop);
                              } else {
                                _commitSearch(shop.name);
                              }
                            },
                            onSelectProduct: (prod) {
                              if (widget.enableSearchHistory &&
                                  widget.searchValue.trim().length >= 2) {
                                unawaited(
                                  SearchHistoryService.instance.record(
                                    widget.searchValue.trim(),
                                  ),
                                );
                              }
                              _searchFocusNode.unfocus();
                              if (widget.onProductSuggestionTap != null) {
                                widget.onProductSuggestionTap!(prod);
                              } else {
                                _commitSearch(prod.name);
                              }
                            },
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
          ValueListenableBuilder<VisualSearchQuery?>(
            valueListenable: ActiveVisualSearchStore.instance.currentQuery,
            builder: (context, visualQuery, _) {
              if (visualQuery == null || widget.searchValue.trim().isEmpty) {
                return const SizedBox.shrink();
              }
              final summaryParts = <String>[
                if (visualQuery.selectedGarmentType != null &&
                    visualQuery.selectedGarmentType!.isNotEmpty)
                  visualQuery.selectedGarmentType!.tr,
                visualQuery.primaryColorName.tr,
                visualQuery.pattern.labelAr.tr,
              ];
              return Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: AppColors.primaryBorder),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.xs),
                        child: Image.memory(
                          visualQuery.imageBytes,
                          width: 32,
                          height: 32,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _ColorDot(color: visualQuery.primarySwatch, size: 12),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${'بحث بالصورة'.tr}: ${summaryParts.join(' · ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: AppFont.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        onTap: AppHaptics.action(
                          () => _handleVisualSearch(
                            context,
                            initialQuery: visualQuery,
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            border: Border.all(color: AppColors.primaryBorder),
                          ),
                          child: Text(
                            'تعديل القص'.tr,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: AppFont.bold,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        onTap: AppHaptics.action(() {
                          ActiveVisualSearchStore.instance.clear();
                          widget.onSearchChanged('');
                        }),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            AppIcons.close,
                            size: 16,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (widget.quickOptions.isNotEmpty || widget.onOpenSort != null) ...[
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: ChipDesign.height,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  if (widget.onOpenSort != null) ...[
                    _SortPillChip(
                      label: widget.sortLabel ?? 'الأحدث',
                      isActive: !widget.isDefaultSort,
                      onTap: widget.onOpenSort!,
                    ),
                    if (widget.quickOptions.isNotEmpty)
                      const SizedBox(width: AppSpacing.xs),
                  ],
                  for (var i = 0; i < widget.quickOptions.length; i++) ...[
                    if (i > 0) const SizedBox(width: AppSpacing.xs),
                    _QuickPillChip(option: widget.quickOptions[i]),
                  ],
                ],
              ),
            ),
          ],
          if (widget.subQuickOptions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadii.md),
                border: Border.all(color: AppColors.border),
              ),
              child: SizedBox(
                height: ChipDesign.height - 4,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.subQuickOptions.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: AppSpacing.xs),
                  itemBuilder: (_, index) => _SubQuickPillChip(
                    option: widget.subQuickOptions[index],
                  ),
                ),
              ),
            ),
          ],
          if (widget.activeTags.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: widget.activeTags.length,
                separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
                itemBuilder: (_, index) =>
                    _ActiveFilterChipWidget(tag: widget.activeTags[index]),
              ),
            ),
          ],
          if (showStatsRow) ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                if (!widget.showingSimilarFallback &&
                    widget.filteredCount != null &&
                    widget.totalCount != null)
                  Expanded(
                    child: Text(
                      widget.hasActiveCustomization
                          ? AppLang.tr(
                              'عرض ${widget.filteredCount} من ${widget.totalCount}',
                            )
                          : AppLang.tr('إجمالي النتائج: ${widget.totalCount}'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: AppFont.semiBold,
                        color: AppColors.textMuted,
                      ),
                    ),
                  )
                else if (!widget.showingSimilarFallback &&
                    widget.filteredCount != null)
                  Expanded(
                    child: Text(
                      AppLang.tr('النتائج: ${widget.filteredCount}'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: AppFont.semiBold,
                        color: AppColors.textMuted,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (widget.hasActiveCustomization && widget.onClearAll != null)
                  TextButton.icon(
                    onPressed: AppHaptics.action(() {
                      ActiveVisualSearchStore.instance.clear();
                      widget.onClearAll!();
                    }),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppColors.primaryDark,
                    ),
                    icon: Icon(AppIcons.refresh, size: 14),
                    label: Text(
                      'مسح الكل'.tr,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: AppFont.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (widget.showingSimilarFallback) const AppSimilarResultsBanner(),
        ],
      ),
    );
  }
}

class _InlineSearchSuggestionsPanel extends StatelessWidget {
  const _InlineSearchSuggestionsPanel({
    required this.query,
    required this.enableHistory,
    required this.showPopular,
    required this.hasRemoteFetcher,
    required this.loading,
    required this.suggestions,
    required this.onSelectQuery,
    required this.onSelectCategory,
    required this.onSelectShop,
    required this.onSelectProduct,
  });

  final String query;
  final bool enableHistory;
  final bool showPopular;
  final bool hasRemoteFetcher;
  final bool loading;
  final SearchSuggestionsResult suggestions;
  final ValueChanged<String> onSelectQuery;
  final ValueChanged<SearchCategorySuggestion> onSelectCategory;
  final ValueChanged<SearchShopSuggestion> onSelectShop;
  final ValueChanged<SearchProductSuggestion> onSelectProduct;

  @override
  Widget build(BuildContext context) {
    final trimmed = query.trim();
    final isTyping = trimmed.length >= 2 && hasRemoteFetcher;

    return ValueListenableBuilder<List<String>>(
      valueListenable: SearchHistoryService.instance.history,
      builder: (context, recentItems, _) {
        if (!isTyping) {
          final hasHistory = enableHistory && recentItems.isNotEmpty;
          if (!hasHistory && !showPopular) return const SizedBox.shrink();

          return Container(
            margin: const EdgeInsets.only(top: AppSpacing.xs),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasHistory) ...[
                  Row(
                    children: [
                      Icon(AppIcons.search, size: 14, color: AppColors.iconMuted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'عمليات البحث الأخيرة'.tr,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: AppFont.bold,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        onTap: AppHaptics.action(
                          SearchHistoryService.instance.clear,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            'مسح الكل'.tr,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: AppFont.bold,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final term in recentItems)
                        Container(
                          decoration: BoxDecoration(
                            color: AppColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                onTap: AppHaptics.action(
                                  () => onSelectQuery(term),
                                ),
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.fromSTEB(
                                    10,
                                    5,
                                    6,
                                    5,
                                  ),
                                  child: Text(
                                    term,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: AppFont.medium,
                                      color: AppColors.text,
                                    ),
                                  ),
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                onTap: AppHaptics.action(
                                  () => SearchHistoryService.instance.remove(
                                    term,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.fromSTEB(
                                    2,
                                    5,
                                    8,
                                    5,
                                  ),
                                  child: Icon(
                                    AppIcons.close,
                                    size: 13,
                                    color: AppColors.iconMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
                if (hasHistory && showPopular)
                  const SizedBox(height: AppSpacing.sm),
                if (showPopular) ...[
                  Row(
                    children: [
                      Icon(
                        AppIcons.sparkles,
                        size: 14,
                        color: AppColors.primaryDark,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'بحث شائع'.tr,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: AppFont.bold,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final term
                          in SearchHistoryService.popularFashionTerms)
                        InkWell(
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          onTap: AppHaptics.action(() => onSelectQuery(term)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              border: Border.all(
                                color: AppColors.primaryBorder,
                              ),
                            ),
                            child: Text(
                              term.tr,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: AppFont.semiBold,
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          );
        }

        if (!loading && suggestions.isEmpty) {
          return const SizedBox.shrink();
        }

        return Container(
          margin: const EdgeInsets.only(top: AppSpacing.xs),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: AppColors.primary,
                  backgroundColor: AppColors.primarySoft,
                ),
              if (suggestions.categories.isNotEmpty ||
                  suggestions.shops.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.sm,
                    AppSpacing.sm,
                    AppSpacing.sm,
                    AppSpacing.xs,
                  ),
                  child: Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final cat in suggestions.categories)
                        InkWell(
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          onTap: AppHaptics.action(() => onSelectCategory(cat)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              border: Border.all(
                                color: AppColors.primaryBorder,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  AppIcons.grid,
                                  size: 13,
                                  color: AppColors.primaryDark,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  cat.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: AppFont.bold,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      for (final shop in suggestions.shops)
                        InkWell(
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          onTap: AppHaptics.action(() => onSelectShop(shop)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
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
                                  AppIcons.shop,
                                  size: 13,
                                  color: AppColors.icon,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  shop.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: AppFont.semiBold,
                                    color: AppColors.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              for (final prod in suggestions.products.take(4))
                InkWell(
                  onTap: AppHaptics.action(() => onSelectProduct(prod)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadii.xs),
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child:
                                prod.coverImage != null &&
                                    prod.coverImage!.isNotEmpty
                                ? AppNetworkImage(
                                    prod.coverImage!,
                                    fit: BoxFit.cover,
                                  )
                                : ColoredBox(
                                    color: AppColors.surfaceAlt,
                                    child: Icon(
                                      AppIcons.garment,
                                      size: 16,
                                      color: AppColors.iconMuted,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                prod.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: AppFont.semiBold,
                                  color: AppColors.text,
                                ),
                              ),
                              if (prod.categoryName != null &&
                                  prod.categoryName!.isNotEmpty)
                                Text(
                                  prod.categoryName!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        if (prod.discountPercent > 0) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.errorSoft,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                            ),
                            child: Text(
                              '-${prod.discountPercent}%',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: AppFont.bold,
                                color: AppColors.error,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          AppFormat.price(prod.price),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: AppFont.bold,
                            color: AppColors.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!suggestions.isEmpty)
                InkWell(
                  onTap: AppHaptics.action(() => onSelectQuery(trimmed)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      border: Border(
                        top: BorderSide(color: AppColors.border),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          AppIcons.search,
                          size: 14,
                          color: AppColors.primaryDark,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${'عرض كل النتائج لـ'.tr} "$trimmed"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: AppFont.bold,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Clean minimal banner displayed when an exact search/visual query has 0 direct
/// hits and similar products are shown below it.
class AppSimilarResultsBanner extends StatelessWidget {
  const AppSimilarResultsBanner({
    super.key,
    this.onClear,
  });

  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      alignment: Alignment.center,
      child: Text(
        'لا توجد منتجات مطابقة'.tr,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: AppFont.semiBold,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}

class _DockedToolbarActions extends StatelessWidget {
  const _DockedToolbarActions({
    required this.actions,
    required this.collapse,
  });

  final List<Widget> actions;
  final double collapse;

  @override
  Widget build(BuildContext context) {
    final t = collapse.clamp(0.0, 1.0);
    if (actions.isEmpty || t <= 0.005) return const SizedBox.shrink();

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          const SizedBox(width: AppSpacing.xs),
          _buildAnimatedItem(actions[i], i, t),
        ],
      ],
    );

    Widget content = IgnorePointer(
      ignoring: t < 0.45,
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        widthFactor: t,
        child: row,
      ),
    );

    if (t < 0.99) {
      content = ClipRect(child: content);
    }

    return content;
  }

  Widget _buildAnimatedItem(Widget child, int index, double t) {
    final start = (index * 0.12).clamp(0.0, 0.35);
    final end = (start + 0.88).clamp(0.0, 1.0);
    final localT = ((t - start) / (end - start)).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(localT);
    final dy = -16.0 * (1.0 - eased);
    final scale = 0.84 + (0.16 * eased);

    return Opacity(
      opacity: eased,
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Transform.scale(scale: scale, child: child),
      ),
    );
  }
}

class _CircleToolbarButton extends StatelessWidget {
  const _CircleToolbarButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.isActive = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final heroScope = HeroTopBarOverlayScope.maybeOf(context);
    final overHero = heroScope?.useHeroForeground ?? false;
    final onWhiteBar = heroScope?.useLightSurfaceForeground ?? false;

    final resolvedFill = overHero
        ? const Color(0x45000000)
        : onWhiteBar
        ? (isActive ? AppPalette.gray200 : AppPalette.gray100)
        : (isActive ? AppColors.primarySoft : AppColors.surfaceAlt);
    final resolvedBorder = overHero
        ? const Color(0x40FFFFFF)
        : onWhiteBar
        ? (isActive ? AppPalette.gray400 : AppPalette.gray200)
        : (isActive ? AppColors.primaryBorder : AppColors.border);
    final resolvedIcon = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : (isActive ? AppColors.primaryDark : CatalogDesign.filterButtonIcon);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: resolvedFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.button),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.button),
          ),
          onTap: AppHaptics.action(onTap),
          child: Container(
            width: AppBarDesign.searchHeight,
            height: AppBarDesign.searchHeight,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.button),
              border: Border.all(color: resolvedBorder),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 19, color: resolvedIcon),
          ),
        ),
      ),
    );
  }
}

class _FilterTriggerButton extends StatelessWidget {
  const _FilterTriggerButton({
    required this.activeCount,
    required this.onTap,
  });

  final int activeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasActive = activeCount > 0;
    final heroScope = HeroTopBarOverlayScope.maybeOf(context);
    final overHero = heroScope?.useHeroForeground ?? false;
    final onWhiteBar = heroScope?.useLightSurfaceForeground ?? false;

    final resolvedFill = overHero
        ? const Color(0x38000000)
        : onWhiteBar
        ? (hasActive ? AppPalette.gray200 : AppPalette.white)
        : (hasActive ? AppColors.primarySoft : AppColors.surface);
    final resolvedBorder = overHero
        ? const Color(0x40FFFFFF)
        : onWhiteBar
        ? (hasActive ? AppPalette.gray400 : AppPalette.gray200)
        : (hasActive ? AppColors.primaryBorder : AppColors.border);
    final resolvedIcon = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : (hasActive ? AppColors.primaryDark : CatalogDesign.filterButtonIcon);
    final resolvedBadgeBg = onWhiteBar ? AppPalette.ink : AppColors.primary;
    final resolvedBadgeFg = onWhiteBar ? AppPalette.white : AppColors.onPrimary;

    return Tooltip(
      message: 'فلترة'.tr,
      child: Material(
        color: resolvedFill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          onTap: AppHaptics.action(onTap),
          child: Container(
            height: AppBarDesign.searchHeight - 8,
            padding: EdgeInsets.symmetric(horizontal: hasActive ? 10 : 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(color: resolvedBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  AppIcons.filter,
                  size: 18,
                  color: resolvedIcon,
                ),
                if (hasActive) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5.5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: resolvedBadgeBg,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text(
                      '$activeCount',
                      style: TextStyle(
                        color: resolvedBadgeFg,
                        fontSize: 10.5,
                        fontWeight: AppFont.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SortActionButton extends StatelessWidget {
  const _SortActionButton({
    required this.label,
    required this.isDefaultSort,
    required this.onTap,
  });

  final String? label;
  final bool isDefaultSort;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final highlighted = !isDefaultSort;
    return Tooltip(
      message: label?.tr ?? 'ترتيب النتائج'.tr,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        onTap: AppHaptics.action(onTap),
        child: Container(
          height: AppBarDesign.searchHeight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: highlighted ? AppColors.primarySoft : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: highlighted ? AppColors.primaryBorder : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.swap_vert_rounded,
                size: 19,
                color: highlighted ? AppColors.primaryDark : AppColors.icon,
              ),
              if (label != null) ...[
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 96),
                  child: Text(
                    label!.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: AppFont.bold,
                      color: highlighted
                          ? AppColors.primaryDark
                          : AppColors.text,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SortPillChip extends StatelessWidget {
  const _SortPillChip({
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  final String label;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(ChipDesign.radius),
      onTap: AppHaptics.action(onTap),
      child: Container(
        height: ChipDesign.height,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primarySoft : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(ChipDesign.radius),
          border: Border.all(
            color: isActive ? AppColors.primaryBorder : AppColors.borderStrong,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.swap_vert_rounded,
              size: 16,
              color: isActive ? AppColors.primaryDark : AppColors.icon,
            ),
            const SizedBox(width: 5),
            Text(
              label.tr,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isActive ? AppFont.bold : AppFont.semiBold,
                color: isActive ? AppColors.primaryDark : AppColors.text,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              AppIcons.chevronDown,
              size: 14,
              color: isActive ? AppColors.primaryDark : AppColors.iconMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickPillChip extends StatelessWidget {
  const _QuickPillChip({required this.option});

  final AppQuickFilterOption option;

  @override
  Widget build(BuildContext context) {
    final isSkeleton = AppSkeleton.isActive(context);
    final selected = option.selected && !isSkeleton;
    return Material(
      color: selected ? ChipDesign.selectedBackground : ChipDesign.background,
      borderRadius: BorderRadius.circular(ChipDesign.radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(ChipDesign.radius),
        onTap: AppHaptics.action(option.onTap, cue: HapticCue.selection),
        child: Container(
          height: ChipDesign.height,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ChipDesign.radius),
            border: Border.all(
              color: selected
                  ? ChipDesign.selectedBorder
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (option.swatchColor != null) ...[
                _ColorDot(color: option.swatchColor!, size: 12),
                const SizedBox(width: 6),
              ] else if (option.icon != null) ...[
                Icon(
                  option.icon,
                  size: 15,
                  color: selected ? ChipDesign.selectedText : AppColors.icon,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                option.label.tr,
                style: TextStyle(
                  fontSize: ChipDesign.textSize,
                  fontWeight: selected
                      ? ChipDesign.selectedWeight
                      : ChipDesign.textWeight,
                  color: selected ? ChipDesign.selectedText : ChipDesign.text,
                ),
              ),
              if (option.count != null) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.onPrimary.withValues(alpha: 0.22)
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Text(
                    '${option.count}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: AppFont.bold,
                      color: selected
                          ? ChipDesign.selectedText
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SubQuickPillChip extends StatelessWidget {
  const _SubQuickPillChip({required this.option});

  final AppQuickFilterOption option;

  @override
  Widget build(BuildContext context) {
    final isSkeleton = AppSkeleton.isActive(context);
    final selected = option.selected && !isSkeleton;
    return Material(
      color: selected ? AppColors.primarySoft : AppColors.surface,
      borderRadius: BorderRadius.circular(ChipDesign.radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(ChipDesign.radius),
        onTap: AppHaptics.action(option.onTap, cue: HapticCue.selection),
        child: Container(
          height: ChipDesign.height - 4,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ChipDesign.radius),
            border: Border.all(
              color: selected ? AppColors.primaryBorder : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (option.icon != null) ...[
                Icon(
                  option.icon,
                  size: 13.5,
                  color: selected ? AppColors.primaryDark : AppColors.icon,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                option.label.tr,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? AppFont.bold : AppFont.medium,
                  color: selected ? AppColors.primaryDark : AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActiveFilterChipWidget extends StatelessWidget {
  const _ActiveFilterChipWidget({required this.tag});

  final AppActiveFilterTag tag;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tag.swatchColor != null) ...[
            _ColorDot(color: tag.swatchColor!, size: 11),
            const SizedBox(width: 5),
          ],
          Text(
            tag.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: AppFont.semiBold,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: AppHaptics.action(tag.onRemove, cue: HapticCue.selection),
            borderRadius: BorderRadius.circular(AppRadii.pill),
            child: Icon(
              AppIcons.close,
              size: 15,
              color: AppColors.primaryDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, this.size = 14});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.borderStrong,
          width: 1,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Advanced Filter Sheet Scaffolding & Sections
// ---------------------------------------------------------------------------

/// Scrollable filter sheet scaffold with header reset button and sticky CTA.
class AppFilterSheetScaffold extends StatelessWidget {
  const AppFilterSheetScaffold({
    super.key,
    required this.title,
    required this.children,
    required this.onApply,
    this.onReset,
    this.applyLabel = 'عرض النتائج',
    this.resetLabel = 'إعادة ضبط',
    this.activeCount = 0,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onApply;
  final VoidCallback? onReset;
  final String applyLabel;
  final String resetLabel;
  final int activeCount;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.86,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(SheetDesign.topRadius),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpacing.sm),
              Center(
                child: Container(
                  width: SheetDesign.handleWidth,
                  height: SheetDesign.handleHeight,
                  decoration: BoxDecoration(
                    color: SheetDesign.handle,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            title.tr,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: AppFont.bold,
                              color: AppColors.text,
                            ),
                          ),
                          if (activeCount > 0) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primarySoft,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                              ),
                              child: Text(
                                '$activeCount',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: AppFont.bold,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (onReset != null)
                      TextButton(
                        onPressed: AppHaptics.action(onReset),
                        child: Text(
                          resetLabel.tr,
                          style: TextStyle(
                            fontWeight: AppFont.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: AppButton(
                  label: applyLabel.tr,
                  onPressed: AppHaptics.action(onApply, cue: HapticCue.medium),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Titled filter section inside [AppFilterSheetScaffold].
class AppFilterSection extends StatelessWidget {
  const AppFilterSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title.tr,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: AppFont.bold,
                    color: AppColors.text,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          child,
        ],
      ),
    );
  }
}

/// Builds hierarchical quick filter pills (top-level departments + contextual subcategories row)
/// for [AppFilterToolbar].
({
  List<AppQuickFilterOption> mainOptions,
  List<AppQuickFilterOption> subOptions,
}) buildHierarchicalCategoryQuickOptions({
  required List<CatalogCategory> categories,
  required String? selectedCategoryId,
  required ValueChanged<String?> onSelectCategory,
  List<AppQuickFilterOption> leadingOptions = const [],
  String idPrefix = 'cat',
}) {
  if (categories.isEmpty) {
    return (mainOptions: leadingOptions, subOptions: const []);
  }

  final byId = {for (final c in categories) c.id: c};
  final roots = <CatalogCategory>[];
  final childrenByParent = <String, List<CatalogCategory>>{};

  for (final c in categories) {
    if (c.parentId == null || !byId.containsKey(c.parentId)) {
      roots.add(c);
    } else {
      (childrenByParent[c.parentId!] ??= []).add(c);
    }
  }

  final selectedCategory =
      selectedCategoryId != null ? byId[selectedCategoryId] : null;
  final activeDepartmentId = selectedCategory == null
      ? null
      : (selectedCategory.parentId != null &&
                byId.containsKey(selectedCategory.parentId))
            ? selectedCategory.parentId
            : selectedCategory.id;

  final mainOptions = <AppQuickFilterOption>[
    ...leadingOptions,
    AppQuickFilterOption(
      id: '${idPrefix}_all',
      label: 'الكل',
      selected: selectedCategoryId == null,
      onTap: () => onSelectCategory(null),
    ),
    for (final root in roots)
      AppQuickFilterOption(
        id: '${idPrefix}_${root.id}',
        label: root.name,
        selected: activeDepartmentId == root.id,
        onTap: () {
          final isSameDept = activeDepartmentId == root.id;
          onSelectCategory(isSameDept ? null : root.id);
        },
      ),
  ];

  final activeSubcategories = activeDepartmentId != null
      ? (childrenByParent[activeDepartmentId] ?? const <CatalogCategory>[])
      : const <CatalogCategory>[];
  final activeRoot =
      activeDepartmentId != null ? byId[activeDepartmentId] : null;

  final subOptions = <AppQuickFilterOption>[
    if (activeRoot != null && activeSubcategories.isNotEmpty) ...[
      AppQuickFilterOption(
        id: '${idPrefix}_sub_all_${activeRoot.id}',
        label: '${'كل'.tr} ${activeRoot.name.tr}',
        selected: selectedCategoryId == activeRoot.id,
        onTap: () => onSelectCategory(activeRoot.id),
      ),
      for (final sub in activeSubcategories)
        AppQuickFilterOption(
          id: '${idPrefix}_sub_${sub.id}',
          label: sub.name,
          selected: selectedCategoryId == sub.id,
          onTap: () {
            final isSameSub = selectedCategoryId == sub.id;
            onSelectCategory(isSameSub ? activeRoot.id : sub.id);
          },
        ),
    ],
  ];

  return (mainOptions: mainOptions, subOptions: subOptions);
}

/// Two-level hierarchical category selector for bottom sheets:
/// Level 1 (top): Root departments.
/// Level 2 (below, when a department is selected): Subcategories for that department.
class AppHierarchicalCategorySelector extends StatelessWidget {
  const AppHierarchicalCategorySelector({
    super.key,
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelected,
    this.allowAll = true,
    this.allLabel = 'الكل',
    this.showAllDepartmentOption = true,
  });

  final List<CatalogCategory> categories;
  final String? selectedCategoryId;
  final ValueChanged<String?> onSelected;
  final bool allowAll;
  final String allLabel;
  final bool showAllDepartmentOption;

  @override
  Widget build(BuildContext context) {
    final byId = {for (final c in categories) c.id: c};
    final roots = <CatalogCategory>[];
    final childrenByParent = <String, List<CatalogCategory>>{};

    for (final c in categories) {
      if (c.parentId == null || !byId.containsKey(c.parentId)) {
        roots.add(c);
      } else {
        (childrenByParent[c.parentId!] ??= []).add(c);
      }
    }

    final selectedCat =
        selectedCategoryId != null ? byId[selectedCategoryId] : null;
    final activeDepartmentId = selectedCat == null
        ? null
        : (selectedCat.parentId != null &&
                  byId.containsKey(selectedCat.parentId))
              ? selectedCat.parentId
              : selectedCat.id;
    final activeDepartment =
        activeDepartmentId != null ? byId[activeDepartmentId] : null;
    final subcategories = activeDepartmentId != null
        ? (childrenByParent[activeDepartmentId] ?? const <CatalogCategory>[])
        : const <CatalogCategory>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            if (allowAll)
              _FilterSheetChip(
                label: allLabel.tr,
                selected: selectedCategoryId == null,
                onTap: () => onSelected(null),
              ),
            for (final root in roots)
              _FilterSheetChip(
                label: root.name.tr,
                selected: activeDepartmentId == root.id,
                onTap: () {
                  if (activeDepartmentId == root.id && allowAll) {
                    onSelected(null);
                  } else {
                    onSelected(root.id);
                  }
                },
              ),
          ],
        ),
        if (activeDepartment != null && subcategories.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      AppIcons.catalog,
                      size: 14,
                      color: AppColors.primaryDark,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${'أقسام'.tr} ${activeDepartment.name.tr}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: AppFont.bold,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (showAllDepartmentOption)
                      _FilterSheetChip(
                        label: '${'كل'.tr} ${activeDepartment.name.tr}',
                        selected: selectedCategoryId == activeDepartment.id,
                        onTap: () => onSelected(activeDepartment.id),
                      ),
                    for (final sub in subcategories)
                      _FilterSheetChip(
                        label: sub.name.tr,
                        selected: selectedCategoryId == sub.id,
                        onTap: () {
                          if (selectedCategoryId == sub.id &&
                              showAllDepartmentOption) {
                            onSelected(activeDepartment.id);
                          } else {
                            onSelected(sub.id);
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Choice chip grid for single-value facet selection inside filter sheets.
class AppFilterChoiceWrap<T> extends StatelessWidget {
  const AppFilterChoiceWrap({
    super.key,
    required this.options,
    required this.selectedValue,
    required this.labelBuilder,
    required this.onSelected,
    this.allowDeselect = true,
    this.allLabel,
  });

  final List<T> options;
  final T? selectedValue;
  final String Function(T value) labelBuilder;
  final ValueChanged<T?> onSelected;
  final bool allowDeselect;
  final String? allLabel;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        if (allLabel != null)
          _FilterSheetChip(
            label: allLabel!.tr,
            selected: selectedValue == null,
            onTap: () => onSelected(null),
          ),
        for (final item in options)
          _FilterSheetChip(
            label: labelBuilder(item).tr,
            selected: selectedValue == item,
            onTap: () {
              if (selectedValue == item && allowDeselect) {
                onSelected(null);
              } else {
                onSelected(item);
              }
            },
          ),
      ],
    );
  }
}

/// Color picker wrap with swatch indicator dots inside filter sheets.
class AppFilterColorWrap extends StatelessWidget {
  const AppFilterColorWrap({
    super.key,
    required this.colors,
    required this.selectedColor,
    required this.onSelected,
  });

  final List<String> colors;
  final String? selectedColor;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final normalizedSelected = normalizeSearchText(selectedColor);
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        _FilterSheetChip(
          label: 'الكل'.tr,
          selected: selectedColor == null || selectedColor!.isEmpty,
          onTap: () => onSelected(null),
        ),
        for (final color in colors)
          _FilterSheetChip(
            label: color.tr,
            selected:
                normalizedSelected.isNotEmpty &&
                normalizeSearchText(color) == normalizedSelected,
            swatchColor: resolveColorSwatch(color),
            onTap: () {
              final isSame =
                  normalizedSelected.isNotEmpty &&
                  normalizeSearchText(color) == normalizedSelected;
              onSelected(isSame ? null : color);
            },
          ),
      ],
    );
  }
}

/// Numeric min/max range editor with optional quick preset pills.
class AppFilterRangeInputs extends StatelessWidget {
  const AppFilterRangeInputs({
    super.key,
    required this.minController,
    required this.maxController,
    this.minLabel = 'من',
    this.maxLabel = 'إلى',
    this.currencySuffix = 'شيكل',
    this.presets = const [],
    this.onPresetSelected,
  });

  final TextEditingController minController;
  final TextEditingController maxController;
  final String minLabel;
  final String maxLabel;
  final String currencySuffix;
  final List<(String label, double? min, double? max)> presets;
  final void Function(double? min, double? max)? onPresetSelected;

  @override
  Widget build(BuildContext context) {
    final currentMin = double.tryParse(minController.text.trim());
    final currentMax = double.tryParse(maxController.text.trim());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: minController,
                textInputAction: TextInputAction.done,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                onSubmitted: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(
                  labelText: '${minLabel.tr} (${currencySuffix.tr})',
                  hintText: '0',
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: TextField(
                controller: maxController,
                textInputAction: TextInputAction.done,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                onSubmitted: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(
                  labelText: '${maxLabel.tr} (${currencySuffix.tr})',
                  hintText: '∞',
                ),
              ),
            ),
          ],
        ),
        if (presets.isNotEmpty && onPresetSelected != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: presets.map((preset) {
              final (label, min, max) = preset;
              final isMatch = currentMin == min && currentMax == max;
              return _FilterSheetChip(
                label: label.tr,
                selected: isMatch,
                onTap: () {
                  minController.text = min == null ? '' : min.toStringAsFixed(0);
                  maxController.text = max == null ? '' : max.toStringAsFixed(0);
                  onPresetSelected!(min, max);
                },
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

/// Toggle row styled smoothly for boolean filter options (e.g. "متوفر فقط").
class AppFilterSwitchRow extends StatelessWidget {
  const AppFilterSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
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
                  title.tr,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: AppFont.bold,
                    color: AppColors.text,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!.tr,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: AppHaptics.change(onChanged),
            activeThumbColor: AppColors.primary,
          ),
        ],
      ),
    );
  }
}

class _FilterSheetChip extends StatelessWidget {
  const _FilterSheetChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatchColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? swatchColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(ChipDesign.radius),
      onTap: AppHaptics.action(onTap),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? ChipDesign.selectedBackground : ChipDesign.background,
          borderRadius: BorderRadius.circular(ChipDesign.radius),
          border: Border.all(
            color: selected ? ChipDesign.selectedBorder : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (swatchColor != null) ...[
              _ColorDot(color: swatchColor!, size: 12),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: ChipDesign.textSize,
                fontWeight: selected
                    ? ChipDesign.selectedWeight
                    : ChipDesign.textWeight,
                color: selected ? ChipDesign.selectedText : ChipDesign.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Consistent zero-match view displayed below [AppFilterToolbar] with quick reset.
class AppFilterEmptyState extends StatelessWidget {
  const AppFilterEmptyState({
    super.key,
    required this.onReset,
    this.title = 'لا توجد نتائج مطابقة',
    this.message = 'جرّب تعديل كلمات البحث أو مسح بعض الفلاتر لعرض المزيد.',
    this.resetLabel = 'إعادة ضبط الفلاتر',
  });

  final VoidCallback onReset;
  final String title;
  final String message;
  final String resetLabel;

  @override
  Widget build(BuildContext context) {
    return AppEmpty(
      icon: AppIcons.searchOff,
      title: title.tr,
      message: message.tr,
      actionLabel: resetLabel.tr,
      onAction: onReset,
    );
  }
}
