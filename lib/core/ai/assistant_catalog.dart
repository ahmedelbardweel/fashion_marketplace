import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/domain/models/user_role.dart';
import '../../features/customer/domain/models/customer_product.dart';
import 'assistant_intent.dart';
import 'outfit_search.dart';
import 'product_traits.dart';

class AssistantAccessException implements Exception {
  const AssistantAccessException([this.reason = 'access_denied']);
  final String reason;
  @override
  String toString() => 'AssistantAccessException($reason)';
}

abstract interface class AssistantCatalogReader {
  Future<List<CustomerProduct>> search(AssistantIntent intent);
  Future<CustomerProduct?> details(String productId);
}

/// All reads use the signed-in Supabase client and existing database RLS.
/// No service key, model-authored queries or offline private-data fallback.
class AssistantCatalog implements AssistantCatalogReader {
  AssistantCatalog(this.client, {required this.userId, required this.role});
  final SupabaseClient client;
  final String userId;
  final UserRole role;

  static const _detailSelectFull = '''
      id,shop_id,category_id,name,name_en,description,description_en,details,
      price,original_price,discount_amount,discount_percent,offer_title,offer_starts_at,offer_ends_at,status,
      shops:shops!inner(name,status),
      variants:product_variants(id,product_id,color,size,stock,is_active),
      images:product_images(id,product_id,file_path,kind,sort_order)
    ''';

  static const _detailSelectBase = '''
      id,shop_id,category_id,name,description,details,
      price,original_price,discount_amount,discount_percent,offer_title,offer_starts_at,offer_ends_at,status,
      shops:shops!inner(name,status),
      variants:product_variants(id,product_id,color,size,stock,is_active),
      images:product_images(id,product_id,file_path,kind,sort_order)
    ''';

  Future<String?> _authorize() async {
    if (client.auth.currentUser?.id != userId) {
      throw const AssistantAccessException('session_mismatch');
    }
    final profile = await client
        .from('profiles')
        .select('role,is_active')
        .eq('id', userId)
        .single();
    if (profile['is_active'] != true || profile['role'] != role.value) {
      throw const AssistantAccessException('profile_role_or_inactive');
    }
    if (role != UserRole.shop) return null;
    final shop = await client
        .from('shops')
        .select('id')
        .eq('owner_id', userId)
        .maybeSingle();
    if (shop == null) throw const AssistantAccessException('missing_shop');
    return shop['id'] as String;
  }

  @override
  Future<List<CustomerProduct>> search(AssistantIntent intent) async {
    final useLowStock = intent.lowStock && role != UserRole.customer;
    final shopId = await _authorize().timeout(const Duration(seconds: 15));
    if (intent.needsRanking) {
      return _outfits(intent, shopId, useLowStock);
    }

    // Fast primary path: use the indexed server RPC `get_catalog_page`
    // (runs in <50ms even on 100k+ products, handles Arabic/English search).
    if (!useLowStock) {
      try {
        final raw = await client
            .rpc(
              'get_catalog_page',
              params: {
                'p_category_ids': null,
                'p_shop_id': shopId,
                'p_search': intent.query.isEmpty ? null : intent.query,
                'p_min_price': intent.minPrice,
                'p_max_price': intent.maxPrice,
                'p_color': intent.color.isEmpty ? null : intent.color,
                'p_size': intent.size.isEmpty ? null : intent.size,
                'p_in_stock_only': intent.inStock,
                'p_min_rating': null,
                'p_sort': intent.cheapestFirst ? 'price_asc' : 'newest',
                'p_limit': 6,
                'p_cursor': null,
              },
            )
            .timeout(const Duration(seconds: 15));
        _checkSession();
        if (raw is List) {
          final items = raw
              .cast<Map<String, dynamic>>()
              .map(CustomerProduct.fromLiteFeedMap)
              .where(
                (p) =>
                    (shopId == null || p.shopId == shopId) &&
                    (intent.minPrice == null ||
                        p.effectivePrice >= intent.minPrice!) &&
                    (intent.maxPrice == null ||
                        p.effectivePrice <= intent.maxPrice!),
              )
              .toList();
          if (role != UserRole.customer || items.isEmpty) return items;
          // Some versions of the feed RPC only check publication status.
          final visible = await client
              .from('products')
              .select('id,shops!inner(status)')
              .inFilter('id', items.map((p) => p.id).toList())
              .eq('status', 'published')
              .eq('shops.status', 'approved')
              .timeout(const Duration(seconds: 15));
          _checkSession();
          final ids = visible.map((row) => row['id']).toSet();
          return items.where((p) => ids.contains(p.id)).toList();
        }
      } on PostgrestException catch (e) {
        debugPrint('Assistant get_catalog_page fallback: $e');
      }
    }

    // Fallback direct query (for lowStock or when RPC is unavailable).
    final filterVariants =
        intent.color.isNotEmpty ||
        intent.size.isNotEmpty ||
        intent.inStock ||
        useLowStock;

    var query = client.from('products').select('''
      id,shop_id,category_id,name,description,details,
      price,original_price,discount_amount,discount_percent,offer_title,offer_starts_at,offer_ends_at,status,
      shops:shops!inner(name,status),
      variants:product_variants(id,product_id,color,size,stock,is_active),
      images:product_images(id,product_id,file_path,kind,sort_order)
      ${filterVariants ? ',matching:product_variants!inner(color,size,stock,is_active)' : ''}
    ''');
    if (role == UserRole.customer) {
      query = query.eq('status', 'published').eq('shops.status', 'approved');
    } else {
      query = query.neq('status', 'deleted');
    }
    if (shopId != null) query = query.eq('shop_id', shopId);
    if (intent.query.isNotEmpty) {
      final words = intent.query
          .split(RegExp(r'\s+'))
          .where((w) => w.trim().isNotEmpty)
          .take(4);
      for (final word in words) {
        query = query.ilike('name', '%${word.trim()}%');
      }
    }
    if (intent.minPrice != null) query = query.gte('price', intent.minPrice!);
    if (intent.maxPrice != null) query = query.lte('price', intent.maxPrice!);
    if (filterVariants) {
      query = query.eq('matching.is_active', true);
      if (intent.color.isNotEmpty) {
        query = query.eq('matching.color', intent.color);
      }
      if (intent.size.isNotEmpty) {
        query = query.eq('matching.size', intent.size);
      }
      if (intent.inStock || intent.color.isNotEmpty || intent.size.isNotEmpty) {
        query = query.gt('matching.stock', 0);
      }
      if (useLowStock) query = query.lte('matching.stock', 3);
    }
    final rows = await query
        .order(
          intent.cheapestFirst ? 'price' : 'created_at',
          ascending: intent.cheapestFirst,
        )
        .limit(6)
        .timeout(const Duration(seconds: 20));
    _checkSession();
    return rows
        .map(_product)
        .where(
          (p) =>
              (intent.minPrice == null ||
                  p.effectivePrice >= intent.minPrice!) &&
              (intent.maxPrice == null || p.effectivePrice <= intent.maxPrice!),
        )
        .toList();
  }

