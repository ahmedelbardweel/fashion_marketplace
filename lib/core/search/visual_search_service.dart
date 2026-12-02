import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Color, Rect;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../offline/offline_image_cache_service.dart';
import '../utils/background_removal_service.dart';
import 'text_search_engine.dart';

/// Visual fabric/surface pattern detected from gradient energy & orientation.
enum VisualPatternType {
  plain('سادة'),
  striped('مقلّم'),
  patterned('منقوش');

  const VisualPatternType(this.labelAr);
  final String labelAr;
}

/// Quick garment category choices shown in the visual search confirmation sheet.
const List<String> kVisualGarmentChoices = [
  'فستان',
  'جاكيت',
  'قميص',
  'تيشيرت',
  'هودي',
  'بنطلون',
  'عباية',
  'حذاء',
  'حقيبة',
  'طقم',
  'تنورة',
  'بلوزة',
];

/// Represents a named fashion color swatch available in the visual color picker.
class VisualColorOption {
  const VisualColorOption({
    required this.nameAr,
    required this.nameEn,
    required this.swatch,
  });

  final String nameAr;
  final String nameEn;
  final Color swatch;
}

/// Represents the visual signature extracted from a camera/gallery photo.
class VisualSearchQuery {
  const VisualSearchQuery({
    required this.imageBytes,
    required this.primaryColorName,
    required this.secondaryColorNames,
    required this.primarySwatch,
    required this.histogram,
    required this.aspectRatio,
    this.inferredKeywords = const [],
    this.shapeSignature = const [],
    this.edgeHistogram = const [],
    this.edgeDensity = 0.0,
    this.objectAspect = 1.0,
    this.spatialColors = const [],
    this.originalImageBytes,
    this.normalizedCropRect,
    this.pattern = VisualPatternType.plain,
    this.selectedGarmentType,
    this.compactVector = const [],
    this.backgroundRemoved = false,
  });

  /// Cropped/active preview bytes used for display & analysis.
  final Uint8List imageBytes;

  /// Full original photo bytes preserved so users can re-crop another garment.
  final Uint8List? originalImageBytes;

  /// Normalized (0..1) crop rectangle applied to [originalImageBytes].
  final Rect? normalizedCropRect;

  final String primaryColorName;
  final List<String> secondaryColorNames;
  final Color primarySwatch;

  /// 64-bin L2-normalized HSV color histogram of the foreground garment.
  final List<double> histogram;
  final double aspectRatio;
  final List<String> inferredKeywords;

  /// 8x8 silhouette (foreground occupancy inside the garment bounding box).
  final List<double> shapeSignature;

  /// 8-bin L1-normalized gradient orientation histogram (texture/pattern).
  final List<double> edgeHistogram;

  /// Mean gradient magnitude inside the garment (plain vs. patterned).
  final double edgeDensity;

  /// Width / height of the detected garment bounding box.
  final double objectAspect;

  /// 3x3 spatial color layout (27 normalized RGB values across garment zones).
  final List<double> spatialColors;

  /// Detected garment pattern (plain, striped, or patterned).
  final VisualPatternType pattern;

  /// Optional garment type selected or confirmed by the user.
  final String? selectedGarmentType;

  /// 40-float L2-normalized vector indexed & compared on Supabase RPC.
  final List<double> compactVector;

  /// Whether automatic foreground cutout succeeded for this query.
  final bool backgroundRemoved;

  Uint8List get sourceImageBytes => originalImageBytes ?? imageBytes;

  List<String> get allColorNames => [
    if (primaryColorName.isNotEmpty) primaryColorName,
    ...secondaryColorNames,
  ];

  /// Effective garment keywords combining explicit user selection + hints.
  List<String> get effectiveKeywords => [
    if (selectedGarmentType != null && selectedGarmentType!.trim().isNotEmpty)
      selectedGarmentType!.trim(),
    for (final kw in inferredKeywords)
      if (kw.trim().isNotEmpty && kw.trim() != selectedGarmentType?.trim())
        kw.trim(),
  ];

  /// Clean search summary string written into the search bar.
  String get searchQueryText {
    final parts = <String>[
      ...effectiveKeywords,
      if (primaryColorName.isNotEmpty) primaryColorName,
    ];
    return parts.join(' ').trim();
  }

  VisualSearchQuery copyWith({
    Uint8List? imageBytes,
    Uint8List? originalImageBytes,
    Rect? normalizedCropRect,
    String? primaryColorName,
    List<String>? secondaryColorNames,
    Color? primarySwatch,
    List<double>? histogram,
    double? aspectRatio,
    List<String>? inferredKeywords,
    List<double>? shapeSignature,
    List<double>? edgeHistogram,
    double? edgeDensity,
    double? objectAspect,
    List<double>? spatialColors,
    VisualPatternType? pattern,
    String? selectedGarmentType,
    bool clearGarmentType = false,
    List<double>? compactVector,
    bool? backgroundRemoved,
  }) {
    return VisualSearchQuery(
      imageBytes: imageBytes ?? this.imageBytes,
      originalImageBytes: originalImageBytes ?? this.originalImageBytes,
      normalizedCropRect: normalizedCropRect ?? this.normalizedCropRect,
      primaryColorName: primaryColorName ?? this.primaryColorName,
      secondaryColorNames: secondaryColorNames ?? this.secondaryColorNames,
      primarySwatch: primarySwatch ?? this.primarySwatch,
      histogram: histogram ?? this.histogram,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      inferredKeywords: inferredKeywords ?? this.inferredKeywords,
      shapeSignature: shapeSignature ?? this.shapeSignature,
      edgeHistogram: edgeHistogram ?? this.edgeHistogram,
      edgeDensity: edgeDensity ?? this.edgeDensity,
      objectAspect: objectAspect ?? this.objectAspect,
      spatialColors: spatialColors ?? this.spatialColors,
      pattern: pattern ?? this.pattern,
      selectedGarmentType: clearGarmentType
          ? null
          : (selectedGarmentType ?? this.selectedGarmentType),
      compactVector: compactVector ?? this.compactVector,
      backgroundRemoved: backgroundRemoved ?? this.backgroundRemoved,
    );
  }

  _ImageFeatures get _features => _ImageFeatures(
    colorHistogram: histogram,
    shape: shapeSignature,
    edges: edgeHistogram,
    edgeDensity: edgeDensity,
    objectAspect: objectAspect,
    colors: allColorNames,
    spatialColors: spatialColors,
    pattern: pattern,
    compactVector: compactVector,
  );
}

/// Compact server-storable visual signature extracted from a product's cover photo.
class ProductVisualSignature {
  const ProductVisualSignature({
    required this.primaryColor,
    required this.secondaryColors,
    required this.pattern,
    required this.vector,
  });

