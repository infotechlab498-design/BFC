import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/alarm/notification_bell_service.dart';
import '../../core/alarm/order_alarm_service.dart';
import '../../core/routing/app_router.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';

/// Keeps customer, merchant, and rider bells in sync with live notifications.
class NotificationWatchHost extends ConsumerStatefulWidget {
  const NotificationWatchHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotificationWatchHost> createState() =>
      _NotificationWatchHostState();
}

class _NotificationWatchHostState extends ConsumerState<NotificationWatchHost>
    with WidgetsBindingObserver {
  Timer? _poll;
  bool _seeded = false;
  final Set<String> _knownIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_refresh());
    });
    Future.microtask(_refresh);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final account = ref.read(appControllerProvider).account;
    if (account == null || account.role == UserRole.superAdmin) {
      _seeded = false;
      _knownIds.clear();
      return;
    }
    await ref.read(appControllerProvider.notifier).refreshNotifications();
    if (!mounted) return;
    _announce(ref.read(appControllerProvider).notifications);
  }

  void _announce(List<AppNotification> notifications) {
    if (!_seeded) {
      _knownIds
        ..clear()
        ..addAll(notifications.map((item) => item.id));
      _seeded = true;
      return;
    }
    final arrived = [
      for (final item in notifications)
        if (item.isUnread && !_knownIds.contains(item.id)) item,
    ];
    _knownIds.addAll(notifications.map((item) => item.id));
    if (arrived.isEmpty) return;
    if (OrderAlarmService.instance.activeAlarm.value != null) return;
    final latest = arrived.first;
    unawaited(
      NotificationBellService.instance.ring(
        urgent: latest.priority == 'HIGH' || latest.priority == 'URGENT',
      ),
    );
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text('${latest.title}\n${latest.body}'),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () {
            unawaited(NotificationBellService.instance.stop());
            ref.read(appRouterProvider).push('/notifications');
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appControllerProvider, (previous, next) {
      if (previous?.account?.role != next.account?.role ||
          previous?.account == null && next.account != null) {
        _seeded = false;
        _knownIds.clear();
        unawaited(_refresh());
        return;
      }
      if (previous?.notifications != next.notifications) {
        _announce(next.notifications);
      }
    });
    return Listener(
      onPointerDown: (_) {
        unawaited(NotificationBellService.instance.unlock());
      },
      child: widget.child,
    );
  }
}
