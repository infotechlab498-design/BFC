import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../state/app_controller.dart';

class RiderUnlockScreen extends ConsumerStatefulWidget {
  const RiderUnlockScreen({super.key});

  @override
  ConsumerState<RiderUnlockScreen> createState() => _RiderUnlockScreenState();
}

class _RiderUnlockScreenState extends ConsumerState<RiderUnlockScreen> {
  final _merchantId = TextEditingController();
  final _riderCode = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(appControllerProvider.notifier).refreshRider(),
    );
  }

  @override
  void dispose() {
    _merchantId.dispose();
    _riderCode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref.read(appControllerProvider.notifier).unlockRiderAccess(
      merchantId: _merchantId.text,
      riderCode: _riderCode.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    context.go('/rider');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final allocated = state.riderProfile?.hasAllocatedId == true;
    return Scaffold(
      backgroundColor: BfcColors.background,
      appBar: AppBar(
        title: const Text('Rider access'),
        actions: [
          IconButton(
            tooltip: 'Logout',
            onPressed: () async {
              await ref.read(appControllerProvider.notifier).logout();
              if (context.mounted) context.go('/home');
            },
            icon: const Icon(Icons.logout, color: BfcColors.red),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            allocated
                ? 'Enter the merchant ID and rider ID issued by your kitchen to receive and accept that merchant’s orders.'
                : 'Your kitchen has not allocated a rider ID yet. Orders stay locked until the merchant finishes registration and gives you that ID.',
            style: const TextStyle(height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _merchantId,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Merchant ID',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _riderCode,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _busy ? null : _submit(),
            decoration: const InputDecoration(
              labelText: 'Rider ID',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: BfcColors.red)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Checking…' : 'Access orders'),
          ),
        ],
      ),
    );
  }
}
