import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import '../customer/order_chat_dialog.dart';

class RiderDashboardScreen extends ConsumerStatefulWidget {
  const RiderDashboardScreen({super.key});

  @override
  ConsumerState<RiderDashboardScreen> createState() =>
      _RiderDashboardScreenState();
}

class _RiderDashboardScreenState extends ConsumerState<RiderDashboardScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(appControllerProvider.notifier).refreshRider(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final profile = state.riderProfile;
    return Scaffold(
      backgroundColor: BfcColors.background,
      body: SafeArea(
        child: Column(
          children: [
            Material(
              color: BfcColors.white,
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      backgroundColor: BfcColors.redSoft,
                      child: Icon(Icons.delivery_dining, color: BfcColors.red),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile?.fullName ??
                                state.account?.fullName ??
                                'BFC Rider',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            [
                              'Rider ID ${profile?.riderCode ?? 'RIDER'}',
                              if ((profile?.merchantId ??
                                      state.account?.merchantId ??
                                      '')
                                  .isNotEmpty)
                                'Merchant ID ${profile?.merchantId ?? state.account?.merchantId}',
                              if ((profile?.merchantName ?? '').isNotEmpty)
                                profile!.merchantName!,
                              if ((profile?.areaLabel ?? '').isNotEmpty)
                                profile!.areaLabel!,
                              if ((profile?.bikeNumber ?? '').isNotEmpty)
                                profile!.bikeNumber!,
                            ].join(' • '),
                            style: const TextStyle(
                              color: BfcColors.mutedText,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => ref
                          .read(appControllerProvider.notifier)
                          .refreshRider(),
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      onPressed: () async {
                        await ref.read(appControllerProvider.notifier).logout();
                        if (context.mounted) context.go('/home');
                      },
                      icon: const Icon(Icons.logout, color: BfcColors.red),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: BfcColors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: BfcColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile?.isOnline == true
                                    ? 'Online & Ready'
                                    : 'Offline',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: profile?.isOnline == true
                                      ? BfcColors.success
                                      : BfcColors.mutedText,
                                ),
                              ),
                              Text(
                                profile?.activeOrderId != null
                                    ? 'Active delivery in progress (complete before going offline)'
                                    : 'Toggle online to receive nearby delivery offers',
                                style: const TextStyle(
                                  color: BfcColors.mutedText,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: profile?.isOnline ?? false,
                          activeThumbColor: BfcColors.white,
                          activeTrackColor: BfcColors.success,
                          onChanged: (value) => ref
                              .read(appControllerProvider.notifier)
                              .toggleRiderOnline(value),
                        ),
                      ],
                    ),
                  ),
                  if (state.riderOffers.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Incoming Delivery Offers',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final offer in state.riderOffers)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: BfcColors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: BfcColors.orange.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '#${offer.orderCode}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Text(
                                  offer.codAmountPkr <= 0
                                      ? 'PREPAID • Collect Rs. 0'
                                      : 'COD ${formatPkr(offer.codAmountPkr)}',
                                  style: TextStyle(
                                    color: offer.codAmountPkr <= 0
                                        ? BfcColors.success
                                        : BfcColors.orange,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                            Text('Pickup: ${offer.pickupLabel}'),
                            Text(
                              'Dropoff: ${offer.dropoffShortAddress}, ${offer.dropoffArea}',
                              style: const TextStyle(
                                color: BfcColors.mutedText,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => ref
                                        .read(appControllerProvider.notifier)
                                        .declineOffer(offer.offerId),
                                    child: const Text('Decline'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: FilledButton(
                                    onPressed: () => ref
                                        .read(appControllerProvider.notifier)
                                        .acceptOffer(offer.offerId),
                                    child: const Text('Accept'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'My Deliveries',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                  const SizedBox(height: 8),
                  if (state.riderOrders.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(
                            Icons.delivery_dining,
                            size: 44,
                            color: BfcColors.mutedText,
                          ),
                          Text(
                            'No assigned deliveries',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Accepted offers will show pickup and dropoff steps here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: BfcColors.mutedText),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final order in state.riderOrders)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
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
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Text(
                                  order.status.label,
                                  style: TextStyle(
                                    color: order.isActive
                                        ? BfcColors.red
                                        : BfcColors.success,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            Text(order.deliveryAddress),
                            Text(
                              '${order.paymentMethod}: ${formatPkr(order.totalPkr)} • ${order.paymentStatus.replaceAll('_', ' ')} • ${order.contactPhone}',
                              style: const TextStyle(
                                color: BfcColors.mutedText,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (order.dbOrderUuid != null && order.isActive)
                              switch (order.status) {
                                OrderStatus.riderAssigned => FilledButton(
                                  onPressed: () => ref
                                      .read(appControllerProvider.notifier)
                                      .riderAction(
                                        order.dbOrderUuid!,
                                        'PICKED_UP',
                                      ),
                                  child: const Text('Confirm Picked Up'),
                                ),
                                OrderStatus.pickedUp => FilledButton(
                                  onPressed: () => ref
                                      .read(appControllerProvider.notifier)
                                      .riderAction(
                                        order.dbOrderUuid!,
                                        'ON_THE_WAY',
                                      ),
                                  child: const Text(
                                    'Start Delivery (On the Way)',
                                  ),
                                ),
                                OrderStatus.onTheWay => Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: () => showOrderChatDialog(
                                          context,
                                          ref,
                                          order.dbOrderUuid!,
                                          order.orderId,
                                        ),
                                        child: const Text('Chat'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: FilledButton(
                                        onPressed: () => ref
                                            .read(
                                              appControllerProvider.notifier,
                                            )
                                            .riderAction(
                                              order.dbOrderUuid!,
                                              'DELIVERED',
                                            ),
                                        child: const Text('Mark Delivered'),
                                      ),
                                    ),
                                  ],
                                ),
                                _ => const SizedBox.shrink(),
                              }
                            else if (order.dbOrderUuid != null &&
                                order.status == OrderStatus.delivered &&
                                order.paymentMethod == 'Cash on Delivery' &&
                                {
                                  'PENDING',
                                  'PARTIAL',
                                  'FAILED',
                                  'DISPUTED',
                                }.contains(order.paymentStatus))
                              FilledButton(
                                onPressed: () => _recordCod(order),
                                child: const Text('Record COD Cash Collection'),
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
    );
  }

  Future<void> _recordCod(CustomerOrder order) async {
    final amount = TextEditingController();
    final notes = TextEditingController();
    var outcome = 'FULL';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Record COD Cash Outcome'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Order #${order.orderId}\nExpected: ${formatPkr(order.totalPkr)}. Enter actual cash received (never assumed automatically).',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final option in const [
                        'FULL',
                        'PARTIAL',
                        'NONE',
                        'DISPUTED',
                      ])
                        ChoiceChip(
                          label: Text(option),
                          selected: outcome == option,
                          onSelected: (_) {
                            setState(() {
                              outcome = option;
                              if (option == 'NONE') amount.text = '0';
                            });
                          },
                        ),
                    ],
                  ),
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Actual Cash Collected (PKR)',
                    ),
                  ),
                  TextField(
                    controller: notes,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                    ),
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
                  child: const Text('Save Cash Record'),
                ),
              ],
            );
          },
        );
      },
    );
    final parsed = int.tryParse(amount.text);
    if (saved == true && parsed != null && order.dbOrderUuid != null) {
      await ref
          .read(appControllerProvider.notifier)
          .recordCod(
            order.dbOrderUuid!,
            parsed,
            outcome: outcome,
            notes: notes.text.trim(),
          );
    }
  }
}
