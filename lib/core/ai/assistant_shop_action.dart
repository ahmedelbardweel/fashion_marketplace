import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../features/shop/presentation/providers/shop_catalog_providers.dart';
import '../network/network_guard.dart';
import '../utils/background_removal_service.dart';

enum ShopActionType {
  createProduct,
  setOffer,
  clearOffer,
  updatePrice,
  updateStock,
  setStatus;

  static ShopActionType? fromWire(String? raw) => switch (raw) {
    'create_product' => ShopActionType.createProduct,
    'set_offer' => ShopActionType.setOffer,
    'clear_offer' => ShopActionType.clearOffer,
    'update_price' => ShopActionType.updatePrice,
    'update_stock' => ShopActionType.updateStock,
    'set_status' => ShopActionType.setStatus,
    _ => null,
  };
}

class ShopActionVariant {
  const ShopActionVariant({
    required this.color,
    required this.size,
    required this.stock,
  });

  final String color;
  final String size;
  final int stock;

  Map<String, dynamic> toJson() => {
    'color': color,
    'size': size,
    'stock': stock,
  };

  static ShopActionVariant? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final color = (raw['color'] ?? '').toString().trim();
    final size = (raw['size'] ?? '').toString().trim();
    final stock = (raw['stock'] as num?)?.round() ?? 0;
    if (color.isEmpty || size.isEmpty) return null;
    return ShopActionVariant(color: color, size: size, stock: stock < 0 ? 0 : stock);
  }
}

/// Structured, user-confirmed action proposal generated exclusively by the
/// Shop AI Co-Pilot (`role === 'shop'`). Never auto-executed without an
/// explicit tap on the confirmation card.
class AssistantShopAction {
  const AssistantShopAction({
    required this.type,
    this.productId,
    this.productName,
    this.name,
    this.description,
    this.price,
    this.material,
    this.brand,
    this.categoryName,
    this.categoryId,
    this.originalPrice,
    this.discountAmount,
    this.discountPercent,
    this.finalPrice,
    this.offerTitle,
    this.durationDays,
    this.restoredPrice,
    this.currentPrice,
    this.newPrice,
    this.currentStatus,
    this.status,
    this.variants = const [],
  });

  final ShopActionType type;
  final String? productId;
  final String? productName;
  final String? name;
  final String? description;
  final double? price;
  final String? material;
  final String? brand;
  final String? categoryName;
  final String? categoryId;
  final double? originalPrice;
  final double? discountAmount;
  final int? discountPercent;
  final double? finalPrice;
  final String? offerTitle;
  final int? durationDays;
  final double? restoredPrice;
  final double? currentPrice;
  final double? newPrice;
  final String? currentStatus;
  final String? status;
  final List<ShopActionVariant> variants;

  static AssistantShopAction? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final type = ShopActionType.fromWire(raw['type']?.toString());
    if (type == null) return null;
    double? numOrNull(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');
    int? intOrNull(dynamic v) => v is num ? v.round() : int.tryParse('$v');
    String? strOrNull(dynamic v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    final rawVariants = raw['variants'];
    final variants = rawVariants is List
        ? rawVariants
            .map(ShopActionVariant.fromMap)
            .whereType<ShopActionVariant>()
            .toList(growable: false)
        : const <ShopActionVariant>[];

    return AssistantShopAction(
      type: type,
      productId: strOrNull(raw['productId']),
      productName: strOrNull(raw['productName']),
      name: strOrNull(raw['name']),
      description: strOrNull(raw['description']),
      price: numOrNull(raw['price']),
      material: strOrNull(raw['material']),
      brand: strOrNull(raw['brand']),
      categoryName: strOrNull(raw['categoryName']),
      categoryId: strOrNull(raw['categoryId']),
      originalPrice: numOrNull(raw['originalPrice']),
      discountAmount: numOrNull(raw['discountAmount']),
      discountPercent: intOrNull(raw['discountPercent']),
      finalPrice: numOrNull(raw['finalPrice']),
      offerTitle: strOrNull(raw['offerTitle']),
      durationDays: intOrNull(raw['durationDays']),
      restoredPrice: numOrNull(raw['restoredPrice']),
      currentPrice: numOrNull(raw['currentPrice']),
      newPrice: numOrNull(raw['newPrice']),
      currentStatus: strOrNull(raw['currentStatus']),
      status: strOrNull(raw['status']),
      variants: variants,
    );
  }
}

class ShopActionPickedPhoto {
  const ShopActionPickedPhoto({
    required this.bytes,
    required this.fileName,
    this.contentType,
  });

