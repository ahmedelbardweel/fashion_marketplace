import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/supabase_config.dart';
import '../../features/customer/domain/models/customer_product.dart';
import '../offline/offline_image_cache_service.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import '../utils/snackbar_utils.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_skeleton.dart';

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

  /// Opens a sleek, instant Inshow Share Bottom Sheet with Copy Link,
  /// WhatsApp, Telegram, SMS, Copy Details, Share with Photo, and native
  /// `text/plain` More Apps share (so Android/iOS expose Copy + all chat apps).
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

    await AppBottomSheet.show<void>(
      context: context,
      isScrollControlled: true,
      child: _ProductShareSheet(
        product: product,
        shareUrl: shareUrl,
        message: message,
        subject: subject,
        imageUrl: imageUrl,
        origin: origin,
      ),
    );
  }

  /// Invokes the native OS Share Sheet as `text/plain` so Android & iOS
  /// surface Copy Link and every messaging, email, and social app.
  static Future<void> shareTextNative({
    required String message,
    required String subject,
    Rect? origin,
  }) async {
    await Share.share(
      message,
      subject: subject,
      sharePositionOrigin: origin,
    );
  }

  /// Invokes the native OS Share Sheet with the product image attached plus
  /// formatted caption (ideal for WhatsApp photo caption, Instagram, Drive).
  static Future<void> shareWithImageNative({
    required String productId,
    required String message,
    required String subject,
    String? imageUrl,
    Rect? origin,
  }) async {
    XFile? sharedImage;
    if (!kIsWeb && imageUrl != null && imageUrl.startsWith('http')) {
      sharedImage = await _prepareShareImageFile(productId, imageUrl);
    }

    if (sharedImage != null) {
      await Share.shareXFiles(
        [sharedImage],
        text: message,
        subject: subject,
        sharePositionOrigin: origin,
      );
    } else {
      await shareTextNative(
        message: message,
        subject: subject,
        origin: origin,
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

class _ProductShareSheet extends StatefulWidget {
  const _ProductShareSheet({
    required this.product,
    required this.shareUrl,
    required this.message,
    required this.subject,
    required this.imageUrl,
    required this.origin,
  });

  final CustomerProduct product;
  final String shareUrl;
  final String message;
  final String subject;
  final String? imageUrl;
  final Rect? origin;

  @override
  State<_ProductShareSheet> createState() => _ProductShareSheetState();
}

class _ProductShareSheetState extends State<_ProductShareSheet> {
  bool _copiedLink = false;
  bool _sharingImage = false;

  Future<void> _copyLink({bool closeAfter = false}) async {
    await Clipboard.setData(ClipboardData(text: widget.shareUrl));
    AppHaptics.selection();
    if (!mounted) return;
    setState(() => _copiedLink = true);
    if (closeAfter) {
      Navigator.of(context).pop();
      showAppSnackBar(context, 'تم نسخ الرابط'.tr);
    } else {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copiedLink = false);
      });
    }
  }

  Future<void> _copyFullDetails() async {
    await Clipboard.setData(ClipboardData(text: widget.message));
    AppHaptics.selection();
    if (!mounted) return;
    Navigator.of(context).pop();
    showAppSnackBar(context, 'تم نسخ تفاصيل المنتج'.tr);
  }

  Future<void> _launchExternalOrFallback(Uri uri) async {
    AppHaptics.tap();
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (launched && mounted) {
        Navigator.of(context).pop();
        return;
      }
    } catch (_) {
      // Fall back to native OS text share sheet below
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    await ProductShareService.shareTextNative(
      message: widget.message,
      subject: widget.subject,
      origin: widget.origin,
    );
  }

  Future<void> _shareMoreApps() async {
    AppHaptics.tap();
    Navigator.of(context).pop();
    await ProductShareService.shareTextNative(
      message: widget.message,
      subject: widget.subject,
      origin: widget.origin,
    );
  }

  Future<void> _shareWithPhoto() async {
    if (_sharingImage) return;
    AppHaptics.tap();
    setState(() => _sharingImage = true);
    try {
      await ProductShareService.shareWithImageNative(
        productId: widget.product.id,
        message: widget.message,
        subject: widget.subject,
        imageUrl: widget.imageUrl,
        origin: widget.origin,
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _sharingImage = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final hasImage = widget.imageUrl != null && widget.imageUrl!.isNotEmpty;
    final whatsappUri = Uri.parse(
      'https://wa.me/?text=${Uri.encodeQueryComponent(widget.message)}',
    );
    final telegramUri = Uri.parse(
      'https://t.me/share/url?url=${Uri.encodeQueryComponent(widget.shareUrl)}'
      '&text=${Uri.encodeQueryComponent('${product.localizedName} · ${AppFormat.price(product.effectivePrice)}')}',
    );
    final smsUri = Uri(
      scheme: 'sms',
      queryParameters: {'body': widget.message},
    );

    return AppBottomSheetScaffold(
      title: 'مشاركة المنتج'.tr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Product Preview Card
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 58,
                    height: 58,
                    color: AppColors.surface,
                    child: hasImage
                        ? AppNetworkImage(
                            widget.imageUrl!,
                            width: 58,
                            height: 58,
                            fit: BoxFit.cover,
                            cacheWidth: 180,
                          )
                        : Icon(
                            Icons.shopping_bag_outlined,
                            color: AppColors.textMuted,
                            size: 24,
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.localizedName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: AppFont.bold,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Text(
                            AppFormat.price(product.effectivePrice),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: AppFont.extraBold,
                              color: AppColors.text,
                            ),
                          ),
                          if (product.hasOffer &&
                              product.originalPrice != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              AppFormat.price(product.originalPrice!),
                              style: TextStyle(
                                fontSize: 11.5,
                                decoration: TextDecoration.lineThrough,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.error,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '-${product.discountPercent}%',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (product.localizedShopName.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          product.localizedShopName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Direct Copyable Link Pill
          Container(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 6, 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.link_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.shareUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _copyLink(closeAfter: false),
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _copiedLink
                          ? AppColors.success
                          : AppColors.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copiedLink
                              ? Icons.check_rounded
                              : Icons.copy_rounded,
                          size: 14,
                          color: _copiedLink
                              ? Colors.white
                              : AppColors.onPrimary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _copiedLink ? 'تم النسخ'.tr : 'نسخ'.tr,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: AppFont.bold,
                            color: _copiedLink
                                ? Colors.white
                                : AppColors.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Quick Share Destinations Row
          Row(
            children: [
              Expanded(
                child: _ShareActionTile(
                  icon: Icons.link_rounded,
                  label: 'نسخ الرابط'.tr,
                  onTap: () => _copyLink(closeAfter: true),
                ),
              ),
              Expanded(
                child: _ShareActionTile(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: 'واتساب'.tr,
                  onTap: () => _launchExternalOrFallback(whatsappUri),
                ),
              ),
              Expanded(
                child: _ShareActionTile(
                  icon: Icons.send_rounded,
                  label: 'تيليجرام'.tr,
                  onTap: () => _launchExternalOrFallback(telegramUri),
                ),
              ),
              Expanded(
                child: _ShareActionTile(
                  icon: Icons.sms_outlined,
                  label: 'رسالة SMS'.tr,
                  onTap: () => _launchExternalOrFallback(smsUri),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Secondary Utility Actions Row
          Row(
            children: [
              Expanded(
                child: _ShareActionTile(
                  icon: Icons.description_outlined,
                  label: 'نسخ التفاصيل'.tr,
                  onTap: _copyFullDetails,
                ),
              ),
              Expanded(
                child: _ShareActionTile(
                  icon: Icons.image_outlined,
                  label: 'مشاركة بالصورة'.tr,
                  isLoading: _sharingImage,
                  onTap: _shareWithPhoto,
                ),
              ),
              Expanded(
                child: _ShareActionTile(
                  icon: Icons.ios_share_rounded,
                  label: 'المزيد'.tr,
                  onTap: _shareMoreApps,
                ),
              ),
              const Expanded(child: SizedBox.shrink()),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _ShareActionTile extends StatelessWidget {
  const _ShareActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isLoading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: isLoading ? null : onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.border),
              ),
              child: Center(
                child: isLoading
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.text,
                        ),
                      )
                    : Icon(icon, size: 21, color: AppColors.text),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: AppFont.semiBold,
                color: AppColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
