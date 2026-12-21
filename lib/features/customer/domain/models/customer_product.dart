import '../../../../core/l10n/auto_translate_service.dart';

class ProductVariant {
  const ProductVariant({
    required this.id,
    required this.productId,
    required this.color,
    required this.size,
    required this.stock,
    required this.isActive,
  });

  factory ProductVariant.fromMap(Map<String, dynamic> map) {
    return ProductVariant(
      id: map['id']?.toString() ?? '',
      productId: map['product_id']?.toString() ?? '',
      color: map['color']?.toString() ?? '',
      size: map['size']?.toString() ?? '',
      stock: (map['stock'] as num?)?.toInt() ?? 0,
      isActive: map['is_active'] as bool? ?? true,
    );
  }

  final String id;
  final String productId;
  final String color;
  final String size;
  final int stock;
  final bool isActive;
}

class ProductImage {
  const ProductImage({
    required this.id,
    required this.productId,
    required this.filePath,
    required this.kind,
    required this.sortOrder,
  });

  factory ProductImage.fromMap(Map<String, dynamic> map) {
    return ProductImage(
      id: map['id']?.toString() ?? '',
      productId: map['product_id']?.toString() ?? '',
      filePath: map['file_path']?.toString() ?? '',
      kind: map['kind']?.toString() ?? 'gallery',
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final String productId;
  final String filePath;
  final String kind;
  final int sortOrder;
}

class ProductReview {
  const ProductReview({
    required this.id,
    required this.productId,
    required this.customerId,
    required this.customerName,
    required this.rating,
    this.comment,
    required this.createdAt,
  });

  factory ProductReview.fromMap(Map<String, dynamic> map) {
    return ProductReview(
      id: map['id']?.toString() ?? '',
      productId: map['product_id']?.toString() ?? '',
      customerId: map['customer_id']?.toString() ?? '',
      customerName: map['customer_name']?.toString() ?? 'عميل',
      rating: (map['rating'] as num?)?.toInt() ?? 5,
      comment: map['comment']?.toString(),
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  final String id;
  final String productId;
  final String customerId;
  final String customerName;
  final int rating;
  final String? comment;
  final DateTime createdAt;
}

class CustomerProduct {
  const CustomerProduct({
    required this.id,
    required this.shopId,
    required this.shopName,
    this.shopNameEn,
    this.categoryId,
    this.categoryName,
    this.categoryNameEn,
    required this.name,
    this.nameEn,
    this.description,
    this.descriptionEn,
    required this.price,
    this.originalPrice,
    this.discountAmount = 0,
    this.discountPercent = 0,
    this.offerTitle,
    this.offerTitleEn,
    this.offerStartsAt,
    this.offerEndsAt,
    required this.status,
    required this.variants,
    required this.images,
    this.ratingAvg = 5.0,
    this.ratingCount = 0,
    this.viewsCount = 0,
    this.purchasesCount = 0,
    this.isTrending = false,
    this.isFavorite = false,
    this.details = const {},
    this.stockOverride,
    this.colorsOverride,
    this.sizesOverride,
    this.isSummaryOnly = false,
  });

  /// Parses an ultra-lightweight catalog feed row returned by
  /// `public.get_products_feed_lite` / `public.get_home_bootstrap`.
  factory CustomerProduct.fromLiteFeedMap(Map<String, dynamic> map) {
    final pid = map['id']?.toString() ?? '';
    final cover = map['cover_image']?.toString().trim();
    final imagesList = (cover != null && cover.isNotEmpty)
        ? <ProductImage>[
            ProductImage(
              id: '${pid}_cover',
              productId: pid,
              filePath: cover,
              kind: 'gallery',
              sortOrder: 0,
            ),
          ]
        : const <ProductImage>[];

    final rawColors = map['available_colors'];
    final colors = rawColors is List
        ? rawColors
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toSet()
        : const <String>{};

    final rawSizes = map['available_sizes'];
    final sizes = rawSizes is List
        ? rawSizes
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toSet()
        : const <String>{};

    final parsedPrice = (map['price'] as num?)?.toDouble() ?? 0.0;
    final parsedOriginal = (map['original_price'] as num?)?.toDouble();
    final colDiscountAmount = (map['discount_amount'] as num?)?.toDouble();
    final parsedDiscountAmount =
        (colDiscountAmount != null && colDiscountAmount > 0)
        ? colDiscountAmount
        : (parsedOriginal != null && parsedOriginal > parsedPrice
              ? parsedOriginal - parsedPrice
              : 0.0);

    final colDiscountPercent = (map['discount_percent'] as num?)?.toInt();
    final parsedDiscountPercent =
        (colDiscountPercent != null && colDiscountPercent > 0)
        ? colDiscountPercent
        : (parsedOriginal != null &&
                  parsedOriginal > parsedPrice &&
                  parsedOriginal > 0
              ? ((parsedOriginal - parsedPrice) / parsedOriginal * 100).round()
              : 0);
    final parsedOfferTitle = (map['offer_title'] as String?)?.trim();
    final parsedOfferStartsAt = DateTime.tryParse(
      map['offer_starts_at']?.toString() ?? '',
    )?.toLocal();
    final parsedOfferEndsAt = DateTime.tryParse(
      map['offer_ends_at']?.toString() ?? '',
    )?.toLocal();

    return CustomerProduct(
      id: pid,
      shopId: map['shop_id']?.toString() ?? '',
      shopName: map['shop_name']?.toString() ?? 'متجر أزياء',
      shopNameEn: map['shop_name_en']?.toString(),
      categoryId: map['category_id']?.toString(),
      categoryName: map['category_name']?.toString(),
      categoryNameEn: map['category_name_en']?.toString(),
      name: map['name']?.toString() ?? '',
      nameEn: map['name_en']?.toString(),
      price: parsedPrice,
      originalPrice: parsedOriginal,
      discountAmount: parsedDiscountAmount,
      discountPercent: parsedDiscountPercent,
      offerTitle: parsedOfferTitle?.isEmpty ?? true ? null : parsedOfferTitle,
      offerTitleEn: (map['offer_title_en'] as String?)?.trim().isEmpty == true
          ? null
          : (map['offer_title_en'] as String?)?.trim(),
      offerStartsAt: parsedOfferStartsAt,
      offerEndsAt: parsedOfferEndsAt,
      status: map['status']?.toString() ?? 'published',
      variants: const <ProductVariant>[],
      images: imagesList,
      ratingAvg: (map['rating_avg'] as num?)?.toDouble() ?? 5.0,
      ratingCount: (map['rating_count'] as num?)?.toInt() ?? 0,
      viewsCount: (map['views_count'] as num?)?.toInt() ?? 0,
      purchasesCount: (map['purchases_count'] as num?)?.toInt() ?? 0,
      isTrending: map['is_trending'] == true,
      isFavorite: map['is_favorite'] == true,
      stockOverride: (map['total_stock'] as num?)?.toInt() ?? 0,
      colorsOverride: colors,
      sizesOverride: sizes,
      isSummaryOnly: true,
    );
  }

  factory CustomerProduct.fromMap(
    Map<String, dynamic> map, {
    List<ProductVariant>? variants,
    List<ProductImage>? images,
    bool isFavorite = false,
    double ratingAvg = 5.0,
    int ratingCount = 0,
  }) {
    final detailsMap = Map<String, dynamic>.from(map['details'] as Map? ?? {});
    final parsedPrice = (map['price'] as num?)?.toDouble() ?? 0.0;
    final parsedOriginal =
        (map['original_price'] as num?)?.toDouble() ??
        (detailsMap['original_price'] as num?)?.toDouble();
    final colDiscountAmount = (map['discount_amount'] as num?)?.toDouble();
    final detDiscountAmount = (detailsMap['discount_amount'] as num?)
        ?.toDouble();
    final parsedDiscountAmount =
        (colDiscountAmount != null && colDiscountAmount > 0)
        ? colDiscountAmount
        : (detDiscountAmount != null && detDiscountAmount > 0)
        ? detDiscountAmount
        : (parsedOriginal != null && parsedOriginal > parsedPrice
              ? parsedOriginal - parsedPrice
              : 0.0);

    final colDiscountPercent = (map['discount_percent'] as num?)?.toInt();
    final detDiscountPercent = (detailsMap['discount_percent'] as num?)
        ?.toInt();
    final parsedDiscountPercent =
        (colDiscountPercent != null && colDiscountPercent > 0)
        ? colDiscountPercent
        : (detDiscountPercent != null && detDiscountPercent > 0)
        ? detDiscountPercent
        : (parsedOriginal != null &&
                  parsedOriginal > parsedPrice &&
                  parsedOriginal > 0
              ? ((parsedOriginal - parsedPrice) / parsedOriginal * 100).round()
              : 0);
    final parsedOfferTitle =
        (map['offer_title'] as String?)?.trim() ??
        (detailsMap['offer_title'] as String?)?.trim();
    final parsedOfferStartsAt = DateTime.tryParse(
      (map['offer_starts_at'] ?? detailsMap['offer_starts_at'])?.toString() ??
          '',
    )?.toLocal();
    final parsedOfferEndsAt = DateTime.tryParse(
      (map['offer_ends_at'] ?? detailsMap['offer_ends_at'])?.toString() ?? '',
    )?.toLocal();

    final activeVariants = (variants ?? const <ProductVariant>[])
        .where((v) => v.isActive)
        .toList();
    final liteStock = (detailsMap['_lite_total_stock'] as num?)?.toInt();
    final liteColors = detailsMap['_lite_colors'] is List
        ? (detailsMap['_lite_colors'] as List)
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toSet()
        : null;
    final liteSizes = detailsMap['_lite_sizes'] is List
        ? (detailsMap['_lite_sizes'] as List)
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toSet()
        : null;

    return CustomerProduct(
      id: map['id']?.toString() ?? '',
      shopId: map['shop_id']?.toString() ?? '',
      shopName: map['shop_name']?.toString() ?? 'متجر أزياء',
      shopNameEn: map['shop_name_en']?.toString(),
      categoryId: map['category_id']?.toString(),
      categoryName: map['category_name']?.toString(),
      categoryNameEn: map['category_name_en']?.toString(),
      name: map['name']?.toString() ?? '',
      nameEn: map['name_en']?.toString(),
      description: map['description']?.toString(),
      descriptionEn:
          map['description_en']?.toString() ??
          detailsMap['description_en']?.toString(),
      details: detailsMap,
      price: parsedPrice,
      originalPrice: parsedOriginal,
      discountAmount: parsedDiscountAmount,
      discountPercent: parsedDiscountPercent,
      offerTitle: parsedOfferTitle?.isEmpty ?? true ? null : parsedOfferTitle,
      offerTitleEn:
          (map['offer_title_en'] as String?)?.trim() ??
          (detailsMap['offer_title_en'] as String?)?.trim(),
      offerStartsAt: parsedOfferStartsAt,
      offerEndsAt: parsedOfferEndsAt,
      status: map['status']?.toString() ?? 'published',
      variants: activeVariants,
      images: List<ProductImage>.from(images ?? const [])
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
      ratingAvg: ratingAvg,
      ratingCount: ratingCount,
      viewsCount: (map['views_count'] as num?)?.toInt() ?? 0,
      purchasesCount: (map['purchases_count'] as num?)?.toInt() ?? 0,
      isTrending: map['is_trending'] == true,
      isFavorite: isFavorite,
      stockOverride: activeVariants.isEmpty ? liteStock : null,
      colorsOverride: activeVariants.isEmpty ? liteColors : null,
      sizesOverride: activeVariants.isEmpty ? liteSizes : null,
      isSummaryOnly: activeVariants.isEmpty && liteStock != null,
    );
  }

  final String id;
  final String shopId;
  final String shopName;
  final String? shopNameEn;
  final String? categoryId;
  final String? categoryName;
  final String? categoryNameEn;
  final String name;
  final String? nameEn;
  final String? description;
  final String? descriptionEn;
  final double price;
  final double? originalPrice;
  final double discountAmount;
  final int discountPercent;
  final String? offerTitle;
  final String? offerTitleEn;

  String get localizedName =>
      AutoTranslateService.localizedText(ar: name, en: nameEn);

  String? get localizedDescription => description == null
      ? null
      : AutoTranslateService.localizedText(
          ar: description!,
          en: descriptionEn,
        );

  String get localizedShopName =>
      AutoTranslateService.localizedText(ar: shopName, en: shopNameEn);

  String? get localizedCategoryName => categoryName == null
      ? null
      : AutoTranslateService.localizedText(
          ar: categoryName!,
          en: categoryNameEn,
        );

  String? get localizedOfferTitle => offerTitle == null
      ? null
      : AutoTranslateService.localizedText(ar: offerTitle!, en: offerTitleEn);
  final DateTime? offerStartsAt;
  final DateTime? offerEndsAt;
  final String status;
  final List<ProductVariant> variants;
  final List<ProductImage> images;
  final double ratingAvg;
  final int ratingCount;
  final int viewsCount;
  final int purchasesCount;
  final bool isTrending;
  final bool isFavorite;
  final Map<String, dynamic> details;
  final int? stockOverride;
  final Set<String>? colorsOverride;
  final Set<String>? sizesOverride;
  final bool isSummaryOnly;

  bool get isOfferExpired =>
      discountPercent > 0 &&
      offerEndsAt != null &&
      !offerEndsAt!.isAfter(DateTime.now());

  bool get isOfferScheduled =>
      discountPercent > 0 &&
      offerStartsAt != null &&
      offerStartsAt!.isAfter(DateTime.now()) &&
      !isOfferExpired;

  bool get hasOffer =>
      discountPercent > 0 &&
      originalPrice != null &&
      originalPrice! > 0 &&
      discountAmount > 0 &&
      !isOfferExpired &&
      !isOfferScheduled;

  double get effectivePrice {
    if (isOfferExpired && originalPrice != null && originalPrice! > 0) {
      return originalPrice!;
    }
    if (hasOffer && originalPrice != null && discountAmount > 0) {
      return (originalPrice! - discountAmount).clamp(0.01, originalPrice!);
    }
    return price;
  }

  String? get coverImage {
    for (final image in images) {
      if (image.kind == 'gallery') return image.filePath;
    }
    return images.firstOrNull?.filePath;
  }

  /// Ordered unique gallery image URLs for product card sliders.
  List<String> get galleryImages {
    final seen = <String>{};
    final result = <String>[];
    for (final image in images) {
      if (image.kind != 'gallery') continue;
      final url = image.filePath.trim();
      if (url.isNotEmpty && seen.add(url)) {
        result.add(url);
      }
    }
    if (result.isEmpty) {
      final cover = coverImage?.trim();
      if (cover != null && cover.isNotEmpty) {
        result.add(cover);
      }
    }
    return result;
  }

  String? get arImage {
    final ar = images.where((img) => img.kind == 'ar').toList();
    if (ar.isNotEmpty) return ar.first.filePath;
    return coverImage;
  }

  String? get arFrontImage {
    final ar = images.where((img) => img.kind == 'ar').toList();
    final front = ar
        .where((img) => !img.filePath.toLowerCase().contains('back'))
        .toList();
    if (front.isNotEmpty) return front.first.filePath;
    return arImage;
  }

  String? get arBackImage {
    final ar = images.where((img) => img.kind == 'ar').toList();
    final back = ar
        .where((img) => img.filePath.toLowerCase().contains('back'))
        .toList();
    if (back.isNotEmpty) return back.first.filePath;
    if (ar.length > 1) return ar[1].filePath;
    return null;
  }

  /// All valid front reference images (colors/styles) of this product for Try-On.
  List<String> get tryonReferenceImages {
    final candidates =
        images.where((image) {
          final uri = Uri.tryParse(image.filePath);
          final path = uri?.path.toLowerCase() ?? '';
          return uri?.scheme == 'https' &&
              (image.kind == 'ar' || image.kind == 'gallery') &&
              !RegExp(r'(^|[-_./])(back|rear)([-_./]|$)').hasMatch(path) &&
              !RegExp(r'\.(glb|gltf|fbx|deepar)$').hasMatch(path);
        }).toList()..sort((a, b) {
          final priority = (a.kind == 'ar' ? 0 : 1).compareTo(
            b.kind == 'ar' ? 0 : 1,
          );
          return priority != 0 ? priority : a.sortOrder.compareTo(b.sortOrder);
        });
    final seen = <String>{};
    return [
      for (final c in candidates)
        if (seen.add(c.filePath)) c.filePath,
    ];
  }

  /// Prefer an explicit front reference; never send a 3D asset or rear image.
  String? get tryonReferenceImage => tryonReferenceImages.firstOrNull;

  /// 3D Model file URL (.glb, .gltf, .deepar) for 3D Mesh AR Virtual Try-On
  String? get model3dUrl {
    final models = images.where((img) {
      final path = img.filePath.toLowerCase();
      return img.kind == '3d_model' ||
          path.endsWith('.glb') ||
          path.endsWith('.gltf') ||
          path.endsWith('.deepar') ||
          path.endsWith('.fbx');
    }).toList();
    if (models.isNotEmpty) return models.first.filePath;
    return null;
  }

  bool get has3dModel => model3dUrl != null && model3dUrl!.isNotEmpty;

  int get totalStock => variants.isNotEmpty
      ? variants.fold(0, (sum, v) => sum + v.stock)
      : (stockOverride ?? 0);

  Set<String> get availableColors => variants.isNotEmpty
      ? variants.where((v) => v.stock > 0).map((v) => v.color).toSet()
      : (colorsOverride ?? const <String>{});

  Set<String> get availableSizes => variants.isNotEmpty
      ? variants.where((v) => v.stock > 0).map((v) => v.size).toSet()
      : (sizesOverride ?? const <String>{});

  CustomerProduct copyWith({
    bool? isFavorite,
    double? ratingAvg,
    int? ratingCount,
    List<ProductImage>? images,
  }) {
    return CustomerProduct(
      id: id,
      shopId: shopId,
      shopName: shopName,
      shopNameEn: shopNameEn,
      categoryId: categoryId,
      categoryName: categoryName,
      categoryNameEn: categoryNameEn,
      name: name,
      nameEn: nameEn,
      description: description,
      descriptionEn: descriptionEn,
      details: details,
      price: price,
      originalPrice: originalPrice,
      discountAmount: discountAmount,
      discountPercent: discountPercent,
      offerTitle: offerTitle,
      offerTitleEn: offerTitleEn,
      offerStartsAt: offerStartsAt,
      offerEndsAt: offerEndsAt,
      status: status,
      variants: variants,
      images: images ?? this.images,
      ratingAvg: ratingAvg ?? this.ratingAvg,
      ratingCount: ratingCount ?? this.ratingCount,
      viewsCount: viewsCount,
      purchasesCount: purchasesCount,
      isTrending: isTrending,
      isFavorite: isFavorite ?? this.isFavorite,
      stockOverride: stockOverride,
      colorsOverride: colorsOverride,
      sizesOverride: sizesOverride,
      isSummaryOnly: isSummaryOnly,
    );
  }
}
