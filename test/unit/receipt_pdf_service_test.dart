import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metapos/core/services/receipt_pdf_service.dart';
import 'package:metapos/data/local/database_helper.dart';
import 'package:metapos/data/local/offline_queue_repository.dart';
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
}
