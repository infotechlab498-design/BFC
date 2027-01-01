import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/routing/app_router.dart';
import 'core/theme/bfc_theme.dart';
import 'features/notifications/notification_watch_host.dart';
import 'state/app_controller.dart';

class BfcApp extends ConsumerWidget {
  const BfcApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'BFC',
      debugShowCheckedModeBanner: false,
      theme: BfcTheme.light(),
      routerConfig: router,
      builder: (context, child) {
        return NotificationWatchHost(
          child: _SnackbarHost(child: child ?? const SizedBox.shrink()),
        );
      },
    );
  }
}

class _SnackbarHost extends ConsumerWidget {
  const _SnackbarHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(appControllerProvider, (previous, next) {
      final message = next.snackbarMessage;
      if (message != null && message != previous?.snackbarMessage) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
        ref.read(appControllerProvider.notifier).clearSnackbar();
      }
    });
    return child;
  }
}
