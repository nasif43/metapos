import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:metapos/data/models/pos_config_model.dart';
import 'package:metapos/data/remote/json_rpc_client.dart';
import 'package:metapos/data/remote/odoo_auth_service.dart';
import 'package:metapos/presentation/screens/login/session_login_screen.dart';
import 'package:metapos/providers/auth_provider.dart';
import 'package:metapos/providers/session_provider.dart';

class _FakeAuthService extends OdooAuthService {
  final List<String> databasesToReturn;

  _FakeAuthService({
    required this.databasesToReturn,
  }) : super(client: OdooJsonRpcClient(baseUrl: ''));

  @override
  Future<DatabaseDiscoveryResult> fetchDatabases(
    String serverUrl, {
    String? candidateDb,
  }) async {
    final normalized = OdooAuthService.normalizeServerUrl(serverUrl);
    client.setBaseUrl(normalized);
    return DatabaseDiscoveryResult(
      normalizedUrl: normalized,
      databases: databasesToReturn,
    );
  }
}

class _RecordingAuthNotifier extends AuthSessionNotifier {
  final Map<String, String?> savedSettings;

  _RecordingAuthNotifier({
    required super.authService,
    required this.savedSettings,
  });

  @override
  Future<PersistedLoginSettings> loadPersistedLoginSettings() async {
    return PersistedLoginSettings(
      serverUrl: savedSettings['login_server_url'],
      dbName: savedSettings['login_db_name'],
      companyName: savedSettings['cached_store_name'],
    );
  }

  @override
  Future<void> saveServerAndDbSettings({
    required String serverUrl,
    required String dbName,
  }) async {
    final cleanServer = serverUrl.trim();
    final cleanDb = dbName.trim();
    if (cleanServer.isNotEmpty) {
      authService.client.setBaseUrl(cleanServer);
      savedSettings['login_server_url'] = cleanServer;
    }
    if (cleanDb.isNotEmpty) {
      savedSettings['login_db_name'] = cleanDb;
    }
  }
}

