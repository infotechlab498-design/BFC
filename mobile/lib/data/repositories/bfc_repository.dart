import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../../core/data/drive_database.dart';
import '../../core/data/sheet_catalog.dart';
import '../../core/network/bfc_api_client.dart';
import '../../core/network/order_safety.dart';
import '../../core/payments/checkout_payment_accounts.dart';
import '../../core/firebase/firebase_catalog_repository.dart';
import '../../core/media/product_image_store.dart';
import '../../domain/catalog/product_option_config.dart';
import '../../domain/models/bfc_models.dart';
import '../demo/demo_catalog.dart';

class CatalogSnapshot {
  const CatalogSnapshot({
    required this.categories,
    required this.products,
    required this.offers,
    required this.deliveryAreas,
  });

  final List<FoodCategory> categories;
  final List<Product> products;
  final List<SpecialOffer> offers;
  final List<DeliveryArea> deliveryAreas;
}

class CheckoutValidation {
  const CheckoutValidation({
    required this.eligible,
    this.reason,
    this.message,
    this.subtotalPkr = 0,
    this.deliveryFeePkr = 0,
    this.discountPkr = 0,
    this.totalPkr = 0,
    this.estimatedDeliveryLabel,
  });

  final bool eligible;
  final String? reason;
  final String? message;
  final int subtotalPkr;
  final int deliveryFeePkr;
  final int discountPkr;
  final int totalPkr;
  final String? estimatedDeliveryLabel;
}

/// Talks to the existing BFC Supabase project. Demo catalog is used only when
/// the public anon key is not configured, matching the original Android app.
class BfcRepository {
  BfcRepository({this.client, this.configuredOverride});

  final SupabaseClient? client;
  final bool? configuredOverride;
  String? _checkoutIdempotencyKey;
  static const _uuid = Uuid();

  bool get isConfigured => configuredOverride ?? AppConfig.isSupabaseConfigured;

  final List<CustomerOrder> _sessionOrders = [];

  SupabaseClient? get _clientOrNull {
    if (!isConfigured) return null;
    try {
      return _client;
    } catch (_) {
      return null;
    }
  }

  SupabaseClient get _client {
    final override = client;
    if (override != null) return override;
    return Supabase.instance.client;
  }

  final Set<String> _missingRpcs = <String>{};

  bool _isMissingRpc(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('pgrst202') ||
        text.contains('could not find the function') ||
        text.contains('404');
  }

  Future<dynamic> _rpcOrNull(
    String name, [
    Map<String, dynamic>? params,
  ]) async {
    if (_missingRpcs.contains(name)) return null;
    try {
      return await _liveRpc(name, params);
    } catch (error) {
      if (_isMissingRpc(error)) {
        _missingRpcs.add(name);
        return null;
      }
      rethrow;
    }
  }

  Future<dynamic> _liveRpc(String name, [Map<String, dynamic>? params]) async {
    if (BfcApiClient.instance.isEnabled &&
        _clientOrNull?.auth.currentSession != null) {
      final result = await BfcApiClient.instance.request(
        'POST',
        '/api/rpc',
        body: {'name': name, 'params': params ?? const <String, dynamic>{}},
      );
      if (result.ok) return result.data;
      if (result.rateLimited) {
        throw StateError(
          result.message.trim().isEmpty
              ? 'Too many requests. Wait a few seconds and try again.'
              : result.message,
        );
      }
      if (result.statusCode == 401 ||
          result.statusCode == 403 ||
          result.statusCode == 400) {
        throw StateError(result.message);
      }
    }
    return _client.rpc(name, params: params);
  }