  final Uint8List bytes;
  final String fileName;
  final String? contentType;
}

class ShopActionExecutionResult {
  const ShopActionExecutionResult({
    required this.message,
    this.createdProductId,
  });

  final String message;
  final String? createdProductId;
}

/// Executes a confirmed [AssistantShopAction] through the authenticated shop
/// owner's [ShopCatalogRepository] (protected by Supabase JWT + RLS + RPCs)
/// and refreshes shop Riverpod caches immediately.
abstract final class AssistantShopActionExecutor {
  static Future<ShopActionExecutionResult> execute({
    required WidgetRef ref,
    required AssistantShopAction action,
    required bool english,
    List<ShopActionPickedPhoto> photos = const [],
    bool publishCreatedProduct = true,
  }) async {
    final repo = ref.read(shopCatalogRepositoryProvider);
    final storage = ref.read(shopStorageRepositoryProvider);

    String t(String ar, String en) => english ? en : ar;

    void refreshShopProviders() {
      repo.invalidateCatalogCache();
      ref.invalidate(shopStatsProvider);
      ref.invalidate(shopProductsPaginatedProvider);
      ref.invalidate(shopOfferProductsProvider);
      if (action.productId != null) {
        ref.invalidate(shopProductProvider(action.productId!));
      }
    }

    switch (action.type) {
      case ShopActionType.createProduct:
        final prodName = action.name?.trim() ?? '';
        final prodPrice = action.price ?? 0;
        if (prodName.isEmpty || prodPrice <= 0) {
          throw StateError(t('بيانات المنتج غير مكتملة.', 'Incomplete product details.'));
        }
        if (photos.isEmpty) {
          throw StateError(
            t(
              'يجب رفع صورة واحدة على الأقل للمنتج قبل الحفظ.',
              'Please upload at least one product photo before saving.',
            ),
          );
        }

        // Upload all picked product images to Supabase Storage (`product-media/gallery`).
        final uploadedImages = <Map<String, dynamic>>[];
        Uint8List? coverBytes;
        for (final photo in photos.take(6)) {
          var uploadBytes = photo.bytes;
          var uploadName = photo.fileName;
          var uploadContentType = photo.contentType ?? 'image/jpeg';
          try {
            final cutout = await BackgroundRemovalService.instance
                .removeBackground(photo.bytes)
                .timeout(AppTimeouts.backgroundCutout);
            if (cutout.isNotEmpty) {
              uploadBytes = cutout;
              uploadName = '${p.basenameWithoutExtension(photo.fileName)}.png';
              uploadContentType = 'image/png';
            }
          } catch (_) {
            // Fall back to original bytes cleanly if background removal fails/times out.
          }
          coverBytes ??= uploadBytes;
          final url = await storage.uploadBytes(
            bucket: 'product-media',
            folder: 'gallery',
            fileName: uploadName,
            bytes: uploadBytes,
            contentType: uploadContentType,
          );
          uploadedImages.add({'path': url, 'kind': 'gallery'});
        }

        String? matchedCategoryId;
        String? newCategoryName;
        if (action.categoryName != null && action.categoryName!.isNotEmpty) {
          try {
            final categories = await repo.fetchActiveCategories();
            final needle = action.categoryName!.toLowerCase();
            for (final c in categories) {
              if (c.name.toLowerCase().contains(needle) ||
                  (c.nameEn?.toLowerCase().contains(needle) ?? false)) {
                matchedCategoryId = c.id;
                break;
              }
            }
            if (matchedCategoryId == null) {
              newCategoryName = action.categoryName;
            }
          } catch (_) {}
        }
        final targetStatus = publishCreatedProduct ? 'published' : 'draft';
        final saved = await repo.saveProductForm({
          'id': null,
          'name': prodName,
          'description': action.description ?? prodName,
          'price': prodPrice,
          'category_id': matchedCategoryId,
          'new_category_name': newCategoryName,
          'status': targetStatus,
          'details': {
            if (action.brand != null) 'brand': action.brand,
            if (action.material != null) 'material': action.material,
          },
          'variants': action.variants.map((v) => v.toJson()).toList(),
          'images': uploadedImages,
        });
        if (coverBytes != null && coverBytes.isNotEmpty) {
          unawaited(
            repo.indexProductVisualSignature(
              productId: saved.id,
              imageBytes: coverBytes,
            ),
          );
        }
        refreshShopProviders();
        final imgCount = uploadedImages.length;
        return ShopActionExecutionResult(
          createdProductId: saved.id,
          message: publishCreatedProduct
              ? t(
                  'تم نشر «$prodName» في متجرك بنجاح مع $imgCount ${imgCount == 1 ? 'صورة' : 'صور'}.',
                  'Published "$prodName" to your shop with $imgCount photo(s).',
                )
              : t(
                  'تم حفظ «$prodName» كمسودة مع $imgCount ${imgCount == 1 ? 'صورة' : 'صور'}.',
                  'Saved "$prodName" as a draft with $imgCount photo(s).',
                ),
        );

      case ShopActionType.setOffer:
        final pid = action.productId;
        final disc = action.discountAmount ?? 0;
        if (pid == null || disc <= 0) {
          throw StateError(t('بيانات العرض غير صالحة.', 'Invalid offer details.'));
        }
        final now = DateTime.now();
        final days = (action.durationDays ?? 7).clamp(1, 90);
        await repo.setProductOffer(
          productId: pid,
          discountAmount: disc,
          startsAt: now,
          endsAt: now.add(Duration(days: days)),
          offerTitle: action.offerTitle,
        );
        refreshShopProviders();
        return ShopActionExecutionResult(
          message: t(
            'تم تفعيل خصم ${action.discountPercent ?? ''}% على «${action.productName ?? 'المنتج'}» لمدة $days أيام.',
            'Applied ${action.discountPercent ?? ''}% off on "${action.productName ?? 'product'}" for $days days.',
          ),
        );

      case ShopActionType.clearOffer:
        final pid = action.productId;
        if (pid == null) {
          throw StateError(t('المنتج غير محدد.', 'Missing target product.'));
        }
        await repo.setProductOffer(productId: pid, discountAmount: 0);
        refreshShopProviders();
        return ShopActionExecutionResult(
          message: t(
            'تم إيقاف العرض عن «${action.productName ?? 'المنتج'}» واستعادة السعر الأصلي.',
            'Cleared the offer on "${action.productName ?? 'product'}".',
          ),
        );

      case ShopActionType.updatePrice:
        final pid = action.productId;
        final nextPrice = action.newPrice ?? 0;
        if (pid == null || nextPrice <= 0) {
          throw StateError(t('السعر الجديد غير صالح.', 'Invalid new price.'));
        }
        await repo.upsertProduct(
          id: pid,
          name: action.productName ?? '',
          description: action.description ?? '',
          price: nextPrice,
          categoryId: action.categoryId,
          status: action.status ?? 'published',
        );
        refreshShopProviders();
        return ShopActionExecutionResult(
          message: t(
            'تم تحديث سعر «${action.productName ?? 'المنتج'}» إلى ${nextPrice.toStringAsFixed(0)} شيكل.',
            'Updated "${action.productName ?? 'product'}" price to ${nextPrice.toStringAsFixed(0)} ILS.',
          ),
        );

      case ShopActionType.updateStock:
        final pid = action.productId;
        if (pid == null || action.variants.isEmpty) {
          throw StateError(t('بيانات المخزون غير مكتملة.', 'Incomplete stock details.'));
        }
        for (final v in action.variants) {
          await repo.upsertVariant(
            productId: pid,
            color: v.color,
            size: v.size,
            stock: v.stock,
          );
        }
        refreshShopProviders();
        return ShopActionExecutionResult(
          message: t(
            'تم تحديث مخزون «${action.productName ?? 'المنتج'}» بنجاح.',
            'Updated stock for "${action.productName ?? 'product'}".',
          ),
        );

      case ShopActionType.setStatus:
        final pid = action.productId;
        final nextStatus = action.status == 'published' ? 'published' : 'draft';
        if (pid == null) {
          throw StateError(t('المنتج غير محدد.', 'Missing target product.'));
        }
        await repo.setProductStatus(productId: pid, status: nextStatus);
        refreshShopProviders();
        return ShopActionExecutionResult(
          message: nextStatus == 'published'
              ? t(
                  'تم نشر «${action.productName ?? 'المنتج'}» للعملاء بنجاح.',
                  'Published "${action.productName ?? 'product'}".',
                )
              : t(
                  'تم إخفاء «${action.productName ?? 'المنتج'}» وتحويله لمسودة.',
                  'Hidden "${action.productName ?? 'product'}" as draft.',
                ),
        );
    }
  }
}
