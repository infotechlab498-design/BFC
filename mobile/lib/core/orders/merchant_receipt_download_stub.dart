import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> printHtmlReceipt(String html, {required String title}) async {
  await Clipboard.setData(ClipboardData(text: html));
}

Future<void> downloadBytes(
  Uint8List bytes, {
  required String filename,
  required String mimeType,
}) async {
  final uri = Uri.dataFromBytes(bytes, mimeType: mimeType);
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
