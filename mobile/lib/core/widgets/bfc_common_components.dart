import 'package:flutter/material.dart';

import '../../domain/catalog/category_variant_config.dart';
import '../../domain/models/bfc_models.dart';
import '../theme/bfc_colors.dart';
import '../utils/formatters.dart';
import 'food_image.dart';

class BfcTopAppBar extends StatelessWidget {
  const BfcTopAppBar({
    super.key,
    required this.title,
    required this.onBack,
    this.trailing,
  });

  final String title;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: BfcColors.white,
      elevation: 1,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 50,
          child: Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back, size: 22),
              ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class BfcCartIconButton extends StatelessWidget {
  const BfcCartIconButton({
    super.key,
    required this.cartCount,
    required this.onClick,
    this.tint = BfcColors.charcoal,
  });

  final int cartCount;
  final VoidCallback onClick;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onClick,
      tooltip: 'View Cart, $cartCount items',
      icon: Badge(
        isLabelVisible: cartCount > 0,
        backgroundColor: BfcColors.red,
        label: Text(cartCount > 99 ? '99+' : '$cartCount'),
        child: Icon(Icons.shopping_cart, color: tint),
      ),
    );
  }
}

class BfcPrimaryButton extends StatelessWidget {
  const BfcPrimaryButton({
    super.key,
    required this.text,
    required this.onClick,
    this.enabled = true,
    this.showArrow = false,
  });

  final String text;
  final VoidCallback onClick;
  final bool enabled;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: FilledButton(
        onPressed: enabled ? onClick : null,
        style: FilledButton.styleFrom(
          backgroundColor: BfcColors.red,
          disabledBackgroundColor: BfcColors.border,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: Colors.white),
              ),
            ),
            if (showArrow) ...[
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward, size: 18, color: Colors.white),
            ],
          ],
        ),
      ),
    );
  }
}

class BfcDiscountBadge extends StatelessWidget {
  const BfcDiscountBadge({
    super.key,
    required this.text,
    this.containerColor = BfcColors.orange,
    this.contentColor = BfcColors.white,
  });

