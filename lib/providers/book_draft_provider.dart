import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/utils/user_error_message.dart';
import '../data/local/database_helper.dart';
import '../data/models/book_metadata_model.dart';
import '../data/models/product_model.dart';
import '../data/remote/json_rpc_client.dart';
import '../data/remote/odoo_catalog_service.dart';
import 'catalog_provider.dart';

/// State for book metadata lookups (authors, publishers, genres) and offline book drafts.
class BookDraftState {
  final List<BookLookupItem> authors;
  final List<BookLookupItem> publishers;
  final List<BookLookupItem> genres;
  final List<PendingBookDraft> pendingDrafts;
  final bool isLoadingLookups;
  final bool isSubmitting;
  final bool isSyncingDrafts;
  final String? lastError;

  const BookDraftState({
    this.authors = const [],
    this.publishers = const [],
    this.genres = const [],
    this.pendingDrafts = const [],
    this.isLoadingLookups = false,
    this.isSubmitting = false,
    this.isSyncingDrafts = false,
    this.lastError,
  });

  int get pendingCount => pendingDrafts.length;

  BookDraftState copyWith({
    List<BookLookupItem>? authors,
    List<BookLookupItem>? publishers,
    List<BookLookupItem>? genres,
    List<PendingBookDraft>? pendingDrafts,
    bool? isLoadingLookups,
    bool? isSubmitting,
    bool? isSyncingDrafts,
    String? lastError,
    bool clearError = false,
  }) {
    return BookDraftState(
      authors: authors ?? this.authors,
      publishers: publishers ?? this.publishers,
      genres: genres ?? this.genres,
      pendingDrafts: pendingDrafts ?? this.pendingDrafts,
      isLoadingLookups: isLoadingLookups ?? this.isLoadingLookups,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isSyncingDrafts: isSyncingDrafts ?? this.isSyncingDrafts,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Manages creating new books in Odoo 19, caching author/publisher/genre lookups,
/// and queuing + replaying offline book drafts in SQLite.
class BookDraftNotifier extends StateNotifier<BookDraftState> {
  final DatabaseHelper dbHelper;
  final OdooCatalogService catalogService;
  final CatalogNotifier catalogNotifier;
  final Uuid _uuid;

  BookDraftNotifier({
    required this.dbHelper,
    required this.catalogService,
    required this.catalogNotifier,
    Uuid? uuid,
  })  : _uuid = uuid ?? const Uuid(),
        super(const BookDraftState()) {
    refreshPendingDrafts();
  }

  /// Reloads pending/failed offline book drafts from SQLite.
  Future<void> refreshPendingDrafts() async {
    try {
      final drafts = await dbHelper.getPendingBookDrafts();
      if (!mounted) return;
      state = state.copyWith(pendingDrafts: drafts);
    } catch (_) {}
  }

  /// Loads authors, publishers, and genres — cached first, then refreshed from Odoo when online.
  Future<void> loadLookups({bool isOnline = true}) async {
    if (!mounted) return;
    state = state.copyWith(isLoadingLookups: true, clearError: true);

    try {
      final cachedAuthors = await dbHelper.getCachedBookLookups('authors');
      final cachedPublishers =
          await dbHelper.getCachedBookLookups('publishers');
      final cachedGenres = await dbHelper.getCachedBookLookups('genres');

      if (mounted &&
          (cachedAuthors.isNotEmpty ||
              cachedPublishers.isNotEmpty ||
              cachedGenres.isNotEmpty)) {
        state = state.copyWith(
          authors: cachedAuthors,
          publishers: cachedPublishers,
          genres: cachedGenres,
        );
      }
    } catch (_) {}

    if (!isOnline) {
      if (mounted) {
        state = state.copyWith(isLoadingLookups: false);
      }
      return;
    }

    try {
      final results = await Future.wait([
        catalogService.fetchAuthors(),
        catalogService.fetchPublishers(),
        catalogService.fetchGenres(),
      ]);

      final authors = results[0];
      final publishers = results[1];
      final genres = results[2];

      await Future.wait([
        dbHelper.cacheBookLookups('authors', authors),
        dbHelper.cacheBookLookups('publishers', publishers),
        dbHelper.cacheBookLookups('genres', genres),
      ]);

      if (!mounted) return;
      state = state.copyWith(
        authors: authors,
        publishers: publishers,
        genres: genres,
        isLoadingLookups: false,
      );
    } catch (_) {
      if (mounted) {
        state = state.copyWith(isLoadingLookups: false);
      }
    }
  }

  /// Creates a new author in Odoo when online and updates local lookup cache.
  Future<BookLookupItem?> quickCreateAuthor(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final created = await catalogService.createAuthor(trimmed);
    final updated = [...state.authors, created]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (mounted) {
      state = state.copyWith(authors: updated);
    }
    await dbHelper.cacheBookLookups('authors', updated);
    return created;
  }

  /// Creates a new publisher in Odoo when online and updates local lookup cache.
  Future<BookLookupItem?> quickCreatePublisher(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final created = await catalogService.createPublisher(trimmed);
    final updated = [...state.publishers, created]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (mounted) {
      state = state.copyWith(publishers: updated);
    }
    await dbHelper.cacheBookLookups('publishers', updated);
    return created;
  }

  /// Creates a new genre in Odoo when online and updates local lookup cache.
  Future<BookLookupItem?> quickCreateGenre(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final created = await catalogService.createGenre(trimmed);
    final updated = [...state.genres, created]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (mounted) {
      state = state.copyWith(genres: updated);
    }
    await dbHelper.cacheBookLookups('genres', updated);
    return created;
  }

  /// Creates or updates an author in Odoo `book.author` and updates local cache.
  Future<BookLookupItem> saveAuthor({
    int? id,
    required String name,
    int? birthYear,
    String? website,
  }) async {
    final saved = id == null
        ? await catalogService.createAuthor(
            name,
            birthYear: birthYear,
            website: website,
          )
        : await catalogService.updateAuthor(
            id,
            name: name,
            birthYear: birthYear,
            website: website,
          );
    final updated = [
      ...state.authors.where((a) => a.id != saved.id),
      saved,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (mounted) state = state.copyWith(authors: updated);
    await dbHelper.cacheBookLookups('authors', updated);
    return saved;
  }

  /// Deletes an author in Odoo `book.author` and updates local cache.
  Future<void> deleteAuthor(int id) async {
    await catalogService.deleteAuthor(id);
    final updated = state.authors.where((a) => a.id != id).toList();
    if (mounted) state = state.copyWith(authors: updated);
    await dbHelper.cacheBookLookups('authors', updated);
  }

  /// Creates or updates a publisher in Odoo `book.publisher` and updates local cache.
  Future<BookLookupItem> savePublisher({
    int? id,
    required String name,
    String? website,
    String? note,
  }) async {
    final saved = id == null
        ? await catalogService.createPublisher(
            name,
            website: website,
            note: note,
          )
        : await catalogService.updatePublisher(
            id,
            name: name,
            website: website,
            note: note,
          );
    final updated = [
      ...state.publishers.where((p) => p.id != saved.id),
      saved,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (mounted) state = state.copyWith(publishers: updated);
    await dbHelper.cacheBookLookups('publishers', updated);
    return saved;
  }

  /// Deletes a publisher in Odoo `book.publisher` and updates local cache.
  Future<void> deletePublisher(int id) async {
    await catalogService.deletePublisher(id);
    final updated = state.publishers.where((p) => p.id != id).toList();
    if (mounted) state = state.copyWith(publishers: updated);
    await dbHelper.cacheBookLookups('publishers', updated);
  }

  /// Creates or updates a genre in Odoo `book.genre` and updates local cache.
  Future<BookLookupItem> saveGenre({
    int? id,
    required String name,
    int? parentId,
  }) async {
    final saved = id == null
        ? await catalogService.createGenre(name, parentId: parentId)
        : await catalogService.updateGenre(id, name: name, parentId: parentId);
    final updated = [
      ...state.genres.where((g) => g.id != saved.id),
      saved,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (mounted) state = state.copyWith(genres: updated);
    await dbHelper.cacheBookLookups('genres', updated);
    return saved;
  }

  /// Deletes a genre in Odoo `book.genre` and updates local cache.
  Future<void> deleteGenre(int id) async {
    await catalogService.deleteGenre(id);
    final updated = state.genres.where((g) => g.id != id).toList();
    if (mounted) state = state.copyWith(genres: updated);
    await dbHelper.cacheBookLookups('genres', updated);
  }

  /// Submits a new book.
  ///
  /// - When online, attempts direct creation in Odoo 19 and caches the returned product.
  /// - When offline (or if a network/timeout error occurs), saves the book into the
  ///   SQLite offline draft queue so it auto-syncs on reconnection.
  /// - Odoo permission / validation errors are surfaced directly to the user.
  Future<BookCreateResult> submitBook(
    CreateBookRequest request, {
    bool isOnline = true,
  }) async {
    if (!mounted) {
      return const BookCreateResult(
        synced: false,
        errorMessage: 'Screen closed',
      );
    }

    state = state.copyWith(isSubmitting: true, clearError: true);

    if (!isOnline) {
      final draft = await _enqueueOfflineDraft(request);
      if (mounted) {
        state = state.copyWith(isSubmitting: false);
      }
      return BookCreateResult(synced: false, draft: draft);
    }

    try {
      final createdProduct = await catalogService.createBook(request);
      await catalogNotifier.upsertLocalProduct(createdProduct);

      if (mounted) {
        state = state.copyWith(isSubmitting: false);
      }
      return BookCreateResult(synced: true, product: createdProduct);
    } catch (e) {
      if (_isNetworkError(e)) {
        final draft = await _enqueueOfflineDraft(request);
        if (mounted) {
          state = state.copyWith(isSubmitting: false);
        }
        return BookCreateResult(synced: false, draft: draft);
      }

      final friendlyError = UserErrorMessage.format(e);
      if (mounted) {
        state = state.copyWith(
          isSubmitting: false,
          lastError: friendlyError,
        );
      }
      return BookCreateResult(synced: false, errorMessage: friendlyError);
    }
  }

  Future<PendingBookDraft> _enqueueOfflineDraft(
    CreateBookRequest request,
  ) async {
    final draft = PendingBookDraft(
      uuid: _uuid.v4(),
      request: request,
      syncStatus: 'pending',
      createdAt: DateTime.now(),
    );
    await dbHelper.enqueueBookDraft(draft);
    await refreshPendingDrafts();
    return draft;
  }

  /// Replays all pending/failed offline book drafts to Odoo in FIFO order.
  /// Returns the number of drafts successfully synced.
  Future<int> syncPendingBookDrafts() async {
    if (!mounted || state.isSyncingDrafts) return 0;
    state = state.copyWith(isSyncingDrafts: true, clearError: true);

    int syncedCount = 0;
    final drafts = await dbHelper.getPendingBookDrafts();

    for (final draft in drafts) {
      await dbHelper.markBookDraftSyncing(draft.uuid);
      try {
        final createdProduct = await catalogService.createBook(draft.request);
        await dbHelper.markBookDraftSynced(draft.uuid, createdProduct.id);
        await catalogNotifier.upsertLocalProduct(createdProduct);
        syncedCount++;
      } catch (e) {
        await dbHelper.markBookDraftFailed(draft.uuid, e.toString());
        if (mounted) {
          state = state.copyWith(lastError: UserErrorMessage.format(e));
        }
        // Stop early on network error; continue to next draft on record-level error
        if (_isNetworkError(e)) {
          break;
        }
      }
    }

    if (mounted) {
      state = state.copyWith(isSyncingDrafts: false);
      await refreshPendingDrafts();
    }
    return syncedCount;
  }

  /// Removes a queued offline draft from SQLite.
  Future<void> deleteDraft(String uuid) async {
    await dbHelper.deleteBookDraft(uuid);
    await refreshPendingDrafts();
  }

  /// Fetches extra editable fields (`author_ids`, `genre_id`, `pages`, etc.) for an existing book.
  Future<BookEditDetail?> fetchBookEditDetail(int productId) async {
    try {
      return await catalogService.fetchBookEditDetail(productId);
    } catch (_) {
      return null;
    }
  }

  /// Updates an existing book in Odoo 19 and refreshes the local catalog cache.
  Future<BookCreateResult> updateBook(
    int productId,
    CreateBookRequest request, {
    bool isOnline = true,
  }) async {
    if (!mounted) {
      return const BookCreateResult(
        synced: false,
        errorMessage: 'Screen closed',
      );
    }
    if (!isOnline) {
      return const BookCreateResult(
        synced: false,
        errorMessage:
            'Editing an existing book requires an internet connection.',
      );
    }

    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final updated = await catalogService.updateBook(productId, request);
      await catalogNotifier.upsertLocalProduct(updated);
      if (mounted) {
        state = state.copyWith(isSubmitting: false);
      }
      return BookCreateResult(synced: true, product: updated);
    } catch (e) {
      final friendly = UserErrorMessage.format(e);
      if (mounted) {
        state = state.copyWith(isSubmitting: false, lastError: friendly);
      }
      return BookCreateResult(synced: false, errorMessage: friendly);
    }
  }

  /// Imports parsed Excel book rows into Odoo (updating existing matches by ISBN/barcode/title,
  /// creating new ones live when online, or queuing new ones offline when disconnected).
  Future<BookExcelImportSummary> importBooksFromRequests(
    List<CreateBookRequest> requests, {
    bool isOnline = true,
  }) async {
    int created = 0;
    int updated = 0;
    int queuedOffline = 0;
    int failed = 0;
    final errors = <String>[];

    // Ensure lookup tables are loaded so author/publisher/genre names resolve to existing IDs
    if (isOnline &&
        state.authors.isEmpty &&
        state.publishers.isEmpty &&
        state.genres.isEmpty) {
      await loadLookups(isOnline: true);
    }

    final existingProducts = List<ProductModel>.from(
      catalogNotifier.state.products,
    );

    for (var i = 0; i < requests.length; i++) {
      final rawReq = requests[i];
      final resolvedReq = _resolveLookupNamesFromCache(rawReq);

      // Find existing match by ISBN, Barcode, or exact Title
      ProductModel? match;
      final isbn = resolvedReq.isbn?.trim().toLowerCase();
      final barcode = resolvedReq.barcode?.trim().toLowerCase();
      final title = resolvedReq.name.trim().toLowerCase();

      for (final p in existingProducts) {
        final pIsbn = p.isbn?.trim().toLowerCase();
        final pBarcode = p.barcode?.trim().toLowerCase();
        if (isbn != null &&
            isbn.isNotEmpty &&
            (pIsbn == isbn || pBarcode == isbn)) {
          match = p;
          break;
        }
        if (barcode != null &&
            barcode.isNotEmpty &&
            (pBarcode == barcode || pIsbn == barcode)) {
          match = p;
          break;
        }
        if (p.name.trim().toLowerCase() == title) {
          match = p;
          break;
        }
      }

      if (match != null && isOnline) {
        final res = await updateBook(match.id, resolvedReq, isOnline: true);
        if (res.isSuccess && res.product != null) {
          updated++;
        } else {
          failed++;
          errors.add(
            'Row ${i + 2} (${resolvedReq.name}): ${res.errorMessage ?? 'Update failed'}',
          );
        }
      } else {
        final res = await submitBook(resolvedReq, isOnline: isOnline);
        if (res.isSuccess) {
          if (res.synced && res.product != null) {
            created++;
            existingProducts.add(res.product!);
          } else {
            queuedOffline++;
          }
        } else {
          failed++;
          errors.add(
            'Row ${i + 2} (${resolvedReq.name}): ${res.errorMessage ?? 'Create failed'}',
          );
        }
      }
    }

    return BookExcelImportSummary(
      created: created,
      updated: updated,
      queuedOffline: queuedOffline,
      failed: failed,
      errors: errors,
    );
  }

  /// Imports parsed Excel author rows into Odoo `book.author` (updating existing matches
  /// by case-insensitive name and creating new records).
  Future<CatalogEntityImportSummary> importAuthorsFromRows(
    List<CatalogEntityImportRow> rows,
  ) async {
    int created = 0;
    int updated = 0;
    int failed = 0;
    final errors = <String>[];

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final target = row.name.trim().toLowerCase();
      BookLookupItem? match;
      for (final existing in state.authors) {
        if (existing.name.trim().toLowerCase() == target) {
          match = existing;
          break;
        }
      }

      try {
        await saveAuthor(
          id: match?.id,
          name: row.name,
          birthYear: row.birthYear ?? match?.birthYear,
          website: row.website ?? match?.website,
        );
        if (match != null) {
          updated++;
        } else {
          created++;
        }
      } catch (e) {
        failed++;
        errors.add('Row ${i + 2} (${row.name}): ${UserErrorMessage.format(e)}');
      }
    }

    return CatalogEntityImportSummary(
      created: created,
      updated: updated,
      failed: failed,
      errors: errors,
    );
  }

  /// Imports parsed Excel publisher rows into Odoo `book.publisher` (updating existing matches
  /// by case-insensitive name and creating new records).
  Future<CatalogEntityImportSummary> importPublishersFromRows(
    List<CatalogEntityImportRow> rows,
  ) async {
    int created = 0;
    int updated = 0;
    int failed = 0;
    final errors = <String>[];

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final target = row.name.trim().toLowerCase();
      BookLookupItem? match;
      for (final existing in state.publishers) {
        if (existing.name.trim().toLowerCase() == target) {
          match = existing;
          break;
        }
      }

      try {
        await savePublisher(
          id: match?.id,
          name: row.name,
          website: row.website ?? match?.website,
          note: row.note ?? match?.note,
        );
        if (match != null) {
          updated++;
        } else {
          created++;
        }
      } catch (e) {
        failed++;
        errors.add('Row ${i + 2} (${row.name}): ${UserErrorMessage.format(e)}');
      }
    }

    return CatalogEntityImportSummary(
      created: created,
      updated: updated,
      failed: failed,
      errors: errors,
    );
  }

  /// Imports parsed Excel genre rows into Odoo `book.genre` (resolving or creating
  /// referenced parent genres, updating existing matches, and creating new records).
  Future<CatalogEntityImportSummary> importGenresFromRows(
    List<CatalogEntityImportRow> rows,
  ) async {
    int created = 0;
    int updated = 0;
    int failed = 0;
    final errors = <String>[];

    BookLookupItem? findGenreByName(String name) {
      final target = name.trim().toLowerCase();
      for (final g in state.genres) {
        if (g.name.trim().toLowerCase() == target ||
            (g.completeName?.trim().toLowerCase() == target)) {
          return g;
        }
      }
      return null;
    }

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      try {
        final match = findGenreByName(row.name);

        int? resolvedParentId = match?.parentId;
        final parentName = row.parentName?.trim();
        if (parentName != null &&
            parentName.isNotEmpty &&
            parentName.toLowerCase() != row.name.trim().toLowerCase()) {
          var parentMatch = findGenreByName(parentName);
          parentMatch ??= await saveGenre(name: parentName);
          if (parentMatch.id != match?.id) {
            resolvedParentId = parentMatch.id;
          }
        }

        await saveGenre(
          id: match?.id,
          name: row.name,
          parentId: resolvedParentId,
        );
        if (match != null) {
          updated++;
        } else {
          created++;
        }
      } catch (e) {
        failed++;
        errors.add('Row ${i + 2} (${row.name}): ${UserErrorMessage.format(e)}');
      }
    }

    return CatalogEntityImportSummary(
      created: created,
      updated: updated,
      failed: failed,
      errors: errors,
    );
  }

  CreateBookRequest _resolveLookupNamesFromCache(CreateBookRequest req) {
    final authorIds = List<int>.from(req.authorIds);
    String? remainingNewAuthor = req.newAuthorName;
    if (remainingNewAuthor != null && remainingNewAuthor.trim().isNotEmpty) {
      final target = remainingNewAuthor.trim().toLowerCase();
      for (final a in state.authors) {
        if (a.name.trim().toLowerCase() == target) {
          if (!authorIds.contains(a.id)) authorIds.add(a.id);
          remainingNewAuthor = null;
          break;
        }
      }
    }

    int? publisherId = req.publisherId;
    String? remainingNewPublisher = req.newPublisherName;
    if (publisherId == null &&
        remainingNewPublisher != null &&
        remainingNewPublisher.trim().isNotEmpty) {
      final target = remainingNewPublisher.trim().toLowerCase();
      for (final p in state.publishers) {
        if (p.name.trim().toLowerCase() == target) {
          publisherId = p.id;
          remainingNewPublisher = null;
          break;
        }
      }
    }

    int? genreId = req.genreId;
    String? remainingNewGenre = req.newGenreName;
    if (genreId == null &&
        remainingNewGenre != null &&
        remainingNewGenre.trim().isNotEmpty) {
      final target = remainingNewGenre.trim().toLowerCase();
      for (final g in state.genres) {
        if (g.name.trim().toLowerCase() == target) {
          genreId = g.id;
          remainingNewGenre = null;
          break;
        }
      }
    }

    return CreateBookRequest(
      name: req.name,
      listPrice: req.listPrice,
      bookQtyOnHand: req.bookQtyOnHand,
      isbn: req.isbn,
      barcode: req.barcode,
      defaultCode: req.defaultCode,
      authorIds: authorIds,
      newAuthorName: remainingNewAuthor,
      publisherId: publisherId,
      newPublisherName: remainingNewPublisher,
      genreId: genreId,
      newGenreName: remainingNewGenre,
      posCategIds: req.posCategIds,
      bookFormat: req.bookFormat,
      bookEdition: req.bookEdition,
      bookPublicationYear: req.bookPublicationYear,
      bookPages: req.bookPages,
      bookLanguage: req.bookLanguage,
      bookSubtitle: req.bookSubtitle,
    );
  }

  bool _isNetworkError(Object error) {
    if (error is SocketException || error is TimeoutException) {
      return true;
    }
    if (error is OdooException) {
      // Server-side Odoo exceptions (AccessError, ValidationError, etc.) are NOT network failures
      return false;
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection refused') ||
        msg.contains('network is unreachable') ||
        msg.contains('clientexception') ||
        msg.contains('timed out') ||
        msg.contains('connection closed');
  }
}

/// Global provider for book lookups & offline book draft queue.
final bookDraftProvider =
    StateNotifierProvider<BookDraftNotifier, BookDraftState>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  final catalogService = ref.watch(catalogServiceProvider);
  final catalogNotifier = ref.watch(catalogProvider.notifier);
  return BookDraftNotifier(
    dbHelper: dbHelper,
    catalogService: catalogService,
    catalogNotifier: catalogNotifier,
  );
});
