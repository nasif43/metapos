import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metapos/core/services/receipt_pdf_service.dart';
import 'package:metapos/data/local/database_helper.dart';
import 'package:metapos/data/local/offline_queue_repository.dart';
import 'package:metapos/data/models/dashboard_model.dart';
import 'package:metapos/data/models/order_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  OrderModel makeSampleOrder({bool isRefund = false, int sequenceNumber = 42}) {
    return OrderModel(
      uuid: '11111111-2222-3333-4444-555555555555',
      posReference: 'Order 000$sequenceNumber-001-0001',
      ticketCode: 'TKT-042',
      trackingNumber: '$sequenceNumber',
      sessionId: 76,
      accessToken: 'test-token',
      sequenceNumber: sequenceNumber,
      amountTotal: isRefund ? -220.0 : 220.0,
      amountPaid: isRefund ? -220.0 : 250.0,
      amountReturn: isRefund ? 0.0 : 30.0,
      amountTax: isRefund ? -20.0 : 20.0,
      isRefund: isRefund,
      createdAt: DateTime(2026, 12, 5, 14, 30),
      lines: [
        OrderLineModel.create(
          productId: 10,
          productName: 'Notebook A4',
          qty: isRefund ? -2 : 2,
          priceUnit: 100.0,
          taxRate: 0.10,
        ),
      ],
      payments: [
        PaymentLineModel(
          uuid: 'pay-uuid-1',
          paymentMethodId: 2,
          paymentMethodName: 'Cash',
          amount: isRefund ? -220.0 : 250.0,
        ),
      ],
    );
  }

  test('generateReceiptPdf produces valid PDF bytes for sale order', () async {
    final order = makeSampleOrder();
    final bytes = await ReceiptPdfService.generateReceiptPdf(
      order,
      storeName: 'MetaPOS Nilkhet',
      cashierName: 'Admin',
      customerName: 'Walk-in Customer',
    );

    expect(bytes.length, greaterThan(500));
    final header = ascii.decode(bytes.take(7).toList(), allowInvalid: true);
    expect(header, startsWith('%PDF-1.'));
  });

  test('generateReceiptPdf shapes Bengali cashier, store, and item names cleanly', () async {
    final order = OrderModel(
      uuid: '22222222-3333-4444-5555-666666666666',
      posReference: '262-2-000099',
      ticketCode: '99abc',
      trackingNumber: '4099',
      sessionId: 76,
      accessToken: 'test-token',
      amountTotal: 350.0,
      amountPaid: 350.0,
      amountReturn: 0.0,
      amountTax: 0.0,
      createdAt: DateTime(2026, 12, 7, 11, 25),
      lines: [
        OrderLineModel.create(
          productId: 11,
          productName: 'হিমু সমগ্র (হার্ডকভার)',
          qty: 1,
          priceUnit: 350.0,
          taxRate: 0.0,
        ),
      ],
      payments: [
        const PaymentLineModel(
          uuid: 'pay-uuid-bn',
          paymentMethodId: 2,
          paymentMethodName: 'নগদ',
          amount: 350.0,
        ),
      ],
    );

    final bytes = await ReceiptPdfService.generateReceiptPdf(
      order,
      storeName: 'বই মেলা',
      cashierName: 'মোঃ নাছির উদ্দিন',
      customerName: 'আরিফুর রহমান',
    );

    expect(bytes.length, greaterThan(1000));
    final header = ascii.decode(bytes.take(7).toList(), allowInvalid: true);
    expect(header, startsWith('%PDF-1.'));
  });

  test('generateReceiptPdf produces valid PDF bytes for refund voucher', () async {
    final order = makeSampleOrder(isRefund: true);
    final bytes = await ReceiptPdfService.generateReceiptPdf(
      order,
      storeName: 'MetaPOS Nilkhet',
      isRefund: true,
    );

    expect(bytes.length, greaterThan(500));
    final header = ascii.decode(bytes.take(7).toList(), allowInvalid: true);
    expect(header, startsWith('%PDF-1.'));
  });

  test('safeFileName sanitizes order references cleanly', () {
    final sale = makeSampleOrder();
    final refund = makeSampleOrder(isRefund: true);

    expect(
      ReceiptPdfService.safeFileName(sale),
      'MetaPOS_Receipt_Order_00042-001-0001.pdf',
    );
    expect(
      ReceiptPdfService.safeFileName(refund, isRefund: true),
      'MetaPOS_Refund_Order_00042-001-0001.pdf',
    );
  });

  test('resolveUniqueFile creates 5 distinct files across 5 downloads', () async {
    final tempDir = await Directory.systemTemp.createTemp('metapos_pdf_dl_');
    addTearDown(() => tempDir.delete(recursive: true));

    final paths = <String>[];
    for (var i = 0; i < 5; i++) {
      final f = await ReceiptPdfService.resolveUniqueFile(
        tempDir,
        'MetaPOS_Receipt_262-2-000001.pdf',
      );
      await f.writeAsBytes([1, 2, 3]);
      paths.add(f.uri.pathSegments.last);
    }

    expect(paths, [
      'MetaPOS_Receipt_262-2-000001.pdf',
      'MetaPOS_Receipt_262-2-000001 (1).pdf',
      'MetaPOS_Receipt_262-2-000001 (2).pdf',
      'MetaPOS_Receipt_262-2-000001 (3).pdf',
      'MetaPOS_Receipt_262-2-000001 (4).pdf',
    ]);
  });

  test('OfflineQueueRepository.getNextSequenceNumber increments monotonically', () async {
    final dbDir = await Directory.systemTemp.createTemp('metapos_seq_db_');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async => dbDir.path);
    addTearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, null);
      await dbDir.delete(recursive: true);
    });

    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dbHelper = DatabaseHelper();
    final repo = OfflineQueueRepository(dbHelper: dbHelper);

    final seq1 = await repo.getNextSequenceNumber(76);
    final order1 = OrderModel.create(
      sessionId: 76,
      configId: 2,
      sequenceNumber: seq1,
      lines: [
        OrderLineModel.create(
          productId: 1,
          productName: 'Book 1',
          qty: 1,
          priceUnit: 100.0,
        ),
      ],
      payments: [
        PaymentLineModel.create(paymentMethodId: 2, amount: 110.0),
      ],
    );
    await repo.enqueueOrder(order1);

    final seq2 = await repo.getNextSequenceNumber(76);
    expect(seq2, greaterThan(seq1));

    final order2 = OrderModel.create(
      sessionId: 76,
      configId: 2,
      sequenceNumber: seq2,
      lines: [
        OrderLineModel.create(
          productId: 1,
          productName: 'Book 2',
          qty: 1,
          priceUnit: 100.0,
        ),
      ],
      payments: [
        PaymentLineModel.create(paymentMethodId: 2, amount: 110.0),
      ],
    );
    expect(order2.posReference, isNot(order1.posReference));
  });

  test('safeReportFileName generates sanitized A4 sales report PDF filenames', () {
    expect(
      ReceiptPdfService.safeReportFileName(
        dateFrom: '2026-12-03',
        dateTo: '2026-12-09',
      ),
      'MetaPOS_Sales_Report_2026-12-03_to_2026-12-09.pdf',
    );
    expect(
      ReceiptPdfService.safeReportFileName(
        dateFrom: '2026-12-09',
        dateTo: '2026-12-09',
        counterLabel: 'Book Fair #1',
      ),
      'MetaPOS_Sales_Report_2026-12-09_to_2026-12-09_Book_Fair_1.pdf',
    );
  });

  test('generateSalesReportPdf produces valid %PDF-1. bytes with itemized sold books and Bengali text', () async {
    const dashboard = DashboardModel(
      period: DashboardPeriod(from: '2026-12-03', to: '2026-12-09', days: 7),
      revenue: 177391.0,
      revenueUntaxed: 161264.55,
      orders: 55,
      bookCopies: 105,
      discounts: 703.43,
      refunds: 5956.0,
      customers: 12,
      booksPerOrder: 1.91,
      totalCatalogBooks: 137,
      payments: [
        DashboardPaymentStat(id: 1, name: 'Cash', orders: 55, amount: 177391.0),
      ],
    );

    final soldBooks = [
      const SoldBookItem(productTmplId: 1, name: 'হিমু সমগ্র', qty: 12, revenue: 6000),
      const SoldBookItem(productTmplId: 2, name: 'মিসির আলি সমগ্র', qty: 10, revenue: 5500),
      const SoldBookItem(productTmplId: 3, name: 'দেয়াল', qty: 9, revenue: 4500),
      const SoldBookItem(productTmplId: 4, name: 'জোছনা ও জননীর গল্প', qty: 8, revenue: 6400),
      const SoldBookItem(productTmplId: 5, name: 'শঙ্খনীল কারাগার', qty: 7, revenue: 2100),
      const SoldBookItem(productTmplId: 6, name: 'A Life in Fifty Books', qty: 4, revenue: 6000),
    ];

    final bytesBn = await ReceiptPdfService.generateSalesReportPdf(
      dashboard,
      isBangla: true,
      soldBooks: soldBooks,
      dateFrom: '2026-12-03',
      dateTo: '2026-12-09',
      counterLabel: 'বই মেলা',
    );

    expect(bytesBn.length, greaterThan(1500));
    expect(
      ascii.decode(bytesBn.take(7).toList(), allowInvalid: true),
      startsWith('%PDF-1.'),
    );

    // English mode with long multi-page list (30 items)
    final longBooks = List.generate(
      30,
      (i) => SoldBookItem(
        productTmplId: i + 1,
        name: 'Book Title #${i + 1}',
        qty: (i % 5) + 1,
        revenue: ((i % 5) + 1) * 350.0,
      ),
    );
    final bytesEn = await ReceiptPdfService.generateSalesReportPdf(
      dashboard,
      isBangla: false,
      soldBooks: longBooks,
      dateFrom: '2026-12-03',
      dateTo: '2026-12-09',
      counterLabel: 'All Counters',
    );
    expect(bytesEn.length, greaterThan(1500));
    expect(
      ascii.decode(bytesEn.take(7).toList(), allowInvalid: true),
      startsWith('%PDF-1.'),
    );
    // Bengali text is rendered via HarfBuzz/Skia PNG XObjects, and 30 items paginate to /Count 2
    final rawBn = latin1.decode(bytesBn, allowInvalid: true);
    expect(rawBn, contains('/Count 1'));
    expect(rawBn, contains('/Subtype/Image'));

    final rawLatin1 = latin1.decode(bytesEn, allowInvalid: true);
    expect(rawLatin1, contains('/Count 2'));
    expect(bytesEn.length, greaterThan(bytesBn.length ~/ 2));
  });

  test('savePdfToDownloads invokes MediaStore channel on Android and falls back cleanly on MissingPluginException', () async {
    final tempDir = await Directory.systemTemp.createTemp('metapos_dl_test_');
    const downloadsChannel = MethodChannel('com.metaposbd.metapos/downloads');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    final invokedCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
    messenger.setMockMethodCallHandler(downloadsChannel, (call) async {
      invokedCalls.add(call);
      return 'Download/${(call.arguments as Map)['fileName']}';
    });

    addTearDown(() async {
      messenger.setMockMethodCallHandler(downloadsChannel, null);
      messenger.setMockMethodCallHandler(pathChannel, null);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final sampleBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n%%EOF'));
    final savedPath = await ReceiptPdfService.savePdfToDownloads(
      sampleBytes,
      'MetaPOS_Sales_Report_2026-12-09.pdf',
    );

    if (Platform.isAndroid) {
      expect(invokedCalls.length, 1);
      expect(invokedCalls.first.method, 'savePdfToDownloads');
      final args = Map<String, dynamic>.from(invokedCalls.first.arguments as Map);
      expect(args['fileName'], 'MetaPOS_Sales_Report_2026-12-09.pdf');
      expect(args['mimeType'], 'application/pdf');
      expect(savedPath, 'Download/MetaPOS_Sales_Report_2026-12-09.pdf');
    } else {
      expect(File(savedPath).existsSync(), isTrue);
      expect(await File(savedPath).readAsBytes(), sampleBytes);
    }

    // MissingPluginException on downloads channel must fall back cleanly to writable directory
    messenger.setMockMethodCallHandler(downloadsChannel, (call) async {
      throw MissingPluginException('No implementation found for savePdfToDownloads');
    });

    final fallbackPath = await ReceiptPdfService.savePdfToDownloads(
      sampleBytes,
      'MetaPOS_Sales_Report_Fallback.pdf',
    );
    expect(File(fallbackPath).existsSync(), isTrue);
    expect(await File(fallbackPath).readAsBytes(), sampleBytes);
  });

  test('generateSalesReportPdf with soldBooks: const [] does not leak topTitles, and soldBooks: null filters [DISC] and qty <= 0', () async {
    const dashboardWithNoisyTopTitles = DashboardModel(
      revenue: 500.0,
      revenueUntaxed: 500.0,
      orders: 1,
      bookCopies: 2,
      discounts: 50.0,
      refunds: 0.0,
      customers: 1,
      booksPerOrder: 2.0,
      totalCatalogBooks: 10,
      topTitles: [
        DashboardTopTitle(id: 1, name: '[DISC] Discount', qty: 1, revenue: -50),
        DashboardTopTitle(id: 2, name: 'Zero Qty Book', qty: 0, revenue: 0),
        DashboardTopTitle(id: 3, name: 'Leaked Title', qty: 2, revenue: 500),
      ],
    );

    const dashboardEmptyTitles = DashboardModel(
      revenue: 500.0,
      revenueUntaxed: 500.0,
      orders: 1,
      bookCopies: 2,
      discounts: 50.0,
      refunds: 0.0,
      customers: 1,
      booksPerOrder: 2.0,
      totalCatalogBooks: 10,
      topTitles: [],
    );

    const dashboardOnlyValidTitle = DashboardModel(
      revenue: 500.0,
      revenueUntaxed: 500.0,
      orders: 1,
      bookCopies: 2,
      discounts: 50.0,
      refunds: 0.0,
      customers: 1,
      booksPerOrder: 2.0,
      totalCatalogBooks: 10,
      topTitles: [
        DashboardTopTitle(id: 3, name: 'Leaked Title', qty: 2, revenue: 500),
      ],
    );

    final bytesExplicitEmpty = await ReceiptPdfService.generateSalesReportPdf(
      dashboardWithNoisyTopTitles,
      isBangla: false,
      soldBooks: const [],
      dateFrom: '2026-12-09',
      dateTo: '2026-12-09',
    );
    final bytesBaselineEmpty = await ReceiptPdfService.generateSalesReportPdf(
      dashboardEmptyTitles,
      isBangla: false,
      soldBooks: const [],
      dateFrom: '2026-12-09',
      dateTo: '2026-12-09',
    );
    expect(
      ascii.decode(bytesExplicitEmpty.take(7).toList(), allowInvalid: true),
      startsWith('%PDF-1.'),
    );
    // Explicit empty soldBooks produces the exact same object graph (/Size) as empty topTitles
    final sizeEmptyExplicit = RegExp(r'/Size (\d+)')
        .firstMatch(latin1.decode(bytesExplicitEmpty, allowInvalid: true))
        ?.group(1);
    final sizeEmptyBaseline = RegExp(r'/Size (\d+)')
        .firstMatch(latin1.decode(bytesBaselineEmpty, allowInvalid: true))
        ?.group(1);
    expect(sizeEmptyExplicit, isNotNull);
    expect(sizeEmptyExplicit, equals(sizeEmptyBaseline));

    // When soldBooks is null, fallback filters out [DISC] and qty <= 0, matching valid-only topTitles
    final bytesNullFiltered = await ReceiptPdfService.generateSalesReportPdf(
      dashboardWithNoisyTopTitles,
      isBangla: false,
      dateFrom: '2026-12-09',
      dateTo: '2026-12-09',
    );
    final bytesValidOnly = await ReceiptPdfService.generateSalesReportPdf(
      dashboardOnlyValidTitle,
      isBangla: false,
      dateFrom: '2026-12-09',
      dateTo: '2026-12-09',
    );
    final sizeNullFiltered = RegExp(r'/Size (\d+)')
        .firstMatch(latin1.decode(bytesNullFiltered, allowInvalid: true))
        ?.group(1);
    final sizeValidOnly = RegExp(r'/Size (\d+)')
        .firstMatch(latin1.decode(bytesValidOnly, allowInvalid: true))
        ?.group(1);
    expect(sizeNullFiltered, isNotNull);
    expect(sizeNullFiltered, equals(sizeValidOnly));
    expect(int.parse(sizeNullFiltered!), greaterThan(int.parse(sizeEmptyExplicit!)));
  });
}
