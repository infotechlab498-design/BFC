import 'package:bfc/features/admin/admin_json.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('product activate payload includes every live upsert argument', () {
    final params = adminProductUpsertParams(
      row: {
        'id': 'p_chicken_pizza',
        'category_id': 'PIZZA',
        'name': 'chicken Pizza',
        'description': 'Hot',
        'image_key': 'PIZZA_TIKKA',
        'image_url': 'https://example.com/pizza.png',
        'base_retail_price_pkr': 599,
        'half_retail_price_pkr': 399,
        'full_retail_price_pkr': 699,
        'spice_level': 1,
        'sort_order': 4,
        'is_active': false,
      },
      id: 'p_chicken_pizza',
      categoryId: 'PIZZA',
      name: 'chicken Pizza',
      description: 'Hot',
      pricePkr: 599,
      isActive: true,
      reason: 'Admin product activation change',
    );

    expect(params['p_is_active'], isTrue);
    expect(params['p_is_available'], isTrue);
    expect(params['p_half_retail_price_pkr'], 399);
    expect(params['p_full_retail_price_pkr'], 699);
    expect(
      params.keys,
      containsAll([
        'p_id',
        'p_category_id',
        'p_name',
        'p_description',
        'p_image_key',
        'p_image_url',
        'p_base_retail_price_pkr',
        'p_original_retail_price_pkr',
        'p_half_retail_price_pkr',
        'p_full_retail_price_pkr',
        'p_prep_minutes_label',
        'p_is_available',
        'p_is_popular',
        'p_is_best_seller',
        'p_is_recommended',
        'p_badge_label',
        'p_spice_level',
        'p_is_active',
        'p_sort_order',
        'p_reason',
      ]),
    );
  });
}