  final String primaryColor;
  final List<String> secondaryColors;
  final VisualPatternType pattern;
  final List<double> vector;

  bool get isValid => primaryColor.isNotEmpty && vector.length == 40;
}

/// Cached visual descriptors of a catalog product image.
class _ImageFeatures {
  const _ImageFeatures({
    required this.colorHistogram,
    required this.shape,
    required this.edges,
    required this.edgeDensity,
    required this.objectAspect,
    required this.colors,
    required this.spatialColors,
    this.pattern = VisualPatternType.plain,
    this.compactVector = const [],
  });

  factory _ImageFeatures.fromMap(Map<String, dynamic> m) {
    List<double> doubles(String key) => (m[key] as List? ?? const [])
        .map((e) => (e as num).toDouble())
        .toList(growable: false);
    final primary = m['primaryColorName'] as String? ?? '';
    final patternName = m['pattern'] as String? ?? 'plain';
    final pattern = VisualPatternType.values.firstWhere(
      (p) => p.name == patternName,
      orElse: () => VisualPatternType.plain,
    );
    return _ImageFeatures(
      colorHistogram: doubles('histogram'),
      shape: doubles('shape'),
      edges: doubles('edges'),
      edgeDensity: (m['edgeDensity'] as num?)?.toDouble() ?? 0.0,
      objectAspect: (m['objectAspect'] as num?)?.toDouble() ?? 1.0,
      colors: [
        if (primary.isNotEmpty) primary,
        ...List<String>.from(m['secondaryColorNames'] as List? ?? const []),
      ],
      spatialColors: doubles('spatialColors'),
      pattern: pattern,
      compactVector: doubles('compactVector'),
    );
  }

  final List<double> colorHistogram;
  final List<double> shape;
  final List<double> edges;
  final double edgeDensity;
  final double objectAspect;
  final List<String> colors;
  final List<double> spatialColors;
  final VisualPatternType pattern;
  final List<double> compactVector;
}

class _ColorPrototype {
  const _ColorPrototype({
    required this.nameAr,
    required this.nameEn,
    required this.r,
    required this.g,
    required this.b,
    required this.swatch,
  });

  final String nameAr;
  final String nameEn;
  final int r;
  final int g;
  final int b;
  final Color swatch;
}

/// NOTE: indices 0..2 (black, white, gray) are referenced directly.
const List<_ColorPrototype> _kFashionColorPrototypes = [
  _ColorPrototype(nameAr: 'أسود', nameEn: 'black', r: 24, g: 24, b: 27, swatch: Color(0xFF18181B)),
  _ColorPrototype(nameAr: 'أبيض', nameEn: 'white', r: 248, g: 248, b: 250, swatch: Color(0xFFFAFAFA)),
  _ColorPrototype(nameAr: 'رمادي', nameEn: 'gray', r: 120, g: 120, b: 128, swatch: Color(0xFF71717A)),
  _ColorPrototype(nameAr: 'كحلي', nameEn: 'navy', r: 28, g: 52, b: 94, swatch: Color(0xFF1E3A5F)),
  _ColorPrototype(nameAr: 'أزرق', nameEn: 'blue', r: 37, g: 99, b: 235, swatch: Color(0xFF2563EB)),
  _ColorPrototype(nameAr: 'سماوي', nameEn: 'sky', r: 125, g: 185, b: 232, swatch: Color(0xFF7DB9E8)),
  _ColorPrototype(nameAr: 'تركواز', nameEn: 'teal', r: 20, g: 150, b: 150, swatch: Color(0xFF149696)),
  _ColorPrototype(nameAr: 'أحمر', nameEn: 'red', r: 210, g: 38, b: 48, swatch: Color(0xFFDC2626)),
  _ColorPrototype(nameAr: 'عنابي', nameEn: 'burgundy', r: 120, g: 28, b: 42, swatch: Color(0xFF7F1D1D)),
  _ColorPrototype(nameAr: 'أخضر', nameEn: 'green', r: 28, g: 150, b: 72, swatch: Color(0xFF16A34A)),
  _ColorPrototype(nameAr: 'زيتوني', nameEn: 'olive', r: 85, g: 107, b: 47, swatch: Color(0xFF556B2F)),
  _ColorPrototype(nameAr: 'بيج', nameEn: 'beige', r: 214, g: 194, b: 163, swatch: Color(0xFFD6C2A3)),
  _ColorPrototype(nameAr: 'بني', nameEn: 'brown', r: 107, g: 66, b: 38, swatch: Color(0xFF6B4226)),
  _ColorPrototype(nameAr: 'وردي', nameEn: 'pink', r: 236, g: 72, b: 153, swatch: Color(0xFFEC4899)),
  _ColorPrototype(nameAr: 'زهري', nameEn: 'light pink', r: 244, g: 182, b: 200, swatch: Color(0xFFF4B6C8)),
  _ColorPrototype(nameAr: 'أصفر', nameEn: 'yellow', r: 234, g: 179, b: 8, swatch: Color(0xFFEAB308)),
  _ColorPrototype(nameAr: 'برتقالي', nameEn: 'orange', r: 249, g: 115, b: 22, swatch: Color(0xFFF97316)),
  _ColorPrototype(nameAr: 'بنفسجي', nameEn: 'purple', r: 147, g: 51, b: 234, swatch: Color(0xFF9333EA)),
];

/// Public list of fashion colors for user adjustment in the visual search sheet.
final List<VisualColorOption> kVisualColorPalette = List.unmodifiable([
  for (final proto in _kFashionColorPrototypes)
    VisualColorOption(
      nameAr: proto.nameAr,
      nameEn: proto.nameEn,
      swatch: proto.swatch,
    ),
]);

/// Precomputed CIE Lab coordinates for each fashion color prototype.
final List<(double, double, double)> _kPrototypeLabs = [
  for (final p in _kFashionColorPrototypes)
    _rgbToLab(p.r.toDouble(), p.g.toDouble(), p.b.toDouble()),
];

/// High-precision visual search engine that extracts garment colors (CIE Lab),
/// white-balanced HSV histograms, silhouette, pattern & texture descriptors,
/// and a compact 40-float vector for server-side catalog matching.
class VisualSearchService {
  VisualSearchService._();

  static final VisualSearchService instance = VisualSearchService._();

  /// True on Android/iOS where the native ONNX background remover is supported.
  static bool get supportsNativeBackgroundRemoval =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// In-memory cache of computed visual descriptors keyed by product image URL.
  final Map<String, _ImageFeatures> _productFeatureCache =
      <String, _ImageFeatures>{};

