import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metapos/data/local/database_helper.dart';
import 'package:metapos/data/models/book_metadata_model.dart';
import 'package:metapos/data/models/category_model.dart';
import 'package:metapos/data/models/product_model.dart';
import 'package:metapos/data/remote/json_rpc_client.dart';
import 'package:metapos/data/remote/odoo_catalog_service.dart';
import 'package:metapos/presentation/screens/catalog/add_book_screen.dart';
import 'package:metapos/providers/book_draft_provider.dart';
import 'package:metapos/providers/catalog_provider.dart';
import 'package:metapos/providers/connectivity_provider.dart';

class _InMemoryCatalogRepo implements CatalogRepository {
  final List<ProductModel> products;
  final List<CategoryModel> categories;

  _InMemoryCatalogRepo({
    List<ProductModel>? products,
    List<CategoryModel>? categories,
  })  : products = products ?? [],
        categories = categories ?? [];

  @override
  Future<void> cacheCategories(List<CategoryModel> categories) async {}

  @override
  Future<void> cacheProducts(List<ProductModel> p) async {
    for (final item in p) {
      final idx = products.indexWhere((e) => e.id == item.id);
      if (idx >= 0) {
        products[idx] = item;
      } else {
        products.add(item);
      }
    }
  }

  @override
  Future<List<CategoryModel>> fetchRemoteCategories() async => categories;

  @override
  Future<List<ProductModel>> fetchRemoteProducts() async => products;

  @override
  Future<Map<String, int>> fetchStockOnHand(List<int> templateIds) async => {};

  @override
  Future<List<CategoryModel>> getCachedCategories() async => categories;

  @override
  Future<List<ProductModel>> getCachedProducts() async => products;

  @override
  Future<List<ProductModel>> getCatalog({
    bool forceRefresh = false,
    bool isOffline = false,
  }) async =>
      products;

  @override
  Future<List<CategoryModel>> getCategories({
    bool forceRefresh = false,
    bool isOffline = false,
  }) async =>
      categories;

  @override
  Future<List<ProductModel>> searchProducts(String query) async => products;
}

class _StaticConnectivityService implements NetworkConnectivityService {
  final bool online;
  _StaticConnectivityService(this.online);

  @override
  Future<bool> isConnected() async => online;

  @override
  Stream<bool> get onConnectivityChanged => const Stream.empty();
}

