import 'dart:math' as math;

import 'package:flutter/material.dart';

enum CurvedBarEdge { top, bottom }

/// Wraps an AppBar or BottomNavigationBar with rounded corners on [edge] and
/// paints a single continuous subtle gray border that curves cleanly around
/// both corners (with no vertical borders on the screen sides).
class CurvedBarSurface extends StatelessWidget {
  const CurvedBarSurface({
    super.key,
    required this.edge,
    required this.radius,
    required this.backgroundColor,
    required this.borderColor,
    required this.child,
    this.showBorder = true,
  });

  final CurvedBarEdge edge;
  final double radius;
  final Color backgroundColor;
  final Color borderColor;
  final bool showBorder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final effectiveRadius = showBorder ? radius : 0.0;
    final borderRadius = edge == CurvedBarEdge.top
        ? BorderRadius.vertical(top: Radius.circular(effectiveRadius))
        : BorderRadius.vertical(bottom: Radius.circular(effectiveRadius));

    return ClipRRect(
      borderRadius: borderRadius,
      child: CustomPaint(
        foregroundPainter: showBorder
            ? _CurvedEdgeBorderPainter(
                edge: edge,
                radius: effectiveRadius,
                color: borderColor,
              )
            : null,
        child: Material(
          color: backgroundColor,
          elevation: 0,
          child: child,
        ),
      ),
    );
  }
}

class _CurvedEdgeBorderPainter extends CustomPainter {
  const _CurvedEdgeBorderPainter({
    required this.edge,
    required this.radius,
    required this.color,
  });

  final CurvedBarEdge edge;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    const stroke = 1.0;
    const inset = stroke / 2;
    final r = radius.clamp(0.0, math.min(size.width / 2, size.height)).toDouble();
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..isAntiAlias = true;

    final path = Path();
    if (edge == CurvedBarEdge.bottom) {
      final bottom = size.height - inset;
      final right = size.width - inset;
      if (r <= 0) {
        path
          ..moveTo(0, bottom)
          ..lineTo(size.width, bottom);
      } else {
        path
          ..moveTo(inset, size.height - r)
          ..arcTo(
            Rect.fromLTWH(inset, size.height - (2 * r) + inset, (2 * r) - stroke, (2 * r) - stroke),
            math.pi,
            -math.pi / 2,
            false,
          )
          ..lineTo(size.width - r, bottom)
          ..arcTo(
            Rect.fromLTWH(right - (2 * r) + stroke, size.height - (2 * r) + inset, (2 * r) - stroke, (2 * r) - stroke),
            math.pi / 2,
            -math.pi / 2,
            false,
          );
      }
    } else {
      final right = size.width - inset;
      if (r <= 0) {
        path
          ..moveTo(0, inset)
          ..lineTo(size.width, inset);
      } else {
        path
          ..moveTo(inset, r)
          ..arcTo(
            Rect.fromLTWH(inset, inset, (2 * r) - stroke, (2 * r) - stroke),
            math.pi,
            math.pi / 2,
            false,
          )
          ..lineTo(size.width - r, inset)
          ..arcTo(
            Rect.fromLTWH(right - (2 * r) + stroke, inset, (2 * r) - stroke, (2 * r) - stroke),
            -math.pi / 2,
            math.pi / 2,
            false,
          );
      }
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CurvedEdgeBorderPainter oldDelegate) =>
      oldDelegate.edge != edge ||
      oldDelegate.radius != radius ||
      oldDelegate.color != color;
}
