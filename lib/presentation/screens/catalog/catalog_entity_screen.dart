import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_provider.dart';
import '../../../core/services/book_excel_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/user_error_message.dart';
import '../../../data/models/book_metadata_model.dart';
import '../../../providers/book_draft_provider.dart';
import '../../../providers/connectivity_provider.dart';

enum CatalogEntityType { author, publisher, genre }

/// Unified mobile CRUD screen mirroring Odoo Web Book Fair Catalog sub-views:
/// - `book.author` (লেখকগণ / Authors)
/// - `book.publisher` (প্রকাশকগণ / Publishers)
/// - `book.genre` (ধরন / Genres)
class CatalogEntityScreen extends ConsumerStatefulWidget {
  final CatalogEntityType entityType;

  const CatalogEntityScreen({
    super.key,
    required this.entityType,
  });

  @override
  ConsumerState<CatalogEntityScreen> createState() =>
      _CatalogEntityScreenState();
}

class _CatalogEntityScreenState extends ConsumerState<CatalogEntityScreen> {
  final _searchController = TextEditingController();
  bool _isBusyExcel = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final isOnline = ref.read(isOnlineProvider);
      ref.read(bookDraftProvider.notifier).loadLookups(isOnline: isOnline);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _title(bool isBangla) {
    switch (widget.entityType) {
      case CatalogEntityType.author:
        return isBangla ? 'লেখকগণ' : 'Authors';
      case CatalogEntityType.publisher:
        return isBangla ? 'প্রকাশকগণ' : 'Publishers';
      case CatalogEntityType.genre:
        return isBangla ? 'ধরন' : 'Genres';
    }
  }

  String _singularLabel(bool isBangla) {
    switch (widget.entityType) {
      case CatalogEntityType.author:
        return isBangla ? 'লেখক' : 'Author';
      case CatalogEntityType.publisher:
        return isBangla ? 'প্রকাশক' : 'Publisher';
      case CatalogEntityType.genre:
        return isBangla ? 'ধরন' : 'Genre';
    }
  }

  IconData _entityIcon() {
    switch (widget.entityType) {
      case CatalogEntityType.author:
        return Icons.person_outline_rounded;
      case CatalogEntityType.publisher:
        return Icons.business_outlined;
      case CatalogEntityType.genre:
        return Icons.category_outlined;
    }
  }

  List<BookLookupItem> _itemsFromState(BookDraftState state) {
    switch (widget.entityType) {
      case CatalogEntityType.author:
        return state.authors;
      case CatalogEntityType.publisher:
        return state.publishers;
      case CatalogEntityType.genre:
        return state.genres;
    }
  }

  String _filePrefix() {
    switch (widget.entityType) {
      case CatalogEntityType.author:
        return 'MetaPOS_Authors';
      case CatalogEntityType.publisher:
        return 'MetaPOS_Publishers';
      case CatalogEntityType.genre:
        return 'MetaPOS_Genres';
    }
  }