  /// De-duplicates concurrent analyses of the same image URL.
  final Map<String, Future<_ImageFeatures?>> _inFlight =
      <String, Future<_ImageFeatures?>>{};

  /// Returns the swatch [Color] for an Arabic fashion color name.
  static Color swatchForColorName(String nameAr) {
    for (final p in _kFashionColorPrototypes) {
      if (p.nameAr == nameAr) return p.swatch;
    }
    return _kFashionColorPrototypes.first.swatch;
  }

  /// Returns the cached detected garment colors for a product image URL if already analyzed.
  List<String> getCachedProductImageColors(String? imageUrl) {
    if (imageUrl == null || imageUrl.trim().isEmpty) return const [];
    return _productFeatureCache[imageUrl.trim()]?.colors ?? const [];
  }

  /// Extracts a compact server-indexable signature from a product cover image.
  Future<ProductVisualSignature> extractProductSignature(
    Uint8List bytes,
  ) async {
    final query = await analyzeImageBytes(bytes);
    return ProductVisualSignature(
      primaryColor: query.primaryColorName,
      secondaryColors: query.secondaryColorNames,
      pattern: query.pattern,
      vector: query.compactVector,
    );
  }

  /// Analyzes an image from bytes (in a background isolate) with optional
  /// garment cropping and ONNX foreground isolation, returning a
  /// [VisualSearchQuery] containing dominant colors, pattern & visual descriptors.
  Future<VisualSearchQuery> analyzeImageBytes(
    Uint8List bytes, {
    String? fileNameHint,
    Rect? cropRect,
    bool removeBackground = false,
    String? selectedGarmentType,
  }) async {
    final cropList = cropRect == null
        ? null
        : <double>[
            cropRect.left.clamp(0.0, 0.95),
            cropRect.top.clamp(0.0, 0.95),
            cropRect.right.clamp(0.05, 1.0),
            cropRect.bottom.clamp(0.05, 1.0),
          ];

    // If user framed a crop box, crop first so ONNX background removal & analysis
    // focus strictly on the selected garment.
    var workingBytes = bytes;
    Uint8List previewBytes = bytes;
    if (cropList != null) {
      final cropped = await compute(_cropImageIsolate, {
        'bytes': bytes,
        'crop': cropList,
      });
      if (cropped != null && cropped.isNotEmpty) {
        workingBytes = cropped;
        previewBytes = cropped;
      }
    }

    var bgRemoved = false;
    if (removeBackground && !kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final cutout = await BackgroundRemovalService.instance
            .removeBackground(workingBytes)
            .timeout(const Duration(seconds: 4));
        if (cutout.isNotEmpty) {
          workingBytes = cutout;
          bgRemoved = true;
        }
      } catch (_) {
        // Gracefully fall back to studio/central foreground segmentation.
      }
    }

    final rawMap = await compute(_analyzeImageIsolate, {
      'bytes': workingBytes,
      'hint': fileNameHint ?? '',
    });

    final primaryName = rawMap['primaryColorName'] as String? ?? 'أسود';
    final features = _ImageFeatures.fromMap(rawMap);

