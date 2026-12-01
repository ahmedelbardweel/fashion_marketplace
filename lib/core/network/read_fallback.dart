import '../pagination/paginated_state.dart';
import 'network_guard.dart';

/// A failed remote read may use real cached data, never an unverified empty
/// list/null/zero-statistics placeholder. Successful empty remote reads bypass it.
class ReadFallback {
  Object? _error;

  void capture(Object error) => _error = error;

  Never fail() => throw _error ?? AppNetworkException.unreachable();

  T require<T>(T cached) {
    if (cached == null ||
        (cached is Iterable && cached.isEmpty) ||
        (cached is PaginatedPage && cached.items.isEmpty)) {
      fail();
    }
    // Do not hide authorization or schema failures behind old privileged data.
    final error = _error;
    if (error != null &&
        !AppErrorMapper.isNetworkError(error) &&
        !error.toString().contains('57014')) {
      throw error;
    }
    return cached;
  }
}
