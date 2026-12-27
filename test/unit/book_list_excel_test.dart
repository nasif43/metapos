import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metapos/core/services/book_excel_service.dart';
import 'package:metapos/data/local/database_helper.dart';
import 'package:metapos/data/models/book_metadata_model.dart';
import 'package:metapos/data/models/category_model.dart';
import 'package:metapos/data/models/product_model.dart';
import 'package:metapos/data/remote/json_rpc_client.dart';
import 'package:metapos/data/remote/odoo_catalog_service.dart';
import 'package:metapos/presentation/screens/catalog/add_book_screen.dart';
import 'package:metapos/presentation/screens/catalog/book_list_screen.dart';
import 'package:metapos/presentation/screens/catalog/catalog_entity_screen.dart';
import 'package:metapos/presentation/widgets/catalog_menu_button.dart';
import 'package:metapos/providers/book_draft_provider.dart';
import 'package:metapos/providers/catalog_provider.dart';
import 'package:metapos/providers/connectivity_provider.dart';

class _MemCatalogRepo implements CatalogRepository {
  final List<ProductModel> products;
  _MemCatalogRepo(this.products);

  @override
  Future<void> cacheCategories(List<CategoryModel> categories) async {}
  @override
  Future<void> cacheProducts(List<ProductModel> p) async {}
  @override
  Future<List<CategoryModel>> fetchRemoteCategories() async => const [];
  @override
  Future<List<ProductModel>> fetchRemoteProducts() async => products;
  @override
  Future<Map<String, int>> fetchStockOnHand(List<int> templateIds) async => {};
  @override
  Future<List<CategoryModel>> getCachedCategories() async => const [];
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
      const [];
  @override
  Future<List<ProductModel>> searchProducts(String query) async => products;
}

class _FixedConnectivity implements NetworkConnectivityService {
  final bool online;
  _FixedConnectivity(this.online);

  @override
  Future<bool> isConnected() async => online;

  @override
  Stream<bool> get onConnectivityChanged => const Stream.empty();
}

