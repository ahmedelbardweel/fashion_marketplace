import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import '../widgets/app_skeleton.dart';
import 'banner_studio_models.dart';

/// Pixel-accurate renderer for [BannerStudioScene] shared 1:1 between the
/// Photoshop Banner Studio Editor and every Customer/Shop/Admin banner slot.
class BannerStudioCanvasRenderer extends StatelessWidget {
  const BannerStudioCanvasRenderer({
    super.key,
    required this.scene,
    this.extraTopPadding = 0,
    this.borderRadius = BorderRadius.zero,
  });

  final BannerStudioScene scene;
  final double extraTopPadding;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1) Full-bleed Background Layer (extends under transparent AppBar)
          Positioned.fill(
            child: BannerStudioBackgroundView(background: scene.background),
          ),

          // 2) Normalized Layer Stage (aligned cleanly below Hero AppBar)
          Positioned.fill(
            top: extraTopPadding,
            bottom: extraTopPadding > 0 ? 14 : 0,
            child: ClipRect(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stageW = constraints.maxWidth;
                  final stageH = constraints.maxHeight;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final layer in scene.layers)
                        if (layer.visible)
                          Positioned(
                            left: layer.x * stageW,
                            top: layer.y * stageH,
                            child: FractionalTranslation(
                              translation: const Offset(-0.5, -0.5),
                              child: BannerStudioLayerWidget(
                                layer: layer,
                                stageWidth: stageW,
                                stageHeight: stageH,
                              ),
                            ),
                          ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders the Photoshop background: solid, angled gradient, or graded/blurred
/// photo with directional/radial scrim.
class BannerStudioBackgroundView extends StatelessWidget {
  const BannerStudioBackgroundView({super.key, required this.background});

  final BannerStudioBackground background;

  @override
  Widget build(BuildContext context) {
    final bg = background;
    final angleRad = bg.gradientAngleDeg * math.pi / 180.0;
    final dx = math.cos(angleRad);
    final dy = math.sin(angleRad);

    Widget base;
    if (bg.hasImage) {
      Widget img = Transform.scale(
        scale: bg.imageScale,
        child: AppNetworkImage(
          bg.imagePath!,
          fit: BoxFit.cover,
          alignment: Alignment(bg.imageOffsetX, bg.imageOffsetY),
          errorBuilder: (_, _, _) => DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(-dx, -dy),
                end: Alignment(dx, dy),
                colors: [
                  studioHexToColor(
                    bg.gradientStartHex,
                    fallback: AppPalette.ink,
                  ),
                  studioHexToColor(
                    bg.gradientEndHex,
                    fallback: const Color(0xFF2B2F3A),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final needsMatrix =
          bg.filter != BannerPhotoFilter.none ||
          bg.brightness.abs() > 0.005 ||
          (bg.contrast - 1.0).abs() > 0.005;
      if (needsMatrix) {
        img = ColorFiltered(
          colorFilter: ColorFilter.matrix(
            bg.filter.buildMatrix(
              brightness: bg.brightness,
              contrast: bg.contrast,
            ),
          ),
          child: img,
        );
      }

      if (bg.blur > 0.15) {
        img = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: bg.blur,
            sigmaY: bg.blur,
            tileMode: TileMode.clamp,
          ),
          child: img,
        );
      }
      base = img;
    } else if (bg.kind == BannerBgKind.solid) {
      base = ColoredBox(
        color: studioHexToColor(bg.colorHex, fallback: AppPalette.ink),
      );
    } else {
      base = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-dx, -dy),
            end: Alignment(dx, dy),
            colors: [
              studioHexToColor(bg.gradientStartHex, fallback: AppPalette.ink),
              studioHexToColor(
                bg.gradientEndHex,
                fallback: const Color(0xFF2B2F3A),
              ),
            ],
          ),
        ),
      );
    }

    final scrimColor = studioHexToColor(
      bg.scrimColorHex,
      fallback: Colors.black,
    );
    final hasScrim =
        bg.scrimDirection != BannerScrimDirection.none &&
        bg.scrimOpacity > 0.01;

    return Stack(
      fit: StackFit.expand,
      children: [
        base,
        if (hasScrim)
          _buildScrim(scrimColor, bg.scrimOpacity, bg.scrimDirection),
      ],
    );
  }

  Widget _buildScrim(Color color, double alpha, BannerScrimDirection dir) {
    final strong = color.withValues(alpha: alpha.clamp(0.0, 0.9));
    final soft = color.withValues(alpha: (alpha * 0.22).clamp(0.0, 0.5));
    final clear = color.withValues(alpha: 0.0);

    return switch (dir) {
      BannerScrimDirection.none => const SizedBox.shrink(),
      BannerScrimDirection.bottom => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [clear, soft, strong],
            stops: const [0.0, 0.45, 1.0],
          ),
        ),
      ),
      BannerScrimDirection.top => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [clear, soft, strong],
            stops: const [0.0, 0.45, 1.0],
          ),
        ),
      ),
      BannerScrimDirection.start => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [strong, soft, clear],
            stops: const [0.0, 0.58, 1.0],
          ),
        ),
      ),
      BannerScrimDirection.vignette => DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 0.92,
            colors: [clear, soft, strong],
            stops: const [0.25, 0.70, 1.0],
          ),
        ),
      ),
    };
  }
}

