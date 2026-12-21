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

class _NoopSessionNotifier extends PosSessionNotifier {
  _NoopSessionNotifier({required super.sessionService});

  @override
  Future<void> loadConfigs() async {}

  @override
  Future<int?> hydrateCachedConfigs() async => null;

  @override
  Future<void> clearCachedConfigs() async {}
}

class _FakeAuthService extends OdooAuthService {
  final List<String> databasesToReturn;
  final bool loginShouldSucceed;

  _FakeAuthService({
    this.databasesToReturn = const ['demo_db'],
    this.loginShouldSucceed = true,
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

  @override
  Future<Map<String, dynamic>> authenticate({
    required String baseUrl,
    required String db,
    required String login,
    required String password,
  }) async {
    client.setBaseUrl(baseUrl);
    if (!loginShouldSucceed) {
      throw const OdooAccessDeniedException(message: 'Access Denied');
    }
    client.setSessionId('fake_sid_123');
    return {
      'uid': 2,
      'name': 'Admin User',
      'user_companies': {
        'current_company': 1,
        'allowed_companies': {
          '1': {'id': 1, 'name': 'ZSKM Books'},
        },
      },
    };
  }
}

class _InMemoryAuthNotifier extends AuthSessionNotifier {
  final Map<String, String?> savedSettings;

  _InMemoryAuthNotifier({
    required super.authService,
    required this.savedSettings,
  });

  @override
  Future<PersistedLoginSettings> loadPersistedLoginSettings() async {
    final saveRaw = savedSettings['login_save_info'];
    final saveLoginInfo = saveRaw == null ? true : saveRaw == 'true';
    return PersistedLoginSettings(
      serverUrl: savedSettings['login_server_url'],
      dbName: savedSettings['login_db_name'],
      username: saveLoginInfo ? savedSettings['login_username'] : null,
      password: saveLoginInfo ? savedSettings['login_password'] : null,
      saveLoginInfo: saveLoginInfo,
      companyName: savedSettings['cached_store_name'],
    );
  }

  @override
  Future<void> clearSavedCredentials() async {
    savedSettings.remove('login_username');
    savedSettings.remove('login_password');
    savedSettings['login_save_info'] = 'false';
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

  @override
  Future<void> saveLoginContext({
    required String serverUrl,
    required String dbName,
    String? username,
    String? password,
    bool saveLoginInfo = false,
    String? companyName,
  }) async {
    savedSettings['login_server_url'] = serverUrl.trim();
    savedSettings['login_db_name'] = dbName.trim();
    savedSettings['login_save_info'] = saveLoginInfo ? 'true' : 'false';
    if (saveLoginInfo && username != null && username.trim().isNotEmpty) {
      savedSettings['login_username'] = username.trim();
    } else {
      savedSettings.remove('login_username');
    }
    if (saveLoginInfo && password != null && password.isNotEmpty) {
      savedSettings['login_password'] = password;
    } else {
      savedSettings.remove('login_password');
    }
    if (companyName != null && companyName.isNotEmpty) {
      savedSettings['cached_store_name'] = companyName;
    }
  }
}

void main() {
  group('Login Screen — Direct Server/DB Fields, Discovery & Save Login Info', () {
    testWidgets(
        'shows Server URL, DB, username, password empty (no hardcoded defaults) with generic hints',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: SessionLoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Server URL & DB fields are directly visible (NO 5-tap quirk)
      final serverField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('server_url_field')),
          matching: find.byType(TextField),
        ),
      );
      final dbField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('db_name_field')),
          matching: find.byType(TextField),
        ),
      );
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

      // No hardcoded defaults - fields start empty (device-saved values restore on next launch)
      expect(serverField.controller?.text, isEmpty);
      expect(dbField.controller?.text, isEmpty);
      expect(usernameField.controller?.text, isEmpty);
      expect(passwordField.controller?.text, isEmpty);
      expect(serverField.decoration?.hintText, 'https://your-server.com');
      expect(dbField.decoration?.hintText, 'ডেটাবেসের নাম লিখুন');
      expect(usernameField.decoration?.hintText, 'আপনার ব্যবহারকারীর নাম');
      expect(passwordField.decoration?.hintText, 'আপনার পাসওয়ার্ড');