void main() {
  group('Production Login Screen, Database Discovery & 5-Tap Server Dialog', () {
    testWidgets(
        'starts with empty production placeholders (no saved demo values or hardcoded stores)',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: SessionLoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Username & password start empty with placeholders, NOT demo 'admin' text
      final usernameField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('login_username_field')),
          matching: find.byType(TextField),
        ),
      );
      final passwordField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('login_password_field')),
          matching: find.byType(TextField),
        ),
      );

      expect(usernameField.controller?.text, isEmpty);
      expect(passwordField.controller?.text, isEmpty);
      expect(usernameField.decoration?.hintText, 'admin@admin.com');
      expect(passwordField.decoration?.hintText, 'admin');

      expect(find.text('বুক স্টোর'), findsOneWidget);
      expect(find.text('লগইন করুন'), findsOneWidget);

      // Server URI, DB, Float, Remember login are hidden
      expect(find.byKey(const ValueKey('server_url_field')), findsNothing);
      expect(find.byKey(const ValueKey('db_name_field')), findsNothing);
      expect(find.text('প্রারম্ভিক নগদ'), findsNothing);
      expect(find.text('লগইন তথ্য সংরক্ষণ করুন'), findsNothing);

      // Hardcoded previous/demo strings must NOT appear
      expect(find.text('বইমেলা স্টল ১'), findsNothing);
      expect(find.text('Book Fair Stall 1'), findsNothing);
      expect(find.text('নীলক্ষেত শাখা'), findsNothing);
      expect(find.text('Nilkhet Branch'), findsNothing);
      expect(find.text('অমর একুশে বইমেলা'), findsNothing);
      expect(find.text('demostore'), findsNothing);
    });

    testWidgets('displays dynamic web book store names from sessionProvider',
        (tester) async {
      final webConfigs = [
        const PosConfigModel(
          id: 1,
          name: 'বই মেলা',
          currentSessionState: 'opened',
        ),
        const PosConfigModel(
          id: 2,
          name: 'নীলক্ষেত',
          currentSessionState: 'closed',
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          sessionProvider.overrideWith((ref) {
            final notifier = PosSessionNotifier(
              sessionService: ref.watch(sessionServiceProvider),
            );
            notifier.state = notifier.state.copyWith(configs: webConfigs);
            return notifier;
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SessionLoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('বই মেলা'), findsOneWidget);
      expect(find.text('নীলক্ষেত'), findsOneWidget);
    });

    testWidgets(
        'tapping 5 times lets user enter URI, fetches available databases, and selects one',
        (tester) async {
      final fakeAuth = _FakeAuthService(
        databasesToReturn: ['prod_books_main', 'prod_books_branch'],
      );
      final savedSettings = <String, String?>{};

      final container = ProviderContainer(
        overrides: [
          authServiceProvider.overrideWithValue(fakeAuth),
          authSessionProvider.overrideWith(
            (ref) => _RecordingAuthNotifier(
              authService: fakeAuth,
              savedSettings: savedSettings,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SessionLoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final target = find.byKey(const ValueKey('server_connection_tap_target'));
      expect(target, findsOneWidget);

      // 4 taps keep Server & DB dialog closed
      for (var i = 0; i < 4; i++) {
        await tester.tap(target);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const ValueKey('server_url_field')), findsNothing);

      // 5th tap reveals Server & DB Connection dialog with default zskm URI
      await tester.tap(target);
      await tester.pumpAndSettle();

      final serverFieldFinder = find.byKey(const ValueKey('server_url_field'));
      expect(serverFieldFinder, findsOneWidget);
      final serverField = tester.widget<TextField>(serverFieldFinder);
      expect(serverField.controller?.text, 'https://zskm.metaposbd.com');
      expect(serverField.decoration?.hintText, 'https://zskm.metaposbd.com');

      // 6th tap outside the modal (barrier) must NOT dismiss the dialog
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(serverFieldFinder, findsOneWidget);

      // Explicitly clicking the cross button closes the modal
      await tester.tap(find.byKey(const ValueKey('close_server_dialog_btn')));
      await tester.pumpAndSettle();
      expect(serverFieldFinder, findsNothing);

      // Re-open with 5 taps, enter URI, load databases, select and save
      for (var i = 0; i < 5; i++) {
        await tester.tap(target);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      // Enter production URI and load available databases
      await tester.enterText(serverFieldFinder, 'books.metaposbd.com');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fetch_databases_btn')));
      await tester.pumpAndSettle();

      // Both databases are displayed and selectable
      expect(find.byKey(const ValueKey('db_option_prod_books_main')), findsOneWidget);
      expect(find.byKey(const ValueKey('db_option_prod_books_branch')), findsOneWidget);

      // Select the second database and save
      await tester.tap(find.byKey(const ValueKey('db_option_prod_books_branch')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('save_server_config_btn')));
      await tester.pumpAndSettle();

      expect(fakeAuth.client.baseUrl, 'https://books.metaposbd.com');
      expect(savedSettings['login_server_url'], 'https://books.metaposbd.com');
      expect(savedSettings['login_db_name'], 'prod_books_branch');
    });

    test('OdooAuthService.fetchDatabases handles /web/database/list and list_db=False fallback',
        () async {
      // 1. Multi-DB server returning list via /web/database/list
      final multiClient = OdooJsonRpcClient(
        baseUrl: '',
        httpClient: MockClient((req) async {
          if (req.url.path == '/web/database/list') {
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': 1,
                'result': ['store_alpha', 'store_beta'],
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );
      final multiService = OdooAuthService(client: multiClient);
      final multiResult = await multiService.fetchDatabases('store.example.com');
      expect(multiResult.normalizedUrl, 'https://store.example.com');
      expect(multiResult.databases, ['store_alpha', 'store_beta']);
      expect(multiResult.listingRestricted, isFalse);

      // 2. SaaS server with list_db=False -> subdomain probe succeeds on AccessDenied
      final saasClient = OdooJsonRpcClient(
        baseUrl: '',
        httpClient: MockClient((req) async {
          if (req.url.path == '/web/database/list') {
            return http.Response('Not found', 404);
          }
          if (req.url.path == '/jsonrpc') {
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': 1,
                'error': {
                  'code': 0,
                  'message': 'Odoo Server Error',
                  'data': {'name': 'odoo.exceptions.AccessDenied', 'message': 'Access Denied'},
                },
              }),
              200,
            );
          }
          if (req.url.path == '/web/session/authenticate') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final db = (body['params'] as Map<String, dynamic>)['db'];
            if (db == 'prothoma') {
              return http.Response(
                jsonEncode({
                  'jsonrpc': '2.0',
                  'id': 1,
                  'error': {
                    'code': 0,
                    'message': 'Odoo Server Error',
                    'data': {'name': 'odoo.exceptions.AccessDenied', 'message': 'Access Denied'},
                  },
                }),
                200,
              );
            }
          }
          return http.Response('Error', 500);
        }),
      );
      final saasService = OdooAuthService(client: saasClient);
      final saasResult =
          await saasService.fetchDatabases('https://prothoma.metaposbd.com');
      expect(saasResult.databases, ['prothoma']);
      expect(saasResult.listingRestricted, isTrue);
    });
  });
}
