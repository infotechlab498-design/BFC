import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';

/// Compresses a merchant product photo, then stores it on Cloudinary when an
/// unsigned preset is configured, otherwise on Google Drive through the
/// configured upload endpoint, otherwise in the public product-images bucket.
class ProductImageStore {
  ProductImageStore({this._client});

  final SupabaseClient? _client;
  static const _uuid = Uuid();

  Uint8List compress(Uint8List bytes, {int maxWidth = 1280, int quality = 72}) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw StateError('The selected file is not a readable image.');
    }
    final resized = decoded.width > maxWidth
        ? img.copyResize(decoded, width: maxWidth)
        : decoded;
    return Uint8List.fromList(img.encodeJpg(resized, quality: quality));
  }

  Future<String> uploadCompressed({
    required Uint8List originalBytes,
    required String merchantId,
  }) async {
    final compressed = compress(originalBytes);
    if (AppConfig.hasCloudinaryUpload) {
      return _uploadCloudinary(compressed);
    }
    if (AppConfig.googleDriveUploadUrl.trim().isNotEmpty) {
      return _uploadDrive(compressed);
    }
    return _uploadSupabase(compressed, merchantId);
  }

  Future<String> _uploadCloudinary(Uint8List bytes) async {
    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/${AppConfig.cloudinaryCloudName}/image/upload',
    );
    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = AppConfig.cloudinaryUploadPreset
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: 'product.jpg'),
      );
    final response = await request.send();
    final body = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Cloudinary could not store the product image.');
    }
    final decoded = jsonDecode(body);
    final url = decoded is Map ? '${decoded['secure_url'] ?? ''}' : '';
    if (!url.startsWith('https://')) {
      throw StateError('Cloudinary did not return an image URL.');
    }
    return url;
  }

  Future<String> _uploadDrive(Uint8List bytes) async {
    final response = await http.post(
      Uri.parse(AppConfig.googleDriveUploadUrl),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'filename': 'bfc-product-${_uuid.v4()}.jpg',
        'mimeType': 'image/jpeg',
        'bytesBase64': base64Encode(bytes),
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Google Drive could not store the product image.');
    }
    final decoded = jsonDecode(response.body);
    final url = decoded is Map
        ? '${decoded['url'] ?? decoded['image_url'] ?? ''}'
        : '';
    if (!url.startsWith('https://')) {
      throw StateError('Google Drive did not return an image URL.');
    }
    return url;
  }

  Future<String> _uploadSupabase(Uint8List bytes, String merchantId) async {
    final client = _client ?? Supabase.instance.client;
    final path = '$merchantId/${_uuid.v4()}.jpg';
    await client.storage.from('product-images').uploadBinary(
      path,
      bytes,
      fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
    );
    return client.storage.from('product-images').getPublicUrl(path);
  }
}
