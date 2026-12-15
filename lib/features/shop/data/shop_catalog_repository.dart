import '../../../core/pagination/product_cursor.dart';
import '../../../core/network/catalog_retry.dart';
import '../../../core/network/read_fallback.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../config/supabase_config.dart';
import '../../../core/banners/banner_style_config.dart';
import '../../../core/cache/app_memory_cache.dart';
import '../../../core/l10n/auto_translate_service.dart';
import '../../../core/filtering/filter_models.dart';
import '../../../core/network/network_guard.dart';
import '../../../core/offline/local_database.dart';
import '../../../core/offline/network_monitor_service.dart';
import '../../../core/offline/offline_sync_engine.dart';
import '../../../core/pagination/paginated_state.dart';
import '../../../core/search/visual_search_service.dart';
import '../../../core/utils/map_utils.dart';
import '../../admin/domain/models/catalog_models.dart';
import '../../admin/domain/models/revenue_models.dart';
import '../../customer/domain/models/customer_product.dart' show ProductReview;
import '../domain/models/shop.dart';
import '../domain/models/shop_product.dart';

class ShopCatalogRepository {
  ShopCatalogRepository({SupabaseClient? client})
    : _client = client ?? SupabaseConfig.client;

  final SupabaseClient _client;
  final LocalDatabase _localDb = LocalDatabase.instance;
  final AppMemoryCache _cache = AppMemoryCache.instance;

  static const _productListSelect =
      'id, shop_id, category_id, name, name_en, price, original_price, discount_amount, discount_percent, offer_title, offer_title_en, offer_starts_at, offer_ends_at, status, catalog_rating_avg, catalog_rating_count, created_at, updated_at, categories(name, name_en), product_variants(id, product_id, color, size, stock, is_active), product_images(id, product_id, file_path, kind, sort_order)';

  static const _productDetailSelect =
      'id, shop_id, category_id, name, name_en, description, description_en, details, price, original_price, discount_amount, discount_percent, offer_title, offer_title_en, offer_starts_at, offer_ends_at, status, catalog_rating_avg, catalog_rating_count, created_at, updated_at, categories(name, name_en), product_variants(id, product_id, color, size, stock, is_active), product_images(id, product_id, file_path, kind, sort_order)';

  DateTime? _shopRpcUnavailableUntil;

  void invalidateCatalogCache() {
    _cache.invalidatePrefix('shop:feed:');
  }

  /// Extracts and stores the compact 40-float visual search signature for a
  /// product cover image on Supabase (best-effort, non-blocking).
  Future<void> indexProductVisualSignature({
    required String productId,
    required Uint8List imageBytes,
  }) async {
    if (productId.trim().isEmpty ||
        productId.startsWith('offline_') ||
        imageBytes.isEmpty ||
        !NetworkMonitorService.instance.isOnline) {
      return;
    }
    try {
      final sig = await VisualSearchService.instance.extractProductSignature(
        imageBytes,
      );
      if (!sig.isValid) return;
      await _client.rpc(
        'update_product_visual_signature',
        params: {
          'p_product_id': productId,
          'p_primary_color': sig.primaryColor,
          'p_secondary_colors': sig.secondaryColors,
          'p_pattern': sig.pattern.name,
          'p_signature': sig.vector,
        },
      );
    } catch (e) {
      debugPrint(
        '[ShopCatalogRepository.indexProductVisualSignature] Skipped: $e',
      );
    }
  }

  bool _isMissingRpcError(Object error) {
    if (error is PostgrestException &&
        (error.code == 'PGRST202' || error.code == '42883')) {
      return true;
    }
    final text = error.toString().toLowerCase();
    return text.contains('pgrst202') ||
        text.contains('42883') ||
        text.contains('could not find the function') ||
        (text.contains('get_shop_products_page') &&
            text.contains('does not exist'));
  }

  String _sortKeyForRpc(ProductSortOption sort) {
    return switch (sort) {
      ProductSortOption.priceAsc => 'price_asc',
      ProductSortOption.priceDesc => 'price_desc',
      ProductSortOption.nameAsc => 'name_asc',
      ProductSortOption.topRated => 'rating_desc',
      ProductSortOption.mostLiked => 'likes_desc',
      _ => 'newest',
    };
  }

  bool _isUnsupportedSortError(Object error) {
    if (error is PostgrestException && error.code == '22023') {
      return error.message.toLowerCase().contains('unsupported shop sort');
    }
    return error.toString().toLowerCase().contains('unsupported shop sort');
  }

