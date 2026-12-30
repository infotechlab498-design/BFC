import 'package:bfc/domain/catalog/category_variant_config.dart';
import 'package:bfc/domain/catalog/product_option_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cold drinks use bottle sizes and a required flavor', () {
    final profile = resolveCategoryVariantProfile(
      categoryId: 'DRINKS',
      title: 'Soft Drink',
    );
    expect(profile.sectionTitle, 'Select Bottle Size');
    expect(profile.defaultRows.map((row) => row.name), [
      '345 ml',
      '500 ml',
      '1.5 Litre',
    ]);
    expect(profile.groups.first.title, 'Choose Flavor');
    expect(profile.groups.first.required, isTrue);
  });

  test('wings use piece counts instead of half and full', () {
    final profile = resolveCategoryVariantProfile(
      categoryId: 'CHICKEN',
      title: 'Chicken Wings',
    );
    expect(profile.sectionTitle, 'Select Portion');
    expect(profile.defaultRows.first.name, '6 Pcs');
    expect(profile.defaultRows.any((row) => row.name == 'Half'), isFalse);
    expect(formatVariantUnit('12', profile), '12 Pcs');
  });

  test('karahi, pizza, and burgers resolve their own units', () {
    expect(
      resolveCategoryVariantProfile(
        categoryId: 'CHICKEN',
        title: 'Chicken Karahi',
      ).defaultRows.map((row) => row.name),
      ['Half', 'Full'],
    );
    expect(
      resolveCategoryVariantProfile(categoryId: 'PIZZA').sectionTitle,
      'Select Size & Crust',
    );
    expect(
      resolveCategoryVariantProfile(categoryId: 'BURGERS').sectionTitle,
      'Customize Your Meal',
    );
  });

  test('legacy half and full labels stay category-aware', () {
    final drinks = resolveCategoryVariantProfile(
      categoryId: 'DRINKS',
      title: 'Mirinda Orange',
    );
    expect(
      customerPortionLabel(storedLabel: 'Half', half: true, profile: drinks),
      'Regular',
    );
    expect(
      customerPortionLabel(storedLabel: '1.5L', half: false, profile: drinks),
      '1.5L',
    );
    final wings = resolveCategoryVariantProfile(
      categoryId: 'CHICKEN',
      title: 'Fried Chicken Wings',
    );
    expect(
      customerPortionLabel(storedLabel: 'Full', half: false, profile: wings),
      '12 Pcs',
    );
    final karahi = resolveCategoryVariantProfile(
      categoryId: 'CHICKEN',
      title: 'Chicken Karahi',
    );
    expect(
      customerPortionLabel(storedLabel: 'Full', half: false, profile: karahi),
      'Full',
    );
  });

  test('required flavor blocks checkout and extras change the total', () {
    const config = ProductOptionConfig(
      groups: [
        ProductOptionGroup(
          id: 'flavor',
          title: 'Choose Flavor',
          required: true,
          choices: [ProductOptionChoice(id: 'pepsi', label: 'Pepsi')],
        ),
        ProductOptionGroup(
          id: 'addon',
          title: 'Add-ons',
          multi: true,
          choices: [
            ProductOptionChoice(
              id: 'cheese',
              label: 'Extra Cheese',
              pricePkr: 80,
            ),
          ],
        ),
      ],
    );
    const empty = SelectedProductOptions();
    expect(empty.satisfies(config), isFalse);
    final selected = empty
        .toggle(config.groups.first, 'pepsi')
        .toggle(config.groups.last, 'cheese');
    expect(selected.satisfies(config), isTrue);
    expect(
      productDetailsTotalPkr(
        unitPricePkr: 200,
        quantity: 2,
        extraPricePkr: selected.extraPricePkr(config),
      ),
      560,
    );
  });
}
