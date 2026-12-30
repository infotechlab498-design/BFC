String formatPkr(num amount) {
  final negative = amount < 0;
  final digits = amount.abs().round().toString();
  final buffer = StringBuffer();
  var count = 0;
  for (var i = digits.length - 1; i >= 0; i--) {
    if (count > 0 && count % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
    count++;
  }
  final grouped = buffer.toString().split('').reversed.join();
  return negative ? '-Rs. $grouped' : 'Rs. $grouped';
}

String visualAssetPath(String visualKind) {
  const map = <String, String>{
    'PIZZA_M24': 'assets/images/img_pizza_m24_special.jpg',
    'PIZZA_TIKKA': 'assets/images/img_pizza_tikka.jpg',
    'PIZZA_FAJITA': 'assets/images/img_pizza_fajita.jpg',
    'PIZZA_SPICY': 'assets/images/img_pizza_hot_spicy.jpg',
    'PIZZA_MALAI': 'assets/images/img_pizza_malai_boti.jpg',
    'PIZZA_SUPREME': 'assets/images/img_pizza_supreme_euro.jpg',
    'PIZZA_CHEESE': 'assets/images/img_pizza_cheese_lover.jpg',
    'PIZZA_VEGGIE': 'assets/images/img_pizza_veggie_lover.jpg',
    'PIZZA_KABAB': 'assets/images/img_pizza_kabab_special.jpg',
    'PIZZA_PEPPERONI': 'assets/images/img_pizza_pepperoni.jpg',
    'PIZZA_HAWAIIAN': 'assets/images/img_pizza_hawaiian.jpg',
    'PIZZA_CROWN_CRUST': 'assets/images/img_pizza_crown_crust.jpg',
    'PIZZA_ROYAL_CRUST': 'assets/images/img_pizza_royal_crust.jpg',
    'PIZZA_STUFFED_CRUST': 'assets/images/img_pizza_stuffed_crust.jpg',
    'BURGER_ZINGER': 'assets/images/img_burger_zinger.jpg',
    'BURGER_ZINGER_CHEESE': 'assets/images/img_burger_zinger_cheese.jpg',
    'BURGER_PATTY': 'assets/images/img_burger_patty.jpg',
    'CALZONE': 'assets/images/img_calzone.jpg',
    'ROLL': 'assets/images/img_chicken_rolls.jpg',
    'SHAWARMA': 'assets/images/img_shawarma.jpg',
    'WINGS': 'assets/images/img_fried_wings.jpg',
    'NUGGETS': 'assets/images/img_chicken_nuggets.jpg',
    'FRIES_MEDIUM': 'assets/images/img_fries_medium.jpg',
    'FRIES_LARGE': 'assets/images/img_fries_large.jpg',
    'LOADED_FRIES': 'assets/images/img_loaded_fries.jpg',
    'PIZZA_SANDWICH': 'assets/images/img_pizza_sandwich.jpg',
    'DRINK_PEPSI': 'assets/images/img_drink_pepsi.jpg',
    'DRINK_7UP': 'assets/images/img_drink_7up.jpg',
    'DRINK_WATER': 'assets/images/img_drink_water.jpg',
    'DRINK_MIRINDA': 'assets/images/img_drink_mirinda.jpg',
    'DRINK_MINT_MARGARITA': 'assets/images/img_drink_mint_margarita.jpg',
    'DRINK': 'assets/images/img_drinks.jpg',
    'DEAL_COMBO': 'assets/images/img_deal_family_combo.jpg',
    'HERO_BANNER': 'assets/images/img_deal_hero_banner.jpg',
    'BOGO_BANNER': 'assets/images/img_banner_bogo_burgers.jpg',
    'MIDNIGHT_BANNER': 'assets/images/img_banner_midnight_combo.jpg',
  };
  return map[visualKind] ?? 'assets/images/img_pizza_tikka.jpg';
}
