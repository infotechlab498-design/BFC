import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/bfc_models.dart';
import 'admin_firebase_options.dart';

/// Super Admin accounts stored in the GFCPak Firebase project.
/// Used when Supabase Auth or the profiles table is unavailable.
class FirebaseAdminAuth {
  FirebaseAdminAuth();

  static const appName = 'bfcAdmin';
  static const collection = 'admin_users';

  FirebaseApp? get _app {
    try {
      return Firebase.app(appName);
    } catch (_) {
      return null;
    }
  }

  bool get isReady => _app != null;

  FirebaseAuth get _auth => FirebaseAuth.instanceFor(app: _app!);
  FirebaseFirestore get _db => FirebaseFirestore.instanceFor(app: _app!);

  static Future<bool> start() async {
    try {
      Firebase.app(appName);
      return true;
    } catch (_) {}
    try {
      await Firebase.initializeApp(
        name: appName,
        options: AdminFirebaseOptions.currentPlatform,
      );
      return true;
    } catch (error) {
      debugPrint('Firebase admin startup skipped: $error');
      return false;
    }
  }

  Future<CustomerAccount?> restore() async {
    if (!isReady) return null;
    final user = _auth.currentUser;
    if (user == null) return null;
    try {
      return await _accountFor(user);
    } catch (_) {
      return null;
    }
  }

  Future<CustomerAccount> signIn(String email, String password) async {
    if (!isReady) {
      final started = await start();
      if (!started) {
        throw StateError('Firebase admin sign-in is unavailable.');
      }
    }
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw StateError('Invalid email or password.');
      }
      return await _accountFor(user);
    } on FirebaseAuthException catch (error) {
      throw StateError(_friendly(error));
    }
  }

  Future<void> signOut() async {
    if (!isReady) return;
    try {
      await _auth.signOut();
    } catch (_) {}
  }

  Future<CustomerAccount> _accountFor(User user) async {
    final snap = await _db.collection(collection).doc(user.uid).get();
    final data = snap.data();
    final role = '${data?['role'] ?? ''}';
    final status = '${data?['status'] ?? ''}';
    if (!snap.exists || role != 'SUPER_ADMIN' || status != 'ACTIVE') {
      await _auth.signOut();
      throw StateError('This Firebase account is not an active Super Admin.');
    }
    return CustomerAccount(
      userId: user.uid,
      fullName: '${data?['full_name'] ?? 'BFC Super Admin'}',
      email: user.email ?? '${data?['email'] ?? ''}',
      phone: '${data?['phone'] ?? ''}',
      role: UserRole.superAdmin,
    );
  }

  String _friendly(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-credential':
      case 'invalid-email':
      case 'user-not-found':
      case 'wrong-password':
      case 'INVALID_LOGIN_CREDENTIALS':
        return 'Invalid email or password.';
      case 'too-many-requests':
        return 'Too many sign-in attempts. Please wait and try again.';
      case 'user-disabled':
        return 'This admin account is disabled.';
      default:
        return error.message ?? 'Invalid email or password.';
    }
  }
}
