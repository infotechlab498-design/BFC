Map<String, dynamic> adminMap(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> adminRows(dynamic raw) {
  if (raw is List) {
    return [
      for (final row in raw)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }
  if (raw is Map) {
    final nested = raw['rows'] ?? raw['items'] ?? raw['data'];
    if (nested is List) return adminRows(nested);
  }
  return const [];
}

String adminText(
  Map<String, dynamic> row,
  List<String> keys, [
  String fallback = '',
]) {
  for (final key in keys) {
    final value = row[key];
    if (value == null) continue;
    final text = '$value'.trim();
    if (text.isNotEmpty && text != 'null') return text;
  }
  return fallback;
}

/// `admin_list_orders` returns `order_uuid`, not `id`. An empty id is sent as
/// `""` and Postgres rejects it with `invalid input syntax for type uuid`.
String adminOrderId(Map<String, dynamic> row) {
  return adminText(row, ['order_uuid', 'id', 'order_id']);
}

num adminNum(Map<String, dynamic> row, List<String> keys, [num fallback = 0]) {
  for (final key in keys) {
    final value = row[key];
    if (value is num) return value;
    if (value is String) {
      final parsed = num.tryParse(value);
      if (parsed != null) return parsed;
    }
  }
  return fallback;
}

bool adminBool(Map<String, dynamic> row, String key, [bool fallback = false]) {
  final value = row[key];
  if (value is bool) return value;
  if (value is String) return value.toLowerCase() == 'true';
  return fallback;
}

/// Live `admin_upsert_product` requires the full argument list. Sending only
/// the edited fields makes PostgREST return PGRST202, so Activate never saves.
Map<String, dynamic> adminProductUpsertParams({
  Map<String, dynamic>? row,
  required String id,
  required String categoryId,
  required String name,
  required String description,
  required int pricePkr,
  required bool isActive,
  String reason = 'Admin product update',
}) {
  final source = row ?? const <String, dynamic>{};
  final spice = adminNum(source, ['spice_level']).toInt();
  return {
    'p_id': id,
    'p_category_id': categoryId,
    'p_name': name,
    'p_description': description,
    'p_image_key': adminText(source, ['image_key'], 'PIZZA_TIKKA'),
    'p_image_url': source['image_url'],
    'p_base_retail_price_pkr': pricePkr,
    'p_original_retail_price_pkr': source['original_retail_price_pkr'],
    'p_half_retail_price_pkr': source['half_retail_price_pkr'],
    'p_full_retail_price_pkr': source['full_retail_price_pkr'],
    'p_prep_minutes_label': adminText(source, [
      'prep_minutes_label',
    ], '20-25 min'),
    'p_is_available': isActive,
    'p_is_popular': source['is_popular'] == true,
    'p_is_best_seller': source['is_best_seller'] == true,
    'p_is_recommended': source['is_recommended'] == true,
    'p_badge_label': source['badge_label'],
    'p_spice_level': spice < 0 ? 0 : (spice > 2 ? 2 : spice),
    'p_is_active': isActive,
    'p_sort_order': adminNum(source, ['sort_order']).toInt(),
    'p_reason': reason,
  };
}

List<Map<String, dynamic>> adminNestedRows(
  Map<String, dynamic> row,
  String key,
) {
  return adminRows(row[key]);
}
