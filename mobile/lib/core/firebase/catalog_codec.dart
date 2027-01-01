import '../../domain/catalog/product_option_config.dart';
import '../../domain/models/bfc_models.dart';

class FastCatalog {
  const FastCatalog({
    required this.categories,
    required this.products,
    required this.offers,
    required this.deliveryAreas,
    this.relationships = const [],
    this.source = 'firebase',
    this.updatedAt,
  });

  final List<FoodCategory> categories;
  final List<Product> products;
  final List<SpecialOffer> offers;
  final List<DeliveryArea> deliveryAreas;
  final List<CategoryRelationshipRule> relationships;
  final String source;
  final String? updatedAt;

  bool get isEmpty => products.isEmpty && categories.isEmpty;
}

class CatalogCodec {
  const CatalogCodec._();

  static Map<String, dynamic> encode(FastCatalog catalog) {
    return {
      'source': catalog.source,
      'updated_at':
          catalog.updatedAt ?? DateTime.now().toUtc().toIso8601String(),
      'categories': [
        for (final item in catalog.categories) encodeCategory(item),
      ],
      'products': [for (final item in catalog.products) encodeProduct(item)],
      'offers': [for (final item in catalog.offers) encodeOffer(item)],
      'delivery_areas': [
        for (final item in catalog.deliveryAreas) encodeArea(item),
      ],
      'relationships': [
        for (final item in catalog.relationships) encodeRelationship(item),
      ],
    };
  }

  static FastCatalog decode(Map<String, dynamic> raw) {
    return FastCatalog(
      source: '${raw['source'] ?? 'firebase'}',
      updatedAt: raw['updated_at'] == null ? null : '${raw['updated_at']}',
      categories: [
        for (final row in _maps(raw['categories']))
          ?_tryDecode(() => decodeCategory(row)),
      ],
      products: [
        for (final row in _maps(raw['products']))
          ?_tryDecode(() => decodeProduct(row)),
      ],
      offers: [
        for (final row in _maps(raw['offers']))
          ?_tryDecode(() => decodeOffer(row)),
      ],
      deliveryAreas: [
        for (final row in _maps(raw['delivery_areas']))
          ?_tryDecode(() => decodeArea(row)),
      ],
      relationships: [
        for (final row in _maps(raw['relationships']))
          ?_tryDecode(() => decodeRelationship(row)),
      ],
    );
  }

