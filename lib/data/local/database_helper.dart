import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/book_metadata_model.dart';
import '../models/category_model.dart';
import '../models/partner_model.dart';
import '../models/pos_config_model.dart';
import '../models/product_model.dart';

/// Database helper managing SQLite persistence for cached master data and offline orders.
class DatabaseHelper {
  static const int currentDatabaseVersion = 4;
  static DatabaseHelper? _instance;
  static Database? _database;

  final String? customDbPath;
  final int? _schemaVersion;

  DatabaseHelper._internal({this.customDbPath, int? versionOverride})
      : _schemaVersion = versionOverride;

  /// Factory constructor returning singleton or custom-pathed helper (for tests).
  factory DatabaseHelper({String? customDbPath, int? schemaVersion}) {
    if (customDbPath != null || schemaVersion != null) {
      return DatabaseHelper._internal(
        customDbPath: customDbPath,
        versionOverride: schemaVersion,
      );
    }
    _instance ??= DatabaseHelper._internal();
    return _instance!;
  }

  /// Initializes SQLite FFI if running in unit tests or on desktop platforms.
  static void initializeFfi() {
    if (!kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  /// Returns active SQLite database instance.
  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    initializeFfi();

    String path;
    if (customDbPath != null) {
      path = customDbPath!;
    } else if (kIsWeb) {
      path = 'metapos.db';
    } else if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      final docDir = await getApplicationDocumentsDirectory();
      path = join(docDir.path, 'metapos.db');
    } else {
      path = join(await getDatabasesPath(), 'metapos.db');
    }

    final version = _schemaVersion ?? currentDatabaseVersion;

    return await openDatabase(
      path,
      version: version,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE cached_products ADD COLUMN book_edition TEXT');
      await db.execute('ALTER TABLE cached_products ADD COLUMN book_format TEXT');
      await db.execute('ALTER TABLE cached_products ADD COLUMN book_publication_year INTEGER');
      await db.execute('ALTER TABLE cached_products ADD COLUMN publisher_id INTEGER');
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE cached_products ADD COLUMN image_128 TEXT');
    }
    if (oldVersion < 4) {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='local_orders'",
      );
      if (tables.isNotEmpty) {
        final columns = await db.rawQuery("PRAGMA table_info('local_orders')");
        final columnNames = columns.map((c) => c['name'] as String).toSet();
        if (!columnNames.contains('is_refund')) {
          await db.execute('ALTER TABLE local_orders ADD COLUMN is_refund INTEGER DEFAULT 0');
        }
        if (!columnNames.contains('refunded_order_id')) {
          await db.execute('ALTER TABLE local_orders ADD COLUMN refunded_order_id INTEGER');
        }
      }
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    // 1. Cached Products Table
    await db.execute('''
      CREATE TABLE cached_products (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        display_name TEXT,
        barcode TEXT,
        default_code TEXT,
        list_price REAL NOT NULL,
        price REAL NOT NULL,
        pos_categ_ids TEXT,
        category_id INTEGER,
        taxes_id TEXT,
        is_book INTEGER NOT NULL DEFAULT 1,
        isbn TEXT,
        isbn10 TEXT,
        book_authors_display TEXT,
        authors TEXT,
        book_publisher_name TEXT,
        publisher TEXT,
        book_genre_name TEXT,
        genre TEXT,
        book_qty_on_hand INTEGER NOT NULL DEFAULT 0,
        stock_qty INTEGER NOT NULL DEFAULT 0,
        book_edition TEXT,
        book_format TEXT,
        book_publication_year INTEGER,
        publisher_id INTEGER,
        image_128 TEXT,
        updated_at TEXT NOT NULL
      )
    ''');

    // 2. Cached Categories Table
    await db.execute('''
      CREATE TABLE cached_categories (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        parent_id INTEGER,
        child_ids TEXT,
        sequence INTEGER DEFAULT 0
      )
    ''');

    // 3. Cached Partners Table
    await db.execute('''
      CREATE TABLE cached_partners (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT,
        email TEXT,
        street TEXT,
        city TEXT,
        barcode TEXT
      )
    ''');

    // 4. Local Offline Orders Queue Table
    await db.execute('''
      CREATE TABLE local_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE NOT NULL,
        pos_reference TEXT NOT NULL,
        session_id INTEGER NOT NULL,
        partner_id INTEGER,
        amount_total REAL NOT NULL,
        payload_json TEXT NOT NULL,
        sync_status TEXT CHECK(sync_status IN ('pending', 'syncing', 'synced', 'failed')) DEFAULT 'pending',
        retry_count INTEGER DEFAULT 0,
        last_error TEXT,
        created_at TEXT NOT NULL,
        synced_at TEXT,
        is_refund INTEGER DEFAULT 0,
        refunded_order_id INTEGER
      )
    ''');

    // 5. Key-value App Settings & Cached Web Store Configs
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');
  }