    return VisualSearchQuery(
      imageBytes: previewBytes,
      originalImageBytes: bytes,
      normalizedCropRect: cropRect,
      primaryColorName: primaryName,
      secondaryColorNames: List<String>.from(
        rawMap['secondaryColorNames'] as List? ?? const [],
      ),
      primarySwatch: Color(rawMap['primarySwatch'] as int? ?? 0xFF18181B),
      histogram: features.colorHistogram,
      aspectRatio: (rawMap['aspectRatio'] as num?)?.toDouble() ?? 1.0,
      inferredKeywords: List<String>.from(
        rawMap['keywords'] as List? ?? const [],
      ),
      shapeSignature: features.shape,
      edgeHistogram: features.edges,
      edgeDensity: features.edgeDensity,
      objectAspect: features.objectAspect,
      spatialColors: features.spatialColors,
      pattern: features.pattern,
      selectedGarmentType: selectedGarmentType,
      compactVector: features.compactVector,
      backgroundRemoved: bgRemoved,
    );
  }

  Future<_ImageFeatures?> _getOrComputeFeatures(
    String cleanUrl, {
    required bool downloadIfMissing,
  }) {
    final existing = _productFeatureCache[cleanUrl];
    if (existing != null) return Future.value(existing);
    final pending = _inFlight[cleanUrl];
    if (pending != null) return pending;

    final future = () async {
      File? file = OfflineImageCacheService.instance.getCachedFileSync(cleanUrl);
      if (file == null && downloadIfMissing) {
        file = await OfflineImageCacheService.instance.getOrDownloadFile(cleanUrl);
      }
      if (file == null || !file.existsSync()) return null;
      try {
        final bytes = await file.readAsBytes();
        final rawMap = await compute(_analyzeImageIsolate, {
          'bytes': bytes,
          'hint': '',
        });
        final features = _ImageFeatures.fromMap(rawMap);
        if (features.colorHistogram.isNotEmpty) {
          _productFeatureCache[cleanUrl] = features;
        }
        return features;
      } catch (_) {
        return null;
      }
    }();

    _inFlight[cleanUrl] = future;
    return future.whenComplete(() => _inFlight.remove(cleanUrl));
  }

  /// Pre-computes or retrieves the visual color histogram and descriptors of a
  /// cached product image file.
  Future<List<double>?> getProductImageHistogram(
    String? imageUrl, {
    bool downloadIfMissing = true,
  }) async {
    if (kIsWeb || imageUrl == null || imageUrl.trim().isEmpty) return null;
    final features = await _getOrComputeFeatures(
      imageUrl.trim(),
      downloadIfMissing: downloadIfMissing,
    );
    final hist = features?.colorHistogram;
    return (hist == null || hist.isEmpty) ? null : hist;
  }

  /// Analyzes many product images with bounded concurrency so visual search
  /// covers a wide catalog without freezing the UI.
  Future<void> warmProductImages(
    Iterable<String?> imageUrls, {
    bool downloadIfMissing = false,
    int maxImages = 80,
    int concurrency = 6,
  }) async {
    if (kIsWeb) return;
    final queue = imageUrls
        .whereType<String>()
        .map((u) => u.trim())
        .where((u) => u.isNotEmpty && !_productFeatureCache.containsKey(u))
        .toSet()
        .take(maxImages)
        .toList();
    if (queue.isEmpty) return;

    var cursor = 0;
    Future<void> worker() async {
      while (cursor < queue.length) {
        final url = queue[cursor++];
        await _getOrComputeFeatures(url, downloadIfMissing: downloadIfMissing);
      }
    }

    await Future.wait(
      List.generate(math.min(concurrency, queue.length), (_) => worker()),
    );
  }

  /// Computes cosine similarity (0.0 .. 1.0) between two histograms or vectors.
  double compareHistograms(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 0.0;
    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA <= 1e-9 || normB <= 1e-9) return 0.0;
    return (dot / (math.sqrt(normA) * math.sqrt(normB))).clamp(0.0, 1.0);
  }

  double _histogramIntersection(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 0.0;
    var sum = 0.0;
    for (var i = 0; i < a.length; i++) {
      sum += math.min(a[i], b[i]);
    }
    return sum.clamp(0.0, 1.0);
  }

  /// Image-to-image perceptual similarity (0..1) combining color distribution,
  /// spatial color zones, garment silhouette, texture orientation, pattern, and proportions.
  double _compareFeatures(_ImageFeatures a, _ImageFeatures b) {
    final colorSim = compareHistograms(a.colorHistogram, b.colorHistogram);
    final hasShape = a.shape.isNotEmpty && b.shape.isNotEmpty;
    final hasEdges = a.edges.isNotEmpty && b.edges.isNotEmpty;
    if (!hasShape && !hasEdges) return colorSim;

    final shapeSim = hasShape ? compareHistograms(a.shape, b.shape) : colorSim;
    final hasSpatial = a.spatialColors.isNotEmpty && b.spatialColors.isNotEmpty;
    final layoutSim = hasSpatial
        ? compareHistograms(a.spatialColors, b.spatialColors)
        : colorSim;

    var textureSim = hasEdges ? _histogramIntersection(a.edges, b.edges) : 0.5;
    final maxDensity = math.max(a.edgeDensity, b.edgeDensity);
    if (maxDensity > 1e-6) {
      final densitySim = 1.0 - (a.edgeDensity - b.edgeDensity).abs() / maxDensity;
      textureSim = textureSim * 0.6 + densitySim * 0.4;
    }
    final patternBonus = a.pattern == b.pattern ? 0.04 : 0.0;
    final aspectSim =
        1.0 -
        (math.log(math.max(a.objectAspect, 0.05) / math.max(b.objectAspect, 0.05)))
                .abs()
                .clamp(0.0, 1.0);

    return (colorSim * 0.38 +
            layoutSim * 0.16 +
            shapeSim * 0.21 +
            textureSim * 0.13 +
            aspectSim * 0.08 +
            patternBonus)
        .clamp(0.0, 1.0);
  }

  /// Scores (0..1) how well a product matches the visual query using real
  /// image similarity (checked across [productImageUrls] or [productImageUrl])
  /// plus color-name and garment-keyword agreement with seller metadata.
  double scoreTextAndColorMetadata({
    required VisualSearchQuery query,
    required Iterable<String> productColors,
    required String productName,
    String? productDescription,
    String? categoryName,
    String? productImageUrl,
    Iterable<String> productImageUrls = const [],
  }) {
    final prodColors = productColors
        .where((c) => c.trim().isNotEmpty)
        .toList(growable: false);
    final searchableText =
        '$productName ${productDescription ?? ''} ${categoryName ?? ''}';

    // ---- Metadata agreement (color names via synonym groups + keywords) ----
    var meta = 0.0;
    final primary = query.primaryColorName;
    if (primary.isNotEmpty) {
      if (prodColors.any((c) => areSearchTermsEquivalent(c, primary))) {
        meta += 0.58;
      } else if (matchesSearchTokens(primary, [searchableText])) {
        meta += 0.44;
      }
    }
    for (final sec in query.secondaryColorNames) {
      if (prodColors.any((c) => areSearchTermsEquivalent(c, sec))) {
        meta += 0.18;
        break;
      }
    }
    final garmentKeywords = query.effectiveKeywords;
    var garmentMatched = false;
    for (final kw in garmentKeywords) {
      if (matchesSearchTokens(kw, [searchableText])) {
        meta += 0.34;
        garmentMatched = true;
        break;
      }
    }
    // If the user explicitly selected a garment type and the product doesn't
    // match it at all, strongly penalize cross-category false positives.
    if (query.selectedGarmentType != null &&
        query.selectedGarmentType!.trim().isNotEmpty &&
        !garmentMatched) {
      meta *= 0.35;
    }
    meta = meta.clamp(0.0, 1.0);

    if (query.histogram.isEmpty) return meta;

    // ---- True image similarity across all cached images of this product ----
    _ImageFeatures? bestCached;
    var bestRaw = -1.0;
    final candidates = <String>{
      if (productImageUrl != null && productImageUrl.trim().isNotEmpty)
        productImageUrl.trim(),
      for (final u in productImageUrls)
        if (u.trim().isNotEmpty) u.trim(),
    };
    for (final url in candidates) {
      final cached = _productFeatureCache[url];
      if (cached == null) continue;
      final sim = _compareFeatures(query._features, cached);
      if (sim > bestRaw) {
        bestRaw = sim;
        bestCached = cached;
      }
    }
    if (bestCached == null) return meta;

    // Unrelated garments typically score ~0.35..0.55; stretch the useful range.
    final visual = ((bestRaw - 0.38) / 0.52).clamp(0.0, 1.0);
    final imageColorsAgree = bestCached.colors.isNotEmpty &&
        primary.isNotEmpty &&
        bestCached.colors.any((c) => areSearchTermsEquivalent(c, primary));

    var combined =
        visual * 0.62 + meta * 0.28 + (imageColorsAgree ? 0.1 : 0.0);
    if (query.selectedGarmentType != null &&
        query.selectedGarmentType!.trim().isNotEmpty &&
        !garmentMatched) {
      combined *= 0.45;
    }
    return math.max(combined, meta * 0.85).clamp(0.0, 1.0);
  }
}

// =============================================================================
// Top-level isolate functions for fast off-main-thread image analysis
// =============================================================================

const int _kGrid = 64;

Uint8List? _cropImageIsolate(Map<String, dynamic> input) {
  final bytes = input['bytes'] as Uint8List;
  final crop = (input['crop'] as List).cast<double>();
  if (crop.length != 4) return null;

  final decoded = img.decodeImage(bytes);
  if (decoded == null || decoded.width < 4 || decoded.height < 4) return null;

  final x = (crop[0] * decoded.width).round().clamp(0, decoded.width - 2);
  final y = (crop[1] * decoded.height).round().clamp(0, decoded.height - 2);
  final r = (crop[2] * decoded.width).round().clamp(x + 2, decoded.width);
  final b = (crop[3] * decoded.height).round().clamp(y + 2, decoded.height);

  final cropped = img.copyCrop(
    decoded,
    x: x,
    y: y,
    width: r - x,
    height: b - y,
  );
  // Keep preview crisp yet lightweight for UI & ONNX cutout.
  final bounded = (cropped.width > 640 || cropped.height > 640)
      ? img.copyResize(
          cropped,
          width: cropped.width >= cropped.height ? 640 : null,
          height: cropped.height > cropped.width ? 640 : null,
          interpolation: img.Interpolation.linear,
        )
      : cropped;
  return Uint8List.fromList(img.encodeJpg(bounded, quality: 88));
}

