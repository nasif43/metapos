import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_provider.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/services/book_excel_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/user_error_message.dart';
import '../../../data/models/product_model.dart';
import '../../../providers/book_draft_provider.dart';
import '../../../providers/catalog_provider.dart';
import '../../../providers/connectivity_provider.dart';
import '../../widgets/barcode_scanner_sheet.dart';
import '../../widgets/book_cover_image.dart';
import 'add_book_screen.dart';

enum _BookStockFilter { all, inStock, lowStock, outOfStock }

/// Book List & Inventory Management Screen (`/catalog/books`).
///
/// Displays all books in the catalog with search, camera ISBN scan, stock filters,
/// tap-to-edit (`AddBookScreen` in edit mode), and real `.xlsx` Excel Import & Export.
class BookListScreen extends ConsumerStatefulWidget {
  final bool initialStockOnly;

  const BookListScreen({
    super.key,
    this.initialStockOnly = false,
  });

  @override
  ConsumerState<BookListScreen> createState() => _BookListScreenState();
}

class _BookListScreenState extends ConsumerState<BookListScreen> {
  final _searchController = TextEditingController();
  late _BookStockFilter _stockFilter;
  bool _isBusyExcel = false;

  @override
  void initState() {
    super.initState();
    _stockFilter = widget.initialStockOnly
        ? _BookStockFilter.inStock
        : _BookStockFilter.all;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(catalogProvider.notifier).loadCatalog();
      ref.read(bookDraftProvider.notifier).refreshPendingDrafts();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ProductModel> _filterBooks(List<ProductModel> allProducts) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = allProducts.where((p) {
      // Stock filter
      switch (_stockFilter) {
        case _BookStockFilter.all:
          break;
        case _BookStockFilter.inStock:
          if (p.bookQtyOnHand <= 0) return false;
          break;
        case _BookStockFilter.lowStock:
          if (p.bookQtyOnHand <= 0 || p.bookQtyOnHand > 10) return false;
          break;
        case _BookStockFilter.outOfStock:
          if (p.bookQtyOnHand > 0) return false;
          break;
      }

      if (query.isEmpty) return true;
      return p.name.toLowerCase().contains(query) ||
          p.displayName.toLowerCase().contains(query) ||
          (p.bookAuthorsDisplay?.toLowerCase().contains(query) ?? false) ||
          (p.bookPublisherName?.toLowerCase().contains(query) ?? false) ||
          (p.isbn?.toLowerCase().contains(query) ?? false) ||
          (p.isbn10?.toLowerCase().contains(query) ?? false) ||
          (p.barcode?.toLowerCase().contains(query) ?? false) ||
          (p.defaultCode?.toLowerCase().contains(query) ?? false);
    }).toList();

    filtered.sort((a, b) => a.name.compareTo(b.name));
    return filtered;
  }

  Future<void> _openEditBook(ProductModel book) async {
    await Navigator.of(context).push(
      MaterialPageRoute<dynamic>(
        builder: (_) => AddBookScreen(existingBook: book),
      ),
    );
  }

  Future<void> _openScanner() async {
    final products = ref.read(catalogProvider).products;
    await BarcodeScannerSheet.show(
      context: context,
      products: products,
      onProductScanned: (product) {
        _openEditBook(product);
      },
      onOutOfStock: (product) {
        // Out of stock books can still be edited from Book List!
        _openEditBook(product);
      },
      onAddBookWithCode: (code) {
        Navigator.pushNamed(
          context,
          AppRoutes.addBook,
          arguments: {'isbn': code},
        );
      },
    );
  }