  // --- Products Cache Methods ---

  Future<void> cacheProducts(List<ProductModel> products) async {
    final db = await database;
    final batch = db.batch();
    for (final p in products) {
      batch.insert(
        'cached_products',
        p.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<ProductModel>> getCachedProducts() async {
    final db = await database;
    final maps = await db.query('cached_products');
    return maps.map((m) => ProductModel.fromMap(m)).toList();
  }

  Future<void> clearProducts() async {
    final db = await database;
    await db.delete('cached_products');
  }

  // --- Categories Cache Methods ---

  Future<void> cacheCategories(List<CategoryModel> categories) async {
    final db = await database;
    final batch = db.batch();
    for (final c in categories) {
      batch.insert(
        'cached_categories',
        c.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<CategoryModel>> getCachedCategories() async {
    final db = await database;
    final maps = await db.query('cached_categories', orderBy: 'sequence ASC');
    return maps.map((m) => CategoryModel.fromMap(m)).toList();
  }

  // --- Partners Cache Methods ---

  Future<void> cachePartners(List<PartnerModel> partners) async {
    final db = await database;
    final batch = db.batch();
    for (final p in partners) {
      batch.insert(
        'cached_partners',
        p.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<PartnerModel>> getCachedPartners({String? search}) async {
    final db = await database;
    final List<Map<String, dynamic>> maps;
    if (search != null && search.trim().isNotEmpty) {
      final q = '%${search.trim()}%';
      maps = await db.query(
        'cached_partners',
        where: 'name LIKE ? OR phone LIKE ? OR barcode = ?',
        whereArgs: [q, q, search.trim()],
      );
    } else {
      maps = await db.query('cached_partners');
    }
    return maps.map((m) => PartnerModel.fromMap(m)).toList();
  }

  /// Closes database connection.
  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}

/// Extension helpers for `app_settings` persistence and cached web `pos.config` stores.
/// Defined as an extension so existing test fakes implementing `DatabaseHelper` stay compatible.
extension DatabaseSettingsExt on DatabaseHelper {
  Future<void> _ensureSettingsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');
  }

  /// Reads a persisted string setting from `app_settings`, returning null if missing.
  Future<String?> getSetting(String key) async {
    try {
      final db = await database;
      await _ensureSettingsTable(db);
      final rows = await db.query(
        'app_settings',
        where: 'key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      return rows.first['value'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Persists or deletes a string setting in `app_settings`.
  Future<void> setSetting(String key, String? value) async {
    try {
      final db = await database;
      await _ensureSettingsTable(db);
      if (value == null) {
        await db.delete('app_settings', where: 'key = ?', whereArgs: [key]);
      } else {
        await db.insert(
          'app_settings',
          {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}
  }

  /// Persists POS configs fetched from Odoo Web so subsequent logins show real store names.
  Future<void> cachePosConfigs(List<PosConfigModel> configs) async {
    final encoded = jsonEncode(configs.map((c) => c.toJson()).toList());
    await setSetting('cached_pos_configs', encoded);
  }

  /// Reads previously fetched web POS configs, or returns empty list if none exist.
  Future<List<PosConfigModel>> getCachedPosConfigs() async {
    try {
      final raw = await getSetting('cached_pos_configs');
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(PosConfigModel.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Clears cached web POS configs (e.g. when server URL or database changes).
  Future<void> clearCachedPosConfigs() async {
    await setSetting('cached_pos_configs', null);
    await setSetting('login_selected_config_id', null);
    await setSetting('cached_store_name', null);
  }
}

/// Extension helpers for offline book draft queue and cached book lookup metadata
/// (`book.author`, `book.publisher`, `book.genre`).
/// Defined as an extension so existing test fakes implementing `DatabaseHelper` stay compatible.
extension DatabaseBookDraftsExt on DatabaseHelper {
  Future<void> _ensureBookDraftsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_book_drafts (
        uuid TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        isbn TEXT,
        payload_json TEXT NOT NULL,
        sync_status TEXT CHECK(sync_status IN ('pending', 'syncing', 'synced', 'failed')) DEFAULT 'pending',
        retry_count INTEGER DEFAULT 0,
        last_error TEXT,
        created_at TEXT NOT NULL,
        synced_at TEXT,
        synced_product_id INTEGER
      )
    ''');
  }

  /// Persists a new offline book draft in SQLite.
  Future<void> enqueueBookDraft(PendingBookDraft draft) async {
    final db = await database;
    await _ensureBookDraftsTable(db);
    await db.insert(
      'local_book_drafts',
      {
        'uuid': draft.uuid,
        'name': draft.request.name.trim(),
        'isbn': draft.request.isbn?.trim(),
        'payload_json': jsonEncode(draft.request.toJson()),
        'sync_status': draft.syncStatus,
        'retry_count': draft.retryCount,
        'last_error': draft.lastError,
        'created_at': draft.createdAt.toIso8601String(),
        'synced_at': null,
        'synced_product_id': draft.syncedProductId,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Returns all pending and failed book drafts in FIFO order (`created_at ASC`).
  Future<List<PendingBookDraft>> getPendingBookDrafts() async {
    try {
      final db = await database;
      await _ensureBookDraftsTable(db);
      final rows = await db.query(
        'local_book_drafts',
        where: 'sync_status IN (?, ?)',
        whereArgs: ['pending', 'failed'],
        orderBy: 'created_at ASC',
      );
      return rows.map(PendingBookDraft.fromDbRow).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Marks a draft as actively syncing.
  Future<void> markBookDraftSyncing(String uuid) async {
    final db = await database;
    await _ensureBookDraftsTable(db);
    await db.update(
      'local_book_drafts',
      {'sync_status': 'syncing'},
      where: 'uuid = ?',
      whereArgs: [uuid],
    );
  }

  /// Marks a draft as synced with the authoritative Odoo `product.product` ID.
  Future<void> markBookDraftSynced(String uuid, int productId) async {
    final db = await database;
    await _ensureBookDraftsTable(db);
    await db.update(
      'local_book_drafts',
      {
        'sync_status': 'synced',
        'synced_at': DateTime.now().toIso8601String(),
        'synced_product_id': productId,
        'last_error': null,
      },
      where: 'uuid = ?',
      whereArgs: [uuid],
    );
  }

  /// Marks a draft as failed and increments retry count.
  Future<void> markBookDraftFailed(String uuid, String error) async {
    final db = await database;
    await _ensureBookDraftsTable(db);
    await db.rawUpdate(
      '''
      UPDATE local_book_drafts
      SET sync_status = 'failed',
          last_error = ?,
          retry_count = retry_count + 1
      WHERE uuid = ?
      ''',
      [error, uuid],
    );
  }

  /// Deletes a queued book draft (e.g. discarded by user).
  Future<void> deleteBookDraft(String uuid) async {
    final db = await database;
    await _ensureBookDraftsTable(db);
    await db.delete(
      'local_book_drafts',
      where: 'uuid = ?',
      whereArgs: [uuid],
    );
  }

  /// Caches book lookup items (`book.author`, `book.publisher`, `book.genre`) for offline picking.
  Future<void> cacheBookLookups(String key, List<BookLookupItem> items) async {
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await setSetting('cached_book_lookup_$key', encoded);
  }

  /// Reads cached book lookup items for offline picking.
  Future<List<BookLookupItem>> getCachedBookLookups(String key) async {
    try {
      final raw = await getSetting('cached_book_lookup_$key');
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(BookLookupItem.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