void main() {
  group('BookExcelService (.xlsx) Export & Import Round-Trip', () {
    test('exports Bangla & English books to .xlsx and parses them back accurately',
        () {
      const sampleBooks = [
        ProductModel(
          id: 101,
          name: 'পদ্মা নদীর মাঝি',
          displayName: 'পদ্মা নদীর মাঝি',
          listPrice: 320.0,
          bookQtyOnHand: 18,
          isbn: '9789840001111',
          barcode: '9789840001111',
          bookAuthorsDisplay: 'মানিক বন্দ্যোপাধ্যায়',
          bookPublisherName: 'প্রথমা প্রকাশন',
          bookGenreName: 'উপন্যাস',
          bookFormat: 'hardcover',
          bookEdition: '২য়',
          bookPublicationYear: 2025,
          defaultCode: 'BK-101',
          isBook: true,
        ),
        ProductModel(
          id: 102,
          name: 'Clean Architecture',
          displayName: 'Clean Architecture',
          listPrice: 650.5,
          bookQtyOnHand: 4,
          isbn: '9780134494166',
          barcode: '9780134494166',
          bookAuthorsDisplay: 'Robert C. Martin',
          bookPublisherName: 'Prentice Hall',
          bookGenreName: 'Tech',
          bookFormat: 'paperback',
          bookPublicationYear: 2017,
          isBook: true,
        ),
      ];

      final xlsxBytes = BookExcelService.buildBooksWorkbookBytes(sampleBooks);
      expect(xlsxBytes.isNotEmpty, isTrue);

      final parsed = BookExcelService.parseWorkbookBytes(xlsxBytes);
      expect(parsed.warnings, isEmpty);
      expect(parsed.rows.length, 2);

      final first = parsed.rows[0];
      expect(first.name, 'পদ্মা নদীর মাঝি');
      expect(first.listPrice, 320.0);
      expect(first.bookQtyOnHand, 18);
      expect(first.isbn, '9789840001111');
      expect(first.newAuthorName, 'মানিক বন্দ্যোপাধ্যায়');
      expect(first.newPublisherName, 'প্রথমা প্রকাশন');
      expect(first.newGenreName, 'উপন্যাস');
      expect(first.bookFormat, 'hardcover');
      expect(first.bookEdition, '২য়');
      expect(first.bookPublicationYear, 2025);
      expect(first.defaultCode, 'BK-101');

      final second = parsed.rows[1];
      expect(second.name, 'Clean Architecture');
      expect(second.listPrice, 650.5);
      expect(second.bookQtyOnHand, 4);
      expect(second.bookFormat, 'paperback');
    });

    test('sample template workbook parses cleanly with 1 valid row', () {
      final bytes = BookExcelService.buildTemplateWorkbookBytes();
      final parsed = BookExcelService.parseWorkbookBytes(bytes);
      expect(parsed.warnings, isEmpty);
      expect(parsed.rows.length, 1);
      expect(parsed.rows.first.name, 'পদ্মা নদীর মাঝি');
    });

    test('authors export/import round-trip and sample template work with Bangla UTF-8',
        () {
      const authors = [
        BookLookupItem(
          id: 1,
          name: 'হুমায়ূন আহমেদ',
          birthYear: 1948,
          website: 'https://humayun.example.com',
          bookCount: 42,
        ),
        BookLookupItem(
          id: 2,
          name: 'George Orwell',
          birthYear: 1903,
          bookCount: 5,
        ),
      ];

      final bytes = BookExcelService.buildAuthorsWorkbookBytes(authors);
      final parsed = BookExcelService.parseAuthorsWorkbookBytes(bytes);
      expect(parsed.warnings, isEmpty);
      expect(parsed.rows.length, 2);
      expect(parsed.rows[0].name, 'হুমায়ূন আহমেদ');
      expect(parsed.rows[0].birthYear, 1948);
      expect(parsed.rows[0].website, 'https://humayun.example.com');
      expect(parsed.rows[1].name, 'George Orwell');
      expect(parsed.rows[1].birthYear, 1903);

      final tpl = BookExcelService.parseAuthorsWorkbookBytes(
        BookExcelService.buildAuthorsTemplateWorkbookBytes(),
      );
      expect(tpl.warnings, isEmpty);
      expect(tpl.rows.length, 1);
      expect(tpl.rows.first.name, 'হুমায়ূন আহমেদ');
    });

    test('publishers export/import round-trip and sample template work', () {
      const publishers = [
        BookLookupItem(
          id: 10,
          name: 'প্রথমা প্রকাশন',
          website: 'https://prothoma.com',
          note: 'ঢাকা',
          bookCount: 19,
        ),
      ];

      final bytes = BookExcelService.buildPublishersWorkbookBytes(publishers);
      final parsed = BookExcelService.parsePublishersWorkbookBytes(bytes);
      expect(parsed.warnings, isEmpty);
      expect(parsed.rows.length, 1);
      expect(parsed.rows.first.name, 'প্রথমা প্রকাশন');
      expect(parsed.rows.first.website, 'https://prothoma.com');
      expect(parsed.rows.first.note, 'ঢাকা');

      final tpl = BookExcelService.parsePublishersWorkbookBytes(
        BookExcelService.buildPublishersTemplateWorkbookBytes(),
      );
      expect(tpl.warnings, isEmpty);
      expect(tpl.rows.length, 1);
    });

    test('genres export/import round-trip and sample template work', () {
      const genres = [
        BookLookupItem(
          id: 20,
          name: 'ঐতিহাসিক উপন্যাস',
          parentId: 19,
          parentName: 'উপন্যাস',
          completeName: 'উপন্যাস / ঐতিহাসিক উপন্যাস',
          bookCount: 8,
        ),
      ];

      final bytes = BookExcelService.buildGenresWorkbookBytes(genres);
      final parsed = BookExcelService.parseGenresWorkbookBytes(bytes);
      expect(parsed.warnings, isEmpty);
      expect(parsed.rows.length, 1);
      expect(parsed.rows.first.name, 'ঐতিহাসিক উপন্যাস');
      expect(parsed.rows.first.parentName, 'উপন্যাস');

      final tpl = BookExcelService.parseGenresWorkbookBytes(
        BookExcelService.buildGenresTemplateWorkbookBytes(),
      );
      expect(tpl.warnings, isEmpty);
      expect(tpl.rows.length, 1);
    });
  });

  group('OdooCatalogService.updateBook & Bulk Excel Import', () {
    test('updateBook writes product.product and refreshes ProductModel',
        () async {
      final calls = <String>[];
      final mockHttp = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final params = body['params'] as Map<String, dynamic>;
        final model = params['model'] as String;
        final method = params['method'] as String;
        calls.add('$model.$method');

        dynamic result;
        if (model == 'product.product' && method == 'write') {
          result = true;
        } else if (model == 'product.product' && method == 'search_read') {
          result = [
            {
              'id': 301,
              'name': 'আপডেটেড বই',
              'display_name': 'আপডেটেড বই',
              'list_price': 410.0,
              'book_qty_on_hand': 25,
              'isbn': '9789845555555',
              'barcode': '9789845555555',
              'is_book': true,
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
        sessionId: 'sess',
        httpClient: mockHttp,
      );
      final service = OdooCatalogService(client: rpc);
      final updated = await service.updateBook(
        301,
        const CreateBookRequest(
          name: 'আপডেটেড বই',
          listPrice: 410.0,
          bookQtyOnHand: 25,
          isbn: '9789845555555',
        ),
      );

      expect(calls, ['product.product.write', 'product.product.search_read']);
      expect(updated.id, 301);
      expect(updated.name, 'আপডেটেড বই');
      expect(updated.listPrice, 410.0);
      expect(updated.bookQtyOnHand, 25);
    });

    test('importBooksFromRequests updates existing match and creates new book',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('metapos_import_');
      final dbHelper = DatabaseHelper(customDbPath: '${tempDir.path}/imp.db');
      addTearDown(() async {
        await dbHelper.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final mockHttp = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final params = body['params'] as Map<String, dynamic>;
        final model = params['model'] as String;
        final method = params['method'] as String;

        dynamic result = [];
        if (model == 'product.product' && method == 'write') {
          result = true;
        } else if (model == 'product.template' && method == 'create') {
          result = 999;
        } else if (model == 'product.product' && method == 'search_read') {
          final domain = (params['args'] as List).first as List;
          final isNew = domain.toString().contains('product_tmpl_id');
          result = [
            if (isNew)
              {
                'id': 1999,
                'name': 'New Imported Book',
                'display_name': 'New Imported Book',
                'list_price': 200.0,
                'book_qty_on_hand': 7,
                'isbn': '9780000000002',
                'is_book': true,
              }
            else
              {
                'id': 101,
                'name': 'Existing Book Updated',
                'display_name': 'Existing Book Updated',
                'list_price': 350.0,
                'book_qty_on_hand': 12,
                'isbn': '9780000000001',
                'is_book': true,
              },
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

      final existing = const ProductModel(
        id: 101,
        name: 'Existing Book',
        displayName: 'Existing Book',
        listPrice: 300.0,
        bookQtyOnHand: 5,
        isbn: '9780000000001',
        barcode: '9780000000001',
        isBook: true,
      );

      final repo = _MemCatalogRepo([existing]);
      final catalogNotifier = CatalogNotifier(catalogRepository: repo);
      await catalogNotifier.loadCatalog(isOffline: true);

      final rpc = OdooJsonRpcClient(
        baseUrl: 'https://zskm.metaposbd.com',
        sessionId: 'sess',
        httpClient: mockHttp,
      );
      final draftNotifier = BookDraftNotifier(
        dbHelper: dbHelper,
        catalogService: OdooCatalogService(client: rpc),
        catalogNotifier: catalogNotifier,
      );

      final summary = await draftNotifier.importBooksFromRequests(
        const [
          CreateBookRequest(
            name: 'Existing Book Updated',
            listPrice: 350.0,
            bookQtyOnHand: 12,
            isbn: '9780000000001',
          ),
          CreateBookRequest(
            name: 'New Imported Book',
            listPrice: 200.0,
            bookQtyOnHand: 7,
            isbn: '9780000000002',
          ),
        ],
        isOnline: true,
      );

      expect(summary.updated, 1);
      expect(summary.created, 1);
      expect(summary.failed, 0);
      expect(catalogNotifier.state.products.length, 2);
    });

    test(
      'importAuthorsFromRows, importPublishersFromRows, and importGenresFromRows upsert records and auto-create parent genres',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('metapos_ent_imp_');
        final dbHelper = DatabaseHelper(customDbPath: '${tempDir.path}/ent.db');
        addTearDown(() async {
          await dbHelper.close();
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        int nextId = 500;
        final rpcCalls = <String>[];
        final mockHttp = MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final params = body['params'] as Map<String, dynamic>;
          final model = params['model'] as String;
          final method = params['method'] as String;
          rpcCalls.add('$model.$method');

          dynamic result;
          if (method == 'create') {
            result = nextId++;
          } else if (method == 'write') {
            result = true;
          } else if (method == 'search_read') {
            result = [];
          }

          return http.Response.bytes(
            utf8.encode(
              jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result}),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        final catalogNotifier =
            CatalogNotifier(catalogRepository: _MemCatalogRepo(const []));
        final rpc = OdooJsonRpcClient(
          baseUrl: 'https://zskm.metaposbd.com',
          sessionId: 'sess',
          httpClient: mockHttp,
        );
        final draftNotifier = BookDraftNotifier(
          dbHelper: dbHelper,
          catalogService: OdooCatalogService(client: rpc),
          catalogNotifier: catalogNotifier,
        );

        // Seed one existing author to verify update vs create
        await draftNotifier.saveAuthor(name: 'হুমায়ূন আহমেদ', birthYear: 1948);
        rpcCalls.clear();

        final authorSummary = await draftNotifier.importAuthorsFromRows(
          const [
            CatalogEntityImportRow(
              name: 'হুমায়ূন আহমেদ',
              website: 'https://humayun.example.com',
            ),
            CatalogEntityImportRow(
              name: 'রবীন্দ্রনাথ ঠাকুর',
              birthYear: 1861,
            ),
          ],
        );
        expect(authorSummary.updated, 1);
        expect(authorSummary.created, 1);
        expect(authorSummary.failed, 0);
        expect(draftNotifier.state.authors.length, 2);

        final pubSummary = await draftNotifier.importPublishersFromRows(
          const [
            CatalogEntityImportRow(
              name: 'প্রথমা প্রকাশন',
              website: 'https://prothoma.com',
              note: 'ঢাকা',
            ),
          ],
        );
        expect(pubSummary.created, 1);
        expect(pubSummary.failed, 0);
        expect(draftNotifier.state.publishers.length, 1);

        // Genre with a parent that does not exist yet should create parent first
        final genreSummary = await draftNotifier.importGenresFromRows(
          const [
            CatalogEntityImportRow(
              name: 'ঐতিহাসিক উপন্যাস',
              parentName: 'উপন্যাস',
            ),
          ],
        );
        expect(genreSummary.created, 1);
        expect(genreSummary.failed, 0);
        expect(draftNotifier.state.genres.length, 2);
        expect(
          rpcCalls.where((c) => c == 'book.genre.create').length,
          2,
        );
      },
    );
  });

  group('BookListScreen & Edit Mode Responsive Widget Tests', () {
    for (final size in const [
      Size(360, 800),
      Size(390, 844),
      Size(412, 915),
    ]) {
      testWidgets(
        'BookListScreen renders cleanly without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = _MemCatalogRepo(const [
            ProductModel(
              id: 1,
              name: 'দেয়াল',
              displayName: 'দেয়াল',
              listPrice: 400.0,
              bookQtyOnHand: 15,
              isbn: '9789848471333',
              bookAuthorsDisplay: 'হুমায়ূন আহমেদ',
              bookPublisherName: 'অন্যপ্রকাশ',
              isBook: true,
            ),
          ]);

          final container = ProviderContainer(
            overrides: [
              catalogRepositoryProvider.overrideWithValue(repo),
              connectivityServiceProvider.overrideWithValue(
                _FixedConnectivity(false),
              ),
            ],
          );
          addTearDown(container.dispose);

          await container.read(catalogProvider.notifier).loadCatalog(isOffline: true);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(home: BookListScreen()),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('দেয়াল'), findsOneWidget);
          expect(find.byIcon(Icons.file_upload_outlined), findsOneWidget);
          expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
          expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
          expect(find.byIcon(Icons.camera_alt_rounded), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('AddBookScreen edit mode pre-fills existing book fields',
        (tester) async {
      const existing = ProductModel(
        id: 42,
        name: 'হিমু রিমান্ডে',
        displayName: 'হিমু রিমান্ডে',
        listPrice: 280.0,
        bookQtyOnHand: 9,
        isbn: '9789840009999',
        barcode: '9789840009999',
        isBook: true,
      );

      final container = ProviderContainer(
        overrides: [
          catalogRepositoryProvider.overrideWithValue(_MemCatalogRepo([existing])),
          connectivityServiceProvider.overrideWithValue(
            _FixedConnectivity(false),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(catalogProvider.notifier).loadCatalog(isOffline: true);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: AddBookScreen(existingBook: existing),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('হিমু রিমান্ডে'), findsOneWidget);
      expect(find.text('280'), findsOneWidget);
      // Duplicate warning must NOT fire for the book currently being edited
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'CatalogMenuButton displays all 5 Odoo Web Catalog menu items in Bangla',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              backgroundColor: Color(0xFF0F172A),
              body: Center(child: CatalogMenuButton(isBangla: true)),
            ),
          ),
        );

        expect(find.text('ক্যাটালগ'), findsOneWidget);
        await tester.tap(find.text('ক্যাটালগ'));
        await tester.pumpAndSettle();

        expect(find.text('বই'), findsOneWidget);
        expect(find.text('লেখকগণ'), findsOneWidget);
        expect(find.text('মজুদ বই'), findsOneWidget);
        expect(find.text('প্রকাশকগণ'), findsOneWidget);
        expect(find.text('ধরন'), findsOneWidget);
      },
    );

    for (final entityType in CatalogEntityType.values) {
      for (final size in const [
        Size(360, 800),
        Size(390, 844),
        Size(412, 915),
      ]) {
        testWidgets(
          'CatalogEntityScreen (${entityType.name}) renders Excel actions cleanly at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final container = ProviderContainer(
              overrides: [
                connectivityServiceProvider.overrideWithValue(
                  _FixedConnectivity(false),
                ),
              ],
            );
            addTearDown(container.dispose);

            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  home: CatalogEntityScreen(entityType: entityType),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));

            expect(find.byIcon(Icons.add_box_rounded), findsOneWidget);
            expect(find.byIcon(Icons.more_vert_rounded), findsOneWidget);
            expect(find.byIcon(Icons.file_upload_outlined), findsOneWidget);
            expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