      expect(find.byKey(const ValueKey('fetch_databases_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('save_login_info_checkbox')), findsOneWidget);
      expect(find.byKey(const ValueKey('server_connection_tap_target')), findsNothing);
      expect(find.text('বুক স্টোর'), findsOneWidget);
      expect(find.text('লগইন করুন'), findsOneWidget);

      // Hardcoded previous store names must NOT appear
      expect(find.text('বইমেলা স্টল ১'), findsNothing);
      expect(find.text('Book Fair Stall 1'), findsNothing);
      expect(find.text('নীলক্ষেত শাখা'), findsNothing);
      expect(find.text('Nilkhet Branch'), findsNothing);
      // No hardcoded zskm/admin defaults
      expect(find.text('https://zskm.metaposbd.com'), findsNothing);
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

    testWidgets('loads and selects available databases directly inline',
        (tester) async {
      final fakeAuth = _FakeAuthService(
        databasesToReturn: ['prod_books_main', 'prod_books_branch'],
      );
      final savedSettings = <String, String?>{};

      final container = ProviderContainer(
        overrides: [
          authServiceProvider.overrideWithValue(fakeAuth),
          authSessionProvider.overrideWith(
            (ref) => _InMemoryAuthNotifier(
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

      await tester.enterText(
        find.byKey(const ValueKey('server_url_field')),
        'books.metaposbd.com',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fetch_databases_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('db_option_prod_books_main')), findsOneWidget);
      expect(find.byKey(const ValueKey('db_option_prod_books_branch')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('db_option_prod_books_branch')));
      await tester.pump();

      expect(fakeAuth.client.baseUrl, 'https://books.metaposbd.com');
    });

    testWidgets(
        'Save login info saves credentials after successful login and restores them next launch',
        (tester) async {
      final fakeAuth = _FakeAuthService(loginShouldSucceed: true);
      final savedSettings = <String, String?>{};

      final container = ProviderContainer(
        overrides: [
          authServiceProvider.overrideWithValue(fakeAuth),
          authSessionProvider.overrideWith(
            (ref) => _InMemoryAuthNotifier(
              authService: fakeAuth,
              savedSettings: savedSettings,
            ),
          ),
          sessionProvider.overrideWith(
            (ref) => _NoopSessionNotifier(
              sessionService: ref.watch(sessionServiceProvider),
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

      await tester.enterText(
        find.byKey(const ValueKey('server_url_field')),
        'books.example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('db_name_field')),
        'main_store_db',
      );
      await tester.enterText(
        find.byKey(const ValueKey('login_username_field')),
        'cashier@zskm.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('login_password_field')),
        'secret123',
      );
      await tester.pump();

      // Trigger "Load from Web" which authenticates and saves connection + credentials on success
      await tester.ensureVisible(find.byKey(const ValueKey('load_book_stores_btn')));
      await tester.tap(find.byKey(const ValueKey('load_book_stores_btn')));
      await tester.pumpAndSettle();

      expect(savedSettings['login_server_url'], 'https://books.example.com');
      expect(savedSettings['login_db_name'], 'main_store_db');
      expect(savedSettings['login_username'], 'cashier@zskm.com');
      expect(savedSettings['login_password'], 'secret123');
      expect(savedSettings['login_save_info'], 'true');

      // Re-mount fresh SessionLoginScreen -> credentials are pre-filled automatically
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SessionLoginScreen(key: ValueKey('relaunch'))),
        ),
      );
      await tester.pumpAndSettle();

      final restoredUser = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('login_username_field')),
          matching: find.byType(TextField),
        ),
      );
      final restoredPass = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('login_password_field')),
          matching: find.byType(TextField),
        ),
      );
      final restoredServer = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('server_url_field')),
          matching: find.byType(TextField),
        ),
      );
      final restoredDb = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('db_name_field')),
          matching: find.byType(TextField),
        ),
      );
      expect(restoredServer.controller?.text, 'https://books.example.com');
      expect(restoredDb.controller?.text, 'main_store_db');
      expect(restoredUser.controller?.text, 'cashier@zskm.com');
      expect(restoredPass.controller?.text, 'secret123');

      // Unchecking Save login info clears persisted credentials immediately
      final checkbox = find.byKey(const ValueKey('save_login_info_checkbox'));
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();

      expect(savedSettings['login_username'], isNull);
      expect(savedSettings['login_password'], isNull);
      expect(savedSettings['login_save_info'], 'false');
    });

    testWidgets('does NOT save credentials when login fails', (tester) async {
      final fakeAuth = _FakeAuthService(loginShouldSucceed: false);
      final savedSettings = <String, String?>{};

      final container = ProviderContainer(
        overrides: [
          authServiceProvider.overrideWithValue(fakeAuth),
          authSessionProvider.overrideWith(
            (ref) => _InMemoryAuthNotifier(
              authService: fakeAuth,
              savedSettings: savedSettings,
            ),
          ),
          sessionProvider.overrideWith(
            (ref) => _NoopSessionNotifier(
              sessionService: ref.watch(sessionServiceProvider),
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

      await tester.enterText(
        find.byKey(const ValueKey('login_username_field')),
        'wrong@user.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('login_password_field')),
        'badpass',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('load_book_stores_btn')));
      await tester.tap(find.byKey(const ValueKey('load_book_stores_btn')));
      await tester.pumpAndSettle();

      expect(savedSettings['login_username'], isNull);
      expect(savedSettings['login_password'], isNull);
    });

    test('OdooAuthService.fetchDatabases handles /web/database/list and list_db=False fallback',
        () async {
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
