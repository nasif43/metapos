import 'dart:convert';
import 'product_model.dart';

/// Lightweight lookup & management record for Odoo `book.author`, `book.publisher`, and `book.genre`.
class BookLookupItem {
  final int id;
  final String name;
  final int bookCount;
  final int? birthYear;
  final String? website;
  final String? note;
  final int? parentId;
  final String? parentName;
  final String? completeName;

  const BookLookupItem({
    required this.id,
    required this.name,
    this.bookCount = 0,
    this.birthYear,
    this.website,
    this.note,
    this.parentId,
    this.parentName,
    this.completeName,
  });

  factory BookLookupItem.fromJson(Map<String, dynamic> json) {
    int? parsedParentId;
    String? parsedParentName;
    final rawParent = json['parent_id'];
    if (rawParent is List && rawParent.isNotEmpty) {
      parsedParentId = (rawParent[0] as num?)?.toInt();
      if (rawParent.length > 1 && rawParent[1] is String) {
        parsedParentName = rawParent[1] as String;
      }
    } else if (rawParent is num) {
      parsedParentId = rawParent.toInt();
    }

    return BookLookupItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      bookCount: (json['book_count'] as num?)?.toInt() ?? 0,
      birthYear: (json['birth_year'] as num?)?.toInt(),
      website: json['website'] is String ? json['website'] as String : null,
      note: json['note'] is String ? json['note'] as String : null,
      parentId: parsedParentId,
      parentName: parsedParentName ??
          (json['parent_name'] is String ? json['parent_name'] as String : null),
      completeName: json['complete_name'] is String
          ? json['complete_name'] as String
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'book_count': bookCount,
        if (birthYear != null) 'birth_year': birthYear,
        if (website != null) 'website': website,
        if (note != null) 'note': note,
        if (parentId != null) 'parent_id': parentId,
        if (parentName != null) 'parent_name': parentName,
        if (completeName != null) 'complete_name': completeName,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BookLookupItem && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Supported book format choices matching Odoo 19 `product.template.book_format`.
abstract final class BookFormats {
  static const List<({String value, String labelBn, String labelEn})> all = [
    (value: 'paperback', labelBn: 'পেপারব্যাক', labelEn: 'Paperback'),
    (value: 'hardcover', labelBn: 'হার্ডকভার', labelEn: 'Hardcover'),
    (value: 'pocket', labelBn: 'পকেট সংস্করণ', labelEn: 'Pocket'),
    (value: 'board', labelBn: 'বোর্ড বুক', labelEn: 'Board Book'),
    (value: 'comic', labelBn: 'কমিকস', labelEn: 'Comic'),
    (value: 'audio', labelBn: 'অডিও বুক', labelEn: 'Audiobook'),
    (value: 'ebook', labelBn: 'ই-বুক', labelEn: 'E-Book'),
    (value: 'other', labelBn: 'অন্যান্য', labelEn: 'Other'),
  ];
}

/// Validated payload for creating a new book (`product.template`) in Odoo 19.
class CreateBookRequest {
  final String name;
  final double listPrice;
  final int bookQtyOnHand;
  final String? isbn;
  final String? barcode;
  final String? defaultCode;
  final List<int> authorIds;
  final String? newAuthorName;
  final int? publisherId;
  final String? newPublisherName;
  final int? genreId;
  final String? newGenreName;
  final List<int> posCategIds;
  final String? bookFormat;
  final String? bookEdition;
  final int? bookPublicationYear;
  final int? bookPages;
  final String? bookLanguage;
  final String? bookSubtitle;

  const CreateBookRequest({
    required this.name,
    required this.listPrice,
    this.bookQtyOnHand = 1,
    this.isbn,
    this.barcode,
    this.defaultCode,
    this.authorIds = const [],
    this.newAuthorName,
    this.publisherId,
    this.newPublisherName,
    this.genreId,
    this.newGenreName,
    this.posCategIds = const [],
    this.bookFormat,
    this.bookEdition,
    this.bookPublicationYear,
    this.bookPages,
    this.bookLanguage,
    this.bookSubtitle,
  });

  CreateBookRequest copyWith({
    String? name,
    double? listPrice,
    int? bookQtyOnHand,
    String? isbn,
    String? barcode,
    String? defaultCode,
    List<int>? authorIds,
    String? newAuthorName,
    int? publisherId,
    String? newPublisherName,
    int? genreId,
    String? newGenreName,
    List<int>? posCategIds,
    String? bookFormat,
    String? bookEdition,
    int? bookPublicationYear,
    int? bookPages,
    String? bookLanguage,
    String? bookSubtitle,
  }) {
    return CreateBookRequest(
      name: name ?? this.name,
      listPrice: listPrice ?? this.listPrice,
      bookQtyOnHand: bookQtyOnHand ?? this.bookQtyOnHand,
      isbn: isbn ?? this.isbn,
      barcode: barcode ?? this.barcode,
      defaultCode: defaultCode ?? this.defaultCode,
      authorIds: authorIds ?? this.authorIds,
      newAuthorName: newAuthorName ?? this.newAuthorName,
      publisherId: publisherId ?? this.publisherId,
      newPublisherName: newPublisherName ?? this.newPublisherName,
      genreId: genreId ?? this.genreId,
      newGenreName: newGenreName ?? this.newGenreName,
      posCategIds: posCategIds ?? this.posCategIds,
      bookFormat: bookFormat ?? this.bookFormat,
      bookEdition: bookEdition ?? this.bookEdition,
      bookPublicationYear: bookPublicationYear ?? this.bookPublicationYear,
      bookPages: bookPages ?? this.bookPages,
      bookLanguage: bookLanguage ?? this.bookLanguage,
      bookSubtitle: bookSubtitle ?? this.bookSubtitle,
    );
  }

  /// Converts to an Odoo 19 `product.template.create` values map.
  Map<String, dynamic> toOdooValues({
    List<int>? resolvedAuthorIds,
    int? resolvedPublisherId,
    int? resolvedGenreId,
  }) {
    final trimmedName = name.trim();
    final trimmedIsbn = isbn?.trim();
    final trimmedBarcode = barcode?.trim();
    final effectiveBarcode =
        (trimmedBarcode != null && trimmedBarcode.isNotEmpty)
            ? trimmedBarcode
            : ((trimmedIsbn != null && trimmedIsbn.isNotEmpty)
                ? trimmedIsbn
                : null);

    final values = <String, dynamic>{
      'name': trimmedName,
      'list_price': listPrice,
      'is_book': true,
      'available_in_pos': true,
      'type': 'consu',
      'book_qty_on_hand': bookQtyOnHand < 0 ? 0 : bookQtyOnHand,
    };

    if (trimmedIsbn != null && trimmedIsbn.isNotEmpty) {
      values['isbn'] = trimmedIsbn;
    }
    if (effectiveBarcode != null && effectiveBarcode.isNotEmpty) {
      values['barcode'] = effectiveBarcode;
    }
    if (defaultCode != null && defaultCode!.trim().isNotEmpty) {
      values['default_code'] = defaultCode!.trim();
    }

    final finalAuthorIds = resolvedAuthorIds ?? authorIds;
    if (finalAuthorIds.isNotEmpty) {
      values['author_ids'] = [
        [6, 0, finalAuthorIds]
      ];
    }

    final finalPublisherId = resolvedPublisherId ?? publisherId;
    if (finalPublisherId != null && finalPublisherId > 0) {
      values['publisher_id'] = finalPublisherId;
    }

    final finalGenreId = resolvedGenreId ?? genreId;
    if (finalGenreId != null && finalGenreId > 0) {
      values['genre_id'] = finalGenreId;
    }

    if (posCategIds.isNotEmpty) {
      values['pos_categ_ids'] = [
        [6, 0, posCategIds]
      ];
    }

    if (bookFormat != null && bookFormat!.trim().isNotEmpty) {
      values['book_format'] = bookFormat!.trim();
    }
    if (bookEdition != null && bookEdition!.trim().isNotEmpty) {
      values['book_edition'] = bookEdition!.trim();
    }
    if (bookPublicationYear != null && bookPublicationYear! > 0) {
      values['book_publication_year'] = bookPublicationYear;
    }
    if (bookPages != null && bookPages! > 0) {
      values['book_pages'] = bookPages;
    }
    if (bookLanguage != null && bookLanguage!.trim().isNotEmpty) {
      values['book_language'] = bookLanguage!.trim();
    }
    if (bookSubtitle != null && bookSubtitle!.trim().isNotEmpty) {
      values['book_subtitle'] = bookSubtitle!.trim();
    }

    return values;
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'list_price': listPrice,
        'book_qty_on_hand': bookQtyOnHand,
        'isbn': isbn,
        'barcode': barcode,
        'default_code': defaultCode,
        'author_ids': authorIds,
        'new_author_name': newAuthorName,
        'publisher_id': publisherId,
        'new_publisher_name': newPublisherName,
        'genre_id': genreId,
        'new_genre_name': newGenreName,
        'pos_categ_ids': posCategIds,
        'book_format': bookFormat,
        'book_edition': bookEdition,
        'book_publication_year': bookPublicationYear,
        'book_pages': bookPages,
        'book_language': bookLanguage,
        'book_subtitle': bookSubtitle,
      };

  factory CreateBookRequest.fromJson(Map<String, dynamic> json) {
    return CreateBookRequest(
      name: json['name']?.toString() ?? '',
      listPrice: (json['list_price'] as num?)?.toDouble() ?? 0.0,
      bookQtyOnHand: (json['book_qty_on_hand'] as num?)?.toInt() ?? 1,
      isbn: json['isbn']?.toString(),
      barcode: json['barcode']?.toString(),
      defaultCode: json['default_code']?.toString(),
      authorIds: (json['author_ids'] as List?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [],
      newAuthorName: json['new_author_name']?.toString(),
      publisherId: (json['publisher_id'] as num?)?.toInt(),
      newPublisherName: json['new_publisher_name']?.toString(),
      genreId: (json['genre_id'] as num?)?.toInt(),
      newGenreName: json['new_genre_name']?.toString(),
      posCategIds: (json['pos_categ_ids'] as List?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [],
      bookFormat: json['book_format']?.toString(),
      bookEdition: json['book_edition']?.toString(),
      bookPublicationYear: (json['book_publication_year'] as num?)?.toInt(),
      bookPages: (json['book_pages'] as num?)?.toInt(),
      bookLanguage: json['book_language']?.toString(),
      bookSubtitle: json['book_subtitle']?.toString(),
    );
  }
}

/// Offline draft book entry persisted in SQLite until synced to Odoo.
class PendingBookDraft {
  final String uuid;
  final CreateBookRequest request;
  final String syncStatus;
  final int retryCount;
  final String? lastError;
  final DateTime createdAt;
  final int? syncedProductId;

  const PendingBookDraft({
    required this.uuid,
    required this.request,
    this.syncStatus = 'pending',
    this.retryCount = 0,
    this.lastError,
    required this.createdAt,
    this.syncedProductId,
  });

  bool get isPending => syncStatus == 'pending' || syncStatus == 'failed';

  factory PendingBookDraft.fromDbRow(Map<String, dynamic> row) {
    final decoded =
        jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
    return PendingBookDraft(
      uuid: row['uuid'] as String,
      request: CreateBookRequest.fromJson(decoded),
      syncStatus: row['sync_status'] as String? ?? 'pending',
      retryCount: (row['retry_count'] as num?)?.toInt() ?? 0,
      lastError: row['last_error'] as String?,
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ??
          DateTime.now(),
      syncedProductId: (row['synced_product_id'] as num?)?.toInt(),
    );
  }
}

/// Result returned when submitting a new book from mobile.
class BookCreateResult {
  final bool synced;
  final ProductModel? product;
  final PendingBookDraft? draft;
  final String? errorMessage;

  const BookCreateResult({
    required this.synced,
    this.product,
    this.draft,
    this.errorMessage,
  });

  bool get isSuccess => errorMessage == null && (product != null || draft != null);
}

/// Extra relational & descriptive fields fetched from Odoo when editing an existing book.
class BookEditDetail {
  final List<int> authorIds;
  final int? publisherId;
  final int? genreId;
  final List<int> posCategIds;
  final int? bookPages;
  final String? bookLanguage;
  final String? bookSubtitle;

  const BookEditDetail({
    this.authorIds = const [],
    this.publisherId,
    this.genreId,
    this.posCategIds = const [],
    this.bookPages,
    this.bookLanguage,
    this.bookSubtitle,
  });

  factory BookEditDetail.fromJson(Map<String, dynamic> json) {
    int? parseM2o(dynamic raw) {
      if (raw is List && raw.isNotEmpty && raw.first is num) {
        return (raw.first as num).toInt();
      }
      if (raw is num) return raw.toInt();
      return null;
    }

    List<int> parseM2m(dynamic raw) {
      if (raw is List) {
        return raw.whereType<num>().map((e) => e.toInt()).toList();
      }
      return const [];
    }

    return BookEditDetail(
      authorIds: parseM2m(json['author_ids']),
      publisherId: parseM2o(json['publisher_id']),
      genreId: parseM2o(json['genre_id']),
      posCategIds: parseM2m(json['pos_categ_ids']),
      bookPages: (json['book_pages'] as num?)?.toInt(),
      bookLanguage:
          json['book_language'] is String ? json['book_language'] as String : null,
      bookSubtitle:
          json['book_subtitle'] is String ? json['book_subtitle'] as String : null,
    );
  }
}

/// Summary returned after importing books from an Excel (`.xlsx`) workbook.
class BookExcelImportSummary {
  final int created;
  final int updated;
  final int queuedOffline;
  final int failed;
  final List<String> errors;

  const BookExcelImportSummary({
    this.created = 0,
    this.updated = 0,
    this.queuedOffline = 0,
    this.failed = 0,
    this.errors = const [],
  });

  int get totalProcessed => created + updated + queuedOffline;
}

/// Parsed row for importing a catalog entity (`book.author`, `book.publisher`, or `book.genre`)
/// from an Excel (`.xlsx`) workbook.
class CatalogEntityImportRow {
  final String name;
  final int? birthYear;
  final String? website;
  final String? note;
  final String? parentName;

  const CatalogEntityImportRow({
    required this.name,
    this.birthYear,
    this.website,
    this.note,
    this.parentName,
  });
}

/// Summary returned after importing catalog entities (authors, publishers, or genres) from Excel.
class CatalogEntityImportSummary {
  final int created;
  final int updated;
  final int failed;
  final List<String> errors;

  const CatalogEntityImportSummary({
    this.created = 0,
    this.updated = 0,
    this.failed = 0,
    this.errors = const [],
  });

  int get totalProcessed => created + updated;
}
