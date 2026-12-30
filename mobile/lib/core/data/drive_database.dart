import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../../domain/models/bfc_models.dart';

/// Reads the Google Drive spreadsheet database through its Apps Script web app.
/// Writes stay on Supabase. The Drive write token is never shipped in the app.
class DriveDatabase {
  DriveDatabase({http.Client? client, this.databaseUrl})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String? databaseUrl;

  Future<List<Map<String, dynamic>>> list(String table) async {
    final base = (databaseUrl ?? AppConfig.googleDriveDatabaseUrl).trim();
    if (!base.startsWith('https://')) return const [];
    final uri = Uri.parse(base)
        .replace(queryParameters: {'action': 'list', 'table': table});
    final response = await _client.get(uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return const [];
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map || decoded['ok'] != true || decoded['rows'] is! List) {
      return const [];
    }
    return [
      for (final row in decoded['rows'] as List)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  Future<List<Product>> fetchProducts() async {
    final rows = await list('products');
    final products = <Product>[];
    for (final row in rows) {
      final id = '${row['id'] ?? ''}'.trim();
      final title = '${row['title'] ?? ''}'.trim();
      final price = _asInt(row['price_pkr']);
      if (id.isEmpty || title.isEmpty || price <= 0) continue;
      final image = '${row['image_url'] ?? ''}'.trim();
      final available = '${row['is_available'] ?? 'true'}'.toLowerCase();
      products.add(
        Product(
          id: id,
          name: title,
          categoryId: CategoryIdX.parse('${row['category_id'] ?? 'PIZZA'}'),
          description: '${row['description'] ?? ''}',
          visualKind: 'PIZZA_TIKKA',
          basePricePkr: price,
          isAvailable: available != 'false' && available != '0',
          primaryImageUrl:
              image.startsWith('http') || image.startsWith('assets/')
              ? image
              : null,
        ),
      );
    }
    return products;
  }

  int _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}'.trim()) ?? 0;
  }
}