  final String text;
  final Color containerColor;
  final Color contentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: contentColor, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class BfcDemoTag extends StatelessWidget {
  const BfcDemoTag({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: BfcColors.orangeSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: BfcColors.orange.withValues(alpha: 0.25)),
      ),
      child: Text(
        'DEMO MENU • ILLUSTRATIVE PKR',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: BfcColors.orange, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class BfcQuantityStepper extends StatelessWidget {
  const BfcQuantityStepper({
    super.key,
    required this.quantity,
    required this.onDecrement,
    required this.onIncrement,
    this.compact = false,
  });

  final int quantity;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 34.0 : 40.0;
    return Container(
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: BfcColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onDecrement,
            child: SizedBox(
              width: size,
              height: size,
              child: const Icon(Icons.remove, size: 18),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
            child: Text(
              '$quantity',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          InkWell(
            onTap: onIncrement,
            child: SizedBox(
              width: size,
              height: size,
              child: const Icon(Icons.add, size: 18, color: BfcColors.red),
            ),
          ),
        ],
      ),
    );
  }
}

class BfcSectionHeader extends StatelessWidget {
  const BfcSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (actionLabel != null && onAction != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                '$actionLabel >',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: BfcColors.red,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class BfcCompactCategoryChip extends StatelessWidget {
  const BfcCompactCategoryChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onClick,
  });

  final String label;
  final bool selected;
  final VoidCallback onClick;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onClick,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? BfcColors.red : BfcColors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? BfcColors.red : BfcColors.border,
          ),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected ? BfcColors.white : BfcColors.charcoal,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

String _legacyPortionSummary(Product product) {
  final profile = resolveCategoryVariantProfile(
    categoryId: product.categoryId.wire,
    title: product.name,
  );
  return [
    if (product.activeHalfPricePkr != null)
      customerPortionLabel(
        storedLabel: product.halfLabel,
        half: true,
        profile: profile,
      ),
    if (product.activeFullPricePkr != null)
      customerPortionLabel(
        storedLabel: product.fullLabel,
        half: false,
        profile: profile,
      ),
  ].join(' / ').ifEmpty(profile.sectionTitle);
}

class BfcProductCard extends StatefulWidget {
  const BfcProductCard({
    super.key,
    required this.product,
    required this.onOpenDetail,
    required this.onQuickAdd,
  });

  final Product product;
  final VoidCallback onOpenDetail;
  final VoidCallback onQuickAdd;

  @override
  State<BfcProductCard> createState() => _BfcProductCardState();
}

class _BfcProductCardState extends State<BfcProductCard> {
  bool _recentlyAdded = false;

  Future<void> _handleAdd() async {
    if (!widget.product.hasMultipleCustomerOptions) {
      setState(() => _recentlyAdded = true);
      Future<void>.delayed(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _recentlyAdded = false);
      });
    }
    widget.onQuickAdd();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final discount = product.discountPercent;
    final subtitle = product.hasActiveVariants
        ? '${product.activeVariants.length} options • ${product.prepMinutes}'
        : product.supportsHalfAndFull
        ? '${_legacyPortionSummary(product)} • ${product.prepMinutes}'
        : product.prepMinutes;

    return Material(
      color: BfcColors.white,
      elevation: 1,
      shadowColor: Colors.black12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: BfcColors.border.withValues(alpha: 0.72)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpenDetail,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FoodImage(
                    visualKind: product.visualKind,
                    imageUrl: product.primaryImageUrl,
                  ),
                  if (discount != null && discount > 0)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: BfcDiscountBadge(
                        text: '-$discount%',
                        containerColor: BfcColors.red,
                      ),
                    )
                  else if (product.badgeLabel != null)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: BfcDiscountBadge(
                        text: product.badgeLabel!,
                        containerColor: BfcColors.charcoal.withValues(
                          alpha: 0.88,
                        ),
                      ),
                    ),
                  Positioned(
                    right: 7,
                    bottom: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: BfcColors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.star,
                            size: 12,
                            color: BfcColors.gold,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '${product.rating}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 4, 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: BfcColors.mutedText),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.hasMultipleCustomerOptions
                                  ? 'From ${formatPkr(product.startingPricePkr)}'
                                  : formatPkr(product.startingPricePkr),
                              maxLines: 1,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            if (product.originalPricePkr != null)
                              Text(
                                formatPkr(product.originalPricePkr!),
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: BfcColors.mutedText,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                              ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: _handleAdd,
                        customBorder: const CircleBorder(),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: _recentlyAdded
                                ? BfcColors.success
                                : BfcColors.red,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _recentlyAdded ? Icons.check : Icons.add,
                            size: 16,
                            color: BfcColors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class BfcOfferPromoCard extends StatelessWidget {
  const BfcOfferPromoCard({
    super.key,
    required this.offer,
    required this.onOrderClick,
  });

  final SpecialOffer offer;
  final VoidCallback onOrderClick;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: BfcColors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: BfcColors.border.withValues(alpha: 0.85)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOrderClick,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                flex: 135,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      children: [
                        BfcDiscountBadge(
                          text: offer.discountPercent > 0
                              ? '${offer.discountPercent}% OFF'
                              : offer.highlightBadge,
                          containerColor: BfcColors.red,
                        ),
                        BfcDiscountBadge(
                          text: 'Save ${formatPkr(offer.savingsPkr)}',
                          containerColor: BfcColors.successSoft,
                          contentColor: BfcColors.success,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      offer.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      offer.expiryLabel,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: BfcColors.orange,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          formatPkr(offer.discountedPricePkr),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: BfcColors.red,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        Text(
                          formatPkr(offer.originalPricePkr),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: BfcColors.mutedText,
                                decoration: TextDecoration.lineThrough,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: BfcColors.red,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Order Now',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward,
                            size: 14,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 102,
                  height: 102,
                  child: FoodImage(visualKind: offer.visualKind),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum BfcBottomTab { home, categories, offers, orders, profile }

class BfcBottomNavBar extends StatelessWidget {
  const BfcBottomNavBar({
    super.key,
    required this.selectedTab,
    required this.activeOrdersCount,
    required this.onSelectTab,
  });

  final BfcBottomTab selectedTab;
  final int activeOrdersCount;
  final ValueChanged<BfcBottomTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: BfcColors.white,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (final tab in BfcBottomTab.values)
                Expanded(
                  child: InkWell(
                    onTap: () => onSelectTab(tab),
                    child: _NavItem(
                      tab: tab,
                      selected: tab == selectedTab,
                      activeOrdersCount: activeOrdersCount,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.activeOrdersCount,
  });

  final BfcBottomTab tab;
  final bool selected;
  final int activeOrdersCount;

  String get _label => switch (tab) {
    BfcBottomTab.home => 'Home',
    BfcBottomTab.categories => 'Categories',
    BfcBottomTab.offers => 'Offers',
    BfcBottomTab.orders => 'Orders',
    BfcBottomTab.profile => 'Profile',
  };

  IconData get _icon => switch (tab) {
    BfcBottomTab.home => selected ? Icons.home : Icons.home_outlined,
    BfcBottomTab.categories =>
      selected ? Icons.grid_view : Icons.grid_view_outlined,
    BfcBottomTab.offers =>
      selected ? Icons.local_offer : Icons.local_offer_outlined,
    BfcBottomTab.orders =>
      selected ? Icons.receipt_long : Icons.receipt_long_outlined,
    BfcBottomTab.profile => selected ? Icons.person : Icons.person_outline,
  };

  @override
  Widget build(BuildContext context) {
    final color = selected ? BfcColors.red : BfcColors.mutedText;
    Widget icon = Icon(_icon, size: 20, color: color);
    if (tab == BfcBottomTab.orders && activeOrdersCount > 0) {
      icon = Badge(
        backgroundColor: BfcColors.red,
        label: Text('$activeOrdersCount'),
        child: icon,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? BfcColors.redSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: icon,
        ),
        Text(
          _label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
