import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/alarm/order_alarm_service.dart';
import '../../core/theme/bfc_colors.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';

/// Watches merchant orders and keeps the incoming-order alarm on screen.
class IncomingOrderAlarmHost extends ConsumerStatefulWidget {
  const IncomingOrderAlarmHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<IncomingOrderAlarmHost> createState() =>
      _IncomingOrderAlarmHostState();
}

class _IncomingOrderAlarmHostState
    extends ConsumerState<IncomingOrderAlarmHost> {
  Timer? _poll;
  String? _ringingOrderId;
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await OrderAlarmService.instance.syncMerchantToken();
      await _evaluate();
    });
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      unawaited(
        ref.read(appControllerProvider.notifier).refreshMerchantLiveOrders(),
      );
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    unawaited(OrderAlarmService.instance.stop());
    super.dispose();
  }

  Future<void> _evaluate() async {
    if (!mounted) return;
    final state = ref.read(appControllerProvider);
    if (state.account?.role != UserRole.merchant) {
      await OrderAlarmService.instance.stop();
      return;
    }
    final pending = state.merchantOrders
        .where(
          (order) =>
              order.status == OrderStatus.placed &&
              !order.unpaidRiskFlag &&
              (order.dbOrderUuid ?? '').isNotEmpty,
        )
        .toList();
    if (pending.isEmpty) {
      _ringingOrderId = null;
      await OrderAlarmService.instance.stop();
      return;
    }
    final order = pending.first;
    final orderId = order.dbOrderUuid!;
    if (_ringingOrderId == orderId && _dialogOpen) return;
    final settings = await OrderAlarmService.instance.loadMerchantSettings();
    if (!settings.enabled) {
      await OrderAlarmService.instance.stop();
      return;
    }
    _ringingOrderId = orderId;
    await OrderAlarmService.instance.ringIncomingOrder(
      IncomingOrderAlarm(
        orderUuid: orderId,
        orderCode: order.orderId,
        summary: order.items
            .map((item) => '${item.quantity}× ${item.name}')
            .join(', '),
        address: order.deliveryAddress,
        settings: settings,
      ),
    );
    if (mounted) await _showAlarmDialog();
  }

  Future<void> _showAlarmDialog() async {
    if (_dialogOpen || !mounted) return;
    final alarm = OrderAlarmService.instance.activeAlarm.value;
    if (alarm == null) return;
    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text('Incoming Order #${alarm.orderCode}'),
            content: SingleChildScrollView(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alarm.summary.isEmpty ? 'New kitchen order' : alarm.summary,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (alarm.address.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    alarm.address,
                    style: const TextStyle(color: BfcColors.mutedText),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'The bell keeps ringing until this order is accepted or rejected.',
                ),
              ],
            ),
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    _resolve(dialogContext, alarm.orderUuid, 'REJECT'),
                child: const Text('Reject Order'),
              ),
              FilledButton(
                onPressed: () =>
                    _resolve(dialogContext, alarm.orderUuid, 'ACCEPT'),
                child: const Text('Accept Order'),
              ),
            ],
          ),
        );
      },
    );
    _dialogOpen = false;
  }

  Future<void> _resolve(
    BuildContext dialogContext,
    String orderUuid,
    String action,
  ) async {
    await OrderAlarmService.instance.stop();
    if (dialogContext.mounted) Navigator.of(dialogContext).pop();
    if (orderUuid.isEmpty || orderUuid == 'TEST') return;
    await ref
        .read(appControllerProvider.notifier)
        .merchantAction(orderUuid, action);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appControllerProvider, (previous, next) {
      unawaited(_evaluate());
    });
    return widget.child;
  }
}
