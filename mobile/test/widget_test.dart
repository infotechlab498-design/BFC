import 'package:bfc/core/utils/formatters.dart';
import 'package:bfc/data/demo/demo_catalog.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PKR formatter groups thousands', () {
    expect(formatPkr(1500), 'Rs. 1,500');
    expect(formatPkr(999), 'Rs. 999');
  });

  test('demo catalog preserves 28 distinct products and four roles exist', () {
    expect(DemoCatalog.products.length, 33);
    expect(DemoCatalog.categories.length, 8);
    expect(UserRole.values.length, 4);
    expect(
      DemoCatalog.products.map((item) => item.visualKind).toSet().length,
      greaterThan(20),
    );
  });

  test('half/full products expose multiple customer options', () {
    final pizza = DemoCatalog.products.firstWhere(
      (item) => item.id == 'p_chicken_tikka',
    );
    expect(pizza.hasMultipleCustomerOptions, isTrue);
    expect(pizza.priceForSize(ProductSizeOption.half), 550);
    expect(pizza.priceForSize(ProductSizeOption.full), 999);
  });

  test('prepaid orders stay unpaid until verification', () {
    const order = CustomerOrder(
      orderId: 'BFC-1',
      createdAtLabel: 'now',
      items: [],
      subtotalPkr: 100,
      deliveryFeePkr: 0,
      discountPkr: 0,
      totalPkr: 100,
      deliveryAddress: 'addr',
      contactPhone: '0300',
      paymentMethod: 'Prepaid',
      status: OrderStatus.awaitingPayment,
      assignedKitchenLabel: 'Kitchen',
      estimatedDelivery: '30 min',
      riderName: 'Pending',
      riderCode: 'PENDING',
      paymentStatus: 'AWAITING_PAYMENT',
      unpaidRiskFlag: true,
    );
    expect(order.isWaitingForPaymentVerification, isTrue);
    expect(order.canChatWithRider, isFalse);
  });
}
