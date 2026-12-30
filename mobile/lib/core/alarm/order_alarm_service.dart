import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../firebase/firebase_bootstrap.dart';

const orderAlarmSounds = ['order_bell', 'urgent_chime', 'kitchen_gong'];

class OrderAlarmSettings {
  const OrderAlarmSettings({
    this.enabled = true,
    this.soundKey = 'order_bell',
    this.loopUntilAccepted = true,
    this.maxRingSeconds = 60,
    this.overrideSilentMode = true,
  });

  final bool enabled;
  final String soundKey;
  final bool loopUntilAccepted;
  final int maxRingSeconds;
  final bool overrideSilentMode;

  factory OrderAlarmSettings.fromMap(Map<String, dynamic>? row) {
    final sound = '${row?['sound_key'] ?? 'order_bell'}';
    final seconds = int.tryParse('${row?['max_ring_seconds'] ?? 60}') ?? 60;
    return OrderAlarmSettings(
      enabled: row?['is_alarm_enabled'] != false,
      soundKey: orderAlarmSounds.contains(sound) ? sound : 'order_bell',
      loopUntilAccepted: row?['loop_until_accepted'] != false,
      maxRingSeconds: seconds.clamp(15, 120),
      overrideSilentMode: row?['override_silent_mode'] != false,
    );
  }
}

class IncomingOrderAlarm {
  const IncomingOrderAlarm({
    required this.orderUuid,
    required this.orderCode,
    required this.summary,
    required this.address,
    required this.settings,
  });

  final String orderUuid;
  final String orderCode;
  final String summary;
  final String address;
  final OrderAlarmSettings settings;
}

@pragma('vm:entry-point')
Future<void> orderAlarmBackgroundHandler(RemoteMessage message) async {
  await FirebaseBootstrap.start();
  if ('${message.data['type'] ?? ''}' != 'NEW_ORDER_ALARM') return;
  await OrderAlarmService.instance.showBackgroundNotification(message);
}

/// Merchant kitchen alarm: FCM token sync, looping bell, and local wake-up.
class OrderAlarmService {
  OrderAlarmService._();

  static final OrderAlarmService instance = OrderAlarmService._();

  static const notificationId = 71001;

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final AudioPlayer _player = AudioPlayer();
  final ValueNotifier<IncomingOrderAlarm?> activeAlarm =
      ValueNotifier<IncomingOrderAlarm?>(null);

  StreamSubscription<String>? _tokenSub;
  Timer? _timeout;
  bool _channelsReady = false;
  bool _tokenSyncStarted = false;

  Future<void> ensureChannels() async {
    if (_channelsReady || kIsWeb) {
      _channelsReady = true;
      return;
    }
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _local.initialize(
      settings: const InitializationSettings(
        android: android,
        iOS: DarwinInitializationSettings(),
      ),
    );
    final androidPlugin = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    for (final sound in orderAlarmSounds) {
      await androidPlugin?.createNotificationChannel(
        AndroidNotificationChannel(
          'order_alarm_$sound',
          'Order alarm $sound',
          description: 'High-priority new order bell for merchant kitchens',
          importance: Importance.max,
          playSound: true,
          sound: RawResourceAndroidNotificationSound(sound),
          audioAttributesUsage: AudioAttributesUsage.alarm,
          enableVibration: true,
        ),
      );
    }
    await androidPlugin?.requestNotificationsPermission();
    await androidPlugin?.requestFullScreenIntentPermission();
    _channelsReady = true;
  }

