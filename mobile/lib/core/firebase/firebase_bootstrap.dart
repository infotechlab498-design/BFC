import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';

class FirebaseBootstrap {
  const FirebaseBootstrap._();

  static bool _ready = false;

  static bool get isReady => _ready && Firebase.apps.isNotEmpty;

  static Future<bool> start() async {
    if (isReady) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _ready = Firebase.apps.isNotEmpty;
      return _ready;
    } catch (error) {
      debugPrint('Firebase startup skipped: $error');
      _ready = false;
      return false;
    }
  }
}
