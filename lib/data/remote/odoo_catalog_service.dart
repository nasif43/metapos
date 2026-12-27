import '../models/book_metadata_model.dart';
import '../models/category_model.dart';
import '../models/product_model.dart';
import 'json_rpc_client.dart';

/// Remote service managing product catalog, stock counts, categories, and taxes from Odoo 19.
class OdooCatalogService {
  final OdooJsonRpcClient client;

  OdooCatalogService({required this.client});

  /// Fetches products available in POS from `product.product`.
  Future<List<ProductModel>> fetchProducts({
    int limit = 500,
    int offset = 0,
    List<dynamic> additionalDomain = const [],
  }) async {
    final domain = [
      ['available_in_pos', '=', true],
      ...additionalDomain,
    ];

    final fields = [
      'id',
      'name',
      'display_name',
      'barcode',
      'default_code',
      'list_price',
      'pos_categ_ids',
      'taxes_id',
      'is_book',
      'isbn',
      'isbn10',
      'book_authors_display',
      'book_publisher_name',
      'book_genre_name',
      'book_qty_on_hand',
      'book_edition',
      'book_format',
      'book_publication_year',
      'publisher_id',
      'image_256',
      'image_128',
    ];

    final result = await client.executeCall(
      'product.product',
      'search_read',
      [domain],
      {
        'fields': fields,
        'limit': limit,
        'offset': offset,
      },
    );

    if (result is List) {
      return result
          .whereType<Map<String, dynamic>>()
          .map((json) => ProductModel.fromJson(json))
          .toList();
    }
    return [];
  }

  /// Fast stock on hand lookup directly from `product.template.book_read_qty_on_hand`.
  ///
  /// Returns a map of template ID strings to current available integer quantities.
  Future<Map<String, int>> fetchStockOnHand(List<int> templateIds) async {
    if (templateIds.isEmpty) return {};

    final result = await client.executeCall(
      'product.template',
      'book_read_qty_on_hand',
      [templateIds],
      {},
    );

    final Map<String, int> stockMap = {};
    if (result is Map) {
      result.forEach((key, value) {
        if (value is num) {
          stockMap[key.toString()] = value.toInt();
        }
      });
    }
    return stockMap;
  }

  /// Fetches POS category tree from `pos.category`.
  Future<List<CategoryModel>> fetchCategories() async {
    final fields = ['id', 'name', 'parent_id', 'child_ids', 'sequence'];

    final result = await client.executeCall(
      'pos.category',
      'search_read',
      [[]],
      {'fields': fields},
    );

    if (result is List) {
      const excludedCategories = {'misc', 'miscellaneous', 'desks', 'chairs'};
      return result
          .whereType<Map<String, dynamic>>()
          .map((json) => CategoryModel.fromJson(json))
          .where((cat) => !excludedCategories.contains(cat.name.trim().toLowerCase()))
          .toList();
    }
    return [];
  }

  /// Fetches taxes configuration from `account.tax`.
  Future<List<Map<String, dynamic>>> fetchTaxes() async {
    final fields = ['id', 'name', 'amount', 'amount_type', 'price_include'];

    final result = await client.executeCall(
      'account.tax',
      'search_read',
      [[]],
      {'fields': fields},
    );

    if (result is List) {
      return result.whereType<Map<String, dynamic>>().toList();
    }
    return [];
  }

  /// Fetches active payment methods from `pos.payment.method`.
  Future<List<Map<String, dynamic>>> fetchPaymentMethods() async {
    final fields = ['id', 'name', 'is_cash_count', 'type'];

    final result = await client.executeCall(
      'pos.payment.method',
      'search_read',
      [[]],
      {'fields': fields},
    );

    if (result is List) {
      return result.whereType<Map<String, dynamic>>().toList();
    }
    return [];
  }

  /// Calls unified Odoo 19 `pos.session.load_data` endpoint returning all POS datasets.
  Future<Map<String, dynamic>> loadData(int sessionId) async {
    final result = await client.executeCall(
      'pos.session',
      'load_data',
      [
        [sessionId],
        []
      ],
      {},
    );

    if (result is Map<String, dynamic>) {
      return result;
    }
    return {};
  }