  Future<String?> _signedInMerchantId() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    final rows = await _client
        .from('profiles')
        .select('merchant_id')
        .eq('id', uid)
        .limit(1);
    if (rows.isEmpty) return null;
    final id = '${rows.first['merchant_id'] ?? ''}';
    return id.isEmpty ? null : id;
  }

  CatalogSnapshot demoCatalog() {
    return const CatalogSnapshot(
      categories: DemoCatalog.categories,
      products: DemoCatalog.products,
      offers: DemoCatalog.offers,
      deliveryAreas: DemoCatalog.deliveryAreas,
    );
  }

  Future<CatalogSnapshot> fetchLiveCatalog({String? areaId}) async {
    try {
      final apiCatalog = await _fetchCatalogFromApi(areaId: areaId);
      if (apiCatalog != null) return apiCatalog;
    } catch (_) {}
    if (isConfigured) {
      try {
        final live = await _fetchLiveCatalogFromSupabase(areaId: areaId);
        if (live.products.isNotEmpty || live.categories.isNotEmpty) {
          return live;
        }
      } catch (_) {
        // Supabase schema or tables may be unavailable. Use the saved Drive database.
      }
    }
    try {
      final drive = await _fetchDriveCatalog();
      if (drive != null) return drive;
    } catch (_) {}
    final catalog = await FirebaseCatalogRepository().fetchCatalog();
    if (catalog != null) {
      return CatalogSnapshot(
        categories: catalog.categories,
        products: catalog.products,
        offers: catalog.offers,
        deliveryAreas: catalog.deliveryAreas,
      );
    }
    return demoCatalog();
  }

  List<Map<String, dynamic>> _rowsFrom(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  Future<CatalogSnapshot?> _fetchCatalogFromApi({String? areaId}) async {
    final query = areaId == null || areaId.isEmpty
        ? '/api/catalog'
        : '/api/catalog?areaId=${Uri.encodeQueryComponent(areaId)}';
    final raw = await BfcApiClient.instance.getJson(query);
    if (raw is! Map) return null;
    final products = _visibleAreaProducts(
      _rowsFrom(raw['products']),
      areaId: areaId,
      pricingRows: _rowsFrom(raw['area_pricing_rows']),
      areaPricingLive: '${raw['area_pricing'] ?? ''}' == 'live',
    );
    final categories = _rowsFrom(raw['categories']);
    if (products.isEmpty && categories.isEmpty) return null;
    final offers = _rowsFrom(raw['offers']);
    final areas = _rowsFrom(raw['delivery_areas'] ?? raw['deliveryAreas']);
    final variantsByProduct = _groupVariants(_rowsFrom(raw['variants']));
    return CatalogSnapshot(
      categories: [
        for (final row in categories)
          FoodCategory(
            id: CategoryIdX.parse('${row['id']}'),
            name: '${row['name'] ?? ''}',
            subtitle: '${row['subtitle'] ?? ''}',
            visualKind: '${row['image_key'] ?? 'PIZZA_TIKKA'}',
            itemCount: (row['item_count'] as num?)?.toInt() ?? 0,
          ),
      ],
      products: await _mergeSheetProducts([
        for (final row in products)
          _mapProduct(row, row, variantsByProduct['${row['id']}'] ?? const []),
      ], addMissing: areaId == null || areaId.isEmpty),
      offers: [
        for (final row in offers)
          SpecialOffer(
            id: '${row['id']}',
            title: '${row['title'] ?? ''}',
            highlightBadge: '${row['highlight_badge'] ?? ''}',
            subtitle: '${row['subtitle'] ?? ''}',
            description: '${row['description'] ?? ''}',
            visualKind: '${row['image_key'] ?? 'PIZZA_TIKKA'}',
            bannerKind: '${row['banner_image_key'] ?? 'HERO_BANNER'}',
            originalPricePkr: (row['original_price_pkr'] as num?)?.toInt() ?? 0,
            discountedPricePkr:
                (row['discounted_price_pkr'] as num?)?.toInt() ?? 0,
            expiryLabel: '${row['expiry_label'] ?? 'Limited time'}',
            promoCode: '${row['promo_code'] ?? ''}',
            includedItems: [
              for (final item in (row['included_items'] as List? ?? const []))
                '$item',
            ],
            minOrderPkr: (row['min_order_pkr'] as num?)?.toInt() ?? 0,
            linkedProductId: _linkedProductId(row),
          ),
      ],
      deliveryAreas: [
        for (final row in areas)
          DeliveryArea(
            id: '${row['id']}',
            city: '${row['city'] ?? ''}',
            name: '${row['name'] ?? ''}',
            displayLabel: '${row['display_label'] ?? row['name'] ?? ''}',
            centerLat: (row['center_lat'] as num?)?.toDouble() ?? 33.6261,
            centerLng: (row['center_lng'] as num?)?.toDouble() ?? 73.0714,
            deliveryFeePkr: (row['delivery_fee_pkr'] as num?)?.toInt() ?? 100,
            freeDeliveryThresholdPkr:
                (row['free_delivery_threshold_pkr'] as num?)?.toInt() ?? 1500,
            minOrderPkr: (row['min_order_pkr'] as num?)?.toInt() ?? 0,
          ),
      ],
    );
  }

  Future<CatalogSnapshot> _fetchLiveCatalogFromSupabase({
    String? areaId,
  }) async {
    final categoriesDto = await _client
        .from('product_categories')
        .select()
        .eq('is_active', true)
        .order('sort_order');
    final productsDto = await _client
        .from('products')
        .select()
        .eq('is_active', true)
        .order('sort_order');
    final variantsByProduct = await _publicVariantsByProduct();
    final offersDto = await _client
        .from('special_offers')
        .select()
        .eq('is_active', true)
        .order('sort_order');
    final areasDto = await _client
        .from('delivery_areas')
        .select()
        .eq('is_active', true)
        .order('sort_order');

    Map<String, Map<String, dynamic>> pricingByProduct = {};
    var areaPricingLoaded = false;
    try {
      final pricing = await _client.rpc(
        'get_public_catalog_pricing',
        params: {'p_area_id': areaId},
      );
      if (pricing is List) {
        areaPricingLoaded = true;
        for (final row in pricing) {
          if (row is Map<String, dynamic>) {
            pricingByProduct['${row['product_id']}'] = row;
          }
        }
      }
    } catch (_) {
      // Catalog still loads if area pricing RPC is unavailable.
    }

    final visibleProducts = [
      for (final row in productsDto)
        if (_productVisibleInArea(
          row,
          areaId: areaId,
          pricing: pricingByProduct['${row['id']}'],
          areaPricingLoaded: areaPricingLoaded,
        ))
          row,
    ];

    return CatalogSnapshot(
      categories: [
        for (final row in categoriesDto)
          FoodCategory(
            id: CategoryIdX.parse('${row['id']}'),
            name: '${row['name'] ?? ''}',
            subtitle: '${row['subtitle'] ?? ''}',
            visualKind: '${row['image_key'] ?? 'PIZZA_TIKKA'}',
            itemCount: (row['item_count'] as num?)?.toInt() ?? 0,
          ),
      ],
      products: await _mergeSheetProducts([
        for (final row in visibleProducts)
          _mapProduct(
            row,
            pricingByProduct['${row['id']}'],
            variantsByProduct['${row['id']}'] ?? const [],
          ),
      ], addMissing: areaId == null || areaId.isEmpty),
      offers: [
        for (final row in offersDto)
          SpecialOffer(
            id: '${row['id']}',
            title: '${row['title'] ?? ''}',
            highlightBadge: '${row['highlight_badge'] ?? ''}',
            subtitle: '${row['subtitle'] ?? ''}',
            description: '${row['description'] ?? ''}',
            visualKind: '${row['image_key'] ?? 'PIZZA_TIKKA'}',
            bannerKind: '${row['banner_image_key'] ?? 'HERO_BANNER'}',
            originalPricePkr: (row['original_price_pkr'] as num?)?.toInt() ?? 0,
            discountedPricePkr:
                (row['discounted_price_pkr'] as num?)?.toInt() ?? 0,
            expiryLabel: '${row['expiry_label'] ?? 'Limited time'}',
            promoCode: '${row['promo_code'] ?? ''}',
            includedItems: [
              for (final item in (row['included_items'] as List? ?? const []))
                '$item',
            ],
            minOrderPkr: (row['min_order_pkr'] as num?)?.toInt() ?? 0,
            linkedProductId: _linkedProductId(row),
          ),
      ],
      deliveryAreas: [
        for (final row in areasDto)
          DeliveryArea(
            id: '${row['id']}',
            city: '${row['city'] ?? ''}',
            name: '${row['name'] ?? ''}',
            displayLabel: '${row['display_label'] ?? row['name'] ?? ''}',
            centerLat: (row['center_lat'] as num?)?.toDouble() ?? 33.6261,
            centerLng: (row['center_lng'] as num?)?.toDouble() ?? 73.0714,
            deliveryFeePkr: (row['delivery_fee_pkr'] as num?)?.toInt() ?? 100,
            freeDeliveryThresholdPkr:
                (row['free_delivery_threshold_pkr'] as num?)?.toInt() ?? 1500,
            minOrderPkr: (row['min_order_pkr'] as num?)?.toInt() ?? 0,
          ),
      ],
    );
  }

  List<Map<String, dynamic>> _visibleAreaProducts(
    List<Map<String, dynamic>> products, {
    String? areaId,
    required List<Map<String, dynamic>> pricingRows,
    required bool areaPricingLive,
  }) {
    if (areaId == null || areaId.isEmpty || !areaPricingLive) {
      return [
        for (final row in products)
          if (row['is_available'] != false) row,
      ];
    }
    final pricingById = {
      for (final row in pricingRows) '${row['product_id']}': row,
    };
    return [
      for (final row in products)
        if (_productVisibleInArea(
          row,
          areaId: areaId,
          pricing: pricingById['${row['id']}'],
          areaPricingLoaded: true,
        ))
          row,
    ];
  }

  bool _productVisibleInArea(
    Map<String, dynamic> row, {
    String? areaId,
    Map<String, dynamic>? pricing,
    required bool areaPricingLoaded,
  }) {
    if (row['is_available'] == false || row['is_active'] == false) return false;
    if (areaId == null || areaId.isEmpty || !areaPricingLoaded) return true;
    if (pricing == null) return false;
    return pricing['is_available_in_area'] != false &&
        pricing['has_approved_merchant_in_area'] != false;
  }

  String? _linkedProductId(Map<String, dynamic> row) {
    final value = '${row['linked_product_id'] ?? row['linkedProductId'] ?? ''}'
        .trim();
    return value.isEmpty || value == 'null' ? null : value;
  }

  String _portionLabel(Object? raw, String fallback) {
    final value = '${raw ?? ''}'.trim();
    return value.isEmpty ? fallback : value;
  }

  Product _mapProduct(
    Map<String, dynamic> row,
    Map<String, dynamic>? pricing, [
    List<ProductVariantOption> variants = const [],
  ]) {
    final half =
        (pricing?['half_price_pkr'] as num?)?.toInt() ??
        (pricing?['half_retail_price_pkr'] as num?)?.toInt() ??
        (row['half_price_pkr'] as num?)?.toInt() ??
        (row['half_retail_price_pkr'] as num?)?.toInt();
    final full =
        (pricing?['full_price_pkr'] as num?)?.toInt() ??
        (pricing?['full_retail_price_pkr'] as num?)?.toInt() ??
        (row['full_price_pkr'] as num?)?.toInt() ??
        (row['full_retail_price_pkr'] as num?)?.toInt();
    final base =
        (pricing?['standard_price_pkr'] as num?)?.toInt() ??
        (pricing?['base_retail_price_pkr'] as num?)?.toInt() ??
        (row['standard_price_pkr'] as num?)?.toInt() ??
        (row['base_retail_price_pkr'] as num?)?.toInt() ??
        0;
    return Product(
      id: '${row['id']}',
      name: '${row['name'] ?? ''}',
      categoryId: CategoryIdX.parse('${row['category_id']}'),
      description: '${row['description'] ?? ''}',
      visualKind: '${row['image_key'] ?? 'PIZZA_TIKKA'}',
      basePricePkr: base,
      originalPricePkr: (row['original_retail_price_pkr'] as num?)?.toInt(),
      halfPricePkr: half,
      fullPricePkr: full,
      rating: (row['rating'] as num?)?.toDouble() ?? 4.7,
      prepMinutes: '${row['prep_minutes_label'] ?? '20-25 min'}',
      isAvailable:
          row['is_available'] != false &&
          pricing?['is_available_in_area'] != false &&
          pricing?['has_approved_merchant_in_area'] != false,
      isPopular: row['is_popular'] == true,
      isBestSeller: row['is_best_seller'] == true,
      isRecommended: row['is_recommended'] == true,
      badgeLabel: row['badge_label'] as String?,
      spiceLevel: (row['spice_level'] as num?)?.toInt() ?? 0,
      pricingMode: variants.isNotEmpty
          ? PricingMode.variant
          : (half != null || full != null)
          ? PricingMode.halfFull
          : PricingMode.fixed,
      halfLabel: _portionLabel(row['half_label'], 'Half'),
      fullLabel: _portionLabel(row['full_label'], 'Full'),
      isHalfActive: row['is_half_active'] != false,
      isFullActive: row['is_full_active'] != false,
      variants: variants,
      primaryImageUrl: row['image_url'] as String?,
      optionConfig: ProductOptionConfig.fromJson(row['option_config']),
    );
  }

  Map<String, List<ProductVariantOption>> _groupVariants(
    List<Map<String, dynamic>> rows,
  ) {
    final grouped = <String, List<ProductVariantOption>>{};
    for (final row in rows) {
      final productId = '${row['product_id'] ?? ''}';
      final price = (row['price_pkr'] as num?)?.toInt() ?? 0;
      if (productId.isEmpty || price <= 0) continue;
      grouped
          .putIfAbsent(productId, () => [])
          .add(
            ProductVariantOption(
              id: '${row['id'] ?? ''}',
              label: '${row['name'] ?? ''}',
              customerPricePkr: price,
              sizeMeasurement: '${row['size_measurement'] ?? ''}'.trim().isEmpty
                  ? null
                  : '${row['size_measurement']}'.trim(),
              sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
            ),
          );
    }
    return grouped;
  }

  Future<Map<String, List<ProductVariantOption>>>
  _publicVariantsByProduct() async {
    try {
      // Public size prices must load for customers even when the merchant-ops
      // flag is off. The catalog sheet is the fallback when this RPC is absent.
      final raw = await _client.rpc('get_public_product_variants');
      if (raw is! List) return const {};
      final grouped = <String, List<ProductVariantOption>>{};
      for (final row in raw) {
        if (row is! Map) continue;
        final productId = '${row['product_id'] ?? ''}';
        final price = (row['price_pkr'] as num?)?.toInt() ?? 0;
        if (productId.isEmpty || price <= 0) continue;
        grouped
            .putIfAbsent(productId, () => [])
            .add(
              ProductVariantOption(
                id: '${row['id'] ?? ''}',
                label: '${row['name'] ?? ''}',
                customerPricePkr: price,
                sizeMeasurement:
                    '${row['size_measurement'] ?? ''}'.trim().isEmpty
                    ? null
                    : '${row['size_measurement']}'.trim(),
                sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
              ),
            );
      }
      return grouped;
    } catch (_) {
      return const {};
    }
  }

  List<ProductVariantOption> _sheetVariants(Object? raw) {
    if (raw is! List) return const [];
    final variants = <ProductVariantOption>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final price = (item['price_pkr'] as num?)?.toInt() ?? 0;
      final name = '${item['name'] ?? ''}'.trim();
      if (price <= 0 || name.isEmpty) continue;
      variants.add(
        ProductVariantOption(
          id: '${item['id'] ?? name}',
          label: name,
          customerPricePkr: price,
          sizeMeasurement: '${item['size_measurement'] ?? ''}'.trim().isEmpty
              ? null
              : '${item['size_measurement']}'.trim(),
          sortOrder: (item['sort_order'] as num?)?.toInt() ?? variants.length,
        ),
      );
    }
    variants.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return variants;
  }

  Product _productWithVariants(
    Product product,
    List<ProductVariantOption> variants, {
    String? imageUrl,
  }) {
    final nextVariants = product.variants.isNotEmpty
        ? product.variants
        : variants;
    return Product(
      id: product.id,
      name: product.name,
      categoryId: product.categoryId,
      description: product.description,
      visualKind: product.visualKind,
      basePricePkr: product.basePricePkr,
      originalPricePkr: product.originalPricePkr,
      halfPricePkr: product.halfPricePkr,
      fullPricePkr: product.fullPricePkr,
      rating: product.rating,
      prepMinutes: product.prepMinutes,
      isAvailable: product.isAvailable,
      isPopular: product.isPopular,
      isRecommended: product.isRecommended,
      isBestSeller: product.isBestSeller,
      badgeLabel: product.badgeLabel,
      spiceLevel: product.spiceLevel,
      pricingMode: nextVariants.isNotEmpty
          ? PricingMode.variant
          : product.pricingMode,
      halfLabel: product.halfLabel,
      fullLabel: product.fullLabel,
      isHalfActive: product.isHalfActive,
      isFullActive: product.isFullActive,
      variants: nextVariants,
      primaryImageUrl: imageUrl ?? product.primaryImageUrl,
      galleryImages: product.galleryImages,
      optionConfig: product.optionConfig,
    );
  }

  Future<CatalogSnapshot?> _fetchDriveCatalog() async {
    final drive = DriveDatabase();
    final products = await drive.fetchProducts();
    if (products.isEmpty) return null;
    final areaRows = await drive.list('areas');
    final counts = <CategoryId, int>{};
    for (final product in products) {
      counts[product.categoryId] = (counts[product.categoryId] ?? 0) + 1;
    }
    return CatalogSnapshot(
      categories: [
        for (final entry in counts.entries)
          FoodCategory(
            id: entry.key,
            name: entry.key.title,
            subtitle: '',
            visualKind: 'PIZZA_TIKKA',
            itemCount: entry.value,
          ),
      ],
      products: products,
      offers: const [],
      deliveryAreas: [
        for (final row in areaRows)
          if ('${row['id'] ?? ''}'.trim().isNotEmpty)
            DeliveryArea(
              id: '${row['id']}',
              city: '${row['city'] ?? ''}',
              name: '${row['name'] ?? ''}',
              displayLabel: '${row['display_label'] ?? row['name'] ?? ''}',
              centerLat: 33.6261,
              centerLng: 73.0714,
            ),
      ],
    );
  }

  Future<List<Product>> _mergeSheetProducts(
    List<Product> products, {
    bool addMissing = true,
  }) async {
    final merged = <String, Product>{
      for (final product in products) product.id: product,
    };
    try {
      final sheetRows = await _client.rpc('catalog_read_sheet_rows');
      if (sheetRows is List) {
        for (final row in sheetRows) {
          if (row is! Map || '${row['row_kind']}' != 'PRODUCT') continue;
          final id = '${row['record_id'] ?? ''}';
          if (id.isEmpty) continue;
          final existing = merged[id];
          final image = '${row['image_url'] ?? ''}';
          final sheetVariants = _sheetVariants(row['variants']);
          if (existing != null) {
            final useImage =
                (existing.primaryImageUrl == null ||
                    existing.primaryImageUrl!.isEmpty) &&
                (image.startsWith('http') || image.startsWith('assets/'));
            if (useImage ||
                (existing.variants.isEmpty && sheetVariants.isNotEmpty)) {
              merged[id] = _productWithVariants(
                existing,
                sheetVariants,
                imageUrl: useImage ? image : null,
              );
            }
            continue;
          }
          if (!addMissing) continue;
          final price = (row['price_pkr'] as num?)?.toInt() ?? 0;
          if (price <= 0) continue;
          merged[id] = Product(
            id: id,
            name: '${row['title'] ?? ''}',
            categoryId: CategoryIdX.parse('${row['category_id'] ?? 'PIZZA'}'),
            description: '${row['description'] ?? ''}',
            visualKind: 'PIZZA_TIKKA',
            basePricePkr: price,
            pricingMode: sheetVariants.isNotEmpty
                ? PricingMode.variant
                : PricingMode.fixed,
            variants: sheetVariants,
            primaryImageUrl:
                image.startsWith('http') || image.startsWith('assets/')
                ? image
                : null,
          );
        }
      }
    } catch (_) {}
    try {
      if (addMissing) {
        for (final product in await SheetCatalog().fetchPublishedProducts()) {
          merged.putIfAbsent(product.id, () => product);
        }
      }
    } catch (_) {}
    try {
      for (final product in await DriveDatabase().fetchProducts()) {
        final existing = merged[product.id];
        if (existing == null) {
          if (addMissing) merged[product.id] = product;
          continue;
        }
        final driveImage = product.primaryImageUrl;
        final missingImage =
            existing.primaryImageUrl == null ||
            existing.primaryImageUrl!.isEmpty;
        if (missingImage && driveImage != null && driveImage.isNotEmpty) {
          merged[product.id] = _productWithVariants(
            existing,
            existing.variants,
            imageUrl: driveImage,
          );
        }
      }
    } catch (_) {}
    return merged.values.toList();
  }

  Future<CustomerAccount?> restoreSession() async {
    if (!isConfigured) return null;
    final session = _client.auth.currentSession;
    final user = _client.auth.currentUser;
    if (session == null || user == null) return null;
    try {
      return await _accountFromProfile(user);
    } catch (_) {
      // Profiles are unavailable until the Supabase schema exists.
      return null;
    }
  }

  Future<CustomerAccount> signIn(String email, String password) async {
    if (!isConfigured) {
      throw StateError('SUPABASE_ANON_KEY not configured');
    }
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw StateError('Sign-in failed. Please try again.');
      }
      try {
        return await _accountFromProfile(user);
      } catch (_) {
        try {
          await _client.auth.signOut();
        } catch (_) {}
        throw StateError('Supabase profile data is unavailable.');
      }
    } on AuthException catch (error) {
      throw StateError(_friendlyAuthError(error.message));
    }
  }

  Future<CustomerAccount> signUp({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) async {
    if (!isConfigured) {
      throw StateError('SUPABASE_ANON_KEY not configured');
    }
    try {
      await _client.rpc(
        'register_customer_account',
        params: {
          'p_full_name': fullName.trim(),
          'p_email': email.trim(),
          'p_phone': phone.trim(),
          'p_password': password,
        },
      );
    } on PostgrestException catch (error) {
      throw StateError(_friendlySignupError(error.message));
    }
    return signIn(email, password);
  }

  Future<CustomerAccount> registerMerchantApplication({
    required String ownerName,
    required String email,
    required String phone,
    required String password,
    required String cnic,
    required String businessName,
    required String businessType,
    required String city,
    required String areaName,
    required String address,
    required double lat,
    required double lng,
    required String openingTime,
    required String closingTime,
    required String notes,
  }) async {
    if (!isConfigured) {
      throw StateError('SUPABASE_ANON_KEY not configured');
    }
    try {
      await _client.rpc(
        'register_merchant_application',
        params: {
          'p_owner_name': ownerName.trim(),
          'p_email': email.trim(),
          'p_phone': phone.trim(),
          'p_password': password,
          'p_cnic': cnic.trim(),
          'p_business_name': businessName.trim(),
          'p_business_type': businessType.trim(),
          'p_city': city.trim(),
          'p_area_name': areaName.trim(),
          'p_address': address.trim(),
          'p_lat': lat,
          'p_lng': lng,
          'p_opening_time': openingTime.trim(),
          'p_closing_time': closingTime.trim(),
          'p_notes': notes.trim(),
        },
      );
    } on PostgrestException catch (error) {
      throw StateError(_friendlySignupError(error.message));
    }
    return signIn(email, password);
  }

  String _friendlySignupError(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('could not find the function') ||
        lower.contains('schema cache')) {
      return 'Account signup is not installed on the server yet.';
    }
    if (lower.contains('rate limit') || lower.contains('over_email_send')) {
      return 'Account signup could not finish. Please try again in a moment.';
    }
    return message
        .replaceFirst('Bad state: ', '')
        .replaceAll(RegExp(r'^.*ERROR:\s*'), '')
        .trim();
  }

  Future<void> requestPasswordReset(String email) async {
    if (!isConfigured) {
      throw StateError('SUPABASE_ANON_KEY not configured');
    }
    await _client.auth.resetPasswordForEmail(email.trim());
  }

  Future<void> signOut() async {
    _checkoutIdempotencyKey = null;
    if (!isConfigured) return;
    try {
      await _liveRpc('deactivate_device_push_token', {
        'p_fcm_token': null,
        'p_device_id': null,
      });
    } catch (_) {}
    await _client.auth.signOut();
  }

  String _friendlyAuthError(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('invalid login') ||
        lower.contains('invalid credentials') ||
        lower.contains('invalid email or password')) {
      return 'Invalid email or password.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Please confirm your email before signing in.';
    }
    if (lower.contains('too many')) {
      return 'Too many sign-in attempts. Please wait and try again.';
    }
    return message;
  }

  Future<CustomerAccount> _accountFromProfile(
    User user, {
    String fallbackName = 'BFC Customer',
    String fallbackPhone = '',
  }) async {
    final rows = await _client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .limit(1);
    if (rows.isEmpty) {
      await _client.auth.signOut();
      throw StateError(
        'Your account profile is not initialized yet. Please try again.',
      );
    }
    final profile = rows.first;
    if ('${profile['status'] ?? 'ACTIVE'}' != 'ACTIVE') {
      await _client.auth.signOut();
      throw StateError(
        'Your account is currently suspended. Contact BFC support.',
      );
    }
    return CustomerAccount(
      userId: user.id,
      fullName: '${profile['full_name'] ?? fallbackName}',
      email: user.email ?? '',
      phone: '${profile['phone'] ?? fallbackPhone}',
      role: UserRoleX.parse('${profile['role']}'),
      merchantId: profile['merchant_id'] as String?,
      riderId: profile['rider_id'] as String?,
    );
  }

  Future<CustomerAccount> updateProfile(String fullName, String phone) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in required');
    final rows = await _client
        .from('profiles')
        .update({'full_name': fullName.trim(), 'phone': phone.trim()})
        .eq('id', user.id)
        .select();
    if (rows.isEmpty) throw StateError('Profile update failed');
    return _accountFromProfile(
      user,
      fallbackName: fullName,
      fallbackPhone: phone,
    );
  }

  Future<void> mergeGuestCart(List<CartItem> items) async {
    if (!isConfigured || _client.auth.currentUser == null || items.isEmpty) {
      return;
    }
    await _liveRpc('merge_guest_cart', {
      'p_items': items.map((item) => item.toRpcPayload()).toList(),
    });
  }

  Future<void> syncCartItem(CartItem item) async {
    if (!isConfigured) return;
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      await _client.from('cart_items').upsert({
        'customer_id': user.id,
        'item_key': item.key,
        'product_id': item.productId,
        'size': item.size.wire,
        'quantity': item.quantity.clamp(1, 50),
        'is_offer_bundle': item.isOfferBundle,
        'offer_id': item.isOfferBundle
            ? item.key.replaceFirst('offer_', '')
            : null,
        'pricing_mode': item.pricingMode.wire,
        'variant_id': item.variantId,
        'variant_label': item.variantLabel,
        'size_measurement': item.sizeMeasurement,
      }, onConflict: 'customer_id,item_key');
    } catch (_) {}
  }

  Future<void> deleteCartItem(String key) async {
    if (!isConfigured) return;
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      await _client
          .from('cart_items')
          .delete()
          .eq('customer_id', user.id)
          .eq('item_key', key);
    } catch (_) {}
  }

  Future<void> clearCart() async {
    if (!isConfigured) return;
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      await _client.from('cart_items').delete().eq('customer_id', user.id);
    } catch (_) {}
  }

  Future<List<SavedAddress>> fetchAddresses() async {
    if (isConfigured && _client.auth.currentUser != null) {
      try {
        final addresses = await _fetchAddressesFromSupabase();
        if (addresses.isNotEmpty) return addresses;
      } catch (_) {
        // Keep addresses on Supabase. Firebase collections are locked.
      }
    }
    return const [];
  }

  Future<List<SavedAddress>> _fetchAddressesFromSupabase() async {
    final rows = await _client
        .from('addresses')
        .select()
        .order('is_default', ascending: false);
    return [
      for (final row in rows)
        SavedAddress(
          id: '${row['id']}',
          label: '${row['label'] ?? 'Home'}',
          fullAddress: '${row['full_address'] ?? ''}',
          area: '${row['area_name'] ?? ''}',
          gpsConfirmed: row['is_gps_confirmed'] != false,
          isDefault: row['is_default'] == true,
          areaId: row['area_id'] as String?,
          lat: (row['lat'] as num?)?.toDouble(),
          lng: (row['lng'] as num?)?.toDouble(),
        ),
    ];
  }

  Future<SavedAddress> saveAddress({
    required String label,
    required String fullAddress,
    required DeliveryArea area,
    double? lat,
    double? lng,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in required');
    final rows = await _client.from('addresses').insert({
      'customer_id': user.id,
      'label': label.trim().isEmpty ? 'Home' : label.trim(),
      'full_address': fullAddress.trim(),
      'area_id': area.id,
      'area_name': area.displayLabel,
      'lat': lat ?? area.centerLat,
      'lng': lng ?? area.centerLng,
      'is_gps_confirmed': lat != null && lng != null,
    }).select();
    final row = rows.first;
    return SavedAddress(
      id: '${row['id']}',
      label: '${row['label']}',
      fullAddress: '${row['full_address']}',
      area: '${row['area_name']}',
      gpsConfirmed: lat != null && lng != null,
      isDefault: row['is_default'] == true,
      areaId: area.id,
      lat: lat ?? area.centerLat,
      lng: lng ?? area.centerLng,
    );
  }

  Future<void> deleteAddress(String addressId) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in required');
    await _client
        .from('addresses')
        .delete()
        .eq('id', addressId)
        .eq('customer_id', user.id);
  }

  Future<void> setDefaultAddress(String addressId) async {
    await _liveRpc('set_default_address', {'p_address_id': addressId});
  }

  Future<CheckoutValidation> validateCheckout({
    required DeliveryArea area,
    required List<CartItem> items,
    String? promoCode,
    String? rewardCode,
    double? lat,
    double? lng,
  }) async {
    final api = await _validateCheckoutFromApi(
      area: area,
      items: items,
      promoCode: promoCode,
      rewardCode: rewardCode,
      lat: lat,
      lng: lng,
    );
    if (api != null) return api;
    if (isConfigured) {
      try {
        final raw = await _client.rpc(
          'validate_checkout',
          params: {
            'p_area_id': area.id,
            'p_lat': lat ?? area.centerLat,
            'p_lng': lng ?? area.centerLng,
            'p_items': items.map((item) => item.toRpcPayload()).toList(),
            'p_promo_code': promoCode,
            'p_reward_code': rewardCode,
          },
        );
        final map = raw is Map<String, dynamic> ? raw : <String, dynamic>{};
        if (map.isNotEmpty) {
          return CheckoutValidation(
            eligible: map['eligible'] == true,
            reason: map['reason'] as String?,
            message: map['message'] as String?,
            subtotalPkr: (map['subtotal_pkr'] as num?)?.toInt() ?? 0,
            deliveryFeePkr: (map['delivery_fee_pkr'] as num?)?.toInt() ?? 0,
            discountPkr: (map['discount_pkr'] as num?)?.toInt() ?? 0,
            totalPkr: (map['total_pkr'] as num?)?.toInt() ?? 0,
            estimatedDeliveryLabel: map['estimated_delivery_label'] as String?,
          );
        }
      } catch (error) {
        if (!_checkoutRpcMissing(error)) rethrow;
      }
    }
    if (!isConfigured) {
      return _validateCheckoutLocally(area: area, items: items);
    }
    throw StateError('Checkout could not be validated.');
  }

  Future<CheckoutValidation?> _validateCheckoutFromApi({
    required DeliveryArea area,
    required List<CartItem> items,
    String? promoCode,
    String? rewardCode,
    double? lat,
    double? lng,
  }) async {
    final result = await BfcApiClient.instance.request(
      'POST',
      '/api/checkout/validate',
      body: {
        'area_id': area.id,
        'lat': lat ?? area.centerLat,
        'lng': lng ?? area.centerLng,
        'items': items.map((item) => item.toRpcPayload()).toList(),
        'promo_code': promoCode,
        'reward_code': rewardCode,
      },
    );
    if (!result.ok) {
      if (result.statusCode == 401 || result.statusCode == 403) {
        throw StateError(result.message);
      }
      return null;
    }
    final raw = result.data;
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    if (map.isEmpty) return null;
    return CheckoutValidation(
      eligible: map['eligible'] == true,
      reason: map['reason'] as String?,
      message: map['message'] as String?,
      subtotalPkr: (map['subtotal_pkr'] as num?)?.toInt() ?? 0,
      deliveryFeePkr: (map['delivery_fee_pkr'] as num?)?.toInt() ?? 0,
      discountPkr: (map['discount_pkr'] as num?)?.toInt() ?? 0,
      totalPkr: (map['total_pkr'] as num?)?.toInt() ?? 0,
      estimatedDeliveryLabel: map['estimated_delivery_label'] as String?,
    );
  }

  bool _checkoutRpcMissing(Object error) {
    final text = '$error'.toLowerCase();
    return text.contains('could not find the function') ||
        text.contains('pgrst202') ||
        text.contains('schema cache');
  }

  Future<CheckoutValidation> _validateCheckoutLocally({
    required DeliveryArea area,
    required List<CartItem> items,
  }) async {
    var pricedArea = area;
    try {
      final catalog = await _fetchCatalogFromApi(areaId: area.id);
      for (final item in catalog?.deliveryAreas ?? const <DeliveryArea>[]) {
        if (item.id == area.id) {
          pricedArea = item;
          break;
        }
      }
    } catch (_) {}
    final subtotal = items.fold<int>(
      0,
      (total, item) => total + item.lineTotalPkr,
    );
    final fee = subtotal >= pricedArea.freeDeliveryThresholdPkr
        ? 0
        : pricedArea.deliveryFeePkr;
    final eligible = items.isNotEmpty && subtotal >= pricedArea.minOrderPkr;
    return CheckoutValidation(
      eligible: eligible,
      reason: eligible ? null : 'MIN_ORDER',
      message: eligible
          ? null
          : 'Minimum order for ${pricedArea.displayLabel} is Rs. ${pricedArea.minOrderPkr}.',
      subtotalPkr: subtotal,
      deliveryFeePkr: fee,
      totalPkr: subtotal + fee,
      estimatedDeliveryLabel: '35-45 min',
    );
  }

  Future<CustomerOrder> placeOrder({
    required bool prepaid,
    required DeliveryArea area,
    required String fullAddress,
    required String contactPhone,
    required String instructions,
    required List<CartItem> items,
    String? promoCode,
    String? rewardCode,
    double? lat,
    double? lng,
  }) async {
    _checkoutIdempotencyKey ??= _uuid.v4();
    try {
      final apiOrder = await _placeOrderOnApi(
        prepaid: prepaid,
        area: area,
        fullAddress: fullAddress,
        contactPhone: contactPhone,
        instructions: instructions,
        items: items,
        promoCode: promoCode,
        rewardCode: rewardCode,
        lat: lat,
        lng: lng,
      );
      if (apiOrder != null) return apiOrder;
    } catch (error) {
      if (isAmbiguousOrderFailure(error) ||
          '$error'.toLowerCase().contains('could not be confirmed')) {
        final existing = await _findOrderByIdempotencyKey(
          items: items,
          area: area,
          fullAddress: fullAddress,
          contactPhone: contactPhone,
          prepaid: prepaid,
        );
        if (existing != null) return existing;
        throw StateError(
          'The order result could not be confirmed. Check My Orders before placing it again.',
        );
      }
      if (!_isApiUnreachable(error)) rethrow;
    }
    if (isConfigured) {
      try {
        return await _placeOrderOnSupabase(
          prepaid: prepaid,
          area: area,
          fullAddress: fullAddress,
          contactPhone: contactPhone,
          instructions: instructions,
          items: items,
          promoCode: promoCode,
          rewardCode: rewardCode,
          lat: lat,
          lng: lng,
        );
      } catch (error) {
        if (isAmbiguousOrderFailure(error)) {
          final existing = await _findOrderByIdempotencyKey(
            items: items,
            area: area,
            fullAddress: fullAddress,
            contactPhone: contactPhone,
            prepaid: prepaid,
          );
          if (existing != null) return existing;
          throw StateError(
            'The order result could not be confirmed. Check My Orders before placing it again.',
          );
        }
        rethrow;
      }
    }
    final existing = await _findOrderByIdempotencyKey(
      items: items,
      area: area,
      fullAddress: fullAddress,
      contactPhone: contactPhone,
      prepaid: prepaid,
    );
    if (existing != null) return existing;
    throw StateError(
      'The order could not be confirmed. Check My Orders before placing it again.',
    );
  }

  bool _isApiUnreachable(Object error) {
    final text = '$error'.toLowerCase();
    return text.contains('bfc api') ||
        text.contains('failed host lookup') ||
        text.contains('connection refused') ||
        text.contains('network is unreachable') ||
        text.contains('failed to fetch') ||
        text.contains('xmlhttprequest error');
  }

  Future<CustomerOrder?> _placeOrderOnApi({
    required bool prepaid,
    required DeliveryArea area,
    required String fullAddress,
    required String contactPhone,
    required String instructions,
    required List<CartItem> items,
    String? promoCode,
    String? rewardCode,
    double? lat,
    double? lng,
  }) async {
    final result = await BfcApiClient.instance.request(
      'POST',
      '/api/orders',
      body: {
        'prepaid': prepaid,
        'idempotency_key': _checkoutIdempotencyKey,
        'area_id': area.id,
        'lat': lat ?? area.centerLat,
        'lng': lng ?? area.centerLng,
        'full_address': fullAddress.trim(),
        'contact_phone': contactPhone.trim(),
        'instructions': instructions.trim(),
        'items': items.map((item) => item.toRpcPayload()).toList(),
        'promo_code': promoCode,
        'reward_code': rewardCode,
      },
    );
    if (result.timedOut || result.statusCode == 202) {
      throw StateError(
        result.message.isEmpty
            ? 'The order result could not be confirmed. Check My Orders before placing it again.'
            : result.message,
      );
    }
    if (!result.ok) {
      if (result.unreachable) {
        throw StateError('The BFC API is unreachable.');
      }
      throw StateError(
        result.message.isEmpty
            ? 'The order could not be placed.'
            : result.message,
      );
    }
    final raw = result.data;
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final outcome = '${map['outcome'] ?? map['status'] ?? ''}'.toUpperCase();
    if (outcome == 'UNKNOWN') {
      throw StateError(
        '${map['message'] ?? 'The order result could not be confirmed. Check My Orders before placing it again.'}',
      );
    }
    if ('${map['order_code'] ?? map['order_id'] ?? ''}'.trim().isEmpty) {
      return null;
    }
    _checkoutIdempotencyKey = null;
    final order = CustomerOrder(
      orderId: '${map['order_code'] ?? map['order_id'] ?? ''}',
      createdAtLabel: 'Just now',
      items: items,
      subtotalPkr: (map['subtotal_pkr'] as num?)?.toInt() ?? 0,
      deliveryFeePkr: (map['delivery_fee_pkr'] as num?)?.toInt() ?? 0,
      discountPkr: (map['discount_pkr'] as num?)?.toInt() ?? 0,
      totalPkr: (map['total_pkr'] as num?)?.toInt() ?? 0,
      deliveryAddress: '$fullAddress, ${area.displayLabel}',
      contactPhone: contactPhone,
      paymentMethod: prepaid ? 'Prepaid' : 'Cash on Delivery',
      status: OrderStatusX.parse('${map['status'] ?? 'PLACED'}'),
      assignedKitchenLabel:
          '${map['merchant_display_label'] ?? 'Assigning kitchen...'}',
      estimatedDelivery: '${map['estimated_delivery_label'] ?? '35-45 min'}',
      riderName: prepaid ? 'Assigning after approval' : 'Assigning rider...',
      riderCode: 'PENDING',
      dbOrderUuid: map['order_id'] as String?,
      paymentStatus:
          '${map['payment_status'] ?? (prepaid ? 'AWAITING_PAYMENT' : 'PENDING')}',
      unpaidRiskFlag: prepaid,
      unpaidRiskLabel: prepaid ? 'UNPAID — PAYMENT NOT VERIFIED' : null,
      provisionalMerchantWarning: prepaid
          ? 'DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION'
          : null,
    );
    _sessionOrders.insert(0, order);
    return order;
  }

  Future<CustomerOrder> _placeOrderOnSupabase({
    required bool prepaid,
    required DeliveryArea area,
    required String fullAddress,
    required String contactPhone,
    required String instructions,
    required List<CartItem> items,
    String? promoCode,
    String? rewardCode,
    double? lat,
    double? lng,
  }) async {
    final raw = await _client.rpc(
      prepaid ? 'place_prepaid_order' : 'place_cod_order',
      params: {
        'p_idempotency_key': _checkoutIdempotencyKey,
        'p_area_id': area.id,
        'p_lat': lat ?? area.centerLat,
        'p_lng': lng ?? area.centerLng,
        'p_full_address': fullAddress.trim(),
        'p_contact_phone': contactPhone.trim(),
        'p_instructions': instructions.trim(),
        'p_items': items.map((item) => item.toRpcPayload()).toList(),
        'p_promo_code': promoCode,
        'p_reward_code': rewardCode,
      },
    );
    final map = raw is Map<String, dynamic> ? raw : <String, dynamic>{};
    if ('${map['order_code'] ?? map['order_id'] ?? ''}'.trim().isEmpty) {
      throw StateError(
        'The order result could not be confirmed. Check My Orders before placing it again.',
      );
    }
    _checkoutIdempotencyKey = null;
    return CustomerOrder(
      orderId: '${map['order_code'] ?? ''}',
      createdAtLabel: 'Just now',
      items: items,
      subtotalPkr: (map['subtotal_pkr'] as num?)?.toInt() ?? 0,
      deliveryFeePkr: (map['delivery_fee_pkr'] as num?)?.toInt() ?? 0,
      discountPkr: (map['discount_pkr'] as num?)?.toInt() ?? 0,
      totalPkr: (map['total_pkr'] as num?)?.toInt() ?? 0,
      deliveryAddress: '$fullAddress, ${area.displayLabel}',
      contactPhone: contactPhone,
      paymentMethod: prepaid ? 'Prepaid' : 'Cash on Delivery',
      status: OrderStatusX.parse('${map['status']}'),
      assignedKitchenLabel: '${map['merchant_display_label'] ?? ''}',
      estimatedDelivery: '${map['estimated_delivery_label'] ?? ''}',
      riderName: prepaid ? 'Assigning after approval' : 'Assigning rider...',
      riderCode: 'PENDING',
      dbOrderUuid: map['order_id'] as String?,
      paymentStatus:
          '${map['payment_status'] ?? (prepaid ? 'AWAITING_PAYMENT' : 'PENDING')}',
      unpaidRiskFlag: prepaid,
      unpaidRiskLabel: prepaid ? 'UNPAID — PAYMENT NOT VERIFIED' : null,
      provisionalMerchantWarning: prepaid
          ? 'DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION'
          : null,
    );
  }

  Future<CustomerOrder?> _findOrderByIdempotencyKey({
    required List<CartItem> items,
    required DeliveryArea area,
    required String fullAddress,
    required String contactPhone,
    required bool prepaid,
  }) async {
    final key = _checkoutIdempotencyKey;
    final uid = _clientOrNull?.auth.currentUser?.id;
    if (key == null || key.isEmpty) return null;
    if (isConfigured && uid != null) {
      try {
        final rows = await _client
            .from('orders')
            .select('*, order_items(*)')
            .eq('idempotency_key', key)
            .eq('customer_id', uid)
            .limit(1);
        if (rows.isNotEmpty) {
          _checkoutIdempotencyKey = null;
          return mapOrder(Map<String, dynamic>.from(rows.first));
        }
      } catch (_) {}
    }
    final api = await BfcApiClient.instance.getJson(
      '/api/orders/reconcile?idempotencyKey=${Uri.encodeQueryComponent(key)}',
    );
    if (api is Map) {
      final map = Map<String, dynamic>.from(api);
      if ('${map['outcome'] ?? ''}'.toUpperCase() == 'UNKNOWN') return null;
      if ('${map['order_code'] ?? map['order_id'] ?? ''}'.trim().isEmpty) {
        return null;
      }
      _checkoutIdempotencyKey = null;
      return CustomerOrder(
        orderId: '${map['order_code'] ?? map['order_id'] ?? ''}',
        createdAtLabel: 'Just now',
        items: items,
        subtotalPkr: (map['subtotal_pkr'] as num?)?.toInt() ?? 0,
        deliveryFeePkr: (map['delivery_fee_pkr'] as num?)?.toInt() ?? 0,
        discountPkr: (map['discount_pkr'] as num?)?.toInt() ?? 0,
        totalPkr: (map['total_pkr'] as num?)?.toInt() ?? 0,
        deliveryAddress: '$fullAddress, ${area.displayLabel}',
        contactPhone: contactPhone,
        paymentMethod: prepaid ? 'Prepaid' : 'Cash on Delivery',
        status: OrderStatusX.parse('${map['status'] ?? ''}'),
        assignedKitchenLabel:
            '${map['merchant_display_label'] ?? 'Assigning kitchen...'}',
        estimatedDelivery: '${map['estimated_delivery_label'] ?? '35-45 min'}',
        riderName: prepaid ? 'Assigning after approval' : 'Assigning rider...',
        riderCode: 'PENDING',
        dbOrderUuid: map['order_id'] as String?,
        paymentStatus:
            '${map['payment_status'] ?? (prepaid ? 'AWAITING_PAYMENT' : 'PENDING')}',
        unpaidRiskFlag: prepaid,
        unpaidRiskLabel: prepaid ? 'UNPAID — PAYMENT NOT VERIFIED' : null,
        provisionalMerchantWarning: prepaid
            ? 'DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION'
            : null,
      );
    }
    return null;
  }

  Future<List<CustomerOrder>> fetchMyOrders() async {
    final apiRows = await BfcApiClient.instance.getJson('/api/orders');
    if (apiRows is List) {
      return [
        for (final row in apiRows)
          if (row is Map) mapOrder(Map<String, dynamic>.from(row)),
      ];
    }
    if (isConfigured && _client.auth.currentUser != null) {
      try {
        final rows = await _client
            .from('orders')
            .select('*, order_items(*)')
            .order('created_at', ascending: false)
            .limit(40);
        return [for (final row in rows) mapOrder(row)];
      } catch (_) {}
    }
    return List<CustomerOrder>.from(_sessionOrders);
  }

  CustomerOrder mapOrder(Map<String, dynamic> dto) {
    final snapshot = dto['delivery_address_snapshot'];
    String address = 'Delivery address';
    if (snapshot is Map) {
      address = [
        snapshot['full_address'],
        snapshot['area_name'],
      ].where((part) => part != null && '$part'.trim().isNotEmpty).join(', ');
    }
    final items = <CartItem>[];
    final rawItems = dto['order_items'] ?? dto['items'];
    if (rawItems is List) {
      for (var i = 0; i < rawItems.length; i++) {
        final line = rawItems[i];
        if (line is! Map) continue;
        items.add(
          CartItem(
            key: '${line['id'] ?? '${dto['id']}_$i'}',
            productId: '${line['product_id'] ?? ''}',
            name: '${line['product_name_snapshot'] ?? line['name'] ?? ''}',
            visualKind: '${line['image_key_snapshot'] ?? 'PIZZA_TIKKA'}',
            size: ProductSizeOptionX.parse('${line['size']}'),
            unitPricePkr:
                (line['unit_retail_price_pkr'] as num?)?.toInt() ??
                (((line['total_pkr'] as num?)?.toInt() ?? 0) ~/
                    (((line['quantity'] as num?)?.toInt() ??
                            (line['qty'] as num?)?.toInt() ??
                            1)
                        .clamp(1, 9999))),
            quantity:
                (line['quantity'] as num?)?.toInt() ??
                (line['qty'] as num?)?.toInt() ??
                1,
            isOfferBundle: line['is_offer_bundle'] == true,
            pricingMode: PricingModeX.parse('${line['pricing_mode']}'),
            variantId: line['variant_id'] as String?,
            variantLabel: line['variant_label'] as String?,
            sizeMeasurement: line['size_measurement'] as String?,
          ),
        );
      }
    }
    final createdLabel = '${dto['created_label'] ?? dto['created_at'] ?? ''}'
        .replaceFirst('T', ' ')
        .split('.')
        .first;
    final history = <Map<String, dynamic>>[];
    final rawHistory = dto['status_history'];
    if (rawHistory is List) {
      for (final entry in rawHistory) {
        if (entry is Map) history.add(Map<String, dynamic>.from(entry));
      }
    }
    if (address == 'Delivery address') {
      final flat = '${dto['delivery_address'] ?? ''}'.trim();
      if (flat.isNotEmpty) address = flat;
    }
    return CustomerOrder(
      orderId: '${dto['order_code'] ?? dto['id']}',
      createdAtLabel: createdLabel,
      items: items,
      subtotalPkr: (dto['subtotal_pkr'] as num?)?.toInt() ?? 0,
      deliveryFeePkr: (dto['delivery_fee_pkr'] as num?)?.toInt() ?? 0,
      discountPkr: (dto['discount_pkr'] as num?)?.toInt() ?? 0,
      totalPkr: (dto['total_pkr'] as num?)?.toInt() ?? 0,
      deliveryAddress: address,
      contactPhone: '${dto['customer_phone'] ?? ''}'.trim(),
      paymentMethod: '${dto['payment_method']}'.toUpperCase() == 'PREPAID'
          ? 'Prepaid'
          : 'Cash on Delivery',
      status: OrderStatusX.parse('${dto['status']}'),
      assignedKitchenLabel:
          '${dto['merchant_display_label'] ?? dto['merchant_name'] ?? ''}',
      estimatedDelivery: '${dto['estimated_delivery_label'] ?? ''}',
      riderName: '${dto['rider_name'] ?? 'Assigning rider...'}',
      riderCode: '${dto['rider_code'] ?? 'PENDING'}',
      dbOrderUuid: '${dto['id'] ?? dto['order_uuid'] ?? ''}'.trim().isEmpty
          ? null
          : '${dto['id'] ?? dto['order_uuid']}',
      paymentStatus: '${dto['payment_status'] ?? 'PENDING'}',
      hasAssignedRider: dto['rider_id'] != null,
      unpaidRiskFlag: dto['unpaid_risk_flag'] == true,
      unpaidRiskLabel: dto['unpaid_risk_label'] as String?,
      provisionalMerchantWarning: dto['provisional_merchant_warning'] as String?,
      customerName: '${dto['customer_name'] ?? ''}'.trim(),
      deliveryInstructions: '${dto['delivery_instructions'] ?? ''}'.trim(),
      areaName: '${dto['area_name'] ?? ''}'.trim(),
      paymentReference: '${dto['payment_reference'] ?? ''}'.trim(),
      hasPaymentProof: dto['has_payment_proof'] == true,
      riderPhone: '${dto['rider_phone'] ?? ''}'.trim(),
      statusHistory: history,
    );
  }

  Future<LoyaltySummary> fetchLoyaltySummary() async {
    dynamic raw;
    try {
      if (!isConfigured) {
        return const LoyaltySummary();
      }
      raw = await _liveRpc('get_my_loyalty_summary');
    } catch (_) {
      return const LoyaltySummary();
    }
    final map = raw is Map<String, dynamic> ? raw : <String, dynamic>{};
    return LoyaltySummary(
      coinBalance: (map['total_coins'] as num?)?.toInt() ?? 0,
      codEligible: map['is_cod_verified'] == true && map['cod_blocked'] != true,
      codEligibilityLabel: map['cod_blocked'] == true
          ? 'COD blocked'
          : (map['is_cod_verified'] == true
                ? 'COD eligible'
                : 'COD not verified'),
      availableRewardCodes: [
        for (final item in (map['rewards'] as List? ?? const []))
          if (item is Map && '${item['status']}' == 'AVAILABLE')
            '${item['reward_code'] ?? ''}',
      ],
    );
  }

  Future<List<AppNotification>> fetchNotifications() async {
    if (isConfigured && _client.auth.currentUser != null) {
      try {
        final raw = await _liveRpc('list_my_notifications', {
          'p_category': null,
          'p_unread_only': false,
          'p_limit': 50,
          'p_offset': 0,
        });
        final items = raw is Map ? raw['items'] : raw;
        if (items is List) return _mapNotificationRows(items);
      } catch (_) {}
      try {
        final rows = await _client
            .from('notifications')
            .select()
            .order('created_at', ascending: false)
            .limit(30);
        return _mapNotificationRows(rows);
      } catch (_) {}
    }
    return const [];
  }

  List<AppNotification> _mapNotificationRows(dynamic rows) {
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (row is Map) _mapNotification(Map<String, dynamic>.from(row)),
    ];
  }

  AppNotification _mapNotification(Map<String, dynamic> dto) {
    final related = '${dto['related_order_id'] ?? ''}'.trim();
    final payload = dto['action_payload'];
    final orderCode = payload is Map
        ? '${payload['order_code'] ?? ''}'.trim()
        : '';
    return AppNotification(
      id: '${dto['id']}',
      title: '${dto['title'] ?? ''}',
      body: '${dto['body'] ?? ''}',
      timeAgo: '${dto['created_label'] ?? dto['created_at'] ?? ''}',
      isUnread: dto['is_read'] != true,
      type: '${dto['type'] ?? 'SYSTEM'}',
      category: '${dto['category'] ?? 'SYSTEM'}',
      priority: '${dto['priority'] ?? 'NORMAL'}',
      relatedOrderId: related.isEmpty || related == 'null' ? null : related,
      actionScreen: dto['action_screen'] as String?,
      actionOrderCode: orderCode.isEmpty ? null : orderCode,
    );
  }

  Future<void> markAllNotificationsRead() async {
    try {
      await _liveRpc('mark_all_notifications_read', {'p_category': null});
    } catch (_) {
      await _liveRpc('mark_notifications_read');
    }
  }

  Future<String> fetchSupportWhatsAppNumber() async {
    final api = await BfcApiClient.instance.getJson('/api/support-contact');
    if (api is Map) {
      final enabled = api['is_enabled'] != false;
      final number = '${api['whatsapp_number'] ?? api['whatsapp'] ?? ''}'
          .trim();
      if (enabled && number.replaceAll(RegExp(r'\D'), '').length >= 7) {
        return number;
      }
    }
    if (isConfigured) {
      try {
        final raw = await _client.rpc('get_public_support_contact');
        if (raw is Map) {
          final enabled = raw['is_enabled'] == true;
          final number = '${raw['whatsapp_number'] ?? ''}'.trim();
          if (enabled && number.replaceAll(RegExp(r'\D'), '').length >= 7) {
            return number;
          }
        }
      } catch (_) {}
    }
    return '03053346690';
  }

  Future<List<PaymentAccount>> fetchPaymentAccounts() async {
    final api = await BfcApiClient.instance.getJson('/api/payment-accounts');
    final fromApi = _paymentAccountsFrom(api);
    if (fromApi.isNotEmpty) return fromApi;
    if (isConfigured) {
      try {
        final raw = await _client.rpc('get_enabled_payment_accounts');
        final accounts = _paymentAccountsFrom(raw);
        if (accounts.isNotEmpty) return accounts;
      } catch (_) {}
    }
    return defaultCheckoutWallets;
  }

  List<PaymentAccount> _paymentAccountsFrom(dynamic raw) {
    final rows = raw is List
        ? raw
        : raw is Map
        ? (raw['rows'] ?? raw['items'] ?? raw['data'])
        : null;
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (row is Map) paymentAccountFromRow(row),
    ].where((account) => account.providerId.isNotEmpty).toList();
  }

  Future<void> submitPaymentProof({
    required String orderId,
    required String providerId,
    required String txnRef,
    String? evidencePath,
  }) async {
    final result = await BfcApiClient.instance.request(
      'POST',
      '/api/orders/${Uri.encodeComponent(orderId)}/payment-proof',
      body: {
        'provider_id': providerId,
        'transaction_reference': txnRef,
        'evidence_path': evidencePath,
      },
    );
    if (result.ok || result.statusCode == 202) {
      final raw = result.data;
      if (raw is Map) {
        final status = '${raw['payment_status'] ?? raw['status'] ?? ''}'
            .toUpperCase();
        if (status == 'PAYMENT_VERIFIED' ||
            status == 'VERIFIED' ||
            status == 'PREPAID_VERIFIED') {
          throw StateError(
            'Payment proof was submitted for review. It is not a verified payment.',
          );
        }
      }
      if (result.statusCode == 202) {
        throw StateError(
          'Payment proof could not be confirmed. Retry with the same order. Proof is not a verified payment.',
        );
      }
      return;
    }
    if (!result.unreachable) {
      throw StateError(
        result.message.isEmpty
            ? 'Payment proof could not be submitted.'
            : result.message,
      );
    }
    await _client.rpc(
      'submit_customer_payment_proof',
      params: {
        'p_order_id': orderId,
        'p_provider': providerId.trim().isEmpty ? 'JAZZCASH' : providerId,
        'p_transaction_reference': txnRef,
        'p_evidence_path': evidencePath,
      },
    );
  }

  Future<String> uploadPaymentEvidence({
    required String orderId,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final ext = mimeType.contains('png')
        ? 'png'
        : mimeType.contains('webp')
        ? 'webp'
        : 'jpg';
    final path = '$orderId/${_uuid.v4()}.$ext';
    await _client.storage
        .from('payment-evidence')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: true),
        );
    return path;
  }

  Future<MerchantProfile?> fetchMerchantProfile(String merchantId) async {
    List<dynamic> rows = const [];
    if (isConfigured) {
      try {
        rows = await _client
            .from('merchants')
            .select()
            .eq('id', merchantId)
            .limit(1);
      } catch (_) {
        rows = const [];
      }
    }
    if (rows.isEmpty) return null;
    final row = rows.first;
    return MerchantProfile(
      id: '${row['id']}',
      name: '${row['name'] ?? ''}',
      publicDisplayLabel: '${row['public_display_label'] ?? row['name'] ?? ''}',
      address: '${row['address'] ?? ''}',
      avgPrepMinutes: (row['avg_prep_minutes'] as num?)?.toInt() ?? 25,
      isActive: row['is_active'] != false,
      isOpenNow: row['is_open_now'] == true,
      acceptingOrders: row['accepting_orders'] != false,
      scheduleConfigured: row['schedule_configured'] != false,
      status:
          '${row['status'] ?? (row['is_active'] == false ? 'PENDING' : 'ACTIVE')}',
      lat: (row['lat'] as num?)?.toDouble(),
      lng: (row['lng'] as num?)?.toDouble(),
      maxDeliveryRadiusKm:
          (row['max_delivery_radius_km'] as num?)?.toDouble() ?? 8,
    );
  }

  Future<List<MerchantProductPrice>> fetchMerchantProducts(
    String merchantId,
    Map<String, String> catalogNames,
  ) async {
    if (isConfigured) {
      try {
        final owned = await fetchMerchantCatalogProducts();
        final ownedIds = {for (final product in owned) product.id};
        final rows = await _client
            .from('merchant_products')
            .select()
            .eq('merchant_id', merchantId)
            .order('product_id');
        return _merchantProductsFromRows(
          [
            for (final row in rows)
              if (ownedIds.contains('${row['product_id']}')) row,
          ],
          {
            ...catalogNames,
            for (final product in owned) product.id: product.title,
          },
        );
      } catch (_) {
        // Keep the kitchen menu empty rather than showing another merchant's catalog.
      }
    }
    return const [];
  }

  List<MerchantProductPrice> _merchantProductsFromRows(
    List<dynamic> rows,
    Map<String, String> catalogNames,
  ) {
    return [
      for (final raw in rows)
        if (raw is Map)
          MerchantProductPrice(
            productId: '${raw['product_id']}',
            productName:
                catalogNames['${raw['product_id']}'] ?? '${raw['product_id']}',
            approvedStandardPkr: (raw['approved_supply_standard_pkr'] as num?)
                ?.toInt(),
            approvedHalfPkr: (raw['approved_supply_half_pkr'] as num?)?.toInt(),
            approvedFullPkr: (raw['approved_supply_full_pkr'] as num?)?.toInt(),
            pendingStandardPkr: (raw['pending_supply_standard_pkr'] as num?)
                ?.toInt(),
            pendingHalfPkr: (raw['pending_supply_half_pkr'] as num?)?.toInt(),
            pendingFullPkr: (raw['pending_supply_full_pkr'] as num?)?.toInt(),
            approvalStatus: '${raw['approval_status'] ?? 'APPROVED'}',
            hasPendingPriceChange: raw['has_pending_price_change'] == true,
            isOutOfStockToday: raw['is_out_of_stock_today'] == true,
          ),
    ];
  }

  Future<List<MerchantPayoutSummary>> fetchMerchantPayouts() async {
    List<dynamic> rows = const [];
    if (isConfigured) {
      try {
        rows = await _client
            .from('merchant_payouts')
            .select()
            .order('created_at', ascending: false)
            .limit(40);
      } catch (_) {
        rows = const [];
      }
    }
    return [
      for (final row in rows)
        MerchantPayoutSummary(
          orderCode: '${row['order_code'] ?? ''}',
          totalSupplyCostPkr:
              (row['total_supply_cost_pkr'] as num?)?.toInt() ?? 0,
          merchantPromoSharePkr:
              (row['merchant_promo_share_pkr'] as num?)?.toInt() ?? 0,
          netMerchantPayoutPkr:
              (row['net_merchant_payout_pkr'] as num?)?.toInt() ?? 0,
          commissionStatus: '${row['commission_status'] ?? ''}',
          createdAtLabel: '${row['created_at'] ?? ''}'
              .replaceFirst('T', ' ')
              .split('.')
              .first,
        ),
    ];
  }

  Future<void> submitSupplyPrice({
    required String productId,
    int? standardPkr,
    int? halfPkr,
    int? fullPkr,
    bool? outOfStock,
  }) async {
    await _liveRpc('submit_merchant_supply_price', {
      'p_product_id': productId,
      'p_standard_pkr': standardPkr,
      'p_half_pkr': halfPkr,
      'p_full_pkr': fullPkr,
      'p_out_of_stock': outOfStock,
    });
  }

  Future<List<MerchantImprovementInstruction>>
  fetchMerchantInstructions() async {
    dynamic raw;
    try {
      if (!isConfigured) return const [];
      raw = await _liveRpc('merchant_list_my_improvement_instructions');
    } catch (_) {
      raw = const [];
    }
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map)
          MerchantImprovementInstruction(
            id: '${row['id'] ?? ''}',
            title: '${row['title'] ?? row['category'] ?? 'Instruction'}',
            body:
                '${row['body'] ?? row['instruction'] ?? row['description'] ?? ''}',
            status: '${row['status'] ?? 'OPEN'}',
            correctiveAction: '${row['corrective_action'] ?? ''}',
          ),
    ];
  }

  Future<void> respondToInstruction({
    required String instructionId,
    required String status,
    required String correctiveAction,
  }) async {
    await _liveRpc('merchant_respond_to_instruction', {
      'p_instruction_id': instructionId,
      'p_status': status,
      'p_corrective_action': correctiveAction,
    });
  }

  Future<List<MerchantOnboardingRequest>> fetchMyOnboardingRequests() async {
    if (!isConfigured || _client.auth.currentUser == null) return const [];
    late final List<dynamic> rows;
    try {
      rows = await _client
          .from('merchant_onboarding_requests')
          .select()
          .order('created_at', ascending: false)
          .limit(10);
    } catch (_) {
      return const [];
    }
    return [
      for (final row in rows)
        MerchantOnboardingRequest(
          id: '${row['id']}',
          kitchenName: '${row['kitchen_name'] ?? ''}',
          status: '${row['status'] ?? ''}',
        ),
    ];
  }

  Future<void> submitMerchantOnboarding({
    required String kitchenName,
    required String city,
    required String areaName,
    required String address,
    required String contactPhone,
    required String notes,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in required');
    await _client.from('merchant_onboarding_requests').insert({
      'applicant_uid': user.id,
      'kitchen_name': kitchenName.trim(),
      'city': city.trim(),
      'area_name': areaName.trim(),
      'address': address.trim(),
      'contact_phone': contactPhone.trim(),
      'notes': notes.trim(),
    });
  }

  Future<OrderChatState> fetchOrderChat(String orderUuid) async {
    final raw = await _liveRpc('get_order_chat_messages', {
      'p_order_id': orderUuid,
    });
    if (raw is! Map) return const OrderChatState();
    final messages = raw['messages'];
    return OrderChatState(
      orderId: '${raw['order_id'] ?? orderUuid}',
      orderStatus: '${raw['order_status'] ?? ''}',
      chatOpen: raw['chat_open'] == true,
      canSend: raw['can_send'] == true,
      messages: [
        if (messages is List)
          for (final row in messages)
            if (row is Map)
              OrderChatMessage(
                body: '${row['body'] ?? ''}',
                senderRole: '${row['sender_role'] ?? ''}',
                sentTime: '${row['sent_time'] ?? row['created_at'] ?? ''}',
                isMine: row['is_mine'] == true,
              ),
      ],
    );
  }

  Future<void> sendOrderChatMessage(String orderUuid, String body) async {
    await _liveRpc('send_order_chat_message', {
      'p_order_id': orderUuid,
      'p_body': body,
    });
  }

  Future<List<CustomerOrder>> fetchMerchantOrders(String merchantId) async {
    if (!isConfigured) return const [];
    try {
      final raw = await _liveRpc('merchant_list_my_orders');
      if (raw is List) {
        return [
          for (final row in raw)
            if (row is Map) mapOrder(Map<String, dynamic>.from(row)),
        ];
      }
    } catch (_) {}
    try {
      final rows = await _client
          .from('orders')
          .select('*, order_items(*)')
          .eq('merchant_id', merchantId)
          .order('created_at', ascending: false)
          .limit(50);
      return [for (final row in rows) mapOrder(row)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> merchantOrderAction(String orderId, String action) async {
    await _liveRpc('merchant_order_action', {
      'p_order_id': orderId,
      'p_action': action,
    });
  }

  Future<void> setMerchantAcceptingOrders(bool accepting) async {
    await _liveRpc('toggle_merchant_open_status', {'p_is_open': accepting});
  }

  Future<Map<String, dynamic>> fetchMerchantAvailabilityState() async {
    final raw = await _liveRpc('get_merchant_availability_state');
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  Future<void> saveMerchantWeeklySchedule(
    List<Map<String, dynamic>> days,
  ) async {
    await _liveRpc('save_merchant_weekly_schedule', {'p_days': days});
  }

  Future<List<MerchantDeal>> fetchMerchantDeals() async {
    dynamic raw;
    try {
      if (!isConfigured) {
        raw = const [];
      } else {
        raw = await _liveRpc('merchant_list_my_deals');
      }
    } catch (_) {
      raw = const [];
    }
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map)
          MerchantDeal(
            id: '${row['id'] ?? row['deal_id'] ?? ''}',
            title: '${row['title'] ?? ''}',
            status: '${row['status'] ?? ''}',
            customerPricePkr: (row['customer_price_pkr'] as num?)?.toInt() ?? 0,
            isPaused: row['is_paused'] == true,
            areaId: row['area_id'] as String?,
          ),
    ];
  }

  Future<void> toggleMerchantDealPause(String dealId, bool paused) async {
    await _liveRpc('merchant_toggle_deal_pause', {
      'p_deal_id': dealId,
      'p_paused': paused,
    });
  }

  Future<List<MerchantRiderAccount>> fetchMerchantRiders() async {
    final raw = await _rpcOrNull('merchant_list_my_riders');
    if (raw is List) {
      return [
        for (final row in raw)
          if (row is Map) _merchantRiderFromRow(Map<String, dynamic>.from(row)),
      ];
    }
    return _fallbackMerchantRiders();
  }

  MerchantRiderAccount _merchantRiderFromRow(Map<String, dynamic> row) {
    return MerchantRiderAccount(
      id: '${row['id'] ?? ''}',
      fullName: '${row['full_name'] ?? ''}',
      phone: '${row['phone'] ?? ''}',
      email: '${row['email'] ?? ''}',
      status: '${row['status'] ?? ''}',
      riderCode: '${row['rider_code'] ?? ''}',
      areaId: row['area_id'] as String?,
      areaLabel: row['area_label'] as String?,
      bikeNumber: '${row['bike_number'] ?? ''}',
      cnic: '${row['cnic'] ?? ''}',
      merchantName: '${row['merchant_name'] ?? ''}',
    );
  }

  Future<List<MerchantRiderAccount>> _fallbackMerchantRiders() async {
    final merchantId = await _signedInMerchantId();
    if (merchantId == null) return const [];
    final rows = await _client
        .from('riders')
        .select()
        .eq('merchant_id', merchantId)
        .order('created_at', ascending: false);
    String merchantName = '';
    try {
      final merchants = await _client
          .from('merchants')
          .select('name')
          .eq('id', merchantId)
          .limit(1);
      if (merchants.isNotEmpty) {
        merchantName = '${merchants.first['name'] ?? ''}';
      }
    } catch (_) {}
    return [
      for (final row in rows)
        if (row['is_removed'] != true)
          MerchantRiderAccount(
            id: '${row['id'] ?? ''}',
            fullName: '${row['full_name'] ?? ''}',
            phone: '${row['phone'] ?? ''}',
            email: '${row['email'] ?? ''}',
            status: '${row['status'] ?? ''}',
            riderCode: '${row['rider_code'] ?? ''}',
            areaId: row['area_id'] as String?,
            bikeNumber: '${row['bike_number'] ?? ''}',
            cnic: '${row['cnic'] ?? ''}',
            merchantName: merchantName,
          ),
    ];
  }

  Future<dynamic> _requireRpc(String name, Map<String, dynamic> params) async {
    final raw = await _rpcOrNull(name, params);
    if (raw == null && _missingRpcs.contains(name)) {
      throw StateError(
        'This kitchen action needs the merchant operations SQL applied on the live database.',
      );
    }
    return raw;
  }

  Future<Map<String, dynamic>> createMerchantRider(
    Map<String, dynamic> payload,
  ) async {
    final raw = await _requireRpc('merchant_create_rider', {
      'p_payload': payload,
    });
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  Future<void> updateMerchantRider(Map<String, dynamic> payload) async {
    await _requireRpc('merchant_update_rider', {'p_payload': payload});
  }

  Future<void> setMerchantRiderStatus(String riderId, String status) async {
    await _requireRpc('merchant_set_rider_status', {
      'p_rider_id': riderId,
      'p_status': status,
    });
  }

  Future<void> removeMerchantRider(String riderId) async {
    await _requireRpc('merchant_remove_rider', {'p_rider_id': riderId});
  }

  Future<dynamic> _catalogRpc(
    String name, [
    Map<String, dynamic>? params,
  ]) async {
    return _liveRpc(name, params);
  }

  Future<List<MerchantCatalogProduct>> fetchMerchantCatalogProducts() async {
    try {
      final raw = await _catalogRpc('merchant_list_my_catalog_products');
      if (raw is List) {
        return [
          for (final row in raw)
            if (row is Map)
              _catalogProductFromRow(Map<String, dynamic>.from(row)),
        ];
      }
    } catch (_) {}
    try {
      return await _fallbackMerchantCatalog();
    } catch (_) {
      return const [];
    }
  }

  MerchantCatalogProduct _catalogProductFromRow(Map<String, dynamic> row) {
    final variants = <MerchantProductVariantDraft>[];
    final rawVariants = row['variants'];
    if (rawVariants is List) {
      for (final item in rawVariants) {
        if (item is! Map) continue;
        variants.add(
          MerchantProductVariantDraft(
            id: item['id'] as String?,
            name: '${item['name'] ?? ''}',
            pricePkr: (item['price_pkr'] as num?)?.toInt() ?? 0,
            sizeMeasurement: '${item['size_measurement'] ?? ''}'.trim().isEmpty
                ? null
                : '${item['size_measurement']}'.trim(),
          ),
        );
      }
    }
    return MerchantCatalogProduct(
      id: '${row['id'] ?? ''}',
      title: '${row['title'] ?? ''}',
      description: '${row['description'] ?? ''}',
      pricePkr: (row['price_pkr'] as num?)?.toInt() ?? 0,
      categoryId: '${row['category_id'] ?? 'PIZZA'}',
      imageUrl: row['image_url'] as String?,
      isActive: row['is_active'] != false,
      approvalStatus: '${row['approval_status'] ?? 'PENDING'}',
      hasPendingPriceChange: row['has_pending_price_change'] == true,
      variants: variants,
      optionConfig: ProductOptionConfig.fromJson(row['option_config']),
    );
  }

  Future<List<MerchantCatalogProduct>> _fallbackMerchantCatalog() async {
    final merchantId = await _signedInMerchantId();
    if (merchantId == null) return const [];
    final links = await _client
        .from('merchant_products')
        .select()
        .eq('merchant_id', merchantId);
    if (links.isEmpty) return const [];
    final ids = [for (final row in links) '${row['product_id'] ?? ''}']
        .where((id) => id.isNotEmpty)
        .toList();
    final merchantIdForOwner = merchantId;
    final products = await _client
        .from('products')
        .select()
        .inFilter('id', ids)
        .eq('owner_merchant_id', merchantIdForOwner);
    final byId = <String, Map<String, dynamic>>{
      for (final row in products)
        '${row['id']}': Map<String, dynamic>.from(row),
    };
    Map<String, List<MerchantProductVariantDraft>> variantsByProduct = {};
    try {
      final variants = await _client
          .from('merchant_product_variants')
          .select()
          .eq('merchant_id', merchantId)
          .eq('is_active', true);
      for (final row in variants) {
        final productId = '${row['product_id'] ?? ''}';
        final price =
            (row['pending_base_price_pkr'] as num?)?.toInt() ??
            (row['merchant_base_price_pkr'] as num?)?.toInt() ??
            (row['approved_customer_price_pkr'] as num?)?.toInt() ??
            0;
        variantsByProduct
            .putIfAbsent(productId, () => [])
            .add(
              MerchantProductVariantDraft(
                id: row['id'] as String?,
                name: '${row['display_name'] ?? ''}',
                pricePkr: price,
                sizeMeasurement:
                    '${row['pending_size_measurement'] ?? row['size_measurement'] ?? ''}'
                        .trim()
                        .isEmpty
                    ? null
                    : '${row['pending_size_measurement'] ?? row['size_measurement']}'
                          .trim(),
              ),
            );
      }
    } catch (_) {}
    return [
      for (final link in links)
        if (byId['${link['product_id']}'] != null)
          MerchantCatalogProduct(
            id: '${link['product_id']}',
            title: '${byId['${link['product_id']}']!['name'] ?? ''}',
            description:
                '${byId['${link['product_id']}']!['description'] ?? ''}',
            pricePkr:
                (link['approved_supply_standard_pkr'] as num?)?.toInt() ??
                (byId['${link['product_id']}']!['base_retail_price_pkr']
                        as num?)
                    ?.toInt() ??
                0,
            categoryId:
                '${byId['${link['product_id']}']!['category_id'] ?? 'PIZZA'}',
            imageUrl: byId['${link['product_id']}']!['image_url'] as String?,
            isActive: link['is_available'] != false,
            approvalStatus: '${link['approval_status'] ?? 'PENDING'}',
            hasPendingPriceChange: link['has_pending_price_change'] == true,
            variants: variantsByProduct['${link['product_id']}'] ?? const [],
            optionConfig: ProductOptionConfig.fromJson(link['option_config']),
          ),
    ];
  }

  Future<String> uploadMerchantProductImage({
    required String merchantId,
    required Uint8List bytes,
  }) {
    return ProductImageStore(client: _client)
        .uploadCompressed(originalBytes: bytes, merchantId: merchantId);
  }

  Future<void> saveMerchantCatalogProduct(Map<String, dynamic> payload) async {
    await _catalogRpc('merchant_upsert_catalog_product', {
      'p_payload': payload,
    });
  }

  Future<void> setMerchantCatalogProductActive(
    String productId,
    bool active,
  ) async {
    await _catalogRpc('merchant_set_catalog_product_active', {
      'p_product_id': productId,
      'p_active': active,
    });
  }

  Future<List<MerchantDeliveryAreaChoice>> fetchMerchantDeliveryAreas() async {
    try {
      final raw = await _liveRpc('merchant_list_delivery_areas');
      if (raw is List) {
        return [
          for (final row in raw)
            if (row is Map)
              MerchantDeliveryAreaChoice(
                id: '${row['id'] ?? ''}',
                label: '${row['label'] ?? row['display_label'] ?? ''}',
                selected: row['selected'] == true,
                radiusKm: (row['radius_km'] as num?)?.toDouble(),
              ),
        ];
      }
    } catch (_) {}

    final areas = await _client
        .from('delivery_areas')
        .select('id, display_label')
        .eq('is_active', true)
        .order('sort_order');
    final selected = <String, double?>{};
    final merchantId = await _signedInMerchantId();
    if (merchantId != null) {
      try {
        final rows = await _client
            .from('delivery_area_merchants')
            .select('area_id, radius_km')
            .eq('merchant_id', merchantId)
            .eq('is_active', true);
        for (final row in rows) {
          selected['${row['area_id'] ?? ''}'] = (row['radius_km'] as num?)
              ?.toDouble();
        }
      } catch (_) {}
    }
    return [
      for (final row in areas)
        MerchantDeliveryAreaChoice(
          id: '${row['id'] ?? ''}',
          label: '${row['display_label'] ?? ''}',
          selected: selected.containsKey('${row['id'] ?? ''}'),
          radiusKm: selected['${row['id'] ?? ''}'],
        ),
    ];
  }

  Future<void> saveMerchantDeliveryAreas(List<String> areaIds) async {
    await _liveRpc('merchant_set_delivery_areas', {'p_area_ids': areaIds});
  }

  Future<void> saveMerchantAreaRadius({
    required String areaId,
    required double radiusKm,
  }) async {
    await _liveRpc('merchant_set_area_radius', {
      'p_area_id': areaId,
      'p_radius_km': radiusKm,
    });
  }

  Future<Map<String, dynamic>> createMerchantDeliveryArea({
    required String name,
    required String city,
    required String displayLabel,
    required double latitude,
    required double longitude,
    required double radiusKm,
  }) async {
    final raw = await _liveRpc('merchant_create_delivery_area', {
      'p_name': name.trim(),
      'p_city': city.trim(),
      'p_display_label': displayLabel.trim(),
      'p_center_lat': latitude,
      'p_center_lng': longitude,
      'p_radius_km': radiusKm,
    });
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {'ok': true};
  }

  Future<void> updateMerchantShopCoverage({
    required double latitude,
    required double longitude,
    double? radiusKm,
  }) async {
    await _liveRpc('merchant_update_shop_coverage', {
      'p_lat': latitude,
      'p_lng': longitude,
      'p_max_radius_km': radiusKm,
    });
  }

  Future<String> createMerchantDeal({
    required String title,
    required String description,
    required int pricePkr,
    required String productId,
    required String areaId,
    String? imageUrl,
  }) async {
    final now = DateTime.now().toUtc();
    final raw = await _liveRpc('merchant_upsert_deal', {
      'p_deal_id': '',
      'p_title': title,
      'p_description': description,
      'p_cover_image_url': imageUrl,
      'p_image_key': 'DEAL_COMBO',
      'p_category_id': 'DEALS',
      'p_merchant_deal_price_pkr': pricePkr,
      'p_starts_at': now.toIso8601String(),
      'p_ends_at': now.add(const Duration(days: 14)).toIso8601String(),
      'p_terms': 'Available while stock lasts in the selected delivery area.',
      'p_items': [
        {'product_id': productId, 'size': 'STANDARD', 'quantity': 1},
      ],
    });
    final dealId = raw is Map ? '${raw['deal_id'] ?? raw['id'] ?? ''}' : '';
    if (dealId.isNotEmpty && areaId.isNotEmpty) {
      await _rpcOrNull('merchant_set_deal_area', {
        'p_deal_id': dealId,
        'p_area_id': areaId,
      });
    }
    return dealId;
  }

  Future<RiderProfile?> fetchRiderProfile(String riderId) async {
    List<dynamic> rows = const [];
    if (isConfigured) {
      try {
        rows = await _client.from('riders').select().eq('id', riderId).limit(1);
      } catch (_) {
        rows = const [];
      }
    }
    if (rows.isEmpty) return null;
    final row = rows.first;
    String? merchantName;
    String? areaLabel;
    final merchantId = '${row['merchant_id'] ?? ''}';
    final areaId = '${row['area_id'] ?? ''}';
    if (isConfigured && merchantId.isNotEmpty) {
      try {
        final merchants = await _client
            .from('merchants')
            .select('name')
            .eq('id', merchantId)
            .limit(1);
        if (merchants.isNotEmpty) {
          merchantName = '${merchants.first['name'] ?? ''}';
        }
      } catch (_) {}
    }
    if (isConfigured && areaId.isNotEmpty) {
      try {
        final areas = await _client
            .from('delivery_areas')
            .select('display_label')
            .eq('id', areaId)
            .limit(1);
        if (areas.isNotEmpty) {
          areaLabel = '${areas.first['display_label'] ?? ''}';
        }
      } catch (_) {}
    }
    return RiderProfile(
      id: '${row['id']}',
      riderCode: '${row['rider_code'] ?? ''}',
      fullName: '${row['full_name'] ?? ''}',
      phone: '${row['phone'] ?? ''}',
      vehicleType: '${row['vehicle_type'] ?? ''}',
      isOnline: row['is_online'] == true,
      isAvailable: row['is_available'] == true,
      activeOrderId: row['active_order_id'] as String?,
      merchantId: merchantId.isEmpty ? null : merchantId,
      merchantName: merchantName,
      areaLabel: areaLabel,
      bikeNumber: row['bike_number'] as String?,
    );
  }

  Future<void> confirmRiderAccess({
    required String merchantId,
    required String riderCode,
  }) async {
    if (!isConfigured) return;
    try {
      await _liveRpc('rider_confirm_access', {
        'p_merchant_id': merchantId.trim(),
        'p_rider_code': riderCode.trim(),
      });
    } catch (error) {
      final message = '$error'.toLowerCase();
      if (message.contains('pgrst202') ||
          message.contains('could not find the function') ||
          message.contains('schema cache')) {
        return;
      }
      rethrow;
    }
  }

  Future<List<RiderDeliveryOffer>> fetchRiderOffers() async {
    if (!isConfigured) return const [];
    late final List<dynamic> rows;
    try {
      rows = await _client
          .from('rider_offers')
          .select()
          .eq('status', 'PENDING')
          .order('created_at', ascending: false)
          .limit(20);
    } catch (_) {
      return const [];
    }
    return [
      for (final row in rows)
        RiderDeliveryOffer(
          offerId: '${row['id']}',
          orderId: '${row['order_id'] ?? ''}',
          orderCode: '${row['order_code'] ?? ''}',
          pickupLabel: '${row['pickup_label'] ?? ''}',
          dropoffArea: '${row['dropoff_area'] ?? ''}',
          dropoffShortAddress: '${row['dropoff_short_address'] ?? ''}',
          codAmountPkr: (row['cod_amount_pkr'] as num?)?.toInt() ?? 0,
          expiresAtLabel: '${row['expires_at'] ?? ''}',
          status: '${row['status'] ?? ''}',
        ),
    ];
  }

  Future<List<CustomerOrder>> fetchRiderOrders(String riderId) async {
    if (!isConfigured) return const [];
    try {
      final rows = await _client
          .from('orders')
          .select('*, order_items(*)')
          .eq('rider_id', riderId)
          .order('created_at', ascending: false)
          .limit(30);
      return [for (final row in rows) mapOrder(row)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> toggleRiderOnline(bool online) async {
    await _liveRpc('toggle_rider_online_status', {'p_is_online': online});
  }

  Future<void> acceptRiderOffer(String offerId) async {
    await _liveRpc('accept_rider_offer', {'p_offer_id': offerId});
  }

  Future<void> declineRiderOffer(String offerId) async {
    await _liveRpc('decline_rider_offer', {'p_offer_id': offerId});
  }

  Future<void> riderOrderAction(String orderId, String action) async {
    await _liveRpc('rider_order_action', {
      'p_order_id': orderId,
      'p_action': action,
    });
  }

  Future<void> recordCodCollection(
    String orderId,
    int amountPkr, {
    String outcome = 'FULL',
    String notes = '',
  }) async {
    await _liveRpc('rider_record_cod_collection', {
      'p_order_id': orderId,
      'p_amount_collected_pkr': amountPkr,
      'p_outcome': outcome,
      'p_notes': notes,
    });
  }

  Future<List<LocationPromotionDeal>> fetchLocationPromotions(
    String? areaId,
  ) async {
    if (isConfigured) {
      try {
        final raw = await _liveRpc('get_location_promotions', {
          'p_area_id': areaId,
        });
        if (raw is List) {
          return [
            for (final row in raw)
              if (row is Map) _mapLocationPromotion(row),
          ];
        }
      } catch (_) {
        // Live catalog offers are filtered separately. Do not reintroduce
        // the global Firebase offer list as area promotions.
      }
      return const [];
    }
    final catalog = await FirebaseCatalogRepository().fetchCatalog();
    if (catalog == null) return const [];
    return [
      for (final offer in catalog.offers)
        LocationPromotionDeal(
          dealId: offer.id,
          title: offer.title,
          subtitle: offer.subtitle,
          customerPricePkr: offer.discountedPricePkr,
          badgeLabel: offer.highlightBadge.isEmpty
              ? 'DEAL'
              : offer.highlightBadge,
          productIds: [
            if ((offer.linkedProductId ?? '').trim().isNotEmpty)
              offer.linkedProductId!.trim(),
          ],
        ),
    ];
  }

  LocationPromotionDeal _mapLocationPromotion(Map<dynamic, dynamic> row) {
    final items = row['items'];
    return LocationPromotionDeal(
      dealId: '${row['deal_id'] ?? row['id'] ?? ''}',
      title: '${row['title'] ?? ''}',
      subtitle: '${row['subtitle'] ?? row['description'] ?? ''}',
      customerPricePkr:
          (row['customer_price_pkr'] as num?)?.toInt() ??
          (row['customer_deal_price_pkr'] as num?)?.toInt() ??
          0,
      imageUrl: () {
        final value = row['cover_image_url'] ?? row['image_url'];
        return value is String && value.trim().isNotEmpty ? value : null;
      }(),
      badgeLabel: '${row['badge_label'] ?? 'DEAL'}',
      merchantDisplayLabel: '${row['merchant_display_label'] ?? 'BFC Kitchen'}',
      productIds: [
        if (items is List)
          for (final item in items)
            if (item is Map && '${item['product_id'] ?? ''}'.trim().isNotEmpty)
              '${item['product_id']}'.trim(),
      ],
    );
  }

  Future<List<Map<String, dynamic>>> fetchReviewableMerchants() async {
    if (isConfigured) {
      try {
        final raw = await _liveRpc('get_reviewable_merchants');
        if (raw is List && raw.isNotEmpty) {
          return [
            for (final row in raw)
              if (row is Map<String, dynamic>) row,
          ];
        }
      } catch (_) {}
    }
    return const [];
  }

  Future<void> submitCustomerReview({
    required String merchantId,
    required int rating,
    required String comment,
    String? orderId,
  }) async {
    if (!isConfigured) {
      throw StateError('SUPABASE_ANON_KEY not configured');
    }
    await _liveRpc('submit_customer_review', {
      'p_merchant_id': merchantId,
      'p_rating': rating,
      'p_comment': comment,
      'p_order_id': orderId,
    });
  }

  Future<List<Map<String, dynamic>>> fetchMyReviews() async {
    dynamic raw;
    try {
      if (!isConfigured) return const [];
      raw = await _liveRpc('list_my_customer_reviews');
    } catch (_) {
      raw = const [];
    }
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map<String, dynamic>) row,
    ];
  }

  Future<void> registerDevicePushToken({
    required String fcmToken,
    required String deviceId,
    required String platform,
  }) async {
    if (!isConfigured || _client.auth.currentUser == null) return;
    try {
      await _liveRpc('register_device_push_token', {
        'p_fcm_token': fcmToken,
        'p_platform': platform,
        'p_device_id': deviceId,
        'p_app_version': '1.0.0',
      });
    } catch (_) {}
  }

  Future<void> deactivateDevicePushToken({String? fcmToken}) async {
    if (!isConfigured || _client.auth.currentUser == null) return;
    try {
      await _liveRpc('deactivate_device_push_token', {'p_fcm_token': fcmToken});
    } catch (_) {}
  }

  Future<dynamic> rpc(String name, [Map<String, dynamic>? params]) async {
    if (isConfigured) {
      try {
        return await _liveRpc(name, params);
      } catch (_) {
        // Fall through to Firebase when the Supabase RPC is missing.
      }
    }
    return const <Map<String, dynamic>>[];
  }
}
