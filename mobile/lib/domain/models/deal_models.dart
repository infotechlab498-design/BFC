class DealItemModel {
  const DealItemModel({
    required this.productId,
    required this.productName,
    required this.variantLabel,
    required this.unitPricePkr,
    required this.quantity,
    this.imageUrl,
    this.variantId,
  });

  final String productId;
  final String productName;
  final String variantLabel;
  final int unitPricePkr;
  final int quantity;
  final String? imageUrl;
  final String? variantId;

  String get lineKey => '$productId::${variantLabel.trim().toLowerCase()}';

  int get lineTotalPkr => unitPricePkr * quantity;

  DealItemModel copyWith({int? quantity, int? unitPricePkr}) {
    return DealItemModel(
      productId: productId,
      productName: productName,
      variantLabel: variantLabel,
      unitPricePkr: unitPricePkr ?? this.unitPricePkr,
      quantity: quantity ?? this.quantity,
      imageUrl: imageUrl,
      variantId: variantId,
    );
  }

  Map<String, dynamic> toRpcJson() => {
    'product_id': productId,
    'variant_label': variantLabel,
    'unit_price': unitPricePkr,
    'quantity': quantity,
  };
}

class DealMenuProduct {
  const DealMenuProduct({
    required this.id,
    required this.title,
    required this.pricePkr,
    this.imageUrl,
    this.variants = const [],
  });

  final String id;
  final String title;
  final int pricePkr;
  final String? imageUrl;
  final List<DealMenuVariant> variants;
}

class DealMenuVariant {
  const DealMenuVariant({required this.label, required this.pricePkr, this.id});

  final String? id;
  final String label;
  final int pricePkr;
}

class DealAreaChoice {
  const DealAreaChoice({
    required this.id,
    required this.label,
    required this.covered,
  });

  final String id;
  final String label;
  final bool covered;
}

int dealOriginalValuePkr(Iterable<DealItemModel> items) {
  return items.fold<int>(0, (sum, item) => sum + item.lineTotalPkr);
}

int dealSavingsPkr(int originalValuePkr, int dealPricePkr) {
  return originalValuePkr - dealPricePkr;
}

int dealDiscountPercent(int originalValuePkr, int dealPricePkr) {
  if (originalValuePkr <= 0 || dealPricePkr >= originalValuePkr) return 0;
  return (((originalValuePkr - dealPricePkr) / originalValuePkr) * 100).round();
}

String formatDealPkr(num amount) {
  final digits = amount.round().abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return 'PKR $buffer';
}