  Future<void> syncMerchantToken() async {
    if (kIsWeb) return;
    if (!FirebaseBootstrap.isReady && !await FirebaseBootstrap.start()) {
      return;
    }
    await ensureChannels();
    try {
      final messaging = FirebaseMessaging.instance;
      if (!await messaging.isSupported()) return;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _registerToken(token);
      }
      if (!_tokenSyncStarted) {
        _tokenSyncStarted = true;
        await _tokenSub?.cancel();
        // ignore: deprecated_member_use
        _tokenSub = messaging.onTokenRefresh.listen((next) {
          unawaited(_registerToken(next));
        });
      }
    } catch (error) {
      debugPrint('Merchant alarm token sync skipped: $error');
    }
  }

  Future<void> _registerToken(String token) async {
    final platform = defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';
    try {
      await Supabase.instance.client.rpc(
        'merchant_register_fcm_token',
        params: {'p_fcm_token': token, 'p_platform': platform},
      );
    } catch (error) {
      debugPrint('merchant_register_fcm_token skipped: $error');
    }
  }

  Future<OrderAlarmSettings> loadMerchantSettings() async {
    try {
      final raw = await Supabase.instance.client.rpc(
        'merchant_effective_alarm_settings',
      );
      if (raw is Map) {
        return OrderAlarmSettings.fromMap(Map<String, dynamic>.from(raw));
      }
    } catch (_) {}
    return const OrderAlarmSettings();
  }

  Future<void> ringIncomingOrder(IncomingOrderAlarm alarm) async {
    if (!alarm.settings.enabled) return;
    activeAlarm.value = alarm;
    await ensureChannels();
    await _startBell(alarm.settings);
    await _showLocal(alarm);
    _timeout?.cancel();
    _timeout = Timer(Duration(seconds: alarm.settings.maxRingSeconds), () {
      unawaited(stop(keepBanner: true));
    });
  }

  Future<void> preview(String soundKey) async {
    final sound = orderAlarmSounds.contains(soundKey) ? soundKey : 'order_bell';
    await _player.stop();
    await _player.setReleaseMode(ReleaseMode.release);
    await _player.setVolume(1);
    await _player.play(AssetSource('sounds/$sound.wav'));
  }

  Future<void> stop({bool keepBanner = false}) async {
    _timeout?.cancel();
    _timeout = null;
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _local.cancel(id: notificationId);
    } catch (_) {}
    if (!keepBanner) {
      activeAlarm.value = null;
    }
  }

  Future<void> handleRemoteMessage(RemoteMessage message) async {
    if ('${message.data['type'] ?? ''}' != 'NEW_ORDER_ALARM') return;
    final settings = OrderAlarmSettings.fromMap({
      'sound_key': message.data['sound_key'],
      'loop_until_accepted': message.data['loop_until_accepted'] != 'false',
      'max_ring_seconds': message.data['max_ring_seconds'],
      'override_silent_mode': message.data['override_silent_mode'] != 'false',
      'is_alarm_enabled': true,
    });
    await ringIncomingOrder(
      IncomingOrderAlarm(
        orderUuid: '${message.data['order_id'] ?? ''}',
        orderCode: '${message.data['order_id'] ?? 'NEW'}',
        summary: message.notification?.body ??
            '${message.data['body'] ?? 'A new order is waiting.'}',
        address: '',
        settings: settings,
      ),
    );
  }

  Future<void> showBackgroundNotification(RemoteMessage message) async {
    await ensureChannels();
    final sound = '${message.data['sound_key'] ?? 'order_bell'}';
    final safeSound = orderAlarmSounds.contains(sound) ? sound : 'order_bell';
    await _local.show(
      id: notificationId,
      title: message.notification?.title ?? 'New BFC order',
      body: message.notification?.body ?? 'Open the kitchen app to accept.',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'order_alarm_$safeSound',
          'Order alarm $safeSound',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          fullScreenIntent: true,
          playSound: true,
          sound: RawResourceAndroidNotificationSound(safeSound),
          audioAttributesUsage: AudioAttributesUsage.alarm,
          ongoing: true,
          autoCancel: false,
        ),
        iOS: DarwinNotificationDetails(sound: '$safeSound.wav'),
      ),
    );
  }

  Future<void> _startBell(OrderAlarmSettings settings) async {
    try {
      await _player.stop();
      await _player.setVolume(1);
      await _player.setReleaseMode(
        settings.loopUntilAccepted ? ReleaseMode.loop : ReleaseMode.release,
      );
      await _player.play(AssetSource('sounds/${settings.soundKey}.wav'));
    } catch (error) {
      debugPrint('Order bell playback skipped: $error');
    }
  }

  Future<void> _showLocal(IncomingOrderAlarm alarm) async {
    if (kIsWeb) return;
    final sound = alarm.settings.soundKey;
    await _local.show(
      id: notificationId,
      title: 'Incoming order #${alarm.orderCode}',
      body: alarm.summary,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'order_alarm_$sound',
          'Order alarm $sound',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          fullScreenIntent: true,
          playSound: true,
          sound: RawResourceAndroidNotificationSound(sound),
          audioAttributesUsage: alarm.settings.overrideSilentMode
              ? AudioAttributesUsage.alarm
              : AudioAttributesUsage.notification,
          ongoing: true,
          autoCancel: false,
        ),
        iOS: DarwinNotificationDetails(sound: '$sound.wav'),
      ),
    );
  }
}