/// Renders a single [BannerCanvasLayer] with rotation, scale, flip, opacity,
/// shadow, typography, shape, badge, CTA, or product cutout image.
class BannerStudioLayerWidget extends StatelessWidget {
  const BannerStudioLayerWidget({
    super.key,
    required this.layer,
    required this.stageWidth,
    required this.stageHeight,
  });

  final BannerCanvasLayer layer;
  final double stageWidth;
  final double stageHeight;

  @override
  Widget build(BuildContext context) {
    Widget child = switch (layer.type) {
      BannerLayerType.text => _buildTextLayer(),
      BannerLayerType.badge => _buildBadgeLayer(),
      BannerLayerType.cta => _buildCtaLayer(),
      BannerLayerType.image => _buildImageLayer(),
      BannerLayerType.shape => _buildShapeLayer(),
    };

    if (layer.flipX) {
      child = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
        child: child,
      );
    }

    if (layer.rotationDeg.abs() > 0.05) {
      child = Transform.rotate(
        angle: layer.rotationDeg * math.pi / 180.0,
        child: child,
      );
    }

    if ((layer.scale - 1.0).abs() > 0.005) {
      child = Transform.scale(scale: layer.scale, child: child);
    }

    if (layer.opacity < 0.995) {
      child = Opacity(opacity: layer.opacity.clamp(0.05, 1.0), child: child);
    }