  bool _isStatementTimeoutError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('57014') ||
        msg.contains('statement timeout') ||
        msg.contains('canceling statement');
  }

  Future<String?> _resolveUserId() async {
    final uid = _client.auth.currentUser?.id;
    if (uid != null && uid.isNotEmpty) return uid;
    final activeProfile = await _localDb.getActiveSessionProfile();
    return activeProfile?.id;
  }

  Future<String?> _resolveCurrentShopId() async {
    final userId = await _resolveUserId();
    final cacheKey = 'shop:current_id:${userId ?? 'anon'}';
    final memShopId = _cache.getFresh<String>(cacheKey);
    if (memShopId != null && memShopId.isNotEmpty) return memShopId;

    if (userId != null) {
      final cachedShop = await _localDb.getShopByOwnerId(userId);
      if (cachedShop != null && cachedShop.id.isNotEmpty) {
        _cache.set<String>(
          cacheKey,
          cachedShop.id,
          ttl: const Duration(minutes: 10),
        );
        return cachedShop.id;
      }
    }

    final shopId = await _client.rpc('current_shop_id');
    if (shopId == null) return null;
    final resolved = shopId.toString();
    if (resolved.isEmpty) return null;
    _cache.set<String>(cacheKey, resolved, ttl: const Duration(minutes: 10));
    return resolved;
  }

  Future<void> _saveTranslationSafe(
    String entity,
    String id,
    Map<String, String?> fields,
  ) async {
    final clean = <String, String>{};
    fields.forEach((key, value) {
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) {
        clean[key] = trimmed;
      }
    });
    if (clean.isEmpty) return;
    try {
      await _client.rpc(
        'save_entity_translation',
        params: {'p_entity': entity, 'p_id': id, 'p_fields': clean},
      );
    } catch (_) {
      // Safe fallback when migration 057 is not applied yet or offline
    }
  }

  Future<ShopProduct> saveProductForm(Map<String, dynamic> data) async {
    final enriched = Map<String, dynamic>.from(data);
    final details = Map<String, dynamic>.from(
      enriched['details'] as Map? ?? const <String, dynamic>{},
    );
    if (NetworkMonitorService.instance.isOnline) {
      final translated = await AutoTranslateService.instance.translateFields({
        'name_en': (
          ar: enriched['name']?.toString(),
          existingEn: enriched['name_en']?.toString(),
          titleCase: true,
        ),
        'description_en': (
          ar: enriched['description']?.toString(),
          existingEn:
              enriched['description_en']?.toString() ??
              details['description_en']?.toString(),
          titleCase: false,
        ),
        'new_category_name_en': (
          ar: enriched['new_category_name']?.toString(),
          existingEn: enriched['new_category_name_en']?.toString(),
          titleCase: true,
        ),
        'material_en': (
          ar: details['material']?.toString(),
          existingEn: details['material_en']?.toString(),
          titleCase: true,
        ),
      });
      if (translated['name_en'] != null) {
        enriched['name_en'] = translated['name_en'];
      }
      if (translated['description_en'] != null) {
        enriched['description_en'] = translated['description_en'];
        details['description_en'] = translated['description_en'];
      }
      if (translated['new_category_name_en'] != null) {
        enriched['new_category_name_en'] = translated['new_category_name_en'];
      }
      if (translated['material_en'] != null) {
        details['material_en'] = translated['material_en'];
      }
      enriched['details'] = details;
    }

    if (NetworkMonitorService.instance.isOnline) {
      try {
        final result = await _client.rpc(
          'shop_save_product_form',
          params: {'p_data': enriched},
        );
        final product = ShopProduct.fromMap(asStringMap(result));
        await _localDb.saveShopProducts([product]);
        return product;
      } catch (e, st) {
        debugPrint('[ShopCatalogRepository.saveProductForm] Error: $e\n$st');
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final userId = await _resolveUserId();
    final shopId = await _resolveCurrentShopId();
    if (userId == null || shopId == null) {
      throw StateError('تعذر حفظ المنتج بدون جلسة محل صالحة');
    }

    final productId = (data['id']?.toString().isNotEmpty ?? false)
        ? data['id'].toString()
        : 'offline_prod_${DateTime.now().millisecondsSinceEpoch}';

    final localProduct = ShopProduct(
      id: productId,
      shopId: shopId,
      name: data['name']?.toString() ?? '',
      description: data['description']?.toString(),
      price: (data['price'] as num?)?.toDouble() ?? 0.0,
      status: data['status']?.toString() ?? 'draft',
      categoryId: data['category_id']?.toString(),
      details: Map<String, dynamic>.from(data['details'] as Map? ?? {}),
    );
    await _localDb.saveShopProducts([localProduct]);

    await OfflineSyncEngine.instance.enqueue(
      id: 'shop_save_product_$productId',
      userId: userId,
      actionType: 'shop_save_product_form',
      entityId: productId,
      payload: {'data': data},
    );
    return localProduct;
  }

  Future<ShopProduct> setProductOffer({
    required String productId,
    required double discountAmount,
    DateTime? startsAt,
    DateTime? endsAt,
    String? offerTitle,
  }) async {
    final trimmedTitle = offerTitle?.trim();
    final result = await _client.rpc(
      'shop_set_product_offer',
      params: {
        'p_product_id': productId,
        'p_discount_amount': discountAmount,
        'p_offer_starts_at': startsAt?.toUtc().toIso8601String(),
        'p_offer_ends_at': endsAt?.toUtc().toIso8601String(),
        'p_offer_title': (trimmedTitle == null || trimmedTitle.isEmpty)
            ? null
            : trimmedTitle,
      },
    );
    final product = ShopProduct.fromMap(asStringMap(result));
    if (trimmedTitle != null && trimmedTitle.isNotEmpty) {
      final offerTitleEn = await AutoTranslateService.instance
          .translateToEnglish(trimmedTitle, titleCase: true);
      if (offerTitleEn != null) {
        await _saveTranslationSafe('products', productId, {
          'offer_title_en': offerTitleEn,
        });
      }
    }
    await _localDb.saveShopProducts([product]);
    return product;
  }

  Future<void> syncExpiredOffersSilently() async {
    if (!NetworkMonitorService.instance.isOnline) return;
    try {
      await _client.rpc('sync_product_offers');
    } catch (_) {
      // Non-critical background sync
    }
  }

  Future<List<AdminBanner>> fetchMyBanners() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final shopId = await _resolveCurrentShopId();
      if (shopId == null) return const [];

      try {
        final rows = await _client
            .from('banners')
            .select()
            .eq('shop_id', shopId)
            .order('is_auto_offer', ascending: false)
            .order('updated_at', ascending: false);
        final banners = (rows as List)
            .map((row) => AdminBanner.fromMap(asStringMap(row)))
            .toList();
        unawaited(_localDb.saveBanners(banners));
        return banners;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getBannersForShop(shopId));
    });
  }

  Future<AdminBanner> upsertBanner({
    required String title,
    String? subtitle,
    String? imagePath,
    bool isActive = true,
    String? ctaLabel,
    String? id,
    BannerStyleConfig styleConfig = BannerStyleConfig.defaults,
    BannerTargetType targetType = BannerTargetType.defaultAction,
    String? targetId,
    BannerAudienceStyle audienceStyle = BannerAudienceStyle.all,
    DateTime? startsAt,
    DateTime? endsAt,
  }) async {
    final cleanSubtitle = subtitle?.trim();
    final cleanImage = imagePath?.trim();
    final cleanCta = ctaLabel?.trim();
    final cleanTargetId = targetId?.trim();
    final effectiveCta = (cleanCta == null || cleanCta.isEmpty)
        ? 'تصفح المحل'
        : cleanCta;
    final translated = await AutoTranslateService.instance.translateFields({
      'title_en': (ar: title.trim(), existingEn: null, titleCase: true),
      'subtitle_en': (ar: cleanSubtitle, existingEn: null, titleCase: false),
      'cta_label_en': (ar: effectiveCta, existingEn: null, titleCase: true),
      'badge_text_en': (
        ar: styleConfig.badgeText,
        existingEn: styleConfig.badgeTextEn,
        titleCase: true,
      ),
    });
    final enrichedStyle = translated['badge_text_en'] != null
        ? styleConfig.copyWith(badgeTextEn: translated['badge_text_en'])
        : styleConfig;
    final baseParams = <String, dynamic>{
      'p_title': title.trim(),
      'p_subtitle': (cleanSubtitle == null || cleanSubtitle.isEmpty)
          ? null
          : cleanSubtitle,
      'p_image_path': (cleanImage == null || cleanImage.isEmpty)
          ? null
          : cleanImage,
      'p_is_active': isActive,
      'p_cta_label': effectiveCta,
      'p_id': id,
    };
    dynamic result;
    try {
      result = await _client.rpc(
        'shop_upsert_banner',
        params: {
          ...baseParams,
          'p_style_config': enrichedStyle.toMap(),
          'p_target_type': targetType.key,
          'p_target_id': (cleanTargetId == null || cleanTargetId.isEmpty)
              ? null
              : cleanTargetId,
          'p_audience_style': audienceStyle.key,
          'p_starts_at': startsAt?.toUtc().toIso8601String(),
          'p_ends_at': endsAt?.toUtc().toIso8601String(),
        },
      );
    } on PostgrestException catch (e) {
      final isLegacySignature =
          e.code == 'PGRST202' ||
          e.code == '42883' ||
          e.message.contains('shop_upsert_banner');
      if (!isLegacySignature) rethrow;
      result = await _client.rpc('shop_upsert_banner', params: baseParams);
    }
    final banner = AdminBanner.fromMap(asStringMap(result));
    await _saveTranslationSafe('banners', banner.id, translated);
    unawaited(_localDb.saveBanners([banner]));
    return banner;
  }

  Future<void> deleteBanner(String bannerId) async {
    await _client.rpc('shop_delete_banner', params: {'p_id': bannerId});
    await _localDb.deleteBanner(bannerId);
  }

  Future<ShopFinanceSummary> fetchMyFinanceSummary() async {
    return retryCatalogRead(() async {
      final data = await _client.rpc('shop_my_finance_summary');
      return ShopFinanceSummary.fromMap(asStringMap(data));
    });
  }

  Future<void> acceptCommissionAgreement() async {
    await _client.rpc('shop_accept_commission_agreement');
  }

  Future<ShopSettlement> submitSettlement({
    required double amount,
    required String paymentMethod,
    String? referenceNumber,
    String? receiptUrl,
    String? notes,
  }) async {
    final data = await _client.rpc(
      'shop_submit_settlement',
      params: {
        'p_amount': amount,
        'p_payment_method': paymentMethod,
        'p_reference_number': (referenceNumber?.trim().isEmpty ?? true)
            ? null
            : referenceNumber!.trim(),
        'p_receipt_url': (receiptUrl?.trim().isEmpty ?? true)
            ? null
            : receiptUrl!.trim(),
        'p_notes': (notes?.trim().isEmpty ?? true) ? null : notes!.trim(),
      },
    );
    return ShopSettlement.fromMap(asStringMap(data));
  }

  Future<ShopStats> fetchStats() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final data = await _client.rpc('shop_dashboard_stats');
        return ShopStats.fromMap(asStringMap(data));
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }

      return readFallback.fail();
    });
  }

  Future<List<CatalogCategory>> fetchActiveCategories() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('categories')
            .select()
            .eq('is_active', true)
            .order('sort_order')
            .order('name');
        final categories = (rows as List)
            .map(
              (row) => CatalogCategory.fromMap(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .toList();
        unawaited(_localDb.saveCategories(categories));
        return categories;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(
        await _localDb.getCategories(activeOnly: true),
      );
    });
  }

  Future<PaginatedPage<ShopProduct>?> getCachedMyProductsPage({
    int limit = kProductPageSize,
    int offset = 0,
    String? status,
    String? categoryId,
    double? minPrice,
    double? maxPrice,
    String? search,
    ProductSortOption sort = ProductSortOption.newest,
  }) async {
    if (search != null && search.trim().isNotEmpty) return null;
    final shopId = await _resolveCurrentShopId();
    if (shopId == null) return null;
    final local = await _localDb.getShopProductsPage(
      shopId: shopId,
      limit: limit,
      offset: offset,
      status: status,
      categoryId: categoryId,
      minPrice: minPrice,
      maxPrice: maxPrice,
      search: search,
      sort: sort,
    );
    return local.items.isNotEmpty ? local : null;
  }

  Future<PaginatedPage<ShopProduct>> fetchMyProductsPage({
    int limit = kProductPageSize,
    int offset = 0,
    Map<String, dynamic>? cursor,
    String? status,
    String? categoryId,
    double? minPrice,
    double? maxPrice,
    String? search,
    String? offerFilter,
    ProductSortOption sort = ProductSortOption.newest,
    bool forceRefresh = false,
  }) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final trimmedSearch = search?.trim();
      final hasSearch = trimmedSearch != null && trimmedSearch.isNotEmpty;
      final canTryRpc =
          (offset == 0 || cursor != null) &&
          (_shopRpcUnavailableUntil == null ||
              DateTime.now().isAfter(_shopRpcUnavailableUntil!));

      if (canTryRpc) {
        final params = <String, dynamic>{
          'p_status': (status != null && status.isNotEmpty) ? status : null,
          'p_category_id': (categoryId != null && categoryId.isNotEmpty)
              ? categoryId
              : null,
          'p_min_price': minPrice,
          'p_max_price': maxPrice,
          'p_search': hasSearch ? trimmedSearch : null,
          'p_offer_filter': offerFilter,
          'p_sort': _sortKeyForRpc(sort),
          'p_limit': limit,
          'p_cursor': cursor,
        };
        final cacheKey =
            'shop:feed:v1:${_client.auth.currentUser?.id ?? 'anon'}:'
            '${jsonEncode(params)}';
        try {
          final page = await _cache.fetchCached<PaginatedPage<ShopProduct>>(
            cacheKey,
            ttl: const Duration(minutes: 3),
            forceRefresh: forceRefresh,
            loader: () async {
              final raw = await _client.rpc(
                'get_shop_products_page',
                params: params,
              );
              if (raw is! List) {
                throw const FormatException('Invalid shop products response');
              }
              final rows = raw.cast<Map<String, dynamic>>();
              final allFetched = rows
                  .map(
                    (row) => ShopProduct.fromMap(Map<String, dynamic>.from(row)),
                  )
                  .toList();
              if (offset == 0 &&
                  allFetched.any(
                    (p) =>
                        p.isOfferExpired ||
                        (p.hasOffer &&
                            p.originalPrice != null &&
                            p.price >= p.originalPrice!),
                  )) {
                unawaited(syncExpiredOffersSilently());
              }
              if (offset == 0 && allFetched.isNotEmpty) {
                unawaited(_localDb.saveShopProducts(allFetched));
              }
              final nextCursor =
                  rows.length == limit &&
                      rows.isNotEmpty &&
                      rows.last['cursor'] is Map
                  ? Map<String, dynamic>.from(rows.last['cursor'] as Map)
                  : null;
              return PaginatedPage<ShopProduct>(
                items: allFetched,
                rawCount: rows.length,
                nextCursor: nextCursor,
              );
            },
          );
          return page;
        } catch (e) {
          if (_isMissingRpcError(e) && cursor == null) {
            _shopRpcUnavailableUntil = DateTime.now().add(
              const Duration(minutes: 10),
            );
          } else if (_isUnsupportedSortError(e) && cursor == null) {
            // Gracefully fall through to direct table query when migration 062
            // (rating_desc / likes_desc) has not been applied yet.
          } else {
            readFallback.capture(e);
            if (_isNetworkError(e)) {
              NetworkMonitorService.instance.reportNetworkFailure();
            } else if (!_isStatementTimeoutError(e)) {
              rethrow;
            }
            final fallbackShopId = await _resolveCurrentShopId();
            if (fallbackShopId == null) readFallback.fail();
            return readFallback.require(
              await _localDb.getShopProductsPage(
                shopId: fallbackShopId,
                limit: limit,
                offset: offset,
                status: status,
                categoryId: categoryId,
                minPrice: minPrice,
                maxPrice: maxPrice,
                search: search,
                sort: sort,
              ),
            );
          }
        }
      }

      // Rolling-deployment fallback when migration 052 is not yet applied.
      final shopId = await _resolveCurrentShopId();
      if (shopId == null) {
        return const PaginatedPage<ShopProduct>(items: [], rawCount: 0);
      }

      try {
        var query = _client
            .from('products')
            .select(_productListSelect)
            .eq('shop_id', shopId)
            .neq('status', 'deleted');

        if (status != null && status.isNotEmpty) {
          query = query.eq('status', status);
        }
        if (categoryId != null && categoryId.isNotEmpty) {
          query = query.eq('category_id', categoryId);
        }
        if (minPrice != null) {
          query = query.gte('price', minPrice);
        }
        if (maxPrice != null) {
          query = query.lte('price', maxPrice);
        }
        if (offerFilter == 'with_offer') {
          query = query.gt('discount_percent', 0);
        } else if (offerFilter == 'without_offer') {
          query = query.eq('discount_percent', 0);
        }

        if (hasSearch) {
          final tokens = trimmedSearch
              .split(RegExp(r'\s+'))
              .map((t) => t.replaceAll(RegExp(r'[%_,()"]'), '').trim())
              .where((t) => t.length >= 2)
              .take(3)
              .toList();
          if (tokens.length == 1) {
            query = query.ilike('name', '%${tokens.first}%');
          } else if (tokens.length > 1) {
            query = query.or(tokens.map((t) => 'name.ilike.%$t%').join(','));
          }
        }

        query = applyProductCursor(
          query,
          cursor,
          field: switch (sort) {
            ProductSortOption.priceAsc ||
            ProductSortOption.priceDesc => 'price',
            ProductSortOption.nameAsc => 'name',
            _ => 'updated_at',
          },
          ascending:
              sort == ProductSortOption.priceAsc ||
              sort == ProductSortOption.nameAsc,
        );
        final orderedQuery = switch (sort) {
          ProductSortOption.priceAsc =>
            query
                .order('price', ascending: true)
                .order('updated_at', ascending: false),
          ProductSortOption.priceDesc =>
            query
                .order('price', ascending: false)
                .order('updated_at', ascending: false),
          ProductSortOption.nameAsc =>
            query
                .order('name', ascending: true)
                .order('updated_at', ascending: false),
          ProductSortOption.topRated =>
            query
                .order('catalog_rating_count', ascending: false)
                .order('catalog_rating_avg', ascending: false)
                .order('updated_at', ascending: false),
          _ => query.order('updated_at', ascending: false),
        };

        final effectiveLimit = limit;
        final from = cursor != null ? 0 : (offset < 0 ? 0 : offset);
        final to = from + effectiveLimit - 1;
        final rawRows =
            await orderedQuery.order('id', ascending: false).range(from, to)
                as List;

        final allFetched = rawRows
            .map(
              (row) =>
                  ShopProduct.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
        if (offset == 0 &&
            allFetched.any(
              (p) =>
                  p.isOfferExpired ||
                  (p.hasOffer &&
                      p.originalPrice != null &&
                      p.price >= p.originalPrice!),
            )) {
          unawaited(syncExpiredOffersSilently());
        }
        if (offset == 0 && allFetched.isNotEmpty) {
          unawaited(_localDb.saveShopProducts(allFetched));
        }

        final items = hasSearch
            ? filterShopProducts(
                allFetched,
                ShopProductFilterState(
                  search: trimmedSearch,
                  status: status,
                  categoryId: categoryId,
                  minPrice: minPrice,
                  maxPrice: maxPrice,
                  sort: sort,
                ),
              )
            : allFetched;

        return PaginatedPage<ShopProduct>(
          items: items,
          rawCount: rawRows.length,
          nextCursor: nextProductCursor(rawRows, limit),
        );
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }

      return readFallback.require(
        await _localDb.getShopProductsPage(
          shopId: shopId,
          limit: limit,
          offset: offset,
          status: status,
          categoryId: categoryId,
          minPrice: minPrice,
          maxPrice: maxPrice,
          search: search,
          sort: sort,
        ),
      );
    });
  }

  Future<List<ShopProduct>> fetchMyProducts() async {
    return retryCatalogRead(() async {
      final page = await fetchMyProductsPage(limit: 50);
      return page.items;
    });
  }

  Future<ShopProduct?> fetchProduct(String productId) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final data = await _client
            .from('products')
            .select(_productDetailSelect)
            .eq('id', productId)
            .maybeSingle();
        if (data == null) return null;
        final product = ShopProduct.fromMap(Map<String, dynamic>.from(data));
        unawaited(_localDb.saveShopProducts([product]));
        return product;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getShopProductById(productId));
    });
  }

  /// Fetches customer reviews for a specific product owned by this shop so
  /// the merchant can inspect ratings & written customer feedback directly.
  Future<List<ProductReview>> fetchProductReviews(
    String productId, {
    bool forceRefresh = false,
  }) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final cacheKey = 'shop:product_reviews:$productId';
      if (!forceRefresh) {
        final cached = _cache.getFresh<List<ProductReview>>(cacheKey);
        if (cached != null) return cached;
      }
      try {
        return await _cache.fetchCached<List<ProductReview>>(
          cacheKey,
          ttl: const Duration(minutes: 2),
          forceRefresh: forceRefresh,
          loader: () async {
            final rows = await _client
                .from('product_reviews')
                .select('''
                  id, product_id, customer_id, rating, comment, created_at,
                  profiles:customer_id(full_name)
                ''')
                .eq('product_id', productId)
                .order('created_at', ascending: false);

            final reviews = (rows as List).map((row) {
              final map = asStringMap(row);
              final profile = row['profiles'] is Map
                  ? asStringMap(row['profiles'])
                  : null;
              map['customer_name'] = profile?['full_name'] ?? 'عميل';
              return ProductReview.fromMap(map);
            }).toList();

            NetworkMonitorService.instance.reportNetworkSuccess();
            unawaited(_localDb.saveProductReviews(productId, reviews));
            return reviews;
          },
        );
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        }
      }
      return readFallback.require(await _localDb.getProductReviews(productId));
    });
  }

  Future<ShopProduct> upsertProduct({
    required String name,
    required String description,
    required double price,
    String? categoryId,
    String status = 'draft',
    String? id,
  }) async {
    final data = await _client.rpc(
      'shop_upsert_product',
      params: {
        'p_name': name,
        'p_description': description,
        'p_price': price,
        'p_category_id': categoryId,
        'p_status': status,
        'p_id': id,
      },
    );
    final product = ShopProduct.fromMap(asStringMap(data));
    return (await fetchProduct(product.id)) ?? product;
  }

  Future<ShopProduct> setProductStatus({
    required String productId,
    required String status,
  }) async {
    await _localDb.updateProductStatusLocal(productId, status);

    if (NetworkMonitorService.instance.isOnline) {
      try {
        final data = await _client.rpc(
          'shop_set_product_status',
          params: {'p_product_id': productId, 'p_status': status},
        );
        final product = ShopProduct.fromMap(asStringMap(data));
        return (await fetchProduct(product.id)) ?? product;
      } catch (e, st) {
        debugPrint('[ShopCatalogRepository.saveProductForm] Error: $e\n$st');
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final userId = await _resolveUserId();
    if (userId != null) {
      await OfflineSyncEngine.instance.enqueue(
        id: 'shop_prod_status_$productId',
        userId: userId,
        actionType: 'shop_set_product_status',
        entityId: productId,
        payload: {'product_id': productId, 'status': status},
      );
    }

    final cached = await _localDb.getShopProductById(productId);
    if (cached != null) return cached;
    throw StateError('تعذر العثور على المنتج محلياً');
  }

  Future<ProductVariant> upsertVariant({
    required String productId,
    required String color,
    required String size,
    required int stock,
    String? id,
  }) async {
    final data = await _client.rpc(
      'shop_upsert_variant',
      params: {
        'p_product_id': productId,
        'p_color': color,
        'p_size': size,
        'p_stock': stock,
        'p_id': id,
      },
    );
    return ProductVariant.fromMap(asStringMap(data));
  }

  Future<ProductImage> addProductImage({
    required String productId,
    required String filePath,
    String kind = 'gallery',
  }) async {
    final data = await _client.rpc(
      'shop_add_product_image',
      params: {
        'p_product_id': productId,
        'p_file_path': filePath,
        'p_kind': kind,
      },
    );
    return ProductImage.fromMap(asStringMap(data));
  }

  Future<List<ShopOrder>> fetchOrders() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final shopId = await _resolveCurrentShopId();
      if (shopId == null) return const [];

      try {
        final rows = await _client
            .from('orders')
            .select('*, customer:profiles!customer_id(full_name, email, phone)')
            .eq('shop_id', shopId)
            .order('created_at', ascending: false);

        final orders = (rows as List)
            .map(
              (row) => ShopOrder.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
        unawaited(_localDb.saveShopOrders(shopId, orders));
        return orders;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }

      return readFallback.require(await _localDb.getShopOrders(shopId));
    });
  }

  Future<ShopOrder> updateOrderStatus({
    required String orderId,
    required String status,
  }) async {
    await _localDb.updateOrderStatusLocal(orderId, status);

    if (NetworkMonitorService.instance.isOnline) {
      try {
        final data = await _client.rpc(
          'shop_update_order_status',
          params: {'p_order_id': orderId, 'p_status': status},
        );
        final updated = ShopOrder.fromMap(asStringMap(data));
        final customerId = updated.customerId;
        if (customerId != null && customerId.isNotEmpty) {
          try {
            final rows = await _client
                .from('notifications')
                .select('id')
                .eq('target_user_id', customerId)
                .eq('sender_role', 'shop')
                .order('created_at', ascending: false)
                .limit(1);
            final list = rows as List;
            if (list.isNotEmpty) {
              final notifId = (list.first as Map)['id'] as String?;
              if (notifId != null && notifId.isNotEmpty) {
                await _client.functions.invoke(
                  'send-push-notification',
                  body: {'notification_id': notifId},
                );
              }
            }
          } catch (_) {}
        }
        return updated;
      } catch (e, st) {
        debugPrint('[ShopCatalogRepository.saveProductForm] Error: $e\n$st');
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final userId = await _resolveUserId();
    if (userId != null) {
      await OfflineSyncEngine.instance.enqueue(
        id: 'shop_order_status_$orderId',
        userId: userId,
        actionType: 'shop_update_order_status',
        entityId: orderId,
        payload: {'order_id': orderId, 'status': status},
      );
    }

    final shopId = await _resolveCurrentShopId();
    final orders = shopId != null
        ? await _localDb.getShopOrders(shopId)
        : const <ShopOrder>[];
    return orders.firstWhere(
      (o) => o.id == orderId,
      orElse: () => ShopOrder(
        id: orderId,
        status: status,
        total: 0,
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<List<AdminNotification>> fetchNotifications() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final userId = await _resolveUserId();
      final shopId = await _resolveCurrentShopId();
      try {
        final rows = await _client
            .from('notifications')
            .select()
            .order('created_at', ascending: false);
        final list = (rows as List)
            .map(
              (row) => AdminNotification.fromMap(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .where(
              (n) => n.isVisibleTo(
                role: 'shop',
                userId: userId,
                userShopId: shopId,
              ),
            )
            .toList();
        unawaited(_localDb.saveNotifications(list));
        return list;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(
        await _localDb.getNotifications(
          role: 'shop',
          userId: userId,
          userShopId: shopId,
        ),
      );
    });
  }

  Future<AdminNotification> sendNotification({
    required String title,
    required String body,
    String scope = 'shop_customers',
  }) async {
    final data = await _client.rpc(
      'shop_send_notification',
      params: {
        'p_title': title.trim(),
        'p_body': body.trim(),
        'p_scope': scope,
      },
    );
    final created = AdminNotification.fromMap(asStringMap(data));
    final translated = await AutoTranslateService.instance.translateFields({
      'title_en': (ar: title.trim(), existingEn: null, titleCase: true),
      'body_en': (ar: body.trim(), existingEn: null, titleCase: false),
    });
    await _saveTranslationSafe('notifications', created.id, translated);
    try {
      await _client.functions.invoke(
        'send-push-notification',
        body: {'notification_id': created.id},
      );
    } catch (_) {}
    return created;
  }

  Future<Shop> setMedia({String? logoPath, String? coverPath}) async {
    final data = await _client.rpc(
      'shop_set_media',
      params: {'p_logo_path': logoPath, 'p_cover_path': coverPath},
    );
    final shop = Shop.fromMap(asStringMap(data), forOwner: true);
    await _localDb.saveFullShop(shop);
    return shop;
  }

  Future<ShopMediaItem> addShopImage({
    required String filePath,
    String kind = 'gallery',
  }) async {
    final data = await _client.rpc(
      'shop_add_image',
      params: {'p_file_path': filePath, 'p_kind': kind},
    );
    return ShopMediaItem.fromMap(asStringMap(data));
  }

  Future<ShopMediaItem> addDocument({
    required String docType,
    required String filePath,
  }) async {
    final data = await _client.rpc(
      'shop_add_document',
      params: {'p_doc_type': docType, 'p_file_path': filePath},
    );
    return ShopMediaItem.fromMap(asStringMap(data));
  }

  Future<List<ShopMediaItem>> fetchShopImages() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final shopId = await _resolveCurrentShopId();
      if (shopId == null) return const [];

      try {
        final rows = await _client
            .from('shop_images')
            .select()
            .eq('shop_id', shopId)
            .order('created_at', ascending: false);
        final items = (rows as List)
            .map(
              (row) =>
                  ShopMediaItem.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
        unawaited(_localDb.saveShopImages(shopId, items));
        return items;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getShopImages(shopId));
    });
  }

  Future<List<ShopMediaItem>> fetchDocuments() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final shopId = await _resolveCurrentShopId();
      if (shopId == null) return const [];

      try {
        final rows = await _client
            .from('shop_documents')
            .select()
            .eq('shop_id', shopId)
            .order('created_at', ascending: false);
        final docs = (rows as List)
            .map(
              (row) =>
                  ShopMediaItem.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
        unawaited(_localDb.saveShopDocuments(shopId, docs));
        return docs;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getShopDocuments(shopId));
    });
  }

  Future<ShopOrder?> fetchOrderDetails(String orderId) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final shopId = await _resolveCurrentShopId();
      if (shopId == null) return null;

      try {
        final row = await _client
            .from('orders')
            .select(
              '*, customer:profiles!customer_id(full_name, email, phone), items:order_items(*)',
            )
            .eq('id', orderId)
            .eq('shop_id', shopId)
            .maybeSingle();
        if (row != null) {
          return ShopOrder.fromMap(Map<String, dynamic>.from(row));
        }
        return null;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }

      final cached = await _localDb.getShopOrders(shopId);
      for (final order in cached) {
        if (order.id == orderId) return order;
      }
      return readFallback.fail();
    });
  }

  Future<ShopOrder> setOrderDeliverySchedule({
    required String orderId,
    DateTime? scheduledAt,
    String? timeWindow,
    String? shopNote,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'shop_set_order_delivery_schedule',
      params: {
        'p_order_id': orderId,
        'p_scheduled_at': scheduledAt?.toUtc().toIso8601String(),
        'p_time_window': (timeWindow?.trim().isEmpty ?? true)
            ? null
            : timeWindow!.trim(),
        'p_shop_note': (shopNote?.trim().isEmpty ?? true)
            ? null
            : shopNote!.trim(),
      },
    );
    return ShopOrder.fromMap(asStringMap(data));
  }

  Future<ShopOrder> verifyOrderPayment({
    required String orderId,
    required bool approved,
    String? issueNote,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'shop_verify_order_payment',
      params: {
        'p_order_id': orderId,
        'p_approved': approved,
        'p_issue_note': (issueNote?.trim().isEmpty ?? true)
            ? null
            : issueNote!.trim(),
      },
    );
    return ShopOrder.fromMap(asStringMap(data));
  }

  Future<Shop> updateDeliveryFee(double deliveryFee) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'shop_update_delivery_fee',
      params: {'p_delivery_fee': deliveryFee},
    );
    final shop = Shop.fromMap(asStringMap(data), forOwner: true);
    await _localDb.saveFullShop(shop);
    return shop;
  }

  Future<Shop> updateProfile({
    required String shopName,
    required String description,
    required String city,
    required String address,
    required String commercialRegister,
    required String ownerName,
    required String phone,
    double? deliveryFee,
  }) async {
    if (NetworkMonitorService.instance.isOnline) {
      try {
        final data = await _client.rpc(
          'shop_update_profile',
          params: {
            'p_shop_name': shopName,
            'p_description': description,
            'p_city': city,
            'p_address': address,
            'p_commercial_register': commercialRegister,
            'p_owner_name': ownerName,
            'p_phone': phone,
            'p_delivery_fee': ?deliveryFee,
          },
        );
        final shop = Shop.fromMap(asStringMap(data), forOwner: true);
        final translated = await AutoTranslateService.instance.translateFields({
          'name_en': (ar: shopName.trim(), existingEn: null, titleCase: true),
          'description_en': (
            ar: description.trim(),
            existingEn: null,
            titleCase: false,
          ),
        });
        await _saveTranslationSafe('shops', shop.id, translated);
        await _localDb.saveFullShop(shop);
        return shop;
      } catch (e, st) {
        debugPrint('[ShopCatalogRepository.saveProductForm] Error: $e\n$st');
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final userId = await _resolveUserId();
    final existing = userId != null
        ? await _localDb.getShopByOwnerId(userId)
        : null;
    if (userId == null || existing == null) {
      throw StateError('تعذر تحديث بيانات المحل بدون اتصال');
    }

    final updatedShop = Shop(
      id: existing.id,
      ownerId: existing.ownerId,
      name: shopName,
      description: description,
      city: city,
      address: address,
      commercialRegister: commercialRegister,
      logoPath: existing.logoPath,
      coverPath: existing.coverPath,
      status: existing.status,
      visibleStatus: existing.visibleStatus,
      ownerName: ownerName,
      ownerEmail: existing.ownerEmail,
      ownerPhone: phone,
    );
    await _localDb.saveFullShop(updatedShop);

    await OfflineSyncEngine.instance.enqueue(
      id: 'shop_update_profile_${existing.id}',
      userId: userId,
      actionType: 'shop_update_profile',
      entityId: existing.id,
      payload: {
        'shop_name': shopName,
        'description': description,
        'city': city,
        'address': address,
        'commercial_register': commercialRegister,
        'owner_name': ownerName,
        'phone': phone,
      },
    );
    return updatedShop;
  }

  bool _isNetworkError(Object error) => AppErrorMapper.isNetworkError(error);

  String mapError(Object error) => AppErrorMapper.message(error);
}
