import 'package:flutter/material.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../admin/domain/models/catalog_models.dart';

/// Reference layout: three columns, softly tinted circles and outlined symbols.
class CategoryDepartmentGrid extends StatelessWidget {
  const CategoryDepartmentGrid({
    super.key,
    required this.categories,
    required this.onSelected,
    this.compact = false,
    this.inAppBar = false,
    this.scrollController,
  });
  final List<CatalogCategory> categories;
  final ValueChanged<CatalogCategory> onSelected;
  final bool compact;
  final bool inAppBar;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final roots = categories.where((c) => c.parentId == null).toList();
    if (roots.isEmpty) return const SizedBox.shrink();
    return RepaintBoundary(
      child: Padding(
        padding: inAppBar
            ? const EdgeInsets.only(top: 6, bottom: 2)
            : compact
            ? const EdgeInsets.only(top: 4, bottom: 2)
            : const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.md),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth =
                (constraints.maxWidth - (AppSpacing.pageGutter * 2)).clamp(
                  0.0,
                  double.infinity,
                );
            const gap = HomeDesign.departmentGridGap;
            final tileHeight = compact ? 32.0 : 46.0;
            final perRow = (!compact && !inAppBar && roots.length > 5)
                ? 5
                : roots.length;
            final computedWidth =
                (availableWidth - ((perRow - 1) * gap)) / perRow;
            final wrapped = perRow < roots.length;

            if (wrapped) {
              final rows = <List<CatalogCategory>>[];
              for (var i = 0; i < roots.length; i += perRow) {
                final end = i + perRow > roots.length
                    ? roots.length
                    : i + perRow;
                rows.add(roots.sublist(i, end));
              }
              return Padding(
                padding: AppSpacing.pageHorizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var r = 0; r < rows.length; r++) ...[
                      if (r > 0) const SizedBox(height: AppSpacing.sm),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < rows[r].length; i++) ...[
                            if (i > 0) const SizedBox(width: gap),
                            _tile(
                              context,
                              rows[r][i],
                              tileWidth: computedWidth,
                              tileHeight: tileHeight,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              );
            }

            final needsScroll =
                computedWidth < HomeDesign.departmentSquareSize;
            final sixSlotWidth = ((availableWidth - (5 * gap)) / 6).clamp(
              HomeDesign.departmentSquareSize,
              68.0,
            );
            final tileWidth = needsScroll ? sixSlotWidth : computedWidth;

            final row = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < roots.length; i++) ...[
                  if (i > 0) const SizedBox(width: gap),
                  _tile(
                    context,
                    roots[i],
                    tileWidth: tileWidth,
                    tileHeight: tileHeight,
                  ),
                ],
              ],
            );

            if (!needsScroll) {
              return Padding(padding: AppSpacing.pageHorizontal, child: row);
            }
            return SingleChildScrollView(
              controller: scrollController,
              scrollDirection: Axis.horizontal,
              padding: AppSpacing.pageHorizontal,
              child: row,
            );
          },
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    CatalogCategory category, {
    required double tileWidth,
    required double tileHeight,
  }) {
    final isSkeleton = AppSkeleton.isActive(context);
    final label = category.localizedName;
    final useLightAppBar = inAppBar && !AppColors.isDark;
    final tileBg = useLightAppBar ? AppPalette.gray100 : AppColors.surfaceAlt;
    final tileBorder = useLightAppBar ? AppPalette.gray200 : AppColors.border;
    final iconColor = useLightAppBar ? AppPalette.gray900 : AppColors.primary;
    final textColor = useLightAppBar ? AppPalette.gray900 : AppColors.text;
    final radius = HomeDesign.departmentCornerRadius;
    final iconSize = compact ? 20.0 : HomeDesign.departmentIconSize;
    final kind = category.iconKey ?? '';
    final assetPath = _categoryAssetFor(kind);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheW = (tileWidth * dpr).round().clamp(96, 360);

    final labelStyle = TextStyle(
      fontSize: compact ? 10.5 : HomeDesign.departmentLabelSize,
      fontWeight: FontWeight.w700,
      height: 1.15,
      color: textColor,
    );
    final labelWidget = SizedBox(
      width: tileWidth,
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: isSkeleton ? TextOverflow.clip : TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: labelStyle,
      ),
    );

    return SizedBox(
      width: tileWidth,
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: AppHaptics.action(() => onSelected(category)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              isSkeleton
                  ? Bone(
                      width: tileWidth,
                      height: tileHeight,
                      borderRadius: BorderRadius.circular(radius),
                    )
                  : Container(
                      width: tileWidth,
                      height: tileHeight,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        color: tileBg,
                        border: Border.all(color: tileBorder),
                      ),
                      child: assetPath != null
                          ? Padding(
                              padding: (kind == 'women' ||
                                      kind == 'men' ||
                                      kind == 'kids')
                                  ? const EdgeInsets.only(
                                      top: 2,
                                      left: 2,
                                      right: 2,
                                    )
                                  : const EdgeInsets.all(3),
                              child: Image.asset(
                                assetPath,
                                width: tileWidth,
                                height: tileHeight,
                                fit: BoxFit.contain,
                                alignment: (kind == 'women' ||
                                        kind == 'men' ||
                                        kind == 'kids')
                                    ? Alignment.bottomCenter
                                    : Alignment.center,
                                cacheWidth: cacheW,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                                errorBuilder: (_, _, _) => Center(
                                  child: SizedBox(
                                    width: iconSize,
                                    height: iconSize,
                                    child: CustomPaint(
                                      painter: _DepartmentIcon(
                                        kind,
                                        iconColor,
                                        tileBg,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : Center(
                              child: SizedBox(
                                width: iconSize,
                                height: iconSize,
                                child: CustomPaint(
                                  painter: _DepartmentIcon(
                                    kind,
                                    iconColor,
                                    tileBg,
                                  ),
                                ),
                              ),
                            ),
                    ),
              SizedBox(height: compact ? 3 : AppSpacing.xs),
              labelWidget,
            ],
          ),
        ),
      ),
    );
  }
}