  Future<void> _exportToExcel(List<ProductModel> books, bool isBangla) async {
    if (_isBusyExcel) return;
    setState(() => _isBusyExcel = true);
    try {
      final bytes = books.isEmpty
          ? BookExcelService.buildTemplateWorkbookBytes()
          : BookExcelService.buildBooksWorkbookBytes(books);
      final savedPath = await BookExcelService.saveWorkbookToDevice(
        bytes,
        prefix: books.isEmpty ? 'MetaPOS_Books_Template' : 'MetaPOS_Books',
      );
      if (!mounted) return;
      final fileName = savedPath.split('/').last;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            side: const BorderSide(color: AppColors.emerald, width: 1.5),
          ),
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.emerald,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isBangla
                      ? 'এক্সেল সংরক্ষিত: $fileName (${books.length} টি বই)'
                      : 'Exported $fileName (${books.length} books)',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          action: SnackBarAction(
            label: isBangla ? 'শেয়ার' : 'Share',
            textColor: AppColors.mint,
            onPressed: () {
              BookExcelService.shareWorkbookFile(
                savedPath,
                text: isBangla
                    ? 'MetaPOS বইয়ের তালিকা ($fileName)'
                    : 'MetaPOS Book List ($fileName)',
              );
            },
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          content: Text(UserErrorMessage.format(e)),
        ),
      );
    } finally {
      if (mounted) setState(() => _isBusyExcel = false);
    }
  }

  Future<void> _downloadTemplate(bool isBangla) async {
    if (_isBusyExcel) return;
    setState(() => _isBusyExcel = true);
    try {
      final bytes = BookExcelService.buildTemplateWorkbookBytes();
      final savedPath = await BookExcelService.saveWorkbookToDevice(
        bytes,
        prefix: 'MetaPOS_Books_Template',
      );
      if (!mounted) return;
      final fileName = savedPath.split('/').last;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          behavior: SnackBarBehavior.floating,
          content: Text(
            isBangla
                ? 'টেমপ্লেট সংরক্ষিত: $fileName'
                : 'Template saved: $fileName',
            style: const TextStyle(color: Colors.white),
          ),
          action: SnackBarAction(
            label: isBangla ? 'শেয়ার' : 'Share',
            textColor: AppColors.mint,
            onPressed: () => BookExcelService.shareWorkbookFile(savedPath),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(UserErrorMessage.format(e))),
      );
    } finally {
      if (mounted) setState(() => _isBusyExcel = false);
    }
  }

  Future<void> _importFromExcel(bool isBangla) async {
    if (_isBusyExcel) return;
    setState(() => _isBusyExcel = true);

    try {
      final picked = await BookExcelService.pickExcelFile();
      if (picked == null) {
        if (mounted) setState(() => _isBusyExcel = false);
        return;
      }

      final parseResult = BookExcelService.parseWorkbookBytes(picked.bytes);
      if (!mounted) return;

      if (parseResult.rows.isEmpty) {
        setState(() => _isBusyExcel = false);
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              isBangla ? 'ইমপোর্ট করা যায়নি' : 'Nothing to Import',
            ),
            content: Text(
              parseResult.warnings.isNotEmpty
                  ? parseResult.warnings.take(5).join('\n')
                  : (isBangla
                      ? 'নির্বাচিত এক্সেল ফাইলে কোনো বৈধ বইয়ের সারি পাওয়া যায়নি।'
                      : 'No valid book rows found in the selected Excel file.'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(isBangla ? 'ঠিক আছে' : 'OK'),
              ),
            ],
          ),
        );
        return;
      }

      final isOnline = ref.read(isOnlineProvider);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            isBangla ? 'এক্সেল ইমপোর্ট নিশ্চিত করুন' : 'Confirm Excel Import',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isBangla
                    ? 'ফাইল: ${picked.fileName}\nমোট বৈধ বই: ${parseResult.rows.length} টি'
                    : 'File: ${picked.fileName}\nValid books found: ${parseResult.rows.length}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                isOnline
                    ? (isBangla
                        ? 'বিদ্যমান ISBN/নামের বই আপডেট হবে এবং নতুন বই ওডু ডাটাবেসে যোগ হবে।'
                        : 'Matching books (by ISBN/Title) will be updated and new books will be created in Odoo.')
                    : (isBangla
                        ? 'অফলাইন মোড: বইগুলো অফলাইন ড্রাফট হিসেবে সংরক্ষিত হবে এবং অনলাইনে এলে সিঙ্ক হবে।'
                        : 'Offline mode: books will be queued as offline drafts and synced when online.'),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              if (parseResult.warnings.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  isBangla
                      ? 'সতর্কতা (${parseResult.warnings.length} সারি বাদ পড়েছে):'
                      : 'Warnings (${parseResult.warnings.length} skipped):',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.statusLowStock,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  parseResult.warnings.take(3).join('\n'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(isBangla ? 'বাতিল' : 'Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.emerald,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isBangla ? 'ইমপোর্ট করুন' : 'Import'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) {
        if (mounted) setState(() => _isBusyExcel = false);
        return;
      }

      final summary = await ref
          .read(bookDraftProvider.notifier)
          .importBooksFromRequests(parseResult.rows, isOnline: isOnline);

      if (!mounted) return;
      setState(() => _isBusyExcel = false);

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            isBangla ? 'ইমপোর্ট সম্পন্ন' : 'Import Complete',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isBangla
                    ? 'নতুন যোগ হয়েছে: ${summary.created}\nআপডেট হয়েছে: ${summary.updated}\nঅফলাইন ড্রাফট: ${summary.queuedOffline}\nব্যর্থ: ${summary.failed}'
                    : 'Created: ${summary.created}\nUpdated: ${summary.updated}\nQueued Offline: ${summary.queuedOffline}\nFailed: ${summary.failed}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (summary.errors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  summary.errors.take(4).join('\n'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.statusOutOfStock,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.emerald,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx),
              child: Text(isBangla ? 'সম্পন্ন' : 'Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isBusyExcel = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surfaceDark,
            content: Text(UserErrorMessage.format(e)),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBangla = ref.watch(localeProvider).languageCode == 'bn';
    final catalogState = ref.watch(catalogProvider);
    final draftState = ref.watch(bookDraftProvider);
    final isOnline = ref.watch(isOnlineProvider);

    final allBooks = catalogState.products;
    final visibleBooks = _filterBooks(allBooks);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceDark,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          widget.initialStockOnly
              ? (isBangla
                  ? 'মজুদ বই (${visibleBooks.length})'
                  : 'In-Stock Books (${visibleBooks.length})')
              : (isBangla
                  ? 'বই (${allBooks.length})'
                  : 'Books (${allBooks.length})'),
          style: TextStyle(
            fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_box_rounded, color: Colors.white),
            tooltip: isBangla ? 'নতুন বই যোগ করুন' : 'Add New Book',
            onPressed: () => Navigator.pushNamed(context, AppRoutes.addBook),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
            tooltip: isBangla ? 'এক্সেল অপশন' : 'Excel Options',
            onSelected: (value) {
              if (value == 'export') {
                _exportToExcel(visibleBooks, isBangla);
              } else if (value == 'import') {
                _importFromExcel(isBangla);
              } else if (value == 'template') {
                _downloadTemplate(isBangla);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'import',
                child: Row(
                  children: [
                    const Icon(Icons.file_upload_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(isBangla ? 'এক্সেল থেকে ইমপোর্ট' : 'Import from Excel'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'export',
                child: Row(
                  children: [
                    const Icon(Icons.file_download_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(isBangla ? 'এক্সেলে এক্সপোর্ট' : 'Export to Excel'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'template',
                child: Row(
                  children: [
                    const Icon(Icons.description_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      isBangla
                          ? 'স্যাম্পল এক্সেল টেমপ্লেট'
                          : 'Download Excel Template',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            // Excel Import / Export Quick Action Bar
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.emeraldDark,
                        side: const BorderSide(color: AppColors.emerald),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                      ),
                      icon: _isBusyExcel
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.emerald,
                              ),
                            )
                          : const Icon(Icons.file_upload_outlined, size: 18),
                      label: Text(
                        isBangla ? 'এক্সেল ইমপোর্ট' : 'Import Excel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed:
                          _isBusyExcel ? null : () => _importFromExcel(isBangla),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.emerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.file_download_outlined, size: 18),
                      label: Text(
                        isBangla ? 'এক্সেল এক্সপোর্ট' : 'Export Excel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _isBusyExcel
                          ? null
                          : () => _exportToExcel(visibleBooks, isBangla),
                    ),
                  ),
                ],
              ),
            ),

            // Pending Offline Drafts Banner
            if (draftState.pendingCount > 0)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs + 2,
                ),
                decoration: const BoxDecoration(
                  color: AppColors.statusLowStockBg,
                  border: Border(
                    bottom: BorderSide(color: AppColors.statusLowStock),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.cloud_upload_rounded,
                      color: AppColors.statusLowStock,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isBangla
                            ? '${draftState.pendingCount}টি নতুন বই অফলাইনে সংরক্ষিত'
                            : '${draftState.pendingCount} new book(s) queued offline',
                        style: AppTypography.captionBengali.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (isOnline)
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.emeraldDark,
                          minimumSize: const Size(0, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: draftState.isSyncingDrafts
                            ? null
                            : () => ref
                                .read(bookDraftProvider.notifier)
                                .syncPendingBookDrafts(),
                        child: Text(
                          draftState.isSyncingDrafts
                              ? (isBangla ? 'সিঙ্ক হচ্ছে…' : 'Syncing…')
                              : (isBangla ? 'সিঙ্ক' : 'Sync'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),

            // Search Bar with Camera ISBN Scan
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: isBangla
                      ? 'নাম, লেখক, প্রকাশক বা ISBN খুঁজুন…'
                      : 'Search title, author, publisher, ISBN…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 10,
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_searchController.text.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                        ),
                      IconButton(
                        icon: const Icon(Icons.camera_alt_rounded),
                        tooltip: isBangla
                            ? 'ক্যামেরা দিয়ে ISBN স্ক্যান'
                            : 'Scan ISBN with Camera',
                        onPressed: _openScanner,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Stock Filter Chips
            Container(
              height: 44,
              color: AppColors.surface,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                children: [
                  _buildFilterChip(
                    label: isBangla ? 'সব' : 'All',
                    filter: _BookStockFilter.all,
                  ),
                  const SizedBox(width: 6),
                  _buildFilterChip(
                    label: isBangla ? 'মজুদ আছে' : 'In Stock',
                    filter: _BookStockFilter.inStock,
                  ),
                  const SizedBox(width: 6),
                  _buildFilterChip(
                    label: isBangla ? 'কম মজুদ' : 'Low Stock',
                    filter: _BookStockFilter.lowStock,
                  ),
                  const SizedBox(width: 6),
                  _buildFilterChip(
                    label: isBangla ? 'স্টক শেষ' : 'Out of Stock',
                    filter: _BookStockFilter.outOfStock,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Book List
            Expanded(
              child: RefreshIndicator(
                color: AppColors.emerald,
                onRefresh: () async {
                  await ref
                      .read(catalogProvider.notifier)
                      .loadCatalog(forceRefresh: true);
                  await ref
                      .read(bookDraftProvider.notifier)
                      .syncPendingBookDrafts();
                },
                child: visibleBooks.isEmpty
                    ? ListView(
                        children: [
                          const SizedBox(height: 80),
                          const Icon(
                            Icons.menu_book_outlined,
                            size: 48,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Center(
                            child: Text(
                              isBangla
                                  ? 'কোনো বই পাওয়া যায়নি'
                                  : 'No books found',
                              style: AppTypography.heading2,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Center(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.emerald,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: Text(
                                isBangla ? 'নতুন বই যোগ করুন' : 'Add New Book',
                              ),
                              onPressed: () => Navigator.pushNamed(
                                context,
                                AppRoutes.addBook,
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        itemCount: visibleBooks.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) {
                          final book = visibleBooks[index];
                          return _BookListCard(
                            book: book,
                            isBangla: isBangla,
                            onEdit: () => _openEditBook(book),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required _BookStockFilter filter,
  }) {
    final selected = _stockFilter == filter;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      selected: selected,
      selectedColor: AppColors.mint,
      backgroundColor: AppColors.canvas,
      side: BorderSide(
        color: selected ? AppColors.emerald : AppColors.border,
      ),
      onSelected: (_) => setState(() => _stockFilter = filter),
    );
  }
}

class _BookListCard extends StatelessWidget {
  final ProductModel book;
  final bool isBangla;
  final VoidCallback onEdit;

  const _BookListCard({
    required this.book,
    required this.isBangla,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final stock = book.bookQtyOnHand;
    final isOut = stock <= 0;
    final isLow = stock > 0 && stock <= 10;
    final stockColor = isOut
        ? AppColors.statusOutOfStock
        : (isLow ? AppColors.statusLowStock : AppColors.statusInStock);
    final stockBg = isOut
        ? AppColors.statusOutOfStockBg
        : (isLow ? AppColors.statusLowStockBg : AppColors.statusInStockBg);

    final metaParts = <String>[];
    if (book.bookAuthorsDisplay != null &&
        book.bookAuthorsDisplay!.trim().isNotEmpty) {
      metaParts.add(book.bookAuthorsDisplay!.trim());
    }
    if (book.bookPublisherName != null &&
        book.bookPublisherName!.trim().isNotEmpty) {
      metaParts.add(book.bookPublisherName!.trim());
    }

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm + 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                child: SizedBox(
                  width: 48,
                  height: 64,
                  child: BookCoverImage(
                    imageBase64: book.image128,
                    width: 48,
                    height: 64,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        metaParts.join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    if (book.isbn != null && book.isbn!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'ISBN: ${book.isbn}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          CurrencyFormatter.formatBDT(book.listPrice),
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.emeraldDark,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: stockBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            isOut
                                ? (isBangla ? 'স্টক শেষ' : 'Out of stock')
                                : (isBangla ? 'মজুদ: $stock' : 'Stock: $stock'),
                            style: TextStyle(
                              color: stockColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.edit_outlined,
                  color: AppColors.emeraldDark,
                  size: 20,
                ),
                tooltip: isBangla ? 'সম্পাদনা' : 'Edit',
                onPressed: onEdit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