Map<String, dynamic> _analyzeImageIsolate(Map<String, dynamic> input) {
  final bytes = input['bytes'] as Uint8List;
  final hint = (input['hint'] as String? ?? '').toLowerCase();

  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    return {
      'primaryColorName': 'أسود',
      'secondaryColorNames': const <String>[],
      'primarySwatch': 0xFF18181B,
      'histogram': List<double>.filled(64, 0.0),
      'shape': const <double>[],
      'edges': const <double>[],
      'edgeDensity': 0.0,
      'spatialColors': const <double>[],
      'objectAspect': 1.0,
      'aspectRatio': 1.0,
      'pattern': VisualPatternType.plain.name,
      'compactVector': List<double>.filled(40, 0.0),
      'keywords': _extractKeywordsFromHint(hint),
    };
  }

  final aspectRatio = decoded.height > 0 ? decoded.width / decoded.height : 1.0;

  // Resize to 64x64 for fast, noise-free perceptual analysis.
  final resized = img.copyResize(
    decoded,
    width: _kGrid,
    height: _kGrid,
    interpolation: img.Interpolation.average,
  );

  final n = _kGrid * _kGrid;
  final rs = Float64List(n);
  final gs = Float64List(n);
  final bs = Float64List(n);
  final alpha = Float64List(n);
  var transparentCount = 0;
  for (var y = 0; y < _kGrid; y++) {
    for (var x = 0; x < _kGrid; x++) {
      final p = resized.getPixel(x, y);
      final i = y * _kGrid + x;
      rs[i] = p.r.toDouble();
      gs[i] = p.g.toDouble();
      bs[i] = p.b.toDouble();
      alpha[i] = resized.hasAlpha ? p.a.toDouble() : 255.0;
      if (alpha[i] < 40) transparentCount++;
    }
  }
  final hasAlphaCutout = transparentCount >= n * 0.08;

  // ---- Background estimation from the outer border ----
  var borderR = 0.0, borderG = 0.0, borderB = 0.0;
  var borderCount = 0;
  for (var y = 0; y < _kGrid; y++) {
    for (var x = 0; x < _kGrid; x++) {
      if (x < 4 || x >= _kGrid - 4 || y < 4 || y >= _kGrid - 4) {
        final i = y * _kGrid + x;
        if (alpha[i] < 40) continue;
        borderR += rs[i];
        borderG += gs[i];
        borderB += bs[i];
        borderCount++;
      }
    }
  }
  if (borderCount > 0) {
    borderR /= borderCount;
    borderG /= borderCount;
    borderB /= borderCount;
  }
  var borderVar = 0.0;
  if (borderCount > 0) {
    for (var y = 0; y < _kGrid; y++) {
      for (var x = 0; x < _kGrid; x++) {
        if (x < 4 || x >= _kGrid - 4 || y < 4 || y >= _kGrid - 4) {
          final i = y * _kGrid + x;
          if (alpha[i] < 40) continue;
          final dr = rs[i] - borderR, dg = gs[i] - borderG, db = bs[i] - borderB;
          borderVar += dr * dr + dg * dg + db * db;
        }
      }
    }
    borderVar = math.sqrt(borderVar / borderCount);
  }
  // A uniform (studio) border lets us segment the garment reliably.
  final uniformBackground = !hasAlphaCutout && borderCount > 0 && borderVar < 38.0;

  // ---- Lighting / White-Balance Normalization ----
  // Corrects warm indoor yellow/cool blue lighting casts without distorting
  // vivid garments on studio or transparent backgrounds.
  _applyGentleWhiteBalance(
    rs: rs,
    gs: gs,
    bs: bs,
    alpha: alpha,
    hasAlphaCutout: hasAlphaCutout,
    uniformBackground: uniformBackground,
    borderR: borderR,
    borderG: borderG,
    borderB: borderB,
  );

  // Recompute border mean after white balance for accurate foreground masking.
  if (uniformBackground && borderCount > 0) {
    borderR = 0.0;
    borderG = 0.0;
    borderB = 0.0;
    for (var y = 0; y < _kGrid; y++) {
      for (var x = 0; x < _kGrid; x++) {
        if (x < 4 || x >= _kGrid - 4 || y < 4 || y >= _kGrid - 4) {
          final i = y * _kGrid + x;
          if (alpha[i] < 40) continue;
          borderR += rs[i];
          borderG += gs[i];
          borderB += bs[i];
        }
      }
    }
    borderR /= borderCount;
    borderG /= borderCount;
    borderB /= borderCount;
  }

  // ---- Foreground mask ----
  final fg = Float64List(n);
  var fgCount = 0;
  for (var y = 0; y < _kGrid; y++) {
    for (var x = 0; x < _kGrid; x++) {
      final i = y * _kGrid + x;
      if (alpha[i] < 40) continue;
      if (hasAlphaCutout) {
        fg[i] = (alpha[i] / 255.0).clamp(0.0, 1.0);
        if (fg[i] >= 0.75) fgCount++;
        continue;
      }
      if (!uniformBackground) {
        // Real-world camera photos have cluttered borders; focus strongly on
        // the central garment oval so walls/tables don't bias colors or box.
        final nx = (x - _kGrid / 2.0) / (_kGrid / 2.0);
        final ny = (y - _kGrid / 2.0) / (_kGrid / 2.0);
        final r2 = nx * nx + ny * ny;
        fg[i] = r2 <= 0.52 ? 1.0 : math.max(0.08, 1.0 - (r2 - 0.52) * 1.15);
        continue;
      }
      final dr = rs[i] - borderR, dg = gs[i] - borderG, db = bs[i] - borderB;
      final dist = math.sqrt(dr * dr + dg * dg + db * db);
      if (dist >= 30.0) {
        fg[i] = 1.0;
        fgCount++;
      } else if (dist >= 18.0) {
        fg[i] = 0.4;
      }
    }
  }
  // Garment fills the whole frame (border is the garment itself): use central focus.
  if (uniformBackground && fgCount < n * 0.06) {
    for (var i = 0; i < n; i++) {
      if (alpha[i] >= 40) fg[i] = 1.0;
    }
  }

  // ---- Bounding box of the foreground ----
  var minX = _kGrid, minY = _kGrid, maxX = -1, maxY = -1;
  for (var y = 0; y < _kGrid; y++) {
    for (var x = 0; x < _kGrid; x++) {
      if (fg[y * _kGrid + x] >= 0.75) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < minX || maxY < minY) {
    minX = 0;
    minY = 0;
    maxX = _kGrid - 1;
    maxY = _kGrid - 1;
  }
  final boxW = (maxX - minX + 1).toDouble();
  final boxH = (maxY - minY + 1).toDouble();
  final cx = (minX + maxX) / 2.0;
  final cy = (minY + maxY) / 2.0;

  // ---- Perceptual CIE Lab color naming + 64-bin HSV histogram ----
  final colorWeights = <String, double>{
    for (final proto in _kFashionColorPrototypes) proto.nameAr: 0.0,
  };
  final histogram = List<double>.filled(64, 0.0);

  for (var y = minY; y <= maxY; y++) {
    for (var x = minX; x <= maxX; x++) {
      final i = y * _kGrid + x;
      final f = fg[i];
      if (f <= 0) continue;
      final r = rs[i], g = gs[i], b = bs[i];

      // Center weighting relative to the garment box.
      final dx = (x - cx) / math.max(boxW / 2.0, 1.0);
      final dy = (y - cy) / math.max(boxH / 2.0, 1.0);
      final centerWeight = math.max(0.3, 1.0 - (dx * dx + dy * dy) * 0.6);
      final weight = centerWeight * f;

      final closest = _findClosestColorPrototypeLab(r, g, b);
      colorWeights[closest.nameAr] = (colorWeights[closest.nameAr] ?? 0.0) + weight;
      histogram[_hsvBin(r, g, b)] += weight;
    }
  }
  _l2Normalize(histogram);

  // ---- Silhouette (8x8), spatial RGB layout (3x3x3), & 2x2 Lab spatial ----
  final shape = List<double>.filled(64, 0.0);
  final shapeCounts = List<double>.filled(64, 0.0);
  final spatialColors = List<double>.filled(27, 0.0);
  final spatialWeights = List<double>.filled(9, 0.0);
  final labGrid = List<double>.filled(12, 0.0);
  final labGridWeights = List<double>.filled(4, 0.0);
  var fgFillSum = 0.0;
  var fgFillCount = 0.0;
  var upperFg = 0.0;
  var lowerFg = 0.0;

  for (var y = minY; y <= maxY; y++) {
    for (var x = minX; x <= maxX; x++) {
      final f = fg[y * _kGrid + x];
      fgFillSum += f;
      fgFillCount += 1.0;
      if (y <= cy) {
        upperFg += f;
      } else {
        lowerFg += f;
      }

      final gx = (((x - minX) / boxW) * 8).floor().clamp(0, 7);
      final gy = (((y - minY) / boxH) * 8).floor().clamp(0, 7);
      final cell = gy * 8 + gx;
      shape[cell] += f;
      shapeCounts[cell] += 1.0;

      if (f > 0) {
        final sx = (((x - minX) / boxW) * 3).floor().clamp(0, 2);
        final sy = (((y - minY) / boxH) * 3).floor().clamp(0, 2);
        final sCell = sy * 3 + sx;
        final idx = y * _kGrid + x;
        spatialColors[sCell * 3] += rs[idx] * f;
        spatialColors[sCell * 3 + 1] += gs[idx] * f;
        spatialColors[sCell * 3 + 2] += bs[idx] * f;
        spatialWeights[sCell] += f;

        final qx = (((x - minX) / boxW) * 2).floor().clamp(0, 1);
        final qy = (((y - minY) / boxH) * 2).floor().clamp(0, 1);
        final qCell = qy * 2 + qx;
        final (lVal, aVal, bVal) = _rgbToLab(rs[idx], gs[idx], bs[idx]);
        labGrid[qCell * 3] += (lVal / 100.0) * f;
        labGrid[qCell * 3 + 1] += ((aVal + 128.0) / 255.0) * f;
        labGrid[qCell * 3 + 2] += ((bVal + 128.0) / 255.0) * f;
        labGridWeights[qCell] += f;
      }
    }
  }
  for (var i = 0; i < 64; i++) {
    if (shapeCounts[i] > 0) shape[i] /= shapeCounts[i];
  }
  for (var c = 0; c < 9; c++) {
    final w = spatialWeights[c];
    if (w > 1e-6) {
      spatialColors[c * 3] /= w * 255.0;
      spatialColors[c * 3 + 1] /= w * 255.0;
      spatialColors[c * 3 + 2] /= w * 255.0;
    }
  }
  for (var q = 0; q < 4; q++) {
    final w = labGridWeights[q];
    if (w > 1e-6) {
      labGrid[q * 3] /= w;
      labGrid[q * 3 + 1] /= w;
      labGrid[q * 3 + 2] /= w;
    }
  }
  _l2Normalize(shape);
  _l2Normalize(spatialColors);
  _l2Normalize(labGrid);

  // ---- Texture & Pattern: Sobel gradient orientation histogram ----
  final lum = Float64List(n);
  for (var i = 0; i < n; i++) {
    lum[i] = 0.299 * rs[i] + 0.587 * gs[i] + 0.114 * bs[i];
  }
  final edges = List<double>.filled(8, 0.0);
  var magSum = 0.0;
  var magCount = 0;
  for (var y = math.max(minY, 1); y <= math.min(maxY, _kGrid - 2); y++) {
    for (var x = math.max(minX, 1); x <= math.min(maxX, _kGrid - 2); x++) {
      final i = y * _kGrid + x;
      // Measure interior fabric texture only (exclude garment-vs-background border)
      if (fg[i] < 0.75 ||
          fg[(y - 1) * _kGrid + x] < 0.75 ||
          fg[(y + 1) * _kGrid + x] < 0.75 ||
          fg[y * _kGrid + (x - 1)] < 0.75 ||
          fg[y * _kGrid + (x + 1)] < 0.75) {
        continue;
      }
      double l(int xx, int yy) => lum[yy * _kGrid + xx];
      final gxv = -l(x - 1, y - 1) - 2 * l(x - 1, y) - l(x - 1, y + 1) +
          l(x + 1, y - 1) + 2 * l(x + 1, y) + l(x + 1, y + 1);
      final gyv = -l(x - 1, y - 1) - 2 * l(x, y - 1) - l(x + 1, y - 1) +
          l(x - 1, y + 1) + 2 * l(x, y + 1) + l(x + 1, y + 1);
      final mag = math.sqrt(gxv * gxv + gyv * gyv);
      magSum += mag;
      magCount++;
      if (mag < 24) continue;
      var angle = math.atan2(gyv, gxv); // -pi..pi
      if (angle < 0) angle += math.pi; // orientation 0..pi
      final bin = ((angle / math.pi) * 8).floor().clamp(0, 7);
      edges[bin] += mag;
    }
  }
  final edgeTotal = edges.fold<double>(0.0, (s, v) => s + v);
  if (edgeTotal > 1e-9) {
    for (var i = 0; i < 8; i++) {
      edges[i] /= edgeTotal;
    }
  }
  final edgeDensity = magCount > 0 ? (magSum / magCount) / 255.0 : 0.0;
  final pattern = _classifyPattern(edgeDensity, edges);

  // ---- Compact 40-float vector for fast Supabase server-side visual RPC ----
  final objectAspect = boxH > 0 ? boxW / boxH : 1.0;
  final fillRatio = fgFillCount > 0 ? (fgFillSum / fgFillCount).clamp(0.0, 1.0) : 0.5;
  final upperRatio = (upperFg + lowerFg) > 1e-6
      ? (upperFg / (upperFg + lowerFg)).clamp(0.0, 1.0)
      : 0.5;
  final compactVector = _buildCompactVector(
    histogram64: histogram,
    labGrid12: labGrid,
    edges8: edges,
    edgeDensity: edgeDensity,
    objectAspect: objectAspect,
    fillRatio: fillRatio,
    upperRatio: upperRatio,
  );

  // ---- Dominant colors ----
  final sortedColors = colorWeights.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final totalWeight = sortedColors.fold<double>(0.0, (s, e) => s + e.value);
  final primaryName = sortedColors.isNotEmpty && sortedColors.first.value > 0
      ? sortedColors.first.key
      : 'أسود';

  final secondaryNames = <String>[];
  if (totalWeight > 0) {
    for (var i = 1; i < sortedColors.length && secondaryNames.length < 2; i++) {
      if (sortedColors[i].value / totalWeight >= 0.14) {
        secondaryNames.add(sortedColors[i].key);
      }
    }
  }

  final proto = _kFashionColorPrototypes.firstWhere(
    (c) => c.nameAr == primaryName,
    orElse: () => _kFashionColorPrototypes.first,
  );

  return {
    'primaryColorName': primaryName,
    'secondaryColorNames': secondaryNames,
    'primarySwatch': proto.swatch.toARGB32(),
    'histogram': histogram,
    'shape': shape,
    'edges': edges,
    'edgeDensity': edgeDensity,
    'spatialColors': spatialColors,
    'objectAspect': objectAspect,
    'aspectRatio': aspectRatio,
    'pattern': pattern.name,
    'compactVector': compactVector,
    'keywords': _extractKeywordsFromHint(hint),
  };
}

