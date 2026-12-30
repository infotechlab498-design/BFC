import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/alarm/order_alarm_service.dart';
import 'core/firebase/firebase_admin_auth.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/routing/auth_redirect.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  if (kIsWeb) {
    final path = Uri.base.path;
    if (path.startsWith('/admin')) {
      pendingAuthLocation = Uri.base.hasQuery
          ? '$path?${Uri.base.query}'
          : path;
    }
  }
  await AppConfig.loadRuntimeConfig();
  await FirebaseBootstrap.start();
  if (!kIsWeb && FirebaseBootstrap.isReady) {
    FirebaseMessaging.onBackgroundMessage(orderAlarmBackgroundHandler);
  }
  await FirebaseAdminAuth.start();
  if (AppConfig.isSupabaseConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }
  runApp(const ProviderScope(child: BfcApp()));
}
