import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:metapos/core/services/receipt_pdf_service.dart';
import 'package:metapos/data/models/order_model.dart';

void main() {
  OrderModel makeSampleOrder({bool isRefund = false}) {
    return OrderModel(
      uuid: '11111111-2222-3333-4444-555555555555',
      posReference: 'Order 00042-001-0001',
      ticketCode: 'TKT-042',
      trackingNumber: '42',
      sessionId: 76,
      accessToken: 'test-token',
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
}