    return child;
  }

  Widget _buildTextLayer() {
    final fg = studioHexToColor(layer.colorHex, fallback: Colors.white);
    final hasBg = layer.bgColorHex != null && layer.bgColorHex!.isNotEmpty;
    final hasBorder =
        layer.borderColorHex != null &&
        layer.borderColorHex!.isNotEmpty &&
        layer.strokeWidth > 0;
    final maxW = (stageWidth * layer.widthFactor).clamp(
      48.0,
      stageWidth * 0.96,
    );

    Widget textWidget = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxW),
      child: Text(
        layer.text.isEmpty ? 'نص'.tr : layer.text,
        textAlign: layer.textAlign.textAlign,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: layer.fontSize,
          fontWeight: layer.resolvedFontWeight,
          letterSpacing: layer.letterSpacing,
          color: fg,
          height: 1.18,
          shadows: layer.hasShadow
              ? [
                  Shadow(
                    color: Colors.black.withValues(alpha: 0.55),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
      ),
    );

    if (hasBg || hasBorder) {
      textWidget = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: hasBg
              ? studioHexToColor(
                  layer.bgColorHex,
                ).withValues(alpha: layer.bgOpacity)
              : null,
          borderRadius: BorderRadius.circular(layer.borderRadius),
          border: hasBorder
              ? Border.all(
                  color: studioHexToColor(layer.borderColorHex),
                  width: layer.strokeWidth,
                )
              : null,
        ),
        child: textWidget,
      );
    }
    return textWidget;
  }

  Widget _buildBadgeLayer() {
    final fg = studioHexToColor(layer.colorHex, fallback: Colors.white);
    final bg = studioHexToColor(
      layer.bgColorHex ?? '#FFFFFF',
      fallback: Colors.white,
    ).withValues(alpha: layer.bgOpacity);
    final hasBorder =
        layer.borderColorHex != null &&
        layer.borderColorHex!.isNotEmpty &&
        layer.strokeWidth > 0;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: (layer.fontSize * 0.9).clamp(10.0, 20.0),
        vertical: (layer.fontSize * 0.36).clamp(4.0, 10.0),
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(layer.borderRadius),
        border: hasBorder
            ? Border.all(
                color: studioHexToColor(layer.borderColorHex),
                width: layer.strokeWidth,
              )
            : null,
        boxShadow: layer.hasShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.32),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Text(
        layer.text.isEmpty ? 'عرض خاص'.tr : layer.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: layer.fontSize,
          fontWeight: layer.resolvedFontWeight,
          letterSpacing: layer.letterSpacing,
          color: fg,
          height: 1.15,
        ),
      ),
    );
  }

  Widget _buildCtaLayer() {
    final fg = studioHexToColor(layer.colorHex, fallback: AppPalette.ink);
    final bg = studioHexToColor(
      layer.bgColorHex ?? '#FFFFFF',
      fallback: Colors.white,
    ).withValues(alpha: layer.bgOpacity);
    final hasBorder =
        layer.borderColorHex != null &&
        layer.borderColorHex!.isNotEmpty &&
        layer.strokeWidth > 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(layer.borderRadius),
        border: hasBorder
            ? Border.all(
                color: studioHexToColor(layer.borderColorHex),
                width: layer.strokeWidth,
              )
            : null,
        boxShadow: layer.hasShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            layer.text.isEmpty ? 'تسوق الآن'.tr : layer.text,
            style: TextStyle(
              fontSize: layer.fontSize.clamp(10.0, 20.0),
              fontWeight: layer.resolvedFontWeight,
              letterSpacing: layer.letterSpacing,
              color: fg,
            ),
          ),
          if (layer.showArrow) ...[
            const SizedBox(width: 5),
            Icon(
              AppIcons.arrowForward,
              size: (layer.fontSize + 2).clamp(12.0, 20.0),
              color: fg,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildImageLayer() {
    final w = (stageWidth * layer.widthFactor).clamp(32.0, stageWidth * 0.95);
    final h = (stageHeight * layer.heightFactor).clamp(
      32.0,
      stageHeight * 0.95,
    );
    final hasUrl = layer.imageUrl != null && layer.imageUrl!.trim().isNotEmpty;
    final hasBorder =
        layer.borderColorHex != null &&
        layer.borderColorHex!.isNotEmpty &&
        layer.strokeWidth > 0;

    Widget box = Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(layer.borderRadius),
        border: hasBorder
            ? Border.all(
                color: studioHexToColor(layer.borderColorHex),
                width: layer.strokeWidth,
              )
            : null,
        boxShadow: layer.hasShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.38),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: hasUrl
          ? AppNetworkImage(
              layer.imageUrl!,
              fit: layer.borderRadius > 2 ? BoxFit.cover : BoxFit.contain,
              errorBuilder: (_, _, _) => Container(
                color: AppColors.surfaceAlt,
                alignment: Alignment.center,
                child: Icon(AppIcons.banners, color: AppColors.textMuted),
              ),
            )
          : Container(
              color: Colors.white.withValues(alpha: 0.12),
              alignment: Alignment.center,
              child: const Icon(
                AppIcons.camera,
                size: 26,
                color: Colors.white70,
              ),
            ),
    );
    return box;
  }

  Widget _buildShapeLayer() {
    final w = (stageWidth * layer.widthFactor).clamp(18.0, stageWidth * 1.4);
    final h = (stageHeight * layer.heightFactor).clamp(12.0, stageHeight * 1.4);
    final color = studioHexToColor(layer.colorHex, fallback: Colors.white);
    final borderColor = layer.borderColorHex != null
        ? studioHexToColor(layer.borderColorHex)
        : color;

    return switch (layer.shapeKind) {
      BannerShapeKind.circle => Container(
        width: math.min(w, h),
        height: math.min(w, h),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: layer.strokeWidth > 0
              ? Border.all(color: borderColor, width: layer.strokeWidth)
              : null,
        ),
      ),
      BannerShapeKind.glowOrb => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: 0.9),
              color.withValues(alpha: 0.35),
              color.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.45, 1.0],
          ),
        ),
      ),
      BannerShapeKind.frame => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(layer.borderRadius),
          border: Border.all(
            color: color,
            width: layer.strokeWidth > 0 ? layer.strokeWidth : 1.5,
          ),
        ),
      ),
      BannerShapeKind.pill => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
      BannerShapeKind.diagonalStripe ||
      BannerShapeKind.roundedRect => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(layer.borderRadius),
          border: layer.strokeWidth > 0
              ? Border.all(color: borderColor, width: layer.strokeWidth)
              : null,
        ),
      ),
    };
  }
}

