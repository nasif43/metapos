import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/utils/user_error_message.dart';
import '../data/local/database_helper.dart';
import '../data/models/book_metadata_model.dart';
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
