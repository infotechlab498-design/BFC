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

List<Map<String, dynamic>> adminNestedRows(
  Map<String, dynamic> row,
  String key,
) {
  return adminRows(row[key]);
}
