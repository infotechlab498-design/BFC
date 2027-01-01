// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter

import 'dart:html' as html;
import 'dart:typed_data';

Future<void> printHtmlReceipt(String htmlText, {required String title}) async {
  final blob = html.Blob([htmlText], 'text/html');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.window.open(url, title);
  html.window.print();
}

Future<void> downloadBytes(
  Uint8List bytes, {
  required String filename,
  required String mimeType,
}) async {
  final blob = html.Blob([bytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..download = filename
    ..click();
  html.Url.revokeObjectUrl(url);
}
