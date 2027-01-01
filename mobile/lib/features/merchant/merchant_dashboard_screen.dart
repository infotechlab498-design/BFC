import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/food_image.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import '../../state/app_state.dart';
import '../admin/admin_widgets.dart';
import 'merchant_add_area_dialog.dart';
import 'merchant_product_dialog.dart';

class MerchantDashboardScreen extends ConsumerStatefulWidget {
  const MerchantDashboardScreen({super.key});

  @override
  ConsumerState<MerchantDashboardScreen> createState() =>
      _MerchantDashboardScreenState();
}

class _MerchantDashboardScreenState
    extends ConsumerState<MerchantDashboardScreen> {
  int _tab = 0;
  static const _tabs = [
    'Orders',
    'Supply',
    'Products',
    'Deals',
    'Riders',
    'Areas',
    'Payouts',
    'Feedback',
  ];

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(appControllerProvider.notifier).refreshMerchant(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.fromContext(context);
    final profile = state.merchantProfile;
    final unack = state.merchantOrders
        .where(
          (order) =>
              order.status == OrderStatus.placed && !order.unpaidRiskFlag,
        )
        .toList();
    final locked = profile == null || !profile.isApproved;
    final isLiveOpen = profile?.isOpenNow ?? profile?.acceptingOrders ?? false;
    final statusHeadline = locked
        ? (profile?.status == 'REJECTED'
              ? 'Application Rejected'
              : 'Awaiting Super Admin Approval')
        : profile.scheduleConfigured == false
        ? 'Schedule Not Configured'
        : isLiveOpen
        ? 'Accepting Orders'
        : 'Kitchen Closed';

    return Scaffold(
      backgroundColor: BfcColors.background,
      body: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  Material(
                    color: BfcColors.white,
                    elevation: 2,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: resp.isShort ? 4 : 10,
                      ),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: BfcColors.redSoft,
                            child: Icon(Icons.storefront, color: BfcColors.red),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  profile?.publicDisplayLabel ??
                                      'Merchant Portal',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (!resp.isShort)
                                  Text(
                                    [
                                      profile?.name ??
                                          state.account?.fullName ??
                                          'BFC Partner Kitchen',
                                      if ((profile?.id ??
                                              state.account?.merchantId ??
                                              '')
                                          .isNotEmpty)
                                        'ID ${profile?.id ?? state.account?.merchantId}',
                                    ].join(' • '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: BfcColors.mutedText,
                                      fontSize: 11,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (resp.isShort)
                            IconButton(
                              onPressed: locked
                                  ? null
                                  : () =>
                                        context.push('/merchant/availability'),
                              icon: const Icon(
                                Icons.access_time,
                                color: BfcColors.red,
                              ),
                            ),
                          IconButton(
                            onPressed: () => context.push('/notifications'),
                            icon: Badge(
                              isLabelVisible: state.unreadNotifications > 0,
                              label: Text('${state.unreadNotifications}'),
                              child: const Icon(Icons.notifications),
                            ),
                          ),
                          IconButton(
                            onPressed: () => ref
                                .read(appControllerProvider.notifier)
                                .refreshMerchant(),
                            icon: const Icon(Icons.refresh),
                          ),
                          IconButton(
                            onPressed: () async {
                              await ref
                                  .read(appControllerProvider.notifier)
                                  .logout();
                              if (context.mounted) context.go('/home');
                            },
                            icon: const Icon(
                              Icons.logout,
                              color: BfcColors.red,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      resp.isShort ? 6 : 12,
                      14,
                      8,
                    ),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: resp.isShort ? 8 : 12,
                      ),
                      decoration: BoxDecoration(
                        color: BfcColors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: BfcColors.border),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      statusHeadline,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: isLiveOpen
                                            ? BfcColors.success
                                            : BfcColors.red,
                                      ),
                                    ),
                                    if (!resp.isShort)
                                      Text(
                                        'Avg prep: ${profile?.avgPrepMinutes ?? 25} min • ${state.merchantOrders.where((order) => order.isActive).length} active orders',
                                        style: const TextStyle(
                                          color: BfcColors.mutedText,
                                          fontSize: 11,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: !locked && profile.acceptingOrders,
                                activeThumbColor: BfcColors.white,
                                activeTrackColor: BfcColors.success,
                                onChanged: locked
                                    ? null
                                    : (value) => ref
                                          .read(appControllerProvider.notifier)
                                          .setMerchantAccepting(value),
                              ),
                            ],
                          ),
                          if (!resp.isShort) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: locked
                                  ? null
                                  : () =>
                                        context.push('/merchant/availability'),
                              icon: const Icon(
                                Icons.access_time,
                                color: BfcColors.red,
                              ),
                              label: const Text(
                                'Shop Timings, Holidays & Pause Controls',
                                style: TextStyle(
                                  color: BfcColors.red,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (locked)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      child: Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(resp.isShort ? 8 : 12),
                        decoration: BoxDecoration(
                          color: BfcColors.redSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: BfcColors.red.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          profile?.status == 'REJECTED'
                              ? 'Super Admin rejected this kitchen application. Dashboard actions stay locked.'
                              : 'Your business details are waiting for Super Admin verification. You can view this dashboard, and orders, products, riders, and other actions stay locked until approval.',
                          maxLines: resp.isShort ? 2 : 4,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  if (!locked && unack.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: BfcColors.redSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: BfcColors.red.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.notifications_active,
                              color: BfcColors.red,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${unack.length} New Dispatched Order(s) Awaiting Acceptance',
                                    style: const TextStyle(
                                      color: BfcColors.red,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Tap Accept on #${unack.first.orderId} immediately to begin preparation.',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            if (unack.first.dbOrderUuid != null)
                              FilledButton(
                                onPressed: () => ref
                                    .read(appControllerProvider.notifier)
                                    .merchantAction(
                                      unack.first.dbOrderUuid!,
                                      'ACCEPT',
                                    ),
                                child: const Text('Accept'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: BfcColors.border.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < _tabs.length; i++)
                              InkWell(
                                onTap: () => setState(() => _tab = i),
                                child: Container(
                                  height: 48,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _tab == i
                                        ? BfcColors.red
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _tabs[i],
                                    style: TextStyle(
                                      color: _tab == i
                                          ? Colors.white
                                          : BfcColors.charcoal,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: resp.isShort ? 6 : 10),
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: locked,
                      child: switch (_tab) {
                        1 => _supply(state),
                        2 => _products(state),
                        3 => _deals(state),
                        4 => _riders(state),
                        5 => _areas(state),
                        6 => _payouts(state.merchantPayouts),
                        7 => _feedback(state.merchantInstructions),
                        _ => _orders(state.merchantOrders),
                      },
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

  Widget _orders(List<CustomerOrder> orders) {
    if (orders.isEmpty) {
      return const _EmptyRole(
        icon: Icons.receipt_long,
        title: 'No kitchen orders yet',
        body: 'Incoming orders assigned to your kitchen will appear here.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
      itemCount: orders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final order = orders[index];
        final uuid = order.dbOrderUuid;
        final blocked = order.unpaidRiskFlag;
        return InkWell(
          onTap: () => context.push('/merchant/orders/${order.orderId}'),
          borderRadius: BorderRadius.circular(16),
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
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      order.status.label,
                      style: TextStyle(
                        color: order.isActive
                            ? BfcColors.orange
                            : BfcColors.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                if (order.unpaidRiskFlag)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(vertical: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: BfcColors.redSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      order.provisionalMerchantWarning ?? 'DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION',
                      style: const TextStyle(
                        color: BfcColors.red,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                Text(
                  order.items
                      .map(
                        (item) =>
                            '${item.quantity}× ${item.name} (${item.optionDisplayLabel})',
                      )
                      .join(', '),
                ),
                Text(
                  '${order.deliveryAddress} • ${order.createdAtLabel}',
                  style: const TextStyle(
                    color: BfcColors.mutedText,
                    fontSize: 12,
                  ),
                ),
                if (uuid != null) ...[
                  const SizedBox(height: 8),
                  if (order.status == OrderStatus.placed)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => ref
                                .read(appControllerProvider.notifier)
                                .merchantAction(uuid, 'REJECT'),
                            child: const Text('Reject'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: blocked
                                ? null
                                : () => ref
                                      .read(appControllerProvider.notifier)
                                      .merchantAction(uuid, 'ACCEPT'),
                            child: Text(blocked ? 'Payment Pending' : 'Accept'),
                          ),
                        ),
                      ],
                    )
                  else if (order.status == OrderStatus.merchantAccepted)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => ref
                                .read(appControllerProvider.notifier)
                                .merchantAction(uuid, 'REJECT'),
                            child: const Text('Reject'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: blocked
                                ? null
                                : () => ref
                                      .read(appControllerProvider.notifier)
                                      .merchantAction(uuid, 'START_PREPARING'),
                            child: const Text('Start Prep'),
                          ),
                        ),
                      ],
                    )
                  else if (order.status == OrderStatus.preparing)
                    FilledButton(
                      onPressed: blocked
                          ? null
                          : () => ref
                                .read(appControllerProvider.notifier)
                                .merchantAction(uuid, 'MARK_READY'),
                      child: const Text('Mark Ready & Dispatch Rider'),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _supply(AppState state) {
    final items = state.merchantProducts;
    if (items.isEmpty) {
      return const _EmptyRole(
        icon: Icons.inventory_2,
        title: 'No kitchen products yet',
        body: 'Add your own products and prices. Supply prices appear here after Super Admin approval.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = items[index];
        final priceLine = [
          if (item.approvedStandardPkr != null)
            'Std: ${formatPkr(item.approvedStandardPkr!)}',
          if (item.approvedHalfPkr != null)
            'Half: ${formatPkr(item.approvedHalfPkr!)}',
          if (item.approvedFullPkr != null)
            'Full: ${formatPkr(item.approvedFullPkr!)}',
        ].join('  ');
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
              Text(
                item.productName,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                priceLine.isEmpty ? 'Awaiting approval' : priceLine,
                style: const TextStyle(
                  color: BfcColors.mutedText,
                  fontSize: 12,
                ),
              ),
              if (item.hasPendingPriceChange)
                const Text(
                  'Review Pending',
                  style: TextStyle(
                    color: BfcColors.orange,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => ref
                          .read(appControllerProvider.notifier)
                          .submitSupplyPrice(
                            productId: item.productId,
                            outOfStock: !item.isOutOfStockToday,
                          ),
                      child: Text(
                        item.isOutOfStockToday
                            ? 'Mark In Stock'
                            : 'Mark Out Today',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _proposePrice(item),
                      child: const Text('Propose Price'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _proposePrice(MerchantProductPrice item) async {
    final std = TextEditingController(
      text: item.approvedStandardPkr?.toString() ?? '',
    );
    final half = TextEditingController(
      text: item.approvedHalfPkr?.toString() ?? '',
    );
    final full = TextEditingController(
      text: item.approvedFullPkr?.toString() ?? '',
    );
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Propose Supply Price'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${item.productName}\nYour live approved price remains active until Admin approves this update.',
            ),
            TextField(
              controller: std,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Standard Supply (PKR)',
              ),
            ),
            if (item.approvedHalfPkr != null ||
                item.approvedFullPkr != null) ...[
              TextField(
                controller: half,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Half Supply (PKR)',
                ),
              ),
              TextField(
                controller: full,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Full Supply (PKR)',
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit for Review'),
          ),
        ],
      ),
    );
    if (submitted == true) {
      await ref
          .read(appControllerProvider.notifier)
          .submitSupplyPrice(
            productId: item.productId,
            standardPkr: int.tryParse(std.text),
            halfPkr: int.tryParse(half.text),
            fullPkr: int.tryParse(full.text),
          );
    }
  }

  Widget _deals(AppState state) {
    final deals = state.merchantDeals;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'My Deals & Bundles',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    "Enter your kitchen's base deal price and delivery area. Super Admin approves before customers see it.",
                    style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => context.push('/merchant/deals/new'),
              icon: const Icon(Icons.add),
              label: const Text('New Deal'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (deals.isEmpty)
          const _EmptyRole(
            icon: Icons.local_offer,
            title: 'No deals created yet',
            body: 'Create combo deals to feature your kitchen in area promotions.',
          )
        else
          for (final deal in deals)
            SwitchListTile(
              title: Text(deal.title),
              subtitle: Text(
                '${deal.status} • ${formatPkr(deal.customerPricePkr)}',
              ),
              value: !deal.isPaused,
              onChanged: (value) async {
                await ref
                    .read(bfcRepositoryProvider)
                    .toggleMerchantDealPause(deal.id, !value);
                await ref
                    .read(appControllerProvider.notifier)
                    .refreshMerchant();
              },
            ),
      ],
    );
  }

  Widget _products(AppState state) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'My Products',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Only this kitchen’s products appear here. Add your own title, price, and photo. Super Admin approval publishes the product.',
                    style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => _editProduct(state),
              icon: const Icon(Icons.add),
              label: const Text('Add Product'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (state.merchantCatalog.isEmpty)
          const _EmptyRole(
            icon: Icons.restaurant_menu,
            title: 'No kitchen products yet',
            body: 'Add a product with your price and photo. Customers see it after Super Admin approval.',
          )
        else
          for (final product in state.merchantCatalog)
            Card(
              child: ListTile(
                leading: SizedBox(
                  width: 52,
                  height: 52,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: FoodImage(
                      visualKind: product.categoryId,
                      imageUrl: product.imageUrl,
                    ),
                  ),
                ),
                title: Text(product.title),
                subtitle: Text(
                  '${formatPkr(product.pricePkr)} • ${_productStatusLabel(product)} • ${product.variants.isEmpty ? 'No variants' : product.variants.map((item) => '${item.name} ${formatPkr(item.pricePkr)}').join(', ')}',
                ),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    IconButton(
                      tooltip: 'Edit product',
                      onPressed: () => _editProduct(state, product),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: product.isActive
                          ? 'Hide product'
                          : 'Show product',
                      onPressed: () => _run(() async {
                        await ref
                            .read(bfcRepositoryProvider)
                            .setMerchantCatalogProductActive(
                              product.id,
                              !product.isActive,
                            );
                      }),
                      icon: Icon(
                        product.isActive
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _riders(AppState state) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'My Riders',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Share your merchant ID ${state.merchantProfile?.id ?? state.account?.merchantId ?? ''} and the rider ID allocated at registration. Riders cannot receive orders until that ID is allocated.',
                    style: const TextStyle(
                      color: BfcColors.mutedText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => _editRider(state),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add Rider'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (state.merchantRiders.isEmpty)
          const _EmptyRole(
            icon: Icons.delivery_dining,
            title: 'No riders yet',
            body: 'Add a rider with phone, email, area, bike number, and CNIC.',
          )
        else
          for (final rider in state.merchantRiders)
            Card(
              child: ListTile(
                title: Text(rider.fullName),
                subtitle: Text(
                  'Rider ID ${rider.riderCode.isEmpty ? 'Not allocated' : rider.riderCode} • ${rider.status}\n${rider.email} • ${rider.phone}\n${rider.areaLabel ?? 'No area'} • ${rider.bikeNumber}',
                ),
                isThreeLine: true,
                trailing: Wrap(
                  children: [
                    IconButton(
                      tooltip: 'Edit rider',
                      onPressed: () => _editRider(state, rider),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: rider.isActive
                          ? 'Disable rider'
                          : 'Enable rider',
                      onPressed: () => _run(() async {
                        await ref
                            .read(bfcRepositoryProvider)
                            .setMerchantRiderStatus(
                              rider.id,
                              rider.isActive ? 'SUSPENDED' : 'ACTIVE',
                            );
                      }),
                      icon: Icon(
                        rider.isActive
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove rider',
                      onPressed: () => _removeRider(rider),
                      icon: const Icon(
                        Icons.delete_outline,
                        color: BfcColors.red,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _areas(AppState state) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Delivery Areas',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Select every area this kitchen will deliver to. Each kitchen keeps its own radius, even when another kitchen covers the same area.',
                    style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => _addDeliveryArea(state),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Add area'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (state.merchantAreas.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Text(
              'No delivery areas are listed yet. Add the first area this kitchen will serve.',
              style: TextStyle(color: BfcColors.mutedText),
            ),
          )
        else
          for (final area in state.merchantAreas)
            MerchantAreaCoverageTile(
              area: area,
              onEditRadius: () => _editAreaRadius(area),
              onSelected: (selectedValue) {
                final selected = [
                  for (final item in state.merchantAreas)
                    if (item.id == area.id ? selectedValue : item.selected)
                      item.id,
                ];
                _run(() async {
                  await ref
                      .read(bfcRepositoryProvider)
                      .saveMerchantDeliveryAreas(selected);
                  ref
                      .read(appControllerProvider.notifier)
                      .showMessage('Delivery areas saved.');
                });
              },
            ),
      ],
    );
  }

  Future<void> _editAreaRadius(MerchantDeliveryAreaChoice area) async {
    final radius = await promptMerchantAreaRadius(
      context,
      areaLabel: area.label,
      initialRadiusKm: area.radiusKm ?? 7,
    );
    if (radius == null || !mounted) return;
    try {
      await ref
          .read(bfcRepositoryProvider)
          .saveMerchantAreaRadius(areaId: area.id, radiusKm: radius);
      await ref.read(appControllerProvider.notifier).refreshMerchant();
      if (!mounted) return;
      ref
          .read(appControllerProvider.notifier)
          .showMessage(
            'This kitchen now delivers within ${radius.toStringAsFixed(1)} km in ${area.label}.',
          );
    } catch (error) {
      if (!mounted) return;
      ref
          .read(appControllerProvider.notifier)
          .showMessage(merchantAreaFriendlyError(error));
    }
  }

  Future<void> _addDeliveryArea(AppState state) async {
    final draft = await promptMerchantAddAreaForm(
      context,
      initialCity: cityFromMerchantAddress(
        state.merchantProfile?.address ?? '',
      ),
      shopLatitude: state.merchantProfile?.lat,
      shopLongitude: state.merchantProfile?.lng,
      shopAddress: state.merchantProfile?.address ?? '',
      initialRadiusKm: state.merchantProfile?.maxDeliveryRadiusKm ?? 7,
    );
    if (draft == null || !mounted) return;
    try {
      final repo = ref.read(bfcRepositoryProvider);
      final created = await repo.createMerchantDeliveryArea(
        name: draft.name,
        city: draft.city,
        displayLabel: draft.displayLabel,
        latitude: draft.latitude,
        longitude: draft.longitude,
        radiusKm: draft.radiusKm,
      );
      final shopLat =
          draft.shopLatitude ??
          (draft.usedShopLocation ? draft.latitude : null);
      final shopLng =
          draft.shopLongitude ??
          (draft.usedShopLocation ? draft.longitude : null);
      if (shopLat != null && shopLng != null) {
        await repo.updateMerchantShopCoverage(
          latitude: shopLat,
          longitude: shopLng,
        );
      }
      await ref.read(appControllerProvider.notifier).refreshMerchant();
      if (!mounted) return;
      final reused = created['reused'] == true;
      final id = '${created['id'] ?? ''}';
      ref
          .read(appControllerProvider.notifier)
          .showMessage(
            reused
                ? 'This area already exists. It is now enabled for your kitchen.'
                : 'Delivery area added${id.isEmpty ? '' : ' as $id'}.',
          );
    } catch (error) {
      if (!mounted) return;
      ref
          .read(appControllerProvider.notifier)
          .showMessage(merchantAreaFriendlyError(error));
    }
  }

  Future<void> _editRider(AppState state, [MerchantRiderAccount? rider]) async {
    final areas = state.merchantAreas;
    final form = await promptAdminForm(
      context,
      title: rider == null ? 'Add Rider' : 'Edit Rider',
      fields: [
        AdminFormField(
          key: 'full_name',
          label: 'Name',
          initial: rider?.fullName ?? '',
        ),
        AdminFormField(
          key: 'phone',
          label: 'Phone number',
          initial: rider?.phone ?? '',
        ),
        AdminFormField(
          key: 'email',
          label: 'Email',
          initial: rider?.email ?? '',
        ),
        AdminFormField(
          key: 'password',
          label: rider == null ? 'Password' : 'New password',
          obscure: true,
          passwordRules: true,
          passwordOptional: rider != null,
        ),
        AdminFormField(
          key: 'area_id',
          label: areas.isEmpty
              ? 'Area id'
              : 'Area id (${areas.map((area) => '${area.id}=${area.label}').join(', ')})',
          initial:
              rider?.areaId ??
              areas
                  .where((area) => area.selected)
                  .map((area) => area.id)
                  .firstOrNull ??
              (areas.isEmpty ? '' : areas.first.id),
        ),
        AdminFormField(
          key: 'merchant_id',
          label: 'Merchant ID',
          initial: state.merchantProfile?.id ?? state.account?.merchantId ?? '',
          readOnly: true,
        ),
        AdminFormField(
          key: 'merchant_name',
          label: 'Merchant name',
          initial: state.merchantProfile?.name ?? '',
          readOnly: true,
        ),
        AdminFormField(
          key: 'rider_code',
          label: rider == null
              ? 'Rider ID (leave blank to allocate automatically)'
              : 'Rider ID',
          initial: rider?.riderCode ?? '',
          readOnly: rider != null,
        ),
        AdminFormField(
          key: 'bike_number',
          label: 'Bike number',
          initial: rider?.bikeNumber ?? '',
        ),
        AdminFormField(
          key: 'cnic',
          label: 'CNIC number',
          initial: rider?.cnic ?? '',
        ),
      ],
    );
    if (form == null || !mounted) return;
    final password = form['password'] ?? '';
    if (rider == null &&
        (password.length < 8 ||
            !password.contains(RegExp(r'[A-Za-z]')) ||
            !password.contains(RegExp(r'[0-9]')))) {
      ref
          .read(appControllerProvider.notifier)
          .showMessage(
            'Password must be at least 8 characters and include a letter and a number.',
          );
      return;
    }
    final areaId = (form['area_id'] ?? '').trim().isNotEmpty
        ? form['area_id']!.trim()
        : (areas
                  .where((area) => area.selected)
                  .map((area) => area.id)
                  .firstOrNull ??
              (areas.isEmpty ? '' : areas.first.id));
    if (areaId.isEmpty) {
      ref
          .read(appControllerProvider.notifier)
          .showMessage(
            'Add or enable a delivery area for this kitchen before creating a rider.',
          );
      return;
    }
    await _run(() async {
      final payload = {
        'full_name': form['full_name'],
        'phone': form['phone'],
        'email': form['email'],
        'password': password,
        'area_id': areaId,
        'bike_number': form['bike_number'],
        'cnic': form['cnic'],
        if ((form['rider_code'] ?? '').trim().isNotEmpty)
          'rider_code': form['rider_code']!.trim(),
        if (rider != null) 'rider_id': rider.id,
      };
      if (rider == null) {
        final created = await ref
            .read(bfcRepositoryProvider)
            .createMerchantRider(payload);
        if (!mounted) return;
        await showRiderCredentials(
          context,
          merchantId:
              '${created['merchant_id'] ?? state.merchantProfile?.id ?? state.account?.merchantId ?? ''}',
          riderCode: '${created['rider_code'] ?? form['rider_code'] ?? ''}',
          email: '${created['email'] ?? form['email']}',
          password: password,
        );
      } else {
        await ref.read(bfcRepositoryProvider).updateMerchantRider(payload);
      }
    });
  }

  Future<void> _removeRider(MerchantRiderAccount rider) async {
    final ok = await confirmAdminAction(
      context,
      title: 'Remove rider',
      message: '${rider.fullName} will no longer be able to sign in.',
      confirmLabel: 'Remove',
    );
    if (!ok) return;
    await _run(() async {
      await ref.read(bfcRepositoryProvider).removeMerchantRider(rider.id);
    });
  }

  String _productStatusLabel(MerchantCatalogProduct product) {
    if (product.approvalStatus == 'REJECTED') return 'Rejected';
    if (product.approvalStatus != 'APPROVED' || product.hasPendingPriceChange) {
      return 'Awaiting approval';
    }
    return product.isActive ? 'Live' : 'Hidden';
  }

  Future<void> _editProduct(
    AppState state, [
    MerchantCatalogProduct? product,
  ]) async {
    final draft = await showMerchantProductDialog(context, product: product);
    if (draft == null || !mounted) return;
    final merchantId = state.account?.merchantId;
    if (merchantId == null) return;
    String? imageUrl = draft.imageUrl ?? product?.imageUrl;
    if (draft.imageBytes != null) {
      try {
        imageUrl = await ref
            .read(bfcRepositoryProvider)
            .uploadMerchantProductImage(
              merchantId: merchantId,
              bytes: Uint8List.fromList(draft.imageBytes!),
            );
      } catch (error) {
        ref.read(appControllerProvider.notifier).showMessage('$error');
        return;
      }
    }
    await _run(() async {
      await ref.read(bfcRepositoryProvider).saveMerchantCatalogProduct({
        if (product != null) 'product_id': product.id,
        'title': draft.title,
        'description': draft.description,
        'price_pkr': draft.pricePkr,
        'category_id': draft.categoryId,
        'image_url': imageUrl,
        'variants': [
          for (final variant in draft.variants)
            {
              if (variant.id != null) 'id': variant.id,
              'name': variant.name,
              'price_pkr': variant.pricePkr,
              'size_measurement': variant.sizeMeasurement,
            },
        ],
        'option_config': draft.optionConfig.toJson(),
      });
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await ref.read(appControllerProvider.notifier).refreshMerchant();
    } catch (error) {
      ref.read(appControllerProvider.notifier).showMessage('$error');
    }
  }

  Widget _payouts(List<MerchantPayoutSummary> payouts) {
    if (payouts.isEmpty) {
      return const _EmptyRole(
        icon: Icons.account_balance_wallet,
        title: 'No payout records yet',
        body: 'Finalized kitchen earnings appear here after order delivery.',
      );
    }
    final total = payouts.fold<int>(
      0,
      (sum, item) => sum + item.netMerchantPayoutPkr,
    );
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: BfcColors.successSoft,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Recent Payout Total',
                style: TextStyle(color: BfcColors.success),
              ),
              Text(
                formatPkr(total),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final payout in payouts)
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
                    Expanded(child: Text('#${payout.orderCode}')),
                    Text(
                      formatPkr(payout.netMerchantPayoutPkr),
                      style: const TextStyle(
                        color: BfcColors.success,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Text(
                  'Supply: ${formatPkr(payout.totalSupplyCostPkr)} • Promo Share: ${formatPkr(payout.merchantPromoSharePkr)}',
                  style: const TextStyle(
                    color: BfcColors.mutedText,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '${payout.commissionStatus} • ${payout.createdAtLabel}',
                  style: const TextStyle(
                    color: BfcColors.mutedText,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _feedback(List<MerchantImprovementInstruction> instructions) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: BfcColors.infoBlueSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'Only improvement instructions issued to your kitchen by BFC Super Admin are displayed here.',
          ),
        ),
        const SizedBox(height: 12),
        if (instructions.isEmpty)
          const _EmptyRole(
            icon: Icons.assignment_turned_in,
            title: 'No improvement instructions',
            body: 'Any quality or service instructions from BFC Super Admin will appear here.',
          )
        else
          for (final instruction in instructions)
            ListTile(
              title: Text(instruction.title),
              subtitle: Text('${instruction.status} • ${instruction.body}'),
              trailing: TextButton(
                onPressed: () => _respond(instruction),
                child: const Text('Respond'),
              ),
            ),
        OutlinedButton(
          onPressed: () =>
              ref.read(appControllerProvider.notifier).refreshMerchant(),
          child: const Text('Refresh Feedback'),
        ),
      ],
    );
  }

  Future<void> _respond(MerchantImprovementInstruction instruction) async {
    final action = TextEditingController(text: instruction.correctiveAction);
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(instruction.title),
        content: TextField(
          controller: action,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Corrective action'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (submitted == true) {
      await ref
          .read(appControllerProvider.notifier)
          .respondToInstruction(
            instructionId: instruction.id,
            status: 'IN_PROGRESS',
            correctiveAction: action.text,
          );
    }
  }
}

class _EmptyRole extends StatelessWidget {
  const _EmptyRole({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: BfcColors.mutedText),
          const SizedBox(height: 8),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(color: BfcColors.mutedText),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight) return content;
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [content],
            ),
          ),
        );
      },
    );
  }
}
