import 'package:bfc/features/merchant/deal_form_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phones keep the create deal form full screen', () {
    expect(DealFormLayout.isPopup(390), isFalse);
    expect(DealFormLayout.isPopup(599), isFalse);
  });

  test('tablets and desktops open a centered popup sized to the viewport', () {
    expect(DealFormLayout.isPopup(600), isTrue);
    expect(DealFormLayout.popupWidth(800), 560);
    expect(DealFormLayout.popupWidth(1024), 640);
    expect(DealFormLayout.popupWidth(1440), 720);
    expect(DealFormLayout.popupWidth(640), 560);
    expect(DealFormLayout.popupHeight(900), 868);
  });
}
