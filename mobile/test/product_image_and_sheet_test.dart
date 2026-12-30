import 'dart:convert';
import 'dart:typed_data';

import 'package:bfc/core/data/drive_database.dart';
import 'package:bfc/core/data/sheet_catalog.dart';
import 'package:bfc/core/media/product_image_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

void main() {
  test('compresses a product photo to a smaller jpeg', () {
    final source = img.Image(width: 1800, height: 900);
    img.fill(source, color: img.ColorRgb8(220, 40, 40));
    final original = Uint8List.fromList(img.encodePng(source));
    final compressed = ProductImageStore().compress(original);
    final decoded = img.decodeJpg(compressed);

    expect(compressed[0], 0xFF);
    expect(compressed[1], 0xD8);
    expect(decoded, isNotNull);
    expect(decoded!.width, 1280);
    expect(compressed.length, lessThan(1800 * 900));
  });

  test('reads product rows from a published sheet csv', () {
    final products = SheetCatalog().parseProductsCsv(
      'id,title,description,price_pkr,image_url,category_id\n'
      'p_sheet_1,Sheet Pizza,Wood fired,1299,https://example.com/pizza.jpg,PIZZA\n',
    );

    expect(products, hasLength(1));
    expect(products.first.name, 'Sheet Pizza');
    expect(products.first.basePricePkr, 1299);
    expect(products.first.primaryImageUrl, 'https://example.com/pizza.jpg');
  });

  test('reads product rows from the Google Drive database', () async {
    final client = MockClient((request) async {
      expect(request.url.queryParameters['action'], 'list');
      expect(request.url.queryParameters['table'], 'products');
      return http.Response(
        jsonEncode({
          'ok': true,
          'rows': [
            {
              'id': 'p_drive_1',
              'title': 'Drive Pizza',
              'description': 'Saved on Drive',
              'price_pkr': 1499,
              'image_url': 'https://example.com/drive.jpg',
              'category_id': 'PIZZA',
              'is_available': 'true',
            },
          ],
        }),
        200,
      );
    });

    final products = await DriveDatabase(
      client: client,
      databaseUrl: 'https://script.google.com/macros/s/example/exec',
    ).fetchProducts();

    expect(products, hasLength(1));
    expect(products.first.name, 'Drive Pizza');
    expect(products.first.basePricePkr, 1499);
    expect(products.first.primaryImageUrl, 'https://example.com/drive.jpg');
  });
}
