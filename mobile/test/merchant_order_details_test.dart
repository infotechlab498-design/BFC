import 'package:bfc/core/orders/merchant_customer_contact.dart';
import 'package:bfc/core/orders/merchant_order_receipt.dart';
import 'package:bfc/core/routing/auth_redirect.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const order = CustomerOrder(
    orderId: 'BFC-1027',
    createdAtLabel: '2026-12-31 12:57',
    items: [
      CartItem(
        key: 'combo-1',
        productId: 'combo-1',
        name: 'Midnight Loaded Combo',
        visualKind: 'PIZZA_TIKKA',
        size: ProductSizeOption.standard,
        unitPricePkr: 889,
        quantity: 1,
        isOfferBundle: true,
      ),
    ],
    subtotalPkr: 889,
    deliveryFeePkr: 100,
    discountPkr: 0,
    totalPkr: 989,
    deliveryAddress: 'Chaklala Scheme 3, Rawalpindi',
    contactPhone: '03001234567',
    paymentMethod: 'Prepaid',
    status: OrderStatus.merchantAccepted,
    assignedKitchenLabel: 'M24 PIZZA',
    estimatedDelivery: '',
    riderName: 'Assigning rider...',
    riderCode: 'PENDING',
    paymentStatus: 'PAYMENT_VERIFIED',
    customerName: 'demo.customer',
  );

  test('merchant order details route stays available to merchants', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.merchant,
        signedIn: true,
        location: '/merchant/orders/BFC-1027',
      ),
      isNull,
    );
  });

  test('Pakistani customer numbers normalize for WhatsApp', () {
    expect(normalizeCustomerPhoneDigits('0300-1234567'), '923001234567');
    expect(isUsableCustomerPhone('03001234567'), isTrue);
    expect(isUsableCustomerPhone(''), isFalse);
    expect(
      merchantOrderWhatsAppMessage('BFC-1027'),
      contains('BFC-1027'),
    );
  });

  test('receipt uses authoritative totals and is not payment proof', () {
    final text = merchantReceiptText(order, merchantName: 'M24 PIZZA');
    expect(text, contains('Midnight Loaded Combo'));
    expect(text, contains('Rs. 889'));
    expect(text, contains('Rs. 100'));
    expect(text, contains('Rs. 989'));
    expect(text, contains('not proof of payment'));
    expect(merchantReceiptPdf(order, merchantName: 'M24 PIZZA'), isNotEmpty);
  });
}
