import 'package:flutter/material.dart';
import '../../../../core/ai/product_traits.dart';
import '../../../../core/theme/app_design.dart';

class ProductTraitsEditor extends StatelessWidget {
  const ProductTraitsEditor({
    super.key,
    required this.selected,
    required this.source,
    required this.onChanged,
  });
  final Set<String> selected;
  final String source;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final en = AppLang.isEn;
    final theme = Theme.of(context).textTheme;
    final seasons = ProductTraits.keys('season');
    final all = selected.containsAll(seasons);
    final suggestions = ProductTraits.suggest(source)..removeAll(selected);
    for (final group in ProductTraits.single) {
      final ids = ProductTraits.keys(group);
      if (selected.intersection(ids).isNotEmpty) suggestions.removeAll(ids);
    }
    Widget chip(String id, String label, bool checked, VoidCallback tap) =>
        FilterChip(
          key: ValueKey('trait-$id'),
          label: Text(label),
          selected: checked,
          selectedColor: AppColors.primarySoft,
          checkmarkColor: AppColors.primary,
          side: BorderSide(
            color: checked ? AppColors.primary : AppColors.border,
          ),
          onSelected: (_) => tap(),
        );
    Widget group(String id) {
      final (ar, title, values) = ProductTraits.groups[id]!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppSpacing.md),
          Text(en ? title : ar, style: theme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              if (id == 'season')
                chip(
                  'all',
                  en ? 'All seasons' : 'جميع الفصول',
                  all,
                  () => onChanged(
                    all
                        ? selected.difference(seasons)
                        : selected.union(seasons),
                  ),
                ),
              for (final key in values.keys)
                chip(
                  key,
                  ProductTraits.label(key, en),
                  selected.contains(key),
                  () => onChanged(ProductTraits.toggle(selected, id, key)),
                ),
            ],
          ),
        ],
      );
    }

    final extra = ProductTraits.groups.keys.skip(3);
    final other = extra
        .expand((g) => ProductTraits.keys(g))
        .where(selected.contains);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: AppSpacing.lg),
        Row(
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              color: AppColors.primary,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                en ? 'Shopping recommendations' : 'توصيات المساعد',
                style: theme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          en
              ? 'Select what applies. Leave unknown details blank.'
              : 'اختَر كل ما ينطبق على القطعة واترك ما لا تعرفه فارغًا.',
          style: theme.bodySmall,
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  en
                      ? 'Suggested from your description'
                      : 'اقتراحات من بيانات القطعة',
                  style: theme.titleSmall,
                ),
                Text(
                  ProductTraits.summary(suggestions, en),
                  style: theme.bodyMedium,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  onPressed: () => onChanged(selected.union(suggestions)),
                  label: Text(en ? 'Apply suggestions' : 'اعتماد الاقتراحات'),
                ),
              ],
            ),
          ),
        ],
        for (final id in ProductTraits.groups.keys.take(3)) group(id),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            en ? 'Fabric, fit and audience' : 'القماش والقصّة والفئة',
            style: theme.titleSmall,
          ),
          subtitle: other.isEmpty
              ? null
              : Text(ProductTraits.summary(other, en)),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final id in extra) group(id),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ],
    );
  }
}
