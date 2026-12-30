/// Central category-to-option schema for merchant product setup and the
/// customer product details screen.
library;

enum VariantProfileId { beverages, pieces, desi, pizza, combo, portions }

class VariantPreset {
  const VariantPreset({required this.name, this.subtitle = ''});

  final String name;
  final String subtitle;
}

class OptionChoiceTemplate {
  const OptionChoiceTemplate({
    required this.id,
    required this.label,
    this.pricePkr = 0,
    this.included = true,
  });

  final String id;
  final String label;
  final int pricePkr;
  final bool included;
}

class OptionGroupTemplate {
  const OptionGroupTemplate({
    required this.id,
    required this.title,
    required this.choices,
    this.required = false,
    this.multi = false,
    this.merchantHint = '',
  });

  final String id;
  final String title;
  final List<OptionChoiceTemplate> choices;
  final bool required;
  final bool multi;
  final String merchantHint;
}

class CategoryVariantProfile {
  const CategoryVariantProfile({
    required this.id,
    required this.sectionTitle,
    required this.unitLabel,
    required this.defaultRows,
    required this.quickAdd,
    required this.groups,
    this.builderTitle = 'Variants',
    this.builderHint = '',
  });

  final VariantProfileId id;
  final String sectionTitle;
  final String unitLabel;
  final String builderTitle;
  final String builderHint;
  final List<VariantPreset> defaultRows;
  final List<VariantPreset> quickAdd;
  final List<OptionGroupTemplate> groups;

  String get wire => id.name;
}

const _drinkFlavors = [
  OptionChoiceTemplate(id: 'coca_cola', label: 'Coca-Cola'),
  OptionChoiceTemplate(id: 'pepsi', label: 'Pepsi'),
  OptionChoiceTemplate(id: 'sprite', label: 'Sprite'),
  OptionChoiceTemplate(id: 'seven_up', label: '7Up'),
  OptionChoiceTemplate(id: 'mirinda', label: 'Mirinda'),
  OptionChoiceTemplate(id: 'fanta', label: 'Fanta'),
  OptionChoiceTemplate(id: 'mountain_dew', label: 'Mountain Dew'),
  OptionChoiceTemplate(id: 'cola_next', label: 'Cola Next'),
  OptionChoiceTemplate(id: 'fizup_next', label: 'Fizup Next'),
];

const _drinkPrep = [
  OptionChoiceTemplate(id: 'chilled', label: 'Chilled'),
  OptionChoiceTemplate(id: 'room', label: 'Room Temperature'),
  OptionChoiceTemplate(id: 'ice_cup', label: 'With Ice & Cup'),
];

const _pieceDips = [
  OptionChoiceTemplate(id: 'garlic_mayo', label: 'Garlic Mayo'),
  OptionChoiceTemplate(id: 'spicy_red', label: 'Spicy Red Glaze'),
  OptionChoiceTemplate(id: 'ranch', label: 'Ranch'),
];

const _pizzaCrusts = [
  OptionChoiceTemplate(id: 'pan', label: 'Pan'),
  OptionChoiceTemplate(id: 'thin', label: 'Thin Crust'),
  OptionChoiceTemplate(id: 'stuffed', label: 'Stuffed', included: false),
];

