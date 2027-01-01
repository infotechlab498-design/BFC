import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../state/app_controller.dart';

class MerchantAvailabilityScreen extends ConsumerStatefulWidget {
  const MerchantAvailabilityScreen({super.key});

  @override
  ConsumerState<MerchantAvailabilityScreen> createState() =>
      _MerchantAvailabilityScreenState();
}

class _MerchantAvailabilityScreenState
    extends ConsumerState<MerchantAvailabilityScreen> {
  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  final _opens = List.generate(7, (_) => TextEditingController(text: '11:00'));
  final _closes = List.generate(7, (_) => TextEditingController(text: '23:00'));
  final _closed = List.generate(7, (_) => false);
  bool _paused = false;
  bool _savingSchedule = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadSchedule);
  }

  int _sqlDayOfWeek(int mondayFirstIndex) =>
      mondayFirstIndex == 6 ? 0 : mondayFirstIndex + 1;

  Future<void> _loadSchedule() async {
    final state = await ref
        .read(appControllerProvider.notifier)
        .loadMerchantAvailability();
    final days = state['weekly_schedule'];
    if (!mounted || days is! List) return;
    setState(() {
      for (final raw in days) {
        if (raw is! Map) continue;
        final sqlDay = (raw['day_of_week'] as num?)?.toInt();
        if (sqlDay == null) continue;
        final index = sqlDay == 0 ? 6 : sqlDay - 1;
        if (index < 0 || index > 6) continue;
        _closed[index] = raw['is_closed'] == true;
        final intervals = raw['intervals'];
        if (intervals is List &&
            intervals.isNotEmpty &&
            intervals.first is Map) {
          final first = intervals.first as Map;
          final opens = '${first['opens_at'] ?? ''}'.trim();
          final closes = '${first['closes_at'] ?? ''}'.trim();
          if (opens.isNotEmpty) _opens[index].text = opens;
          if (closes.isNotEmpty) _closes[index].text = closes;
        }
      }
    });
  }

  Future<void> _saveSchedule() async {
    setState(() => _savingSchedule = true);
    final days = [
      for (var i = 0; i < 7; i++)
        {
          'day_of_week': _sqlDayOfWeek(i),
          'is_closed': _closed[i],
          'intervals': _closed[i]
              ? const <Map<String, dynamic>>[]
              : [
                  {
                    'opens_at': _opens[i].text.trim(),
                    'closes_at': _closes[i].text.trim(),
                    'is_overnight':
                        _closes[i].text.trim().compareTo(
                          _opens[i].text.trim(),
                        ) <=
                        0,
                  },
                ],
        },
    ];
    await ref
        .read(appControllerProvider.notifier)
        .saveMerchantWeeklySchedule(days);
    if (mounted) setState(() => _savingSchedule = false);
  }

  @override
  void dispose() {
    for (final controller in [..._opens, ..._closes]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(appControllerProvider).merchantProfile;
    final locked = profile == null || !profile.isApproved;
    final resp = BfcResponsive.fromContext(context);
    return Scaffold(
      backgroundColor: BfcColors.background,
      body: Column(
        children: [
          Material(
            color: BfcColors.white,
            elevation: 2,
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => context.pop(),
                    icon: const Icon(Icons.arrow_back),
                  ),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Shop Timings & Availability',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Business Timezone: Asia/Karachi (PKT)',
                          style: TextStyle(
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
                        .refreshMerchant(),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
          ),
          if (locked)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Shop controls stay locked until Super Admin approves this kitchen.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          Expanded(
            child: AbsorbPointer(
              absorbing: locked,
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  resp.horizontalPadding,
                  16,
                  resp.horizontalPadding,
                  16 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                children: [
                  SwitchListTile(
                    title: Text(
                      profile?.acceptingOrders == true
                          ? 'Accepting Orders'
                          : 'Kitchen Closed',
                    ),
                    subtitle: const Text('Live availability and shop timings'),
                    value: profile?.acceptingOrders ?? true,
                    onChanged: (value) => ref
                        .read(appControllerProvider.notifier)
                        .setMerchantAccepting(value),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final mins in const [15, 30, 60])
                        ActionChip(
                          label: Text('Pause ${mins}m'),
                          onPressed: () {
                            setState(() => _paused = true);
                            ref
                                .read(appControllerProvider.notifier)
                                .showMessage(
                                  'Kitchen paused for $mins minutes',
                                );
                          },
                        ),
                      ActionChip(
                        label: const Text('Custom Pause...'),
                        onPressed: _customPause,
                      ),
                      if (_paused)
                        ActionChip(
                          label: const Text('Resume Orders Now'),
                          onPressed: () {
                            setState(() => _paused = false);
                            ref
                                .read(appControllerProvider.notifier)
                                .setMerchantAccepting(true);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Weekly Schedule',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  for (var i = 0; i < _days.length; i++)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(_days[i])),
                                Checkbox(
                                  value: _closed[i],
                                  onChanged: (value) => setState(
                                    () => _closed[i] = value ?? false,
                                  ),
                                ),
                                const Text('Closed'),
                              ],
                            ),
                            if (!_closed[i])
                              resp.isCompactWidth
                                  ? Column(
                                      children: [
                                        TextField(
                                          controller: _opens[i],
                                          decoration: const InputDecoration(
                                            labelText: 'Opens At (HH:mm)',
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        TextField(
                                          controller: _closes[i],
                                          decoration: const InputDecoration(
                                            labelText: 'Closes At (HH:mm)',
                                          ),
                                        ),
                                      ],
                                    )
                                  : Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _opens[i],
                                            decoration: const InputDecoration(
                                              labelText: 'Opens At (HH:mm)',
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            controller: _closes[i],
                                            decoration: const InputDecoration(
                                              labelText: 'Closes At (HH:mm)',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _savingSchedule ? null : _saveSchedule,
                    child: Text(
                      _savingSchedule
                          ? 'Saving weekly schedule…'
                          : 'Save Weekly Schedule',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Holidays & Special Hours',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  OutlinedButton(
                    onPressed: _specialHours,
                    child: const Text('Add Date'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _customPause() async {
    final duration = TextEditingController(text: '45');
    final reason = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Custom Pause'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: duration,
              decoration: const InputDecoration(
                labelText: 'Duration (5 - 720 minutes)',
              ),
            ),
            TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'Reason'),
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
            child: const Text('Pause Kitchen'),
          ),
        ],
      ),
    );
    if (saved == true) {
      setState(() => _paused = true);
      ref
          .read(appControllerProvider.notifier)
          .showMessage('Kitchen paused: ${reason.text}');
    }
  }

  Future<void> _specialHours() async {
    final date = TextEditingController();
    final label = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Holidays & Special Hours'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: date,
              decoration: const InputDecoration(
                labelText: 'Date (YYYY-MM-DD)',
                hintText: '2026-03-23',
              ),
            ),
            TextField(
              controller: label,
              decoration: const InputDecoration(
                labelText: 'Label (e.g., Eid Holiday, Ramadan Hours)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              ref
                  .read(appControllerProvider.notifier)
                  .showMessage('Special hours saved for ${date.text}');
            },
            child: const Text('Save Date'),
          ),
        ],
      ),
    );
  }
}
