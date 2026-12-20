import '../../../core/pagination/product_cursor.dart';
import '../../../core/network/catalog_retry.dart';
import '../../../core/network/read_fallback.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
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
import '../../../core/theme/app_launcher_icon_service.dart';
import '../../../core/utils/app_image_compressor.dart';
import '../../../core/utils/map_utils.dart';
import '../../auth/domain/models/app_user.dart';
import '../../shop/domain/models/shop.dart';
import '../../shop/domain/models/shop_product.dart';
import '../domain/models/admin_stats.dart';
import '../domain/models/catalog_models.dart';
import '../domain/models/decart_settings_status.dart';
import '../domain/models/gaza_region.dart';
import '../domain/models/payment_method.dart';
import '../domain/models/revenue_models.dart';
import '../domain/models/subscription_models.dart';

class AdminRepository {
  AdminRepository({SupabaseClient? client})
    : _client = client ?? SupabaseConfig.client;

  final SupabaseClient _client;
  final LocalDatabase _localDb = LocalDatabase.instance;
  final AppMemoryCache _cache = AppMemoryCache.instance;
  DateTime? _adminRpcUnavailableUntil;

  void invalidateCatalogCache() {
    _cache.invalidatePrefix('admin:feed:');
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
        (text.contains('get_admin_products_page') &&
            text.contains('does not exist'));
  }

  String _sortKeyForRpc(ProductSortOption sort) {
    return switch (sort) {
      ProductSortOption.priceAsc => 'price_asc',
      ProductSortOption.priceDesc => 'price_desc',
      ProductSortOption.nameAsc => 'name_asc',
      _ => 'newest',
    };
  }

  Future<String?> _resolveUserId() async {
    final uid = _client.auth.currentUser?.id;
    if (uid != null && uid.isNotEmpty) return uid;
    final activeProfile = await _localDb.getActiveSessionProfile();
    return activeProfile?.id;
  }