/// Applies safe, damped lighting normalization so yellow/blue indoor light
/// casts don't shift white/beige/navy garments into wrong colors.
void _applyGentleWhiteBalance({
  required Float64List rs,
  required Float64List gs,
  required Float64List bs,
  required Float64List alpha,
  required bool hasAlphaCutout,
  required bool uniformBackground,
  required double borderR,
  required double borderG,
  required double borderB,
}) {
  if (hasAlphaCutout) return; // Studio cutout already clean; preserve exact hue.

  var gainR = 1.0;
  var gainG = 1.0;
  var gainB = 1.0;

  if (uniformBackground) {
    // Use bright near-neutral studio wall/paper as white reference.
    final maxB = math.max(borderR, math.max(borderG, borderB));
    final minB = math.min(borderR, math.min(borderG, borderB));
    final sat = maxB > 1.0 ? (maxB - minB) / maxB : 0.0;
    if (maxB >= 145.0 && sat <= 0.22) {
      final avg = (borderR + borderG + borderB) / 3.0;
      if (borderR > 20 && borderG > 20 && borderB > 20) {
        gainR = (1.0 + ((avg / borderR) - 1.0) * 0.65).clamp(0.84, 1.18);
        gainG = (1.0 + ((avg / borderG) - 1.0) * 0.65).clamp(0.84, 1.18);
        gainB = (1.0 + ((avg / borderB) - 1.0) * 0.65).clamp(0.84, 1.18);
      }
    }
  } else {
    // Cluttered camera photo: very gentle damped Gray-World balance on midtones.
    var sumR = 0.0, sumG = 0.0, sumB = 0.0;
    var count = 0;
    for (var i = 0; i < rs.length; i++) {
      if (alpha[i] < 40) continue;
      final lum = 0.299 * rs[i] + 0.587 * gs[i] + 0.114 * bs[i];
      if (lum < 25 || lum > 240) continue;
      sumR += rs[i];
      sumG += gs[i];
      sumB += bs[i];
      count++;
    }
    if (count > 200) {
      final meanR = sumR / count;
      final meanG = sumG / count;
      final meanB = sumB / count;
      final gray = (meanR + meanG + meanB) / 3.0;
      if (meanR > 25 && meanG > 25 && meanB > 25) {
        gainR = (1.0 + ((gray / meanR) - 1.0) * 0.35).clamp(0.88, 1.14);
        gainG = (1.0 + ((gray / meanG) - 1.0) * 0.35).clamp(0.88, 1.14);
        gainB = (1.0 + ((gray / meanB) - 1.0) * 0.35).clamp(0.88, 1.14);
      }
    }
  }

  if ((gainR - 1.0).abs() < 0.015 &&
      (gainG - 1.0).abs() < 0.015 &&
      (gainB - 1.0).abs() < 0.015) {
    return;
  }

  for (var i = 0; i < rs.length; i++) {
    if (alpha[i] < 40) continue;
    rs[i] = (rs[i] * gainR).clamp(0.0, 255.0);
    gs[i] = (gs[i] * gainG).clamp(0.0, 255.0);
    bs[i] = (bs[i] * gainB).clamp(0.0, 255.0);
  }
}

