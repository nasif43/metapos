import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metapos/core/theme/app_theme.dart';
import 'package:metapos/data/models/dashboard_model.dart';
import 'package:metapos/data/remote/json_rpc_client.dart';
import 'package:metapos/data/remote/odoo_dashboard_service.dart';
import 'package:metapos/presentation/screens/dashboard/dashboard_screen.dart';
import 'package:metapos/providers/auth_provider.dart';
import 'package:metapos/providers/dashboard_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final mockOdooDashboardJson = {
    'period': {'from': '2026-12-03', 'to': '2026-12-09', 'days': 7},
    'kpis': {
      'orders': 55,
      'revenue': 177391.0,
      'revenue_untaxed': 161264.55,
      'refunds': 5956.0,
      'customers': 12,
      'copies': 110.0,
      'book_copies': 105.0,
      'discounts': 703.43,
      'books_per_order': 1.9090909,
    },
    'previous': {
      'orders': 40,
      'revenue': 116630.89,
      'revenue_untaxed': 106260.3,
      'refunds': 2810.0,
      'customers': 7,
      'copies': 80.0,
      'book_copies': 75.0,
      'discounts': 5819.71,
      'books_per_order': 1.88,
    },
    'open_sessions': 1,
    'catalogue': {'books': 137},
    'daily': [
      {'day': '2026-12-08', 'orders': 10, 'revenue': 32000.0},
      {'day': '2026-12-09', 'orders': 5, 'revenue': 25427.0},
    ],
    'hourly': [
      {'hour': 14, 'orders': 5, 'revenue': 25427.0},
    ],
    'top_titles': [
      {
        'id': 260,
        'name': 'An Anthology of Contemporary Bengali Plays by Bratya Basu',
        'isbn': '9793224729918',
        'authors': 'শুভংকর ঘোষ',
        'qty': 1.0,
        'revenue': 4500.0,
      },
      {
        'id': 269,
        'name': 'Animals',
        'isbn': '9798537787600',
        'authors': 'সুব্রত মুখোপাধ্যায়',
        'qty': 1.0,
        'revenue': 4500.0,
      },
    ],
    'genres': [
      {
        'id': 131,
        'name': 'থ্রিলার, রহস্য ও গোয়েন্দা কাহিনী',
        'qty': 1.0,
        'revenue': 4500.0,
      },
    ],
    'payments': [
      {
        'id': 1,
        'name': 'Cash',
        'orders': 55,
        'amount': 177391.0,
      },
    ],
    'sessions': [
      {
        'id': 23,
        'name': 'Book Fair/00014',
        'config': 'Book Fair',
        'user': 'Administrator',
        'state': 'opened',
        'state_label': 'In Progress',
        'start_at': '2026-11-21 02:18',
        'stop_at': '',
        'orders': 347,
        'revenue': 125520.89,
        'cash_difference': 0.0,
      },
    ],
    'currency': 'BDT',
  };

  group('Dashboard Functional Model Tests', () {
    test('DashboardModel.fromJson correctly deserializes Desktop-aligned Odoo 19 telemetry', () {
      final model = DashboardModel.fromJson(mockOdooDashboardJson);

      expect(model.period?.from, '2026-12-03');
      expect(model.period?.to, '2026-12-09');
      expect(model.period?.days, 7);
      expect(model.revenue, 177391.0);
      expect(model.revenueUntaxed, 161264.55);
      expect(model.orders, 55);
      // Must parse book_copies (105), NOT copies (110)
      expect(model.bookCopies, 105);
      expect(model.discounts, 703.43);
      expect(model.refunds, 5956.0);
      expect(model.customers, 12);
      expect(model.booksPerOrder, closeTo(1.9090909, 0.0001));
      expect(model.totalCatalogBooks, 137);

      // Previous period telemetry
      expect(model.previousOrders, 40);
      expect(model.previousRevenue, 116630.89);
      expect(model.previousDiscounts, 5819.71);

      // Daily & Hourly breakdowns
      expect(model.daily.length, 2);
      expect(model.daily.last.day, '2026-12-09');
      expect(model.daily.last.revenue, 25427.0);
      expect(model.hourly.length, 1);
      expect(model.hourly.first.orders, 5);

      // Payments breakdown
      expect(model.payments.length, 1);
      expect(model.payments.first.name, 'Cash');
      expect(model.payments.first.amount, 177391.0);

      // Top titles
      expect(model.topTitles.length, 2);
      expect(
        model.topTitles.first.name,
        'An Anthology of Contemporary Bengali Plays by Bratya Basu',
      );
      expect(model.topTitles.first.authors, 'শুভংকর ঘোষ');
      expect(model.topTitles.first.revenue, 4500.0);

      // Genres
      expect(model.genres.length, 1);
      expect(model.genres.first.name, 'থ্রিলার, রহস্য ও গোয়েন্দা কাহিনী');

      // Sessions
      expect(model.sessions.length, 1);
      expect(model.sessions.first.name, 'Book Fair/00014');
      expect(model.sessions.first.user, 'Administrator');
      expect(model.sessions.first.revenue, 125520.89);
    });

    test('DashboardFilters.fromJson parses counter configs and currency symbol', () {
      final filters = DashboardFilters.fromJson({
        'configs': [
          {'id': 2, 'name': 'নীলক্ষেত'},
          {'id': 1, 'name': 'বই মেলা'},
        ],
        'currency': {'symbol': '৳', 'position': 'after', 'digits': 0},
      });

      expect(filters.configs.length, 2);
      expect(filters.configs[0].id, 2);
      expect(filters.configs[0].name, 'নীলক্ষেত');
      expect(filters.configs[1].id, 1);
      expect(filters.configs[1].name, 'বই মেলা');
      expect(filters.currencySymbol, '৳');
    });

    test('OdooDashboardService.fetchSoldBooksReport uses Dhaka UTC-6 bounds and filters non-books/returns', () async {
      late Map<String, dynamic> capturedParams;

      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        capturedParams = Map<String, dynamic>.from(body['params'] as Map);
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'jsonrpc': '2.0',
            'result': [
              {
                'product_tmpl_id': [101, 'হিমু সমগ্র'],
                'qty:sum': 4.0,
                'price_total:sum': 2000.0,
              },
              {
                'product_tmpl_id': [102, 'মিসির আলি সমগ্র'],
                'qty:sum': 6.0,
                'price_total:sum': 3600.0,
              },
              {
                // Fully returned book -> excluded
                'product_tmpl_id': [103, 'Returned Book'],
                'qty:sum': 0.0,
                'price_total:sum': 0.0,
              },
              {
                // Missing template -> excluded
                'product_tmpl_id': false,
                'qty:sum': 1.0,
                'price_total:sum': 50.0,
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = OdooDashboardService(
        client: OdooJsonRpcClient(
          baseUrl: 'https://demostore.metaposbd.com',
          httpClient: mockClient,
        ),
      );

      final items = await service.fetchSoldBooksReport(
        dateFrom: '2026-12-09',
        dateTo: '2026-12-09',
        configIds: [1, 2],
      );

      expect(capturedParams['model'], 'book.sale.report');
      expect(capturedParams['method'], 'formatted_read_group');
      final domain = (capturedParams['args'] as List).first as List;
      expect(
        domain,
        equals([
          ['date', '>=', '2026-12-08 18:00:00'],
          ['date', '<', '2026-12-09 18:00:00'],
          ['is_book', '=', true],
          ['config_id', 'in', [1, 2]],
        ]),
      );

      // Sorted descending by qty, with returned/false excluded
      expect(items.length, 2);
      expect(items[0].name, 'মিসির আলি সমগ্র');
      expect(items[0].qty, 6.0);
      expect(items[1].name, 'হিমু সমগ্র');
      expect(items[1].qty, 4.0);
    });
  });

  group('Dashboard Counter & Date Filter Provider Tests', () {
    test('Counter filter (All/Single/Multi) and date presets pass params and bypass stale cache', () async {
      final recordedCalls = <Map<String, dynamic>>[];

      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final params = Map<String, dynamic>.from(body['params'] as Map);
        final model = params['model'] as String;
        final method = params['method'] as String;

        if (model == 'book.fair.dashboard' && method == 'get_filters') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'jsonrpc': '2.0',
              'result': {
                'configs': [
                  {'id': 2, 'name': 'নীলক্ষেত'},
                  {'id': 1, 'name': 'বই মেলা'},
                ],
                'currency': {'symbol': '৳'},
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (model == 'book.fair.dashboard' && method == 'get_dashboard_data') {
          final kwargs = Map<String, dynamic>.from(params['kwargs'] as Map);
          recordedCalls.add(kwargs);
          final configIds = (kwargs['config_ids'] as List?)?.cast<int>() ?? [];
          final rev = configIds.isEmpty
              ? 177391.0
              : (configIds.length == 1 && configIds.first == 1
                  ? 169141.0
                  : 8250.0);
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'jsonrpc': '2.0',
              'result': {
                ...mockOdooDashboardJson,
                'kpis': {
                  ...(mockOdooDashboardJson['kpis'] as Map<String, dynamic>),
                  'revenue': rev,
                },
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        return http.Response(jsonEncode({'jsonrpc': '2.0', 'result': []}), 200);
      });

      final service = OdooDashboardService(
        client: OdooJsonRpcClient(
          baseUrl: 'https://demostore.metaposbd.com',
          httpClient: mockClient,
        ),
      );
      final notifier = DashboardNotifier(dashboardService: service);
      addTearDown(notifier.dispose);

      // Wait for initial 7d fetch launched in constructor
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifier.state.preset, DashboardPeriodPreset.sevenDays);
      expect(recordedCalls.length, 1);
      final expected7d = dhakaDateRangeForPreset(DashboardPeriodPreset.sevenDays);
      expect(recordedCalls.last['date_from'], expected7d.$1);
      expect(recordedCalls.last['date_to'], expected7d.$2);
      expect(recordedCalls.last['config_ids'], isEmpty);
      expect(notifier.state.availableCounters.length, 2);

      // Same-filter non-forced fetch within 2 mins should hit cache (no extra RPC)
      await notifier.fetchDashboard();
      expect(recordedCalls.length, 1);

      // Single counter [1] -> bypasses cache and passes config_ids: [1]
      await notifier.toggleConfig(1);
      expect(recordedCalls.length, 2);
      expect(recordedCalls.last['config_ids'], [1]);
      expect(notifier.state.data.revenue, 169141.0);

      // Multi counter [1, 2] -> passes config_ids: [1, 2]
      await notifier.toggleConfig(2);
      expect(recordedCalls.length, 3);
      expect(recordedCalls.last['config_ids'], [1, 2]);

      // Clear counters -> All Counters []
      await notifier.clearConfigs();
      expect(recordedCalls.length, 4);
      expect(recordedCalls.last['config_ids'], isEmpty);
      expect(notifier.state.data.revenue, 177391.0);

      // Switch preset to today -> passes today's Dhaka date range and bypasses cache
      await notifier.setPreset(DashboardPeriodPreset.today);
      expect(recordedCalls.length, 5);
      final expectedToday = dhakaDateRangeForPreset(DashboardPeriodPreset.today);
      expect(recordedCalls.last['date_from'], expectedToday.$1);
      expect(recordedCalls.last['date_to'], expectedToday.$2);
      expect(recordedCalls.last['config_ids'], isEmpty);
    });

    test('setPreset invalidates in-flight loadSoldBooks so stale response cannot overwrite new filter soldBooks', () async {
      final slowSoldBooksCompleter = Completer<http.Response>();

      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final params = Map<String, dynamic>.from(body['params'] as Map);
        final model = params['model'] as String;
        final method = params['method'] as String;

        if (model == 'book.sale.report' && method == 'formatted_read_group') {
          return slowSoldBooksCompleter.future;
        }
        if (model == 'book.fair.dashboard' && method == 'get_dashboard_data') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'jsonrpc': '2.0',
              'result': mockOdooDashboardJson,
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({'jsonrpc': '2.0', 'result': {}})),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = OdooDashboardService(
        client: OdooJsonRpcClient(
          baseUrl: 'https://demostore.metaposbd.com',
          httpClient: mockClient,
        ),
      );
      final notifier = DashboardNotifier(dashboardService: service);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Start slow 7d sold-books load
      final inFlightLoad = notifier.loadSoldBooks();
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.isLoadingSoldBooks, isTrue);

      // Change preset before the slow load resolves
      await notifier.setPreset(DashboardPeriodPreset.today);
      expect(notifier.state.preset, DashboardPeriodPreset.today);
      expect(notifier.state.soldBooks, isEmpty);
      expect(notifier.state.isLoadingSoldBooks, isFalse);

      // Complete stale 7d response late -> must NOT overwrite today's state
      slowSoldBooksCompleter.complete(
        http.Response.bytes(
          utf8.encode(jsonEncode({
            'jsonrpc': '2.0',
            'result': [
              {
                'product_tmpl_id': [999, 'Stale 7d Book'],
                'qty:sum': 5.0,
                'price_total:sum': 500.0,
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );

      await inFlightLoad;
      expect(notifier.state.soldBooks, isEmpty);
      expect(notifier.state.isLoadingSoldBooks, isFalse);
      expect(notifier.state.lastSoldBooksQueryKey, isNull);
    });
  });

  group('Dashboard Functional Screen Tests', () {
    testWidgets(
        'DashboardScreen renders 7 Desktop KPIs, hides removed metrics, shows Daily Income & Hourly Orders, and supports filters',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.resetPhysicalSize);

      final recordedDashboardCalls = <Map<String, dynamic>>[];

      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final params = Map<String, dynamic>.from(body['params'] as Map);
        final model = params['model'] as String;
        final method = params['method'] as String;

        if (model == 'book.fair.dashboard' && method == 'get_filters') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'jsonrpc': '2.0',
              'result': {
                'configs': [
                  {'id': 2, 'name': 'নীলক্ষেত'},
                  {'id': 1, 'name': 'বই মেলা'},
                ],
                'currency': {'symbol': '৳'},
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (model == 'book.fair.dashboard' && method == 'get_dashboard_data') {
          final kwargs = Map<String, dynamic>.from(params['kwargs'] as Map);
          recordedDashboardCalls.add(kwargs);
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'jsonrpc': '2.0',
              'result': mockOdooDashboardJson,
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        return http.Response(jsonEncode({'jsonrpc': '2.0', 'result': []}), 200);
      });

      final jsonClient = OdooJsonRpcClient(
        baseUrl: 'https://demostore.metaposbd.com',
        httpClient: mockClient,
      );
      final service = OdooDashboardService(client: jsonClient);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            jsonRpcClientProvider.overrideWithValue(jsonClient),
            dashboardServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DashboardScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // 1. Hero banner displays live session name and user from Odoo
      expect(find.textContaining('Book Fair (Book Fair/00014)'), findsOneWidget);
      expect(find.textContaining('Administrator'), findsOneWidget);

      // 2. Removed non-Desktop metrics & charts are NOT rendered
      expect(find.text('বিক্রিত শিরোনাম'), findsNothing);
      expect(find.text('গড় অর্ডার মূল্য'), findsNothing);
      expect(find.text('ঘণ্টা প্রতি বিক্রয়'), findsNothing);

      // 3. All 7 Desktop KPIs ARE rendered
      expect(find.text('আয়'), findsOneWidget);
      expect(find.text('অর্ডার'), findsOneWidget);
      expect(find.text('বিক্রয়কৃত বই'), findsOneWidget);
      expect(find.text('অর্ডার প্রতি বই'), findsOneWidget);
      expect(find.text('1.91'), findsOneWidget); // books_per_order to 2 decimals
      expect(find.text('ছাড়'), findsOneWidget);
      expect(find.text('ফেরত'), findsOneWidget);
      expect(find.text('ক্যাটালগ বই'), findsOneWidget);
      expect(find.text('137 টি বই'), findsOneWidget);

      // 4. Desktop charts ARE rendered
      expect(find.text('দৈনিক আয়'), findsOneWidget);
      expect(find.text('ঘণ্টা প্রতি অর্ডার'), findsOneWidget);

      // 5. Counter filter interaction passes config_ids to service
      await tester.tap(find.text('সকল কাউন্টার'));
      await tester.pumpAndSettle();
      expect(find.text('বই মেলা'), findsOneWidget);
      expect(find.text('নীলক্ষেত'), findsOneWidget);

      await tester.tap(find.text('বই মেলা'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('সম্পন্ন'));
      await tester.pumpAndSettle();

      expect(recordedDashboardCalls.last['config_ids'], [1]);

      // 6. Date preset interaction ('আজ') passes today's date_from/date_to
      await tester.tap(find.text('আজ'));
      await tester.pumpAndSettle();
      final todayRange = dhakaDateRangeForPreset(DashboardPeriodPreset.today);
      expect(recordedDashboardCalls.last['date_from'], todayRange.$1);
      expect(recordedDashboardCalls.last['date_to'], todayRange.$2);
      expect(recordedDashboardCalls.last['config_ids'], [1]);

      // 7. Tap "আয়" card opens bottom sheet with payment breakdown
      await tester.tap(find.text('আয়'));
      await tester.pumpAndSettle();

      expect(find.text('বিক্রয় ও পেমেন্ট বিবরণী'), findsOneWidget);
      expect(find.text('কর ব্যতীত বিক্রয়'), findsOneWidget);
      expect(find.text('Cash (55 orders)'), findsOneWidget);

      // Close bottom sheet
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // 8. Tap "বিক্রয়কৃত বই" card opens top selling books sheet
      await tester.tap(find.text('বিক্রয়কৃত বই'));
      await tester.pumpAndSettle();

      expect(find.text('শীর্ষ বিক্রিত বইসমূহ'), findsOneWidget);
      expect(find.text('Animals'), findsOneWidget);
      expect(find.text('সুব্রত মুখোপাধ্যায়'), findsOneWidget);
    });
  });
}
