import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xml/xml.dart';

import '../../data/models/book_metadata_model.dart';
import '../../data/models/product_model.dart';

/// Parsed result returned by [BookExcelService.parseWorkbookBytes].
class BookExcelParseResult {
  final List<CreateBookRequest> rows;
  final List<String> warnings;

  const BookExcelParseResult({
    this.rows = const [],
    this.warnings = const [],
  });
}

/// Parsed result returned by entity `.xlsx` parsers
/// (`parseAuthorsWorkbookBytes`, `parsePublishersWorkbookBytes`, `parseGenresWorkbookBytes`).
class CatalogEntityExcelParseResult {
  final List<CatalogEntityImportRow> rows;
  final List<String> warnings;

  const CatalogEntityExcelParseResult({
    this.rows = const [],
    this.warnings = const [],
  });
}

/// Pure-Dart OOXML (`.xlsx`) import & export service for MetaPOS books.
///
/// Generates standard `.xlsx` workbooks compatible with Microsoft Excel,
/// Google Sheets, LibreOffice Calc, and Odoo Excel imports — with full UTF-8
/// Bangla script support and zero native dependency bloat.
class BookExcelService {
  static const List<String> exportHeaders = [
    'Title',
    'ISBN',
    'Barcode',
    'Price (BDT)',
    'Stock Qty',
    'Authors',
    'Publisher',
    'Genre',
    'Format',
    'Edition',
    'Year',
    'SKU',
  ];

  static const List<String> authorHeaders = [
    'Name',
    'Birth Year',
    'Website',
    'Books Count',
  ];

  static const List<String> publisherHeaders = [
    'Name',
    'Website',
    'Note',
    'Books Count',
  ];

  static const List<String> genreHeaders = [
    'Name',
    'Parent Genre',
    'Full Name',
    'Books Count',
  ];

