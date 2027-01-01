import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/bfc_adaptive.dart';
import '../../core/widgets/bfc_common_components.dart';
import '../../core/widgets/food_image.dart';
import '../../domain/catalog/category_variant_config.dart';
import '../../domain/catalog/product_option_config.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import 'product_option_panel.dart';

class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.fromContext(context);
    final cols = resp.categoryGridColumns;
    final rows = <List<FoodCategory>>[];
    for (var i = 0; i < state.categories.length; i += cols) {
      rows.add(
        state.categories.sublist(
          i,
          i + cols > state.categories.length
              ? state.categories.length
              : i + cols,
        ),
      );
    }

    return ColoredBox(
      color: BfcColors.background,
      child: Column(
        children: [
          BfcTopAppBar(
            title: 'Categories',
            onBack: () => context.go('/home'),
            trailing: BfcCartIconButton(
              cartCount: state.cartCount,
              onClick: () => context.push('/cart'),
            ),
          ),
          Expanded(
            child: BfcPageConstraint(
              child: ListView(
                padding: EdgeInsets.all(resp.horizontalPadding),
                children: [
                  Text(
                    'What are you craving today?',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  SizedBox(height: resp.gridSpacing),
                  for (final row in rows) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < cols; i++) ...[
                          if (i > 0) SizedBox(width: resp.gridSpacing),
                          Expanded(
                            child: i < row.length
                                ? _CategoryTile(category: row[i])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: resp.gridSpacing),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category});

  final FoodCategory category;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: BfcColors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: BfcColors.border.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/listing?category=${category.id.wire}'),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: FoodImage(visualKind: category.visualKind),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                category.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                '${category.subtitle} • ${category.itemCount} items',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: BfcColors.mutedText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProductListingScreen extends ConsumerStatefulWidget {
  const ProductListingScreen({super.key, this.category, this.query = ''});

  final String? category;
  final String query;

  @override
  ConsumerState<ProductListingScreen> createState() =>
      _ProductListingScreenState();
}

class _ProductListingScreenState extends ConsumerState<ProductListingScreen> {
  late CategoryId? _selected = widget.category == null
      ? null
      : CategoryIdX.parse(widget.category);
  late final TextEditingController _query = TextEditingController(
    text: widget.query,
  );

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _quickAdd(Product product) {
    if (product.hasMultipleCustomerOptions) {
      context.push('/product/${product.id}');
    } else {
      ref.read(appControllerProvider.notifier).addProductToCart(product);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.fromContext(context);
    final q = _query.text.trim().toLowerCase();
    final products = state.products.where((product) {
      if (!product.isAvailable) return false;
      final catMatch = _selected == null || product.categoryId == _selected;
      final queryMatch =
          q.isEmpty ||
          product.name.toLowerCase().contains(q) ||
          product.description.toLowerCase().contains(q) ||
          product.categoryId.title.toLowerCase().contains(q);
      return catMatch && queryMatch;
    }).toList();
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

    return Scaffold(
      backgroundColor: BfcColors.background,
      body: Column(
        children: [
          BfcTopAppBar(
            title: _selected?.title ?? 'All Menu Items',
            onBack: () => context.pop(),
            trailing: BfcCartIconButton(
              cartCount: state.cartCount,
              onClick: () => context.push('/cart'),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              resp.horizontalPadding,
              6,
              resp.horizontalPadding,
              6,
            ),
            child: TextField(
              controller: _query,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search dishes, pizza, wings, fries...',
                prefixIcon: const Icon(
                  Icons.search,
                  color: BfcColors.mutedText,
                ),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _query.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
          ),
          SizedBox(
            height: 42,
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: resp.horizontalPadding),
              scrollDirection: Axis.horizontal,
              children: [
                BfcCompactCategoryChip(
                  label: 'All',
                  selected: _selected == null,
                  onClick: () => setState(() => _selected = null),
                ),
                const SizedBox(width: 6),
                for (final cat in CategoryId.values) ...[
                  BfcCompactCategoryChip(
                    label: cat.title,
                    selected: _selected == cat,
                    onClick: () => setState(() => _selected = cat),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          Expanded(
            child: BfcPageConstraint(
              child: products.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.search,
                            size: 48,
                            color: BfcColors.mutedText,
                          ),
                          SizedBox(height: 8),
                          Text('No dishes found'),
                          Text(
                            'Try a different keyword or select another category.',
                            style: TextStyle(color: BfcColors.mutedText),
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        resp.horizontalPadding,
                        4,
                        resp.horizontalPadding,
                        24,
                      ),
                      children: [
                        Text(
                          '${products.length} available items',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: BfcColors.mutedText),
                        ),
                        const SizedBox(height: 8),
                        for (final row in rows) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (
                                var i = 0;
                                i < resp.productGridColumns;
                                i++
                              ) ...[
                                if (i > 0) SizedBox(width: resp.gridSpacing),
                                Expanded(
                                  child: i < row.length
                                      ? BfcProductCard(
                                          product: row[i],
                                          onOpenDetail: () => context.push(
                                            '/product/${row[i].id}',
                                          ),
                                          onQuickAdd: () => _quickAdd(row[i]),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ],
                          ),
                          SizedBox(height: resp.gridSpacing),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<ProductDetailScreen> createState() =>
      _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  ProductSizeOption? _size;
  String? _variantId;
  SelectedProductOptions _options = const SelectedProductOptions();
  int _qty = 1;
  int _galleryIndex = 0;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    Product? product;
    for (final item in state.products) {
      if (item.id == widget.productId) {
        product = item;
        break;
      }
    }
    if (product == null || !product.isAvailable) {
      return const Scaffold(body: Center(child: Text('Product not found')));
    }
    final current = product;
    final resp = BfcResponsive.fromContext(context);
    final activeSizes = [
      if (current.isHalfActive && current.activeHalfPricePkr != null)
        ProductSizeOption.half,
      if (current.isFullActive && current.activeFullPricePkr != null)
        ProductSizeOption.full,
    ];
    _size ??= activeSizes.isNotEmpty ? activeSizes.first : current.defaultSize;
    _variantId ??= current.activeVariants.isEmpty
        ? null
        : current.activeVariants.first.id;
    ProductVariantOption? selectedVariant;
    for (final variant in current.activeVariants) {
      if (variant.id == _variantId) selectedVariant = variant;
    }
    selectedVariant ??= current.activeVariants.isEmpty
        ? null
        : current.activeVariants.first;
    final profile = resolveCategoryVariantProfile(
      categoryId: current.categoryId.wire,
      title: current.name,
    );
    final optionConfig = current.optionConfig;
    final sectionTitle = optionConfig.sectionTitle.trim().isNotEmpty
        ? optionConfig.sectionTitle
        : profile.sectionTitle;
    final extraPrice = _options.extraPricePkr(optionConfig);
    final unitPrice =
        (current.hasActiveVariants && selectedVariant != null
            ? selectedVariant.customerPricePkr
            : current.priceForSize(_size!)) +
        extraPrice;
    final canAdd = _options.satisfies(optionConfig);
    final gallery = current.galleryImages.isNotEmpty
        ? current.galleryImages
        : [
            ProductGalleryImage(
              id: 'primary',
              fallbackAsset: current.visualKind,
              isPrimary: true,
            ),
          ];
    final relatedRules =
        state.relationships
            .where(
              (rule) =>
                  rule.sourceCategoryId == current.categoryId && rule.isEnabled,
            )
            .toList()
          ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));

    return Scaffold(
      backgroundColor: BfcColors.white,
      body: Column(
        children: [
          BfcTopAppBar(
            title: current.categoryId.title,
            onBack: () => context.pop(),
            trailing: BfcCartIconButton(
              cartCount: state.cartCount,
              onClick: () => context.push('/cart'),
            ),
          ),
          Expanded(
            child: BfcPageConstraint(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: resp.horizontalPadding,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 1.15,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                FoodImage(
                                  visualKind:
                                      gallery[_galleryIndex % gallery.length]
                                          .fallbackAsset ??
                                      current.visualKind,
                                  imageUrl:
                                      gallery[_galleryIndex % gallery.length]
                                          .imageUrl ??
                                      (_galleryIndex == 0
                                          ? current.primaryImageUrl
                                          : null),
                                ),
                                if (current.discountPercent != null)
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    child: BfcDiscountBadge(
                                      text: '-${current.discountPercent}%',
                                      containerColor: BfcColors.red,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (gallery.length > 1)
                          SizedBox(
                            height: 72,
                            child: ListView.separated(
                              padding: const EdgeInsets.only(top: 10),
                              scrollDirection: Axis.horizontal,
                              itemCount: gallery.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, index) => GestureDetector(
                                onTap: () =>
                                    setState(() => _galleryIndex = index),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 56,
                                    height: 56,
                                    child: FoodImage(
                                      visualKind:
                                          gallery[index].fallbackAsset ??
                                          current.visualKind,
                                      imageUrl: gallery[index].imageUrl,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      resp.horizontalPadding,
                      12,
                      resp.horizontalPadding,
                      12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                current.name,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineLarge,
                              ),
                            ),
                            if (current.isAvailable)
                              const Row(
                                children: [
                                  Icon(
                                    Icons.check_circle,
                                    size: 16,
                                    color: BfcColors.success,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Available',
                                    style: TextStyle(
                                      color: BfcColors.success,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Icon(
                              Icons.star,
                              size: 16,
                              color: BfcColors.gold,
                            ),
                            Text('${current.rating}'),
                            const Icon(
                              Icons.access_time,
                              size: 16,
                              color: BfcColors.mutedText,
                            ),
                            Text(
                              current.prepMinutes,
                              style: const TextStyle(
                                color: BfcColors.mutedText,
                              ),
                            ),
                            if (current.spiceLevel > 0) ...[
                              for (var i = 0; i < current.spiceLevel; i++)
                                const Icon(
                                  Icons.local_fire_department,
                                  size: 15,
                                  color: BfcColors.orange,
                                ),
                              Text(
                                current.spiceLevel == 2
                                    ? 'Spicy'
                                    : 'Mild Spice',
                                style: const TextStyle(
                                  color: BfcColors.orange,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          current.description,
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(color: BfcColors.mutedText),
                        ),
                        const SizedBox(height: 12),
                        if (current.hasActiveVariants ||
                            (current.supportsHalfAndFull &&
                                activeSizes.isNotEmpty) ||
                            optionConfig.visibleGroups.isNotEmpty) ...[
                          ProductOptionPanel(
                            sectionTitle: sectionTitle,
                            variants: current.hasActiveVariants
                                ? current.activeVariants
                                : const [],
                            selectedVariantId: selectedVariant?.id,
                            onSelectVariant: (id) =>
                                setState(() => _variantId = id),
                            config: optionConfig,
                            selection: _options,
                            onToggleChoice: (group, choiceId) => setState(
                              () => _options = _options.toggle(group, choiceId),
                            ),
                            halfFull: current.supportsHalfAndFull
                                ? activeSizes
                                : const [],
                            selectedHalfFull: _size,
                            onSelectHalfFull: (size) =>
                                setState(() => _size = size),
                            halfFullLabel: (size) => customerPortionLabel(
                              storedLabel: current.labelForSize(size),
                              half: size == ProductSizeOption.half,
                              profile: profile,
                            ),
                            halfFullPrice: current.priceForSize,
                          ),
                          if (!canAdd)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                'Choose the required option before adding to cart.',
                                style: TextStyle(
                                  color: BfcColors.red,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ] else
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: BfcColors.redSoft,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: BfcColors.red.withValues(alpha: 0.18),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Text('Price:'),
                                const SizedBox(width: 10),
                                Text(
                                  formatPkr(unitPrice),
                                  style: const TextStyle(
                                    color: BfcColors.red,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                                if (current.originalPricePkr != null) ...[
                                  const SizedBox(width: 10),
                                  Text(
                                    formatPkr(current.originalPricePkr!),
                                    style: const TextStyle(
                                      color: BfcColors.mutedText,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Text(
                              'Quantity',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const Spacer(),
                            BfcQuantityStepper(
                              quantity: _qty,
                              onDecrement: () {
                                if (_qty > 1) setState(() => _qty--);
                              },
                              onIncrement: () => setState(() => _qty++),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  for (final rule in relatedRules) ...[
                    const Divider(),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: resp.horizontalPadding,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              rule.sectionTitleOverride ??
                                  rule.relatedCategoryName,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Text(
                            'Swipe to explore',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: BfcColors.mutedText),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 150,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                          horizontal: resp.horizontalPadding,
                        ),
                        children: [
                          for (final related
                              in state.products
                                  .where(
                                    (item) =>
                                        item.isAvailable &&
                                        item.categoryId ==
                                            rule.relatedCategoryId,
                                  )
                                  .take(rule.maxProductsToDisplay))
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: InkWell(
                                onTap: () =>
                                    context.push('/product/${related.id}'),
                                child: Container(
                                  width: 135,
                                  decoration: BoxDecoration(
                                    color: BfcColors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: BfcColors.border),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        height: 88,
                                        width: 135,
                                        child: FoodImage(
                                          visualKind: related.visualKind,
                                          imageUrl: related.primaryImageUrl,
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              related.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12,
                                              ),
                                            ),
                                            Text(
                                              related.hasMultipleCustomerOptions
                                                  ? 'From ${formatPkr(related.startingPricePkr)}'
                                                  : formatPkr(
                                                      related.startingPricePkr,
                                                    ),
                                              style: const TextStyle(
                                                color: BfcColors.red,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Material(
            elevation: 10,
            color: BfcColors.white,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  resp.horizontalPadding,
                  8,
                  resp.horizontalPadding,
                  8,
                ),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Total',
                          style: TextStyle(
                            color: BfcColors.mutedText,
                            fontSize: 10,
                          ),
                        ),
                        Text(
                          formatPkr(
                            productDetailsTotalPkr(
                              unitPricePkr: unitPrice - extraPrice,
                              quantity: _qty,
                              extraPricePkr: extraPrice,
                            ),
                          ),
                          style: const TextStyle(
                            color: BfcColors.red,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: BfcPrimaryButton(
                        text: 'Add to Cart',
                        enabled: canAdd,
                        onClick: () {
                          ref
                              .read(appControllerProvider.notifier)
                              .addProductToCart(
                                current,
                                size: _size,
                                variant: selectedVariant,
                                quantity: _qty,
                                options: _options,
                              );
                          context.pop();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class OffersScreen extends ConsumerWidget {
  const OffersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.fromContext(context);
    final visibleOffers = [
      for (final offer in state.offers)
        if (offer.isVisibleFor(state.products)) offer,
    ];
    return ColoredBox(
      color: BfcColors.background,
      child: Column(
        children: [
          BfcTopAppBar(
            title: 'Special Offers',
            onBack: () => context.go('/home'),
            trailing: BfcCartIconButton(
              cartCount: state.cartCount,
              onClick: () => context.push('/cart'),
            ),
          ),
          Expanded(
            child: BfcPageConstraint(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 18),
                children: [
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      horizontal: resp.horizontalPadding,
                      vertical: 12,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          BfcColors.redDark,
                          BfcColors.red,
                          BfcColors.redBright,
                        ],
                      ),
                    ),
                    child: const Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.local_fire_department,
                              color: BfcColors.gold,
                              size: 26,
                            ),
                            SizedBox(width: 6),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'Special Offers',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 6),
                            Icon(
                              Icons.local_fire_department,
                              color: BfcColors.gold,
                              size: 26,
                            ),
                          ],
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Delicious Deals Just for You!',
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final offer in visibleOffers)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        resp.horizontalPadding,
                        0,
                        resp.horizontalPadding,
                        10,
                      ),
                      child: BfcOfferPromoCard(
                        offer: offer,
                        onOrderClick: () => context.push('/offer/${offer.id}'),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: resp.horizontalPadding,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: BfcColors.successSoft,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: BfcColors.success.withValues(alpha: 0.25),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.local_shipping,
                            color: BfcColors.success,
                            size: 24,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Free Delivery on Orders Rs. 1,500+',
                                  style: TextStyle(
                                    color: BfcColors.success,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Applied automatically at cart & checkout across eligible BFC zones.',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class OfferDetailScreen extends ConsumerWidget {
  const OfferDetailScreen({super.key, required this.offerId});

  final String offerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    SpecialOffer? offer;
    for (final item in state.offers) {
      if (item.id == offerId) offer = item;
    }
    if (offer == null || !offer.isVisibleFor(state.products)) {
      return const Scaffold(body: Center(child: Text('Offer not found')));
    }
    final current = offer;
    final resp = BfcResponsive.fromContext(context);
    return Scaffold(
      backgroundColor: BfcColors.white,
      body: Column(
        children: [
          BfcTopAppBar(
            title: 'Offer Details',
            onBack: () => context.pop(),
            trailing: BfcCartIconButton(
              cartCount: state.cartCount,
              onClick: () => context.push('/cart'),
            ),
          ),
          Expanded(
            child: BfcPageConstraint(
              child: ListView(
                children: [
                  AspectRatio(
                    aspectRatio: resp.isShort
                        ? 2.4
                        : (resp.isTabletOrLarger ? 2.2 : 16 / 9),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FoodImage(visualKind: current.bannerKind),
                        Positioned(
                          top: 16,
                          left: 16,
                          right: 16,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              BfcDiscountBadge(
                                text: current.highlightBadge,
                                containerColor: BfcColors.red,
                              ),
                              BfcDiscountBadge(
                                text: 'Save ${formatPkr(current.savingsPkr)}',
                                containerColor: BfcColors.success,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      resp.horizontalPadding,
                      18,
                      resp.horizontalPadding,
                      18,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.title,
                          style: Theme.of(context).textTheme.headlineLarge,
                        ),
                        Text(
                          current.subtitle,
                          style: const TextStyle(color: BfcColors.orange),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: BfcColors.orangeSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Icon(
                                Icons.schedule,
                                size: 16,
                                color: BfcColors.orange,
                              ),
                              Text(
                                current.expiryLabel,
                                style: const TextStyle(color: BfcColors.orange),
                              ),
                              Text('• Code: ${current.promoCode}'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          current.description,
                          style: const TextStyle(color: BfcColors.mutedText),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: BfcColors.background,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: BfcColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "What's Included",
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 8),
                              for (final item in current.includedItems)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.check_circle,
                                        size: 18,
                                        color: BfcColors.success,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(item)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Material(
            elevation: 10,
            color: BfcColors.white,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  resp.horizontalPadding,
                  8,
                  resp.horizontalPadding,
                  8,
                ),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          formatPkr(current.originalPricePkr),
                          style: const TextStyle(
                            color: BfcColors.mutedText,
                            decoration: TextDecoration.lineThrough,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          formatPkr(current.discountedPricePkr),
                          style: const TextStyle(
                            color: BfcColors.red,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: BfcPrimaryButton(
                        text: 'Claim Deal & Add to Cart',
                        onClick: () {
                          ref
                              .read(appControllerProvider.notifier)
                              .addOfferToCart(current);
                          context.go('/cart');
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DealDetailScreen extends ConsumerWidget {
  const DealDetailScreen({super.key, required this.dealId});

  final String dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    LocationPromotionDeal? deal;
    for (final item in state.promotions) {
      if (item.dealId == dealId && item.isVisibleFor(state.products)) {
        deal = item;
      }
    }
    return Scaffold(
      backgroundColor: BfcColors.background,
      appBar: AppBar(
        title: const Text('Deal Details'),
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: deal == null
          ? const Center(child: Text('Deal not found'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    height: BfcResponsive.fromContext(context).isShort
                        ? 120
                        : 180,
                    child: FoodImage(
                      visualKind: 'HERO_BANNER',
                      imageUrl: deal.coverImageUrl,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  deal.title,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                Text(deal.merchantDisplayLabel),
                const SizedBox(height: 8),
                Text(
                  formatPkr(deal.customerDealPricePkr),
                  style: const TextStyle(
                    color: BfcColors.red,
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                  ),
                ),
                const SizedBox(height: 16),
                BfcPrimaryButton(
                  text: 'Add Deal to Cart',
                  onClick: () {
                    ref
                        .read(appControllerProvider.notifier)
                        .addDealToCart(deal!);
                    context.go('/cart');
                  },
                ),
              ],
            ),
    );
  }
}
