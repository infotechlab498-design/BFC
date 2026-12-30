import 'package:bfc/data/repositories/bfc_repository.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('repository demo catalog is available without network', () {
    final repo = BfcRepository(configuredOverride: false);
    final catalog = repo.demoCatalog();
    expect(catalog.products, isNotEmpty);
    expect(catalog.offers, isNotEmpty);
    expect(repo.isConfigured, isFalse);
  });

  test('cart RPC payload preserves merchant deal and offer flags', () {
    const deal = CartItem(
      key: 'deal_abc',
      productId: 'p_family_feast',
      name: 'Deal',
      visualKind: 'DEAL_COMBO',
      size: ProductSizeOption.standard,
      unitPricePkr: 2199,
      quantity: 1,
      isMerchantDeal: true,
      dealId: 'abc',
    );
    final payload = deal.toRpcPayload();
    expect(payload['is_merchant_deal'], isTrue);
    expect(payload['deal_id'], 'abc');
    expect(payload['is_offer_bundle'], isFalse);

    const offer = CartItem(
      key: 'offer_pizza_50',
      productId: 'p_chicken_tikka',
      name: 'Offer',
      visualKind: 'PIZZA_TIKKA',
      size: ProductSizeOption.half,
      unitPricePkr: 550,
      quantity: 1,
      isOfferBundle: true,
    );
    final offerPayload = offer.toRpcPayload();
    expect(offerPayload['is_offer_bundle'], isTrue);
    expect(offerPayload['offer_id'], 'pizza_50');
  });
}