  /// Encodes [books] into a standards-compliant `.xlsx` workbook byte array.
  static Uint8List buildBooksWorkbookBytes(List<ProductModel> books) {
    final sheetRows = <List<Object?>>[
      exportHeaders,
      for (final b in books)
        [
          b.name,
          b.isbn ?? '',
          b.barcode ?? '',
          b.listPrice,
          b.bookQtyOnHand,
          b.bookAuthorsDisplay ?? '',
          b.bookPublisherName ?? '',
          b.bookGenreName ?? '',
          b.bookFormat ?? '',
          b.bookEdition ?? '',
          b.bookPublicationYear,
          b.defaultCode ?? '',
        ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Books');
  }

  /// Generates an empty `.xlsx` template with headers and one sample row.
  static Uint8List buildTemplateWorkbookBytes() {
    final sheetRows = <List<Object?>>[
      exportHeaders,
      [
        'পদ্মা নদীর মাঝি',
        '9789840000001',
        '9789840000001',
        250.0,
        10,
        'মানিক বন্দ্যোপাধ্যায়',
        'প্রথমা প্রকাশন',
        'উপন্যাস',
        'paperback',
        '১ম',
        2026,
        'BK-001',
      ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Books');
  }

  // ─── Authors, Publishers, and Genres `.xlsx` Export & Templates ─────────────

  /// Encodes [authors] (`book.author`) into an `.xlsx` workbook byte array.
  static Uint8List buildAuthorsWorkbookBytes(List<BookLookupItem> authors) {
    final sheetRows = <List<Object?>>[
      authorHeaders,
      for (final a in authors)
        [
          a.name,
          a.birthYear,
          a.website ?? '',
          a.bookCount,
        ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Authors');
  }

  /// Generates a sample `.xlsx` template for importing authors.
  static Uint8List buildAuthorsTemplateWorkbookBytes() {
    final sheetRows = <List<Object?>>[
      authorHeaders,
      [
        'হুমায়ূন আহমেদ',
        1948,
        'https://example.com',
        0,
      ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Authors');
  }

  /// Encodes [publishers] (`book.publisher`) into an `.xlsx` workbook byte array.
  static Uint8List buildPublishersWorkbookBytes(
    List<BookLookupItem> publishers,
  ) {
    final sheetRows = <List<Object?>>[
      publisherHeaders,
      for (final pub in publishers)
        [
          pub.name,
          pub.website ?? '',
          pub.note ?? '',
          pub.bookCount,
        ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Publishers');
  }

  /// Generates a sample `.xlsx` template for importing publishers.
  static Uint8List buildPublishersTemplateWorkbookBytes() {
    final sheetRows = <List<Object?>>[
      publisherHeaders,
      [
        'প্রথমা প্রকাশন',
        'https://prothoma.com',
        'ঢাকা',
        0,
      ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Publishers');
  }

  /// Encodes [genres] (`book.genre`) into an `.xlsx` workbook byte array.
  static Uint8List buildGenresWorkbookBytes(List<BookLookupItem> genres) {
    final sheetRows = <List<Object?>>[
      genreHeaders,
      for (final g in genres)
        [
          g.name,
          g.parentName ?? '',
          g.completeName ?? g.name,
          g.bookCount,
        ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Genres');
  }

  /// Generates a sample `.xlsx` template for importing genres.
  static Uint8List buildGenresTemplateWorkbookBytes() {
    final sheetRows = <List<Object?>>[
      genreHeaders,
      [
        'ঐতিহাসিক উপন্যাস',
        'উপন্যাস',
        'উপন্যাস / ঐতিহাসিক উপন্যাস',
        0,
      ],
    ];
    return _encodeRowsToXlsx(sheetRows, sheetName: 'Genres');
  }

  /// Saves exported `.xlsx` bytes to the device Downloads folder (with fallback to app docs)
  /// and returns the saved absolute file path.
  static Future<String> saveWorkbookToDevice(
    Uint8List bytes, {
    String prefix = 'MetaPOS_Books',
  }) async {
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final fileName = '${prefix}_$stamp.xlsx';

    Directory? targetDir;
    if (Platform.isAndroid) {
      final downloadsDir = Directory('/storage/emulated/0/Download');
      if (await downloadsDir.exists()) {
        targetDir = downloadsDir;
      }
    }
    targetDir ??= await getApplicationDocumentsDirectory();

    var file = File(p.join(targetDir.path, fileName));
    try {
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      final fallbackDir = await getTemporaryDirectory();
      file = File(p.join(fallbackDir.path, fileName));
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    }
  }

  /// Opens the native OS Share sheet for an exported `.xlsx` file.
  static Future<void> shareWorkbookFile(String filePath, {String? text}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(filePath)],
        text: text ?? 'MetaPOS Book List (.xlsx)',
      ),
    );
  }

  /// Prompts the user to pick an `.xlsx` file from device storage and returns its bytes.
  static Future<({String fileName, Uint8List bytes})?> pickExcelFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx'],
    );
    if (files.isEmpty) return null;

    final picked = files.first;
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) return null;
    return (fileName: picked.name, bytes: bytes);
  }

  /// Parses an `.xlsx` workbook byte array into validated [CreateBookRequest] rows.
  static BookExcelParseResult parseWorkbookBytes(Uint8List bytes) {
    final sheetRead = _readSheetRows(bytes);
    if (sheetRead.error != null) {
      return BookExcelParseResult(warnings: [sheetRead.error!]);
    }
    final rawRows = sheetRead.rows;

    // Map headers (supports both English & Bangla aliases)
    final headerMap = _buildHeaderMap(rawRows.first);

    final titleCol = _findCol(headerMap, ['title', 'name', 'book title', 'book name', 'বইয়ের নাম', 'নাম']);
    final priceCol = _findCol(headerMap, ['price (bdt)', 'price', 'list_price', 'sales price', 'মূল্য', 'দাম']);
    final stockCol = _findCol(headerMap, ['stock qty', 'stock', 'qty', 'quantity', 'on hand', 'book_qty_on_hand', 'মজুদ', 'মজুদ সংখ্যা']);
    final isbnCol = _findCol(headerMap, ['isbn', 'isbn13', 'isbn-13']);
    final barcodeCol = _findCol(headerMap, ['barcode', 'বারকোড']);
    final authorCol = _findCol(headerMap, ['authors', 'author', 'লেখক']);
    final publisherCol = _findCol(headerMap, ['publisher', 'প্রকাশক']);
    final genreCol = _findCol(headerMap, ['genre', 'ধরন', 'জনরা']);
    final formatCol = _findCol(headerMap, ['format', 'book_format', 'ফরম্যাট']);
    final editionCol = _findCol(headerMap, ['edition', 'book_edition', 'সংস্করণ']);
    final yearCol = _findCol(headerMap, ['year', 'publication year', 'book_publication_year', 'প্রকাশকাল']);
    final skuCol = _findCol(headerMap, ['sku', 'internal reference', 'default_code', 'কোড']);

    if (titleCol == null || priceCol == null) {
      return const BookExcelParseResult(
        warnings: [
          'Required columns "Title" and "Price (BDT)" were not found in the header row.',
        ],
      );
    }

    final parsed = <CreateBookRequest>[];
    final warnings = <String>[];

    for (var r = 1; r < rawRows.length; r++) {
      final row = rawRows[r];
      final title = _cellAt(row, titleCol);
      if (title == null) {
        warnings.add('Row ${r + 1}: skipped (missing Title).');
        continue;
      }

      final priceRaw = _cellAt(row, priceCol)?.replaceAll(RegExp(r'[^0-9.]'), '');
      final price = double.tryParse(priceRaw ?? '');
      if (price == null || price <= 0) {
        warnings.add('Row ${r + 1} ($title): skipped (invalid Price).');
        continue;
      }

      final stockRaw = _cellAt(row, stockCol);
      final stockNum = double.tryParse(stockRaw ?? '');
      final stock = stockNum != null && stockNum >= 0 ? stockNum.round() : 1;

      final isbn = _cleanCodeValue(_cellAt(row, isbnCol));
      final barcode = _cleanCodeValue(_cellAt(row, barcodeCol));
      final yearNum = double.tryParse(_cellAt(row, yearCol) ?? '');

      parsed.add(
        CreateBookRequest(
          name: title,
          listPrice: price,
          bookQtyOnHand: stock,
          isbn: isbn,
          barcode: barcode,
          defaultCode: _cellAt(row, skuCol),
          newAuthorName: _cellAt(row, authorCol),
          newPublisherName: _cellAt(row, publisherCol),
          newGenreName: _cellAt(row, genreCol),
          bookFormat: _normalizeFormat(_cellAt(row, formatCol)),
          bookEdition: _cellAt(row, editionCol),
          bookPublicationYear:
              yearNum != null && yearNum > 0 ? yearNum.round() : null,
        ),
      );
    }

    return BookExcelParseResult(rows: parsed, warnings: warnings);
  }

  /// Parses an `.xlsx` workbook byte array into validated author import rows.
  static CatalogEntityExcelParseResult parseAuthorsWorkbookBytes(
    Uint8List bytes,
  ) {
    final sheetRead = _readSheetRows(bytes);
    if (sheetRead.error != null) {
      return CatalogEntityExcelParseResult(warnings: [sheetRead.error!]);
    }
    final rawRows = sheetRead.rows;
    final headerMap = _buildHeaderMap(rawRows.first);

    final nameCol = _findCol(headerMap, [
      'name',
      'author',
      'author name',
      'লেখক',
      'লেখকের নাম',
      'নাম',
    ]);
    final birthYearCol = _findCol(headerMap, [
      'birth year',
      'birth_year',
      'born',
      'জন্মসাল',
      'জন্ম',
    ]);
    final websiteCol = _findCol(headerMap, ['website', 'url', 'ওয়েবসাইট']);

    if (nameCol == null) {
      return const CatalogEntityExcelParseResult(
        warnings: ['Required column "Name" was not found in the header row.'],
      );
    }

    final parsed = <CatalogEntityImportRow>[];
    final warnings = <String>[];

    for (var r = 1; r < rawRows.length; r++) {
      final row = rawRows[r];
      final name = _cellAt(row, nameCol);
      if (name == null) {
        warnings.add('Row ${r + 1}: skipped (missing Name).');
        continue;
      }
      final birthYearRaw = _cellAt(row, birthYearCol);
      final birthYearNum = double.tryParse(birthYearRaw ?? '');
      parsed.add(
        CatalogEntityImportRow(
          name: name,
          birthYear: birthYearNum != null && birthYearNum > 0
              ? birthYearNum.round()
              : null,
          website: _cellAt(row, websiteCol),
        ),
      );
    }

    return CatalogEntityExcelParseResult(rows: parsed, warnings: warnings);
  }

  /// Parses an `.xlsx` workbook byte array into validated publisher import rows.
  static CatalogEntityExcelParseResult parsePublishersWorkbookBytes(
    Uint8List bytes,
  ) {
    final sheetRead = _readSheetRows(bytes);
    if (sheetRead.error != null) {
      return CatalogEntityExcelParseResult(warnings: [sheetRead.error!]);
    }
    final rawRows = sheetRead.rows;
    final headerMap = _buildHeaderMap(rawRows.first);

    final nameCol = _findCol(headerMap, [
      'name',
      'publisher',
      'publisher name',
      'প্রকাশক',
      'প্রকাশকের নাম',
      'নাম',
    ]);
    final websiteCol = _findCol(headerMap, ['website', 'url', 'ওয়েবসাইট']);
    final noteCol = _findCol(headerMap, [
      'note',
      'notes',
      'description',
      'নোট',
      'মন্তব্য',
    ]);

    if (nameCol == null) {
      return const CatalogEntityExcelParseResult(
        warnings: ['Required column "Name" was not found in the header row.'],
      );
    }

    final parsed = <CatalogEntityImportRow>[];
    final warnings = <String>[];

    for (var r = 1; r < rawRows.length; r++) {
      final row = rawRows[r];
      final name = _cellAt(row, nameCol);
      if (name == null) {
        warnings.add('Row ${r + 1}: skipped (missing Name).');
        continue;
      }
      parsed.add(
        CatalogEntityImportRow(
          name: name,
          website: _cellAt(row, websiteCol),
          note: _cellAt(row, noteCol),
        ),
      );
    }

    return CatalogEntityExcelParseResult(rows: parsed, warnings: warnings);
  }

  /// Parses an `.xlsx` workbook byte array into validated genre import rows.
  static CatalogEntityExcelParseResult parseGenresWorkbookBytes(
    Uint8List bytes,
  ) {
    final sheetRead = _readSheetRows(bytes);
    if (sheetRead.error != null) {
      return CatalogEntityExcelParseResult(warnings: [sheetRead.error!]);
    }
    final rawRows = sheetRead.rows;
    final headerMap = _buildHeaderMap(rawRows.first);

    final nameCol = _findCol(headerMap, [
      'name',
      'genre',
      'genre name',
      'ধরন',
      'ধরনের নাম',
      'জনরা',
      'নাম',
    ]);
    final parentCol = _findCol(headerMap, [
      'parent genre',
      'parent',
      'parent_id',
      'parent_name',
      'মূল ধরন',
    ]);

    if (nameCol == null) {
      return const CatalogEntityExcelParseResult(
        warnings: ['Required column "Name" was not found in the header row.'],
      );
    }

    final parsed = <CatalogEntityImportRow>[];
    final warnings = <String>[];

    for (var r = 1; r < rawRows.length; r++) {
      final row = rawRows[r];
      final name = _cellAt(row, nameCol);
      if (name == null) {
        warnings.add('Row ${r + 1}: skipped (missing Name).');
        continue;
      }
      parsed.add(
        CatalogEntityImportRow(
          name: name,
          parentName: _cellAt(row, parentCol),
        ),
      );
    }

    return CatalogEntityExcelParseResult(rows: parsed, warnings: warnings);
  }

  /// Extracts non-empty string rows from the first worksheet of an `.xlsx` archive.
  static ({List<List<String>> rows, String? error}) _readSheetRows(
    Uint8List bytes,
  ) {
    final archive = ZipDecoder().decodeBytes(bytes);

    // 1. Parse optional sharedStrings.xml
    final sharedStrings = <String>[];
    final sstFile = archive.findFile('xl/sharedStrings.xml');
    if (sstFile != null) {
      final sstXml = XmlDocument.parse(
        utf8.decode(sstFile.content as List<int>, allowMalformed: true),
      );
      for (final si in sstXml.findAllElements('si')) {
        final buffer = StringBuffer();
        for (final t in si.findAllElements('t')) {
          buffer.write(t.innerText);
        }
        sharedStrings.add(buffer.toString());
      }
    }

    // 2. Locate first worksheet XML (prefer xl/worksheets/sheet1.xml)
    ArchiveFile? sheetFile = archive.findFile('xl/worksheets/sheet1.xml');
    sheetFile ??= archive.files.cast<ArchiveFile?>().firstWhere(
          (f) =>
              f != null &&
              f.name.startsWith('xl/worksheets/sheet') &&
              f.name.endsWith('.xml'),
          orElse: () => null,
        );

    if (sheetFile == null) {
      return (
        rows: const [],
        error: 'No worksheet found in the selected .xlsx file.',
      );
    }

    final sheetXml = XmlDocument.parse(
      utf8.decode(sheetFile.content as List<int>, allowMalformed: true),
    );

    final rawRows = <List<String>>[];
    for (final rowEl in sheetXml.findAllElements('row')) {
      final cellMap = <int, String>{};
      int maxCol = -1;
      int fallbackCol = 0;

      for (final cEl in rowEl.findElements('c')) {
        final ref = cEl.getAttribute('r');
        final colIdx = ref != null ? _columnIndexFromRef(ref) : fallbackCol;
        fallbackCol = colIdx + 1;
        if (colIdx > maxCol) maxCol = colIdx;

        final cellType = cEl.getAttribute('t');
        String value = '';
        if (cellType == 's') {
          final vText = cEl.getElement('v')?.innerText.trim();
          final idx = int.tryParse(vText ?? '');
          if (idx != null && idx >= 0 && idx < sharedStrings.length) {
            value = sharedStrings[idx];
          }
        } else if (cellType == 'inlineStr') {
          final buffer = StringBuffer();
          for (final t in cEl.findAllElements('t')) {
            buffer.write(t.innerText);
          }
          value = buffer.toString();
        } else {
          value = cEl.getElement('v')?.innerText ?? '';
        }
        cellMap[colIdx] = value.trim();
      }

      if (maxCol < 0) continue;
      final rowValues = List<String>.generate(
        maxCol + 1,
        (idx) => cellMap[idx] ?? '',
      );
      if (rowValues.any((v) => v.isNotEmpty)) {
        rawRows.add(rowValues);
      }
    }

    if (rawRows.length < 2) {
      return (
        rows: const [],
        error: 'The Excel file has no data rows beneath the header.',
      );
    }

    return (rows: rawRows, error: null);
  }

  static Map<String, int> _buildHeaderMap(List<String> headers) {
    final headerMap = <String, int>{};
    for (var col = 0; col < headers.length; col++) {
      final norm = _normalizeHeader(headers[col]);
      if (norm.isNotEmpty) {
        headerMap[norm] = col;
      }
    }
    return headerMap;
  }

  static int? _findCol(Map<String, int> headerMap, List<String> aliases) {
    for (final alias in aliases) {
      final idx = headerMap[_normalizeHeader(alias)];
      if (idx != null) return idx;
    }
    return null;
  }

  static String? _cellAt(List<String> row, int? col) {
    if (col == null || col >= row.length) return null;
    final v = row[col].trim();
    return v.isEmpty ? null : v;
  }

  /// Strips trailing `.0` when Excel stores numeric ISBNs/barcodes as floats.
  static String? _cleanCodeValue(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw.endsWith('.0')) {
      final trimmed = raw.substring(0, raw.length - 2);
      if (RegExp(r'^[0-9]+$').hasMatch(trimmed)) {
        return trimmed;
      }
    }
    return raw;
  }

  static String? _normalizeFormat(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final lower = raw.trim().toLowerCase();
    for (final f in BookFormats.all) {
      if (f.value == lower ||
          f.labelEn.toLowerCase() == lower ||
          f.labelBn == raw.trim()) {
        return f.value;
      }
    }
    return null;
  }

  static String _normalizeHeader(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  static int _columnIndexFromRef(String ref) {
    final letters = RegExp(r'^[A-Za-z]+').stringMatch(ref) ?? 'A';
    int index = 0;
    for (var i = 0; i < letters.length; i++) {
      index = index * 26 + (letters.toUpperCase().codeUnitAt(i) - 64);
    }
    return index - 1;
  }

  static String _columnLetters(int zeroBasedIndex) {
    var n = zeroBasedIndex + 1;
    final buffer = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      buffer.writeCharCode(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return buffer.toString().split('').reversed.join();
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static Uint8List _encodeRowsToXlsx(
    List<List<Object?>> rows, {
    required String sheetName,
  }) {
    final sheetBuf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
      )
      ..writeln('<sheetData>');

    for (var r = 0; r < rows.length; r++) {
      final rowNum = r + 1;
      sheetBuf.writeln('<row r="$rowNum">');
      final row = rows[r];
      for (var c = 0; c < row.length; c++) {
        final val = row[c];
        if (val == null) continue;
        final cellRef = '${_columnLetters(c)}$rowNum';
        final styleAttr = r == 0 ? ' s="1"' : '';
        if (val is num) {
          sheetBuf.writeln('<c r="$cellRef"$styleAttr><v>$val</v></c>');
        } else {
          final text = val.toString();
          if (text.isEmpty) continue;
          sheetBuf.writeln(
            '<c r="$cellRef" t="inlineStr"$styleAttr><is><t xml:space="preserve">${_escapeXml(text)}</t></is></c>',
          );
        }
      }
      sheetBuf.writeln('</row>');
    }

    sheetBuf
      ..writeln('</sheetData>')
      ..writeln('</worksheet>');

    const contentTypes = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>''';

    const rootRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''';

    final workbookXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="${_escapeXml(sheetName)}" sheetId="1" r:id="rId1"/>
  </sheets>
</workbook>''';

    const workbookRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';

    const stylesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="2">
    <font><sz val="11"/><name val="Calibri"/></font>
    <font><b/><sz val="11"/><name val="Calibri"/></font>
  </fonts>
  <fills count="2">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
  </fills>
  <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="2">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>
  </cellXfs>
</styleSheet>''';

    final archive = Archive();
    void addXml(String path, String content) {
      final encoded = utf8.encode(content);
      archive.addFile(ArchiveFile(path, encoded.length, encoded));
    }

    addXml('[Content_Types].xml', contentTypes);
    addXml('_rels/.rels', rootRels);
    addXml('xl/workbook.xml', workbookXml);
    addXml('xl/_rels/workbook.xml.rels', workbookRels);
    addXml('xl/styles.xml', stylesXml);
    addXml('xl/worksheets/sheet1.xml', sheetBuf.toString());

    final zipBytes = ZipEncoder().encode(archive);
    return Uint8List.fromList(zipBytes);
  }
}