const categoryVariantConfig = <VariantProfileId, CategoryVariantProfile>{
  VariantProfileId.beverages: CategoryVariantProfile(
    id: VariantProfileId.beverages,
    sectionTitle: 'Select Bottle Size',
    unitLabel: 'ml / Litre',
    builderTitle: 'Bottle sizes',
    builderHint: 'Prices are per volume. Customers pick one flavor before adding to cart.',
    defaultRows: [
      VariantPreset(name: '345 ml', subtitle: 'Serves 1'),
      VariantPreset(name: '500 ml', subtitle: 'Serves 1'),
      VariantPreset(name: '1.5 Litre', subtitle: 'Serves 3-4'),
    ],
    quickAdd: [
      VariantPreset(name: '250 ml Can', subtitle: 'Serves 1'),
      VariantPreset(name: '1 Litre', subtitle: 'Serves 2-3'),
      VariantPreset(name: '2.25 Litre', subtitle: 'Serves 4-5'),
    ],
    groups: [
      OptionGroupTemplate(
        id: 'flavor',
        title: 'Choose Flavor',
        required: true,
        merchantHint: 'Select the flavors or brands sold as this drink.',
        choices: _drinkFlavors,
      ),
      OptionGroupTemplate(
        id: 'prep',
        title: 'Serve',
        merchantHint: 'Optional serving style. Customers can skip this.',
        choices: _drinkPrep,
      ),
    ],
  ),
  VariantProfileId.pieces: CategoryVariantProfile(
    id: VariantProfileId.pieces,
    sectionTitle: 'Select Portion',
    unitLabel: 'Pcs',
    builderTitle: 'Piece portions',
    builderHint: 'Use piece counts such as 6 Pcs and 12 Pcs.',
    defaultRows: [
      VariantPreset(name: '6 Pcs', subtitle: 'Regular'),
      VariantPreset(name: '12 Pcs', subtitle: 'Large'),
    ],
    quickAdd: [
      VariantPreset(name: '4 Pcs', subtitle: 'Regular'),
      VariantPreset(name: '8 Pcs', subtitle: 'Regular'),
      VariantPreset(name: '18 Pcs', subtitle: 'Large'),
      VariantPreset(name: '24 Pcs', subtitle: 'Family'),
    ],
    groups: [
      OptionGroupTemplate(
        id: 'dip',
        title: 'Choose Dip',
        required: true,
        merchantHint: 'Tick included dips, or set an extra price when the dip is charged.',
        choices: _pieceDips,
      ),
    ],
  ),
  VariantProfileId.desi: CategoryVariantProfile(
    id: VariantProfileId.desi,
    sectionTitle: 'Select Portion',
    unitLabel: 'Portion / Weight',
    builderTitle: 'Portions',
    builderHint: 'Half and Full, or a weight such as 500g and 1kg.',
    defaultRows: [
      VariantPreset(name: 'Half', subtitle: 'Serves 1-2'),
      VariantPreset(name: 'Full', subtitle: 'Serves 3-4'),
    ],
    quickAdd: [
      VariantPreset(name: '500g', subtitle: 'Serves 1-2'),
      VariantPreset(name: '1kg', subtitle: 'Serves 3-4'),
    ],
    groups: [],
  ),
  VariantProfileId.pizza: CategoryVariantProfile(
    id: VariantProfileId.pizza,
    sectionTitle: 'Select Size & Crust',
    unitLabel: 'Size',
    builderTitle: 'Pizza sizes',
    builderHint:
        'Set a price for each diameter. Crust is chosen by the customer.',
    defaultRows: [
      VariantPreset(name: 'Small 7"', subtitle: 'Serves 1'),
      VariantPreset(name: 'Medium 10"', subtitle: 'Serves 2'),
      VariantPreset(name: 'Large 13"', subtitle: 'Serves 3-4'),
    ],
    quickAdd: [VariantPreset(name: 'XL 16"', subtitle: 'Serves 4-5')],
    groups: [
      OptionGroupTemplate(
        id: 'crust',
        title: 'Choose Crust',
        required: true,
        merchantHint:
            'Tick the crusts you sell. Stuffed can carry an extra price.',
        choices: _pizzaCrusts,
      ),
    ],
  ),
  VariantProfileId.combo: CategoryVariantProfile(
    id: VariantProfileId.combo,
    sectionTitle: 'Customize Your Meal',
    unitLabel: 'Meal',
    builderTitle: 'Meal options',
    builderHint: 'Offer the item alone, or as a meal with fries and a drink.',
    defaultRows: [
      VariantPreset(name: 'Item Only', subtitle: 'Base item'),
      VariantPreset(name: 'Make it a Meal', subtitle: 'Fries & Drink'),
    ],
    quickAdd: [],
    groups: [
      OptionGroupTemplate(
        id: 'addon',
        title: 'Add-ons',
        multi: true,
        merchantHint: 'Optional extras. Set the extra merchant price.',
        choices: [
          OptionChoiceTemplate(
            id: 'extra_cheese',
            label: 'Extra Cheese',
            included: false,
          ),
          OptionChoiceTemplate(
            id: 'extra_patty',
            label: 'Extra Patty',
            included: false,
          ),
        ],
      ),
    ],
  ),
  VariantProfileId.portions: CategoryVariantProfile(
    id: VariantProfileId.portions,
    sectionTitle: 'Select Portion',
    unitLabel: 'Portion',
    builderTitle: 'Portions',
    builderHint: 'Use portion sizes that match this item.',
    defaultRows: [
      VariantPreset(name: 'Regular', subtitle: 'Serves 1'),
      VariantPreset(name: 'Large', subtitle: 'Serves 2'),
    ],
    quickAdd: [VariantPreset(name: 'Family', subtitle: 'Serves 3-4')],
    groups: [],
  ),
};

const _pieceWords = [
  'wing',
  'nugget',
  'momo',
  'dumpling',
  'tender',
  'kebab',
  'kabab',
  'strip',
  'piece',
  'pcs',
];

const _desiWords = [
  'karahi',
  'handi',
  'biryani',
  'pulao',
  'pilaf',
  'haleem',
  'nihari',
  'qorma',
  'korma',
];

const _drinkWords = [
  'drink',
  'cola',
  'pepsi',
  'sprite',
  'juice',
  'water',
  'beverage',
  'soda',
  'malt',
];

