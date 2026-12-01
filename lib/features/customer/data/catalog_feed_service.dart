import 'dart:convert';
import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/cache/app_memory_cache.dart';
import '../../../core/network/catalog_retry.dart';
import '../../../core/pagination/paginated_state.dart';
import '../domain/models/customer_product.dart';

/// Versioned RPC: filters and keyset pagination run on PostgreSQL, not the phone.
class CatalogFeedService {
  CatalogFeedService(this.client);
  final SupabaseClient client;

  Future<PaginatedPage<CustomerProduct>> fetch({
    required Map<String, dynamic> filters,
    required int limit,
    Map<String, dynamic>? cursor,
    bool forceRefresh = false,
    String? excludeProductId,
    String rpc = 'get_catalog_page',
  }) async {
    final params = {
      ...filters,
      'p_limit': excludeProductId == null ? limit : limit + 1,
      'p_cursor': cursor,
    };
    final key =
        'customer:feed:v2:$rpc:${client.auth.currentUser?.id ?? 'anon'}:'
        '${jsonEncode(params)}:exclude:${excludeProductId ?? ''}';
    return AppMemoryCache.instance.fetchCached(
      key,
      ttl: const Duration(minutes: 3),
      forceRefresh: forceRefresh,
      loader: () => retryCatalogRead(() async {
        final timing = developer.TimelineTask()
          ..start(
            'catalog_page',
            arguments: {'limit': limit, 'hasCursor': cursor != null},
          );
        try {
          final raw = await client.rpc(rpc, params: params);
          if (raw is! List) {
            throw const FormatException('Invalid catalog response');
          }
          // Fetch one extra row only when excluding the open product. The next
          // cursor belongs to the last DISPLAYED row, not an unused lookahead.
          final rows = raw
              .cast<Map<String, dynamic>>()
              .where((row) => row['id'] != excludeProductId)
              .take(limit)
              .toList();
          final items = rows.map(CustomerProduct.fromLiteFeedMap).toList();
          return PaginatedPage<CustomerProduct>(
            items: items,
            rawCount: rows.length,
            nextCursor: rows.length == limit && rows.isNotEmpty
                ? Map<String, dynamic>.from(rows.last['cursor'] as Map)
                : null,
          );
        } finally {
          timing.finish();
        }
      }),
    );
  }
}

/// Each filter generation owns its cursor chain, including speculative prefetch.
PageFetcher<T> cursorPageFetcher<T>(
  Future<PaginatedPage<T>> Function(
    int offset,
    int limit,
    Map<String, dynamic>? cursor,
  )
  fetch,
) {
  final cursors = <int, Map<String, dynamic>>{};
  var generation = 0;
  return (offset, limit) async {
    if (offset == 0) {
      generation++;
      cursors.clear();
    }
    final requestGeneration = generation;
    final page = await fetch(offset, limit, cursors[offset]);
    if (requestGeneration == generation && page.nextCursor != null) {
      cursors.removeWhere((previousOffset, _) => previousOffset < offset);
      cursors[offset + page.effectiveRawCount] = page.nextCursor!;
    }
    return page;
  };
}
