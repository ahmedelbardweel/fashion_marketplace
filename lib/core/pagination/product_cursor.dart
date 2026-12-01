import 'package:supabase_flutter/supabase_flutter.dart';

/// Staff inventories order by a facet, updated_at, then id for stable ties.
/// Cursor values are quoted for PostgREST grammar, never interpolated as syntax.
PostgrestFilterBuilder<T> applyProductCursor<T>(
  PostgrestFilterBuilder<T> query,
  Map<String, dynamic>? cursor, {
  required String field,
  required bool ascending,
}) {
  if (cursor == null) return query;
  if (!const {'price', 'name', 'updated_at'}.contains(field)) {
    throw ArgumentError.value(field);
  }
  final fields = [if (field != 'updated_at') field, 'updated_at', 'id'];
  String value(String key) {
    final raw = cursor[key];
    if (raw == null) throw const FormatException('Incomplete product cursor');
    return '"${raw.toString().replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
  }

  final clauses = <String>[];
  for (var index = 0; index < fields.length; index++) {
    final column = fields[index];
    final comparison = index == 0 && field != 'updated_at' && ascending
        ? 'gt'
        : 'lt';
    final terms = [
      for (var before = 0; before < index; before++)
        '${fields[before]}.eq.${value(fields[before])}',
      '$column.$comparison.${value(column)}',
    ];
    clauses.add(terms.length == 1 ? terms.single : 'and(${terms.join(',')})');
  }
  final leadValue = cursor[field];
  if (leadValue == null) {
    throw const FormatException('Incomplete product cursor');
  }
  // Top-level range bound lets PostgreSQL seek the leading B-tree key directly
  // instead of turning the tie-breaker OR into a full BitmapOr + Sort.
  final bounded = (field != 'updated_at' && ascending)
      ? query.gte(field, leadValue)
      : query.lte(field, leadValue);
  return bounded.or(clauses.join(','));
}

Map<String, dynamic>? nextProductCursor(List<dynamic> rows, int limit) {
  if (rows.length < limit || rows.isEmpty) return null;
  final last = rows.last as Map;
  if (last['id'] == null || last['updated_at'] == null) return null;
  return {
    for (final key in ['id', 'updated_at', 'name', 'price']) key: last[key],
  };
}