  Future<void> _exportToExcel(
    List<BookLookupItem> items,
    bool isBangla,
  ) async {
    if (_isBusyExcel) return;
    setState(() => _isBusyExcel = true);
    try {
      final bytes = items.isEmpty
          ? _buildTemplateBytes()
          : switch (widget.entityType) {
              CatalogEntityType.author =>
                BookExcelService.buildAuthorsWorkbookBytes(items),
              CatalogEntityType.publisher =>
                BookExcelService.buildPublishersWorkbookBytes(items),
              CatalogEntityType.genre =>
                BookExcelService.buildGenresWorkbookBytes(items),
            };
      final prefix =
          items.isEmpty ? '${_filePrefix()}_Template' : _filePrefix();
      final savedPath = await BookExcelService.saveWorkbookToDevice(
        bytes,
        prefix: prefix,
      );
      if (!mounted) return;
      final fileName = savedPath.split('/').last;
      final titleLabel = _title(isBangla);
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
                      ? 'এক্সেল সংরক্ষিত: $fileName (${items.length} টি)'
                      : 'Exported $fileName (${items.length} ${titleLabel.toLowerCase()})',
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
                text: 'MetaPOS $titleLabel ($fileName)',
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

  Uint8List _buildTemplateBytes() {
    switch (widget.entityType) {
      case CatalogEntityType.author:
        return BookExcelService.buildAuthorsTemplateWorkbookBytes();
      case CatalogEntityType.publisher:
        return BookExcelService.buildPublishersTemplateWorkbookBytes();
      case CatalogEntityType.genre:
        return BookExcelService.buildGenresTemplateWorkbookBytes();
    }
  }

  Future<void> _downloadTemplate(bool isBangla) async {
    if (_isBusyExcel) return;
    setState(() => _isBusyExcel = true);
    try {
      final bytes = _buildTemplateBytes();
      final savedPath = await BookExcelService.saveWorkbookToDevice(
        bytes,
        prefix: '${_filePrefix()}_Template',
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
    final isOnline = ref.read(isOnlineProvider);
    if (!isOnline) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          content: Text(
            isBangla
                ? 'এক্সেল ইমপোর্ট করতে ইন্টারনেট সংযোগ প্রয়োজন।'
                : 'Internet connection is required to import from Excel.',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
      return;
    }

    setState(() => _isBusyExcel = true);
    try {
      final picked = await BookExcelService.pickExcelFile();
      if (picked == null) {
        if (mounted) setState(() => _isBusyExcel = false);
        return;
      }

      final parseResult = switch (widget.entityType) {
        CatalogEntityType.author =>
          BookExcelService.parseAuthorsWorkbookBytes(picked.bytes),
        CatalogEntityType.publisher =>
          BookExcelService.parsePublishersWorkbookBytes(picked.bytes),
        CatalogEntityType.genre =>
          BookExcelService.parseGenresWorkbookBytes(picked.bytes),
      };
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
                      ? 'নির্বাচিত এক্সেল ফাইলে কোনো বৈধ তথ্য পাওয়া যায়নি।'
                      : 'No valid rows found in the selected Excel file.'),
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

      final titleLabel = _title(isBangla);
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
                    ? 'ফাইল: ${picked.fileName}\nমোট বৈধ $titleLabel: ${parseResult.rows.length} টি'
                    : 'File: ${picked.fileName}\nValid ${titleLabel.toLowerCase()} found: ${parseResult.rows.length}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                isBangla
                    ? 'বিদ্যমান নামের তথ্য আপডেট হবে এবং নতুন তথ্য যোগ হবে।'
                    : 'Matching entries (by Name) will be updated and new entries will be created.',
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

      final notifier = ref.read(bookDraftProvider.notifier);
      final summary = switch (widget.entityType) {
        CatalogEntityType.author =>
          await notifier.importAuthorsFromRows(parseResult.rows),
        CatalogEntityType.publisher =>
          await notifier.importPublishersFromRows(parseResult.rows),
        CatalogEntityType.genre =>
          await notifier.importGenresFromRows(parseResult.rows),
      };

      if (!mounted) return;
      setState(() => _isBusyExcel = false);

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(isBangla ? 'ইমপোর্ট সম্পন্ন' : 'Import Complete'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isBangla
                    ? 'নতুন যোগ হয়েছে: ${summary.created}\nআপডেট হয়েছে: ${summary.updated}\nব্যর্থ: ${summary.failed}'
                    : 'Created: ${summary.created}\nUpdated: ${summary.updated}\nFailed: ${summary.failed}',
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

  Future<void> _openEditor({BookLookupItem? existing}) async {
    final isBangla = ref.read(localeProvider).languageCode == 'bn';
    final isOnline = ref.read(isOnlineProvider);
    if (!isOnline) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          content: Text(
            isBangla
                ? 'এই পরিবর্তন সংরক্ষণ করতে ইন্টারনেট সংযোগ প্রয়োজন।'
                : 'Internet connection is required to save changes.',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
      return;
    }

    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final birthYearCtrl = TextEditingController(
      text: existing?.birthYear != null && existing!.birthYear! > 0
          ? existing.birthYear.toString()
          : '',
    );
    final websiteCtrl = TextEditingController(text: existing?.website ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    int? selectedParentId = existing?.parentId;

    bool isSaving = false;
    String? errorText;

    final allGenres = ref.read(bookDraftProvider).genres;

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
            final singular = _singularLabel(isBangla);
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  top: AppSpacing.md,
                  left: AppSpacing.md,
                  right: AppSpacing.md,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.md,
                ),
                child: SingleChildScrollView(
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
                              existing == null
                                  ? (isBangla
                                      ? 'নতুন $singular যোগ করুন'
                                      : 'Add $singular')
                                  : (isBangla
                                      ? '$singular সম্পাদনা'
                                      : 'Edit $singular'),
                              style: AppTypography.heading2.copyWith(fontSize: 16),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (errorText != null) ...[
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.statusOutOfStockBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            errorText!,
                            style: const TextStyle(
                              color: AppColors.statusOutOfStock,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      TextField(
                        controller: nameCtrl,
                        autofocus: true,
                        decoration: InputDecoration(
                          labelText: isBangla ? 'নাম *' : 'Name *',
                          prefixIcon: Icon(_entityIcon()),
                        ),
                      ),
                      if (widget.entityType == CatalogEntityType.author) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: birthYearCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: isBangla ? 'জন্মসাল' : 'Birth Year',
                            hintText: '1948',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: websiteCtrl,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: isBangla ? 'ওয়েবসাইট' : 'Website',
                            hintText: 'https://...',
                          ),
                        ),
                      ],
                      if (widget.entityType == CatalogEntityType.publisher) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: websiteCtrl,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: isBangla ? 'ওয়েবসাইট' : 'Website',
                            hintText: 'https://...',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: noteCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: isBangla ? 'নোট' : 'Note',
                          ),
                        ),
                      ],
                      if (widget.entityType == CatalogEntityType.genre) ...[
                        const SizedBox(height: AppSpacing.sm),
                        DropdownButtonFormField<int?>(
                          initialValue: selectedParentId,
                          decoration: InputDecoration(
                            labelText: isBangla
                                ? 'মূল ধরন (ঐচ্ছিক)'
                                : 'Parent Genre (optional)',
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(isBangla ? 'কোনোটি নয়' : 'None'),
                            ),
                            ...allGenres
                                .where((g) => g.id != existing?.id)
                                .map(
                                  (g) => DropdownMenuItem<int?>(
                                    value: g.id,
                                    child: Text(g.completeName ?? g.name),
                                  ),
                                ),
                          ],
                          onChanged: (val) =>
                              setSheetState(() => selectedParentId = val),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      SizedBox(
                        height: 46,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.emerald,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: isSaving
                              ? null
                              : () async {
                                  final trimmedName = nameCtrl.text.trim();
                                  if (trimmedName.isEmpty) {
                                    setSheetState(() {
                                      errorText = isBangla
                                          ? 'নাম লিখুন'
                                          : 'Name is required';
                                    });
                                    return;
                                  }

                                  setSheetState(() {
                                    isSaving = true;
                                    errorText = null;
                                  });

                                  try {
                                    final notifier =
                                        ref.read(bookDraftProvider.notifier);
                                    switch (widget.entityType) {
                                      case CatalogEntityType.author:
                                        await notifier.saveAuthor(
                                          id: existing?.id,
                                          name: trimmedName,
                                          birthYear: int.tryParse(
                                            birthYearCtrl.text.trim(),
                                          ),
                                          website: websiteCtrl.text.trim(),
                                        );
                                        break;
                                      case CatalogEntityType.publisher:
                                        await notifier.savePublisher(
                                          id: existing?.id,
                                          name: trimmedName,
                                          website: websiteCtrl.text.trim(),
                                          note: noteCtrl.text.trim(),
                                        );
                                        break;
                                      case CatalogEntityType.genre:
                                        await notifier.saveGenre(
                                          id: existing?.id,
                                          name: trimmedName,
                                          parentId: selectedParentId,
                                        );
                                        break;
                                    }
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  } catch (e) {
                                    setSheetState(() {
                                      isSaving = false;
                                      errorText = UserErrorMessage.format(e);
                                    });
                                  }
                                },
                          child: isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  isBangla ? 'সংরক্ষণ করুন' : 'Save',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    nameCtrl.dispose();
    birthYearCtrl.dispose();
    websiteCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _confirmDelete(BookLookupItem item) async {
    final isBangla = ref.read(localeProvider).languageCode == 'bn';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isBangla ? 'মুছে ফেলবেন?' : 'Delete Record?'),
        content: Text(
          isBangla
              ? '"${item.name}" মুছে ফেলতে চান?'
              : 'Are you sure you want to delete "${item.name}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isBangla ? 'বাতিল' : 'Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.statusOutOfStock,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isBangla ? 'মুছুন' : 'Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      final notifier = ref.read(bookDraftProvider.notifier);
      switch (widget.entityType) {
        case CatalogEntityType.author:
          await notifier.deleteAuthor(item.id);
          break;
        case CatalogEntityType.publisher:
          await notifier.deletePublisher(item.id);
          break;
        case CatalogEntityType.genre:
          await notifier.deleteGenre(item.id);
          break;
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          content: Text(UserErrorMessage.format(e)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBangla = ref.watch(localeProvider).languageCode == 'bn';
    final draftState = ref.watch(bookDraftProvider);
    final isOnline = ref.watch(isOnlineProvider);

    final allItems = _itemsFromState(draftState);
    final query = _searchController.text.trim().toLowerCase();
    final visibleItems = query.isEmpty
        ? allItems
        : allItems
            .where((i) =>
                i.name.toLowerCase().contains(query) ||
                (i.completeName?.toLowerCase().contains(query) ?? false))
            .toList();

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceDark,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          '${_title(isBangla)} (${allItems.length})',
          style: TextStyle(
            fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_box_rounded, color: Colors.white),
            tooltip: isBangla
                ? 'নতুন ${_singularLabel(isBangla)}'
                : 'Add ${_singularLabel(isBangla)}',
            onPressed: () => _openEditor(),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
            tooltip: isBangla ? 'এক্সেল অপশন' : 'Excel Options',
            onSelected: (value) {
              if (value == 'export') {
                _exportToExcel(visibleItems, isBangla);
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
                    Text(
                      isBangla ? 'এক্সেল থেকে ইমপোর্ট' : 'Import from Excel',
                    ),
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
                      onPressed: _isBusyExcel
                          ? null
                          : () => _importFromExcel(isBangla),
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
                          : () => _exportToExcel(visibleItems, isBangla),
                    ),
                  ),
                ],
              ),
            ),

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
                      ? '${_title(isBangla)} খুঁজুন…'
                      : 'Search ${_title(isBangla).toLowerCase()}…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 10,
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.emerald,
                onRefresh: () => ref
                    .read(bookDraftProvider.notifier)
                    .loadLookups(isOnline: isOnline),
                child: draftState.isLoadingLookups && allItems.isEmpty
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.emerald,
                        ),
                      )
                    : visibleItems.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Icon(
                                _entityIcon(),
                                size: 48,
                                color: AppColors.textMuted,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Center(
                                child: Text(
                                  isBangla
                                      ? 'কোনো তথ্য পাওয়া যায়নি'
                                      : 'No entries found',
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
                                    isBangla
                                        ? 'নতুন ${_singularLabel(isBangla)} যোগ করুন'
                                        : 'Add ${_singularLabel(isBangla)}',
                                  ),
                                  onPressed: () => _openEditor(),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            itemCount: visibleItems.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: AppSpacing.sm),
                            itemBuilder: (_, idx) {
                              final item = visibleItems[idx];
                              final subtitleParts = <String>[];
                              if (item.birthYear != null &&
                                  item.birthYear! > 0) {
                                subtitleParts.add(
                                  isBangla
                                      ? 'জন্ম: ${item.birthYear}'
                                      : 'Born: ${item.birthYear}',
                                );
                              }
                              if (item.parentName != null &&
                                  item.parentName!.isNotEmpty) {
                                subtitleParts.add(item.parentName!);
                              }
                              if (item.website != null &&
                                  item.website!.isNotEmpty) {
                                subtitleParts.add(item.website!);
                              }

                              return Card(
                                margin: EdgeInsets.zero,
                                elevation: 0.5,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusMd,
                                  ),
                                  side: const BorderSide(color: AppColors.border),
                                ),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: AppColors.mint,
                                    foregroundColor: AppColors.emeraldDark,
                                    child: Icon(_entityIcon(), size: 20),
                                  ),
                                  title: Text(
                                    item.completeName ?? item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.bodyMedium.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Row(
                                    children: [
                                      Container(
                                        margin: const EdgeInsets.only(top: 4),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.canvas,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: AppColors.border,
                                          ),
                                        ),
                                        child: Text(
                                          isBangla
                                              ? '${item.bookCount} টি বই'
                                              : '${item.bookCount} books',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                      if (subtitleParts.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Padding(
                                            padding:
                                                const EdgeInsets.only(top: 4),
                                            child: Text(
                                              subtitleParts.join(' • '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textMuted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 19,
                                          color: AppColors.emeraldDark,
                                        ),
                                        onPressed: () =>
                                            _openEditor(existing: item),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: AppColors.textSecondary,
                                        ),
                                        onPressed: () => _confirmDelete(item),
                                      ),
                                    ],
                                  ),
                                  onTap: () => _openEditor(existing: item),
                                ),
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
}
