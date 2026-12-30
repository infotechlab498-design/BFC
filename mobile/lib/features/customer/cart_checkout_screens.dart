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

class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.of(MediaQuery.sizeOf(context).width);
    final remaining = (1500 - state.cartSubtotal).clamp(0, 1500);
    final progress = (state.cartSubtotal / 1500).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: BfcColors.background,
      body: Column(
        children: [
          BfcTopAppBar(
            title: 'Your Cart',
            onBack: () => context.pop(),
            trailing: state.cartItems.isEmpty
                ? null
                : IconButton(
                    onPressed: () =>
                        ref.read(appControllerProvider.notifier).clearCart(),
                    icon: const Icon(
                      Icons.delete_outline,
                      color: BfcColors.red,
                    ),
                  ),
          ),
          if (state.cartItems.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: BfcColors.redSoft,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const Icon(
                          Icons.shopping_cart,
                          color: BfcColors.red,
                          size: 40,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Your cart is empty',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Explore hot pizzas, crispy zinger burgers, and limited-time BFC offers.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: BfcColors.mutedText),
                      ),
                      const SizedBox(height: 12),
                      BfcPrimaryButton(
                        text: 'Browse Menu',
                        showArrow: true,
                        onClick: () => context.go('/home'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(resp.horizontalPadding),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: remaining == 0
                          ? BfcColors.successSoft
                          : BfcColors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: remaining == 0
                            ? BfcColors.success.withValues(alpha: 0.25)
                            : BfcColors.border,
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.local_shipping,
                              size: 18,
                              color: remaining == 0
                                  ? BfcColors.success
                                  : BfcColors.red,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                remaining == 0
                                    ? 'You unlocked FREE delivery!'
                                    : 'Add ${formatPkr(remaining)} more for FREE delivery',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: remaining == 0
                                      ? BfcColors.success
                                      : BfcColors.charcoal,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 6,
                            color: remaining == 0
                                ? BfcColors.success
                                : BfcColors.red,
                            backgroundColor: BfcColors.border,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final item in state.cartItems) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: BfcColors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: BfcColors.border.withValues(alpha: 0.8),
                        ),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              width: 72,
                              height: 72,
                              child: FoodImage(visualKind: item.visualKind),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () => ref
                                          .read(appControllerProvider.notifier)
                                          .removeCartItem(item.key),
                                      icon: const Icon(
                                        Icons.close,
                                        size: 18,
                                        color: BfcColors.mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  item.isOfferBundle
                                      ? 'Special Offer Bundle'
                                      : item.isMerchantDeal
                                      ? 'BFC Deal • ${formatPkr(item.unitPricePkr)}'
                                      : '${item.variantLabel ?? item.size.label} • ${formatPkr(item.unitPricePkr)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color:
                                        item.isOfferBundle ||
                                            item.isMerchantDeal
                                        ? BfcColors.orange
                                        : BfcColors.mutedText,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    BfcQuantityStepper(
                                      quantity: item.quantity,
                                      compact: true,
                                      onDecrement: () => ref
                                          .read(appControllerProvider.notifier)
                                          .updateCartQuantity(
                                            item.key,
                                            item.quantity - 1,
                                          ),
                                      onIncrement: () => ref
                                          .read(appControllerProvider.notifier)
                                          .updateCartQuantity(
                                            item.key,
                                            item.quantity + 1,
                                          ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      formatPkr(item.lineTotalPkr),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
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
                    const SizedBox(height: 10),
                  ],
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: BfcColors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: BfcColors.border),
                    ),
                    child: Column(
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Order Summary',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _totalRow('Subtotal', formatPkr(state.cartSubtotal)),
                        _totalRow(
                          'Delivery Fee',
                          state.deliveryFee == 0
                              ? 'FREE'
                              : formatPkr(state.deliveryFee),
                          valueColor: state.deliveryFee == 0
                              ? BfcColors.success
                              : BfcColors.charcoal,
                        ),
                        const Divider(),
                        Row(
                          children: [
                            Text(
                              'Total',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const Spacer(),
                            Text(
                              formatPkr(state.cartTotal),
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(
                                    color: BfcColors.red,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                        if (state.account == null) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: BfcColors.redSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.local_offer,
                                  size: 16,
                                  color: BfcColors.red,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Next step: Quick Sign In or Sign Up required only when placing your order.',
                                    style: TextStyle(
                                      color: BfcColors.redDark,
                                      fontSize: 11,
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
                ],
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
                  child: BfcPrimaryButton(
                    text: 'Proceed to Checkout • ${formatPkr(state.cartTotal)}',
                    showArrow: true,
                    onClick: () {
                      if (state.account == null) {
                        ref
                            .read(appControllerProvider.notifier)
                            .markPendingCheckout();
                        context.push('/login');
                      } else {
                        context.push('/checkout');
                      }
                    },
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _totalRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(label),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: valueColor ?? BfcColors.charcoal,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
