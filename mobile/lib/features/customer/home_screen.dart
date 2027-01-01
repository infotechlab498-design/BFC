import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/bfc_common_components.dart';
import '../../core/widgets/food_image.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  CategoryId? _quickFilter;

  void _quickAdd(Product product) {
    if (product.hasMultipleCustomerOptions) {
      context.push('/product/${product.id}');
    } else {
      ref.read(appControllerProvider.notifier).addProductToCart(product);
    }
  }

  Future<void> _pickLocation() async {
    await ref.read(appControllerProvider.notifier).confirmGps();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.fromContext(context);
    final foodProducts = state.products
        .where((item) => item.isAvailable && item.categoryId != CategoryId.drinks)
        .toList();
    final drinkProducts = state.products
        .where((item) => item.isAvailable && item.categoryId == CategoryId.drinks)
        .toList();
    final visibleOffers = [
      for (final offer in state.offers)
        if (offer.isVisibleFor(state.products)) offer,
    ];
    final visibleDeals = [
      for (final deal in state.promotions)
        if (deal.isVisibleFor(state.products)) deal,
    ];
    final popular = foodProducts
        .where((item) => item.isPopular)
        .take(4)
        .toList();
    final bestSellers = foodProducts
        .where((item) => item.isBestSeller)
        .take(4)
        .toList();
    final recommended = foodProducts
        .where((item) => item.isRecommended)
        .toList();
    final filteredOther = _quickFilter == null
        ? foodProducts
        : foodProducts
              .where((item) => item.categoryId == _quickFilter)
              .toList();
    final foodFilterCategories = CategoryId.values.where(
      (item) => item != CategoryId.drinks,
    );

    return ColoredBox(
      color: BfcColors.background,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Material(
              color: BfcColors.white,
              child: SizedBox(
                height: resp.isShort ? 48 : 50,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: resp.horizontalPadding,
                    right: 2,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: BfcColors.red,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'BFC',
                                style: TextStyle(
                                  fontFamily: 'BarlowCondensed',
                                  fontWeight: FontWeight.w700,
                                  fontStyle: FontStyle.italic,
                                  fontSize: 17,
                                  height: 1,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: _pickLocation,
                        customBorder: const CircleBorder(),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Stack(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFFFECEE),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.location_on,
                                    color: BfcColors.red,
                                    size: 19,
                                  ),
                                ),
                                Positioned(
                                  right: 6,
                                  top: 6,
                                  child: Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                      color: BfcColors.success,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => context.push('/notifications'),
                        icon: Badge(
                          isLabelVisible: state.unreadNotifications > 0,
                          backgroundColor: BfcColors.red,
                          label: Text('${state.unreadNotifications}'),
                          child: const Icon(Icons.notifications, size: 21),
                        ),
                      ),
                      BfcCartIconButton(
                        cartCount: state.cartCount,
                        onClick: () => context.push('/cart'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickySearchDelegate(
              padding: resp.horizontalPadding,
              onTap: () => context.push('/listing'),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: resp.horizontalPadding,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.local_fire_department,
                          color: BfcColors.red,
                          size: 18,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Special Offers',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        InkWell(
                          onTap: () => context.go('/offers'),
                          child: Text(
                            'See All >',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: BfcColors.red,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (visibleDeals.isNotEmpty)
                    _DealsCarousel(
                      deals: visibleDeals,
                      padding: resp.horizontalPadding,
                    )
                  else
                    _OffersCarousel(
                      key: ValueKey(
                        visibleOffers.take(3).map((offer) => offer.id).join(','),
                      ),
                      offers: visibleOffers.take(3).toList(),
                      padding: resp.horizontalPadding,
                      tablet: resp.isTabletOrLarger,
                    ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: resp.horizontalPadding,
                vertical: 6,
              ),
              child: Row(
                children: [
                  if (!state.isLive)
                    const Flexible(child: BfcDemoTag()),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'No login needed to browse',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: BfcColors.mutedText),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: resp.horizontalPadding,
                  ),
                  child: BfcSectionHeader(
                    title: 'Categories',
                    actionLabel: 'See All',
                    onAction: () => context.go('/categories'),
                  ),
                ),
                SizedBox(
                  height: 82,
                  child: ListView.separated(
                    padding: EdgeInsets.symmetric(
                      horizontal: resp.horizontalPadding,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: state.categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final category = state.categories[index];
                      return InkWell(
                        onTap: () => context.push(
                          '/listing?category=${category.id.wire}',
                        ),
                        child: SizedBox(
                          width: 64,
                          child: Column(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: BfcColors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: BfcColors.border),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: FoodImage(
                                  visualKind: category.visualKind,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                category.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: resp.horizontalPadding),
              child: BfcSectionHeader(
                title: 'Popular Products',
                actionLabel: 'See All',
                onAction: () => context.push('/listing'),
              ),
            ),
          ),
          ..._gridSlivers(popular, resp),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                resp.horizontalPadding,
                4,
                resp.horizontalPadding,
                0,
              ),
              child: BfcSectionHeader(
                title: 'Best Sellers',
                actionLabel: 'See All',
                onAction: () => context.push('/listing'),
              ),
            ),
          ),
          ..._gridSlivers(bestSellers, resp),
          SliverToBoxAdapter(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: resp.horizontalPadding,
                  ),
                  child: BfcSectionHeader(
                    title: 'Recommended for You',
                    actionLabel: 'See All',
                    onAction: () => context.push('/listing'),
                  ),
                ),
                SizedBox(
                  height: resp.recommendedStripHeight,
                  child: ListView.separated(
                    padding: EdgeInsets.symmetric(
                      horizontal: resp.horizontalPadding,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: recommended.length,
                    separatorBuilder: (_, _) =>
                        SizedBox(width: resp.gridSpacing),
                    itemBuilder: (context, index) {
                      final product = recommended[index];
                      return SizedBox(
                        width: resp.isCompactWidth ? 144 : 156,
                        child: BfcProductCard(
                          product: product,
                          onOpenDetail: () =>
                              context.push('/product/${product.id}'),
                          onQuickAdd: () => _quickAdd(product),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickyFilterDelegate(
              padding: resp.horizontalPadding,
              foodCount: foodProducts.length,
              selected: _quickFilter,
              categories: foodFilterCategories.toList(),
              onSelect: (value) => setState(() => _quickFilter = value),
              onFilter: () => context.push('/listing'),
            ),
          ),
          ..._gridSlivers(filteredOther, resp),
          if (drinkProducts.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: resp.horizontalPadding,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.local_bar,
                          color: BfcColors.red,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Drinks & Beverages',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        InkWell(
                          onTap: () => context.push('/listing?category=DRINKS'),
                          child: Text(
                            'See All >',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: BfcColors.red,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: resp.isShort ? 200 : 260,
                    child: ListView.separated(
                      padding: EdgeInsets.symmetric(
                        horizontal: resp.horizontalPadding,
                      ),
                      scrollDirection: Axis.horizontal,
                      itemCount: drinkProducts.length,
                      separatorBuilder: (_, _) =>
                          SizedBox(width: resp.gridSpacing),
                      itemBuilder: (context, index) {
                        final drink = drinkProducts[index];
                        return SizedBox(
                          width: resp.isCompactWidth ? 136 : 148,
                          child: BfcProductCard(
                            product: drink,
                            onOpenDetail: () =>
                                context.push('/product/${drink.id}'),
                            onQuickAdd: () => _quickAdd(drink),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _gridSlivers(List<Product> products, BfcResponsive resp) {
    final rows = <List<Product>>[];
    for (var i = 0; i < products.length; i += resp.productGridColumns) {
      rows.add(
        products.sublist(
          i,
          i + resp.productGridColumns > products.length
              ? products.length
              : i + resp.productGridColumns,
        ),
      );
    }
    return [
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, rowIndex) {
          final row = rows[rowIndex];
          return Padding(
            padding: EdgeInsets.fromLTRB(
              resp.horizontalPadding,
              0,
              resp.horizontalPadding,
              resp.gridSpacing,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < resp.productGridColumns; i++) ...[
                  if (i > 0) SizedBox(width: resp.gridSpacing),
                  Expanded(
                    child: i < row.length
                        ? BfcProductCard(
                            product: row[i],
                            onOpenDetail: () =>
                                context.push('/product/${row[i].id}'),
                            onQuickAdd: () => _quickAdd(row[i]),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ];
  }
}

class _StickySearchDelegate extends SliverPersistentHeaderDelegate {
  _StickySearchDelegate({required this.padding, required this.onTap});

  final double padding;
  final VoidCallback onTap;

  @override
  double get minExtent => 52;
  @override
  double get maxExtent => 52;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      color: BfcColors.white,
      elevation: 1,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 4),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: BfcColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: BfcColors.border),
            ),
            child: const Row(
              children: [
                Icon(Icons.search, size: 18, color: BfcColors.mutedText),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Search pizza, zinger, rolls, fries...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: BfcColors.mutedText, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StickySearchDelegate oldDelegate) {
    return oldDelegate.padding != padding;
  }
}

class _StickyFilterDelegate extends SliverPersistentHeaderDelegate {
  _StickyFilterDelegate({
    required this.padding,
    required this.foodCount,
    required this.selected,
    required this.categories,
    required this.onSelect,
    required this.onFilter,
  });

  final double padding;
  final int foodCount;
  final CategoryId? selected;
  final List<CategoryId> categories;
  final ValueChanged<CategoryId?> onSelect;
  final VoidCallback onFilter;

  @override
  double get minExtent => 78;
  @override
  double get maxExtent => 78;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: BfcColors.background,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: padding),
            child: BfcSectionHeader(
              title: 'Other Food Items',
              actionLabel: 'Filter',
              onAction: onFilter,
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: padding),
              scrollDirection: Axis.horizontal,
              children: [
                BfcCompactCategoryChip(
                  label: 'All ($foodCount)',
                  selected: selected == null,
                  onClick: () => onSelect(null),
                ),
                const SizedBox(width: 6),
                for (final cat in categories) ...[
                  BfcCompactCategoryChip(
                    label: cat.title,
                    selected: selected == cat,
                    onClick: () => onSelect(cat),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StickyFilterDelegate oldDelegate) {
    return oldDelegate.selected != selected ||
        oldDelegate.foodCount != foodCount;
  }
}

class _OffersCarousel extends StatefulWidget {
  const _OffersCarousel({
    super.key,
    required this.offers,
    required this.padding,
    required this.tablet,
  });

  final List<SpecialOffer> offers;
  final double padding;
  final bool tablet;

  @override
  State<_OffersCarousel> createState() => _OffersCarouselState();
}

class _OffersCarouselState extends State<_OffersCarousel> {
  late final PageController _controller = PageController(
    viewportFraction: 0.92,
  );
  Timer? _timer;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 4500), (_) {
      if (!mounted || widget.offers.length < 2) return;
      final next = (_page + 1) % widget.offers.length;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 460),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.offers.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        SizedBox(
          height: widget.tablet ? 180 : 168,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.offers.length,
            onPageChanged: (value) => setState(() => _page = value),
            itemBuilder: (context, index) {
              final offer = widget.offers[index];
              return KeyedSubtree(
                key: ValueKey(offer.id),
                child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: InkWell(
                  onTap: () => context.push('/offer/${offer.id}'),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FoodImage(visualKind: offer.bannerKind),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Color(0xEB7E0D18),
                                Color(0xC7991522),
                                Color(0x381A1A1A),
                                Colors.transparent,
                              ],
                              stops: [0, 0.48, 0.76, 1],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final preferred =
                                    MediaQuery.sizeOf(context).width * 0.62;
                                final width = preferred > constraints.maxWidth
                                    ? constraints.maxWidth
                                    : preferred;
                                return FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: SizedBox(
                              width: width,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Wrap(
                                    spacing: 5,
                                    children: [
                                      BfcDiscountBadge(
                                        text: offer.discountPercent > 0
                                            ? '${offer.discountPercent}% OFF'
                                            : offer.highlightBadge,
                                        containerColor: BfcColors.gold,
                                        contentColor: BfcColors.charcoal,
                                      ),
                                      if (offer.savingsPkr > 0)
                                        BfcDiscountBadge(
                                          text:
                                              'Save ${formatPkr(offer.savingsPkr)}',
                                          containerColor: BfcColors.success,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    offer.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        formatPkr(offer.discountedPricePkr),
                                        style: const TextStyle(
                                          color: BfcColors.gold,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        formatPkr(offer.originalPricePkr),
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          decoration:
                                              TextDecoration.lineThrough,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    offer.expiryLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Order Now',
                                          style: TextStyle(
                                            color: BfcColors.red,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 10,
                                          ),
                                        ),
                                        Icon(
                                          Icons.arrow_forward,
                                          size: 12,
                                          color: BfcColors.red,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.offers.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                height: 6,
                width: _page == i ? 18 : 6,
                decoration: BoxDecoration(
                  color: _page == i ? BfcColors.red : BfcColors.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DealsCarousel extends StatelessWidget {
  const _DealsCarousel({required this.deals, required this.padding});

  final List<LocationPromotionDeal> deals;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final resp = BfcResponsive.fromContext(context);
    return SizedBox(
      height: resp.dealStripHeight,
      child: PageView.builder(
        controller: PageController(viewportFraction: 0.92),
        itemCount: deals.length,
        itemBuilder: (context, index) {
          final deal = deals[index];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: InkWell(
              onTap: () => context.push('/deal/${deal.dealId}'),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FoodImage(
                      visualKind: 'HERO_BANNER',
                      imageUrl: deal.coverImageUrl,
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xDD1A1A1A),
                            Color(0x661A1A1A),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: BfcColors.red,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              deal.badgeLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            deal.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${formatPkr(deal.customerDealPricePkr)} • ${deal.merchantDisplayLabel}',
                            style: const TextStyle(
                              color: Color(0xFFF3F4F6),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
