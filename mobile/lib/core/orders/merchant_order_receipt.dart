import 'dart:convert';
import 'dart:typed_data';

import '../../domain/models/bfc_models.dart';
import '../utils/formatters.dart';
import 'merchant_receipt_download.dart';

String merchantReceiptText(CustomerOrder order, {required String merchantName}) {
  final customer = order.customerName.isEmpty ? 'Customer' : order.customerName;
  final lines = <String>[
    'BFC Partner Kitchen',
    merchantName,
    'Order ${order.orderId}',
    order.createdAtLabel,
    '',
    'Customer: $customer',
    if (order.contactPhone.isNotEmpty) 'Phone: ${order.contactPhone}',
    'Address: ${order.deliveryAddress}',
    if (order.deliveryInstructions.isNotEmpty)
      'Instructions: ${order.deliveryInstructions}',
    '',
    'Items:',
    for (final item in order.items)
      '${item.quantity} x ${item.name} (${item.optionDisplayLabel})  ${formatPkr(item.lineTotalPkr)}',
    '',
    'Subtotal: ${formatPkr(order.subtotalPkr)}',
    'Delivery fee: ${formatPkr(order.deliveryFeePkr)}',
    'Discount: ${formatPkr(order.discountPkr)}',
    'Grand total: ${formatPkr(order.totalPkr)}',
    'Payment method: ${order.paymentMethod}',
    'Payment status: ${order.paymentStatus}',
    '',
    'This receipt is an order summary. It is not proof of payment.',
  ];
  return lines.join('\n');
}

String merchantReceiptHtml(CustomerOrder order, {required String merchantName}) {
  final escaped = const HtmlEscape().convert(
    merchantReceiptText(order, merchantName: merchantName),
  );
  return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Receipt ${order.orderId}</title>
  <style>
    body { font-family: Arial, sans-serif; color: #242124; padding: 24px; }
    h1 { color: #D50000; }
    pre { white-space: pre-wrap; font-size: 14px; }
    .note { color: #A80000; font-weight: 700; }
  </style>
</head>
<body>
  <h1>BFC Partner Kitchen</h1>
  <pre>$escaped</pre>
  <p class="note">This receipt is an order summary. It is not proof of payment.</p>
</body>
</html>
''';
}

Uint8List merchantReceiptPdf(CustomerOrder order, {required String merchantName}) {
  final text = merchantReceiptText(order, merchantName: merchantName);
  final escaped = text
      .replaceAll('\\', r'\\')
      .replaceAll('(', r'\(')
      .replaceAll(')', r'\)')
      .split('\n');
  final content = StringBuffer('BT /F1 11 Tf 40 780 Td 14 TL\n');
  for (final line in escaped) {
    content.writeln('(${line.isEmpty ? ' ' : line}) Tj T*');
  }
  content.write('ET');
  final stream = content.toString();
  final objects = <String>[
    '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n',
    '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n',
    '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj\n',
    '4 0 obj << /Length ${stream.length} >> stream\n$stream\nendstream endobj\n',
    '5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (final object in objects) {
    offsets.add(buffer.length);
    buffer.write(object);
  }
  final xref = buffer.length;
  buffer.writeln('xref');
  buffer.writeln('0 ${objects.length + 1}');
  buffer.writeln('0000000000 65535 f ');
  for (var i = 1; i < offsets.length; i++) {
    buffer.writeln('${offsets[i].toString().padLeft(10, '0')} 00000 n ');
  }
  buffer.writeln('trailer << /Size ${objects.length + 1} /Root 1 0 R >>');
  buffer.writeln('startxref');
  buffer.writeln('$xref');
  buffer.write('%%EOF');
  return Uint8List.fromList(utf8.encode(buffer.toString()));
}

Future<void> printMerchantReceipt(
  CustomerOrder order, {
  required String merchantName,
}) {
  return printHtmlReceipt(
    merchantReceiptHtml(order, merchantName: merchantName),
    title: 'Receipt ${order.orderId}',
  );
}

Future<void> downloadMerchantReceiptPdf(
  CustomerOrder order, {
  required String merchantName,
}) {
  return downloadBytes(
    merchantReceiptPdf(order, merchantName: merchantName),
    filename: '${order.orderId}-receipt.pdf',
    mimeType: 'application/pdf',
  );
}
