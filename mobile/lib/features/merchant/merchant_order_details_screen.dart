import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/orders/merchant_customer_contact.dart';
import '../../core/orders/merchant_order_receipt.dart';
import '../../core/payments/external_payment_launcher.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/food_image.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';

class MerchantOrderDetailsScreen extends ConsumerStatefulWidget {
  const MerchantOrderDetailsScreen({super.key, required this.orderCode});

  final String orderCode;

  @override
  ConsumerState<MerchantOrderDetailsScreen> createState() =>
      _MerchantOrderDetailsScreenState();
}

class _MerchantOrderDetailsScreenState
    extends ConsumerState<MerchantOrderDetailsScreen> {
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
    CustomerOrder? order;
    for (final item in state.merchantOrders) {
      if (item.orderId == widget.orderCode ||
          item.dbOrderUuid == widget.orderCode) {
        order = item;
        break;
      }
    }
    final merchantName =
        state.merchantProfile?.publicDisplayLabel ??
        state.merchantProfile?.name ??
        'BFC Partner Kitchen';

    return Scaffold(
      backgroundColor: const Color(0xFFFFF1F2),
      body: Column(
        children: [
          _Header(
            unread: state.unreadNotifications,
            onMenu: () => context.go('/merchant'),
            onBell: () => context.push('/notifications'),
          ),
          _TitleBar(onBack: () => context.go('/merchant')),
          Expanded(
            child: order == null
                ? const Center(
                    child: Text('This order is not available for your kitchen.'),
                  )
                : _DetailsBody(order: order, merchantName: merchantName),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.unread,
    required this.onMenu,
    required this.onBell,
  });

  final int unread;
  final VoidCallback onMenu;
  final VoidCallback onBell;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: BfcColors.red,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              IconButton(
                onPressed: onMenu,
                icon: const Icon(Icons.menu, color: Colors.white),
              ),
              const CircleAvatar(
                backgroundColor: Colors.white,
                child: Icon(Icons.restaurant, color: BfcColors.red),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BFC',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                      ),
                    ),
                    Text(
                      'Partner Kitchen',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onBell,
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text('$unread'),
                  child: const Icon(Icons.notifications, color: Colors.white),
                ),
              ),
              const Icon(Icons.storefront, color: Colors.white),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back, color: BfcColors.red),
          ),
          const Expanded(
            child: Text(
              'Order Details',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
            ),
          ),
          const Text(
            'Incoming Orders  >  Order Details',
            style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _DetailsBody extends ConsumerWidget {
  const _DetailsBody({required this.order, required this.merchantName});

  final CustomerOrder order;
  final String merchantName;

  bool get _unpaid =>
      order.unpaidRiskFlag ||
      order.isWaitingForPaymentVerification ||
      order.status == OrderStatus.awaitingPayment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = BfcResponsive.fromContext(context).useTwoPane;
    final left = Column(
      children: [
        _OrderHeaderCard(order: order),
        const SizedBox(height: 12),
        _ItemsCard(order: order),
        const SizedBox(height: 12),
        _TimelineCard(order: order),
        const SizedBox(height: 12),
        _KitchenActions(order: order),
      ],
    );
    final right = Column(
      children: [
        _CustomerCard(order: order),
        const SizedBox(height: 12),
        _InfoCard(order: order, merchantName: merchantName),
        const SizedBox(height: 12),
        _PaymentCard(order: order, merchantName: merchantName, unpaid: _unpaid),
      ],
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(
        BfcResponsive.fromContext(context).horizontalPadding,
        12,
        BfcResponsive.fromContext(context).horizontalPadding,
        24,
      ),
      children: [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: left),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: right),
            ],
          )
        else ...[
          left,
          const SizedBox(height: 12),
          right,
        ],
        const SizedBox(height: 16),
        _SupportBar(
          supportNumber: ref.watch(appControllerProvider).supportWhatsAppNumber,
          onClose: () => context.go('/merchant'),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFE1E5)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _OrderHeaderCard extends StatelessWidget {
  const _OrderHeaderCard({required this.order});

  final CustomerOrder order;

  @override
  Widget build(BuildContext context) {
    final pendingPay =
        order.paymentMethod == 'Prepaid' &&
        (order.isWaitingForPaymentVerification ||
            order.status == OrderStatus.awaitingPayment);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: BfcColors.redSoft,
                child: const Icon(Icons.receipt_long, color: BfcColors.red),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.orderId,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      order.createdAtLabel,
                      style: const TextStyle(color: BfcColors.mutedText),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _Badge(
                    label: pendingPay ? 'Awaiting Payment' : order.status.label,
                    color: pendingPay ? BfcColors.orange : BfcColors.red,
                    background: pendingPay
                        ? BfcColors.orangeSoft
                        : BfcColors.redSoft,
                  ),
                  if (pendingPay)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Payment not verified',
                        style: TextStyle(
                          color: BfcColors.orange,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  _Badge(
                    label: order.paymentMethod == 'Prepaid'
                        ? 'Prepaid'
                        : 'Cash on Delivery',
                    color: BfcColors.red,
                    background: BfcColors.redSoft,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.order});

  final CustomerOrder order;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Order Items',
            style: TextStyle(
              color: BfcColors.red,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          for (final item in order.items) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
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
                      Text(
                        item.name,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        [
                          if (item.isOfferBundle) 'Deal',
                          item.optionDisplayLabel,
                          'Quantity ${item.quantity}',
                        ].join(' • '),
                        style: const TextStyle(color: BfcColors.mutedText),
                      ),
                      Text('Unit ${formatPkr(item.unitPricePkr)}'),
                    ],
                  ),
                ),
                Flexible(
                  child: Text(
                    formatPkr(item.lineTotalPkr),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          _AmountRow('Delivery Fee', formatPkr(order.deliveryFeePkr)),
          _AmountRow('Discount', formatPkr(order.discountPkr)),
          _AmountRow('Subtotal', formatPkr(order.subtotalPkr)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFE1E5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Total Amount',
                    style: TextStyle(
                      color: BfcColors.red,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  formatPkr(order.totalPkr),
                  style: const TextStyle(
                    color: BfcColors.red,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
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

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({required this.order});

  final CustomerOrder order;

  @override
  Widget build(BuildContext context) {
    final phone = order.contactPhone.trim();
    final usable = isUsableCustomerPhone(phone);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Customer Information',
            style: TextStyle(
              color: BfcColors.red,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const CircleAvatar(
                backgroundColor: BfcColors.red,
                child: Icon(Icons.person, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.customerName.isEmpty
                          ? 'Customer'
                          : order.customerName,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const Text(
                      'Customer',
                      style: TextStyle(color: BfcColors.mutedText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(usable ? phone : 'Phone number unavailable'),
          const SizedBox(height: 8),
          Text(order.deliveryAddress),
          if (order.deliveryInstructions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Notes: ${order.deliveryInstructions}'),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: BfcColors.success,
                  ),
                  onPressed: usable
                      ? () async {
                          final ok = await callCustomerPhone(phone);
                          if (!ok && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Could not open the phone dialer.'),
                              ),
                            );
                          }
                        }
                      : null,
                  icon: const Icon(Icons.call),
                  label: const Text('Call'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: BfcColors.success,
                  ),
                  onPressed: usable
                      ? () async {
                          final ok = await whatsAppCustomer(
                            phone: phone,
                            orderCode: order.orderId,
                          );
                          if (!ok && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Could not open WhatsApp for this number.',
                                ),
                              ),
                            );
                          }
                        }
                      : null,
                  icon: const Icon(Icons.chat),
                  label: const Text('WhatsApp'),
                ),
              ),
            ],
          ),
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: order.deliveryAddress),
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Delivery address copied.')),
                );
              }
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy address'),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.order, required this.merchantName});

  final CustomerOrder order;
  final String merchantName;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Order Information',
              style: TextStyle(
                color: BfcColors.red,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _AmountRow('Merchant', merchantName),
          _AmountRow(
            'Delivery Area',
            order.areaName.isEmpty ? order.deliveryAddress : order.areaName,
          ),
          _AmountRow('Order Status', order.status.label),
          _AmountRow('Payment Method', order.paymentMethod),
          _AmountRow('Order Time', order.createdAtLabel),
          _AmountRow(
            'Assigned Rider',
            order.hasAssignedRider ? order.riderName : 'Unassigned',
          ),
          if (order.riderPhone.isNotEmpty)
            _AmountRow('Rider Contact', order.riderPhone),
        ],
      ),
    );
  }
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({
    required this.order,
    required this.merchantName,
    required this.unpaid,
  });

  final CustomerOrder order;
  final String merchantName;
  final bool unpaid;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payment & Receipt',
            style: TextStyle(
              color: BfcColors.red,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          _AmountRow('Payment Status', order.paymentStatus),
          _AmountRow('Payment Method', order.paymentMethod),
          _AmountRow(
            'Verification',
            unpaid ? 'Not verified' : order.paymentStatus,
          ),
          if (order.paymentReference.isNotEmpty)
            _AmountRow('Payment reference', order.paymentReference),
          if (order.hasPaymentProof)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('A payment proof was submitted for Super Admin review.'),
            ),
          if (unpaid) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: BfcColors.redSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'UNPAID — PAYMENT NOT VERIFIED',
                    style: TextStyle(
                      color: BfcColors.red,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text('Do not prepare or dispatch this order.'),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFFE1E5)),
            ),
            child: Text(
              merchantReceiptText(order, merchantName: merchantName),
              style: const TextStyle(fontSize: 12, height: 1.35),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      printMerchantReceipt(order, merchantName: merchantName),
                  icon: const Icon(Icons.print),
                  label: const Text(
                    'Print Receipt',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => downloadMerchantReceiptPdf(
                    order,
                    merchantName: merchantName,
                  ),
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text(
                    'Download PDF',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimelineCard extends StatelessWidget {
  const _TimelineCard({required this.order});

  final CustomerOrder order;

  @override
  Widget build(BuildContext context) {
    final stages = [
      ('Order Received', _reached(order, OrderStatus.awaitingPayment)),
      (
        'Payment Verified',
        order.paymentMethod != 'Prepaid' ||
            const {
              'PAYMENT_VERIFIED',
              'SETTLED',
              'COLLECTED',
            }.contains(order.paymentStatus.toUpperCase()),
      ),
      (
        'Admin Approved',
        order.status.index >= OrderStatus.placed.index &&
            order.status != OrderStatus.cancelled &&
            order.status != OrderStatus.rejected,
      ),
      (
        'Merchant Preparation',
        order.status.index >= OrderStatus.merchantAccepted.index &&
            order.status != OrderStatus.cancelled &&
            order.status != OrderStatus.rejected,
      ),
      ('Rider Assigned', order.hasAssignedRider),
      ('Delivered', order.status == OrderStatus.delivered),
    ];
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Order Timeline',
            style: TextStyle(
              color: BfcColors.red,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < stages.length; i++) ...[
                  Column(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: stages[i].$2
                            ? BfcColors.success
                            : BfcColors.border,
                        child: Icon(
                          stages[i].$2 ? Icons.check : Icons.circle,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 92,
                        child: Text(
                          stages[i].$1,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  if (i != stages.length - 1)
                    Container(
                      width: 24,
                      height: 2,
                      color: stages[i].$2 ? BfcColors.success : BfcColors.border,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _reached(CustomerOrder order, OrderStatus status) {
    return order.statusHistory.isNotEmpty || order.status.index >= status.index;
  }
}

class _KitchenActions extends ConsumerWidget {
  const _KitchenActions({required this.order});

  final CustomerOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uuid = order.dbOrderUuid;
    if (uuid == null) return const SizedBox.shrink();
    final blocked =
        order.unpaidRiskFlag || order.isWaitingForPaymentVerification;
    final notifier = ref.read(appControllerProvider.notifier);
    if (order.status == OrderStatus.placed) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => notifier.merchantAction(uuid, 'REJECT'),
              child: const Text('Reject'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: blocked
                  ? null
                  : () => notifier.merchantAction(uuid, 'ACCEPT'),
              child: Text(blocked ? 'Payment Pending' : 'Accept'),
            ),
          ),
        ],
      );
    }
    if (order.status == OrderStatus.merchantAccepted) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => notifier.merchantAction(uuid, 'REJECT'),
              child: const Text('Reject'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: blocked
                  ? null
                  : () => notifier.merchantAction(uuid, 'START_PREPARING'),
              child: const Text('Start Prep'),
            ),
          ),
        ],
      );
    }
    if (order.status == OrderStatus.preparing) {
      return FilledButton(
        onPressed: blocked
            ? null
            : () => notifier.merchantAction(uuid, 'MARK_READY'),
        child: const Text('Mark Ready & Dispatch Rider'),
      );
    }
    return const SizedBox.shrink();
  }
}

class _SupportBar extends StatelessWidget {
  const _SupportBar({required this.supportNumber, required this.onClose});

  final String? supportNumber;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            onPressed: () async {
              final number = (supportNumber ?? '').trim();
              if (!isUsableCustomerPhone(number)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('BFC support contact is not configured.'),
                  ),
                );
                return;
              }
              await callCustomerPhone(number);
            },
            icon: const Icon(Icons.support_agent),
            label: const Text('Contact Support'),
          ),
          TextButton.icon(
            onPressed: () async {
              final number = (supportNumber ?? '').trim();
              if (!isUsableCustomerPhone(number)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('BFC support WhatsApp is not configured.'),
                  ),
                );
                return;
              }
              await ExternalPaymentLauncher().openWhatsAppText(
                number: number,
                message: 'Assalam-o-Alaikum BFC Support, I need help with a kitchen order.',
              );
            },
            icon: const Icon(Icons.chat),
            label: const Text('WhatsApp Support'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: BfcColors.red),
            onPressed: onClose,
            icon: const Icon(Icons.close),
            label: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12),
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: BfcColors.mutedText)),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