  bool _isStatementTimeoutError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('57014') ||
        msg.contains('statement timeout') ||
        msg.contains('canceling statement');
  }

  Future<AdminStats> fetchStats() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final data = await _client.rpc('admin_dashboard_stats');
        return AdminStats.fromMap(asStringMap(data));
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

  Future<List<AppUser>> fetchUsers() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('profiles')
            .select()
            .neq('role', 'admin')
            .order('created_at', ascending: false);
        final users = (rows as List)
            .map(
              (row) => AppUser.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
        final activeId = await _resolveUserId();
        unawaited(_localDb.saveUsersList(users, activeUserId: activeId));
        return users;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getNonAdminUsers());
    });
  }

  Future<AppUser> setUserActive({
    required String userId,
    required bool isActive,
  }) async {
    if (NetworkMonitorService.instance.isOnline) {
      try {
        final data = await _client.rpc(
          'admin_set_user_active',
          params: {'p_user_id': userId, 'p_is_active': isActive},
        );
        final updated = AppUser.fromMap(asStringMap(data));
        await _localDb.saveUserProfile(updated);
        return updated;
      } catch (e) {
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final existing = await _localDb.getUserProfile(userId);
    if (existing == null) throw StateError('تعذر العثور على المستخدم محلياً');

    final updated = AppUser(
      id: existing.id,
      email: existing.email,
      role: existing.role,
      isActive: isActive,
      profileCompleted: existing.profileCompleted,
      fullName: existing.fullName,
      phone: existing.phone,
      city: existing.city,
      address: existing.address,
    );
    await _localDb.saveUserProfile(updated);

    final adminId = await _resolveUserId();
    if (adminId != null) {
      await OfflineSyncEngine.instance.enqueue(
        id: 'admin_user_active_$userId',
        userId: adminId,
        actionType: 'admin_set_user_active',
        entityId: userId,
        payload: {'user_id': userId, 'is_active': isActive},
      );
    }
    return updated;
  }

  Future<List<Shop>> fetchManagedShops() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('shops')
            .select('*, owner:profiles!owner_id(full_name, email, phone)')
            .neq('status', 'draft')
            .order('updated_at', ascending: false);
        final shops = (rows as List)
            .map(
              (row) => Shop.fromMap(
                Map<String, dynamic>.from(row as Map),
                forOwner: false,
              ),
            )
            .toList();
        unawaited(_localDb.saveFullShops(shops));
        return shops;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getAllNonDraftShops());
    });
  }

  Future<Shop> setShopSuspended({
    required String shopId,
    required bool suspend,
  }) async {
    if (NetworkMonitorService.instance.isOnline) {
      try {
        final data = await _client.rpc(
          'admin_set_shop_suspended',
          params: {'p_shop_id': shopId, 'p_suspend': suspend},
        );
        final shop = Shop.fromMap(asStringMap(data), forOwner: false);
        await _localDb.saveFullShop(shop);
        return shop;
      } catch (e) {
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final existing = await _localDb.getShopById(shopId);
    if (existing == null) throw StateError('تعذر العثور على المحل محلياً');

    final nextStatus = suspend ? ShopStatus.suspended : ShopStatus.approved;
    final updated = Shop(
      id: existing.id,
      ownerId: existing.ownerId,
      name: existing.name,
      description: existing.description,
      city: existing.city,
      address: existing.address,
      commercialRegister: existing.commercialRegister,
      logoPath: existing.logoPath,
      coverPath: existing.coverPath,
      status: nextStatus,
      visibleStatus: nextStatus,
      ownerName: existing.ownerName,
      ownerEmail: existing.ownerEmail,
      ownerPhone: existing.ownerPhone,
    );
    await _localDb.saveFullShop(updated);

    final adminId = await _resolveUserId();
    if (adminId != null) {
      await OfflineSyncEngine.instance.enqueue(
        id: 'admin_shop_suspend_$shopId',
        userId: adminId,
        actionType: 'admin_set_shop_suspended',
        entityId: shopId,
        payload: {'shop_id': shopId, 'suspend': suspend},
      );
    }
    return updated;
  }

  Future<List<ShopMediaItem>> fetchShopImages(String shopId) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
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

  Future<String> signedDocumentUrl(String path) async {
    final result = await _client.storage
        .from('shop-documents')
        .createSignedUrl(path, 60 * 30);
    return result;
  }

  Future<List<ShopDocument>> fetchShopDocuments(String shopId) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('shop_documents')
            .select()
            .eq('shop_id', shopId)
            .order('created_at', ascending: false);
        final docs = (rows as List)
            .map(
              (row) =>
                  ShopDocument.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
        return docs;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      final localDocs = await _localDb.getShopDocuments(shopId);
      return readFallback
          .require(localDocs)
          .map(
            (d) =>
                ShopDocument(id: d.id, docType: d.kind, filePath: d.filePath),
          )
          .toList();
    });
  }

  Future<List<CatalogCategory>> fetchCategories() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('categories')
            .select()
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
        await _localDb.getCategories(activeOnly: false),
      );
    });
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

  Future<CatalogCategory> upsertCategory({
    required String name,
    String? description,
    bool isActive = true,
    String? id,
    String? parentId,
    String? iconKey,
  }) async {
    final data = await _client.rpc(
      'admin_upsert_category_tree',
      params: {
        'p_name': name.trim(),
        'p_description': description,
        'p_is_active': isActive,
        'p_id': id,
        'p_parent_id': parentId,
        'p_icon_key': iconKey,
      },
    );
    final cat = CatalogCategory.fromMap(asStringMap(data));
    final translated = await AutoTranslateService.instance.translateFields({
      'name_en': (ar: name.trim(), existingEn: null, titleCase: true),
      'description_en': (ar: description, existingEn: null, titleCase: false),
    });
    await _saveTranslationSafe('categories', cat.id, translated);
    await _localDb.saveCategories([cat]);
    return cat;
  }

  Future<PaginatedPage<AdminProduct>?> getCachedProductsPage({
    int limit = kProductPageSize,
    int offset = 0,
    String? status,
    double? minPrice,
    double? maxPrice,
    String? search,
    ProductSortOption sort = ProductSortOption.newest,
  }) async {
    if (search != null && search.trim().isNotEmpty) return null;
    final local = await _localDb.getAdminProductsPage(
      limit: limit,
      offset: offset,
      status: status,
      minPrice: minPrice,
      maxPrice: maxPrice,
      search: search,
      sort: sort,
    );
    return local.items.isNotEmpty ? local : null;
  }

  Future<PaginatedPage<AdminProduct>> fetchProductsPage({
    int limit = kProductPageSize,
    int offset = 0,
    Map<String, dynamic>? cursor,
    String? status,
    String? shopId,
    String? categoryId,
    double? minPrice,
    double? maxPrice,
    String? search,
    ProductSortOption sort = ProductSortOption.newest,
    bool forceRefresh = false,
  }) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final trimmedSearch = search?.trim();
      final hasSearch = trimmedSearch != null && trimmedSearch.isNotEmpty;
      final canTryRpc =
          (offset == 0 || cursor != null) &&
          (_adminRpcUnavailableUntil == null ||
              DateTime.now().isAfter(_adminRpcUnavailableUntil!));

      if (canTryRpc) {
        final params = <String, dynamic>{
          'p_status': (status != null && status.isNotEmpty) ? status : null,
          'p_shop_id': (shopId != null && shopId.isNotEmpty) ? shopId : null,
          'p_category_id': (categoryId != null && categoryId.isNotEmpty)
              ? categoryId
              : null,
          'p_min_price': minPrice,
          'p_max_price': maxPrice,
          'p_search': hasSearch ? trimmedSearch : null,
          'p_sort': _sortKeyForRpc(sort),
          'p_limit': limit,
          'p_cursor': cursor,
        };
        final cacheKey =
            'admin:feed:v1:${_client.auth.currentUser?.id ?? 'anon'}:'
            '${jsonEncode(params)}';
        try {
          final page = await _cache.fetchCached<PaginatedPage<AdminProduct>>(
            cacheKey,
            ttl: const Duration(minutes: 3),
            forceRefresh: forceRefresh,
            loader: () async {
              final raw = await _client.rpc(
                'get_admin_products_page',
                params: params,
              );
              if (raw is! List) {
                throw const FormatException('Invalid admin products response');
              }
              final rows = raw.cast<Map<String, dynamic>>();
              final allFetched = rows
                  .map(
                    (row) =>
                        AdminProduct.fromMap(Map<String, dynamic>.from(row)),
                  )
                  .toList();
              final nextCursor =
                  rows.length == limit &&
                      rows.isNotEmpty &&
                      rows.last['cursor'] is Map
                  ? Map<String, dynamic>.from(rows.last['cursor'] as Map)
                  : null;
              return PaginatedPage<AdminProduct>(
                items: allFetched,
                rawCount: rows.length,
                nextCursor: nextCursor,
              );
            },
          );
          return page;
        } catch (e) {
          if (_isMissingRpcError(e)) {
            _adminRpcUnavailableUntil = DateTime.now().add(
              const Duration(minutes: 10),
            );
          } else {
            readFallback.capture(e);
            if (_isNetworkError(e)) {
              NetworkMonitorService.instance.reportNetworkFailure();
            } else if (!_isStatementTimeoutError(e)) {
              rethrow;
            }
            return readFallback.require(
              await _localDb.getAdminProductsPage(
                limit: limit,
                offset: offset,
                status: status,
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
      try {
        var query = _client
            .from('products')
            .select(
              hasSearch
                  ? 'id, shop_id, category_id, name, description, price, original_price, discount_amount, discount_percent, offer_title, offer_ends_at, status, updated_at, shops(name, city), categories(name), product_images(file_path, sort_order)'
                  : 'id, shop_id, category_id, name, price, original_price, discount_amount, discount_percent, offer_title, offer_ends_at, status, updated_at, shops(name, city), categories(name), product_images(file_path, sort_order)',
            )
            .neq('status', 'deleted');

        if (status != null && status.isNotEmpty) {
          query = query.eq('status', status);
        }
        if (shopId != null && shopId.isNotEmpty) {
          query = query.eq('shop_id', shopId);
        }
        if (categoryId != null && categoryId.isNotEmpty) {
          query = query.eq('category_id', categoryId);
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

        if (!hasSearch && minPrice != null) {
          query = query.gte('price', minPrice);
        }
        if (!hasSearch && maxPrice != null) {
          query = query.lte('price', maxPrice);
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
                  AdminProduct.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();

        final items = hasSearch
            ? filterAdminProducts(
                allFetched,
                AdminProductFilterState(
                  search: trimmedSearch,
                  status: status,
                  minPrice: minPrice,
                  maxPrice: maxPrice,
                  sort: sort,
                ),
              )
            : allFetched;

        if (items.isEmpty && offset == 0 && allFetched.isNotEmpty) {
          return PaginatedPage<AdminProduct>(
            items: allFetched.take(limit).toList(),
            rawCount: 0,
            isSimilarFallback: true,
          );
        }

        return PaginatedPage<AdminProduct>(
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
        await _localDb.getAdminProductsPage(
          limit: limit,
          offset: offset,
          status: status,
          minPrice: minPrice,
          maxPrice: maxPrice,
          search: search,
          sort: sort,
        ),
      );
    });
  }

  Future<List<AdminProduct>> fetchProducts() async {
    return retryCatalogRead(() async {
      final page = await fetchProductsPage(limit: 50);
      return page.items;
    });
  }

  Future<AdminProduct> setProductStatus({
    required String productId,
    required String status,
  }) async {
    await _localDb.updateProductStatusLocal(productId, status);

    if (NetworkMonitorService.instance.isOnline) {
      try {
        final data = await _client.rpc(
          'admin_set_product_status',
          params: {'p_product_id': productId, 'p_status': status},
        );
        return AdminProduct.fromMap(asStringMap(data));
      } catch (e) {
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final adminId = await _resolveUserId();
    if (adminId != null) {
      await OfflineSyncEngine.instance.enqueue(
        id: 'admin_prod_status_$productId',
        userId: adminId,
        actionType: 'admin_set_product_status',
        entityId: productId,
        payload: {'product_id': productId, 'status': status},
      );
    }

    return AdminProduct(id: productId, name: '', price: 0, status: status);
  }

  Future<List<AdminProduct>> fetchActiveOffers() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('products')
            .select(
              'id, shop_id, category_id, name, price, original_price, discount_amount, discount_percent, offer_title, offer_ends_at, status, updated_at, shops(name, city), categories(name), product_images(file_path, sort_order)',
            )
            .neq('status', 'deleted')
            .gt('discount_percent', 0)
            .order('discount_percent', ascending: false)
            .order('updated_at', ascending: false)
            .limit(100);
        return (rows as List)
            .map(
              (row) =>
                  AdminProduct.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .where((p) => p.hasOffer)
            .toList();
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

  Future<void> cancelProductOffer(String productId) async {
    await _client.rpc(
      'admin_cancel_product_offer',
      params: {'p_product_id': productId},
    );
  }

  Future<List<AdminOrder>> fetchOrders() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('orders')
            .select(
              '*, shops(name, city), profiles!customer_id(full_name, email, phone, city, address)',
            )
            .order('created_at', ascending: false);
        return (rows as List)
            .map(
              (row) =>
                  AdminOrder.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getAdminOrders());
    });
  }

  Future<void> updateOrderStatus({
    required String orderId,
    required String status,
  }) async {
    await _client.rpc(
      'admin_update_order_status',
      params: {'p_order_id': orderId, 'p_status': status},
    );
  }

  Future<Map<String, dynamic>> verifyOrderPayment({
    required String orderId,
    required String? proof,
    int? receivedCents,
    String? reference,
    String? issueNote,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'record_order_deposit',
      params: {
        'p_order_id': orderId,
        'p_proof': proof,
        'p_received': receivedCents == null ? null : receivedCents / 100,
        'p_reference': reference?.trim(),
        'p_issue': issueNote?.trim(),
      },
    );
    return asStringMap(data);
  }

  Future<Map<String, dynamic>> correctOrderDeposit({
    required String orderId,
    required int newAmountCents,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'admin_correct_order_deposit',
      params: {'p_order_id': orderId, 'p_new_amount': newAmountCents / 100},
    );
    return asStringMap(data);
  }

  Future<List<GazaRegion>> fetchGazaRegions({bool activeOnly = false}) async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        var query = _client.from('gaza_regions').select();
        if (activeOnly) {
          query = query.eq('is_active', true);
        }
        final rows = await query
            .order('sort_order', ascending: true)
            .order('name', ascending: true);
        final list = (rows as List)
            .map(
              (row) =>
                  GazaRegion.fromMap(Map<String, dynamic>.from(row as Map)),
            )
            .toList();
        if (list.isNotEmpty) return list;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        }
        // Fallback to built-in Gaza regions if migration 024 is not applied yet
      }
      return readFallback.fail();
    });
  }

  Future<GazaRegion> upsertRegion({
    required String name,
    String? nameEn,
    String? parentId,
    double deliveryFee = 10,
    String estimatedDelivery = 'نفس اليوم',
    bool isDeliveryAvailable = true,
    bool isActive = true,
    int sortOrder = 0,
    String? id,
  }) async {
    final resolvedNameEn = (nameEn?.trim().isNotEmpty ?? false)
        ? nameEn!.trim()
        : await AutoTranslateService.instance.translateToEnglish(
            name.trim(),
            titleCase: true,
          );
    final data = await _client.rpc(
      'admin_upsert_region',
      params: {
        'p_name': name.trim(),
        'p_name_en': resolvedNameEn,
        'p_parent_id': (parentId?.trim().isEmpty ?? true) ? null : parentId,
        'p_delivery_fee': deliveryFee,
        'p_estimated_delivery': estimatedDelivery.trim().isEmpty
            ? 'نفس اليوم'
            : estimatedDelivery.trim(),
        'p_is_delivery_available': isDeliveryAvailable,
        'p_is_active': isActive,
        'p_sort_order': sortOrder,
        'p_id': id,
      },
    );
    return GazaRegion.fromMap(asStringMap(data));
  }

  Future<void> deleteRegion(String id) async {
    await _client.rpc('admin_delete_region', params: {'p_id': id});
  }

  Future<GazaRegion> toggleRegionDelivery({
    required String id,
    required bool isDeliveryAvailable,
  }) async {
    final data = await _client.rpc(
      'admin_toggle_region_delivery',
      params: {'p_id': id, 'p_is_delivery_available': isDeliveryAvailable},
    );
    return GazaRegion.fromMap(asStringMap(data));
  }

  Future<String> uploadBannerImage({
    required String fileName,
    required Uint8List bytes,
    String? contentType,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('يجب تسجيل الدخول أولاً');
    }
    final compressed = await AppImageCompressor.compressForUpload(
      bytes: bytes,
      fileName: fileName,
      contentType: contentType,
      preset: ImageCompressPreset.banner,
    );
    final safeName =
        '${DateTime.now().millisecondsSinceEpoch}_${p.basename(compressed.fileName)}';
    final path = '$userId/admin-banners/$safeName';
    await _client.storage
        .from('shop-media')
        .uploadBinary(
          path,
          compressed.bytes,
          fileOptions: FileOptions(
            upsert: true,
            contentType: compressed.contentType,
          ),
        );
    return _client.storage.from('shop-media').getPublicUrl(path);
  }

  Future<AdminRevenueOverview> fetchRevenueOverview() async {
    return retryCatalogRead(() async {
      final data = await _client.rpc('admin_revenue_overview');
      return AdminRevenueOverview.fromMap(asStringMap(data));
    });
  }

  Future<
    ({List<CommissionLedgerEntry> ledger, List<ShopSettlement> settlements})
  >
  fetchShopLedger(String shopId) async {
    return retryCatalogRead(() async {
      final data = await _client.rpc(
        'admin_shop_ledger',
        params: {'p_shop_id': shopId},
      );
      final map = asStringMap(data);
      final ledgerRaw = map['ledger'] is List
          ? map['ledger'] as List
          : const [];
      final settlementsRaw = map['settlements'] is List
          ? map['settlements'] as List
          : const [];
      return (
        ledger: ledgerRaw
            .map(
              (e) => CommissionLedgerEntry.fromMap(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList(),
        settlements: settlementsRaw
            .map(
              (e) =>
                  ShopSettlement.fromMap(Map<String, dynamic>.from(e as Map)),
            )
            .toList(),
      );
    });
  }

  Future<void> updateShopAgreement({
    required String shopId,
    required String commissionType,
    required double commissionRate,
    double commissionFixedFee = 0,
    double creditLimit = 300,
    String settlementCycle = 'weekly',
    bool autoSuspendOnLimit = true,
    String? agreementNotes,
  }) async {
    await _client.rpc(
      'admin_update_shop_agreement',
      params: {
        'p_shop_id': shopId,
        'p_commission_type': commissionType,
        'p_commission_rate': commissionRate,
        'p_commission_fixed_fee': commissionFixedFee,
        'p_credit_limit': creditLimit,
        'p_settlement_cycle': settlementCycle,
        'p_auto_suspend_on_limit': autoSuspendOnLimit,
        'p_agreement_notes': (agreementNotes?.trim().isEmpty ?? true)
            ? null
            : agreementNotes!.trim(),
      },
    );
  }

  Future<void> setShopFinancialHold({
    required String shopId,
    required bool hold,
  }) async {
    await _client.rpc(
      'admin_set_shop_financial_hold',
      params: {'p_shop_id': shopId, 'p_hold': hold},
    );
  }

  Future<void> reviewSettlement({
    required String settlementId,
    required bool approve,
    String? adminNote,
  }) async {
    await _client.rpc(
      'admin_review_settlement',
      params: {
        'p_settlement_id': settlementId,
        'p_approve': approve,
        'p_admin_note': (adminNote?.trim().isEmpty ?? true)
            ? null
            : adminNote!.trim(),
      },
    );
  }

  Future<void> recordShopPayment({
    required String shopId,
    required double amount,
    String paymentMethod = 'cash',
    String? referenceNumber,
    String? note,
  }) async {
    await _client.rpc(
      'admin_record_shop_payment',
      params: {
        'p_shop_id': shopId,
        'p_amount': amount,
        'p_payment_method': paymentMethod,
        'p_reference_number': (referenceNumber?.trim().isEmpty ?? true)
            ? null
            : referenceNumber!.trim(),
        'p_note': (note?.trim().isEmpty ?? true) ? null : note!.trim(),
      },
    );
  }

  Future<List<AdminBanner>> fetchBanners() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('banners')
            .select()
            .order('sort_order')
            .order('created_at', ascending: false);
        final banners = (rows as List)
            .map(
              (row) =>
                  AdminBanner.fromMap(Map<String, dynamic>.from(row as Map)),
            )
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
      return readFallback.require(await _localDb.getBanners(activeOnly: false));
    });
  }

  Future<AdminBanner> upsertBanner({
    required String title,
    String? subtitle,
    String? imagePath,
    String? ctaLabel,
    int sortOrder = 0,
    bool isActive = true,
    String? id,
    BannerStyleConfig styleConfig = BannerStyleConfig.defaults,
    BannerTargetType targetType = BannerTargetType.defaultAction,
    String? targetId,
    BannerAudienceStyle audienceStyle = BannerAudienceStyle.all,
    DateTime? startsAt,
    DateTime? endsAt,
  }) async {
    final cleanImage = imagePath?.trim();
    final cleanCta = ctaLabel?.trim();
    final cleanTargetId = targetId?.trim();
    final translated = await AutoTranslateService.instance.translateFields({
      'title_en': (ar: title.trim(), existingEn: null, titleCase: true),
      'subtitle_en': (ar: subtitle, existingEn: null, titleCase: false),
      'cta_label_en': (ar: cleanCta, existingEn: null, titleCase: true),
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
      'p_subtitle': subtitle,
      'p_is_active': isActive,
      'p_id': id,
      'p_image_path': (cleanImage == null || cleanImage.isEmpty)
          ? null
          : cleanImage,
      'p_cta_label': (cleanCta == null || cleanCta.isEmpty) ? null : cleanCta,
      'p_sort_order': sortOrder,
    };
    dynamic data;
    try {
      data = await _client.rpc(
        'admin_upsert_banner',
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
          e.message.contains('admin_upsert_banner');
      if (!isLegacySignature) rethrow;
      data = await _client.rpc('admin_upsert_banner', params: baseParams);
    }
    final created = AdminBanner.fromMap(asStringMap(data));
    await _saveTranslationSafe('banners', created.id, translated);
    await _localDb.saveBanners([created]);
    return created;
  }

  Future<void> deleteBanner(String id) async {
    await _client.rpc('admin_delete_banner', params: {'p_id': id});
    await _localDb.deleteBanner(id);
  }

  Future<AdminBanner> reviewBanner({
    required String id,
    required BannerApprovalStatus status,
    String? rejectionReason,
  }) async {
    final cleanReason = rejectionReason?.trim();
    final data = await _client.rpc(
      'admin_review_banner',
      params: {
        'p_id': id,
        'p_status': status.key,
        'p_rejection_reason': (cleanReason == null || cleanReason.isEmpty)
            ? null
            : cleanReason,
      },
    );
    final updated = AdminBanner.fromMap(asStringMap(data));
    await _localDb.saveBanners([updated]);
    return updated;
  }

  Future<List<AdminNotification>> fetchNotifications() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      final userId = await _resolveUserId();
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
            .where((n) => n.isVisibleTo(role: 'admin', userId: userId))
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
        await _localDb.getNotifications(role: 'admin', userId: userId),
      );
    });
  }

  Future<AdminNotification> sendNotification({
    required String title,
    required String body,
    required String audience,
    String? targetRegion,
  }) async {
    final cleanRegion = targetRegion?.trim();
    final data = await _client.rpc(
      'admin_send_notification',
      params: {
        'p_title': title.trim(),
        'p_body': body.trim(),
        'p_audience': audience,
        'p_target_region': (cleanRegion == null || cleanRegion.isEmpty)
            ? null
            : cleanRegion,
      },
    );
    final created = AdminNotification.fromMap(asStringMap(data));
    final translated = await AutoTranslateService.instance.translateFields({
      'title_en': (ar: title.trim(), existingEn: null, titleCase: true),
      'body_en': (ar: body.trim(), existingEn: null, titleCase: false),
    });
    await _saveTranslationSafe('notifications', created.id, translated);
    await _localDb.saveNotifications([created]);
    try {
      await _client.functions.invoke(
        'send-push-notification',
        body: {'notification_id': created.id},
      );
    } catch (_) {}
    return created;
  }

  Future<DecartSettingsStatus> fetchDecartStatus() async {
    return retryCatalogRead(() async {
      final data = await _client.rpc('admin_decart_status');
      return DecartSettingsStatus.fromMap(asStringMap(data));
    });
  }

  Future<DecartCreditsBalance> fetchDecartCredits() async {
    return retryCatalogRead(() async {
      if (!NetworkMonitorService.instance.isOnline) {
        return const DecartCreditsBalance(
          configured: true,
          errorCode: 'offline',
        );
      }
      try {
        final response = await _client.functions.invoke(
          'decart-session',
          method: HttpMethod.get,
        );
        if (response.status == 405) {
          return const DecartCreditsBalance(
            configured: true,
            needsFunctionDeploy: true,
          );
        }
        final data = asStringMap(response.data);
        return DecartCreditsBalance.fromMap(data);
      } on FunctionException catch (e) {
        if (e.status == 405) {
          return const DecartCreditsBalance(
            configured: true,
            needsFunctionDeploy: true,
          );
        }
        return DecartCreditsBalance(
          configured: true,
          errorCode: 'http_${e.status}',
        );
      } catch (_) {
        return const DecartCreditsBalance(
          configured: true,
          errorCode: 'unavailable',
        );
      }
    });
  }

  Future<void> setDecartApiKey(String apiKey) async {
    await _client.rpc(
      'admin_set_decart_api_key',
      params: {'p_api_key': apiKey.trim()},
    );
  }

  Future<List<DecartApiKeyEntry>> fetchDecartKeys() async {
    return retryCatalogRead(() async {
      try {
        final data = await _client.rpc('admin_list_decart_keys');
        if (data is List) {
          return data
              .map(
                (e) => DecartApiKeyEntry.fromMap(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList();
        }
        return const [];
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202' || e.code == '42883') return const [];
        rethrow;
      }
    });
  }

  Future<void> addDecartApiKey({required String apiKey, String? label}) async {
    final trimmedLabel = label?.trim();
    try {
      await _client.rpc(
        'admin_add_decart_api_key',
        params: {
          'p_api_key': apiKey.trim(),
          if (trimmedLabel != null && trimmedLabel.isNotEmpty)
            'p_label': trimmedLabel,
        },
      );
    } on PostgrestException catch (e) {
      // Fallback to legacy single-key RPC if migration 027 is not applied yet.
      if (e.code == 'PGRST202' || e.code == '42883') {
        await setDecartApiKey(apiKey);
        return;
      }
      rethrow;
    }
  }

  Future<void> toggleDecartApiKey({
    required String id,
    required bool isActive,
  }) async {
    await _client.rpc(
      'admin_toggle_decart_api_key',
      params: {'p_id': id, 'p_is_active': isActive},
    );
  }

  Future<void> deleteDecartApiKey(String id) async {
    await _client.rpc('admin_delete_decart_api_key', params: {'p_id': id});
  }

  Future<DecartSettingsStatus> fetchViduStatus() async {
    return retryCatalogRead(() async {
      try {
        final data = await _client.rpc('admin_vidu_status');
        return DecartSettingsStatus.fromMap(asStringMap(data));
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202' || e.code == '42883') {
          return const DecartSettingsStatus(configured: false);
        }
        rethrow;
      }
    });
  }

  Future<DecartCreditsBalance> fetchViduCredits() async {
    return retryCatalogRead(() async {
      if (!NetworkMonitorService.instance.isOnline) {
        return const DecartCreditsBalance(
          configured: true,
          provider: TryonProvider.vidu,
          errorCode: 'offline',
        );
      }
      try {
        final response = await _client.functions.invoke(
          'vidu-tryon',
          method: HttpMethod.get,
        );
        if (response.status == 404 || response.status == 405) {
          return const DecartCreditsBalance(
            configured: true,
            provider: TryonProvider.vidu,
            needsFunctionDeploy: true,
          );
        }
        final data = asStringMap(response.data);
        return DecartCreditsBalance.fromMap(
          data,
          defaultProvider: TryonProvider.vidu,
        );
      } on FunctionException catch (e) {
        if (e.status == 404 || e.status == 405) {
          return const DecartCreditsBalance(
            configured: true,
            provider: TryonProvider.vidu,
            needsFunctionDeploy: true,
          );
        }
        return DecartCreditsBalance(
          configured: true,
          provider: TryonProvider.vidu,
          errorCode: 'http_${e.status}',
        );
      } catch (_) {
        return const DecartCreditsBalance(
          configured: true,
          provider: TryonProvider.vidu,
          errorCode: 'unavailable',
        );
      }
    });
  }

  Future<List<DecartApiKeyEntry>> fetchViduKeys() async {
    return retryCatalogRead(() async {
      try {
        final data = await _client.rpc('admin_list_vidu_keys');
        if (data is List) {
          return data
              .map(
                (e) => DecartApiKeyEntry.fromMap(
                  Map<String, dynamic>.from(e as Map),
                  estimateDecartUsd: false,
                ),
              )
              .toList();
        }
        return const [];
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202' || e.code == '42883') return const [];
        rethrow;
      }
    });
  }

  Future<void> addViduApiKey({required String apiKey, String? label}) async {
    final trimmedLabel = label?.trim();
    await _client.rpc(
      'admin_add_vidu_api_key',
      params: {
        'p_api_key': apiKey.trim(),
        if (trimmedLabel != null && trimmedLabel.isNotEmpty)
          'p_label': trimmedLabel,
      },
    );
  }

  Future<void> toggleViduApiKey({
    required String id,
    required bool isActive,
  }) async {
    await _client.rpc(
      'admin_toggle_vidu_api_key',
      params: {'p_id': id, 'p_is_active': isActive},
    );
  }

  Future<void> deleteViduApiKey(String id) async {
    await _client.rpc('admin_delete_vidu_api_key', params: {'p_id': id});
  }

  Future<TryonCostControls> setTryonProvider(TryonProvider provider) async {
    final data = await _client.rpc(
      'admin_set_tryon_provider',
      params: {'p_provider': provider.apiValue},
    );
    return TryonCostControls.fromMap(asStringMap(data));
  }

  Future<TryonCostControls> fetchTryonControls() async {
    return retryCatalogRead(() async {
      final data = await _client.rpc('admin_get_tryon_controls');
      return TryonCostControls.fromMap(asStringMap(data));
    });
  }

  Future<TryonCostControls> updateTryonControls({
    required bool enabled,
    required int sessionDurationSeconds,
    required int dailyAttemptsLimit,
    TryonProvider? activeProvider,
  }) async {
    final data = await _client.rpc(
      'admin_update_tryon_controls',
      params: {
        'p_enabled': enabled,
        'p_session_duration_seconds': sessionDurationSeconds,
        'p_daily_attempts_limit': dailyAttemptsLimit,
        if (activeProvider != null)
          'p_active_provider': activeProvider.apiValue,
      },
    );
    return TryonCostControls.fromMap(asStringMap(data));
  }

  Future<List<PlatformSetting>> fetchSettings() async {
    return retryCatalogRead(() async {
      final readFallback = ReadFallback();
      try {
        final rows = await _client
            .from('platform_settings')
            .select()
            .order('key');
        final settings = (rows as List)
            .map(
              (row) => PlatformSetting.fromMap(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .toList();
        unawaited(_localDb.savePlatformSettings(settings));
        return settings;
      } catch (e) {
        readFallback.capture(e);
        if (_isNetworkError(e)) {
          NetworkMonitorService.instance.reportNetworkFailure();
        } else if (!_isStatementTimeoutError(e)) {
          rethrow;
        }
      }
      return readFallback.require(await _localDb.getPlatformSettings());
    });
  }

  Future<PlatformSetting> updateSetting({
    required String key,
    required String value,
  }) async {
    if (NetworkMonitorService.instance.isOnline) {
      try {
        final data = await _client.rpc(
          'admin_update_setting',
          params: {'p_key': key, 'p_value': value},
        );
        final setting = PlatformSetting.fromMap(asStringMap(data));
        await _localDb.savePlatformSettings([setting]);
        return setting;
      } catch (e) {
        if (!_isNetworkError(e)) rethrow;
        NetworkMonitorService.instance.reportNetworkFailure();
      }
    }

    final setting = PlatformSetting(key: key, value: value, label: key);
    await _localDb.savePlatformSettings([setting]);

    final adminId = await _resolveUserId();
    if (adminId != null) {
      await OfflineSyncEngine.instance.enqueue(
        id: 'admin_setting_$key',
        userId: adminId,
        actionType: 'admin_update_setting',
        entityId: key,
        payload: {'key': key, 'value': value},
      );
    }
    return setting;
  }

  Future<SeasonalAppIconConfig> fetchSeasonalAppIconConfig() async {
    return AppLauncherIconService.instance.syncFromServer(force: true);
  }

  Future<SeasonalAppIconConfig> saveSeasonalAppIcon({
    required SeasonalAppIcon icon,
    DateTime? startsAt,
    DateTime? endsAt,
  }) async {
    final raw = await _client.rpc(
      'admin_set_app_icon',
      params: {
        'p_icon_key': icon.key,
        'p_starts_at': startsAt?.toUtc().toIso8601String(),
        'p_ends_at': endsAt?.toUtc().toIso8601String(),
      },
    );
    final config = SeasonalAppIconConfig.fromMap(asStringMap(raw));
    await AppLauncherIconService.instance.applyConfig(config);
    return config;
  }

  Future<List<PaymentMethod>> fetchPaymentMethods({
    bool activeOnly = false,
  }) async {
    return retryCatalogRead(() async {
      var query = _client.from('payment_methods').select();
      if (activeOnly) {
        query = query.eq('is_active', true);
      }
      final rows = await query
          .order('sort_order', ascending: true)
          .order('name', ascending: true);
      return (rows as List)
          .map((row) => PaymentMethod.fromMap(asStringMap(row)))
          .toList();
    });
  }

  Future<PaymentMethod> upsertPaymentMethod({
    String? id,
    required String name,
    required String accountNumber,
    String type = 'bank',
    String? nameEn,
    String? iban,
    String? accountHolder,
    String? instructions,
    bool isActive = true,
    int sortOrder = 0,
  }) async {
    await NetworkGuard.ensureOnline();
    final resolvedNameEn = (nameEn?.trim().isNotEmpty ?? false)
        ? nameEn!.trim()
        : await AutoTranslateService.instance.translateToEnglish(
            name.trim(),
            titleCase: true,
          );
    final data = await _client.rpc(
      'admin_upsert_payment_method',
      params: {
        'p_name': name.trim(),
        'p_account_number': accountNumber.trim(),
        'p_type': type,
        'p_name_en': resolvedNameEn,
        'p_iban': (iban?.trim().isEmpty ?? true) ? null : iban!.trim(),
        'p_account_holder': (accountHolder?.trim().isEmpty ?? true)
            ? null
            : accountHolder!.trim(),
        'p_instructions': (instructions?.trim().isEmpty ?? true)
            ? null
            : instructions!.trim(),
        'p_is_active': isActive,
        'p_sort_order': sortOrder,
        'p_id': id,
      },
    );
    return PaymentMethod.fromMap(asStringMap(data));
  }

  Future<PaymentMethod> togglePaymentMethod({
    required String id,
    required bool isActive,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'admin_toggle_payment_method',
      params: {'p_id': id, 'p_is_active': isActive},
    );
    return PaymentMethod.fromMap(asStringMap(data));
  }

  Future<void> deletePaymentMethod(String id) async {
    await NetworkGuard.ensureOnline();
    await _client.rpc('admin_delete_payment_method', params: {'p_id': id});
  }

  // ---------------------------------------------------------------------------
  // Subscriptions & 100% Per-Shop Financial Statements / Payouts
  // ---------------------------------------------------------------------------

  Future<List<SubscriptionPlan>> fetchSubscriptionPlans({
    bool activeOnly = false,
  }) async {
    return retryCatalogRead(() async {
      var query = _client.from('subscription_plans').select();
      if (activeOnly) {
        query = query.eq('is_active', true);
      }
      final rows = await query
          .order('sort_order', ascending: true)
          .order('price', ascending: true);
      return (rows as List)
          .map((row) => SubscriptionPlan.fromMap(asStringMap(row)))
          .toList();
    });
  }

  Future<SubscriptionPlan> upsertSubscriptionPlan({
    String? id,
    required String name,
    String? nameEn,
    String? description,
    required double price,
    required int durationDays,
    bool isActive = true,
    int sortOrder = 0,
  }) async {
    await NetworkGuard.ensureOnline();
    final resolvedNameEn = (nameEn?.trim().isNotEmpty ?? false)
        ? nameEn!.trim()
        : await AutoTranslateService.instance.translateToEnglish(
            name.trim(),
            titleCase: true,
          );
    final data = await _client.rpc(
      'admin_upsert_subscription_plan',
      params: {
        'p_id': id,
        'p_name': name.trim(),
        'p_name_en': resolvedNameEn,
        'p_description': (description?.trim().isEmpty ?? true)
            ? null
            : description!.trim(),
        'p_price': price,
        'p_duration_days': durationDays,
        'p_is_active': isActive,
        'p_sort_order': sortOrder,
      },
    );
    return SubscriptionPlan.fromMap(asStringMap(data));
  }

  Future<SubscriptionPlan> toggleSubscriptionPlan({
    required String id,
    required bool isActive,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'admin_toggle_subscription_plan',
      params: {'p_id': id, 'p_is_active': isActive},
    );
    return SubscriptionPlan.fromMap(asStringMap(data));
  }

  Future<void> deleteSubscriptionPlan(String id) async {
    await NetworkGuard.ensureOnline();
    await _client.rpc('admin_delete_subscription_plan', params: {'p_id': id});
  }

  Future<AdminSubscriptionPayoutOverview>
  fetchSubscriptionPayoutOverview() async {
    return retryCatalogRead(() async {
      await NetworkGuard.ensureOnline();
      final data = await _client.rpc(
        'get_admin_subscription_and_payout_overview',
      );
      return AdminSubscriptionPayoutOverview.fromMap(asStringMap(data));
    });
  }

  Future<ShopFinancialStatement> fetchShopFinancialStatement(
    String shopId,
  ) async {
    return retryCatalogRead(() async {
      await NetworkGuard.ensureOnline();
      final data = await _client.rpc(
        'get_shop_financial_statement',
        params: {'p_shop_id': shopId},
      );
      return ShopFinancialStatement.fromMap(asStringMap(data));
    });
  }

  Future<ShopSubscriptionRecord> reviewSubscription({
    required String subscriptionId,
    required bool approve,
    String? rejectionReason,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'admin_review_subscription',
      params: {
        'p_subscription_id': subscriptionId,
        'p_approve': approve,
        'p_rejection_reason': (rejectionReason?.trim().isEmpty ?? true)
            ? null
            : rejectionReason!.trim(),
      },
    );
    return ShopSubscriptionRecord.fromMap(asStringMap(data));
  }

  Future<String> uploadPayoutReceipt({
    required Uint8List bytes,
    required String fileName,
    String? contentType,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('يجب تسجيل الدخول أولاً');
    }
    final compressed = await AppImageCompressor.compressForUpload(
      bytes: bytes,
      fileName: fileName,
      contentType: contentType,
      preset: ImageCompressPreset.receipt,
    );
    final ext = p.extension(compressed.fileName).toLowerCase();
    final safeExt =
        (ext == '.png' || ext == '.webp' || ext == '.jpeg' || ext == '.jpg')
        ? ext
        : '.jpg';
    final path =
        '$userId/payouts/${DateTime.now().millisecondsSinceEpoch}$safeExt';
    await _client.storage
        .from('payment-receipts')
        .uploadBinary(
          path,
          compressed.bytes,
          fileOptions: FileOptions(
            upsert: true,
            contentType: compressed.contentType,
          ),
        );
    return _client.storage.from('payment-receipts').getPublicUrl(path);
  }

  Future<ShopPayoutRecord> recordShopPayout({
    required String shopId,
    required double amount,
    String paymentMethod = 'bank_transfer',
    String? referenceNo,
    String? receiptUrl,
    String? notes,
  }) async {
    await NetworkGuard.ensureOnline();
    final data = await _client.rpc(
      'admin_record_shop_payout',
      params: {
        'p_shop_id': shopId,
        'p_amount': amount,
        'p_payment_method': paymentMethod,
        'p_reference_no': (referenceNo?.trim().isEmpty ?? true)
            ? null
            : referenceNo!.trim(),
        'p_receipt_url': (receiptUrl?.trim().isEmpty ?? true)
            ? null
            : receiptUrl!.trim(),
        'p_notes': (notes?.trim().isEmpty ?? true) ? null : notes!.trim(),
      },
    );
    return ShopPayoutRecord.fromMap(asStringMap(data));
  }

  /// Batch-translates existing Arabic marketplace content missing English fields
  /// and saves them permanently in Supabase via `save_entity_translation`.
  Future<({int translated, int skipped})> backfillMissingTranslations({
    void Function(int done, int total)? onProgress,
  }) async {
    await NetworkGuard.ensureOnline();

    final tasks = <Future<bool> Function()>[];

    // 1) Categories
    final cats = await _client
        .from('categories')
        .select('id, name, name_en, description, description_en')
        .isFilter('name_en', null)
        .limit(100);
    for (final raw in (cats as List)) {
      final row = asStringMap(raw);
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      tasks.add(() async {
        final fields = await AutoTranslateService.instance.translateFields({
          'name_en': (
            ar: row['name']?.toString(),
            existingEn: row['name_en']?.toString(),
            titleCase: true,
          ),
          'description_en': (
            ar: row['description']?.toString(),
            existingEn: row['description_en']?.toString(),
            titleCase: false,
          ),
        });
        if (fields.values.every((v) => v == null || v.trim().isEmpty)) {
          return false;
        }
        await _saveTranslationSafe('categories', id, fields);
        return true;
      });
    }

    // 2) Shops
    final shops = await _client
        .from('shops')
        .select('id, name, name_en, description, description_en')
        .isFilter('name_en', null)
        .limit(100);
    for (final raw in (shops as List)) {
      final row = asStringMap(raw);
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      tasks.add(() async {
        final fields = await AutoTranslateService.instance.translateFields({
          'name_en': (
            ar: row['name']?.toString(),
            existingEn: row['name_en']?.toString(),
            titleCase: true,
          ),
          'description_en': (
            ar: row['description']?.toString(),
            existingEn: row['description_en']?.toString(),
            titleCase: false,
          ),
        });
        if (fields.values.every((v) => v == null || v.trim().isEmpty)) {
          return false;
        }
        await _saveTranslationSafe('shops', id, fields);
        return true;
      });
    }

    // 3) Banners
    final banners = await _client
        .from('banners')
        .select(
          'id, title, title_en, subtitle, subtitle_en, cta_label, cta_label_en, style_config',
        )
        .isFilter('title_en', null)
        .limit(80);
    for (final raw in (banners as List)) {
      final row = asStringMap(raw);
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      final styleCfg = BannerStyleConfig.fromMap(row['style_config']);
      tasks.add(() async {
        final fields = await AutoTranslateService.instance.translateFields({
          'title_en': (
            ar: row['title']?.toString(),
            existingEn: row['title_en']?.toString(),
            titleCase: true,
          ),
          'subtitle_en': (
            ar: row['subtitle']?.toString(),
            existingEn: row['subtitle_en']?.toString(),
            titleCase: false,
          ),
          'cta_label_en': (
            ar: row['cta_label']?.toString(),
            existingEn: row['cta_label_en']?.toString(),
            titleCase: true,
          ),
          'badge_text_en': (
            ar: styleCfg.badgeText,
            existingEn: styleCfg.badgeTextEn,
            titleCase: true,
          ),
        });
        if (fields.values.every((v) => v == null || v.trim().isEmpty)) {
          return false;
        }
        await _saveTranslationSafe('banners', id, fields);
        return true;
      });
    }

    // 4) Products
    final products = await _client
        .from('products')
        .select(
          'id, name, name_en, description, description_en, offer_title, offer_title_en',
        )
        .neq('status', 'deleted')
        .isFilter('name_en', null)
        .limit(150);
    for (final raw in (products as List)) {
      final row = asStringMap(raw);
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      tasks.add(() async {
        final fields = await AutoTranslateService.instance.translateFields({
          'name_en': (
            ar: row['name']?.toString(),
            existingEn: row['name_en']?.toString(),
            titleCase: true,
          ),
          'description_en': (
            ar: row['description']?.toString(),
            existingEn: row['description_en']?.toString(),
            titleCase: false,
          ),
          'offer_title_en': (
            ar: row['offer_title']?.toString(),
            existingEn: row['offer_title_en']?.toString(),
            titleCase: true,
          ),
        });
        if (fields.values.every((v) => v == null || v.trim().isEmpty)) {
          return false;
        }
        await _saveTranslationSafe('products', id, fields);
        return true;
      });
    }

    // 5) Notifications
    final notifications = await _client
        .from('notifications')
        .select('id, title, title_en, body, body_en')
        .isFilter('title_en', null)
        .order('created_at', ascending: false)
        .limit(60);
    for (final raw in (notifications as List)) {
      final row = asStringMap(raw);
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      tasks.add(() async {
        final fields = await AutoTranslateService.instance.translateFields({
          'title_en': (
            ar: row['title']?.toString(),
            existingEn: row['title_en']?.toString(),
            titleCase: true,
          ),
          'body_en': (
            ar: row['body']?.toString(),
            existingEn: row['body_en']?.toString(),
            titleCase: false,
          ),
        });
        if (fields.values.every((v) => v == null || v.trim().isEmpty)) {
          return false;
        }
        await _saveTranslationSafe('notifications', id, fields);
        return true;
      });
    }

    final total = tasks.length;
    var done = 0;
    var translated = 0;
    var skipped = 0;
    onProgress?.call(0, total);

    // Run in gentle batches of 4 so we stay fast yet polite to the translator
    const batchSize = 4;
    for (var i = 0; i < tasks.length; i += batchSize) {
      final slice = tasks.sublist(
        i,
        (i + batchSize > tasks.length) ? tasks.length : i + batchSize,
      );
      final batchResults = await Future.wait(slice.map((fn) => fn()));
      for (final ok in batchResults) {
        done++;
        if (ok) {
          translated++;
        } else {
          skipped++;
        }
      }
      onProgress?.call(done, total);
    }

    invalidateCatalogCache();
    return (translated: translated, skipped: skipped);
  }

  bool _isNetworkError(Object error) => AppErrorMapper.isNetworkError(error);

  String mapError(Object error) => AppErrorMapper.message(error);
}