  // ─── Book Metadata & Creation (Odoo 19 `product.template` + `book.*`) ───────

  /// Fetches book authors from `book.author`.
  Future<List<BookLookupItem>> fetchAuthors({int limit = 500}) async {
    return _fetchLookupItems(
      'book.author',
      fields: ['id', 'name', 'birth_year', 'website', 'book_count'],
      limit: limit,
    );
  }

  /// Fetches book publishers from `book.publisher`.
  Future<List<BookLookupItem>> fetchPublishers({int limit = 500}) async {
    return _fetchLookupItems(
      'book.publisher',
      fields: ['id', 'name', 'website', 'note', 'book_count'],
      limit: limit,
    );
  }

  /// Fetches book genres from `book.genre`.
  Future<List<BookLookupItem>> fetchGenres({int limit = 500}) async {
    return _fetchLookupItems(
      'book.genre',
      fields: ['id', 'name', 'complete_name', 'parent_id', 'book_count'],
      limit: limit,
    );
  }

  Future<List<BookLookupItem>> _fetchLookupItems(
    String model, {
    required List<String> fields,
    int limit = 500,
  }) async {
    final result = await client.executeCall(
      model,
      'search_read',
      [[]],
      {
        'fields': fields,
        'limit': limit,
        'order': 'name asc',
      },
    );
    if (result is List) {
      return result
          .whereType<Map<String, dynamic>>()
          .map(BookLookupItem.fromJson)
          .where((item) => item.id > 0 && item.name.trim().isNotEmpty)
          .toList();
    }
    return const [];
  }

  /// Creates a new author in Odoo `book.author` and returns the created lookup item.
  Future<BookLookupItem> createAuthor(
    String name, {
    int? birthYear,
    String? website,
  }) async {
    final values = <String, dynamic>{
      'name': name.trim(),
      if (birthYear != null && birthYear > 0) 'birth_year': birthYear,
      if (website != null && website.trim().isNotEmpty)
        'website': website.trim(),
    };
    final created = await _createLookupRecord('book.author', values);
    return BookLookupItem(
      id: created,
      name: name.trim(),
      birthYear: birthYear,
      website: website?.trim(),
    );
  }

  /// Updates an existing author in Odoo `book.author`.
  Future<BookLookupItem> updateAuthor(
    int id, {
    required String name,
    int? birthYear,
    String? website,
  }) async {
    final values = <String, dynamic>{
      'name': name.trim(),
      'birth_year': (birthYear != null && birthYear > 0) ? birthYear : false,
      'website': (website != null && website.trim().isNotEmpty)
          ? website.trim()
          : false,
    };
    await client.executeCall('book.author', 'write', [
      [id],
      values,
    ], {});
    return BookLookupItem(
      id: id,
      name: name.trim(),
      birthYear: birthYear,
      website: website?.trim(),
    );
  }

  /// Deletes an author in Odoo `book.author`.
  Future<void> deleteAuthor(int id) async {
    await client.executeCall('book.author', 'unlink', [
      [id]
    ], {});
  }

  /// Creates a new publisher in Odoo `book.publisher` and returns the created lookup item.
  Future<BookLookupItem> createPublisher(
    String name, {
    String? website,
    String? note,
  }) async {
    final values = <String, dynamic>{
      'name': name.trim(),
      if (website != null && website.trim().isNotEmpty)
        'website': website.trim(),
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    };
    final created = await _createLookupRecord('book.publisher', values);
    return BookLookupItem(
      id: created,
      name: name.trim(),
      website: website?.trim(),
      note: note?.trim(),
    );
  }

  /// Updates an existing publisher in Odoo `book.publisher`.
  Future<BookLookupItem> updatePublisher(
    int id, {
    required String name,
    String? website,
    String? note,
  }) async {
    final values = <String, dynamic>{
      'name': name.trim(),
      'website': (website != null && website.trim().isNotEmpty)
          ? website.trim()
          : false,
      'note': (note != null && note.trim().isNotEmpty) ? note.trim() : false,
    };
    await client.executeCall('book.publisher', 'write', [
      [id],
      values,
    ], {});
    return BookLookupItem(
      id: id,
      name: name.trim(),
      website: website?.trim(),
      note: note?.trim(),
    );
  }

