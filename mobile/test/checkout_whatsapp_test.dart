import 'package:bfc/core/payments/checkout_payment_accounts.dart';
import 'package:bfc/core/payments/checkout_whatsapp.dart';
import 'package:bfc/core/payments/external_payment_launcher.dart';
import 'package:bfc/core/widgets/payment_provider_logo.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:bfc/features/customer/checkout_wallet_options.dart';
import 'package:bfc/features/customer/checkout_whatsapp_dialog.dart';
import 'package:bfc/features/customer/prepaid_payment_proof_card.dart';
import 'package:bfc/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const item = CartItem(
    key: 'pizza-1',
    productId: 'pizza-1',
    name: 'Chicken Tikka Pizza',
    visualKind: 'pizza',
    size: ProductSizeOption.full,
    unitPricePkr: 550,
    quantity: 2,
  );
  const account = CustomerAccount(
    fullName: 'Demo Customer',
    email: 'demo.customer@bfcpak.com',
    phone: '0300-1234567',
    role: UserRole.customer,
  );
  const state = AppState(
    account: account,
    cartItems: [item],
    gpsLat: 33.58126,
    gpsLng: 73.09442,
    gpsAddressLabel: 'Chaklala Scheme 3, Rawalpindi',
    locationReady: true,
    selectedPaymentMethod: 'PREPAID',
    selectedPaymentProvider: 'JAZZCASH',
  );

  test('blocked checkout builds a WhatsApp order with pin and items', () {
    final message = buildCheckoutWhatsAppMessage(
      state: state,
      reason: 'No open kitchen can take this order at your location right now.',
      deliveryAddress: 'Chaklala Scheme 3, Rawalpindi',
    );
    expect(message, contains('Demo Customer'));
    expect(message, contains('0300-1234567'));
    expect(message, contains('2x Chicken Tikka Pizza'));
    expect(message, contains('33.58126, 73.09442'));
    expect(message, contains('JAZZCASH'));
    expect(message, isNot(contains('add this address or area')));
  });

  test('admin WhatsApp number falls back when support contact is empty', () {
    expect(checkoutWhatsAppNumber(''), adminWhatsAppNumber);
    expect(checkoutWhatsAppNumber('03053346690'), '03053346690');
    expect(whatsAppInternationalNumber('03053346690'), '923053346690');
  });

  test('service restriction messages stay readable', () {
    expect(
      checkoutRestrictionMessage(error: 'NO_ELIGIBLE_MERCHANT'),
      'No kitchen is linked to this delivery area yet.',
    );
    expect(
      checkoutRestrictionMessage(error: 'Select a delivery area'),
      'This delivery area is not available in the system yet.',
    );
  });

  test(
    'live RPC wallet rows keep JazzCash, Easypaisa, and NayaPay visible',
    () {
      final parsed = paymentAccountFromRow({
        'provider': 'JAZZCASH',
        'display_name': 'JazzCash',
        'account_title': 'BFC Wallet',
        'account_number': '03001112222',
      });
      expect(parsed.providerId, 'JAZZCASH');
      expect(parsed.displayTitle, 'JazzCash');
      expect(parsed.accountNumber, '03001112222');

      final visible = checkoutVisiblePaymentAccounts(const []);
      expect(visible.map((account) => account.providerId), [
        'JAZZCASH',
        'EASYPAISA',
        'NAYAPAY',
      ]);
    },
  );

  test('wallet logos resolve to the downloaded brand assets', () {
    expect(
      PaymentProviderLogo.assetFor('JAZZCASH'),
      'assets/payments/jazzcash.png',
    );
    expect(
      PaymentProviderLogo.assetFor('easypaisa'),
      'assets/payments/easypaisa.png',
    );
    expect(
      PaymentProviderLogo.assetFor('NayaPay'),
      'assets/payments/nayapay.png',
    );
  });

  testWidgets('checkout keeps JazzCash, Easypaisa, and NayaPay visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CheckoutWalletOptions(accounts: [], selectedProvider: null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('JazzCash'), findsOneWidget);
    expect(find.text('Easypaisa'), findsOneWidget);
    expect(find.text('NayaPay'), findsOneWidget);
    expect(find.text('03053346690'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(3));
  });

  testWidgets('wallet logos render from the bundled brand assets', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              PaymentProviderLogo(providerId: 'JAZZCASH'),
              PaymentProviderLogo(providerId: 'EASYPAISA'),
              PaymentProviderLogo(providerId: 'NAYAPAY'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(3));
  });

  testWidgets('payment proof screen asks for TID or WhatsApp screenshot', (
    tester,
  ) async {
    const order = CustomerOrder(
      orderId: 'BFC-1001',
      createdAtLabel: 'Just now',
      items: [item],
      subtotalPkr: 1100,
      deliveryFeePkr: 100,
      discountPkr: 0,
      totalPkr: 1200,
      deliveryAddress: 'Chaklala Scheme 3, Rawalpindi',
      contactPhone: '0300-1234567',
      paymentMethod: 'Prepaid',
      status: OrderStatus.awaitingPayment,
      assignedKitchenLabel: 'BFC Partner Kitchen',
      estimatedDelivery: '25-35 min',
      riderName: 'Assigning rider...',
      riderCode: 'PENDING',
      dbOrderUuid: 'order-uuid',
      paymentStatus: 'AWAITING_PAYMENT',
      unpaidRiskFlag: true,
    );
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PrepaidPaymentProofCard(order: order, state: state),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Transaction ID'), findsOneWidget);
    expect(find.text('Submit transaction ID'), findsOneWidget);
    expect(find.text('Send screenshot on WhatsApp'), findsOneWidget);
    expect(find.textContaining('03053346690'), findsOneWidget);
  });

  testWidgets('checkout restriction popup includes a WhatsApp button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showCheckoutWhatsAppDialog(
                context: context,
                state: state,
                reason:
                    'This delivery area is not available in the system yet.',
                deliveryAddress: 'Chaklala Scheme 3, Rawalpindi',
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Send order on WhatsApp'), findsOneWidget);
    expect(find.text('Send this order on WhatsApp.'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.textContaining('Chicken Tikka Pizza'), findsNothing);
    expect(find.textContaining('Admin can add this area'), findsNothing);
  });
}
