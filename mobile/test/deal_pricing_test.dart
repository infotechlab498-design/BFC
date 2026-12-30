import 'package:bfc/domain/models/deal_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('deal original value, savings, and discount stay in sync', () {
    const items = [
      DealItemModel(
        productId: 'p1',
        productName: 'Zinger Burger',
        variantLabel: 'Regular',
        unitPricePkr: 450,
        quantity: 2,
      ),
      DealItemModel(
        productId: 'p2',
        productName: 'Loaded Fries',
        variantLabel: 'Large',
        unitPricePkr: 750,
        quantity: 1,
      ),
    ];
    expect(dealOriginalValuePkr(items), 1650);
    expect(dealSavingsPkr(1650, 1299), 351);
    expect(dealDiscountPercent(1650, 1299), 21);
    expect(formatDealPkr(1650), 'PKR 1,650');
  });
}
