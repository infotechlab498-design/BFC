import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Offline Super Admin recognition used only when Supabase is not configured.
/// The password itself is not stored; only a SHA-256 digest is kept.
class DemoAdminAuth {
  const DemoAdminAuth._();

  static const email = 'bestfc@gmail.com';
  static const passwordSha256 =
      'a1686788f08a8dca61080e4db8a583c6191765820c3ebb3279670905bb300cc7';

  static bool isAdminEmail(String value) {
    return value.trim().toLowerCase() == email;
  }

  static bool matches(String valueEmail, String password) {
    if (!isAdminEmail(valueEmail)) return false;
    final digest = sha256.convert(utf8.encode(password)).toString();
    return digest == passwordSha256;
  }
}