VisualPatternType _classifyPattern(double edgeDensity, List<double> edges) {
  if (edgeDensity < 0.15) return VisualPatternType.plain;
  final axisEnergy = edges.length >= 8
      ? (edges[0] + edges[4]) // horizontal/vertical dominant stripes
      : 0.0;
  final maxBin = edges.isEmpty ? 0.0 : edges.reduce(math.max);
  if (axisEnergy >= 0.56 || maxBin >= 0.42) {
    return VisualPatternType.striped;
  }
  if (edgeDensity >= 0.19) {
    return VisualPatternType.patterned;
  }
  return VisualPatternType.plain;
}

List<double> _buildCompactVector({
  required List<double> histogram64,
  required List<double> labGrid12,
  required List<double> edges8,
  required double edgeDensity,
  required double objectAspect,
  required double fillRatio,
  required double upperRatio,
}) {
  // 16 color bins: 4 achromatic + 12 folded chromatic hue buckets
  final color16 = List<double>.filled(16, 0.0);
  if (histogram64.length == 64) {
    for (var i = 0; i < 4; i++) {
      color16[i] = histogram64[i];
    }
    for (var h = 0; h < 15; h++) {
      final target = 4 + ((h * 12) ~/ 15).clamp(0, 11);
      final base = 4 + h * 4;
      color16[target] += histogram64[base] +
          histogram64[base + 1] +
          histogram64[base + 2] +
          histogram64[base + 3];
    }
    _l2Normalize(color16);
  }

  final edgesNorm = List<double>.from(edges8);
  _l2Normalize(edgesNorm);

  final shapeScalars = <double>[
    (edgeDensity * 2.0).clamp(0.0, 1.0),
    (objectAspect / 2.5).clamp(0.0, 1.0),
    fillRatio,
    upperRatio,
  ];
  _l2Normalize(shapeScalars);

  final out = List<double>.filled(40, 0.0);
  for (var i = 0; i < 16; i++) {
    out[i] = color16[i] * 0.62;
  }
  for (var i = 0; i < 12; i++) {
    out[16 + i] = (i < labGrid12.length ? labGrid12[i] : 0.0) * 0.22;
  }
  for (var i = 0; i < 8; i++) {
    out[28 + i] = (i < edgesNorm.length ? edgesNorm[i] : 0.0) * 0.10;
  }
  for (var i = 0; i < 4; i++) {
    out[36 + i] = shapeScalars[i] * 0.06;
  }
  _l2Normalize(out);
  return out;
}

