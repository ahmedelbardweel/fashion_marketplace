import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'network_guard.dart';

final Object _readRetryScope = Object();

/// Retry reads only. Never replay mutations or hide authorization/schema errors.
Future<T> retryCatalogRead<T>(
  Future<T> Function() read, {
  Future<void> Function(Duration)? delay,
}) async {
  if (Zone.current[_readRetryScope] == true) return read();
  return runZoned(() async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await read();
      } catch (error) {
        final retryable =
            error is TimeoutException ||
            (error is PostgrestException &&
                const {
                  '502',
                  '503',
                  '504',
                  '57014',
                  'PGRST000',
                  'PGRST001',
                  'PGRST002',
                  'PGRST003',
                }.contains(error.code)) ||
            (error is AppNetworkException &&
                error.kind != AppNetworkFailureKind.noInternet) ||
            AppErrorMapper.isNetworkError(error);
        if (!retryable ||
            attempt >= 1 ||
            (error is AppNetworkException &&
                error.kind == AppNetworkFailureKind.noInternet)) {
          rethrow;
        }
        await (delay ?? Future<void>.delayed)(
          const Duration(milliseconds: 600),
        );
      }
    }
  }, zoneValues: {_readRetryScope: true});
}