  /// Deletes a publisher in Odoo `book.publisher`.
  Future<void> deletePublisher(int id) async {
    await client.executeCall('book.publisher', 'unlink', [
      [id]
    ], {});
  }

  /// Creates a new genre in Odoo `book.genre` and returns the created lookup item.
  Future<BookLookupItem> createGenre(
    String name, {
    int? parentId,
  }) async {
    final values = <String, dynamic>{
      'name': name.trim(),
      if (parentId != null && parentId > 0) 'parent_id': parentId,
    };
    final created = await _createLookupRecord('book.genre', values);
    return BookLookupItem(
      id: created,
      name: name.trim(),
      parentId: parentId,
    );
  }

  /// Updates an existing genre in Odoo `book.genre`.
  Future<BookLookupItem> updateGenre(
    int id, {
    required String name,
    int? parentId,
  }) async {
    final values = <String, dynamic>{
      'name': name.trim(),
      'parent_id': (parentId != null && parentId > 0) ? parentId : false,
    };
    await client.executeCall('book.genre', 'write', [
      [id],
      values,
    ], {});
    return BookLookupItem(
      id: id,
      name: name.trim(),
      parentId: parentId,
    );
  }

  /// Deletes a genre in Odoo `book.genre`.
  Future<void> deleteGenre(int id) async {
    await client.executeCall('book.genre', 'unlink', [
      [id]
    ], {});
  }

  Future<int> _createLookupRecord(
    String model,
    Map<String, dynamic> values,
  ) async {
    final result = await client.executeCall(
      model,
      'create',
      [values],
      {},
    );
    final createdId = _extractCreatedId(result);
    if (createdId == null || createdId <= 0) {
      throw Exception('Failed to create $model record');
    }
    return createdId;
  }

  /// Creates a new book (`product.template` with `is_book=true`, `available_in_pos=true`)
  /// in Odoo 19 and returns the newly created `product.product` variant as [ProductModel].
  Future<ProductModel> createBook(CreateBookRequest request) async {
    final resolvedAuthors = List<int>.from(request.authorIds);
    int? resolvedPublisherId = request.publisherId;
    int? resolvedGenreId = request.genreId;

    // Resolve any inline names queued while offline
    if (request.newAuthorName != null &&
        request.newAuthorName!.trim().isNotEmpty) {
      final createdAuthor = await createAuthor(request.newAuthorName!.trim());
      if (!resolvedAuthors.contains(createdAuthor.id)) {
        resolvedAuthors.add(createdAuthor.id);
      }
    }
    if (resolvedPublisherId == null &&
        request.newPublisherName != null &&
        request.newPublisherName!.trim().isNotEmpty) {
      final createdPub =
          await createPublisher(request.newPublisherName!.trim());
      resolvedPublisherId = createdPub.id;
    }
    if (resolvedGenreId == null &&
        request.newGenreName != null &&
        request.newGenreName!.trim().isNotEmpty) {
      final createdGenre = await createGenre(request.newGenreName!.trim());
      resolvedGenreId = createdGenre.id;
    }

    final payload = request.toOdooValues(
      resolvedAuthorIds: resolvedAuthors,
      resolvedPublisherId: resolvedPublisherId,
      resolvedGenreId: resolvedGenreId,
    );

    final createResult = await client.executeCall(
      'product.template',
      'create',
      [payload],
      {},
    );

    final templateId = _extractCreatedId(createResult);
    if (templateId == null || templateId <= 0) {
      throw Exception('Odoo did not return a valid book template ID');
    }

    // Fetch the authoritative product.product variant so POS orders use the exact variant ID.
    final createdProducts = await fetchProducts(
      limit: 1,
      additionalDomain: [
        ['product_tmpl_id', '=', templateId],
      ],
    );

    if (createdProducts.isNotEmpty) {
      return createdProducts.first;
    }

    // Fallback: query without available_in_pos filter if variant creation lagged slightly
    final fallbackResult = await client.executeCall(
      'product.product',
      'search_read',
      [
        [
          ['product_tmpl_id', '=', templateId]
        ]
      ],
      {
        'fields': [
          'id',
          'name',
          'display_name',
          'barcode',
          'default_code',
          'list_price',
          'pos_categ_ids',
          'taxes_id',
          'is_book',
          'isbn',
          'isbn10',
          'book_authors_display',
          'book_publisher_name',
          'book_genre_name',
          'book_qty_on_hand',
          'book_edition',
          'book_format',
          'book_publication_year',
          'publisher_id',
          'image_256',
          'image_128',
        ],
        'limit': 1,
      },
    );

    if (fallbackResult is List &&
        fallbackResult.isNotEmpty &&
        fallbackResult.first is Map<String, dynamic>) {
      return ProductModel.fromJson(
        fallbackResult.first as Map<String, dynamic>,
      );
    }

    throw Exception('Book created in Odoo (#$templateId) but variant lookup failed');
  }