void main() {
  group('Camera Icon Replacement Guard', () {
    test('lib/ contains zero barcode_reader or qr_code_scanner_rounded icons',
        () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final offenders = <String>[];
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final content = entity.readAsStringSync();
          if (content.contains('Icons.barcode_reader') ||
              content.contains('Icons.qr_code_scanner_rounded')) {
            offenders.add(entity.path);
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'All barcode/QR scanner icons must use Icons.camera_alt_rounded. Found in: $offenders',
      );
    });
  });

  group('CreateBookRequest Payload & Serialization', () {
    test('toOdooValues sets is_book, available_in_pos, type, and M2M tuples',
        () {
      const req = CreateBookRequest(
        name: 'পদ্মা নদীর মাঝি',
        listPrice: 320.0,
        bookQtyOnHand: 15,
        isbn: '9789840001234',
        authorIds: [10, 11],
        publisherId: 5,
        genreId: 3,
        posCategIds: [2],
        bookFormat: 'hardcover',
        bookEdition: '২য়',
        bookPublicationYear: 2026,
        bookPages: 180,
        bookLanguage: 'বাংলা',
      );

      final values = req.toOdooValues();
      expect(values['name'], 'পদ্মা নদীর মাঝি');
      expect(values['list_price'], 320.0);
      expect(values['is_book'], isTrue);
      expect(values['available_in_pos'], isTrue);
      expect(values['type'], 'consu');
      expect(values['book_qty_on_hand'], 15);
      expect(values['isbn'], '9789840001234');
      // When barcode is omitted, ISBN is automatically mirrored to barcode
      expect(values['barcode'], '9789840001234');
      expect(values['author_ids'], [
        [6, 0, [10, 11]]
      ]);
      expect(values['publisher_id'], 5);
      expect(values['genre_id'], 3);
      expect(values['pos_categ_ids'], [
        [6, 0, [2]]
      ]);
      expect(values['book_format'], 'hardcover');
      expect(values['book_publication_year'], 2026);
      expect(values['book_pages'], 180);

      // JSON round-trip for SQLite offline draft persistence
      final restored = CreateBookRequest.fromJson(req.toJson());
      expect(restored.name, req.name);
      expect(restored.listPrice, req.listPrice);
      expect(restored.bookQtyOnHand, req.bookQtyOnHand);
      expect(restored.isbn, req.isbn);
      expect(restored.authorIds, req.authorIds);
      expect(restored.publisherId, req.publisherId);
    });
  });

  group('OdooCatalogService.createBook RPC', () {
    test('creates inline author + product.template and fetches product.product',
        () async {
      final calledMethods = <String>[];
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final params = body['params'] as Map<String, dynamic>;
        final model = params['model'] as String;
        final method = params['method'] as String;
        calledMethods.add('$model.$method');

        dynamic result;
        if (model == 'book.author' && method == 'create') {
          result = 77;
        } else if (model == 'product.template' && method == 'create') {
          result = 901;
        } else if (model == 'product.product' && method == 'search_read') {
          result = [
            {
              'id': 1901,
              'name': 'নতুন বই',
              'display_name': 'নতুন বই',
              'barcode': '9789849999999',
              'isbn': '9789849999999',
              'list_price': 280.0,
              'is_book': true,
              'book_qty_on_hand': 12,
              'book_authors_display': 'হুমায়ূন আহমেদ',
            }
          ];
        }

        return http.Response.bytes(
          utf8.encode(
            jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result}),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final rpc = OdooJsonRpcClient(
        baseUrl: 'https://zskm.metaposbd.com',
        sessionId: 'test-session',
        httpClient: mockClient,
      );

      final service = OdooCatalogService(client: rpc);
      final created = await service.createBook(
        const CreateBookRequest(
          name: 'নতুন বই',
          listPrice: 280.0,
          bookQtyOnHand: 12,
          isbn: '9789849999999',
          newAuthorName: 'হুমায়ূন আহমেদ',
        ),
      );

      expect(calledMethods, [
        'book.author.create',
        'product.template.create',
        'product.product.search_read',
      ]);
      expect(created.id, 1901);
      expect(created.name, 'নতুন বই');
      expect(created.bookQtyOnHand, 12);
      expect(created.bookAuthorsDisplay, 'হুমায়ূন আহমেদ');
    });
  });

  group('BookDraftNotifier Offline Draft Queue & Sync', () {
    test('queues draft offline in SQLite and syncs to Odoo when online',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('metapos_book_draft_');
      final dbPath = '${tempDir.path}/test_book_drafts.db';
      final dbHelper = DatabaseHelper(customDbPath: dbPath);

      addTearDown(() async {
        await dbHelper.close();
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final mockHttp = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final params = body['params'] as Map<String, dynamic>;
        final model = params['model'] as String;
        final method = params['method'] as String;

        dynamic result;
        if (model == 'product.template' && method == 'create') {
          result = 505;
        } else if (model == 'product.product' && method == 'search_read') {
          result = [
            {
              'id': 1505,
              'name': 'অফলাইন বই',
              'display_name': 'অফলাইন বই',
              'isbn': '9781234567890',
              'barcode': '9781234567890',
              'list_price': 199.0,
              'is_book': true,
              'book_qty_on_hand': 5,
            }
          ];
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result}),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final rpc = OdooJsonRpcClient(
        baseUrl: 'https://zskm.metaposbd.com',
        sessionId: 'test-session',
        httpClient: mockHttp,
      );

      final catalogRepo = _InMemoryCatalogRepo();
      final catalogNotifier = CatalogNotifier(catalogRepository: catalogRepo);
      final service = OdooCatalogService(client: rpc);
      final draftNotifier = BookDraftNotifier(
        dbHelper: dbHelper,
        catalogService: service,
        catalogNotifier: catalogNotifier,
      );

      // 1. Submit while offline -> queued as draft
      final offlineRes = await draftNotifier.submitBook(
        const CreateBookRequest(
          name: 'অফলাইন বই',
          listPrice: 199.0,
          bookQtyOnHand: 5,
          isbn: '9781234567890',
        ),
        isOnline: false,
      );

      expect(offlineRes.isSuccess, isTrue);
      expect(offlineRes.synced, isFalse);
      expect(offlineRes.draft, isNotNull);
      expect(draftNotifier.state.pendingCount, 1);

      // 2. Reconnect & sync drafts -> created in Odoo and added to CatalogNotifier
      final syncedCount = await draftNotifier.syncPendingBookDrafts();
      expect(syncedCount, 1);
      expect(draftNotifier.state.pendingCount, 0);
      expect(catalogNotifier.state.products.any((p) => p.id == 1505), isTrue);
    });
  });

  group('AddBookScreen Widget & Responsive Tests', () {
    for (final size in const [
      Size(360, 800),
      Size(390, 844),
      Size(412, 915),
    ]) {
      testWidgets(
        'AddBookScreen renders cleanly without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = _InMemoryCatalogRepo(
            products: [
              const ProductModel(
                id: 101,
                name: 'বিদ্যমান বই',
                displayName: 'বিদ্যমান বই',
                listPrice: 250.0,
                isbn: '9789848471333',
                barcode: '9789848471333',
                bookQtyOnHand: 10,
              ),
            ],
          );

          final container = ProviderContainer(
            overrides: [
              catalogRepositoryProvider.overrideWithValue(repo),
              connectivityServiceProvider.overrideWithValue(
                _StaticConnectivityService(false),
              ),
            ],
          );
          addTearDown(container.dispose);

          // Preload existing book into catalog state for duplicate warning test
          await container.read(catalogProvider.notifier).loadCatalog(isOffline: true);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(
                home: AddBookScreen(initialIsbn: '9789848471333'),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Camera icon present on ISBN field
          expect(find.byIcon(Icons.camera_alt_rounded), findsOneWidget);
          // Duplicate ISBN warning shown for pre-filled ISBN
          expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