  Future<List<CustomerProduct>> _outfits(
    AssistantIntent intent,
    String? shopId,
    bool lowStock,
  ) async {
    final plan = OutfitSearch(intent);
    Future<List<CustomerProduct>> fetch(bool bilingual) async {
      final columns = bilingual ? _detailSelectFull : _detailSelectBase;
      var query = client
          .from('products')
          .select(
            '$columns,matching:product_variants!inner(stock,is_active,size,color)',
          )
          .eq('matching.is_active', true)
          .gt('matching.stock', 0);
      if (role == UserRole.customer) {
        query = query.eq('status', 'published').eq('shops.status', 'approved');
      } else {
        query = query.neq('status', 'deleted');
      }
      if (shopId != null) query = query.eq('shop_id', shopId);
      if (lowStock) query = query.lte('matching.stock', 3);
      if (intent.size.isNotEmpty) {
        query = query.eq('matching.size', intent.size);
      }
      if (intent.color.isNotEmpty) {
        query = query.eq('matching.color', intent.color);
      }
      final terms = plan.retrievalTerms;
      if (terms.isNotEmpty || plan.retrievalTags.isNotEmpty) {
        final fields = [
          'name',
          'description',
          if (bilingual) ...['name_en', 'description_en'],
          if (intent.style == OutfitStyle.any) ...[
            'details->>material',
            'details->>material_en',
            'details->>fabric',
            'details->>season',
          ] else ...[
            'details->>style',
            'details->>occasion',
          ],
        ];
        query = query.or(
          [
            for (final key in plan.retrievalTags)
              'details->${ProductTraits.field}->>$key.eq.true',
            for (final field in fields)
              for (final term in terms) '$field.ilike.*$term*',
          ].join(','),
        );
      }
      final rows = await query
          .order(
            intent.cheapestFirst ? 'price' : 'created_at',
            ascending: intent.cheapestFirst,
          )
          .limit(90)
          .timeout(const Duration(seconds: 15));
      _checkSession();
      return plan.rank(rows.map(_product));
    }

    try {
      return await fetch(true);
    } on PostgrestException catch (e) {
      if (e.code != '42703') rethrow;
      return fetch(false);
    }
  }

  @override
  Future<CustomerProduct?> details(String productId) async {
    final shopId = await _authorize().timeout(const Duration(seconds: 15));
    Map<String, dynamic>? row;
    try {
      row = await _fetchDetailRow(productId, shopId, _detailSelectFull);
    } on PostgrestException catch (e) {
      if (e.code == '42703') {
        row = await _fetchDetailRow(productId, shopId, _detailSelectBase);
      } else {
        rethrow;
      }
    }
    _checkSession();
    return row == null ? null : _product(row);
  }

  Future<Map<String, dynamic>?> _fetchDetailRow(
    String productId,
    String? shopId,
    String selectColumns,
  ) async {
    var query = client
        .from('products')
        .select(selectColumns)
        .eq('id', productId);
    if (shopId != null) query = query.eq('shop_id', shopId);
    if (role == UserRole.customer) {
      query = query.eq('status', 'published').eq('shops.status', 'approved');
    } else {
      query = query.neq('status', 'deleted');
    }
    return query.maybeSingle().timeout(const Duration(seconds: 20));
  }

  void _checkSession() {
    if (client.auth.currentUser?.id != userId) {
      throw const AssistantAccessException('session_changed');
    }
  }

  static CustomerProduct _product(Map<String, dynamic> row) {
    final map = {...row, 'shop_name': (row['shops'] as Map?)?['name']};
    final images =
        (row['images'] as List? ?? [])
            .map(
              (v) => ProductImage.fromMap(Map<String, dynamic>.from(v as Map)),
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return CustomerProduct.fromMap(
      map,
      variants: (row['variants'] as List? ?? [])
          .map(
            (v) => ProductVariant.fromMap(Map<String, dynamic>.from(v as Map)),
          )
          .toList(),
      images: images,
    );
  }
}