  static T? _tryDecode<T>(T Function() decode) {
    try {
      return decode();
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> encodeCategory(FoodCategory item) => {
    'id': item.id.wire,
    'name': item.name,
    'subtitle': item.subtitle,
    'visual_kind': item.visualKind,
    'item_count': item.itemCount,
  };

  static FoodCategory decodeCategory(Map<String, dynamic> row) => FoodCategory(
    id: CategoryIdX.parse('${row['id']}'),
    name: '${row['name'] ?? ''}',
    subtitle: '${row['subtitle'] ?? ''}',
    visualKind: '${row['visual_kind'] ?? row['image_key'] ?? 'PIZZA_TIKKA'}',
    itemCount: _int(row['item_count']),
  );

  static Map<String, dynamic> encodeProduct(Product item) => {
    'id': item.id,
    'name': item.name,
    'category_id': item.categoryId.wire,
    'description': item.description,
    'visual_kind': item.visualKind,
    'base_price_pkr': item.basePricePkr,
    'original_price_pkr': item.originalPricePkr,
    'half_price_pkr': item.halfPricePkr,
    'full_price_pkr': item.fullPricePkr,
    'rating': item.rating,
    'prep_minutes': item.prepMinutes,
    'is_available': item.isAvailable,
    'is_popular': item.isPopular,
    'is_recommended': item.isRecommended,
    'is_best_seller': item.isBestSeller,
    'badge_label': item.badgeLabel,
    'spice_level': item.spiceLevel,
    'pricing_mode': item.pricingMode.wire,
    'half_label': item.halfLabel,
    'full_label': item.fullLabel,
    'is_half_active': item.isHalfActive,
    'is_full_active': item.isFullActive,
    'primary_image_url': item.primaryImageUrl,
    'option_config': item.optionConfig.toJson(),
    'variants': [
      for (final variant in item.variants)
        {
          'id': variant.id,
          'label': variant.label,
          'customer_price_pkr': variant.customerPricePkr,
          'size_measurement': variant.sizeMeasurement,
          'sort_order': variant.sortOrder,
        },
    ],
  };

  static Product decodeProduct(Map<String, dynamic> row) => Product(
    id: '${row['id']}',
    name: '${row['name'] ?? ''}',
    categoryId: CategoryIdX.parse('${row['category_id']}'),
    description: '${row['description'] ?? ''}',
    visualKind: '${row['visual_kind'] ?? row['image_key'] ?? 'PIZZA_TIKKA'}',
    basePricePkr: _int(row['base_price_pkr'] ?? row['base_retail_price_pkr']),
    originalPricePkr: _intOrNull(
      row['original_price_pkr'] ?? row['original_retail_price_pkr'],
    ),
    halfPricePkr: _intOrNull(
      row['half_price_pkr'] ?? row['half_retail_price_pkr'],
    ),
    fullPricePkr: _intOrNull(
      row['full_price_pkr'] ?? row['full_retail_price_pkr'],
    ),
    rating: (row['rating'] as num?)?.toDouble() ?? 4.7,
    prepMinutes:
        '${row['prep_minutes'] ?? row['prep_minutes_label'] ?? '20-25 min'}',
    isAvailable: row['is_available'] != false,
    isPopular: row['is_popular'] == true,
    isRecommended: row['is_recommended'] == true,
    isBestSeller: row['is_best_seller'] == true,
    badgeLabel: row['badge_label'] as String?,
    spiceLevel: _int(row['spice_level']),
    pricingMode: PricingModeX.parse('${row['pricing_mode'] ?? ''}'),
    halfLabel: '${row['half_label'] ?? 'Half'}',
    fullLabel: '${row['full_label'] ?? 'Full'}',
    isHalfActive: row['is_half_active'] != false,
    isFullActive: row['is_full_active'] != false,
    primaryImageUrl:
        row['primary_image_url'] as String? ?? row['image_url'] as String?,
    optionConfig: ProductOptionConfig.fromJson(row['option_config']),
    variants: [
      for (final variant in _maps(row['variants']))
        ProductVariantOption(
          id: '${variant['id']}',
          label: '${variant['label'] ?? ''}',
          customerPricePkr: _int(variant['customer_price_pkr']),
          sizeMeasurement: variant['size_measurement'] as String?,
          sortOrder: _int(variant['sort_order']),
        ),
    ],
  );

  static Map<String, dynamic> encodeOffer(SpecialOffer item) => {
    'id': item.id,
    'title': item.title,
    'highlight_badge': item.highlightBadge,
    'subtitle': item.subtitle,
    'description': item.description,
    'visual_kind': item.visualKind,
    'banner_kind': item.bannerKind,
    'original_price_pkr': item.originalPricePkr,
    'discounted_price_pkr': item.discountedPricePkr,
    'expiry_label': item.expiryLabel,
    'promo_code': item.promoCode,
    'included_items': item.includedItems,
    'min_order_pkr': item.minOrderPkr,
    'linked_product_id': item.linkedProductId,
  };

  static SpecialOffer decodeOffer(Map<String, dynamic> row) => SpecialOffer(
    id: '${row['id']}',
    title: '${row['title'] ?? ''}',
    highlightBadge: '${row['highlight_badge'] ?? ''}',
    subtitle: '${row['subtitle'] ?? ''}',
    description: '${row['description'] ?? ''}',
    visualKind: '${row['visual_kind'] ?? row['image_key'] ?? 'PIZZA_TIKKA'}',
    bannerKind:
        '${row['banner_kind'] ?? row['banner_image_key'] ?? 'HERO_BANNER'}',
    originalPricePkr: _int(row['original_price_pkr']),
    discountedPricePkr: _int(row['discounted_price_pkr']),
    expiryLabel: '${row['expiry_label'] ?? 'Limited time'}',
    promoCode: '${row['promo_code'] ?? ''}',
    includedItems: [
      for (final item in (row['included_items'] as List? ?? const [])) '$item',
    ],
    minOrderPkr: _int(row['min_order_pkr']),
    linkedProductId: () {
      final value = '${row['linked_product_id'] ?? row['linkedProductId'] ?? ''}'
          .trim();
      return value.isEmpty || value == 'null' ? null : value;
    }(),
  );

  static Map<String, dynamic> encodeArea(DeliveryArea item) => {
    'id': item.id,
    'city': item.city,
    'name': item.name,
    'display_label': item.displayLabel,
    'center_lat': item.centerLat,
    'center_lng': item.centerLng,
    'delivery_fee_pkr': item.deliveryFeePkr,
    'free_delivery_threshold_pkr': item.freeDeliveryThresholdPkr,
    'min_order_pkr': item.minOrderPkr,
  };

  static DeliveryArea decodeArea(Map<String, dynamic> row) => DeliveryArea(
    id: '${row['id']}',
    city: '${row['city'] ?? ''}',
    name: '${row['name'] ?? ''}',
    displayLabel: '${row['display_label'] ?? row['name'] ?? ''}',
    centerLat: (row['center_lat'] as num?)?.toDouble() ?? 33.6261,
    centerLng: (row['center_lng'] as num?)?.toDouble() ?? 73.0714,
    deliveryFeePkr: _int(row['delivery_fee_pkr'], fallback: 100),
    freeDeliveryThresholdPkr: _int(
      row['free_delivery_threshold_pkr'],
      fallback: 1500,
    ),
    minOrderPkr: _int(row['min_order_pkr']),
  );

  static Map<String, dynamic> encodeRelationship(
    CategoryRelationshipRule item,
  ) => {
    'id': item.id,
    'source_category_id': item.sourceCategoryId.wire,
    'related_category_id': item.relatedCategoryId.wire,
    'related_category_name': item.relatedCategoryName,
    'display_order': item.displayOrder,
    'is_enabled': item.isEnabled,
    'max_products_to_display': item.maxProductsToDisplay,
    'section_title_override': item.sectionTitleOverride,
  };

  static CategoryRelationshipRule decodeRelationship(
    Map<String, dynamic> row,
  ) => CategoryRelationshipRule(
    id: '${row['id']}',
    sourceCategoryId: CategoryIdX.parse('${row['source_category_id']}'),
    relatedCategoryId: CategoryIdX.parse('${row['related_category_id']}'),
    relatedCategoryName: '${row['related_category_name'] ?? ''}',
    displayOrder: _int(row['display_order']),
    isEnabled: row['is_enabled'] != false,
    maxProductsToDisplay: _int(row['max_products_to_display'], fallback: 3),
    sectionTitleOverride: row['section_title_override'] as String?,
  );

  static List<Map<String, dynamic>> _maps(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          item
        else if (item is Map)
          Map<String, dynamic>.from(item),
    ];
  }

  static int _int(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? fallback;
  }

  static int? _intOrNull(Object? value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    return int.tryParse('$value');
  }
}
