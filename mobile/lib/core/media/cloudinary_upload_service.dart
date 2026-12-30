import 'dart:typed_data';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../config/app_config.dart';

class CloudinaryUploadException implements Exception {
  const CloudinaryUploadException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PickedDealImage {
  const PickedDealImage({required this.bytes, required this.filename});

  final Uint8List bytes;
  final String filename;
}

/// Picks, compresses, and uploads a deal banner to Cloudinary.
///
/// Compression uses the existing `image` package so the same path works on
/// Flutter web and mobile: max 1200px width, JPEG, and a 5MB cap.
class CloudinaryUploadService {
  CloudinaryUploadService({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;
  static const maxBytes = 5 * 1024 * 1024;
  static const maxWidth = 1200;

  Future<PickedDealImage?> pickDealBanner() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return null;
    final original = await picked.readAsBytes();
    if (original.length > maxBytes) {
      throw const CloudinaryUploadException(
        'Deal photo must be 5MB or smaller.',
      );
    }
    final compressed = compress(original);
    if (compressed.length > maxBytes) {
      throw const CloudinaryUploadException(
        'Deal photo is still larger than 5MB after compression.',
      );
    }
    return PickedDealImage(bytes: compressed, filename: 'deal-banner.jpg');
  }

  Uint8List compress(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const CloudinaryUploadException(
        'The selected file is not a readable image.',
      );
    }
    final resized = decoded.width > maxWidth
        ? img.copyResize(decoded, width: maxWidth)
        : decoded;
    var quality = 82;
    var encoded = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
    while (encoded.length > maxBytes && quality > 50) {
      quality -= 8;
      encoded = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
    }
    return encoded;
  }

  Future<String> uploadDealBanner({
    required Uint8List bytes,
    required String merchantId,
    String filename = 'deal-banner.jpg',
  }) async {
    if (!AppConfig.hasCloudinaryUpload) {
      throw const CloudinaryUploadException(
        'Cloudinary is not configured for deal photos.',
      );
    }
    if (bytes.length > maxBytes) {
      throw const CloudinaryUploadException(
        'Deal photo must be 5MB or smaller.',
      );
    }
    final folderMerchant = merchantId.trim().isEmpty
        ? 'unknown'
        : merchantId.trim();
    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/${AppConfig.cloudinaryCloudName}/image/upload',
    );
    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = AppConfig.cloudinaryUploadPreset
      ..fields['folder'] = 'deals/$folderMerchant'
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );
    final response = await request.send();
    final body = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const CloudinaryUploadException(
        'Cloudinary could not store the deal photo.',
      );
    }
    final decoded = jsonDecode(body);
    final url = decoded is Map ? '${decoded['secure_url'] ?? ''}' : '';
    if (!url.startsWith('https://')) {
      throw const CloudinaryUploadException(
        'Cloudinary did not return an image URL.',
      );
    }
    return url;
  }
}
