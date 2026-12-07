import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' as painting;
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

  static final RegExp _bengaliRegex = RegExp(r'[\u0980-\u09FF]');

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

  /// Shapes complex scripts (such as Bengali conjuncts and vowel signs) using
  /// Flutter's native HarfBuzz/Skia engine and embeds a crisp 3x PNG into the PDF.
  /// Returns a native [pw.Text] directly for pure ASCII/Latin strings.
  static Future<pw.Widget> _shapedText(
    String text, {
    double fontSize = 8.5,
    bool bold = false,
    PdfColor color = PdfColors.black,
    pw.TextAlign textAlign = pw.TextAlign.left,
    double maxWidthPt = 190,
  }) async {
    if (!_bengaliRegex.hasMatch(text)) {
      return pw.Text(
        text,
        textAlign: textAlign,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
        ),
      );
    }

    try {
      const double scale = 3.0;
      final flutterColor = ui.Color(color.toInt());
      final flutterAlign = switch (textAlign) {
        pw.TextAlign.center => ui.TextAlign.center,
        pw.TextAlign.right => ui.TextAlign.right,
        _ => ui.TextAlign.left,
      };

      final textPainter = painting.TextPainter(
        text: painting.TextSpan(
          text: text,
          style: painting.TextStyle(
            fontSize: fontSize * scale,
            fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
            color: flutterColor,
            height: 1.25,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        textAlign: flutterAlign,
      )..layout(maxWidth: maxWidthPt * scale);

      final imgWidth = textPainter.width.ceil().clamp(1, 2000);
      final imgHeight = textPainter.height.ceil().clamp(1, 2000);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      textPainter.paint(canvas, ui.Offset.zero);
      final picture = recorder.endRecording();
      final image = await picture.toImage(imgWidth, imgHeight);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (byteData != null) {
        final memImage = pw.MemoryImage(byteData.buffer.asUint8List());
        final alignment = switch (textAlign) {
          pw.TextAlign.center => pw.Alignment.center,
          pw.TextAlign.right => pw.Alignment.centerRight,
          _ => pw.Alignment.centerLeft,
        };
        return pw.Align(
          alignment: alignment,
          child: pw.Image(
            memImage,
            width: imgWidth / scale,
            height: imgHeight / scale,
          ),
        );
      }
    } catch (_) {
      // Fall back to pw.Text if Skia canvas is unavailable.
    }

    return pw.Text(
      text,
      textAlign: textAlign,
      style: pw.TextStyle(
        fontSize: fontSize,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: color,
      ),
    );
  }

  static String safeFileName(OrderModel order, {bool isRefund = false}) {
    final raw = order.posReference.isNotEmpty
        ? order.posReference
        : (order.ticketCode.isNotEmpty ? order.ticketCode : order.uuid);
    final sanitized = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    final prefix = (isRefund || order.isRefund) ? 'MetaPOS_Refund' : 'MetaPOS_Receipt';
    return '${prefix}_$sanitized.pdf';
  }

  /// Resolves a non-colliding file path in [dir] so repeated downloads create
  /// distinct files (`name.pdf`, `name (1).pdf`, `name (2).pdf`, ...).
  static Future<File> resolveUniqueFile(Directory dir, String fileName) async {
    var candidate = File(p.join(dir.path, fileName));
    if (!await candidate.exists()) {
      return candidate;
    }
    final base = p.basenameWithoutExtension(fileName);
    final ext = p.extension(fileName);
    var index = 1;
    while (await candidate.exists()) {
      candidate = File(p.join(dir.path, '$base ($index)$ext'));
      index++;
    }
    return candidate;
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

    final effectiveStoreName = (storeName != null && storeName.trim().isNotEmpty)
        ? storeName.trim()
        : 'MetaPOS BD';

    final storeHeaderWidget = await _shapedText(
      effectiveStoreName,
      fontSize: 13,
      bold: true,
      textAlign: pw.TextAlign.center,
      maxWidthPt: 200,
    );

    final cashierWidget = (cashierName != null && cashierName.trim().isNotEmpty)
        ? await _shapedText(
            cashierName.trim(),
            fontSize: 8,
            bold: true,
            textAlign: pw.TextAlign.right,
            maxWidthPt: 135,
          )
        : null;

    final customerWidget = (customerName != null && customerName.trim().isNotEmpty)
        ? await _shapedText(
            customerName.trim(),
            fontSize: 8,
            bold: true,
            textAlign: pw.TextAlign.right,
            maxWidthPt: 135,
          )
        : null;

    final lineNameWidgets = <pw.Widget>[];
    for (final line in order.lines) {
      lineNameWidgets.add(
        await _shapedText(
          line.productName,
          fontSize: 8.5,
          maxWidthPt: 100,
        ),
      );
    }

    final paymentLabelWidgets = <pw.Widget>[];
    for (final pay in order.payments) {
      paymentLabelWidgets.add(
        await _shapedText(
          pay.paymentMethodName ?? 'Payment #${pay.paymentMethodId}',
          fontSize: 8.5,
          maxWidthPt: 115,
        ),
      );
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              storeHeaderWidget,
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
              if (cashierWidget != null) _metaWidgetRow('Cashier', cashierWidget),
              if (customerWidget != null) _metaWidgetRow('Customer', customerWidget),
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
              for (var i = 0; i < order.lines.length; i++) ...[
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      flex: 5,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          lineNameWidgets[i],
                          pw.Text(
                            '${order.lines[i].qty.toStringAsFixed(order.lines[i].qty == order.lines[i].qty.roundToDouble() ? 0 : 2)} x ${order.lines[i].priceUnit.toStringAsFixed(2)}'
                            '${order.lines[i].discount > 0 ? ' (-${order.lines[i].discount.toStringAsFixed(0)}%)' : ''}',
                            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
                          ),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        order.lines[i].qty.toStringAsFixed(
                            order.lines[i].qty == order.lines[i].qty.roundToDouble() ? 0 : 2),
                        textAlign: pw.TextAlign.right,
                        style: const pw.TextStyle(fontSize: 8.5),
                      ),
                    ),
                    pw.Expanded(
                      flex: 3,
                      child: pw.Text(
                        order.lines[i].priceSubtotalIncl.toStringAsFixed(2),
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
                for (var i = 0; i < order.payments.length; i++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 1.5),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Expanded(child: paymentLabelWidgets[i]),
                        pw.Text(
                          _formatAmount(order.payments[i].amount),
                          style: const pw.TextStyle(fontSize: 8.5),
                        ),
                      ],
                    ),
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
    return _metaWidgetRow(
      label,
      pw.Text(
        value,
        textAlign: pw.TextAlign.right,
        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
      ),
    );
  }

  static pw.Widget _metaWidgetRow(String label, pw.Widget valueWidget) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Text('$label:', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
          pw.SizedBox(width: 8),
          pw.Expanded(child: valueWidget),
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

  /// Saves a fresh copy of the generated PDF receipt to the device Downloads
  /// folder (or app documents directory when public Downloads is not writable)
  /// using a unique filename on every call, and returns the saved path.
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
        final target = await resolveUniqueFile(dir, fileName);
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
