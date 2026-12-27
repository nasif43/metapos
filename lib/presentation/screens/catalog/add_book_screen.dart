import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/localization/locale_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/book_metadata_model.dart';
import '../../../data/models/product_model.dart';
import '../../../providers/book_draft_provider.dart';
import '../../../providers/catalog_provider.dart';
import '../../../providers/connectivity_provider.dart';

/// Mobile-first form screen for adding a new book to Odoo 19 (`product.template`
/// with `is_book = true`, `available_in_pos = true`) with camera ISBN scanning
/// and automatic offline draft queuing when disconnected.
class AddBookScreen extends ConsumerStatefulWidget {
  final String? initialIsbn;
  final String? initialTitle;
  final ProductModel? existingBook;

  const AddBookScreen({
    super.key,
    this.initialIsbn,
    this.initialTitle,
    this.existingBook,
  });

  @override
  ConsumerState<AddBookScreen> createState() => _AddBookScreenState();
}

class _AddBookScreenState extends ConsumerState<AddBookScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  final _priceController = TextEditingController();
  final _stockController = TextEditingController(text: '1');
  late final TextEditingController _isbnController;
  final _barcodeController = TextEditingController();
  final _defaultCodeController = TextEditingController();
  final _editionController = TextEditingController();
  final _pubYearController = TextEditingController();
  final _pagesController = TextEditingController();
  final _languageController = TextEditingController();
  final _subtitleController = TextEditingController();

  final Set<int> _selectedAuthorIds = {};
  String? _offlineNewAuthorName;
  int? _selectedPublisherId;
  String? _offlineNewPublisherName;
  int? _selectedGenreId;
  String? _offlineNewGenreName;
  final Set<int> _selectedCategoryIds = {};
  String? _selectedFormat;

  String? _submitError;

  bool get _isEditMode => widget.existingBook != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingBook;
    _titleController = TextEditingController(
      text: existing?.name ?? widget.initialTitle ?? '',
    );
    _isbnController = TextEditingController(
      text: existing?.isbn ?? widget.initialIsbn ?? '',
    );

    if (existing != null) {
      _priceController.text = existing.listPrice == existing.listPrice.roundToDouble()
          ? existing.listPrice.toStringAsFixed(0)
          : existing.listPrice.toStringAsFixed(2);
      _stockController.text = existing.bookQtyOnHand.toString();
      _barcodeController.text = existing.barcode ?? existing.isbn ?? '';
      _defaultCodeController.text = existing.defaultCode ?? '';
      _editionController.text = existing.bookEdition ?? '';
      if (existing.bookPublicationYear != null &&
          existing.bookPublicationYear! > 0) {
        _pubYearController.text = existing.bookPublicationYear.toString();
      }
      _selectedFormat = existing.bookFormat;
      _selectedPublisherId = existing.publisherId;
      _selectedCategoryIds.addAll(existing.posCategIds);
    } else if (widget.initialIsbn != null &&
        widget.initialIsbn!.trim().isNotEmpty) {
      _barcodeController.text = widget.initialIsbn!.trim();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final isOnline = ref.read(isOnlineProvider);
      ref.read(bookDraftProvider.notifier).loadLookups(isOnline: isOnline);
      ref.read(bookDraftProvider.notifier).refreshPendingDrafts();

      if (existing != null && isOnline) {
        final detail = await ref
            .read(bookDraftProvider.notifier)
            .fetchBookEditDetail(existing.id);
        if (!mounted || detail == null) return;
        setState(() {
          if (detail.authorIds.isNotEmpty) {
            _selectedAuthorIds
              ..clear()
              ..addAll(detail.authorIds);
          }
          if (detail.publisherId != null) {
            _selectedPublisherId = detail.publisherId;
          }
          if (detail.genreId != null) {
            _selectedGenreId = detail.genreId;
          }
          if (detail.posCategIds.isNotEmpty) {
            _selectedCategoryIds
              ..clear()
              ..addAll(detail.posCategIds);
          }
          if (detail.bookPages != null && detail.bookPages! > 0) {
            _pagesController.text = detail.bookPages.toString();
          }
          if (detail.bookLanguage != null && detail.bookLanguage!.isNotEmpty) {
            _languageController.text = detail.bookLanguage!;
          }
          if (detail.bookSubtitle != null && detail.bookSubtitle!.isNotEmpty) {
            _subtitleController.text = detail.bookSubtitle!;
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _priceController.dispose();
    _stockController.dispose();
    _isbnController.dispose();
    _barcodeController.dispose();
    _defaultCodeController.dispose();
    _editionController.dispose();
    _pubYearController.dispose();
    _pagesController.dispose();
    _languageController.dispose();
    _subtitleController.dispose();
    super.dispose();
  }

  /// Checks if the current ISBN/barcode already exists in the local catalog.
  ProductModel? _findDuplicateBook(List<ProductModel> products) {
    final isbn = _isbnController.text.trim().toLowerCase();
    final barcode = _barcodeController.text.trim().toLowerCase();
    if (isbn.isEmpty && barcode.isEmpty) return null;

    for (final p in products) {
      if (widget.existingBook != null && p.id == widget.existingBook!.id) {
        continue;
      }
      final pIsbn = p.isbn?.trim().toLowerCase();
      final pIsbn10 = p.isbn10?.trim().toLowerCase();
      final pBarcode = p.barcode?.trim().toLowerCase();
      if (isbn.isNotEmpty &&
          (pIsbn == isbn || pIsbn10 == isbn || pBarcode == isbn)) {
        return p;
      }
      if (barcode.isNotEmpty &&
          (pBarcode == barcode || pIsbn == barcode || pIsbn10 == barcode)) {
        return p;
      }
    }
    return null;
  }

  Future<void> _scanIsbnWithCamera() async {
    final scanned = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _IsbnCameraScannerSheet(),
    );

    if (scanned != null && scanned.trim().isNotEmpty && mounted) {
      final code = scanned.trim();
      setState(() {
        _isbnController.text = code;
        if (_barcodeController.text.trim().isEmpty) {
          _barcodeController.text = code;
        }
      });
    }
  }

  Future<void> _submit() async {
    setState(() => _submitError = null);

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final isBangla = ref.read(localeProvider).languageCode == 'bn';
    final isOnline = ref.read(isOnlineProvider);

    final price = double.tryParse(_priceController.text.trim()) ?? 0.0;
    final stock = int.tryParse(_stockController.text.trim()) ?? 0;
    final pubYear = int.tryParse(_pubYearController.text.trim());
    final pages = int.tryParse(_pagesController.text.trim());

    final request = CreateBookRequest(
      name: _titleController.text.trim(),
      listPrice: price,
      bookQtyOnHand: stock < 0 ? 0 : stock,
      isbn: _isbnController.text.trim().isEmpty
          ? null
          : _isbnController.text.trim(),
      barcode: _barcodeController.text.trim().isEmpty
          ? null
          : _barcodeController.text.trim(),
      defaultCode: _defaultCodeController.text.trim().isEmpty
          ? null
          : _defaultCodeController.text.trim(),
      authorIds: _selectedAuthorIds.toList(),
      newAuthorName: _offlineNewAuthorName,
      publisherId: _selectedPublisherId,
      newPublisherName: _offlineNewPublisherName,
      genreId: _selectedGenreId,
      newGenreName: _offlineNewGenreName,
      posCategIds: _selectedCategoryIds.toList(),
      bookFormat: _selectedFormat,
      bookEdition: _editionController.text.trim().isEmpty
          ? null
          : _editionController.text.trim(),
      bookPublicationYear: pubYear,
      bookPages: pages,
      bookLanguage: _languageController.text.trim().isEmpty
          ? null
          : _languageController.text.trim(),
      bookSubtitle: _subtitleController.text.trim().isEmpty
          ? null
          : _subtitleController.text.trim(),
    );

    final result = _isEditMode
        ? await ref.read(bookDraftProvider.notifier).updateBook(
              widget.existingBook!.id,
              request,
              isOnline: isOnline,
            )
        : await ref
            .read(bookDraftProvider.notifier)
            .submitBook(request, isOnline: isOnline);

    if (!mounted) return;

    if (!result.isSuccess) {
      setState(() {
        _submitError = result.errorMessage ??
            (isBangla
                ? 'বই সংরক্ষণ করা যায়নি। আবার চেষ্টা করুন।'
                : 'Could not save book. Please try again.');
      });
      return;
    }

    if (result.synced && result.product != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          behavior: SnackBarBehavior.floating,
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
                  _isEditMode
                      ? (isBangla
                          ? '"${result.product!.name}" আপডেট হয়েছে'
                          : '"${result.product!.name}" updated')
                      : (isBangla
                          ? '"${result.product!.name}" ক্যাটালগে যোগ হয়েছে'
                          : '"${result.product!.name}" added to catalog'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      Navigator.of(context).pop(result.product);
      return;
    }

    // Queued offline as draft
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.surfaceDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          side: const BorderSide(color: AppColors.statusLowStock, width: 1.5),
        ),
        content: Row(
          children: [
            const Icon(
              Icons.cloud_upload_rounded,
              color: AppColors.statusLowStock,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isBangla
                    ? 'অফলাইন ড্রাফট সংরক্ষিত — ইন্টারনেট পেলে স্বয়ংক্রিয়ভাবে সিঙ্ক হবে'
                    : 'Saved as offline draft — will auto-sync when online',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 4),
      ),
    );
    Navigator.of(context).pop();
  }

  Future<void> _openLookupPicker({
    required String title,
    required List<BookLookupItem> items,
    required bool multiSelect,
    required Set<int> selectedIds,
    required Future<BookLookupItem?> Function(String name) onCreateOnline,
    required ValueChanged<String> onQueueOfflineName,
    required ValueChanged<Set<int>> onChanged,
  }) async {
    final isBangla = ref.read(localeProvider).languageCode == 'bn';
    final isOnline = ref.read(isOnlineProvider);
    final searchCtrl = TextEditingController();
    final tempSelected = Set<int>.from(selectedIds);
    bool isCreating = false;
    String? createError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusSheet),
        ),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final query = searchCtrl.text.trim().toLowerCase();
            final filtered = query.isEmpty
                ? items
                : items
                    .where((i) => i.name.toLowerCase().contains(query))
                    .toList();

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  top: AppSpacing.md,
                  left: AppSpacing.md,
                  right: AppSpacing.md,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.md,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: AppTypography.heading2.copyWith(fontSize: 16),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    TextField(
                      controller: searchCtrl,
                      onChanged: (_) => setSheetState(() => createError = null),
                      decoration: InputDecoration(
                        hintText: isBangla
                            ? 'খুঁজুন বা নতুন নাম লিখুন…'
                            : 'Search or type a new name…',
                        prefixIcon: const Icon(Icons.search_rounded),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                    if (createError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        createError!,
                        style: AppTypography.caption.copyWith(
                          color: AppColors.statusOutOfStock,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    if (searchCtrl.text.trim().isNotEmpty)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.emeraldDark,
                          side: const BorderSide(color: AppColors.emerald),
                        ),
                        icon: isCreating
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.emerald,
                                ),
                              )
                            : const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          isBangla
                              ? 'নতুন যোগ করুন: "${searchCtrl.text.trim()}"'
                              : 'Create "${searchCtrl.text.trim()}"',
                        ),
                        onPressed: isCreating
                            ? null
                            : () async {
                                final newName = searchCtrl.text.trim();
                                if (!isOnline) {
                                  onQueueOfflineName(newName);
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  return;
                                }
                                setSheetState(() {
                                  isCreating = true;
                                  createError = null;
                                });
                                try {
                                  final created = await onCreateOnline(newName);
                                  if (created != null) {
                                    if (!multiSelect) tempSelected.clear();
                                    tempSelected.add(created.id);
                                    onChanged(tempSelected);
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  }
                                } catch (e) {
                                  setSheetState(() {
                                    isCreating = false;
                                    createError = isBangla
                                        ? 'তৈরি করা যায়নি — অফলাইন নাম হিসেবে যোগ করতে পারেন'
                                        : 'Could not create online — check permissions or network';
                                  });
                                }
                              },
                      ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: filtered.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 20),
                              child: Center(
                                child: Text(
                                  isBangla
                                      ? 'কোনো তালিকা পাওয়া যায়নি'
                                      : 'No matching entries',
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              itemBuilder: (_, idx) {
                                final item = filtered[idx];
                                final isSelected =
                                    tempSelected.contains(item.id);
                                return CheckboxListTile(
                                  dense: true,
                                  activeColor: AppColors.emerald,
                                  value: isSelected,
                                  title: Text(item.name),
                                  onChanged: (checked) {
                                    setSheetState(() {
                                      if (multiSelect) {
                                        if (checked == true) {
                                          tempSelected.add(item.id);
                                        } else {
                                          tempSelected.remove(item.id);
                                        }
                                      } else {
                                        tempSelected.clear();
                                        if (checked == true) {
                                          tempSelected.add(item.id);
                                        }
                                      }
                                    });
                                    if (!multiSelect) {
                                      onChanged(tempSelected);
                                      Navigator.pop(ctx);
                                    }
                                  },
                                );
                              },
                            ),
                    ),
                    if (multiSelect) ...[
                      const SizedBox(height: AppSpacing.sm),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.emerald,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {
                          onChanged(tempSelected);
                          Navigator.pop(ctx);
                        },
                        child: Text(isBangla ? 'সম্পন্ন' : 'Done'),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    searchCtrl.dispose();
  }

  String _resolveAuthorSummary(List<BookLookupItem> authors, bool isBangla) {
    final names = authors
        .where((a) => _selectedAuthorIds.contains(a.id))
        .map((a) => a.name)
        .toList();
    if (_offlineNewAuthorName != null && _offlineNewAuthorName!.isNotEmpty) {
      names.add('${_offlineNewAuthorName!} (${isBangla ? 'নতুন' : 'new'})');
    }
    if (names.isEmpty) {
      return isBangla ? 'লেখক নির্বাচন করুন' : 'Select author(s)';
    }
    return names.join(', ');
  }

  String _resolveSingleSummary(
    List<BookLookupItem> items,
    int? selectedId,
    String? offlineName,
    String placeholder,
    bool isBangla,
  ) {
    if (offlineName != null && offlineName.isNotEmpty) {
      return '$offlineName (${isBangla ? 'নতুন' : 'new'})';
    }
    if (selectedId != null) {
      for (final item in items) {
        if (item.id == selectedId) return item.name;
      }
    }
    return placeholder;
  }

  @override
  Widget build(BuildContext context) {
    final isBangla = ref.watch(localeProvider).languageCode == 'bn';
    final isOnline = ref.watch(isOnlineProvider);
    final draftState = ref.watch(bookDraftProvider);
    final catalogState = ref.watch(catalogProvider);
    final duplicateBook = _findDuplicateBook(catalogState.products);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceDark,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          _isEditMode
              ? (isBangla ? 'বই সম্পাদনা করুন' : 'Edit Book')
              : (isBangla ? 'নতুন বই যোগ করুন' : 'Add New Book'),
          style: TextStyle(
            fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            // Offline mode notice banner
            if (!isOnline)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                color: AppColors.statusLowStockBg,
                child: Row(
                  children: [
                    const Icon(
                      Icons.wifi_off_rounded,
                      size: 18,
                      color: AppColors.statusLowStock,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isBangla
                            ? 'অফলাইন মোড: বইটি ড্রাফট হিসেবে সংরক্ষিত হবে এবং অনলাইনে এলে সিঙ্ক হবে।'
                            : 'Offline mode: Book will be saved to the draft queue and synced automatically when online.',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Pending offline drafts card (if any)
                      if (draftState.pendingDrafts.isNotEmpty) ...[
                        _buildPendingDraftsCard(
                          draftState,
                          isBangla: isBangla,
                          isOnline: isOnline,
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                      // Error banner
                      if (_submitError != null) ...[
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm + 2),
                          decoration: BoxDecoration(
                            color: AppColors.statusOutOfStockBg,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusMd),
                            border: Border.all(
                              color: AppColors.statusOutOfStock,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppColors.statusOutOfStock,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _submitError!,
                                  style: AppTypography.caption.copyWith(
                                    color: AppColors.statusOutOfStock,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                      // Essential Fields Card
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              isBangla ? 'মূল তথ্য' : 'Book Essentials',
                              style: AppTypography.heading2.copyWith(
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),

                            // Book Title
                            TextFormField(
                              controller: _titleController,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText:
                                    isBangla ? 'বইয়ের নাম *' : 'Book Title *',
                                hintText: isBangla
                                    ? 'যেমন: দেয়াল'
                                    : 'e.g. The Great Book',
                                prefixIcon: const Icon(Icons.menu_book_rounded),
                              ),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return isBangla
                                      ? 'বইয়ের নাম লিখুন'
                                      : 'Book title is required';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),

                            // Price & Stock row
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _priceController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    textInputAction: TextInputAction.next,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9.]'),
                                      ),
                                    ],
                                    decoration: InputDecoration(
                                      labelText: isBangla
                                          ? 'মূল্য (৳) *'
                                          : 'Price (BDT) *',
                                      hintText: '250',
                                      prefixIcon: const Icon(
                                        Icons.payments_outlined,
                                      ),
                                    ),
                                    validator: (val) {
                                      final parsed =
                                          double.tryParse((val ?? '').trim());
                                      if (parsed == null || parsed <= 0) {
                                        return isBangla
                                            ? 'সঠিক মূল্য দিন'
                                            : 'Enter valid price';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: TextFormField(
                                    controller: _stockController,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: InputDecoration(
                                      labelText: isBangla
                                          ? 'মজুদ সংখ্যা'
                                          : 'Stock Qty',
                                      hintText: '1',
                                      prefixIcon: const Icon(
                                        Icons.inventory_2_outlined,
                                      ),
                                    ),
                                    validator: (val) {
                                      if (val == null || val.trim().isEmpty) {
                                        return null;
                                      }
                                      final parsed = int.tryParse(val.trim());
                                      if (parsed == null || parsed < 0) {
                                        return isBangla
                                            ? 'সঠিক সংখ্যা দিন'
                                            : 'Invalid qty';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),

                            // ISBN with Camera Scan Button
                            TextFormField(
                              controller: _isbnController,
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: isBangla
                                    ? 'ISBN / বারকোড'
                                    : 'ISBN / Barcode',
                                hintText: isBangla
                                    ? 'স্ক্যান করুন বা লিখুন'
                                    : 'Scan or enter ISBN',
                                prefixIcon: const Icon(Icons.tag_rounded),
                                suffixIcon: IconButton(
                                  icon: const Icon(
                                    Icons.camera_alt_rounded,
                                    color: AppColors.emerald,
                                  ),
                                  tooltip: isBangla
                                      ? 'ক্যামেরা দিয়ে ISBN স্ক্যান'
                                      : 'Scan ISBN with Camera',
                                  onPressed: _scanIsbnWithCamera,
                                ),
                              ),
                            ),

                            // Duplicate ISBN warning
                            if (duplicateBook != null) ...[
                              const SizedBox(height: AppSpacing.sm),
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.sm),
                                decoration: BoxDecoration(
                                  color: AppColors.statusLowStockBg,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusSm,
                                  ),
                                  border: Border.all(
                                    color: AppColors.statusLowStock,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.warning_amber_rounded,
                                      size: 18,
                                      color: AppColors.statusLowStock,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isBangla
                                            ? 'এই ISBN/বারকোড ইতিমধ্যে "${duplicateBook.name}" বইয়ে আছে।'
                                            : 'This ISBN/barcode already exists on "${duplicateBook.name}".',
                                        style: AppTypography.caption.copyWith(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Expandable More Book Details Card
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: ExpansionTile(
                          initiallyExpanded: false,
                          shape: const Border(),
                          collapsedShape: const Border(),
                          title: Text(
                            isBangla
                                ? 'বিস্তারিত তথ্য (লেখক, প্রকাশক, ক্যাটাগরি…)'
                                : 'More Book Details (Author, Publisher, Category…)',
                            style: AppTypography.bodyMedium.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            0,
                            AppSpacing.md,
                            AppSpacing.md,
                          ),
                          children: [
                            // Author Picker
                            _buildPickerTile(
                              label: isBangla ? 'লেখক' : 'Author(s)',
                              value: _resolveAuthorSummary(
                                draftState.authors,
                                isBangla,
                              ),
                              icon: Icons.person_outline_rounded,
                              onTap: () => _openLookupPicker(
                                title: isBangla
                                    ? 'লেখক নির্বাচন করুন'
                                    : 'Select Author(s)',
                                items: draftState.authors,
                                multiSelect: true,
                                selectedIds: _selectedAuthorIds,
                                onCreateOnline: (name) => ref
                                    .read(bookDraftProvider.notifier)
                                    .quickCreateAuthor(name),
                                onQueueOfflineName: (name) => setState(
                                  () => _offlineNewAuthorName = name,
                                ),
                                onChanged: (ids) => setState(() {
                                  _selectedAuthorIds
                                    ..clear()
                                    ..addAll(ids);
                                }),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),

                            // Publisher Picker
                            _buildPickerTile(
                              label: isBangla ? 'প্রকাশক' : 'Publisher',
                              value: _resolveSingleSummary(
                                draftState.publishers,
                                _selectedPublisherId,
                                _offlineNewPublisherName,
                                isBangla
                                    ? 'প্রকাশক নির্বাচন করুন'
                                    : 'Select publisher',
                                isBangla,
                              ),
                              icon: Icons.business_outlined,
                              onTap: () => _openLookupPicker(
                                title: isBangla
                                    ? 'প্রকাশক নির্বাচন করুন'
                                    : 'Select Publisher',
                                items: draftState.publishers,
                                multiSelect: false,
                                selectedIds: _selectedPublisherId != null
                                    ? {_selectedPublisherId!}
                                    : const {},
                                onCreateOnline: (name) => ref
                                    .read(bookDraftProvider.notifier)
                                    .quickCreatePublisher(name),
                                onQueueOfflineName: (name) => setState(() {
                                  _selectedPublisherId = null;
                                  _offlineNewPublisherName = name;
                                }),
                                onChanged: (ids) => setState(() {
                                  _selectedPublisherId =
                                      ids.isEmpty ? null : ids.first;
                                  _offlineNewPublisherName = null;
                                }),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),

                            // Genre Picker
                            _buildPickerTile(
                              label: isBangla ? 'ধরন / জনরা' : 'Genre',
                              value: _resolveSingleSummary(
                                draftState.genres,
                                _selectedGenreId,
                                _offlineNewGenreName,
                                isBangla
                                    ? 'জনরা নির্বাচন করুন'
                                    : 'Select genre',
                                isBangla,
                              ),
                              icon: Icons.category_outlined,
                              onTap: () => _openLookupPicker(
                                title: isBangla
                                    ? 'জনরা নির্বাচন করুন'
                                    : 'Select Genre',
                                items: draftState.genres,
                                multiSelect: false,
                                selectedIds: _selectedGenreId != null
                                    ? {_selectedGenreId!}
                                    : const {},
                                onCreateOnline: (name) => ref
                                    .read(bookDraftProvider.notifier)
                                    .quickCreateGenre(name),
                                onQueueOfflineName: (name) => setState(() {
                                  _selectedGenreId = null;
                                  _offlineNewGenreName = name;
                                }),
                                onChanged: (ids) => setState(() {
                                  _selectedGenreId =
                                      ids.isEmpty ? null : ids.first;
                                  _offlineNewGenreName = null;
                                }),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),

                            // POS Categories
                            if (catalogState.categories.isNotEmpty) ...[
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  isBangla ? 'পিওএস ক্যাটাগরি' : 'POS Categories',
                                  style: AppTypography.caption.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: catalogState.categories.map((cat) {
                                  final selected =
                                      _selectedCategoryIds.contains(cat.id);
                                  return FilterChip(
                                    label: Text(cat.name),
                                    selected: selected,
                                    selectedColor: AppColors.mint,
                                    checkmarkColor: AppColors.emeraldDark,
                                    onSelected: (val) {
                                      setState(() {
                                        if (val) {
                                          _selectedCategoryIds.add(cat.id);
                                        } else {
                                          _selectedCategoryIds.remove(cat.id);
                                        }
                                      });
                                    },
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],

                            // Book Format dropdown
                            DropdownButtonFormField<String>(
                              initialValue: _selectedFormat,
                              decoration: InputDecoration(
                                labelText: isBangla ? 'ফরম্যাট' : 'Format',
                                prefixIcon: const Icon(Icons.book_outlined),
                              ),
                              items: BookFormats.all
                                  .map(
                                    (f) => DropdownMenuItem<String>(
                                      value: f.value,
                                      child: Text(
                                        isBangla ? f.labelBn : f.labelEn,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) =>
                                  setState(() => _selectedFormat = val),
                            ),
                            const SizedBox(height: AppSpacing.md),

                            // Edition & Publication Year
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _editionController,
                                    textInputAction: TextInputAction.next,
                                    decoration: InputDecoration(
                                      labelText:
                                          isBangla ? 'সংস্করণ' : 'Edition',
                                      hintText: isBangla ? '১ম' : '1st',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: TextFormField(
                                    controller: _pubYearController,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: InputDecoration(
                                      labelText:
                                          isBangla ? 'প্রকাশকাল' : 'Year',
                                      hintText: '2026',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),

                            // Pages & Language
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _pagesController,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: InputDecoration(
                                      labelText:
                                          isBangla ? 'পৃষ্ঠা সংখ্যা' : 'Pages',
                                      hintText: '240',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: TextFormField(
                                    controller: _languageController,
                                    textInputAction: TextInputAction.next,
                                    decoration: InputDecoration(
                                      labelText: isBangla ? 'ভাষা' : 'Language',
                                      hintText: isBangla ? 'বাংলা' : 'Bengali',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),

                            // Separate Barcode & Internal Ref
                            TextFormField(
                              controller: _barcodeController,
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: isBangla
                                    ? 'বারকোড (খালি থাকলে ISBN ব্যবহৃত হবে)'
                                    : 'Barcode (defaults to ISBN)',
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextFormField(
                              controller: _defaultCodeController,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: isBangla
                                    ? 'অভ্যন্তরীণ কোড (SKU)'
                                    : 'Internal Reference (SKU)',
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextFormField(
                              controller: _subtitleController,
                              textInputAction: TextInputAction.done,
                              decoration: InputDecoration(
                                labelText: isBangla ? 'উপশিরোনাম' : 'Subtitle',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Sticky Bottom Submit Bar
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.md,
              ),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(
                  top: BorderSide(color: AppColors.border),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.emerald,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                  ),
                  icon: draftState.isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          isOnline
                              ? Icons.save_rounded
                              : Icons.cloud_upload_outlined,
                        ),
                  label: Text(
                    draftState.isSubmitting
                        ? (isBangla ? 'সংরক্ষণ হচ্ছে…' : 'Saving…')
                        : (_isEditMode
                            ? (isBangla
                                ? 'পরিবর্তন সংরক্ষণ করুন'
                                : 'Save Changes')
                            : (isOnline
                                ? (isBangla ? 'বই সংরক্ষণ করুন' : 'Save Book')
                                : (isBangla
                                    ? 'অফলাইন ড্রাফট সংরক্ষণ'
                                    : 'Save Offline Draft'))),
                    style: TextStyle(
                      fontFamily:
                          isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: draftState.isSubmitting ? null : _submit,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPickerTile({
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.canvas,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyMedium.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingDraftsCard(
    BookDraftState draftState, {
    required bool isBangla,
    required bool isOnline,
  }) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.emerald),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.cloud_upload_rounded,
                size: 18,
                color: AppColors.emeraldDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isBangla
                      ? '${draftState.pendingDrafts.length}টি অফলাইন বই সিঙ্কের অপেক্ষায়'
                      : '${draftState.pendingDrafts.length} offline book draft(s) pending sync',
                  style: AppTypography.caption.copyWith(
                    color: AppColors.emeraldDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isOnline)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.emeraldDark,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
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
                        : (isBangla ? 'সিঙ্ক করুন' : 'Sync Now'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          ...draftState.pendingDrafts.take(3).map(
                (draft) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '• ${draft.request.name} (৳${draft.request.listPrice.toStringAsFixed(0)})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => ref
                            .read(bookDraftProvider.notifier)
                            .deleteDraft(draft.uuid),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Lightweight live camera modal for scanning an ISBN/barcode directly into AddBookScreen.
class _IsbnCameraScannerSheet extends ConsumerStatefulWidget {
  const _IsbnCameraScannerSheet();

  @override
  ConsumerState<_IsbnCameraScannerSheet> createState() =>
      _IsbnCameraScannerSheetState();
}

class _IsbnCameraScannerSheetState
    extends ConsumerState<_IsbnCameraScannerSheet> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    torchEnabled: false,
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _handled = true;
        Navigator.of(context).pop(raw);
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBangla = ref.watch(localeProvider).languageCode == 'bn';
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusSheet),
        ),
      ),
      padding: EdgeInsets.only(
        top: AppSpacing.md,
        left: AppSpacing.md,
        right: AppSpacing.md,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.camera_alt_rounded, color: AppColors.emerald),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isBangla ? 'ISBN / বারকোড স্ক্যান করুন' : 'Scan ISBN / Barcode',
                  style: AppTypography.heading2.copyWith(fontSize: 16),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            height: 240,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              border: Border.all(color: AppColors.emerald, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
            ),
          ),
        ],
      ),
    );
  }
}