/// Interactive Photoshop-grade direct manipulation canvas with tap selection,
/// 1-finger drag + magnetic center snap guides, 2-finger pinch-scale & rotate,
/// selection frame handles, and optional Home AppBar safe-area guide.
class InteractiveBannerStudioCanvas extends StatefulWidget {
  const InteractiveBannerStudioCanvas({
    super.key,
    required this.scene,
    required this.selectedLayerId,
    required this.showSafeAreaGuide,
    required this.onSelectLayer,
    required this.onLayerGestureStart,
    required this.onLayerTransform,
    required this.onLayerGestureEnd,
    this.onDoubleTapLayer,
  });

  final BannerStudioScene scene;
  final String? selectedLayerId;
  final bool showSafeAreaGuide;
  final ValueChanged<String?> onSelectLayer;
  final VoidCallback onLayerGestureStart;
  final void Function(String layerId, BannerCanvasLayer updated)
  onLayerTransform;
  final VoidCallback onLayerGestureEnd;
  final ValueChanged<BannerCanvasLayer>? onDoubleTapLayer;

  @override
  State<InteractiveBannerStudioCanvas> createState() =>
      _InteractiveBannerStudioCanvasState();
}

class _InteractiveBannerStudioCanvasState
    extends State<InteractiveBannerStudioCanvas> {
  static const double _snapThresholdX = 0.020;
  static const double _snapThresholdY = 0.032;

  bool _snappedX = false;
  bool _snappedY = false;
  final _guides = <String>{};

  void _guide(String key, bool aligned) {
    if (!aligned) {
      _guides.remove(key);
      return;
    }
    if (_guides.add(key)) AppHaptics.selection();
  }

  // Gesture baseline for 1-finger drag + 2-finger pinch/rotate
  BannerCanvasLayer? _gestureStartLayer;
  Offset? _gestureStartFocal;
  bool _gestureDidMove = false;

  void _handleScaleStart(BannerCanvasLayer layer, ScaleStartDetails details) {
    if (widget.selectedLayerId != layer.id) {
      widget.onSelectLayer(layer.id);
    }
    if (layer.locked) return;
    _guides.clear();
    AppHaptics.medium();
    _gestureStartLayer = layer;
    _gestureStartFocal = details.focalPoint;
    _gestureDidMove = false;
    widget.onLayerGestureStart();
  }

  void _handleScaleUpdate(
    BannerCanvasLayer currentLayer,
    ScaleUpdateDetails details,
    double stageW,
    double stageH,
  ) {
    final start = _gestureStartLayer;
    final startFocal = _gestureStartFocal;
    if (start == null || startFocal == null || currentLayer.locked) return;

    final delta = details.focalPoint - startFocal;
    var nextX = (start.x + delta.dx / stageW).clamp(0.04, 0.96);
    var nextY = (start.y + delta.dy / stageH).clamp(0.05, 0.95);

    var snapX = false;
    var snapY = false;
    if ((nextX - 0.5).abs() < _snapThresholdX) {
      nextX = 0.5;
      snapX = true;
    }
    if ((nextY - 0.5).abs() < _snapThresholdY) {
      nextY = 0.5;
      snapY = true;
    }
    if ((snapX && !_snappedX) || (snapY && !_snappedY)) {
      AppHaptics.selection();
    }
    if (snapX != _snappedX || snapY != _snappedY) {
      setState(() {
        _snappedX = snapX;
        _snappedY = snapY;
      });
    }

    var nextScale = start.scale;
    var nextRotation = start.rotationDeg;
    if (details.pointerCount >= 2) {
      nextScale = (start.scale * details.scale).clamp(0.4, 2.4);
      final deltaDeg = details.rotation * 180.0 / math.pi;
      nextRotation = (start.rotationDeg + deltaDeg).clamp(-180.0, 180.0);
      final angle = (nextRotation / 90).round() * 90.0;
      final aligned = (nextRotation - angle).abs() < 3.5;
      if (aligned) nextRotation = angle;
      _guide('angle', aligned);
    }

    _guide('edgeX', nextX == 0.04 || nextX == 0.96);
    _guide('edgeY', nextY == 0.05 || nextY == 0.95);
    for (final layer in widget.scene.layers) {
      if (layer.id == start.id) continue;
      _guide('x:${layer.id}', (nextX - layer.x).abs() < .008);
      _guide('y:${layer.id}', (nextY - layer.y).abs() < .008);
    }
    _gestureDidMove = true;
    widget.onLayerTransform(
      start.id,
      currentLayer.copyWith(
        x: nextX,
        y: nextY,
        scale: nextScale,
        rotationDeg: nextRotation,
      ),
    );
  }

  void _handleScaleEnd() {
    if (_snappedX || _snappedY) {
      setState(() {
        _snappedX = false;
        _snappedY = false;
      });
    }
    if (_gestureDidMove) {
      AppHaptics.selection();
      widget.onLayerGestureEnd();
    }
    _gestureStartLayer = null;
    _gestureStartFocal = null;
    _gestureDidMove = false;
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: SizedBox(
        height: HomeDesign.bannerHeight,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stageW = constraints.maxWidth;
            final stageH = constraints.maxHeight;

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (widget.selectedLayerId != null) {
                  widget.onSelectLayer(null);
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 1) Background
                  Positioned.fill(
                    child: BannerStudioBackgroundView(
                      background: widget.scene.background,
                    ),
                  ),

                  // 2) Optional subtle grid/safe-area preview
                  if (widget.showSafeAreaGuide)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: _StudioGridGuidePainter()),
                      ),
                    ),

                  // 3) Interactive Layers in Z-order
                  for (final layer in widget.scene.layers)
                    if (layer.visible)
                      Positioned(
                        left: layer.x * stageW,
                        top: layer.y * stageH,
                        child: FractionalTranslation(
                          translation: const Offset(-0.5, -0.5),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: () {
                              AppHaptics.selection();
                              widget.onSelectLayer(layer.id);
                            },
                            onDoubleTap: () {
                              widget.onSelectLayer(layer.id);
                              widget.onDoubleTapLayer?.call(layer);
                            },
                            onScaleStart: (d) => _handleScaleStart(layer, d),
                            onScaleUpdate: (d) =>
                                _handleScaleUpdate(layer, d, stageW, stageH),
                            onScaleEnd: (_) => _handleScaleEnd(),
                            child: _SelectableLayerFrame(
                              selected: widget.selectedLayerId == layer.id,
                              locked: layer.locked,
                              child: BannerStudioLayerWidget(
                                layer: layer,
                                stageWidth: stageW,
                                stageHeight: stageH,
                              ),
                            ),
                          ),
                        ),
                      ),

                  // 4) Magnetic Smart Snap Guidelines (Photoshop cyan/white hairlines)
                  if (_snappedX)
                    Positioned(
                      left: stageW / 2 - 0.5,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: Container(
                          width: 1,
                          color: const Color(0xFF38BDF8),
                        ),
                      ),
                    ),
                  if (_snappedY)
                    Positioned(
                      top: stageH / 2 - 0.5,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Container(
                          height: 1,
                          color: const Color(0xFF38BDF8),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SelectableLayerFrame extends StatelessWidget {
  const _SelectableLayerFrame({
    required this.selected,
    required this.locked,
    required this.child,
  });

  final bool selected;
  final bool locked;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!selected) return child;
    final frameColor = locked ? AppColors.warning : const Color(0xFF38BDF8);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            border: Border.all(color: frameColor, width: 1.3),
            borderRadius: BorderRadius.circular(0),
          ),
          child: child,
        ),
        // 4 Photoshop corner anchor nodes
        Positioned(
          top: -3.5,
          left: -3.5,
          child: _CornerAnchor(color: frameColor),
        ),
        Positioned(
          top: -3.5,
          right: -3.5,
          child: _CornerAnchor(color: frameColor),
        ),
        Positioned(
          bottom: -3.5,
          left: -3.5,
          child: _CornerAnchor(color: frameColor),
        ),
        Positioned(
          bottom: -3.5,
          right: -3.5,
          child: _CornerAnchor(color: frameColor),
        ),
        if (locked)
          Positioned(
            top: -10,
            right: -10,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: AppColors.warning,
                shape: BoxShape.circle,
              ),
              child: const Icon(AppIcons.lock, size: 10, color: Colors.black),
            ),
          ),
      ],
    );
  }
}

class _CornerAnchor extends StatelessWidget {
  const _CornerAnchor({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
    );
  }
}

class _StudioGridGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..strokeWidth = 0.7;

    // Rule of thirds lines
    for (final f in const [1 / 3, 2 / 3]) {
      canvas.drawLine(
        Offset(size.width * f, 0),
        Offset(size.width * f, size.height),
        gridPaint,
      );
      canvas.drawLine(
        Offset(0, size.height * f),
        Offset(size.width, size.height * f),
        gridPaint,
      );
    }

    // Center crosshair
    final centerPaint = Paint()
      ..color = const Color(0x6638BDF8)
      ..strokeWidth = 0.8;
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      centerPaint,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      centerPaint,
    );

    // Safe margin frame
    final safePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(14, 12, size.width - 14, size.height - 12),
        const Radius.circular(0),
      ),
      safePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
