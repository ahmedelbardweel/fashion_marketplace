import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import 'banner_style_config.dart';

/// Curated editorial & fashion color swatches for the Banner Studio.
const List<String> kStudioColorSwatches = [
  '#FFFFFF',
  '#F5F0E8',
  '#FDE68A',
  '#F59E0B',
  '#EF4444',
  '#EC4899',
  '#8B5CF6',
  '#2563EB',
  '#06B6D4',
  '#10B981',
  '#3F5B40',
  '#9E7B56',
  '#6B7280',
  '#27272A',
  '#111318',
  '#000000',
];

Color studioHexToColor(String? hex, {Color fallback = Colors.white}) {
  if (hex == null || hex.trim().isEmpty) return fallback;
  var clean = hex.trim().replaceFirst('#', '').toUpperCase();
  if (clean.length == 6) clean = 'FF$clean';
  if (clean.length != 8) return fallback;
  final value = int.tryParse(clean, radix: 16);
  if (value == null) return fallback;
  return Color(value);
}

String studioColorToHex(Color c, {bool includeAlpha = false}) {
  final a = (c.a * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final r = (c.r * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final g = (c.g * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final b = (c.b * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return includeAlpha
      ? '#${a.toUpperCase()}${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}'
      : '#${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
}

enum BannerBgKind {
  gradient('gradient', 'تدرج لوني'),
  solid('solid', 'لون موحد'),
  image('image', 'صورة خلفية');

  const BannerBgKind(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerBgKind fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerBgKind.gradient;
  }
}

enum BannerPhotoFilter {
  none('none', 'أصلي'),
  noir('noir', 'أبيض وأسود'),
  warm('warm', 'دافئ'),
  cool('cool', 'بارد'),
  cinematic('cinematic', 'سينمائي'),
  vivid('vivid', 'حيوي'),
  golden('golden', 'ذهبي'),
  matte('matte', 'مطفي');

  const BannerPhotoFilter(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerPhotoFilter fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerPhotoFilter.none;
  }

  /// 4x5 color transformation matrix for real-time Photoshop-style grading.
  List<double> baseMatrix() => switch (this) {
    BannerPhotoFilter.none => const [
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ],
    BannerPhotoFilter.noir => const [
      0.33, 0.59, 0.11, 0, -8,
      0.33, 0.59, 0.11, 0, -8,
      0.33, 0.59, 0.11, 0, -8,
      0, 0, 0, 1, 0,
    ],
    BannerPhotoFilter.warm => const [
      1.12, 0.04, 0.0, 0, 8,
      0.0, 1.03, 0.0, 0, 2,
      0.0, 0.0, 0.88, 0, -6,
      0, 0, 0, 1, 0,
    ],
    BannerPhotoFilter.cool => const [
      0.90, 0.0, 0.04, 0, -6,
      0.0, 1.0, 0.04, 0, 0,
      0.0, 0.04, 1.14, 0, 10,
      0, 0, 0, 1, 0,
    ],
    BannerPhotoFilter.cinematic => const [
      1.15, -0.04, -0.02, 0, -10,
      -0.02, 1.08, -0.02, 0, -8,
      0.02, 0.04, 1.12, 0, -2,
      0, 0, 0, 1, 0,
    ],
    BannerPhotoFilter.vivid => const [
      1.24, -0.10, -0.08, 0, 0,
      -0.08, 1.24, -0.10, 0, 0,
      -0.10, -0.08, 1.24, 0, 0,
      0, 0, 0, 1, 0,
    ],
    BannerPhotoFilter.golden => const [
      1.16, 0.08, 0.0, 0, 12,
      0.02, 1.06, 0.0, 0, 4,
      0.0, 0.0, 0.80, 0, -10,
      0, 0, 0, 1, 0,
    ],
    BannerPhotoFilter.matte => const [
      0.92, 0.04, 0.04, 0, 14,
      0.04, 0.92, 0.04, 0, 14,
      0.04, 0.04, 0.90, 0, 16,
      0, 0, 0, 1, 0,
    ],
  };

  /// Combines the preset LUT with brightness (`-0.35..0.35`) and contrast (`0.7..1.4`).
  List<double> buildMatrix({
    double brightness = 0.0,
    double contrast = 1.0,
  }) {
    final m = List<double>.from(baseMatrix());
    final c = contrast.clamp(0.65, 1.45);
    final bOffset = brightness.clamp(-0.4, 0.4) * 255.0;
    final cOffset = 128.0 * (1.0 - c);
    for (var row = 0; row < 3; row++) {
      final base = row * 5;
      m[base] *= c;
      m[base + 1] *= c;
      m[base + 2] *= c;
      m[base + 4] = m[base + 4] * c + cOffset + bOffset;
    }
    return m;
  }
}

enum BannerScrimDirection {
  none('none', 'بدون'),
  bottom('bottom', 'من الأسفل'),
  top('top', 'من الأعلى'),
  start('start', 'جانبي'),
  vignette('vignette', 'إطار دائري');

  const BannerScrimDirection(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerScrimDirection fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerScrimDirection.start;
  }
}

enum BannerLayerType {
  text('text', 'نص'),
  badge('badge', 'ملصق'),
  cta('cta', 'زر إجراء'),
  image('image', 'صورة'),
  shape('shape', 'شكل');

  const BannerLayerType(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerLayerType fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerLayerType.text;
  }
}

enum BannerShapeKind {
  circle('circle', 'دائرة'),
  roundedRect('rounded_rect', 'مربع ناعم'),
  pill('pill', 'شريط'),
  glowOrb('glow_orb', 'هالة ضوئية'),
  frame('frame', 'إطار هندسي'),
  diagonalStripe('diagonal_stripe', 'شريط مائل');

  const BannerShapeKind(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static BannerShapeKind fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerShapeKind.circle;
  }
}

enum BannerLayerAlign {
  start('start', 'بداية'),
  center('center', 'وسط'),
  end('end', 'نهاية');

  const BannerLayerAlign(this.key, this.labelAr);
  final String key;
  final String labelAr;

  TextAlign get textAlign => switch (this) {
    BannerLayerAlign.start => TextAlign.start,
    BannerLayerAlign.center => TextAlign.center,
    BannerLayerAlign.end => TextAlign.end,
  };

  static BannerLayerAlign fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == clean) return v;
    }
    return BannerLayerAlign.start;
  }
}

/// Complete Photoshop-style background configuration for a Studio banner.
class BannerStudioBackground {
  const BannerStudioBackground({
    this.kind = BannerBgKind.gradient,
    this.colorHex = '#111318',
    this.gradientStartHex = '#111318',
    this.gradientEndHex = '#2B2F3A',
    this.gradientAngleDeg = 135.0,
    this.imagePath,
    this.imageScale = 1.0,
    this.imageOffsetX = 0.0,
    this.imageOffsetY = 0.0,
    this.filter = BannerPhotoFilter.none,
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.blur = 0.0,
    this.scrimDirection = BannerScrimDirection.start,
    this.scrimOpacity = 0.52,
    this.scrimColorHex = '#000000',
  });

  final BannerBgKind kind;
  final String colorHex;
  final String gradientStartHex;
  final String gradientEndHex;
  final double gradientAngleDeg;
  final String? imagePath;
  final double imageScale;
  final double imageOffsetX;
  final double imageOffsetY;
  final BannerPhotoFilter filter;
  final double brightness;
  final double contrast;
  final double blur;
  final BannerScrimDirection scrimDirection;
  final double scrimOpacity;
  final String scrimColorHex;

  bool get hasImage =>
      kind == BannerBgKind.image &&
      imagePath != null &&
      imagePath!.trim().isNotEmpty;

  factory BannerStudioBackground.fromMap(dynamic raw) {
    if (raw is! Map) return const BannerStudioBackground();
    final m = Map<String, dynamic>.from(raw);
    double numVal(String k, double fallback) {
      final v = m[k];
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? fallback;
    }

    final rawImg = (m['image_path'] as String?)?.trim();
    return BannerStudioBackground(
      kind: BannerBgKind.fromKey(m['kind'] as String?),
      colorHex: (m['color'] as String?) ?? '#111318',
      gradientStartHex: (m['grad_start'] as String?) ?? '#111318',
      gradientEndHex: (m['grad_end'] as String?) ?? '#2B2F3A',
      gradientAngleDeg: numVal('grad_angle', 135.0),
      imagePath: (rawImg == null || rawImg.isEmpty) ? null : rawImg,
      imageScale: numVal('img_scale', 1.0).clamp(1.0, 2.5),
      imageOffsetX: numVal('img_ox', 0.0).clamp(-1.0, 1.0),
      imageOffsetY: numVal('img_oy', 0.0).clamp(-1.0, 1.0),
      filter: BannerPhotoFilter.fromKey(m['filter'] as String?),
      brightness: numVal('brightness', 0.0).clamp(-0.35, 0.35),
      contrast: numVal('contrast', 1.0).clamp(0.7, 1.4),
      blur: numVal('blur', 0.0).clamp(0.0, 12.0),
      scrimDirection: BannerScrimDirection.fromKey(m['scrim_dir'] as String?),
      scrimOpacity: numVal('scrim_alpha', 0.52).clamp(0.0, 0.88),
      scrimColorHex: (m['scrim_color'] as String?) ?? '#000000',
    );
  }

  Map<String, dynamic> toMap() => {
    'kind': kind.key,
    'color': colorHex,
    'grad_start': gradientStartHex,
    'grad_end': gradientEndHex,
    'grad_angle': gradientAngleDeg,
    if (imagePath != null && imagePath!.trim().isNotEmpty)
      'image_path': imagePath!.trim(),
    'img_scale': double.parse(imageScale.toStringAsFixed(2)),
    'img_ox': double.parse(imageOffsetX.toStringAsFixed(3)),
    'img_oy': double.parse(imageOffsetY.toStringAsFixed(3)),
    'filter': filter.key,
    'brightness': double.parse(brightness.toStringAsFixed(2)),
    'contrast': double.parse(contrast.toStringAsFixed(2)),
    'blur': double.parse(blur.toStringAsFixed(1)),
    'scrim_dir': scrimDirection.key,
    'scrim_alpha': double.parse(scrimOpacity.toStringAsFixed(2)),
    'scrim_color': scrimColorHex,
  };

  BannerStudioBackground copyWith({
    BannerBgKind? kind,
    String? colorHex,
    String? gradientStartHex,
    String? gradientEndHex,
    double? gradientAngleDeg,
    String? imagePath,
    bool clearImagePath = false,
    double? imageScale,
    double? imageOffsetX,
    double? imageOffsetY,
    BannerPhotoFilter? filter,
    double? brightness,
    double? contrast,
    double? blur,
    BannerScrimDirection? scrimDirection,
    double? scrimOpacity,
    String? scrimColorHex,
  }) {
    return BannerStudioBackground(
      kind: kind ?? this.kind,
      colorHex: colorHex ?? this.colorHex,
      gradientStartHex: gradientStartHex ?? this.gradientStartHex,
      gradientEndHex: gradientEndHex ?? this.gradientEndHex,
      gradientAngleDeg: gradientAngleDeg ?? this.gradientAngleDeg,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      imageScale: imageScale ?? this.imageScale,
      imageOffsetX: imageOffsetX ?? this.imageOffsetX,
      imageOffsetY: imageOffsetY ?? this.imageOffsetY,
      filter: filter ?? this.filter,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      blur: blur ?? this.blur,
      scrimDirection: scrimDirection ?? this.scrimDirection,
      scrimOpacity: scrimOpacity ?? this.scrimOpacity,
      scrimColorHex: scrimColorHex ?? this.scrimColorHex,
    );
  }
}

/// Single editable, draggable, scalable, rotatable Photoshop layer.
class BannerCanvasLayer {
  const BannerCanvasLayer({
    required this.id,
    required this.type,
    this.x = 0.5,
    this.y = 0.5,
    this.widthFactor = 0.55,
    this.heightFactor = 0.35,
    this.scale = 1.0,
    this.rotationDeg = 0.0,
    this.opacity = 1.0,
    this.visible = true,
    this.locked = false,
    this.flipX = false,
    this.text = '',
    this.fontSize = 22.0,
    this.fontWeight = 800,
    this.letterSpacing = 0.0,
    this.textAlign = BannerLayerAlign.start,
    this.colorHex = '#FFFFFF',
    this.bgColorHex,
    this.bgOpacity = 1.0,
    this.borderColorHex,
    this.borderRadius = 12.0,
    this.strokeWidth = 0.0,
    this.hasShadow = false,
    this.showArrow = true,
    this.imageUrl,
    this.shapeKind = BannerShapeKind.circle,
    this.isPrimaryTitle = false,
  });

  final String id;
  final BannerLayerType type;

  /// Normalized center X (`0.0` = left edge, `1.0` = right edge).
  final double x;

  /// Normalized center Y (`0.0` = top of content area, `1.0` = bottom).
  final double y;

  /// Relative width (`0.08–0.96` of canvas width) for text/image/shape layers.
  final double widthFactor;

  /// Relative height (`0.06–0.96` of canvas height) for image/shape layers.
  final double heightFactor;

  final double scale;
  final double rotationDeg;
  final double opacity;
  final bool visible;
  final bool locked;
  final bool flipX;

  final String text;
  final double fontSize;
  final int fontWeight;
  final double letterSpacing;
  final BannerLayerAlign textAlign;
  final String colorHex;
  final String? bgColorHex;
  final double bgOpacity;
  final String? borderColorHex;
  final double borderRadius;
  final double strokeWidth;
  final bool hasShadow;
  final bool showArrow;
  final String? imageUrl;
  final BannerShapeKind shapeKind;
  final bool isPrimaryTitle;

  FontWeight get resolvedFontWeight => switch (fontWeight) {
    <= 400 => FontWeight.w400,
    <= 500 => FontWeight.w500,
    <= 600 => FontWeight.w600,
    <= 700 => FontWeight.w700,
    <= 800 => FontWeight.w800,
    _ => FontWeight.w900,
  };

  String get displayName {
    if (text.trim().isNotEmpty) {
      final clean = text.trim();
      return clean.length > 22 ? '${clean.substring(0, 22)}…' : clean;
    }
    return switch (type) {
      BannerLayerType.shape => shapeKind.labelAr,
      _ => type.labelAr,
    };
  }

  factory BannerCanvasLayer.fromMap(dynamic raw, {int fallbackIndex = 0}) {
    if (raw is! Map) {
      return BannerCanvasLayer(
        id: 'layer_$fallbackIndex',
        type: BannerLayerType.text,
        text: 'نص',
      );
    }
    final m = Map<String, dynamic>.from(raw);
    double numVal(String k, double fallback) {
      final v = m[k];
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? fallback;
    }

    int intVal(String k, int fallback) {
      final v = m[k];
      if (v is int) return v;
      if (v is num) return v.round();
      return int.tryParse('$v') ?? fallback;
    }

    final rawBg = (m['bg'] as String?)?.trim();
    final rawBorder = (m['border'] as String?)?.trim();
    final rawImg = (m['img'] as String?)?.trim();

    return BannerCanvasLayer(
      id: (m['id'] as String?)?.trim().isNotEmpty == true
          ? (m['id'] as String).trim()
          : 'layer_$fallbackIndex',
      type: BannerLayerType.fromKey(m['type'] as String?),
      x: numVal('x', 0.5).clamp(0.02, 0.98),
      y: numVal('y', 0.5).clamp(0.02, 0.98),
      widthFactor: numVal('w', 0.55).clamp(0.08, 0.98),
      heightFactor: numVal('h', 0.35).clamp(0.04, 0.98),
      scale: numVal('s', 1.0).clamp(0.35, 2.5),
      rotationDeg: numVal('r', 0.0).clamp(-180.0, 180.0),
      opacity: numVal('o', 1.0).clamp(0.05, 1.0),
      visible: m['v'] as bool? ?? true,
      locked: m['lk'] as bool? ?? false,
      flipX: m['fx'] as bool? ?? false,
      text: (m['txt'] as String?) ?? '',
      fontSize: numVal('fs', 22.0).clamp(9.0, 48.0),
      fontWeight: intVal('fw', 800),
      letterSpacing: numVal('ls', 0.0).clamp(-1.5, 8.0),
      textAlign: BannerLayerAlign.fromKey(m['ta'] as String?),
      colorHex: (m['fg'] as String?) ?? '#FFFFFF',
      bgColorHex: (rawBg == null || rawBg.isEmpty) ? null : rawBg,
      bgOpacity: numVal('bgo', 1.0).clamp(0.05, 1.0),
      borderColorHex: (rawBorder == null || rawBorder.isEmpty)
          ? null
          : rawBorder,
      borderRadius: numVal('br', 12.0).clamp(0.0, 99.0),
      strokeWidth: numVal('sw', 0.0).clamp(0.0, 8.0),
      hasShadow: m['sh'] as bool? ?? false,
      showArrow: m['arw'] as bool? ?? true,
      imageUrl: (rawImg == null || rawImg.isEmpty) ? null : rawImg,
      shapeKind: BannerShapeKind.fromKey(m['sk'] as String?),
      isPrimaryTitle: m['pt'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'type': type.key,
    'x': double.parse(x.toStringAsFixed(4)),
    'y': double.parse(y.toStringAsFixed(4)),
    'w': double.parse(widthFactor.toStringAsFixed(3)),
    'h': double.parse(heightFactor.toStringAsFixed(3)),
    's': double.parse(scale.toStringAsFixed(2)),
    'r': double.parse(rotationDeg.toStringAsFixed(1)),
    'o': double.parse(opacity.toStringAsFixed(2)),
    'v': visible,
    'lk': locked,
    if (flipX) 'fx': true,
    if (text.isNotEmpty) 'txt': text,
    'fs': double.parse(fontSize.toStringAsFixed(1)),
    'fw': fontWeight,
    if (letterSpacing != 0) 'ls': double.parse(letterSpacing.toStringAsFixed(1)),
    'ta': textAlign.key,
    'fg': colorHex,
    if (bgColorHex != null) 'bg': bgColorHex,
    if (bgOpacity != 1.0) 'bgo': double.parse(bgOpacity.toStringAsFixed(2)),
    if (borderColorHex != null) 'border': borderColorHex,
    'br': double.parse(borderRadius.toStringAsFixed(1)),
    if (strokeWidth > 0) 'sw': double.parse(strokeWidth.toStringAsFixed(1)),
    if (hasShadow) 'sh': true,
    if (type == BannerLayerType.cta) 'arw': showArrow,
    if (imageUrl != null && imageUrl!.isNotEmpty) 'img': imageUrl,
    if (type == BannerLayerType.shape) 'sk': shapeKind.key,
    if (isPrimaryTitle) 'pt': true,
  };

  BannerCanvasLayer copyWith({
    String? id,
    BannerLayerType? type,
    double? x,
    double? y,
    double? widthFactor,
    double? heightFactor,
    double? scale,
    double? rotationDeg,
    double? opacity,
    bool? visible,
    bool? locked,
    bool? flipX,
    String? text,
    double? fontSize,
    int? fontWeight,
    double? letterSpacing,
    BannerLayerAlign? textAlign,
    String? colorHex,
    String? bgColorHex,
    bool clearBgColor = false,
    double? bgOpacity,
    String? borderColorHex,
    bool clearBorderColor = false,
    double? borderRadius,
    double? strokeWidth,
    bool? hasShadow,
    bool? showArrow,
    String? imageUrl,
    BannerShapeKind? shapeKind,
    bool? isPrimaryTitle,
  }) {
    return BannerCanvasLayer(
      id: id ?? this.id,
      type: type ?? this.type,
      x: x ?? this.x,
      y: y ?? this.y,
      widthFactor: widthFactor ?? this.widthFactor,
      heightFactor: heightFactor ?? this.heightFactor,
      scale: scale ?? this.scale,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      opacity: opacity ?? this.opacity,
      visible: visible ?? this.visible,
      locked: locked ?? this.locked,
      flipX: flipX ?? this.flipX,
      text: text ?? this.text,
      fontSize: fontSize ?? this.fontSize,
      fontWeight: fontWeight ?? this.fontWeight,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      textAlign: textAlign ?? this.textAlign,
      colorHex: colorHex ?? this.colorHex,
      bgColorHex: clearBgColor ? null : (bgColorHex ?? this.bgColorHex),
      bgOpacity: bgOpacity ?? this.bgOpacity,
      borderColorHex: clearBorderColor
          ? null
          : (borderColorHex ?? this.borderColorHex),
      borderRadius: borderRadius ?? this.borderRadius,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      hasShadow: hasShadow ?? this.hasShadow,
      showArrow: showArrow ?? this.showArrow,
      imageUrl: imageUrl ?? this.imageUrl,
      shapeKind: shapeKind ?? this.shapeKind,
      isPrimaryTitle: isPrimaryTitle ?? this.isPrimaryTitle,
    );
  }
}

/// Complete Photoshop scene persisted inside `BannerStyleConfig.studioScene`.
class BannerStudioScene {
  const BannerStudioScene({
    this.version = 1,
    this.background = const BannerStudioBackground(),
    this.layers = const [],
  });

  final int version;
  final BannerStudioBackground background;
  final List<BannerCanvasLayer> layers;

  /// Extracts a human-readable banner title for DB `banners.title` & management lists.
  String extractTitle({String fallback = 'بنر إعلاني'}) {
    for (final l in layers) {
      if (l.isPrimaryTitle && l.text.trim().isNotEmpty) return l.text.trim();
    }
    for (final l in layers) {
      if (l.type == BannerLayerType.text && l.text.trim().isNotEmpty) {
        return l.text.trim();
      }
    }
    for (final l in layers) {
      if (l.text.trim().isNotEmpty) return l.text.trim();
    }
    return fallback;
  }

  /// Extracts CTA label if any CTA layer exists.
  String? extractCtaLabel() {
    for (final l in layers) {
      if (l.type == BannerLayerType.cta && l.text.trim().isNotEmpty) {
        return l.text.trim();
      }
    }
    return null;
  }

  factory BannerStudioScene.fromMap(dynamic raw) {
    if (raw is! Map) return const BannerStudioScene();
    final m = Map<String, dynamic>.from(raw);
    final rawLayers = m['layers'];
    final parsedLayers = <BannerCanvasLayer>[];
    if (rawLayers is List) {
      for (var i = 0; i < rawLayers.length; i++) {
        parsedLayers.add(
          BannerCanvasLayer.fromMap(rawLayers[i], fallbackIndex: i),
        );
      }
    }
    return BannerStudioScene(
      version: (m['v'] as num?)?.toInt() ?? 1,
      background: BannerStudioBackground.fromMap(m['bg']),
      layers: parsedLayers,
    );
  }

  Map<String, dynamic> toMap() => {
    'v': version,
    'bg': background.toMap(),
    'layers': layers.map((e) => e.toMap()).toList(),
  };

  BannerStudioScene copyWith({
    BannerStudioBackground? background,
    List<BannerCanvasLayer>? layers,
  }) {
    return BannerStudioScene(
      version: version,
      background: background ?? this.background,
      layers: layers ?? this.layers,
    );
  }
}

/// Ready-to-customize pro templates & legacy banner importer.
abstract final class BannerStudioTemplates {
  static String newLayerId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${math.Random().nextInt(999)}';

  /// Converts an existing legacy [AdminBanner] into a live editable Studio scene.
  static BannerStudioScene fromLegacyBanner({
    required AdminBanner banner,
    required String fallbackBadgeLabel,
    required String defaultCtaLabel,
  }) {
    if (banner.styleConfig.studioScene != null) {
      return banner.styleConfig.studioScene!;
    }

    final cfg = banner.styleConfig;
    final colors = cfg.colorPreset.gradientColors();
    final hasImage =
        banner.imagePath != null && banner.imagePath!.trim().isNotEmpty;
    final isCentered = cfg.layout == BannerLayoutStyle.centered;
    final isImageOnly = cfg.layout == BannerLayoutStyle.imageOnly && hasImage;

    final bg = BannerStudioBackground(
      kind: hasImage ? BannerBgKind.image : BannerBgKind.gradient,
      colorHex: studioColorToHex(colors.first),
      gradientStartHex: studioColorToHex(colors.first),
      gradientEndHex: studioColorToHex(colors.last),
      gradientAngleDeg: 135,
      imagePath: hasImage ? banner.imagePath!.trim() : null,
      imageOffsetY: switch (cfg.imageFocus) {
        BannerImageFocus.top => -0.5,
        BannerImageFocus.center => 0.0,
        BannerImageFocus.bottom => 0.5,
      },
      scrimDirection: isImageOnly
          ? BannerScrimDirection.none
          : (isCentered
                ? BannerScrimDirection.bottom
                : BannerScrimDirection.start),
      scrimOpacity: isImageOnly ? 0.0 : cfg.overlayStrength.startAlpha,
    );

    if (isImageOnly) {
      return BannerStudioScene(background: bg, layers: const []);
    }

    final textHex = studioColorToHex(cfg.textColor.titleColor);
    final align = isCentered ? BannerLayerAlign.center : BannerLayerAlign.start;
    final anchorX = isCentered ? 0.5 : 0.62;
    final layers = <BannerCanvasLayer>[];

    if (!hasImage) {
      layers.addAll([
        const BannerCanvasLayer(
          id: 'bg_orb_1',
          type: BannerLayerType.shape,
          shapeKind: BannerShapeKind.circle,
          x: 0.14,
          y: 0.16,
          widthFactor: 0.36,
          heightFactor: 0.72,
          colorHex: '#FFFFFF',
          opacity: 0.10,
        ),
        const BannerCanvasLayer(
          id: 'bg_orb_2',
          type: BannerLayerType.shape,
          shapeKind: BannerShapeKind.circle,
          x: 0.28,
          y: 0.90,
          widthFactor: 0.28,
          heightFactor: 0.56,
          colorHex: '#FFFFFF',
          opacity: 0.08,
        ),
      ]);
    }

    if (cfg.showBadge) {
      final badge =
          (cfg.badgeText?.trim().isNotEmpty ?? false)
              ? cfg.badgeText!.trim()
              : fallbackBadgeLabel;
      layers.add(
        BannerCanvasLayer(
          id: 'badge_1',
          type: BannerLayerType.badge,
          x: isCentered ? 0.5 : 0.78,
          y: 0.22,
          text: badge,
          fontSize: 10.5,
          fontWeight: 700,
          colorHex: textHex,
          bgColorHex: cfg.textColor.isDarkText ? '#000000' : '#FFFFFF',
          bgOpacity: cfg.textColor.isDarkText ? 0.12 : 0.20,
          borderRadius: 99,
        ),
      );
    }

    layers.add(
      BannerCanvasLayer(
        id: 'title_1',
        type: BannerLayerType.text,
        x: anchorX,
        y: banner.subtitle != null && banner.subtitle!.trim().isNotEmpty
            ? 0.44
            : 0.48,
        widthFactor: isCentered ? 0.82 : 0.68,
        text: banner.title.trim().isNotEmpty ? banner.title.trim() : 'عنوان البنر',
        fontSize: cfg.titleSize.fontSize,
        fontWeight: cfg.titleWeight.fontWeight.value,
        textAlign: align,
        colorHex: textHex,
        hasShadow: cfg.textShadow,
        isPrimaryTitle: true,
      ),
    );

    if (banner.subtitle != null && banner.subtitle!.trim().isNotEmpty) {
      layers.add(
        BannerCanvasLayer(
          id: 'subtitle_1',
          type: BannerLayerType.text,
          x: anchorX,
          y: 0.63,
          widthFactor: isCentered ? 0.78 : 0.65,
          text: banner.subtitle!.trim(),
          fontSize: cfg.subtitleSize.fontSize,
          fontWeight: cfg.subtitleBold ? 700 : 500,
          textAlign: align,
          colorHex: textHex,
          opacity: 0.86,
          hasShadow: cfg.textShadow,
        ),
      );
    }

    if (cfg.showCta) {
      final ctaText =
          (banner.ctaLabel?.trim().isNotEmpty ?? false)
              ? banner.ctaLabel!.trim()
              : defaultCtaLabel;
      final isGlass = cfg.ctaStyle == BannerCtaStyle.glass;
      layers.add(
        BannerCanvasLayer(
          id: 'cta_1',
          type: BannerLayerType.cta,
          x: isCentered ? 0.5 : 0.76,
          y: 0.82,
          text: ctaText,
          fontSize: 12,
          fontWeight: 700,
          colorHex: isGlass ? '#FFFFFF' : '#111318',
          bgColorHex: '#FFFFFF',
          bgOpacity: isGlass ? 0.22 : 1.0,
          borderColorHex: isGlass ? '#FFFFFF' : null,
          strokeWidth: isGlass ? 1.0 : 0.0,
          borderRadius: 99,
          showArrow: true,
        ),
      );
    }

    return BannerStudioScene(background: bg, layers: layers);
  }

  /// 6 one-tap pro Photoshop templates.
  static List<({String id, String nameAr, String subtitleAr, BannerStudioScene scene})>
  presets({
    required String defaultTitle,
    required String defaultCta,
  }) {
    final safeTitle =
        defaultTitle.trim().isNotEmpty ? defaultTitle.trim() : 'تشكيلة الموسم الجديدة';
    final safeCta = defaultCta.trim().isNotEmpty ? defaultCta.trim() : 'تصفح الآن';

    return [
      (
        id: 'editorial_noir',
        nameAr: 'تحريري فاخر',
        subtitleAr: 'داكن كلاسيكي',
        scene: BannerStudioScene(
          background: const BannerStudioBackground(
            kind: BannerBgKind.gradient,
            gradientStartHex: '#0D0D0F',
            gradientEndHex: '#27272A',
            gradientAngleDeg: 135,
          ),
          layers: [
            const BannerCanvasLayer(
              id: 'tpl_orb_1',
              type: BannerLayerType.shape,
              shapeKind: BannerShapeKind.glowOrb,
              x: 0.16,
              y: 0.24,
              widthFactor: 0.44,
              heightFactor: 0.86,
              colorHex: '#FFFFFF',
              opacity: 0.14,
            ),
            const BannerCanvasLayer(
              id: 'tpl_frame_1',
              type: BannerLayerType.shape,
              shapeKind: BannerShapeKind.frame,
              x: 0.5,
              y: 0.5,
              widthFactor: 0.92,
              heightFactor: 0.84,
              colorHex: '#FFFFFF',
              strokeWidth: 1.0,
              borderRadius: 14,
              opacity: 0.18,
            ),
            const BannerCanvasLayer(
              id: 'tpl_badge_1',
              type: BannerLayerType.badge,
              x: 0.78,
              y: 0.24,
              text: 'NEW DROP',
              fontSize: 10,
              fontWeight: 800,
              letterSpacing: 1.4,
              colorHex: '#FFFFFF',
              bgColorHex: '#FFFFFF',
              bgOpacity: 0.16,
              borderRadius: 99,
            ),
            BannerCanvasLayer(
              id: 'tpl_title_1',
              type: BannerLayerType.text,
              x: 0.62,
              y: 0.50,
              widthFactor: 0.66,
              text: safeTitle,
              fontSize: 23,
              fontWeight: 900,
              textAlign: BannerLayerAlign.start,
              colorHex: '#FFFFFF',
              isPrimaryTitle: true,
            ),
            BannerCanvasLayer(
              id: 'tpl_cta_1',
              type: BannerLayerType.cta,
              x: 0.76,
              y: 0.78,
              text: safeCta,
              fontSize: 12,
              fontWeight: 800,
              colorHex: '#111318',
              bgColorHex: '#FFFFFF',
              borderRadius: 99,
            ),
          ],
        ),
      ),
      (
        id: 'flash_sale',
        nameAr: 'تخفيض ناري',
        subtitleAr: 'شارة خصم بارزة',
        scene: BannerStudioScene(
          background: const BannerStudioBackground(
            kind: BannerBgKind.gradient,
            gradientStartHex: '#141417',
            gradientEndHex: '#3B1117',
            gradientAngleDeg: 140,
          ),
          layers: [
            const BannerCanvasLayer(
              id: 'fs_stripe',
              type: BannerLayerType.shape,
              shapeKind: BannerShapeKind.diagonalStripe,
              x: 0.18,
              y: 0.50,
              widthFactor: 0.34,
              heightFactor: 1.30,
              rotationDeg: 18,
              colorHex: '#EF4444',
              opacity: 0.22,
            ),
            const BannerCanvasLayer(
              id: 'fs_disc',
              type: BannerLayerType.badge,
              x: 0.20,
              y: 0.48,
              rotationDeg: -8,
              text: '-50%',
              fontSize: 22,
              fontWeight: 900,
              colorHex: '#FFFFFF',
              bgColorHex: '#EF4444',
              borderRadius: 16,
              hasShadow: true,
            ),
            const BannerCanvasLayer(
              id: 'fs_tag',
              type: BannerLayerType.badge,
              x: 0.78,
              y: 0.22,
              text: 'عرض محدود',
              fontSize: 10.5,
              fontWeight: 800,
              colorHex: '#FDE68A',
              bgColorHex: '#FDE68A',
              bgOpacity: 0.16,
              borderRadius: 99,
            ),
            BannerCanvasLayer(
              id: 'fs_title',
              type: BannerLayerType.text,
              x: 0.67,
              y: 0.48,
              widthFactor: 0.54,
              text: safeTitle,
              fontSize: 22,
              fontWeight: 900,
              textAlign: BannerLayerAlign.start,
              colorHex: '#FFFFFF',
              isPrimaryTitle: true,
            ),
            BannerCanvasLayer(
              id: 'fs_cta',
              type: BannerLayerType.cta,
              x: 0.75,
              y: 0.78,
              text: safeCta,
              fontSize: 12,
              fontWeight: 800,
              colorHex: '#111318',
              bgColorHex: '#FFFFFF',
              borderRadius: 99,
            ),
          ],
        ),
      ),
      (
        id: 'minimal_center',
        nameAr: 'مينيمال وسطي',
        subtitleAr: 'إطار أنيق متوازن',
        scene: BannerStudioScene(
          background: const BannerStudioBackground(
            kind: BannerBgKind.solid,
            colorHex: '#111318',
          ),
          layers: [
            const BannerCanvasLayer(
              id: 'mc_frame',
              type: BannerLayerType.shape,
              shapeKind: BannerShapeKind.frame,
              x: 0.5,
              y: 0.5,
              widthFactor: 0.88,
              heightFactor: 0.80,
              colorHex: '#FFFFFF',
              strokeWidth: 1.2,
              borderRadius: 16,
              opacity: 0.28,
            ),
            const BannerCanvasLayer(
              id: 'mc_badge',
              type: BannerLayerType.badge,
              x: 0.5,
              y: 0.24,
              text: 'EXCLUSIVE',
              fontSize: 10,
              fontWeight: 700,
              letterSpacing: 2.2,
              colorHex: '#F5F0E8',
              bgColorHex: '#FFFFFF',
              bgOpacity: 0.12,
              borderRadius: 99,
            ),
            BannerCanvasLayer(
              id: 'mc_title',
              type: BannerLayerType.text,
              x: 0.5,
              y: 0.50,
              widthFactor: 0.78,
              text: safeTitle,
              fontSize: 23,
              fontWeight: 800,
              textAlign: BannerLayerAlign.center,
              colorHex: '#FFFFFF',
              isPrimaryTitle: true,
            ),
            BannerCanvasLayer(
              id: 'mc_cta',
              type: BannerLayerType.cta,
              x: 0.5,
              y: 0.76,
              text: safeCta,
              fontSize: 11.5,
              fontWeight: 700,
              colorHex: '#FFFFFF',
              bgColorHex: '#FFFFFF',
              bgOpacity: 0.14,
              borderColorHex: '#FFFFFF',
              strokeWidth: 1.0,
              borderRadius: 99,
            ),
          ],
        ),
      ),
      (
        id: 'warm_boutique',
        nameAr: 'بوتيك رملي',
        subtitleAr: 'ألوان دافئة راقية',
        scene: BannerStudioScene(
          background: const BannerStudioBackground(
            kind: BannerBgKind.gradient,
            gradientStartHex: '#785A3D',
            gradientEndHex: '#C5A27B',
            gradientAngleDeg: 120,
          ),
          layers: [
            const BannerCanvasLayer(
              id: 'wb_orb',
              type: BannerLayerType.shape,
              shapeKind: BannerShapeKind.circle,
              x: 0.14,
              y: 0.78,
              widthFactor: 0.36,
              heightFactor: 0.72,
              colorHex: '#FFF7E6',
              opacity: 0.18,
            ),
            const BannerCanvasLayer(
              id: 'wb_badge',
              type: BannerLayerType.badge,
              x: 0.78,
              y: 0.24,
              text: 'تشكيلة الموسم',
              fontSize: 10.5,
              fontWeight: 700,
              colorHex: '#FFF7E6',
              bgColorHex: '#000000',
              bgOpacity: 0.24,
              borderRadius: 99,
            ),
            BannerCanvasLayer(
              id: 'wb_title',
              type: BannerLayerType.text,
              x: 0.62,
              y: 0.50,
              widthFactor: 0.66,
              text: safeTitle,
              fontSize: 23,
              fontWeight: 900,
              textAlign: BannerLayerAlign.start,
              colorHex: '#FFF7E6',
              hasShadow: true,
              isPrimaryTitle: true,
            ),
            BannerCanvasLayer(
              id: 'wb_cta',
              type: BannerLayerType.cta,
              x: 0.76,
              y: 0.78,
              text: safeCta,
              fontSize: 12,
              fontWeight: 800,
              colorHex: '#111318',
              bgColorHex: '#FFF7E6',
              borderRadius: 99,
            ),
          ],
        ),
      ),
      (
        id: 'light_editorial',
        nameAr: 'أبيض عصري',
        subtitleAr: 'أسلوب مجلة أزياء',
        scene: BannerStudioScene(
          background: const BannerStudioBackground(
            kind: BannerBgKind.gradient,
            gradientStartHex: '#F7F7F5',
            gradientEndHex: '#E5E5E0',
            gradientAngleDeg: 135,
          ),
          layers: [
            const BannerCanvasLayer(
              id: 'le_bar',
              type: BannerLayerType.shape,
              shapeKind: BannerShapeKind.pill,
              x: 0.18,
              y: 0.50,
              widthFactor: 0.24,
              heightFactor: 0.68,
              colorHex: '#111318',
              opacity: 0.06,
              borderRadius: 24,
            ),
            const BannerCanvasLayer(
              id: 'le_badge',
              type: BannerLayerType.badge,
              x: 0.78,
              y: 0.24,
              text: 'وصل حديثاً',
              fontSize: 10.5,
              fontWeight: 800,
              colorHex: '#FFFFFF',
              bgColorHex: '#111318',
              borderRadius: 99,
            ),
            BannerCanvasLayer(
              id: 'le_title',
              type: BannerLayerType.text,
              x: 0.62,
              y: 0.50,
              widthFactor: 0.66,
              text: safeTitle,
              fontSize: 23,
              fontWeight: 900,
              textAlign: BannerLayerAlign.start,
              colorHex: '#111318',
              isPrimaryTitle: true,
            ),
            BannerCanvasLayer(
              id: 'le_cta',
              type: BannerLayerType.cta,
              x: 0.76,
              y: 0.78,
              text: safeCta,
              fontSize: 12,
              fontWeight: 800,
              colorHex: '#FFFFFF',
              bgColorHex: '#111318',
              borderRadius: 99,
            ),
          ],
        ),
      ),
      (
        id: 'blank_dark',
        nameAr: 'لوحة فارغة',
        subtitleAr: 'ابدأ من الصفر',
        scene: const BannerStudioScene(
          background: BannerStudioBackground(
            kind: BannerBgKind.gradient,
            gradientStartHex: '#111318',
            gradientEndHex: '#1F2128',
            gradientAngleDeg: 135,
          ),
          layers: [],
        ),
      ),
    ];
  }
}
