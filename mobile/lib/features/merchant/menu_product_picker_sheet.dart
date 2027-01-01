import 'package:flutter/material.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/widgets/food_image.dart';
import '../../domain/models/deal_models.dart';
import 'deal_form_layout.dart';

Future<DealItemModel?> showMenuProductPickerSheet(
  BuildContext context, {
  required List<DealMenuProduct> products,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final popup = DealFormLayout.isPopup(width);
  return showModalBottomSheet<DealItemModel>(
    context: context,
    isScrollControlled: true,
    backgroundColor: BfcColors.white,
    constraints: popup
        ? BoxConstraints(maxWidth: DealFormLayout.popupWidth(width))
        : null,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => MenuProductPickerSheet(products: products),
  );
}

class MenuProductPickerSheet extends StatefulWidget {
  const MenuProductPickerSheet({super.key, required this.products});

  final List<DealMenuProduct> products;

  @override
  State<MenuProductPickerSheet> createState() => _MenuProductPickerSheetState();
}

class _MenuProductPickerSheetState extends State<MenuProductPickerSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final products = [
      for (final product in widget.products)
        if (query.isEmpty || product.title.toLowerCase().contains(query))
          product,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SizedBox(
          height: (MediaQuery.sizeOf(context).height -
                  MediaQuery.viewInsetsOf(context).bottom -
                  48)
              .clamp(220.0, MediaQuery.sizeOf(context).height * 0.72),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Add Product from Menu',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'Search menu items',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: products.isEmpty
                    ? const Center(child: Text('No matching menu items.'))
                    : ListView.separated(
                        itemCount: products.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final product = products[index];
                          return ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                            ),
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 48,
                                height: 48,
                                child: FoodImage(
                                  visualKind: product.title,
                                  imageUrl: product.imageUrl,
                                ),
                              ),
                            ),
                            title: Text(
                              product.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              product.variants.isEmpty
                                  ? formatDealPkr(product.pricePkr)
                                  : '${product.variants.length} options',
                            ),
                            onTap: () => _choose(product),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _choose(DealMenuProduct product) async {
    if (product.variants.isEmpty) {
      Navigator.pop(
        context,
        DealItemModel(
          productId: product.id,
          productName: product.title,
          variantLabel: 'Regular',
          unitPricePkr: product.pricePkr,
          quantity: 1,
          imageUrl: product.imageUrl,
        ),
      );
      return;
    }
    final variant = await showModalBottomSheet<DealMenuVariant>(
      context: context,
      backgroundColor: BfcColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Choose option for ${product.title}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                for (final variant in product.variants)
                  ListTile(
                    title: Text(variant.label),
                    trailing: Text(formatDealPkr(variant.pricePkr)),
                    onTap: () => Navigator.pop(context, variant),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (variant == null || !mounted) return;
    Navigator.pop(
      context,
      DealItemModel(
        productId: product.id,
        productName: product.title,
        variantLabel: variant.label,
        unitPricePkr: variant.pricePkr,
        quantity: 1,
        imageUrl: product.imageUrl,
        variantId: variant.id,
      ),
    );
  }
}
