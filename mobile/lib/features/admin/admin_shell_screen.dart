import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/alarm/notification_bell_service.dart';
import '../../core/errors/user_facing_error.dart';
import '../../core/theme/bfc_colors.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import 'admin_json.dart';
import 'admin_loader.dart';
import 'admin_section_pages.dart';
import 'admin_widgets.dart';

class AdminShellScreen extends ConsumerStatefulWidget {
  const AdminShellScreen({super.key, this.initialSection});

  final String? initialSection;

  @override
  ConsumerState<AdminShellScreen> createState() => _AdminShellScreenState();
}

class _AdminShellScreenState extends ConsumerState<AdminShellScreen>
    with WidgetsBindingObserver {
  static const _sectionKey = 'bfc_admin_section';
  late AdminSection _section;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _search = TextEditingController();
  bool _loading = false;
  bool _adminDataLive = true;
  String? _error;
  String _status = 'ALL';
  String _reportType = 'ORDERS';
  String _merchantId = '';
  String _datePreset = 'TODAY';
  AdminSectionPayload _payload = const AdminSectionPayload();
  int _unreadNotifications = 0;
  int _loadEpoch = 0;
  Timer? _notificationPoll;
  bool _notificationsSeeded = false;
  bool _notificationPollInFlight = false;
  DateTime? _notificationBackoffUntil;
  final Set<String> _knownNotificationIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _section = AdminSectionX.parse(widget.initialSection);
    Future.microtask(_bootstrapSection);
    Future.microtask(_pollNotifications);
    _notificationPoll = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_pollNotifications());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_pollNotifications());
    }
  }

  Future<void> _bootstrapSection() async {
    final fromUrl = widget.initialSection;
    if (fromUrl == null || fromUrl.isEmpty) {
      await _restoreSection();
    } else {
      await _persistSection(_section);
    }
    await _refresh();
  }

  Future<void> _restoreSection() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_sectionKey);
      if (saved == null || !mounted) return;
      final next = AdminSectionX.parse(saved);
      if (next == _section) return;
      setState(() => _section = next);
      if (mounted) {
        context.go('/admin?section=${next.queryValue}');
      }
    } catch (_) {}
  }

  Future<void> _persistSection(AdminSection section) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sectionKey, section.queryValue);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant AdminShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final raw = widget.initialSection;
    if (raw == null || raw.isEmpty) return;
    final next = AdminSectionX.parse(raw);
    if (next != _section) {
      _section = next;
      _status = 'ALL';
      _merchantId = '';
      _search.clear();
      _persistSection(next);
      Future.microtask(_refresh);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationPoll?.cancel();
    unawaited(NotificationBellService.instance.stop());
    _search.dispose();
    super.dispose();
  }

  Future<void> _pollNotifications() async {
    final repo = ref.read(adminRepositoryProvider);
    if (!repo.canLoadLive || !mounted || _notificationPollInFlight) return;
    final backoffUntil = _notificationBackoffUntil;
    if (backoffUntil != null && DateTime.now().isBefore(backoffUntil)) return;
    _notificationPollInFlight = true;
    try {
      final center = await repo.notificationCenter(limit: 20);
      if (!mounted) return;
      final unread = adminNum(center, ['unread_count']).toInt();
      final items = center['items'];
      final rows = items is List ? items : const [];
      final ids = <String>{
        for (final item in rows)
          if (item is Map) '${item['id'] ?? ''}',
      }..removeWhere((id) => id.isEmpty);
      if (!_notificationsSeeded) {
        _knownNotificationIds
          ..clear()
          ..addAll(ids);
        _notificationsSeeded = true;
        setState(() => _unreadNotifications = unread);
        return;
      }
      Map? newest;
      for (final item in rows) {
        if (item is! Map) continue;
        final id = '${item['id'] ?? ''}';
        if (id.isEmpty || _knownNotificationIds.contains(id)) continue;
        if (item['is_read'] == true) continue;
        newest ??= item;
        break;
      }
      _knownNotificationIds.addAll(ids);
      setState(() => _unreadNotifications = unread);
      if (newest == null) return;
      final title = '${newest['title'] ?? 'New notification'}';
      final body = '${newest['body'] ?? ''}';
      final urgent =
          '${newest['priority'] ?? ''}'.toUpperCase() == 'URGENT' ||
          '${newest['type'] ?? ''}'.toUpperCase() == 'NEW_ORDER';
      unawaited(NotificationBellService.instance.ring(urgent: urgent));
      if (!mounted) return;
      showAdminSnack(context, '$title${body.isEmpty ? '' : ' • $body'}');
    } catch (error) {
      final text = '$error'.toLowerCase();
      if (text.contains('too many requests') || text.contains('429')) {
        _notificationBackoffUntil = DateTime.now().add(
          const Duration(seconds: 20),
        );
      }
    } finally {
      _notificationPollInFlight = false;
    }
  }

  ({String start, String end}) _range() {
    final now = DateTime.now().toUtc();
    final end = now.toIso8601String();
    switch (_datePreset) {
      case '7D':
        return (
          start: now.subtract(const Duration(days: 7)).toIso8601String(),
          end: end,
        );
      case '30D':
        return (
          start: now.subtract(const Duration(days: 30)).toIso8601String(),
          end: end,
        );
      default:
        return (
          start: DateTime.utc(now.year, now.month, now.day).toIso8601String(),
          end: end,
        );
    }
  }

  Future<void> _refresh() async {
    final account = ref.read(appControllerProvider).account;
    if (account?.role != UserRole.superAdmin) {
      setState(() => _error = 'Super Admin access required.');
      return;
    }
    final repo = ref.read(adminRepositoryProvider);
    if (!repo.canLoadLive) {
      setState(() {
        _loading = false;
        _error = null;
        _adminDataLive = false;
        _payload = const AdminSectionPayload();
      });
      return;
    }
    final epoch = ++_loadEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final range = _range();
      final payload = await loadAdminSection(
        repo: repo,
        section: _section,
        query: AdminLoadQuery(
          startIso: range.start,
          endIso: range.end,
          search: _search.text,
          status: _status,
          reportType: _reportType,
          merchantId: _merchantId,
        ),
      );
      var unread = _unreadNotifications;
      try {
        final center = await repo.notificationCenter(limit: 20);
        unread = adminNum(center, ['unread_count']).toInt();
      } catch (_) {}
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _adminDataLive = true;
        _payload = payload;
        _unreadNotifications = unread;
      });
    } catch (error) {
      if (mounted && epoch == _loadEpoch) {
        setState(() {
          _adminDataLive = false;
          _error =
              'Live marketplace data could not be loaded: ${userFacingError(error)}';
          _payload = const AdminSectionPayload();
        });
      }
    } finally {
      if (mounted && epoch == _loadEpoch) setState(() => _loading = false);
    }
  }

  void _selectSection(AdminSection section) {
    setState(() {
      _section = section;
      _status = 'ALL';
      _merchantId = '';
      _search.clear();
      _payload = const AdminSectionPayload();
      _error = null;
    });
    context.go('/admin?section=${section.queryValue}');
    _persistSection(section);
    _refresh();
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(appControllerProvider).account;
    final repo = ref.read(adminRepositoryProvider);
    final configured = repo.canLoadLive;
    final live = configured && _adminDataLive;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1000;
        final sidebar = _AdminSidebar(
          email: account?.email ?? 'Super Admin',
          selected: _section,
          onSelect: _selectSection,
        );
        return Listener(
          onPointerDown: (_) {
            unawaited(NotificationBellService.instance.unlock());
          },
          child: Scaffold(
            key: _scaffoldKey,
            backgroundColor: BfcColors.background,
            drawer: wide ? null : Drawer(child: sidebar),
            body: Row(
              children: [
                if (wide) SizedBox(width: 280, child: sidebar),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, pane) {
                      if (pane.maxWidth < 8 || pane.maxHeight < 8) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        children: [
                          _AdminTopBar(
                            title: _section.title,
                            subtitle: _section.subtitle,
                            live: live,
                            configured: configured,
                            firebaseFallback: repo.usedFirebaseFallback,
                            unread: _unreadNotifications,
                            showMenu: !wide,
                            onMenu: () =>
                                _scaffoldKey.currentState?.openDrawer(),
                            onRefresh: _refresh,
                            onNotifications: _openNotifications,
                            onLogout: () async {
                              await ref
                                  .read(appControllerProvider.notifier)
                                  .logout();
                              if (context.mounted) context.go('/home');
                            },
                          ),
                          Expanded(child: _content(live)),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _content(bool live) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: AdminErrorState(message: _error!, onRetry: _refresh),
      );
    }
    return AdminSectionView(
      section: _section,
      payload: _payload,
      repo: ref.read(adminRepositoryProvider),
      live: live,
      searchController: _search,
      status: _status,
      reportType: _reportType,
      merchantId: _merchantId,
      onSearch: _refresh,
      onMerchant: (value) {
        setState(() => _merchantId = value);
        _refresh();
      },
      onStatus: (value) {
        setState(() => _status = value);
        _refresh();
      },
      onReportType: (value) {
        setState(() => _reportType = value);
        _refresh();
      },
      onReload: _refresh,
      onNavigate: _selectSection,
      onDatePreset: (value) {
        setState(() => _datePreset = value);
        _refresh();
      },
    );
  }

  Future<void> _openNotifications() async {
    final repo = ref.read(adminRepositoryProvider);
    if (!repo.canLoadLive) {
      showAdminSnack(
        context,
        'Notification center is unavailable until Firebase or Supabase is ready.',
      );
      return;
    }
    try {
      unawaited(NotificationBellService.instance.stop());
      final center = await repo.notificationCenter();
      final items = center['items'];
      if (!mounted) return;
      setState(() {
        _unreadNotifications = adminNum(center, ['unread_count']).toInt();
      });
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Admin notifications'),
          content: SizedBox(
            width: 420,
            child: items is List && items.isNotEmpty
                ? ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in items)
                        ListTile(
                          title: Text(
                            '${item is Map ? item['title'] ?? 'Notification' : item}',
                          ),
                          subtitle: Text(
                            '${item is Map ? item['body'] ?? '' : ''}',
                          ),
                        ),
                    ],
                  )
                : const Text('No notifications.'),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await repo.markAllNotificationsRead();
                if (context.mounted) Navigator.pop(context);
                _refresh();
              },
              child: const Text('Mark all read'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) showAdminSnack(context, userFacingError(error));
    }
  }
}

