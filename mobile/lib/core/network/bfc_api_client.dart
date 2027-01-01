import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

class BfcApiResponse {
  const BfcApiResponse({
    required this.ok,
    required this.statusCode,
    this.data,
    this.message = '',
    this.timedOut = false,
  });

  final bool ok;
  final int statusCode;
  final dynamic data;
  final String message;
  final bool timedOut;

  bool get unreachable =>
      timedOut || statusCode == 0 || statusCode == 502 || statusCode == 503 || statusCode == 504;

  bool get rateLimited => statusCode == 429;
}

/// Partner API client. Public reads and authenticated writes go here first.
class BfcApiClient {
  BfcApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  static final instance = BfcApiClient();

  final http.Client _http;

  bool get isEnabled => AppConfig.apiBaseUrl.trim().isNotEmpty;

  Future<dynamic> getJson(String path) async {
    final result = await request('GET', path);
    return result.ok ? result.data : null;
  }

  Future<dynamic> postJson(String path, [Map<String, dynamic>? body]) async {
    final result = await request('POST', path, body: body);
    return result.ok ? result.data : null;
  }

  Future<BfcApiResponse> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration? timeout,
  }) async {
    if (!isEnabled) {
      return const BfcApiResponse(
        ok: false,
        statusCode: 0,
        message: 'BFC API URL is not configured.',
      );
    }
    final base = AppConfig.apiBaseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse('$base$path');
    try {
      final headers = <String, String>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };
      final token = _accessToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
      final wait = timeout ??
          (method == 'POST'
              ? const Duration(seconds: 16)
              : const Duration(seconds: 8));
      final response = method == 'POST'
          ? await _http
                .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
                .timeout(wait)
          : await _http.get(uri, headers: headers).timeout(wait);
      dynamic decoded;
      if (response.body.trim().isNotEmpty) {
        try {
          decoded = jsonDecode(response.body);
        } catch (_) {
          decoded = response.body;
        }
      }
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      return BfcApiResponse(
        ok: ok,
        statusCode: response.statusCode,
        data: decoded,
        message: ok ? '' : _errorMessage(decoded, response.statusCode),
      );
    } on Exception catch (error) {
      final text = '$error'.toLowerCase();
      final timedOut = text.contains('timeout');
      return BfcApiResponse(
        ok: false,
        statusCode: 0,
        message: timedOut ? 'The BFC API request timed out.' : '$error',
        timedOut: timedOut,
      );
    }
  }

  String _errorMessage(dynamic decoded, int statusCode) {
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map && '${error['message'] ?? ''}'.trim().isNotEmpty) {
        return '${error['message']}';
      }
      if ('${decoded['message'] ?? ''}'.trim().isNotEmpty) {
        return '${decoded['message']}';
      }
    }
    return 'The BFC API returned $statusCode.';
  }

  String? _accessToken() {
    try {
      return Supabase.instance.client.auth.currentSession?.accessToken;
    } catch (_) {
      return null;
    }
  }
}
