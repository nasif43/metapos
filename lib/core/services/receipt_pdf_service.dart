import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/order_model.dart';

/// Builds real PDF receipts and connects to Android's native print spooler,
/// native share sheet, and local PDF download storage.
class ReceiptPdfService {
  const ReceiptPdfService._();

  static Future<pw.ThemeData?> _loadFontTheme() async {
    try {
      final baseData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      final bnData = await rootBundle.load('assets/fonts/NotoSansBengali-Regular.ttf');

      final baseFont = pw.Font.ttf(baseData);
      final boldFont = pw.Font.ttf(boldData);
      final bnFont = pw.Font.ttf(bnData);

      return pw.ThemeData.withFont(
        base: baseFont,
        bold: boldFont,
        fontFallback: [bnFont],
      );
    } catch (_) {
      // Headless unit tests without asset bundle fall back to built-in PDF fonts.
      return null;
    }
  }

  static String safeFileName(OrderModel order, {bool isRefund = false}) {
    final raw = order.posReference.isNotEmpty
        ? order.posReference
        : (order.ticketCode.isNotEmpty ? order.ticketCode : order.uuid);
    final sanitized = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    final prefix = (isRefund || order.isRefund) ? 'MetaPOS_Refund' : 'MetaPOS_Receipt';
    return '${prefix}_$sanitized.pdf';
  }

  static String _formatAmount(double amount) {
    return 'BDT ${amount.toStringAsFixed(2)}';
  }

