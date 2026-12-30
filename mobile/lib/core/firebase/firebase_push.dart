import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../data/repositories/bfc_repository.dart';
import '../alarm/order_alarm_service.dart';
import '../config/app_config.dart';
import 'firebase_bootstrap.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await FirebaseBootstrap.start();
}

class FirebasePush {
  FirebasePush({this._repository});

  final BfcRepository? _repository;
  static const _deviceKey = 'bfc_device_id';
  static const _tokenKey = 'bfc_fcm_token';
  static const _channelId = 'bfc_updates';
  static const _webServiceWorker = 'firebase-messaging-sw.js';
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  StreamSubscription<String>? _tokenSub;
  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    if (!FirebaseBootstrap.isReady && !await FirebaseBootstrap.start()) {
      return;
    }
    _started = true;
    try {
      await _ensureLocalChannel();
      final messaging = FirebaseMessaging.instance;
      if (!await messaging.isSupported()) {
        debugPrint('Firebase push is not supported on this device.');
        return;
      }
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      if (!kIsWeb) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }
      _foregroundSub ??= FirebaseMessaging.onMessage.listen(_showForeground);
      _openedSub ??= FirebaseMessaging.onMessageOpenedApp.listen((_) {});
      // The live send path still targets FCM registration tokens, so keep the
      // token APIs until the backend accepts Firebase Installation IDs.
      // ignore: deprecated_member_use
      _tokenSub ??= messaging.onTokenRefresh.listen((token) {
        unawaited(_persistAndRegister(token));
      });
      await FirebaseMessaging.instance.getInitialMessage();
    } catch (error) {
      _started = false;
      debugPrint('Firebase push startup skipped: $error');
    }
  }

  Future<void> registerForAccount() async {
    if (!FirebaseBootstrap.isReady && !await FirebaseBootstrap.start()) {
      return;
    }
    final repo = _repository;
    if (repo == null || !repo.isConfigured) return;
    try {
      await start();
      final token = await _currentToken();
      if (token == null || token.isEmpty) return;
      await _persistAndRegister(token);
    } catch (error) {
      debugPrint('Push token registration skipped: $error');
    }
  }

  Future<void> unregister() async {
    final repo = _repository;
    if (repo == null || !repo.isConfigured) return;
    try {
      final token = await _storedToken() ?? await _currentToken();
      await repo.deactivateDevicePushToken(fcmToken: token);
    } catch (_) {}
  }

  Future<void> _persistAndRegister(String token) async {
    if (token.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey, token);
    } catch (_) {}
    final repo = _repository;
    if (repo == null || !repo.isConfigured) return;
    await repo.registerDevicePushToken(
      fcmToken: token,
      deviceId: await _deviceId(),
      platform: kIsWeb
          ? 'WEB'
          : defaultTargetPlatform == TargetPlatform.iOS
          ? 'IOS'
          : 'ANDROID',
    );
  }

  Future<String?> _currentToken() async {
    final messaging = FirebaseMessaging.instance;
    final vapid = AppConfig.firebaseVapidKey;
    try {
      // ignore: deprecated_member_use
      return await messaging.getToken(
        vapidKey: kIsWeb && vapid.isNotEmpty ? vapid : null,
        serviceWorkerScriptPath: kIsWeb ? _webServiceWorker : null,
      );
    } catch (error) {
      if (kIsWeb && vapid.isEmpty) {
        debugPrint(
          'Web push token needs FIREBASE_VAPID_KEY from Firebase Cloud Messaging.',
        );
      }
      debugPrint('FCM token request failed: $error');
      return _storedToken();
    }
  }

  Future<String?> _storedToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_tokenKey);
      if (token == null || token.isEmpty) return null;
      return token;
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureLocalChannel() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _local.initialize(
      settings: const InitializationSettings(
        android: android,
        web: WebInitializationSettings(),
      ),
    );
    if (kIsWeb) {
      await _local
          .resolvePlatformSpecificImplementation<
            WebFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      return;
    }
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            'BFC updates',
            description: 'Order, offer, and kitchen updates',
            importance: Importance.high,
          ),
        );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  Future<void> _showForeground(RemoteMessage message) async {
    if ('${message.data['type'] ?? ''}' == 'NEW_ORDER_ALARM') {
      await OrderAlarmService.instance.handleRemoteMessage(message);
      return;
    }
    final title =
        message.notification?.title ??
        '${message.data['title'] ?? 'BFC Update'}';
    final body =
        message.notification?.body ??
        '${message.data['body'] ?? 'Tap to view details.'}';
    await _local.show(
      id: message.hashCode,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: const AndroidNotificationDetails(
          _channelId,
          'BFC updates',
          importance: Importance.high,
          priority: Priority.high,
        ),
        web: WebNotificationDetails(
          iconUrl: Uri.parse('icons/Icon-192.png'),
        ),
      ),
    );
  }

  Future<String> _deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_deviceKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = const Uuid().v4();
    await prefs.setString(_deviceKey, created);
    return created;
  }
}
