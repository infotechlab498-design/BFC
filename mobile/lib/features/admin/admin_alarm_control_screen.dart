import 'package:flutter/material.dart';

import '../../core/alarm/order_alarm_service.dart';
import '../../core/errors/user_facing_error.dart';
import '../../core/theme/bfc_colors.dart';
import '../../data/repositories/admin_repository.dart';
import 'admin_json.dart';

class AdminAlarmControlScreen extends StatefulWidget {
  const AdminAlarmControlScreen({super.key, required this.repo});

  final AdminRepository repo;

  @override
  State<AdminAlarmControlScreen> createState() =>
      _AdminAlarmControlScreenState();
}

class _AdminAlarmControlScreenState extends State<AdminAlarmControlScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String _scope = 'global';
  bool _enabled = true;
  String _sound = 'order_bell';
  bool _loop = true;
  int _seconds = 60;
  bool _alarmStream = true;
  bool _hasOverride = false;
  List<Map<String, dynamic>> _merchants = const [];
  List<Map<String, dynamic>> _devices = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final merchants = [
        for (final merchant in await widget.repo.listMerchants(limit: 100))
          if ('${merchant['status'] ?? ''}'.toUpperCase() != 'DEACTIVATED')
            merchant,
      ];
      final snapshot = adminMap(
        await widget.repo.rpc('admin_alarm_control_snapshot', {
          'p_merchant_id': _scope == 'global' ? null : _scope,
        }),
      );
      final settings = adminMap(snapshot['settings']);
      if (!mounted) return;
      setState(() {
        _merchants = merchants;
        _devices = adminRows(snapshot['devices']);
        _hasOverride = snapshot['has_override'] == true;
        _enabled = settings['is_alarm_enabled'] != false;
        _sound = '${settings['sound_key'] ?? 'order_bell'}';
        _loop = settings['loop_until_accepted'] != false;
        _seconds = int.tryParse('${settings['max_ring_seconds'] ?? 60}') ?? 60;
        _alarmStream = settings['override_silent_mode'] != false;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userFacingError(error);
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.repo.rpc('admin_update_alarm_settings', {
        'p_id': _scope,
        'p_is_alarm_enabled': _enabled,
        'p_sound_key': _sound,
        'p_loop_until_accepted': _loop,
        'p_max_ring_seconds': _seconds,
        'p_override_silent_mode': _alarmStream,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Alarm settings saved.')));
      await _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userFacingError(error))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearOverride() async {
    if (_scope == 'global') return;
    await widget.repo.rpc('admin_clear_merchant_alarm_override', {
      'p_merchant_id': _scope,
    });
    await _reload();
  }

  Future<void> _sendTest() async {
    if (_scope == 'global') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choose a kitchen before sending a test ring.'),
        ),
      );
      return;
    }
    try {
      final result = await widget.repo.invokeEdge('send-order-alarm', {
        'action': 'TEST_ALARM',
        'merchant_id': _scope,
      });
      if (!mounted) return;
      final sent = result['sent'] ?? 0;
      final reason = '${result['reason'] ?? result['error'] ?? ''}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            reason.isEmpty
                ? 'Test ring sent to $sent kitchen device(s).'
                : 'Test ring result: $reason',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userFacingError(error))));
    }
  }

  Future<void> _setDevice(String id, bool active) async {
    await widget.repo.rpc('admin_set_merchant_device_active', {
      'p_device_id': id,
      'p_is_active': active,
    });
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_error!, style: const TextStyle(color: BfcColors.red)),
            const SizedBox(height: 12),
            FilledButton(onPressed: _reload, child: const Text('Retry')),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Order Alarms',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Control kitchen bells, ring duration, and merchant phone tokens.',
          style: TextStyle(color: BfcColors.mutedText),
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'global', label: Text('Global default')),
            ButtonSegment(value: 'kitchen', label: Text('One kitchen')),
          ],
          selected: {_scope == 'global' ? 'global' : 'kitchen'},
          onSelectionChanged: (value) {
            final next = value.first;
            setState(() {
              _scope = next == 'global'
                  ? 'global'
                  : (_merchants.isEmpty
                        ? 'global'
                        : '${_merchants.first['id'] ?? 'global'}');
            });
            _reload();
          },
        ),
        if (_scope != 'global') ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _merchants.any((row) => '${row['id']}' == _scope)
                ? _scope
                : null,
            decoration: const InputDecoration(
              labelText: 'Merchant kitchen',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final merchant in _merchants)
                DropdownMenuItem(
                  value: '${merchant['id']}',
                  child: Text('${merchant['name'] ?? merchant['id']}'),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() => _scope = value);
              _reload();
            },
          ),
          if (!_hasOverride)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'This kitchen currently uses the global default until you save an override.',
                style: TextStyle(color: BfcColors.mutedText),
              ),
            ),
        ],
        const SizedBox(height: 16),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('New-order alarms enabled'),
          subtitle: const Text('Master switch for this scope'),
          value: _enabled,
          onChanged: (value) => setState(() => _enabled = value),
        ),
        const SizedBox(height: 8),
        const Text('Bell tone', style: TextStyle(fontWeight: FontWeight.w800)),
        RadioGroup<String>(
          groupValue: _sound,
          onChanged: (value) {
            if (value != null) setState(() => _sound = value);
          },
          child: Column(
            children: [
              for (final sound in orderAlarmSounds)
                RadioListTile<String>(
                  value: sound,
                  title: Text(sound.replaceAll('_', ' ')),
                  secondary: IconButton(
                    tooltip: 'Preview sound',
                    onPressed: () => OrderAlarmService.instance.preview(sound),
                    icon: const Icon(Icons.play_arrow),
                  ),
                ),
            ],
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Loop continuously until order accepted'),
          value: _loop,
          onChanged: (value) => setState(() => _loop = value),
        ),
        Text('Max ring timeout: $_seconds seconds'),
        Slider(
          min: 15,
          max: 120,
          divisions: 21,
          value: _seconds.toDouble(),
          label: '$_seconds s',
          onChanged: (value) => setState(() => _seconds = value.round()),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Alarm stream priority'),
          subtitle: const Text(
            'Use the alarm audio stream where the phone supports it',
          ),
          value: _alarmStream,
          onChanged: (value) => setState(() => _alarmStream = value),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save Settings'),
            ),
            OutlinedButton(
              onPressed: _sendTest,
              child: const Text('Send Test Ring to Kitchen'),
            ),
            if (_scope != 'global' && _hasOverride)
              TextButton(
                onPressed: _clearOverride,
                child: const Text('Use global default'),
              ),
          ],
        ),
        const SizedBox(height: 24),
        const Text(
          'Merchant devices',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (_devices.isEmpty)
          const Text(
            'No kitchen phone tokens are registered yet.',
            style: TextStyle(color: BfcColors.mutedText),
          )
        else
          for (final device in _devices)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${device['merchant_id']} • ${device['platform'] ?? 'phone'}',
              ),
              subtitle: Text(
                'Token ending ${device['token_hint'] ?? ''} • ${device['last_seen_at'] ?? ''}',
              ),
              value: device['is_active'] != false,
              onChanged: (value) => _setDevice('${device['id']}', value),
            ),
      ],
    );
  }
}