  /// Fetches full editable relational fields for an existing book (`product.product`).
  Future<BookEditDetail?> fetchBookEditDetail(int productId) async {
    final result = await client.executeCall(
      'product.product',
      'search_read',
      [
        [
          ['id', '=', productId]
        ]
      ],
      {
        'fields': [
          'author_ids',
          'publisher_id',
          'genre_id',
          'pos_categ_ids',
          'book_pages',
          'book_language',
          'book_subtitle',
        ],
        'limit': 1,
      },
    );

    if (result is List &&
        result.isNotEmpty &&
        result.first is Map<String, dynamic>) {
      return BookEditDetail.fromJson(result.first as Map<String, dynamic>);
    }
    return null;
  }

  /// Updates an existing book (`product.product` -> delegates to `product.template`)
  /// in Odoo 19 and returns the refreshed [ProductModel].
  Future<ProductModel> updateBook(
    int productId,
    CreateBookRequest request,
  ) async {
    final resolvedAuthors = List<int>.from(request.authorIds);
    int? resolvedPublisherId = request.publisherId;
    int? resolvedGenreId = request.genreId;

    if (request.newAuthorName != null &&
        request.newAuthorName!.trim().isNotEmpty) {
      final createdAuthor = await createAuthor(request.newAuthorName!.trim());
      if (!resolvedAuthors.contains(createdAuthor.id)) {
        resolvedAuthors.add(createdAuthor.id);
      }
    }
    if (resolvedPublisherId == null &&
        request.newPublisherName != null &&
        request.newPublisherName!.trim().isNotEmpty) {
      final createdPub =
          await createPublisher(request.newPublisherName!.trim());
      resolvedPublisherId = createdPub.id;
    }
    if (resolvedGenreId == null &&
        request.newGenreName != null &&
        request.newGenreName!.trim().isNotEmpty) {
      final createdGenre = await createGenre(request.newGenreName!.trim());
      resolvedGenreId = createdGenre.id;
    }

    final payload = request.toOdooValues(
      resolvedAuthorIds: resolvedAuthors,
      resolvedPublisherId: resolvedPublisherId,
      resolvedGenreId: resolvedGenreId,
    );
    // Avoid rewriting product type on existing products (Odoo restricts changing type once moves exist)
    payload.remove('type');

    await client.executeCall(
      'product.product',
      'write',
      [
        [productId],
        payload,
      ],
      {},
    );

    final refreshed = await fetchProducts(
      limit: 1,
      additionalDomain: [
        ['id', '=', productId],
      ],
    );
    if (refreshed.isNotEmpty) {
      return refreshed.first;
    }
    throw Exception('Book updated in Odoo (#$productId) but refresh failed');
  }

  int? _extractCreatedId(dynamic result) {
    if (result is int) return result;
    if (result is num) return result.toInt();
    if (result is List && result.isNotEmpty) {
      final first = result.first;
      if (first is int) return first;
      if (first is num) return first.toInt();
    }
    return null;
  }
}
