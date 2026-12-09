import 'package:flutter/material.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../admin/domain/models/catalog_models.dart';

/// Reference layout: three columns, softly tinted circles and outlined symbols.
class CategoryDepartmentGrid extends StatelessWidget {
  const CategoryDepartmentGrid({
    super.key,
    required this.categories,
    required this.onSelected,
  });
  final List<CatalogCategory> categories;
  final ValueChanged<CatalogCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    final roots = categories.where((c) => c.parentId == null).toList();
    if (roots.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth =
              (constraints.maxWidth - (AppSpacing.pageGutter * 2)).clamp(
                0.0,
                double.infinity,
              );
          final minContentWidth =
              (roots.length * HomeDesign.departmentSquareSize) +
              ((roots.length - 1) * 3.0);
          final needsScroll = minContentWidth > availableWidth;

          final row = ConstrainedBox(
            constraints: BoxConstraints(minWidth: availableWidth),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < roots.length; i++) ...[
                  if (needsScroll && i > 0)
                    const SizedBox(width: HomeDesign.departmentGridGap),
                  _tile(context, roots[i]),
                ],
              ],
            ),
          );

          if (!needsScroll) {
            return Padding(padding: AppSpacing.pageHorizontal, child: row);
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: AppSpacing.pageHorizontal,
            child: row,
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, CatalogCategory category) {
    final isSkeleton = AppSkeleton.isActive(context);
    final label = category.localizedName;
    final labelStyle = TextStyle(
      fontSize: HomeDesign.departmentLabelSize,
      fontWeight: FontWeight.w700,
      height: 1.2,
      color: AppColors.text,
    );
    final labelWidget = isSkeleton
        ? Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.clip,
            textAlign: TextAlign.center,
            style: labelStyle,
          )
        : label.contains(' ')
        ? Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: labelStyle,
          )
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, style: labelStyle),
          );

    return SizedBox(
      width: HomeDesign.departmentSquareSize,
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(
            HomeDesign.departmentCornerRadius,
          ),
          onTap: () => onSelected(category),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              isSkeleton
                  ? Bone.square(
                      size: HomeDesign.departmentSquareSize,
                      borderRadius: BorderRadius.circular(
                        HomeDesign.departmentCornerRadius,
                      ),
                    )
                  : Container(
                      width: HomeDesign.departmentSquareSize,
                      height: HomeDesign.departmentSquareSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          HomeDesign.departmentCornerRadius,
                        ),
                        color: AppColors.surfaceAlt,
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Center(
                        child: SizedBox(
                          width: HomeDesign.departmentIconSize,
                          height: HomeDesign.departmentIconSize,
                          child: CustomPaint(
                            painter: _DepartmentIcon(
                              category.iconKey ?? '',
                              AppColors.primary,
                              AppColors.surfaceAlt,
                            ),
                          ),
                        ),
                      ),
                    ),
              const SizedBox(height: AppSpacing.xs),
              labelWidget,
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean flat vector artwork in [fill] without outer white borders.
class _DepartmentIcon extends CustomPainter {
  _DepartmentIcon(this.kind, this.fill, this.cutout);
  final String kind;
  final Color fill, cutout;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);

    final fillPaint = Paint()..color = fill;
    final fillStroke = Paint()
      ..color = fill
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final detailStroke = Paint()
      ..color = cutout.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    void shape(Path path) => canvas.drawPath(path, fillPaint);

    void box(Rect rect, double radius) => canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      fillPaint,
    );

    switch (kind) {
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
          Paint()..color = cutout.withValues(alpha: 0.9),
        );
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
            const Radius.circular(7),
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
          Paint()..color = cutout.withValues(alpha: 0.9),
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
          Paint()..color = cutout.withValues(alpha: 0.9),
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
      old.kind != kind || old.fill != fill || old.cutout != cutout;
}
