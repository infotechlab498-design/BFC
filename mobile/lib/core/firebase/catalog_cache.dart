import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_codec.dart';

class CatalogCache {
  const CatalogCache._();

  static const _key = 'bfc_fast_catalog_v1';

  static Future<FastCatalog?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final catalog = CatalogCodec.decode(Map<String, dynamic>.from(decoded));
      return catalog.isEmpty ? null : catalog;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(FastCatalog catalog) async {
    if (catalog.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(CatalogCodec.encode(catalog)));
    } catch (_) {}
  }
}
