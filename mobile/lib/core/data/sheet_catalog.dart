import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../../domain/models/bfc_models.dart';

/// Reads a published Google Sheet CSV and turns product rows into catalog items.
/// Expected columns: id, title, description, price_pkr, image_url, category_id.
class SheetCatalog {
  Future<List<Product>> fetchPublishedProducts() async {
    final url = AppConfig.productsSheetCsvUrl.trim();
    if (!url.startsWith('https://')) return const [];
    final response = await http.get(Uri.parse(url));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return const [];
    }
    return parseProductsCsv(response.body);
  }

  List<Product> parseProductsCsv(String csv) {
    final lines = csv
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) return const [];
    final headers = _splitCsvLine(lines.first).map((h) => h.trim().toLowerCase()).toList();
    int indexOf(String name) => headers.indexOf(name);
    final idAt = indexOf('id');
    final titleAt = indexOf('title');
    final descriptionAt = indexOf('description');
    final priceAt = indexOf('price_pkr');
    final imageAt = indexOf('image_url');
    final categoryAt = indexOf('category_id');
    if (titleAt < 0 || priceAt < 0) return const [];

    final products = <Product>[];
    for (var i = 1; i < lines.length; i++) {
      final cells = _splitCsvLine(lines[i]);
      String cell(int index) =>
          index >= 0 && index < cells.length ? cells[index].trim() : '';
      final title = cell(titleAt);
      final price = int.tryParse(cell(priceAt)) ?? 0;
      if (title.isEmpty || price <= 0) continue;
      final id = cell(idAt).isEmpty ? 'sheet_$i' : cell(idAt);
      products.add(
        Product(
          id: id,
          name: title,
          categoryId: CategoryIdX.parse(
            cell(categoryAt).isEmpty ? 'PIZZA' : cell(categoryAt),
          ),
          description: cell(descriptionAt),
          visualKind: 'PIZZA_TIKKA',
          basePricePkr: price,
          primaryImageUrl: cell(imageAt).isEmpty ? null : cell(imageAt),
        ),
      );
    }
    return products;
  }

  List<String> _splitCsvLine(String line) {
    final cells = <String>[];
    final buffer = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        quoted = !quoted;
      } else if (char == ',' && !quoted) {
        cells.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }
    cells.add(buffer.toString());
    return cells;
  }
}
