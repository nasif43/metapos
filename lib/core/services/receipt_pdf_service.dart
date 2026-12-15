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

import '../../data/models/dashboard_model.dart';
import '../../data/models/order_model.dart';
import '../utils/currency_formatter.dart';

/// Builds real PDF receipts and sales reports, and connects to Android's native
/// print spooler, native share sheet, and public Downloads storage.
class ReceiptPdfService {
  const ReceiptPdfService._();

  static const MethodChannel _downloadsChannel =
      MethodChannel('com.metaposbd.metapos/downloads');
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
              if (!effectiveRefund && order.totalDiscountAmount > 0) ...[
                _totalRow('Subtotal (Gross)', _formatAmount(order.grossSubtotal)),
                _totalRow(
                  'Discount',
                  '-${_formatAmount(order.totalDiscountAmount)}',
                  bold: true,
                ),
              ] else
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

  /// Saves [bytes] as [fileName] into Android public Downloads via MediaStore
  /// when available, falling back cleanly to writable app directories on
  /// legacy/non-Android platforms or when the platform plugin is unavailable.
  static Future<String> savePdfToDownloads(
    Uint8List bytes,
    String fileName,
  ) async {
    if (Platform.isAndroid) {
      try {
        final saved = await _downloadsChannel.invokeMethod<String>(
          'savePdfToDownloads',
          <String, dynamic>{
            'fileName': fileName,
            'bytes': bytes,
            'mimeType': 'application/pdf',
          },
        );
        if (saved != null && saved.trim().isNotEmpty) {
          return saved;
        }
      } on MissingPluginException {
        // Headless unit test or platform without channel handler: fall back below.
      } on PlatformException {
        // Legacy Android without storage permission or MediaStore failure: fall back below.
      }
    }

    final candidates = <Directory>[];
    try {
      final dlDir = await getDownloadsDirectory();
      if (dlDir != null) candidates.add(dlDir);
    } catch (_) {
      // Ignore if downloads directory is unsupported on platform/test.
    }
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
        // Try the next writable directory cleanly.
      }
    }

    throw const FileSystemException('Could not find a writable folder for PDF.');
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
    return savePdfToDownloads(bytes, fileName);
  }

  /// Returns a sanitized filename for an A4 Sales Report PDF.
  static String safeReportFileName({
    String? dateFrom,
    String? dateTo,
    String? counterLabel,
  }) {
    final from = dateFrom?.trim() ?? '';
    final to = dateTo?.trim() ?? '';
    final String periodRaw;
    if (from.isNotEmpty && to.isNotEmpty) {
      periodRaw = '${from}_to_$to';
    } else if (from.isNotEmpty) {
      periodRaw = from;
    } else if (to.isNotEmpty) {
      periodRaw = to;
    } else {
      final dhakaNow = DateTime.now().toUtc().add(const Duration(hours: 6));
      periodRaw = DateFormat('yyyy-MM-dd').format(dhakaNow);
    }

    final sanitizedPeriod = periodRaw
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');

    final counterClean = (counterLabel ?? '')
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');

    final buffer = StringBuffer('MetaPOS_Sales_Report');
    if (sanitizedPeriod.isNotEmpty) {
      buffer.write('_$sanitizedPeriod');
    }
    if (counterClean.isNotEmpty) {
      buffer.write('_$counterClean');
    }
    buffer.write('.pdf');
    return buffer.toString();
  }

  static String _formatReportAmount(double amount) {
    return CurrencyFormatter.formatBDT(amount);
  }

  static String _formatBookQty(double qty) {
    return qty == qty.roundToDouble()
        ? qty.toInt().toString()
        : qty.toStringAsFixed(2);
  }

  /// Generates a multi-page A4 Sales Report PDF aligned 1:1 with Odoo Desktop
  /// KPIs, payment breakdown, and the full itemized sold books list.
  static Future<Uint8List> generateSalesReportPdf(
    DashboardModel data, {
    required bool isBangla,
    List<SoldBookItem>? soldBooks,
    String? dateFrom,
    String? dateTo,
    String? counterLabel,
  }) async {
    final theme = await _loadFontTheme();
    final doc = pw.Document(theme: theme);

    final dhakaNow = DateTime.now().toUtc().add(const Duration(hours: 6));
    final generatedAtStr = DateFormat('dd MMM yyyy, hh:mm a').format(dhakaNow);
    final taxAmount =
        (data.revenue - data.revenueUntaxed).clamp(0.0, double.infinity);

    final effectivePeriod = () {
      final from = dateFrom?.trim() ?? '';
      final to = dateTo?.trim() ?? '';
      if (from.isNotEmpty && to.isNotEmpty) {
        return from == to ? from : '$from — $to';
      }
      if (from.isNotEmpty) return from;
      if (to.isNotEmpty) return to;
      return DateFormat('yyyy-MM-dd').format(dhakaNow);
    }();

    final effectiveCounter =
        (counterLabel != null && counterLabel.trim().isNotEmpty)
            ? counterLabel.trim()
            : (isBangla ? 'সকল কাউন্টার' : 'All Counters');

    final effectiveBooks = soldBooks ??
        data.topTitles
            .where(
              (t) => t.qty > 0 && !t.name.toUpperCase().contains('[DISC]'),
            )
            .map(
              (t) => SoldBookItem(
                productTmplId: t.id,
                name: t.name,
                qty: t.qty,
                revenue: t.revenue,
              ),
            )
            .toList();

    // A4 page width = 595.28 pt; margins = 28 pt each side -> usable width ~ 539 pt.
    final titleWidget = await _shapedText(
      isBangla ? 'মেটাপস বিক্রয় প্রতিবেদন' : 'MetaPOS Sales Report',
      fontSize: 16,
      bold: true,
      color: PdfColors.teal900,
      maxWidthPt: 520,
    );
    final periodWidget = await _shapedText(
      '${isBangla ? 'সময়কাল' : 'Period'}: $effectivePeriod   •   '
      '${isBangla ? 'কাউন্টার' : 'Counter'}: $effectiveCounter',
      fontSize: 9.5,
      color: PdfColors.grey700,
      maxWidthPt: 520,
    );
    final generatedWidget = await _shapedText(
      '${isBangla ? 'তৈরির সময়' : 'Generated'}: $generatedAtStr',
      fontSize: 8.5,
      color: PdfColors.grey600,
      maxWidthPt: 520,
    );

    final kpiSectionTitle = await _shapedText(
      isBangla ? 'আর্থিক ও অর্ডার সারসংক্ষেপ' : 'Financial & Order Summary',
      fontSize: 11.5,
      bold: true,
      color: PdfColors.blueGrey900,
      maxWidthPt: 520,
    );

    final kpiSpecs = <(String, String, bool)>[
      (
        isBangla ? 'আয় (করসহ)' : 'Income (Incl. tax)',
        _formatReportAmount(data.revenue),
        true,
      ),
      (
        isBangla ? 'কর ব্যতীত' : 'Untaxed Revenue',
        _formatReportAmount(data.revenueUntaxed),
        false,
      ),
      (
        isBangla ? 'ভ্যাট' : 'VAT',
        _formatReportAmount(taxAmount),
        false,
      ),
      (
        isBangla ? 'ছাড়' : 'Discount',
        _formatReportAmount(data.discounts),
        false,
      ),
      (
        isBangla ? 'ফেরত' : 'Return',
        _formatReportAmount(data.refunds),
        false,
      ),
      (
        isBangla ? 'অর্ডার' : 'Orders',
        isBangla ? '${data.orders} টি' : '${data.orders}',
        true,
      ),
      (
        isBangla ? 'বিক্রয়কৃত বই' : 'Sold Books',
        isBangla ? '${data.bookCopies} কপি' : '${data.bookCopies}',
        false,
      ),
      (
        isBangla ? 'অর্ডার প্রতি বই' : 'Books per Order',
        CurrencyFormatter.formatDecimal(data.booksPerOrder),
        false,
      ),
      (
        isBangla ? 'ক্যাটালগ বই' : 'Catalog Books',
        isBangla ? '${data.totalCatalogBooks} টি বই' : '${data.totalCatalogBooks}',
        false,
      ),
    ];

    final kpiRows = <(pw.Widget, pw.Widget, bool)>[];
    for (final (label, value, isBold) in kpiSpecs) {
      kpiRows.add((
        await _shapedText(
          label,
          fontSize: 9.5,
          bold: isBold,
          color: PdfColors.blueGrey900,
          maxWidthPt: 280,
        ),
        await _shapedText(
          value,
          fontSize: 9.5,
          bold: isBold,
          color: isBold ? PdfColors.teal900 : PdfColors.black,
          textAlign: pw.TextAlign.right,
          maxWidthPt: 220,
        ),
        isBold,
      ));
    }

    final paymentSectionTitle = await _shapedText(
      isBangla ? 'পেমেন্ট মাধ্যম বিভাজন' : 'Payment Breakdown',
      fontSize: 11.5,
      bold: true,
      color: PdfColors.blueGrey900,
      maxWidthPt: 520,
    );
    final paymentRows = <(pw.Widget, pw.Widget)>[];
    for (final p in data.payments) {
      paymentRows.add((
        await _shapedText(
          isBangla ? '${p.name} (${p.orders} অর্ডার)' : '${p.name} (${p.orders} orders)',
          fontSize: 9.5,
          maxWidthPt: 320,
        ),
        await _shapedText(
          _formatReportAmount(p.amount),
          fontSize: 9.5,
          bold: true,
          textAlign: pw.TextAlign.right,
          maxWidthPt: 180,
        ),
      ));
    }

    final booksSectionTitle = await _shapedText(
      isBangla
          ? 'বই তালিকা ও পরিমাণ (${effectiveBooks.length} টি শিরোনাম)'
          : 'Sold Books & Quantities (${effectiveBooks.length} titles)',
      fontSize: 11.5,
      bold: true,
      color: PdfColors.blueGrey900,
      maxWidthPt: 520,
    );

    final colIdxHeader = await _shapedText(
      '#',
      fontSize: 9,
      bold: true,
      color: PdfColors.white,
      maxWidthPt: 26,
    );
    final colBookHeader = await _shapedText(
      isBangla ? 'বইয়ের নাম' : 'Book Title',
      fontSize: 9,
      bold: true,
      color: PdfColors.white,
      maxWidthPt: 300,
    );
    final colQtyHeader = await _shapedText(
      isBangla ? 'পরিমাণ' : 'Qty',
      fontSize: 9,
      bold: true,
      color: PdfColors.white,
      textAlign: pw.TextAlign.right,
      maxWidthPt: 70,
    );
    final colAmountHeader = await _shapedText(
      isBangla ? 'মূল্য' : 'Amount',
      fontSize: 9,
      bold: true,
      color: PdfColors.white,
      textAlign: pw.TextAlign.right,
      maxWidthPt: 100,
    );

    final bookRowWidgets = <({
      pw.Widget index,
      pw.Widget name,
      pw.Widget qty,
      pw.Widget amount,
    })>[];
    double totalBookQty = 0.0;
    double totalBookRevenue = 0.0;

    for (var i = 0; i < effectiveBooks.length; i++) {
      final item = effectiveBooks[i];
      totalBookQty += item.qty;
      totalBookRevenue += item.revenue;
      bookRowWidgets.add((
        index: await _shapedText(
          '${i + 1}',
          fontSize: 8.5,
          color: PdfColors.grey700,
          maxWidthPt: 26,
        ),
        name: await _shapedText(
          item.name,
          fontSize: 9,
          maxWidthPt: 300,
        ),
        qty: await _shapedText(
          isBangla ? '${_formatBookQty(item.qty)} কপি' : _formatBookQty(item.qty),
          fontSize: 9,
          textAlign: pw.TextAlign.right,
          maxWidthPt: 70,
        ),
        amount: await _shapedText(
          _formatReportAmount(item.revenue),
          fontSize: 9,
          textAlign: pw.TextAlign.right,
          maxWidthPt: 100,
        ),
      ));
    }

    final totalLabelWidget = await _shapedText(
      isBangla ? 'মোট' : 'Total',
      fontSize: 9.5,
      bold: true,
      color: PdfColors.teal900,
      maxWidthPt: 300,
    );
    final totalQtyWidget = await _shapedText(
      isBangla ? '${_formatBookQty(totalBookQty)} কপি' : _formatBookQty(totalBookQty),
      fontSize: 9.5,
      bold: true,
      color: PdfColors.teal900,
      textAlign: pw.TextAlign.right,
      maxWidthPt: 70,
    );
    final totalRevenueWidget = await _shapedText(
      _formatReportAmount(totalBookRevenue),
      fontSize: 9.5,
      bold: true,
      color: PdfColors.teal900,
      textAlign: pw.TextAlign.right,
      maxWidthPt: 100,
    );

    final emptyBooksWidget = effectiveBooks.isEmpty
        ? await _shapedText(
            isBangla
                ? 'এই সময়কালে কোনো বই বিক্রয়ের তথ্য পাওয়া যায়নি।'
                : 'No sold books recorded for this period.',
            fontSize: 9.5,
            color: PdfColors.grey700,
            maxWidthPt: 520,
          )
        : null;

    final footerBrand = await _shapedText(
      'Powered by MetaPOS BD',
      fontSize: 8,
      color: PdfColors.grey600,
      maxWidthPt: 300,
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        footer: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: PdfColors.grey300, width: 0.6),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              footerBrand,
              pw.Text(
                'Page ${context.pageNumber} / ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
              ),
            ],
          ),
        ),
        build: (context) => [
          // Title Banner
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: PdfColors.teal50,
              borderRadius: pw.BorderRadius.circular(6),
              border: pw.Border.all(color: PdfColors.teal200, width: 0.8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                titleWidget,
                pw.SizedBox(height: 4),
                periodWidget,
                pw.SizedBox(height: 2),
                generatedWidget,
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          // KPI Summary Section
          kpiSectionTitle,
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
            columnWidths: const {
              0: pw.FlexColumnWidth(3),
              1: pw.FlexColumnWidth(2),
            },
            children: [
              for (var i = 0; i < kpiRows.length; i++)
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    color: kpiRows[i].$3
                        ? PdfColors.teal50
                        : (i.isEven ? PdfColors.white : PdfColors.grey100),
                  ),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: kpiRows[i].$1,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: kpiRows[i].$2,
                    ),
                  ],
                ),
            ],
          ),

          // Payment Breakdown Section
          if (paymentRows.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            paymentSectionTitle,
            pw.SizedBox(height: 6),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
              columnWidths: const {
                0: pw.FlexColumnWidth(3),
                1: pw.FlexColumnWidth(2),
              },
              children: [
                for (var i = 0; i < paymentRows.length; i++)
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: i.isEven ? PdfColors.white : PdfColors.grey100,
                    ),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: paymentRows[i].$1,
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: paymentRows[i].$2,
                      ),
                    ],
                  ),
              ],
            ),
          ],

          // Itemized Sold Books Section
          pw.SizedBox(height: 16),
          booksSectionTitle,
          pw.SizedBox(height: 6),
          if (emptyBooksWidget != null)
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: emptyBooksWidget,
            )
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
              columnWidths: const {
                0: pw.FixedColumnWidth(32),
                1: pw.FlexColumnWidth(5),
                2: pw.FixedColumnWidth(80),
                3: pw.FixedColumnWidth(112),
              },
              children: [
                pw.TableRow(
                  repeat: true,
                  decoration: const pw.BoxDecoration(color: PdfColors.teal800),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7,
                      ),
                      child: colIdxHeader,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      child: colBookHeader,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      child: colQtyHeader,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      child: colAmountHeader,
                    ),
                  ],
                ),
                for (var i = 0; i < bookRowWidgets.length; i++)
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: i.isEven ? PdfColors.white : PdfColors.grey100,
                    ),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                        child: bookRowWidgets[i].index,
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: bookRowWidgets[i].name,
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: bookRowWidgets[i].qty,
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: bookRowWidgets[i].amount,
                      ),
                    ],
                  ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.teal50),
                  children: [
                    pw.SizedBox(),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      child: totalLabelWidget,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      child: totalQtyWidget,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      child: totalRevenueWidget,
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );

    return doc.save();
  }

  /// Opens the native Android/OS print dialog for the A4 Sales Report.
  static Future<bool> printSalesReport(
    DashboardModel data, {
    required bool isBangla,
    List<SoldBookItem>? soldBooks,
    String? dateFrom,
    String? dateTo,
    String? counterLabel,
  }) async {
    final fileName = safeReportFileName(
      dateFrom: dateFrom,
      dateTo: dateTo,
      counterLabel: counterLabel,
    );
    return Printing.layoutPdf(
      name: fileName,
      format: PdfPageFormat.a4,
      onLayout: (_) => generateSalesReportPdf(
        data,
        isBangla: isBangla,
        soldBooks: soldBooks,
        dateFrom: dateFrom,
        dateTo: dateTo,
        counterLabel: counterLabel,
      ),
    );
  }

  /// Generates the A4 Sales Report PDF into a temp file and opens the native Share Sheet.
  static Future<void> shareSalesReport(
    DashboardModel data, {
    required bool isBangla,
    List<SoldBookItem>? soldBooks,
    String? dateFrom,
    String? dateTo,
    String? counterLabel,
  }) async {
    final bytes = await generateSalesReportPdf(
      data,
      isBangla: isBangla,
      soldBooks: soldBooks,
      dateFrom: dateFrom,
      dateTo: dateTo,
      counterLabel: counterLabel,
    );
    final fileName = safeReportFileName(
      dateFrom: dateFrom,
      dateTo: dateTo,
      counterLabel: counterLabel,
    );
    final tempDir = await getTemporaryDirectory();
    final file = File(p.join(tempDir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);

    final periodText = (dateFrom != null && dateTo != null)
        ? '$dateFrom to $dateTo'
        : (dateFrom ?? dateTo ?? '');

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf', name: fileName)],
        subject: isBangla ? 'মেটাপস বিক্রয় প্রতিবেদন' : 'MetaPOS Sales Report',
        text: periodText.isNotEmpty
            ? 'MetaPOS Sales Report ($periodText)'
            : 'MetaPOS Sales Report',
      ),
    );
  }

  /// Generates and saves the A4 Sales Report PDF to public Downloads (or app fallback)
  /// and returns the saved path or MediaStore display path.
  static Future<String> downloadSalesReportPdf(
    DashboardModel data, {
    required bool isBangla,
    List<SoldBookItem>? soldBooks,
    String? dateFrom,
    String? dateTo,
    String? counterLabel,
  }) async {
    final bytes = await generateSalesReportPdf(
      data,
      isBangla: isBangla,
      soldBooks: soldBooks,
      dateFrom: dateFrom,
      dateTo: dateTo,
      counterLabel: counterLabel,
    );
    final fileName = safeReportFileName(
      dateFrom: dateFrom,
      dateTo: dateTo,
      counterLabel: counterLabel,
    );
    return savePdfToDownloads(bytes, fileName);
  }
}
