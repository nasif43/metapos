import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_provider.dart';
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
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.all(AppSpacing.md),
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
