import 'package:bfc/domain/models/bfc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tikka = Product(
    id: 'p_chicken_tikka',
    name: 'Chicken Tikka Pizza',
    categoryId: CategoryId.pizza,
    description: '',
    visualKind: 'PIZZA_TIKKA',
    basePricePkr: 550,
  );
  const zinger = Product(
    id: 'p_zinger_burger',
    name: 'Zinger Burger',
    categoryId: CategoryId.burgers,
    description: '',
    visualKind: 'BURGER_ZINGER',
    basePricePkr: 420,
  );
  const tikkaOffer = SpecialOffer(
    id: 'offer_pizza_50',
    title: '50% OFF Chicken Tikka Pizza',
    highlightBadge: '50% OFF',
    subtitle: '',
    description: '',
    visualKind: 'PIZZA_TIKKA',
    bannerKind: 'HERO_BANNER',
    originalPricePkr: 1100,
    discountedPricePkr: 550,
    expiryLabel: 'Ends today',
    promoCode: 'BFC50',
    includedItems: [],
    linkedProductId: 'p_chicken_tikka',
  );

  test('linked offer stays hidden when its product is not in the area catalog', () {
    expect(tikkaOffer.isVisibleFor(const [zinger]), isFalse);
    expect(tikkaOffer.isVisibleFor(const [tikka, zinger]), isTrue);
  });

  test('area deal stays hidden when a deal item is missing from the catalog', () {
    const deal = LocationPromotionDeal(
      dealId: 'deal_tikka',
      title: 'Tikka combo',
      customerPricePkr: 550,
      productIds: ['p_chicken_tikka'],
    );
    expect(deal.isVisibleFor(const [zinger]), isFalse);
    expect(deal.isVisibleFor(const [tikka]), isTrue);
  });
}
