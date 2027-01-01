import 'dart:convert';

import 'package:flutter/services.dart';

/// Client-side configuration for the existing BFC Supabase project.
///
/// SECURITY: only the public anon key belongs in the Flutter app.
/// Never embed a service-role key or other privileged secret.
class AppConfig {
  const AppConfig._();

  static const String defaultSupabaseUrl =
      'https://cweyhahqcggeeujvxbwd.supabase.co';
  static const String placeholderAnonKey = 'MY_SUPABASE_ANON_KEY';

  static String _supabaseUrl = const String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: defaultSupabaseUrl,
  );

  static String _supabaseAnonKey = const String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: placeholderAnonKey,
  );

  static String _cloudinaryCloudName = const String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
  );
  static String _cloudinaryUploadPreset = const String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
  );
  static String _googleDriveUploadUrl = const String.fromEnvironment(
    'GOOGLE_DRIVE_UPLOAD_URL',
  );
  static String _googleDriveDatabaseUrl = const String.fromEnvironment(
    'GOOGLE_DRIVE_DATABASE_URL',
  );
  static String _productsSheetCsvUrl = const String.fromEnvironment(
    'PRODUCTS_SHEET_CSV_URL',
  );
  static String _firebaseVapidKey = const String.fromEnvironment(
    'FIREBASE_VAPID_KEY',
  );
  static String _apiBaseUrl = const String.fromEnvironment(
    'BFC_API_URL',
    defaultValue: 'http://localhost:5088',
  );

  /// Live merchant-ops RPCs and tables exist only after
  /// `20261228240000_merchant_ops.sql` is applied. Calling them earlier
  /// produces PostgREST 404s, so the client stays on existing tables until
  /// this flag is turned on.
  static bool _merchantOpsSqlApplied =
      const String.fromEnvironment('MERCHANT_OPS_SQL') == 'true';

  static String get supabaseUrl => _supabaseUrl;
  static String get supabaseAnonKey => _supabaseAnonKey;

  static String get cloudinaryCloudName => _cloudinaryCloudName;
  static String get cloudinaryUploadPreset => _cloudinaryUploadPreset;
  static String get googleDriveUploadUrl => _googleDriveUploadUrl;
  static String get googleDriveDatabaseUrl => _googleDriveDatabaseUrl;
  static String get productsSheetCsvUrl => _productsSheetCsvUrl;
  static String get firebaseVapidKey => _firebaseVapidKey;
  static String get apiBaseUrl => _apiBaseUrl;
  static bool get merchantOpsSqlApplied => _merchantOpsSqlApplied;

  static bool get hasCloudinaryUpload =>
      cloudinaryCloudName.trim().isNotEmpty &&
      cloudinaryUploadPreset.trim().isNotEmpty;

  static bool get isSupabaseConfigured {
    final url = supabaseUrl.trim();
    final key = supabaseAnonKey.trim();
    return url.startsWith('https://') &&
        key.isNotEmpty &&
        key != placeholderAnonKey &&
        key.length > 20;
  }

  /// Loads the public anon key from dart-define first, then from a local
  /// gitignored asset when present. Safe to call more than once.
  static Future<void> loadRuntimeConfig() async {
    try {
      final raw = await rootBundle.loadString(
        'assets/config/supabase.local.json',
      );
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      if (!isSupabaseConfigured) {
        final url = '${decoded['SUPABASE_URL'] ?? ''}'.trim();
        final key = '${decoded['SUPABASE_ANON_KEY'] ?? ''}'.trim();
        if (url.startsWith('https://')) {
          _supabaseUrl = url;
        }
        if (key.isNotEmpty && key != placeholderAnonKey) {
          _supabaseAnonKey = key;
        }
      }
      _cloudinaryCloudName = _firstNonEmpty(
        _cloudinaryCloudName,
        decoded['CLOUDINARY_CLOUD_NAME'],
      );
      _cloudinaryUploadPreset = _firstNonEmpty(
        _cloudinaryUploadPreset,
        decoded['CLOUDINARY_UPLOAD_PRESET'],
      );
      _googleDriveUploadUrl = _firstNonEmpty(
        _googleDriveUploadUrl,
        decoded['GOOGLE_DRIVE_UPLOAD_URL'],
      );
      _googleDriveDatabaseUrl = _firstNonEmpty(
        _googleDriveDatabaseUrl,
        decoded['GOOGLE_DRIVE_DATABASE_URL'],
      );
      _productsSheetCsvUrl = _firstNonEmpty(
        _productsSheetCsvUrl,
        decoded['PRODUCTS_SHEET_CSV_URL'],
      );
      _firebaseVapidKey = _firstNonEmpty(
        _firebaseVapidKey,
        decoded['FIREBASE_VAPID_KEY'],
      );
      _apiBaseUrl = _firstNonEmpty(_apiBaseUrl, decoded['BFC_API_URL']);
      if (_apiBaseUrl.trim().isEmpty) {
        _apiBaseUrl = 'http://localhost:5088';
      }
      if (!_merchantOpsSqlApplied) {
        final flag = '${decoded['MERCHANT_OPS_SQL'] ?? ''}'
            .trim()
            .toLowerCase();
        _merchantOpsSqlApplied = flag == 'true' || flag == '1';
      }
    } catch (_) {
      // Local config is optional. The dashboard stays usable with a warning.
    }
  }

  static String _firstNonEmpty(String current, Object? fallback) {
    if (current.trim().isNotEmpty) return current.trim();
    return '${fallback ?? ''}'.trim();
  }
}
