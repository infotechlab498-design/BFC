import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Public Firebase options for the GFCPak admin project.
/// These are client identifiers only. Super Admin access still requires a
/// trusted `admin_users` document.
class AdminFirebaseOptions {
  const AdminFirebaseOptions._();

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCDEiK6CZA3mCaj_kOmLz6V6HobV12Tb5g',
    appId: '1:33451134858:web:bd27c91a2595ff9ee14273',
    messagingSenderId: '33451134858',
    projectId: 'gfcpak-8131f',
    authDomain: 'gfcpak-8131f.firebaseapp.com',
    storageBucket: 'gfcpak-8131f.firebasestorage.app',
  );

  /// Web credentials also work for email/password Auth on Android until a
  /// dedicated Android app is registered in the GFCPak project.
  static const FirebaseOptions android = web;
}
