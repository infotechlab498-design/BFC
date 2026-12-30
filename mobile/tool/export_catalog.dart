import 'dart:convert';
import 'dart:io';

import 'package:bfc/core/firebase/catalog_codec.dart';
import 'package:bfc/data/demo/demo_catalog.dart';

void main() {
  const catalog = FastCatalog(
    source: 'seed',
    categories: DemoCatalog.categories,
    products: DemoCatalog.products,
    offers: DemoCatalog.offers,
    deliveryAreas: DemoCatalog.deliveryAreas,
    relationships: DemoCatalog.relationships,
  );
  final file = File('firebase/seed/public_catalog.json');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert(CatalogCodec.encode(catalog)),
  );
  stdout.writeln('Wrote ${file.path}');
}
