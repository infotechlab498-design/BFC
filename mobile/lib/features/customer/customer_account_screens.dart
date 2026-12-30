import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/location/place_search.dart';
import '../../core/payments/external_payment_launcher.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/bfc_common_components.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import 'order_chat_dialog.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  late final TextEditingController _phone;
  late final TextEditingController _reward;
  late final TextEditingController _landmark;
  late final TextEditingController _search;
  final _placeSearch = PlaceSearchService();
  final _paymentLauncher = ExternalPaymentLauncher();
  Timer? _searchDebounce;
  List<PlaceSuggestion> _suggestions = const [];
  bool _searching = false;
  String? _searchError;
  bool _prepaidPaymentCompleted = false;

  @override
  void initState() {
    super.initState();
    final state = ref.read(appControllerProvider);
    _phone = TextEditingController(
      text: state.account?.phone.isNotEmpty == true
          ? state.account!.phone
          : '0300-1234567',
    );
    _reward = TextEditingController(text: state.appliedRewardCode ?? '');
    _landmark = TextEditingController(text: state.deliveryLandmark);
    _search = TextEditingController(
      text: state.useCustomDelivery ? state.customDeliveryLabel : '',
    );
    Future.microtask(
      () => ref.read(appControllerProvider.notifier).useCurrentGpsDelivery(),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _phone.dispose();
    _reward.dispose();
    _landmark.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().length < 3) {
      setState(() {
        _suggestions = const [];
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_runSearch(value));
    });
  }

  Future<void> _runSearch(String value) async {
    try {
      final city = ref.read(appControllerProvider).selectedArea?.city ?? '';
      final results = await _placeSearch.suggest(
        value,
        city: city,
        hint: _landmark.text,
      );
      if (!mounted || _search.text.trim() != value.trim()) return;
      setState(() {
        _suggestions = results;
        _searching = false;
        _searchError = results.isEmpty ? 'No matching locations found.' : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _suggestions = const [];
        _searchError = friendlyPlaceSearchError(error);
      });
    }
  }

  void _pickSuggestion(PlaceSuggestion suggestion) {
    ref
        .read(appControllerProvider.notifier)
        .selectCustomDelivery(
          label: suggestion.label,
          latitude: suggestion.latitude,
          longitude: suggestion.longitude,
        );
    _search.text = suggestion.label;
    setState(() {
      _suggestions = const [];
      _searchError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.of(MediaQuery.sizeOf(context).width);
    final loyalty = state.loyalty;
    final codEligible = loyalty?.codEligible == true;
    final isCodSelected = state.selectedPaymentMethod == 'COD' && codEligible;

    return Scaffold(
      backgroundColor: BfcColors.background,
      body: Column(
        children: [
          BfcTopAppBar(title: 'Checkout', onBack: () => context.pop()),
          Expanded(
            child: ListView(
              padding: EdgeInsets.all(resp.horizontalPadding),
              children: [
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.location_on, color: BfcColors.red),
                          SizedBox(width: 8),
                          Text(
                            'Delivery Address',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: state.locationBusy
                            ? null
                            : () => ref
                                  .read(appControllerProvider.notifier)
                                  .useCurrentGpsDelivery(),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: state.useCustomDelivery
                                ? BfcColors.background
                                : BfcColors.redSoft,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: state.useCustomDelivery
                                  ? BfcColors.border
                                  : BfcColors.red,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                state.useCustomDelivery
                                    ? Icons.radio_button_off
                                    : Icons.radio_button_checked,
                                color: state.useCustomDelivery
                                    ? BfcColors.mutedText
                                    : BfcColors.red,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Current location',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      state.locationBusy
                                          ? 'Reading GPS…'
                                          : (state.gpsAddressLabel.isEmpty
                                                ? 'Use the phone GPS pin for this order'
                                                : state.gpsAddressLabel),
                                      style: const TextStyle(
                                        color: BfcColors.mutedText,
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
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: state.locationBusy
                            ? null
                            : () => ref
                                  .read(appControllerProvider.notifier)
                                  .useCurrentGpsDelivery(),
                        icon: const Icon(Icons.my_location),
                        label: Text(
                          state.locationBusy
                              ? 'Reading current GPS…'
                              : 'Use current GPS location',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _search,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          labelText: 'Search another delivery location',
                          hintText: 'Street, sector, or area',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searching
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                      if (_searchError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _searchError!,
                          style: const TextStyle(
                            color: BfcColors.red,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      for (final suggestion in _suggestions)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.place_outlined),
                          title: Text(suggestion.name),
                          subtitle: Text(suggestion.label),
                          onTap: () => _pickSuggestion(suggestion),
                        ),
                      if (state.useCustomDelivery) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: BfcColors.redSoft,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: BfcColors.red),
                          ),
                          child: Text(
                            'Deliver to ${state.customDeliveryLabel}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _landmark,
                        decoration: const InputDecoration(
                          labelText: 'House, street, or landmark (optional)',
                          hintText: 'e.g., House 12, Street 4',
                        ),
                        onChanged: ref
                            .read(appControllerProvider.notifier)
                            .updateDeliveryLandmark,
                      ),
                      if (state.selectedArea != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Delivery area: ${state.selectedArea!.displayLabel}',
                          style: const TextStyle(
                            color: BfcColors.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      if (state.locationError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          state.locationError!,
                          style: const TextStyle(
                            color: BfcColors.red,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Contact & Instructions',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Contact Number',
                          prefixIcon: Icon(Icons.phone),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Delivery Instructions (optional)',
                          hintText: 'e.g., Ring bell twice, call on arrival',
                        ),
                        onChanged: ref
                            .read(appControllerProvider.notifier)
                            .updateInstructions,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Payment Method',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _paymentTile(
                        selected: !isCodSelected,
                        title: 'Prepaid Order (Required Default)',
                        subtitle: 'Online gateway integration is pending. Orders are queued in Awaiting Payment and sent to the kitchen only after verified payment & Admin approval.',
                        onTap: () {
                          setState(() => _prepaidPaymentCompleted = false);
                          ref
                              .read(appControllerProvider.notifier)
                              .selectPaymentMethod('PREPAID');
                        },
                      ),
                      if (!isCodSelected) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: BfcColors.redSoft,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: BfcColors.red),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Pay to BFC admin',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      adminPaymentNumber,
                                      style: TextStyle(
                                        fontSize: 21,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () async {
                                      final copied = await _paymentLauncher
                                          .copyNumber(adminPaymentNumber);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            copied
                                                ? 'Payment number copied.'
                                                : 'Could not copy the number.',
                                          ),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.copy, size: 16),
                                    label: const Text('Copy'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  for (final provider in const [
                                    ('JAZZCASH', 'JazzCash', 'JC', Colors.red),
                                    (
                                      'EASYPAISA',
                                      'Easypaisa',
                                      'EP',
                                      Colors.green,
                                    ),
                                    (
                                      'NAYAPAY',
                                      'NayaPay',
                                      'NP',
                                      Colors.deepPurple,
                                    ),
                                  ])
                                    Expanded(
                                      child: Padding(
                                        padding: EdgeInsets.only(
                                          right: provider.$1 == 'NAYAPAY'
                                              ? 0
                                              : 6,
                                        ),
                                        child: OutlinedButton(
                                          onPressed: () async {
                                            ref
                                                .read(
                                                  appControllerProvider
                                                      .notifier,
                                                )
                                                .selectPaymentProvider(
                                                  provider.$1,
                                                );
                                            final error = await _paymentLauncher
                                                .launchProvider(provider.$1);
                                            if (!context.mounted) return;
                                            if (error != null) {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(content: Text(error)),
                                              );
                                            }
                                          },
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                width: 34,
                                                height: 34,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: provider.$4,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Text(
                                                  provider.$3,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                provider.$2,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Copy the number, open your payment app, enter it, and complete the transfer.',
                                style: TextStyle(
                                  color: BfcColors.mutedText,
                                  fontSize: 12,
                                ),
                              ),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _prepaidPaymentCompleted,
                                onChanged: (value) => setState(
                                  () =>
                                      _prepaidPaymentCompleted = value ?? false,
                                ),
                                title: const Text(
                                  'I have completed the payment',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        RadioGroup<String>(
                          groupValue: state.selectedPaymentProvider,
                          onChanged: (value) {
                            if (value != null) {
                              ref
                                  .read(appControllerProvider.notifier)
                                  .selectPaymentProvider(value);
                            }
                          },
                          child: Column(
                            children: [
                              for (final account in state.paymentAccounts)
                                RadioListTile<String>(
                                  value: account.providerId,
                                  title: Text(account.displayTitle),
                                  subtitle: Text(
                                    '${account.accountTitle} ${account.accountNumber}',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      _paymentTile(
                        selected: isCodSelected,
                        enabled: codEligible,
                        success: true,
                        title: codEligible
                            ? 'Cash on Delivery (Verified)'
                            : 'Cash on Delivery (Locked)',
                        subtitle: codEligible
                            ? 'Pay in PKR on arrival. Your monthly eligibility is active.'
                            : 'Complete 5 verified delivered orders in a month (PKT) to unlock COD.',
                        onTap: () {
                          setState(() => _prepaidPaymentCompleted = false);
                          ref
                              .read(appControllerProvider.notifier)
                              .selectPaymentMethod('COD');
                        },
                      ),
                      if (loyalty?.availableRewardCodes.isNotEmpty == true ||
                          (state.appliedRewardCode?.isNotEmpty ?? false)) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: _reward,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            labelText: 'BFC Premium Reward Code (optional)',
                            hintText: 'BFCPREM-XXXXXXXX',
                            suffixIcon: TextButton(
                              onPressed: () {
                                if ((state.appliedRewardCode ?? '')
                                        .toUpperCase() ==
                                    _reward.text.trim().toUpperCase()) {
                                  _reward.clear();
                                  ref
                                      .read(appControllerProvider.notifier)
                                      .applyRewardCode('');
                                } else {
                                  ref
                                      .read(appControllerProvider.notifier)
                                      .applyRewardCode(_reward.text);
                                }
                              },
                              child: Text(
                                (state.appliedRewardCode ?? '').isNotEmpty &&
                                        _reward.text.trim().toUpperCase() ==
                                            state.appliedRewardCode!
                                                .toUpperCase()
                                    ? 'Clear'
                                    : 'Apply',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Order Summary (${state.cartCount} items)',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final item in state.cartItems)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.isOfferBundle
                                      ? '${item.quantity}× ${item.name} (Bundle)'
                                      : item.isMerchantDeal
                                      ? '${item.quantity}× ${item.name} (Deal)'
                                      : '${item.quantity}× ${item.name} (${item.optionDisplayLabel})',
                                ),
                              ),
                              Text(
                                formatPkr(item.lineTotalPkr),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Divider(),
                      _sumRow('Subtotal', formatPkr(state.cartSubtotal)),
                      _sumRow(
                        'Delivery Fee',
                        state.deliveryFee == 0
                            ? 'FREE'
                            : formatPkr(state.deliveryFee),
                        color: state.deliveryFee == 0
                            ? BfcColors.success
                            : BfcColors.charcoal,
                      ),
                      const Divider(),
                      Row(
                        children: [
                          const Text(
                            'Total Payable',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            formatPkr(state.cartTotal),
                            style: const TextStyle(
                              fontSize: 22,
                              color: BfcColors.red,
                              fontWeight: FontWeight.w800,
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
                  text: state.placingOrder
                      ? 'Placing order…'
                      : !isCodSelected && !_prepaidPaymentCompleted
                      ? 'Complete payment to place order'
                      : 'Place Order • ${formatPkr(state.cartTotal)}',
                  enabled:
                      !state.placingOrder &&
                      (isCodSelected || _prepaidPaymentCompleted),
                  showArrow: true,
                  onClick: () async {
                    final order = await ref
                        .read(appControllerProvider.notifier)
                        .placeOrder();
                    if (order != null && context.mounted) {
                      context.go('/order/${order.orderId}');
                    }
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BfcColors.border),
      ),
      child: child,
    );
  }

  Widget _paymentTile({
    required bool selected,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool enabled = true,
    bool success = false,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? (success ? BfcColors.successSoft : BfcColors.redSoft)
              : BfcColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? (success ? BfcColors.success : BfcColors.red)
                : BfcColors.border,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected
                  ? (success ? BfcColors.success : BfcColors.red)
                  : BfcColors.mutedText,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: enabled ? BfcColors.charcoal : BfcColors.mutedText,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: BfcColors.mutedText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sumRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(label),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: color ?? BfcColors.charcoal,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  bool _showActive = true;

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(appControllerProvider).orders;
    final filtered = orders
        .where((order) => _showActive ? order.isActive : !order.isActive)
        .toList();
    final resp = BfcResponsive.of(MediaQuery.sizeOf(context).width);
    return ColoredBox(
      color: BfcColors.background,
      child: Column(
        children: [
          BfcTopAppBar(title: 'My Orders', onBack: () => context.go('/home')),
          Padding(
            padding: EdgeInsets.fromLTRB(
              resp.horizontalPadding,
              12,
              resp.horizontalPadding,
              12,
            ),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: BfcColors.border.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  for (final entry in const [
                    (true, 'Active Orders'),
                    (false, 'Previous Orders'),
                  ])
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() => _showActive = entry.$1),
                        child: Container(
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _showActive == entry.$1
                                ? BfcColors.red
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            entry.$2,
                            style: TextStyle(
                              color: _showActive == entry.$1
                                  ? Colors.white
                                  : BfcColors.charcoal,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.receipt_long,
                          size: 48,
                          color: BfcColors.mutedText,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _showActive
                              ? 'No active orders'
                              : 'No previous orders yet',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Your BFC orders and live status tracking appear here.',
                          style: TextStyle(color: BfcColors.mutedText),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      resp.horizontalPadding,
                      6,
                      resp.horizontalPadding,
                      18,
                    ),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final order = filtered[index];
                      return InkWell(
                        onTap: () => context.push('/track/${order.orderId}'),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: BfcColors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: BfcColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '#${order.orderId}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: order.isActive
                                          ? BfcColors.orangeSoft
                                          : BfcColors.successSoft,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      order.status.label,
                                      style: TextStyle(
                                        color: order.isActive
                                            ? BfcColors.orange
                                            : BfcColors.success,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                order.createdAtLabel,
                                style: const TextStyle(
                                  color: BfcColors.mutedText,
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                order.items
                                    .map(
                                      (item) =>
                                          '${item.quantity}× ${item.name}',
                                    )
                                    .join(', '),
                              ),
                              const Divider(),
                              Row(
                                children: [
                                  Text(
                                    formatPkr(order.totalPkr),
                                    style: const TextStyle(
                                      color: BfcColors.red,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const Spacer(),
                                  const Text(
                                    'View Details >',
                                    style: TextStyle(
                                      color: BfcColors.red,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class OrderDetailScreen extends ConsumerWidget {
  const OrderDetailScreen({
    super.key,
    required this.orderId,
    this.tracking = false,
  });

  final String orderId;
  final bool tracking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    CustomerOrder? order;
    for (final item in state.orders) {
      if (item.orderId == orderId) {
        order = item;
        break;
      }
    }
    if (order == null) {
      return const Scaffold(body: Center(child: Text('Order not found')));
    }
    return tracking
        ? _TrackingView(order: order)
        : _ConfirmationView(order: order);
  }
}

class _ConfirmationView extends ConsumerWidget {
  const _ConfirmationView({required this.order});

  final CustomerOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final awaitingPayment = order.status == OrderStatus.awaitingPayment;
    final awaitingApproval = order.status == OrderStatus.awaitingAdminApproval;
    return Scaffold(
      backgroundColor: BfcColors.white,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 12),
          CircleAvatar(
            radius: 36,
            backgroundColor: awaitingPayment
                ? BfcColors.orangeSoft
                : awaitingApproval
                ? BfcColors.infoBlueSoft
                : BfcColors.successSoft,
            child: Icon(
              awaitingPayment || awaitingApproval
                  ? Icons.receipt_long
                  : Icons.check_circle,
              size: 40,
              color: awaitingPayment
                  ? BfcColors.orange
                  : awaitingApproval
                  ? BfcColors.infoBlue
                  : BfcColors.success,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            awaitingPayment
                ? 'Payment Verification Pending'
                : awaitingApproval
                ? 'Awaiting Admin Approval'
                : 'Order Placed!',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          Text(
            awaitingPayment
                ? 'Your order #${order.orderId} is created in Awaiting Payment. It will proceed to BFC Admin approval and partner kitchen dispatch once payment is verified.'
                : awaitingApproval
                ? 'Your order #${order.orderId} is queued for BFC Admin review before dispatch to a partner kitchen.'
                : 'Your order #${order.orderId} has been placed successfully.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: BfcColors.mutedText),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: BfcColors.infoBlueSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.storefront, color: BfcColors.infoBlue),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        awaitingPayment
                            ? 'Pending Payment Verification'
                            : awaitingApproval
                            ? 'Pending Admin Dispatch'
                            : 'Merchant Assignment Confirmed',
                        style: const TextStyle(
                          color: BfcColors.infoBlue,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        awaitingPayment || awaitingApproval
                            ? 'Kitchen dispatch happens after approval • Est. ${order.estimatedDelivery}'
                            : '${order.assignedKitchenLabel} • ETA ${order.estimatedDelivery}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: BfcColors.background,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: BfcColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Order Summary',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                for (final item in order.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.isOfferBundle
                                ? '${item.quantity}× ${item.name} (Bundle)'
                                : item.isMerchantDeal
                                ? '${item.quantity}× ${item.name} (Deal)'
                                : '${item.quantity}× ${item.name} (${item.optionDisplayLabel})',
                          ),
                        ),
                        Text(formatPkr(item.lineTotalPkr)),
                      ],
                    ),
                  ),
                const Divider(),
                Text('Payment  ${order.paymentMethod}'),
                Text(
                  'Total  ${formatPkr(order.totalPkr)}',
                  style: const TextStyle(
                    color: BfcColors.red,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (order.isWaitingForPaymentVerification) ...[
            const SizedBox(height: 12),
            _PrepaidProofCard(order: order, state: state),
          ],
          const SizedBox(height: 12),
          BfcPrimaryButton(
            text: 'View Order Details & Track',
            showArrow: true,
            onClick: () => context.go('/track/${order.orderId}'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => context.go('/home'),
            child: const Text('Back to Home'),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: BfcColors.redSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.location_on, color: BfcColors.red),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.dbOrderUuid != null
                            ? 'Delivery Address Confirmed'
                            : 'Share Your Location',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        order.dbOrderUuid != null
                            ? order.deliveryAddress
                            : 'Help your rider reach faster with an exact pin.',
                        style: const TextStyle(
                          color: BfcColors.mutedText,
                          fontSize: 12,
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
    );
  }
}

class _TrackingView extends ConsumerWidget {
  const _TrackingView({required this.order});

  final CustomerOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final live = order.dbOrderUuid != null && state.isLive;
    return Scaffold(
      backgroundColor: BfcColors.background,
      body: Column(
        children: [
          BfcTopAppBar(
            title: 'Track Order #${order.orderId}',
            onBack: () => context.pop(),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  height: 156,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF3F6),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: BfcColors.border),
                  ),
                  child: Stack(
                    children: [
                      const CustomPaint(
                        painter: _RoutePainter(),
                        child: SizedBox.expand(),
                      ),
                      Positioned(
                        left: 12,
                        top: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            live
                                ? 'LIVE ORDER TRACKING • ETA ${order.estimatedDelivery}'
                                : 'DEMO ROUTE PREVIEW • ETA ${order.estimatedDelivery}',
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: BfcColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: BfcColors.border),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: BfcColors.successSoft,
                            child: Icon(
                              Icons.delivery_dining,
                              color: BfcColors.success,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  order.status.label,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  order.status.subtitle,
                                  style: const TextStyle(
                                    color: BfcColors.mutedText,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  'Payment: ${order.paymentMethod} • ${order.paymentStatus.replaceAll('_', ' ')}',
                                  style: const TextStyle(
                                    color: BfcColors.red,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          for (final step in OrderStatusX.customerSteps)
                            Expanded(
                              child: Column(
                                children: [
                                  CircleAvatar(
                                    radius: 13,
                                    backgroundColor:
                                        OrderStatusX.customerSteps.indexOf(
                                              step,
                                            ) <=
                                            order.status.stepIndex
                                        ? BfcColors.red
                                        : BfcColors.border,
                                    child:
                                        OrderStatusX.customerSteps.indexOf(
                                              step,
                                            ) <=
                                            order.status.stepIndex
                                        ? const Icon(
                                            Icons.check,
                                            size: 14,
                                            color: Colors.white,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    step.label,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (order.isActive) ...[
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () {
                            if (live) {
                              ref
                                  .read(appControllerProvider.notifier)
                                  .refreshOrders();
                            } else {
                              ref
                                  .read(appControllerProvider.notifier)
                                  .advanceDemoOrder(order.orderId);
                            }
                          },
                          child: Text(
                            live
                                ? 'Refresh Live Status'
                                : 'Simulate Next Delivery Stage (Demo)',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (order.isWaitingForPaymentVerification) ...[
                  const SizedBox(height: 10),
                  _PrepaidProofCard(order: order, state: state),
                ] else if (order.unpaidRiskFlag) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: BfcColors.redSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      order.unpaidRiskLabel ?? 'UNPAID — PAYMENT NOT VERIFIED',
                      style: const TextStyle(
                        color: BfcColors.red,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: BfcColors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: BfcColors.border),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: BfcColors.redSoft,
                        child: Icon(Icons.person, color: BfcColors.red),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              order.riderName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Rider #${order.riderCode} • ${order.assignedKitchenLabel}',
                              style: const TextStyle(
                                color: BfcColors.mutedText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (order.canChatWithRider)
                        TextButton(
                          onPressed: () => showOrderChatDialog(
                            context,
                            ref,
                            order.dbOrderUuid!,
                            order.orderId,
                          ),
                          child: const Text('Chat'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: BfcColors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: BfcColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Order Receipt',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      for (final item in order.items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${item.quantity}× ${item.name} (${item.optionDisplayLabel})',
                                ),
                              ),
                              Text(formatPkr(item.lineTotalPkr)),
                            ],
                          ),
                        ),
                      const Divider(),
                      Text('Subtotal ${formatPkr(order.subtotalPkr)}'),
                      Text(
                        'Delivery Fee ${order.deliveryFeePkr == 0 ? 'FREE' : formatPkr(order.deliveryFeePkr)}',
                      ),
                      Text(
                        'Total (${order.paymentMethod}) ${formatPkr(order.totalPkr)}',
                        style: const TextStyle(
                          color: BfcColors.red,
                          fontWeight: FontWeight.w700,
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
    );
  }
}

class _PrepaidProofCard extends ConsumerWidget {
  const _PrepaidProofCard({required this.order, required this.state});

  final CustomerOrder order;
  final dynamic state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providerName =
        state.selectedPaymentProvider?.toString().replaceAll('_', ' ') ??
        'Prepaid';
    final launcher = ExternalPaymentLauncher();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BfcColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'UNPAID — PAYMENT NOT VERIFIED',
            style: TextStyle(
              color: BfcColors.orange,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Text(
            'DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION',
          ),
          const SizedBox(height: 10),
          const Text(
            'After payment, enter the transaction ID below. You can also send the payment screenshot to admin on WhatsApp with the order details and delivery location.',
          ),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: state.selectedPaymentProvider,
            onChanged: (value) {
              if (value != null) {
                ref
                    .read(appControllerProvider.notifier)
                    .selectPaymentProvider(value);
              }
            },
            child: Column(
              children: [
                for (final account in state.paymentAccounts)
                  RadioListTile<String>(
                    value: account.providerId,
                    title: Text(account.displayTitle),
                    subtitle: Text(
                      '${account.accountTitle} ${account.accountNumber}',
                    ),
                  ),
              ],
            ),
          ),
          TextField(
            decoration: const InputDecoration(
              labelText: 'Transaction reference',
            ),
            onChanged: ref.read(appControllerProvider.notifier).updateTxnRef,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final opened = await launcher.openWhatsApp(
                orderCode: order.orderId,
                amountPkr: order.totalPkr,
                providerName: providerName,
                deliveryAddress: order.deliveryAddress,
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    opened
                        ? 'WhatsApp opened. Attach the payment screenshot.'
                        : 'Could not open WhatsApp.',
                  ),
                ),
              );
            },
            icon: const Icon(Icons.chat),
            label: const Text('Send screenshot on WhatsApp'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: order.dbOrderUuid == null
                ? null
                : () => ref
                      .read(appControllerProvider.notifier)
                      .submitPaymentProof(order.dbOrderUuid!),
            child: const Text('Submit payment proof'),
          ),
        ],
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = 12;
    canvas.drawLine(
      Offset(0, size.height * 0.35),
      Offset(size.width, size.height * 0.42),
      road,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.72),
      Offset(size.width, size.height * 0.65),
      road,
    );
    final path = Path()
      ..moveTo(size.width * 0.16, size.height * 0.72)
      ..lineTo(size.width * 0.38, size.height * 0.44)
      ..lineTo(size.width * 0.60, size.height * 0.48)
      ..lineTo(size.width * 0.84, size.height * 0.28);
    canvas.drawPath(
      path,
      Paint()
        ..color = BfcColors.red
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    canvas.drawCircle(
      Offset(size.width * 0.16, size.height * 0.72),
      8,
      Paint()..color = BfcColors.charcoal,
    );
    canvas.drawCircle(
      Offset(size.width * 0.84, size.height * 0.28),
      10,
      Paint()..color = BfcColors.red,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final account = state.account;
    final resp = BfcResponsive.of(MediaQuery.sizeOf(context).width);
    return ColoredBox(
      color: BfcColors.background,
      child: Column(
        children: [
          BfcTopAppBar(title: 'Profile', onBack: () => context.go('/home')),
          Expanded(
            child: ListView(
              padding: EdgeInsets.all(resp.horizontalPadding),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: BfcColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: BfcColors.border),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: BfcColors.redSoft,
                        child: Icon(Icons.person, color: BfcColors.red),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: account == null
                            ? const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Guest Customer',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Sign in when ready to place an order.',
                                    style: TextStyle(
                                      color: BfcColors.mutedText,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    account.fullName,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    account.email,
                                    style: const TextStyle(
                                      color: BfcColors.mutedText,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    '${account.phone.isEmpty ? 'No phone' : account.phone} • ${account.role.wire}',
                                    style: const TextStyle(
                                      color: BfcColors.mutedText,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                      if (account == null)
                        InkWell(
                          onTap: () => context.push('/login'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: BfcColors.red,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text(
                              'Sign In',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        )
                      else
                        IconButton(
                          onPressed: _editProfile,
                          icon: const Icon(Icons.edit, color: BfcColors.red),
                        ),
                    ],
                  ),
                ),
                if (account != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: BfcColors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: BfcColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'BFC Coins & COD Status',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              '${state.loyalty?.coinBalance ?? 0} coins',
                              style: const TextStyle(
                                color: BfcColors.red,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          state.loyalty?.codEligibilityLabel.isNotEmpty == true
                              ? state.loyalty!.codEligibilityLabel
                              : 'Prepaid Only (syncs when connected to Supabase)',
                          style: const TextStyle(
                            color: BfcColors.mutedText,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: BfcColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: BfcColors.border),
                  ),
                  child: Column(
                    children: [
                      _ProfileRow(
                        icon: Icons.location_on,
                        title: 'Saved Addresses',
                        subtitle:
                            '${state.addresses.length} saved • ${state.gpsAddressLabel.isNotEmpty ? state.gpsAddressLabel : state.selectedLocation}',
                        onTap: () {
                          if (account != null) {
                            _manageAddresses();
                          } else {
                            _pickLocation();
                          }
                        },
                      ),
                      const Divider(height: 1),
                      _ProfileRow(
                        icon: Icons.receipt_long,
                        title: 'Order History',
                        subtitle: '${state.orders.length} orders',
                        onTap: () => context.go('/orders'),
                      ),
                      const Divider(height: 1),
                      _ProfileRow(
                        icon: Icons.feedback,
                        title: 'Customer Reviews',
                        subtitle: 'Private feedback sent to BFC Super Admin',
                        onTap: () => context.push('/reviews'),
                      ),
                      const Divider(height: 1),
                      _ProfileRow(
                        icon: Icons.help_outline,
                        title: 'Help & Support',
                        subtitle: 'support@bfcpak.com • BFCpak.com',
                        onTap: () => ref
                            .read(appControllerProvider.notifier)
                            .showMessage(
                              'Support: support@bfcpak.com • BFCpak.com',
                            ),
                      ),
                      const Divider(height: 1),
                      _ProfileRow(
                        icon: Icons.architecture,
                        title: 'Backend & Blueprint Info',
                        subtitle: state.backendStatusLabel,
                        onTap: _showBlueprint,
                      ),
                    ],
                  ),
                ),
                if (account != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: BfcColors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: BfcColors.border),
                    ),
                    child: _ProfileRow(
                      icon: Icons.storefront,
                      title: 'Become a Partner Kitchen',
                      subtitle: state.onboardingRequests.isEmpty
                          ? 'Apply to join BFCpak.com as a merchant'
                          : 'Latest: ${state.onboardingRequests.first.kitchenName} (${state.onboardingRequests.first.status})',
                      onTap: () => context.push('/merchant/register'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await ref.read(appControllerProvider.notifier).logout();
                      if (context.mounted) context.go('/home');
                    },
                    icon: const Icon(Icons.logout, color: BfcColors.red),
                    label: const Text(
                      'Logout',
                      style: TextStyle(
                        color: BfcColors.red,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickLocation() async {
    await ref.read(appControllerProvider.notifier).captureCustomerLocation();
  }

  Future<void> _editProfile() async {
    final account = ref.read(appControllerProvider).account;
    if (account == null) return;
    final name = TextEditingController(text: account.fullName);
    final phone = TextEditingController(text: account.phone);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Full Name'),
            ),
            TextField(
              controller: phone,
              decoration: const InputDecoration(labelText: 'Phone Number'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await ref
          .read(appControllerProvider.notifier)
          .updateProfile(name.text, phone.text);
    }
  }

  Future<void> _manageAddresses() async {
    final label = TextEditingController(text: 'Home');
    final address = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (context) {
        return Consumer(
          builder: (context, ref, _) {
            final state = ref.watch(appControllerProvider);
            return AlertDialog(
              title: const Text('Saved Addresses'),
              content: SizedBox(
                width: 360,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in state.addresses)
                        ListTile(
                          title: Text(
                            item.isDefault
                                ? '${item.label} • Default'
                                : item.label,
                          ),
                          subtitle: Text('${item.fullAddress}, ${item.area}'),
                          trailing: Wrap(
                            children: [
                              if (!item.isDefault)
                                IconButton(
                                  onPressed: () => ref
                                      .read(appControllerProvider.notifier)
                                      .setDefaultAddress(item.id),
                                  icon: const Icon(
                                    Icons.star,
                                    color: BfcColors.orange,
                                  ),
                                ),
                              IconButton(
                                onPressed: () => ref
                                    .read(appControllerProvider.notifier)
                                    .deleteAddress(item.id),
                                icon: const Icon(
                                  Icons.delete,
                                  color: BfcColors.red,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Divider(),
                      Text('Add New (${state.selectedLocation})'),
                      TextField(
                        controller: label,
                        decoration: const InputDecoration(
                          labelText: 'Label (Home / Office)',
                        ),
                      ),
                      TextField(
                        controller: address,
                        decoration: const InputDecoration(
                          labelText: 'House, Street, Sector',
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => ref
                            .read(appControllerProvider.notifier)
                            .addAddress(label.text, address.text),
                        child: const Text('Save Address'),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showBlueprint() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('BFC Prototype & Flutter Blueprint'),
        content: const Text(
          'This Flutter app uses Firebase (bfc-pk-app) for instant visitor catalog, local cache, and push updates, and Supabase (cweyhahqcggeeujvxbwd) for Auth, cart sync, orders, and role-based routing (Customer, Merchant & Rider).\n\nThe menu appears immediately from cache or the Firebase public catalog, then refreshes from Supabase when live tables are available. Super Admin controls stay on a separate protected dashboard. No merchant supply prices are ever exposed to customers.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: BfcColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: BfcColors.red, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: BfcColors.mutedText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: BfcColors.mutedText),
          ],
        ),
      ),
    );
  }
}

class ReviewsScreen extends ConsumerStatefulWidget {
  const ReviewsScreen({super.key});

  @override
  ConsumerState<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends ConsumerState<ReviewsScreen> {
  final _comment = TextEditingController();
  int _tab = 0;
  int _rating = 5;
  List<Map<String, dynamic>> _merchants = const [];
  List<Map<String, dynamic>> _history = const [];
  String? _merchantId;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final repo = ref.read(bfcRepositoryProvider);
    if (!repo.isConfigured) return;
    try {
      final merchants = await repo.fetchReviewableMerchants();
      final history = await repo.fetchMyReviews();
      if (mounted) {
        setState(() {
          _merchants = merchants;
          _history = history;
          _merchantId = merchants.isEmpty
              ? null
              : '${merchants.first['merchant_id'] ?? merchants.first['id']}';
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(appControllerProvider).account;
    return Scaffold(
      backgroundColor: BfcColors.background,
      body: Column(
        children: [
          BfcTopAppBar(title: 'Customer Reviews', onBack: () => context.pop()),
          if (account == null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Text(
                    'Sign in to send private feedback',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Customer reviews are strictly private and visible only to you and BFC Super Admin.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  BfcPrimaryButton(
                    text: 'Sign In',
                    onClick: () => context.push('/login'),
                  ),
                ],
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: BfcColors.infoBlueSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Private feedback system: your review is sent securely to BFC Super Admin to improve kitchen quality. Reviews are never displayed publicly.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final entry in [
                        (0, 'Submit Feedback'),
                        (1, 'My Reviews (${_history.length})'),
                      ])
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _tab = entry.$1),
                            child: Container(
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _tab == entry.$1
                                    ? BfcColors.red
                                    : BfcColors.border.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                entry.$2,
                                style: TextStyle(
                                  color: _tab == entry.$1
                                      ? Colors.white
                                      : BfcColors.charcoal,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_tab == 0) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey(_merchantId),
                      initialValue: _merchantId,
                      items: [
                        for (final merchant in _merchants)
                          DropdownMenuItem(
                            value:
                                '${merchant['merchant_id'] ?? merchant['id']}',
                            child: Text(
                              '${merchant['public_display_label'] ?? merchant['name'] ?? 'Kitchen'}',
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() => _merchantId = value),
                      decoration: const InputDecoration(labelText: 'Kitchen'),
                    ),
                    Slider(
                      value: _rating.toDouble(),
                      min: 1,
                      max: 5,
                      divisions: 4,
                      label: '$_rating',
                      onChanged: (value) =>
                          setState(() => _rating = value.round()),
                    ),
                    TextField(
                      controller: _comment,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Private comment',
                      ),
                    ),
                    const SizedBox(height: 12),
                    BfcPrimaryButton(
                      text: 'Submit private review',
                      enabled: _merchantId != null,
                      onClick: () async {
                        try {
                          await ref
                              .read(bfcRepositoryProvider)
                              .submitCustomerReview(
                                merchantId: _merchantId!,
                                rating: _rating,
                                comment: _comment.text,
                              );
                          ref
                              .read(appControllerProvider.notifier)
                              .showMessage('Review submitted privately');
                          await _load();
                        } catch (error) {
                          ref
                              .read(appControllerProvider.notifier)
                              .showMessage('$error');
                        }
                      },
                    ),
                  ] else
                    for (final review in _history)
                      ListTile(
                        title: Text('${review['category'] ?? 'Review'}'),
                        subtitle: Text(
                          '${review['description'] ?? review['comment'] ?? ''}',
                        ),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifications = ref.watch(appControllerProvider).notifications;
    return Scaffold(
      backgroundColor: BfcColors.background,
      body: Column(
        children: [
          BfcTopAppBar(
            title: 'Notification Center',
            onBack: () => context.pop(),
            trailing: TextButton(
              onPressed: () => ref
                  .read(appControllerProvider.notifier)
                  .markNotificationsRead(),
              child: const Text('Mark all read'),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final item in notifications)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: BfcColors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: BfcColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(item.body),
                        Text(
                          item.timeAgo,
                          style: const TextStyle(
                            fontSize: 11,
                            color: BfcColors.orange,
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
    );
  }
}