  /// Generates a formatted 80mm POS receipt PDF for [order].
  static Future<Uint8List> generateReceiptPdf(
    OrderModel order, {
    String? storeName,
    String? cashierName,
    String? customerName,
    bool isRefund = false,
  }) async {
    final theme = await _loadFontTheme();
    final doc = pw.Document(theme: theme);
    final effectiveRefund = isRefund || order.isRefund;
    final dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(order.createdAt);
    final subtotalExcl = order.amountTotal - order.amountTax;

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(
                (storeName != null && storeName.trim().isNotEmpty)
                    ? storeName.trim()
                    : 'MetaPOS BD',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                effectiveRefund ? 'REFUND VOUCHER' : 'SALES RECEIPT',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Divider(thickness: 0.6, borderStyle: pw.BorderStyle.dashed),
              pw.SizedBox(height: 4),
              _metaRow('Order Ref', order.posReference.isNotEmpty ? order.posReference : order.uuid),
              if (order.ticketCode.isNotEmpty) _metaRow('Ticket', order.ticketCode),
              _metaRow('Date', dateStr),
              if (cashierName != null && cashierName.trim().isNotEmpty)
                _metaRow('Cashier', cashierName.trim()),
              if (customerName != null && customerName.trim().isNotEmpty)
                _metaRow('Customer', customerName.trim()),
              pw.SizedBox(height: 4),
              pw.Divider(thickness: 0.6, borderStyle: pw.BorderStyle.dashed),
              pw.SizedBox(height: 4),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    flex: 5,
                    child: pw.Text(
                      'Item',
                      style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                  pw.Expanded(
                    flex: 2,
                    child: pw.Text(
                      'Qty',
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                  pw.Expanded(
                    flex: 3,
                    child: pw.Text(
                      'Amount',
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 4),
              for (final line in order.lines) ...[
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      flex: 5,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            line.productName,
                            style: const pw.TextStyle(fontSize: 8.5),
                          ),
                          pw.Text(
                            '${line.qty.toStringAsFixed(line.qty == line.qty.roundToDouble() ? 0 : 2)} x ${line.priceUnit.toStringAsFixed(2)}'
                            '${line.discount > 0 ? ' (-${line.discount.toStringAsFixed(0)}%)' : ''}',
                            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
                          ),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        line.qty.toStringAsFixed(line.qty == line.qty.roundToDouble() ? 0 : 2),
                        textAlign: pw.TextAlign.right,
                        style: const pw.TextStyle(fontSize: 8.5),
                      ),
                    ),
                    pw.Expanded(
                      flex: 3,
                      child: pw.Text(
                        line.priceSubtotalIncl.toStringAsFixed(2),
                        textAlign: pw.TextAlign.right,
                        style: const pw.TextStyle(fontSize: 8.5),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 3),
              ],
              pw.Divider(thickness: 0.6, borderStyle: pw.BorderStyle.dashed),
              pw.SizedBox(height: 4),
              _totalRow('Subtotal', _formatAmount(subtotalExcl)),
              _totalRow('Tax / VAT', _formatAmount(order.amountTax)),
              pw.SizedBox(height: 2),
              _totalRow(
                effectiveRefund ? 'TOTAL REFUND' : 'GRAND TOTAL',
                _formatAmount(order.amountTotal),
                bold: true,
                fontSize: 10.5,
              ),
              pw.SizedBox(height: 4),
              _totalRow('Paid', _formatAmount(order.amountPaid)),
              if (order.amountReturn > 0)
                _totalRow('Change', _formatAmount(order.amountReturn)),
              if (order.payments.isNotEmpty) ...[
                pw.SizedBox(height: 4),
                for (final pay in order.payments)
                  _totalRow(
                    pay.paymentMethodName ?? 'Payment #${pay.paymentMethodId}',
                    _formatAmount(pay.amount),
                  ),
              ],
              pw.SizedBox(height: 6),
              pw.Divider(thickness: 0.6, borderStyle: pw.BorderStyle.dashed),
              pw.SizedBox(height: 4),
              pw.Text(
                'Thank you! Come again.',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Powered by MetaPOS BD',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _metaRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('$label:', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
          pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _totalRow(
    String label,
    String value, {
    bool bold = false,
    double fontSize = 8.5,
  }) {
    final style = pw.TextStyle(
      fontSize: fontSize,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(value, style: style),
        ],
      ),
    );
  }

  /// Opens the native Android/OS print dialog via `printing`.
  static Future<bool> printReceipt(
    OrderModel order, {
    String? storeName,
    String? cashierName,
    String? customerName,
    bool isRefund = false,
  }) async {
    final fileName = safeFileName(order, isRefund: isRefund);
    return Printing.layoutPdf(
      name: fileName,
      format: PdfPageFormat.roll80,
      onLayout: (_) => generateReceiptPdf(
        order,
        storeName: storeName,
        cashierName: cashierName,
        customerName: customerName,
        isRefund: isRefund,
      ),
    );
  }

  /// Generates the PDF receipt into a temporary file and opens the native Share Sheet.
  static Future<void> shareReceipt(
    OrderModel order, {
    String? storeName,
    String? cashierName,
    String? customerName,
    bool isRefund = false,
  }) async {
    final bytes = await generateReceiptPdf(
      order,
      storeName: storeName,
      cashierName: cashierName,
      customerName: customerName,
      isRefund: isRefund,
    );
    final fileName = safeFileName(order, isRefund: isRefund);
    final tempDir = await getTemporaryDirectory();
    final file = File(p.join(tempDir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf', name: fileName)],
        subject: 'Receipt ${order.posReference}',
        text: 'Receipt ${order.posReference} • ${_formatAmount(order.amountTotal)}',
      ),
    );
  }

  /// Saves the generated PDF receipt to the device Downloads folder (or app
  /// documents directory when public Downloads is not writable) and returns the path.
  static Future<String> downloadReceiptPdf(
    OrderModel order, {
    String? storeName,
    String? cashierName,
    String? customerName,
    bool isRefund = false,
  }) async {
    final bytes = await generateReceiptPdf(
      order,
      storeName: storeName,
      cashierName: cashierName,
      customerName: customerName,
      isRefund: isRefund,
    );
    final fileName = safeFileName(order, isRefund: isRefund);

    final candidates = <Directory>[
      if (Platform.isAndroid) Directory('/storage/emulated/0/Download'),
    ];
    final dlDir = await getDownloadsDirectory();
    if (dlDir != null) candidates.add(dlDir);
    candidates.add(await getApplicationDocumentsDirectory());

    for (final dir in candidates) {
      try {
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final target = File(p.join(dir.path, fileName));
        await target.writeAsBytes(bytes, flush: true);
        return target.path;
      } catch (_) {
        // Scoped storage or permission may block public Download on some OEMs;
        // try the next writable directory cleanly.
      }
    }

    throw const FileSystemException('Could not find a writable folder for PDF.');
  }
}