class _AdminTopBar extends StatelessWidget {
  const _AdminTopBar({
    required this.title,
    required this.subtitle,
    required this.live,
    required this.configured,
    required this.firebaseFallback,
    required this.unread,
    required this.showMenu,
    required this.onMenu,
    required this.onRefresh,
    required this.onNotifications,
    required this.onLogout,
  });

  final String title;
  final String subtitle;
  final bool live;
  final bool configured;
  final bool firebaseFallback;
  final int unread;
  final bool showMenu;
  final VoidCallback onMenu;
  final VoidCallback onRefresh;
  final VoidCallback onNotifications;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: BfcColors.white,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: BfcColors.border)),
        ),
        child: Row(
          children: [
            if (showMenu)
              IconButton(onPressed: onMenu, icon: const Icon(Icons.menu)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: BfcColors.mutedText,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    live
                        ? (firebaseFallback
                              ? 'BFC Super Admin • Live Firebase'
                              : 'BFC Super Admin • Live Supabase')
                        : configured
                        ? 'BFC Super Admin • Live data unavailable'
                        : 'BFC Super Admin • Configuration required',
                    style: const TextStyle(
                      color: BfcColors.mutedText,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onNotifications,
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                child: const Icon(Icons.notifications_outlined),
              ),
            ),
            IconButton(onPressed: onRefresh, icon: const Icon(Icons.refresh)),
            IconButton(
              onPressed: onLogout,
              icon: const Icon(Icons.logout, color: BfcColors.red),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminSidebar extends StatelessWidget {
  const _AdminSidebar({
    required this.email,
    required this.selected,
    required this.onSelect,
  });

  final String email;
  final AdminSection selected;
  final ValueChanged<AdminSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      Container(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'BFC Command Center',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            const SizedBox(height: 4),
            Text(
              email,
              style: const TextStyle(color: BfcColors.mutedText, fontSize: 12),
            ),
          ],
        ),
      ),
    ];
    final grouped = <String, List<AdminSection>>{};
    for (final section in AdminSection.values) {
      grouped.putIfAbsent(section.group, () => <AdminSection>[]).add(section);
    }
    for (final entry in grouped.entries) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: Text(
            entry.key.toUpperCase(),
            style: const TextStyle(
              color: BfcColors.subtleText,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ),
      );
      for (final section in entry.value) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            child: ListTile(
              selected: section == selected,
              selectedTileColor: BfcColors.redSoft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              title: Text(
                section.title,
                style: TextStyle(
                  fontWeight: section == selected
                      ? FontWeight.w800
                      : FontWeight.w600,
                  color: section == selected
                      ? BfcColors.red
                      : BfcColors.charcoal,
                ),
              ),
              onTap: () => onSelect(section),
            ),
          ),
        );
      }
    }
    return Material(
      color: BfcColors.white,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}
