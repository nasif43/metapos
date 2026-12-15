import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:metapos/core/utils/currency_formatter.dart';
import 'package:metapos/data/models/order_model.dart';
import 'package:metapos/data/models/partner_model.dart';
import 'package:metapos/data/models/pos_config_model.dart';
import 'package:metapos/data/models/product_model.dart';
import 'package:metapos/presentation/screens/cart/cart_order_screen.dart';
import 'package:metapos/presentation/screens/receipt/order_success_receipt_screen.dart';
import 'package:metapos/providers/cart_provider.dart';
import 'package:metapos/providers/session_provider.dart';

ProductModel _makeBook({
  required int id,
  required String name,
  required double price,
}) {
  return ProductModel(
    id: id,
    name: name,
    displayName: name,
    listPrice: price,
    taxesId: const [1],
  );
}

void main() {
  group('BUG-016 — Decimal dot formatting (2.05)', () {
    test('formatDecimal always uses decimal dot (.) and never comma (,)', () {
      expect(CurrencyFormatter.formatDecimal(2.05), '2.05');
      expect(CurrencyFormatter.formatDecimal(2.05).contains(','), isFalse);
      expect(CurrencyFormatter.formatDecimal(0), '0.00');
      expect(CurrencyFormatter.formatDecimal(3.5), '3.50');
      expect(CurrencyFormatter.formatDecimal(null), '0.00');
      expect(CurrencyFormatter.formatDecimal(double.nan), '0.00');
      expect(CurrencyFormatter.formatDecimal(double.infinity), '0.00');
    });

    test('normalizeNumberInput converts Bengali digits and comma decimal to dot', () {
      expect(CurrencyFormatter.normalizeNumberInput('২,০৫'), '2.05');
      expect(CurrencyFormatter.normalizeNumberInput('১৫০'), '150');
      expect(CurrencyFormatter.normalizeNumberInput('125.50'), '125.50');
    });
  });

  group('BUG-017 — Automatic Customer Account adjustment on product replacement', () {
    test('PosSessionState resolves Cash, Card, and Customer Account cleanly', () {
      const state = PosSessionState(
        selectedConfig: PosConfigModel(
          id: 1,
          name: 'বই মেলা',
          paymentMethodIds: [2, 3, 1],
        ),
        paymentMethods: [
          {
            'id': 2,
            'name': 'Card',
            'type': 'bank',
            'split_transactions': false,
            'is_cash_count': false,
          },
          {
            'id': 3,
            'name': 'Customer Account',
            'type': 'pay_later',
            'split_transactions': true,
            'is_cash_count': false,
          },
          {
            'id': 1,
            'name': 'Cash',
            'type': 'cash',
            'split_transactions': false,
            'is_cash_count': true,
          },
        ],
      );

      expect(state.resolveCashMethodId(), 1);
      expect(state.resolveNonCashMethodId(), 2);
      expect(state.resolveCustomerAccountMethodId(), 3);
      expect(state.resolveCustomerAccountMethodName(), 'Customer Account');
    });

    test('startReplacementCart auto-adjusts net payable when new order exceeds credit', () {
      final notifier = CartNotifier();
      notifier.startReplacementCart(
        creditAmount: 1394.0,
        sourceOrderRef: '263-1-000077',
        customer: const PartnerModel(id: 37, name: 'salma'),
      );

      notifier.addItem(_makeBook(id: 10, name: 'Book A', price: 2640.0));

      expect(notifier.state.hasReplacementCredit, isTrue);
      expect(notifier.state.replacementCreditAmount, 1394.0);
      expect(notifier.state.appliedCustomerAccountCredit, 1394.0);
      expect(notifier.state.netPayableAfterCredit, 1246.0);
      expect(notifier.state.unusedReplacementCredit, 0.0);
      expect(notifier.state.customer?.id, 37);
    });

    test('startReplacementCart zeroes net payable and tracks leftover credit when replacement is cheaper', () {
      final notifier = CartNotifier();
      notifier.startReplacementCart(
        creditAmount: 1394.0,
        sourceOrderRef: '263-1-000077',
      );
      notifier.addItem(_makeBook(id: 11, name: 'Book B', price: 800.0));

      expect(notifier.state.appliedCustomerAccountCredit, 800.0);
      expect(notifier.state.netPayableAfterCredit, 0.0);
      expect(notifier.state.unusedReplacementCredit, 594.0);

      notifier.clearReplacementCredit();
      expect(notifier.state.hasReplacementCredit, isFalse);
      expect(notifier.state.netPayableAfterCredit, 800.0);
    });
  });

  group('BUG-018 — Fixed-amount discount input & BDT discount shown on invoice', () {
    test('setGlobalFixedDiscount preserves exact BDT discount and converts cleanly to OrderModel', () {
      final notifier = CartNotifier();
      notifier.addItem(_makeBook(id: 1, name: 'গল্পগুচ্ছ', price: 600.0));
      notifier.addItem(_makeBook(id: 2, name: 'সঞ্চয়িতা', price: 400.0));

      notifier.setGlobalFixedDiscount(150.0);

      expect(notifier.state.discountType, DiscountType.fixed);
      expect(notifier.state.fixedDiscountAmount, 150.0);
      expect(notifier.state.grossSubtotal, 1000.0);
      expect(notifier.state.totalDiscountAmount, 150.0);
      expect(notifier.state.grandTotal, 850.0);

      final orderLines = notifier.state.items
          .map((i) => i.toOrderLine(isTaxInclusive: true))
          .toList();
      final order = OrderModel.create(
        sessionId: 153,
        lines: orderLines,
        payments: [
          PaymentLineModel.create(
            paymentMethodId: 1,
            paymentMethodName: 'Cash',
            amount: 850.0,
          ),
        ],
      );

      expect(order.amountTotal, 850.0);
      expect(order.totalDiscountAmount, 150.0);
      expect(order.grossSubtotal, 1000.0);
    });

    test('OrderModel.totalDiscountAmount handles Odoo Web negative [DISC] line', () {
      final order = OrderModel.create(
        sessionId: 153,
        lines: [
          OrderLineModel.create(
            productId: 10,
            productName: 'Book X',
            qty: 1,
            priceUnit: 1000.0,
            isTaxInclusive: true,
          ),
          OrderLineModel.create(
            productId: 288,
            productName: 'Discount',
            qty: 1,
            priceUnit: -200.0,
            isTaxInclusive: true,
          ),
        ],
        payments: [
          PaymentLineModel.create(
            paymentMethodId: 1,
            paymentMethodName: 'Cash',
            amount: 800.0,
          ),
        ],
      );

      expect(order.amountTotal, 800.0);
      expect(order.totalDiscountAmount, 200.0);
      expect(order.grossSubtotal, 1000.0);
    });

    testWidgets('inline fixed discount input preserves typed digits without scrambling', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container
          .read(cartProvider.notifier)
          .addItem(_makeBook(id: 5, name: 'পুতুলনাচের ইতিকথা', price: 1000.0));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: CartOrderScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fieldFinder = find.byKey(const ValueKey('inline_fixed_discount_field'));
      expect(fieldFinder, findsOneWidget);

      await tester.tap(fieldFinder);
      await tester.pump();
      await tester.enterText(fieldFinder, '1');
      await tester.pump();
      await tester.enterText(fieldFinder, '15');
      await tester.pump();
      await tester.enterText(fieldFinder, '150');
      await tester.pump();

      final textField = tester.widget<TextField>(fieldFinder);
      expect(textField.controller?.text, '150');
      expect(container.read(cartProvider).fixedDiscountAmount, 150.0);
      expect(container.read(cartProvider).totalDiscountAmount, 150.0);
      expect(container.read(cartProvider).grandTotal, 850.0);
    });

    testWidgets('OrderSuccessReceiptScreen renders Total Discount BDT amount', (tester) async {
      final order = OrderModel.create(
        sessionId: 153,
        lines: [
          OrderLineModel.create(
            productId: 1,
            productName: 'হিমু সমগ্র',
            qty: 2,
            priceUnit: 500.0,
            discount: 15.0,
            isTaxInclusive: true,
          ),
        ],
        payments: [
          PaymentLineModel.create(
            paymentMethodId: 1,
            paymentMethodName: 'Cash',
            amount: 850.0,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            onGenerateRoute: (settings) => MaterialPageRoute<void>(
              settings: RouteSettings(arguments: order),
              builder: (_) => const OrderSuccessReceiptScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('মোট ছাড়'), findsOneWidget);
      expect(find.textContaining('150'), findsWidgets);
    });
  });
}