void _l2Normalize(List<double> v) {
  var norm = 0.0;
  for (final x in v) {
    norm += x * x;
  }
  norm = math.sqrt(norm);
  if (norm > 1e-9) {
    for (var i = 0; i < v.length; i++) {
      v[i] = v[i] / norm;
    }
  }
}

/// Converts sRGB (0..255) to perceptual CIE Lab (D65 illuminant).
(double, double, double) _rgbToLab(double r, double g, double b) {
  double linearize(double c) {
    final v = c / 255.0;
    return v <= 0.04045
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  final lr = linearize(r);
  final lg = linearize(g);
  final lb = linearize(b);

  final x = (lr * 0.4124564 + lg * 0.3575761 + lb * 0.1804375) / 0.95047;
  final y = (lr * 0.2126729 + lg * 0.7151522 + lb * 0.0721750);
  final z = (lr * 0.0193339 + lg * 0.1191920 + lb * 0.9503041) / 1.08883;

  double f(double t) =>
      t > 0.008856 ? math.pow(t, 1.0 / 3.0).toDouble() : (7.787 * t) + 16.0 / 116.0;

  final fx = f(x);
  final fy = f(y);
  final fz = f(z);

  final l = (116.0 * fy) - 16.0;
  final a = 500.0 * (fx - fy);
  final bv = 200.0 * (fy - fz);
  return (l, a, bv);
}

/// 64 bins: 4 achromatic (black, dark gray, light gray, white) +
/// 15 hues x 4 (saturation low/high x value low/high). Robust to lighting.
int _hsvBin(double r, double g, double b) {
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final delta = maxC - minC;
  final v = maxC / 255.0;
  final s = maxC == 0 ? 0.0 : delta / maxC;

  if (v < 0.16) return 0;
  if (s < 0.14) {
    if (v < 0.45) return 1;
    if (v < 0.78) return 2;
    return 3;
  }

  double h;
  if (maxC == r) {
    h = 60.0 * (((g - b) / delta) % 6);
  } else if (maxC == g) {
    h = 60.0 * (((b - r) / delta) + 2);
  } else {
    h = 60.0 * (((r - g) / delta) + 4);
  }
  if (h < 0) h += 360;
  final hueBin = (h / 24.0).floor().clamp(0, 14);
  final satBin = s < 0.5 ? 0 : 1;
  final valBin = v < 0.6 ? 0 : 1;
  return 4 + hueBin * 4 + satBin * 2 + valBin;
}

_ColorPrototype _findClosestColorPrototypeLab(double r, double g, double b) {
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final delta = maxC - minC;
  final saturation = maxC == 0 ? 0.0 : delta / maxC;
  final value = maxC / 255.0;

  // Handle achromatic (black / white / gray) accurately first
  if (value < 0.17) {
    return _kFashionColorPrototypes[0]; // أسود
  }
  if (saturation < 0.11) {
    if (value > 0.82) return _kFashionColorPrototypes[1]; // أبيض
    return _kFashionColorPrototypes[2]; // رمادي
  }

  final (l, a, bv) = _rgbToLab(r, g, b);
  _ColorPrototype best = _kFashionColorPrototypes.first;
  var bestDistSq = double.infinity;

  for (var i = 0; i < _kFashionColorPrototypes.length; i++) {
    final (pl, pa, pb) = _kPrototypeLabs[i];
    final dl = l - pl;
    final da = a - pa;
    final db = bv - pb;
    // Slight chromatic emphasis so dark navy/burgundy don't collapse to black.
    final distSq = (dl * dl * 0.85) + (da * da * 1.15) + (db * db * 1.15);
    if (distSq < bestDistSq) {
      bestDistSq = distSq;
      best = _kFashionColorPrototypes[i];
    }
  }
  return best;
}

List<String> _extractKeywordsFromHint(String hint) {
  if (hint.isEmpty) return const [];
  const dict = <String, String>{
    'shirt': 'قميص',
    'tshirt': 'تيشيرت',
    'jacket': 'جاكيت',
    'coat': 'معطف',
    'dress': 'فستان',
    'pants': 'بنطلون',
    'jeans': 'جينز',
    'hoodie': 'هودي',
    'abaya': 'عباية',
    'suit': 'بدلة',
    'skirt': 'تنورة',
    'shoe': 'حذاء',
    'sneaker': 'حذاء',
    'boot': 'حذاء',
    'bag': 'حقيبة',
    'pajama': 'بيجامة',
    'blouse': 'بلوزة',
    'sweater': 'كنزة',
    'قميص': 'قميص',
    'تيشيرت': 'تيشيرت',
    'جاكيت': 'جاكيت',
    'فستان': 'فستان',
    'بنطلون': 'بنطلون',
    'جينز': 'جينز',
    'هودي': 'هودي',
    'عباية': 'عباية',
    'حذاء': 'حذاء',
    'حقيبة': 'حقيبة',
  };
  final found = <String>[];
  for (final entry in dict.entries) {
    if (hint.contains(entry.key) && !found.contains(entry.value)) {
      found.add(entry.value);
    }
  }
  return found;
}
