import 'dart:async';
import 'dart:convert';

import 'package:fashion_marketplace/core/cache/app_memory_cache.dart';
import 'package:fashion_marketplace/core/network/catalog_retry.dart';
import 'package:fashion_marketplace/core/network/network_guard.dart';
import 'package:fashion_marketplace/core/pagination/paginated_state.dart';
import 'package:fashion_marketplace/features/customer/data/catalog_feed_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() => AppMemoryCache.instance.clear());

  test(
    'invalidated in-flight cache never overwrites a newer refresh',
    () async {
      final cache = AppMemoryCache.instance;
      final old = Completer<String>();
      final stale = cache.fetchCached(
        'feed',
        ttl: const Duration(minutes: 1),
        loader: () => old.future,
      );
      cache.invalidate('feed');
      await cache.fetchCached(
        'feed',
        ttl: const Duration(minutes: 1),
        loader: () async => 'new',
      );
      old.complete('old');
      await stale;
      expect(cache.getFresh<String>('feed'), 'new');
    },
  );

  test(
    'slow local storage never delays starting the network request',
    () async {
      var started = false;
      final cache = Completer<PaginatedPage<String>?>();
      final notifier = PaginatedListNotifier<String>(
        autoLoad: false,
        initialCacheLoader: (_) => cache.future,
        fetcher: (_, _) async {
          started = true;
          return const PaginatedPage(items: ['fresh']);
        },
      );
      final pending = notifier.loadInitial();
      expect(started, isTrue);
      await pending;
      expect(notifier.state.items, ['fresh']);
      cache.complete(const PaginatedPage(items: ['stale']));
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.items, ['fresh']);
      notifier.dispose();
    },
  );

  test(
    'cold install transport failure stays an error, never empty success',
    () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.com',
        'anon',
        httpClient: MockClient((_) async {
          calls++;
          throw AppNetworkException.unreachable();
        }),
      );
      final notifier = PaginatedListNotifier<dynamic>(
        autoLoad: false,
        fetcher: (_, limit) =>
            CatalogFeedService(client).fetch(filters: {}, limit: limit),
      );
      await notifier.loadInitial();
      expect(notifier.state.hasError, isTrue);
      expect(notifier.state.isEmpty, isFalse);
      expect(calls, 2);
      notifier.dispose();
      await client.dispose();
    },
  );

  test('successful empty server response is a genuine empty state', () async {
    final client = SupabaseClient(
      'https://example.com',
      'anon',
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final notifier = PaginatedListNotifier<dynamic>(
      autoLoad: false,
      fetcher: (_, limit) =>
          CatalogFeedService(client).fetch(filters: {}, limit: limit),
    );
    await notifier.loadInitial();
    expect(notifier.state.isEmpty, isTrue);
    expect(notifier.state.hasMore, isFalse);
    notifier.dispose();
    await client.dispose();
  });

  test(
    'cursor sent to the server, with a bounded page and server-side search',
    () async {
      final requests = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://example.com',
        'anon',
        httpClient: MockClient((request) async {
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode([
              {
                'id': 'p1',
                'name': 'قميص',
                'price': 50,
                'cursor': {
                  'id': 'p1',
                  'created_at': '2026-01-01',
                  'sort': 'newest',
                },
              },
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final service = CatalogFeedService(client);
      final fetcher = cursorPageFetcher(
        (offset, limit, cursor) => service.fetch(
          filters: {'p_search': 'قميص', 'p_sort': 'newest'},
          limit: limit,
          cursor: cursor,
        ),
      );
      await fetcher(0, 1);
      await fetcher(1, 1);
      expect(requests.last['p_cursor']['id'], 'p1');
      expect(requests.last['p_search'], 'قميص');
      expect(requests.last['p_limit'], 1);
      expect(requests.last.containsKey('p_offset'), isFalse);
      await client.dispose();
    },
  );

  test('stale prefetch cannot overwrite a refreshed cursor chain', () async {
    final oldNext = Completer<PaginatedPage<String>>();
    final observed = <Map<String, dynamic>?>[];
    var firstPages = 0;
    final fetcher = cursorPageFetcher<String>((offset, limit, cursor) async {
      observed.add(cursor);
      if (offset == 0) {
        return PaginatedPage(
          items: ['first'],
          nextCursor: {'id': 'start${++firstPages}'},
        );
      }
      if (cursor?['id'] == 'start1') return oldNext.future;
      return const PaginatedPage(
        items: ['new'],
        nextCursor: {'id': 'new-next'},
      );
    });
    await fetcher(0, 1);
    final stale = fetcher(1, 1);
    await fetcher(0, 1);
    await fetcher(1, 1);
    oldNext.complete(
      const PaginatedPage(items: ['old'], nextCursor: {'id': 'old-next'}),
    );
    await stale;
    await fetcher(2, 1);
    expect(observed.last?['id'], 'new-next');
  });

  test(
    'cached cards stay visible on failed refresh and pagination waits',
    () async {
      final gate = Completer<PaginatedPage<String>>();
      var calls = 0;
      final notifier = PaginatedListNotifier<String>(
        autoLoad: false,
        pageSize: 1,
        initialCacheLoader: (_) async => const PaginatedPage(items: ['cached']),
        fetcher: (_, _) {
          calls++;
          return gate.future;
        },
      );
      final loading = notifier.loadInitial();
      await Future<void>.delayed(Duration.zero);
      await notifier.loadMore();
      expect(calls, 1);
      expect(notifier.state.items, ['cached']);
      gate.completeError(AppNetworkException.unreachable());
      await loading;
      expect(notifier.state.items, ['cached']);
      expect(notifier.state.loadMoreError, isNotNull);
      notifier.dispose();
    },
  );

  test(
    'retry is bounded, never replays offline or validation failures',
    () async {
      var calls = 0;
      final value = await retryCatalogRead(() async {
        if (++calls == 1) throw TimeoutException('slow');
        return 7;
      }, delay: (_) async {});
      expect(value, 7);
      expect(calls, 2);
      for (final error in [
        AppNetworkException.noInternet(),
        const FormatException('bad'),
      ]) {
        calls = 0;
        await expectLater(
          retryCatalogRead(() async {
            calls++;
            throw error;
          }, delay: (_) async {}),
          throwsA(same(error)),
        );
        expect(calls, 1);
      }
    },
  );
}
