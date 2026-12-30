import 'package:flutter/material.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/utils/formatters.dart';
import '../../domain/catalog/product_option_config.dart';
import '../../domain/models/bfc_models.dart';

class ProductOptionPanel extends StatelessWidget {
  const ProductOptionPanel({
    super.key,
    required this.sectionTitle,
    required this.variants,
    required this.selectedVariantId,
    required this.onSelectVariant,
    required this.config,
    required this.selection,
    required this.onToggleChoice,
    this.halfFull = const [],
    this.selectedHalfFull,
    this.onSelectHalfFull,
    this.halfFullLabel,
    this.halfFullPrice,
  });

  final String sectionTitle;
  final List<ProductVariantOption> variants;
  final String? selectedVariantId;
  final ValueChanged<String> onSelectVariant;
  final ProductOptionConfig config;
  final SelectedProductOptions selection;
  final void Function(ProductOptionGroup group, String choiceId) onToggleChoice;
  final List<ProductSizeOption> halfFull;
  final ProductSizeOption? selectedHalfFull;
  final ValueChanged<ProductSizeOption>? onSelectHalfFull;
  final String Function(ProductSizeOption size)? halfFullLabel;
  final int Function(ProductSizeOption size)? halfFullPrice;

  @override
  Widget build(BuildContext context) {
    final showVariants = variants.isNotEmpty;
    final showHalfFull = !showVariants && halfFull.isNotEmpty;
    if (!showVariants && !showHalfFull && config.visibleGroups.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showVariants || showHalfFull) ...[
          Text(sectionTitle, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
        ],
        if (showVariants)
          for (final variant in variants)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ChoiceCard(
                selected: selectedVariantId == variant.id,
                title: variant.label,
                subtitle: variant.sizeMeasurement,
                price: formatPkr(variant.customerPricePkr),
                onTap: () => onSelectVariant(variant.id),
              ),
            )
        else if (showHalfFull)
          Row(
            children: [
              for (final size in halfFull) ...[
                if (size != halfFull.first) const SizedBox(width: 12),
                Expanded(
                  child: _ChoiceCard(
                    selected: selectedHalfFull == size,
                    title: halfFullLabel?.call(size) ?? size.label,
                    price: formatPkr(halfFullPrice?.call(size) ?? 0),
                    centered: true,
                    onTap: () => onSelectHalfFull?.call(size),
                  ),
                ),
              ],
            ],
          ),
        for (final group in config.visibleGroups) ...[
          const SizedBox(height: 8),
          Text(group.title, style: Theme.of(context).textTheme.titleMedium),
          if (group.required)
            const Padding(
              padding: EdgeInsets.only(top: 2, bottom: 8),
              child: Text(
                'Required',
                style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
              ),
            )
          else
            const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final choice in group.choices)
                ChoiceChip(
                  label: Text(
                    choice.pricePkr > 0
                        ? '${choice.label} +${formatPkr(choice.pricePkr)}'
                        : choice.label,
                  ),
                  selected: selection.isSelected(group.id, choice.id),
                  onSelected: (_) => onToggleChoice(group, choice.id),
                  selectedColor: BfcColors.red,
                  labelStyle: TextStyle(
                    color: selection.isSelected(group.id, choice.id)
                        ? Colors.white
                        : BfcColors.charcoal,
                    fontWeight: FontWeight.w600,
                  ),
                  side: BorderSide(
                    color: selection.isSelected(group.id, choice.id)
                        ? BfcColors.red
                        : BfcColors.border,
                  ),
                  backgroundColor: BfcColors.white,
                  showCheckmark: false,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.selected,
    required this.title,
    required this.price,
    required this.onTap,
    this.subtitle,
    this.centered = false,
  });

  final bool selected;
  final String title;
  final String? subtitle;
  final String price;
  final VoidCallback onTap;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final titleColor = selected ? Colors.white : BfcColors.charcoal;
    final subColor = selected ? Colors.white70 : BfcColors.mutedText;
    final priceColor = selected ? Colors.white : BfcColors.red;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? BfcColors.red : BfcColors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? BfcColors.red : BfcColors.border,
            width: 1.5,
          ),
        ),
        child: centered
            ? Column(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                  Text(
                    price,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: priceColor,
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: titleColor,
                          ),
                        ),
                        if (subtitle != null && subtitle!.trim().isNotEmpty)
                          Text(subtitle!, style: TextStyle(color: subColor)),
                      ],
                    ),
                  ),
                  Text(
                    price,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: priceColor,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
