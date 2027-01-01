import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../state/app_controller.dart';

class LocationGateScreen extends ConsumerStatefulWidget {
  const LocationGateScreen({super.key});

  @override
  ConsumerState<LocationGateScreen> createState() => _LocationGateScreenState();
}

class _LocationGateScreenState extends ConsumerState<LocationGateScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(
      () => ref.read(appControllerProvider.notifier).ensureCustomerLocation(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(appControllerProvider.notifier).ensureCustomerLocation();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final resp = BfcResponsive.fromContext(context);
    return Scaffold(
      backgroundColor: BfcColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = resp.isCompactWidth ? 16.0 : 24.0;
            final column = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!resp.isShort) const Spacer(),
                Icon(
                  Icons.location_on,
                  size: resp.isShort ? 40 : 64,
                  color: BfcColors.red,
                ),
                const SizedBox(height: 16),
                Text(
                  'Turn on location',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: resp.isShort ? 22 : 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'BFC uses your phone location to set the delivery point for every order. Location must stay on while you browse and order.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: BfcColors.mutedText, height: 1.4),
                ),
                if (state.locationError != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    state.locationError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: BfcColors.red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (!resp.isShort) const Spacer(),
                if (resp.isShort) const SizedBox(height: 24),
                FilledButton(
                  onPressed: state.locationBusy
                      ? null
                      : () => controller.ensureCustomerLocation(),
                  child: Text(
                    state.locationBusy ? 'Reading GPS…' : 'Enable location',
                  ),
                ),
                if (state.locationServiceDisabled) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: controller.openLocationSettings,
                    child: const Text('Open location settings'),
                  ),
                ],
                if (state.locationPermanentlyDenied) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: controller.openAppSettings,
                    child: const Text('Open app settings'),
                  ),
                ],
              ],
            );
            if (resp.isShort) {
              return SingleChildScrollView(
                padding: EdgeInsets.all(pad),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - (pad * 2)).clamp(
                      0.0,
                      double.infinity,
                    ),
                  ),
                  child: column,
                ),
              );
            }
            return Padding(padding: EdgeInsets.all(pad), child: column);
          },
        ),
      ),
    );
  }
}