const _pizzaWords = ['pizza'];

const _comboWords = [
  'burger',
  'wrap',
  'sandwich',
  'shawarma',
  'roll',
  'paratha',
];

bool _containsAny(String haystack, List<String> words) {
  for (final word in words) {
    if (haystack.contains(word)) return true;
  }
  return false;
}

CategoryVariantProfile resolveCategoryVariantProfile({
  required String categoryId,
  String title = '',
}) {
  final category = categoryId.trim().toUpperCase();
  final text = title.trim().toLowerCase();

  if (_containsAny(text, _drinkWords) || category == 'DRINKS') {
    return categoryVariantConfig[VariantProfileId.beverages]!;
  }
  if (_containsAny(text, _pizzaWords) || category == 'PIZZA') {
    return categoryVariantConfig[VariantProfileId.pizza]!;
  }
  if (_containsAny(text, _desiWords)) {
    return categoryVariantConfig[VariantProfileId.desi]!;
  }
  if (_containsAny(text, _pieceWords)) {
    return categoryVariantConfig[VariantProfileId.pieces]!;
  }
  if (_containsAny(text, _comboWords) ||
      category == 'BURGERS' ||
      category == 'ROLLS' ||
      category == 'SHAWARMA') {
    return categoryVariantConfig[VariantProfileId.combo]!;
  }
  if (category == 'CHICKEN') {
    return categoryVariantConfig[VariantProfileId.pieces]!;
  }
  if (category == 'FRIES') {
    return categoryVariantConfig[VariantProfileId.portions]!;
  }
  return categoryVariantConfig[VariantProfileId.portions]!;
}

String formatVariantUnit(String raw, CategoryVariantProfile profile) {
  final value = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (value.isEmpty) return value;
  final lower = value.toLowerCase();
  switch (profile.id) {
    case VariantProfileId.pieces:
      if (lower.contains('pc')) return value;
      final count = RegExp(r'^(\d+)').firstMatch(value)?.group(1);
      if (count != null && value == count) return '$count Pcs';
      return value;
    case VariantProfileId.beverages:
      if (lower.contains('ml') ||
          lower.contains('litre') ||
          lower.contains('liter') ||
          lower.contains('can')) {
        return value;
      }
      final amount = num.tryParse(value);
      if (amount == null) return value;
      if (amount >= 100) return '${amount.round()} ml';
      final label = amount == amount.roundToDouble()
          ? '${amount.round()}'
          : '$amount';
      return '$label Litre';
    case VariantProfileId.desi:
      if (lower.endsWith('g') || lower.endsWith('kg')) return value;
      final grams = RegExp(r'^(\d+)$').firstMatch(value)?.group(1);
      if (grams != null) {
        final amount = int.parse(grams);
        if (amount >= 100) {
          return amount >= 1000 && amount % 1000 == 0
              ? '${amount ~/ 1000}kg'
              : '${amount}g';
        }
      }
      return value;
    case VariantProfileId.pizza:
    case VariantProfileId.combo:
    case VariantProfileId.portions:
      return value;
  }
}

int? smallestPieceCount(Iterable<String> names) {
  int? smallest;
  for (final name in names) {
    final match = RegExp(r'(\d+)\s*pcs', caseSensitive: false).firstMatch(name);
    if (match == null) continue;
    final count = int.tryParse(match.group(1) ?? '');
    if (count == null) continue;
    if (smallest == null || count < smallest) smallest = count;
  }
  return smallest;
}

String customerPortionLabel({
  required String storedLabel,
  required bool half,
  required CategoryVariantProfile profile,
}) {
  final label = storedLabel.trim();
  final generic =
      label.isEmpty || label.toLowerCase() == (half ? 'half' : 'full');
  if (!generic || profile.id == VariantProfileId.desi) {
    return label.isEmpty ? (half ? 'Half' : 'Full') : label;
  }
  switch (profile.id) {
    case VariantProfileId.pieces:
      return half ? '6 Pcs' : '12 Pcs';
    case VariantProfileId.beverages:
      return half ? 'Regular' : '1.5 Litre';
    case VariantProfileId.pizza:
      return half ? 'Medium 10"' : 'Large 13"';
    case VariantProfileId.combo:
      return half ? 'Item Only' : 'Make it a Meal';
    case VariantProfileId.portions:
    case VariantProfileId.desi:
      return half ? 'Regular' : 'Large';
  }
}

bool looksLikeLargePlatterImage(String? imageUrl) {
  final value = (imageUrl ?? '').toLowerCase();
  if (value.isEmpty) return false;
  return value.contains('platter') ||
      value.contains('family') ||
      value.contains('bucket') ||
      value.contains('party');
}
