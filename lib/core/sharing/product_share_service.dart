import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/supabase_config.dart';
import '../../features/customer/domain/models/customer_product.dart';
import '../offline/offline_image_cache_service.dart';
import '../theme/app_design.dart';

/// Builds smart deep-link URLs and invokes the native iOS / Android Share Sheet
/// with the product photo, title, category, price, short description, and link.
class ProductShareService {
  ProductShareService._();

  static const String appScheme = 'inshow';

  /// Returns the smart web link that renders Open Graph previews (image, title,
  /// description, category), opens Inshow directly if installed, and routes to
  /// Google Play / App Store otherwise.
  static String buildShareUrl(CustomerProduct product) {
    final customBase = SupabaseConfig.shareBaseUrl;
    final cleanId = Uri.encodeComponent(product.id);
    if (customBase.isNotEmpty) {
      final normalized = customBase.endsWith('/')
          ? customBase.substring(0, customBase.length - 1)
          : customBase;
      return '$normalized/p/$cleanId';
    }

    final supabaseUrl = SupabaseConfig.url;
    final normalized = supabaseUrl.endsWith('/')
        ? supabaseUrl.substring(0, supabaseUrl.length - 1)
        : supabaseUrl;
    final langParam = AppLang.isEn ? '&lang=en' : '';
    return '$normalized/functions/v1/product-share?id=${Uri.encodeQueryComponent(product.id)}$langParam';
  }

  /// Direct custom-scheme deep link (`inshow://product/<id>`).
  static String buildAppDeepLink(String productId) =>
      '$appScheme://product/${Uri.encodeComponent(productId)}';

  /// Formats a clean, high-conversion message containing title, category,
  /// price/discount, short description, and the smart product link.
  static String buildShareMessage(CustomerProduct product, String shareUrl) {
    final isEn = AppLang.isEn;
    final title = product.localizedName.trim();
    final category = product.localizedCategoryName?.trim() ?? '';
    final shop = product.localizedShopName.trim();
    final priceText = AppFormat.price(product.effectivePrice);

    final lines = <String>[
      title,
    ];

    if (product.hasOffer && product.originalPrice != null) {
      final originalText = AppFormat.price(product.originalPrice!);
      lines.add(
        isEn
            ? 'Price: $priceText (was $originalText · ${product.discountPercent}% OFF)'
            : 'السعر: $priceText (بدلاً من $originalText · خصم ${product.discountPercent}%)',
      );
    } else {
      lines.add(isEn ? 'Price: $priceText' : 'السعر: $priceText');
    }

    if (category.isNotEmpty && shop.isNotEmpty) {
      lines.add(
        isEn
            ? 'Category: $category · $shop'
            : 'التصنيف: $category · $shop',
      );
    } else if (category.isNotEmpty) {
      lines.add(isEn ? 'Category: $category' : 'التصنيف: $category');
    } else if (shop.isNotEmpty) {
      lines.add(isEn ? 'Shop: $shop' : 'المتجر: $shop');
    }

    final rawDescription = (product.localizedDescription ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (rawDescription.isNotEmpty) {
      final snippet = rawDescription.length > 140
          ? '${rawDescription.substring(0, 137).trimRight()}…'
          : rawDescription;
      lines.add(snippet);
    }

    lines.add('');
    lines.add(isEn ? 'View on Inshow:' : 'شاهد المنتج على Inshow:');
    lines.add(shareUrl);

    return lines.join('\n');
  }

  /// Opens the native iOS / Android Share Sheet directly with the product's
  /// image (when available) + formatted title, category, description, and link.
  static Future<void> shareProduct(
    BuildContext context,
    CustomerProduct product, {
    String? preferredImageUrl,
  }) async {
    final shareUrl = buildShareUrl(product);
    final message = buildShareMessage(product, shareUrl);
    final subject = '${product.localizedName.trim()} · Inshow';
    final origin = _shareOriginFromContext(context);

    final imageUrl =
        (preferredImageUrl != null && preferredImageUrl.trim().isNotEmpty)
        ? preferredImageUrl.trim()
        : product.coverImage?.trim();

    XFile? sharedImage;
    if (!kIsWeb && imageUrl != null && imageUrl.startsWith('http')) {
      sharedImage = await _prepareShareImageFile(product.id, imageUrl);
    }

    if (sharedImage != null) {
      await Share.shareXFiles(
        [sharedImage],
        text: message,
        subject: subject,
        sharePositionOrigin: origin,
      );
    } else {
      await Share.share(
        message,
        subject: subject,
        sharePositionOrigin: origin,
      );
    }
  }

  static Rect? _shareOriginFromContext(BuildContext context) {
    final renderObject = context.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      final offset = renderObject.localToGlobal(Offset.zero);
      final rect = offset & renderObject.size;
      if (!rect.isEmpty) return rect;
    }
    return null;
  }

  static Future<XFile?> _prepareShareImageFile(
    String productId,
    String imageUrl,
  ) async {
    try {
      final cached =
          OfflineImageCacheService.instance.getCachedFileSync(imageUrl) ??
          await OfflineImageCacheService.instance
              .getOrDownloadFile(imageUrl)
              .timeout(const Duration(seconds: 4), onTimeout: () => null);
      if (cached == null || !cached.existsSync()) return null;

      final bytes = await cached.readAsBytes();
      if (bytes.length < 16) return null;

      final info = _detectImageFormat(bytes);
      final safeId = productId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
      final tempDir = await getTemporaryDirectory();
      final outPath = p.join(
        tempDir.path,
        'inshow_share_${safeId.isEmpty ? 'product' : safeId}.${info.ext}',
      );
      final outFile = File(outPath);
      await outFile.writeAsBytes(bytes, flush: true);
      return XFile(outFile.path, mimeType: info.mime);
    } catch (e) {
      debugPrint('[ProductShareService] Image attach skipped: $e');
      return null;
    }
  }

  static ({String ext, String mime}) _detectImageFormat(Uint8List bytes) {
    // PNG: 89 50 4E 47
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return (ext: 'png', mime: 'image/png');
    }
    // WebP: RIFF....WEBP
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return (ext: 'webp', mime: 'image/webp');
    }
    // Default to JPEG
    return (ext: 'jpg', mime: 'image/jpeg');
  }
}