const _kCategoryAssets = <String, String>{
  'women': 'assets/images/categories/women.png',
  'men': 'assets/images/categories/men.png',
  'kids': 'assets/images/categories/kids.png',
  'clothing': 'assets/images/categories/clothing.png',
  'shoes': 'assets/images/categories/shoes.png',
  'accessories': 'assets/images/categories/accessories.png',
  'bags': 'assets/images/categories/bags.png',
  'electronics': 'assets/images/categories/electronics.png',
  'perfumes': 'assets/images/categories/perfumes.png',
  'beauty': 'assets/images/categories/beauty.png',
};

String? _categoryAssetFor(String kind) => _kCategoryAssets[kind];

/// Editorial fine-line outlined vector artwork with subtle 14% duotone fill
/// (luxury fashion look, never flat emoji-like solids).
class _DepartmentIcon extends CustomPainter {
  _DepartmentIcon(this.kind, this.fill, this.cutout, {this.gradient});
  final String kind;
  final Color fill, cutout;
  final Gradient? gradient;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);

    final shader = gradient?.createShader(const Rect.fromLTWH(0, 0, 64, 64));
    final tintPaint = Paint()..color = fill.withValues(alpha: 0.14);
    final fillStroke = Paint()
      ..color = fill
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    if (shader != null) fillStroke.shader = shader;

    final detailStroke = Paint()
      ..color = fill.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    if (shader != null) detailStroke.shader = shader;

    void shape(Path path) {
      canvas.drawPath(path, tintPaint);
      canvas.drawPath(path, fillStroke);
    }

    void box(Rect rect, double radius) {
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      canvas.drawRRect(rrect, tintPaint);
      canvas.drawRRect(rrect, fillStroke);
    }

    switch (kind) {
      case 'women':
        box(const Rect.fromLTWH(21, 9, 4.2, 10), 2);
        box(const Rect.fromLTWH(38.8, 9, 4.2, 10), 2);
        shape(
          Path()
            ..moveTo(21, 15)
            ..quadraticBezierTo(32, 23, 43, 15)
            ..lineTo(41, 28)
            ..quadraticBezierTo(48, 41, 52, 54)
            ..quadraticBezierTo(32, 59, 12, 54)
            ..quadraticBezierTo(16, 41, 23, 28)
            ..close(),
        );
        canvas.drawLine(
          const Offset(23.5, 29),
          const Offset(40.5, 29),
          detailStroke,
        );
        final pleat = Paint()
          ..color = fill.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(27, 35), const Offset(24, 51), pleat);
        canvas.drawLine(const Offset(37, 35), const Offset(40, 51), pleat);
        break;
      case 'men':
        shape(
          Path()
            ..moveTo(22, 10)
            ..lineTo(42, 10)
            ..lineTo(52, 16)
            ..quadraticBezierTo(55, 18, 55, 22)
            ..lineTo(52, 53)
            ..quadraticBezierTo(52, 56, 48, 56)
            ..lineTo(16, 56)
            ..quadraticBezierTo(12, 56, 12, 53)
            ..lineTo(9, 22)
            ..quadraticBezierTo(9, 18, 12, 16)
            ..close(),
        );
        canvas.drawPath(
          Path()
            ..moveTo(23, 10)
            ..lineTo(41, 10)
            ..lineTo(32, 34)
            ..close(),
          Paint()..color = cutout.withValues(alpha: 0.94),
        );
        shape(
          Path()
            ..moveTo(29.5, 11)
            ..lineTo(34.5, 11)
            ..lineTo(33.5, 16)
            ..lineTo(35.5, 28)
            ..lineTo(32, 33)
            ..lineTo(28.5, 28)
            ..lineTo(30.5, 16)
            ..close(),
        );
        canvas.drawLine(
          const Offset(39, 34),
          const Offset(47, 34),
          detailStroke,
        );
        final dotPaint = Paint()..color = fill.withValues(alpha: 0.85);
        canvas.drawCircle(const Offset(32, 41), 1.9, dotPaint);
        canvas.drawCircle(const Offset(32, 49), 1.9, dotPaint);
        break;
      case 'kids':
        shape(
          Path()
            ..moveTo(23, 10)
            ..quadraticBezierTo(32, 20, 41, 10)
            ..lineTo(49, 13)
            ..lineTo(57, 23)
            ..lineTo(48, 30)
            ..lineTo(44, 26)
            ..lineTo(44, 41)
            ..quadraticBezierTo(38, 43, 37, 54)
            ..lineTo(27, 54)
            ..quadraticBezierTo(26, 43, 20, 41)
            ..lineTo(20, 26)
            ..lineTo(16, 30)
            ..lineTo(7, 23)
            ..lineTo(15, 13)
            ..close(),
        );
        canvas.drawPath(
          Path()
            ..moveTo(32, 26)
            ..quadraticBezierTo(33.5, 31.5, 39, 33)
            ..quadraticBezierTo(33.5, 34.5, 32, 40)
            ..quadraticBezierTo(30.5, 34.5, 25, 33)
            ..quadraticBezierTo(30.5, 31.5, 32, 26)
            ..close(),
          detailStroke,
        );
        final snap = Paint()..color = fill.withValues(alpha: 0.85);
        canvas.drawCircle(const Offset(29, 50), 1.5, snap);
        canvas.drawCircle(const Offset(32, 50.5), 1.5, snap);
        canvas.drawCircle(const Offset(35, 50), 1.5, snap);
        break;
      case 'clothing':
        shape(
          Path()
            ..moveTo(22, 10)
            ..lineTo(13, 14)
            ..lineTo(4, 25)
            ..lineTo(15, 33)
            ..lineTo(20, 27)
            ..lineTo(20, 55)
            ..lineTo(45, 55)
            ..lineTo(45, 27)
            ..lineTo(50, 33)
            ..lineTo(60, 25)
            ..lineTo(51, 14)
            ..lineTo(42, 10)
            ..quadraticBezierTo(32, 24, 22, 10)
            ..close(),
        );
        break;
      case 'shoes':
        shape(
          Path()
            ..moveTo(7, 42)
            ..quadraticBezierTo(29, 38, 36, 20)
            ..lineTo(46, 26)
            ..lineTo(53, 16)
            ..lineTo(57, 18)
            ..lineTo(58, 53)
            ..lineTo(45, 53)
            ..lineTo(44, 46)
            ..lineTo(31, 53)
            ..lineTo(7, 53)
            ..quadraticBezierTo(2, 48, 7, 42)
            ..close(),
        );
        canvas.drawLine(const Offset(28, 33), const Offset(35, 36), detailStroke);
        canvas.drawLine(const Offset(33, 27), const Offset(40, 30), detailStroke);
        canvas.drawLine(const Offset(9, 48), const Offset(29, 48), detailStroke);
        break;
      case 'accessories':
        box(const Rect.fromLTWH(24, 4, 16, 56), 5);
        box(const Rect.fromLTWH(14, 16, 36, 34), 13);
        canvas.drawCircle(
          const Offset(32, 33),
          11,
          Paint()..color = cutout,
        );
        canvas.drawCircle(const Offset(32, 33), 11, detailStroke);
        final hand = Paint()
          ..color = fill
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(32, 33), const Offset(32, 25), hand);
        canvas.drawLine(const Offset(32, 33), const Offset(38, 36), hand);
        break;
      case 'bags':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(23, 9, 19, 23),
            const Radius.circular(0),
          ),
          fillStroke,
        );
        box(const Rect.fromLTWH(7, 24, 50, 32), 6);
        canvas.drawLine(const Offset(9, 35), const Offset(55, 35), detailStroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(28, 31, 8, 10),
            const Radius.circular(2.5),
          ),
          detailStroke,
        );
        break;
      case 'electronics':
        box(const Rect.fromLTWH(5, 11, 53, 35), 5);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(11, 17, 41, 21),
            const Radius.circular(2.5),
          ),
          Paint()..color = cutout.withValues(alpha: 0.35),
        );
        canvas.drawLine(const Offset(25, 46), const Offset(22, 54), fillStroke);
        canvas.drawLine(const Offset(39, 46), const Offset(42, 54), fillStroke);
        canvas.drawLine(const Offset(19, 55), const Offset(45, 55), fillStroke);
        break;
      case 'beauty':
        box(const Rect.fromLTWH(24, 5, 16, 11), 2.5);
        box(const Rect.fromLTWH(27, 18, 10, 4), 1);
        box(const Rect.fromLTWH(14, 24, 36, 33), 7);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(21, 32, 22, 16),
            const Radius.circular(3.5),
          ),
          Paint()..color = cutout.withValues(alpha: 0.28),
        );
        canvas.drawPath(
          Path()
            ..moveTo(32, 34)
            ..quadraticBezierTo(33, 39, 38, 40)
            ..quadraticBezierTo(33, 41, 32, 46)
            ..quadraticBezierTo(31, 41, 26, 40)
            ..quadraticBezierTo(31, 39, 32, 34)
            ..close(),
          detailStroke,
        );
        break;
      default:
        for (final x in [9.0, 35.0]) {
          for (final y in [9.0, 35.0]) {
            box(Rect.fromLTWH(x, y, 20, 20), 5);
          }
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DepartmentIcon old) =>
      old.kind != kind ||
      old.fill != fill ||
      old.cutout != cutout ||
      old.gradient != gradient;
}
