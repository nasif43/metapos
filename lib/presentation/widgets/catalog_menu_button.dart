import 'package:flutter/material.dart';

import '../../core/routing/app_router.dart';
import '../../core/theme/app_colors.dart';

/// Odoo Web-aligned **Catalog (`ক্যাটালগ`)** dropdown button containing:
/// 1. বই (Books)
/// 2. লেখকগণ (Authors)
/// 3. মজুদ বই (In-Stock Books)
/// 4. প্রকাশকগণ (Publishers)
/// 5. ধরন (Genres)
class CatalogMenuButton extends StatelessWidget {
  final bool isBangla;
  final bool compactAppBarStyle;

  const CatalogMenuButton({
    super.key,
    required this.isBangla,
    this.compactAppBarStyle = false,
  });

  void _onSelected(BuildContext context, String route) {
    Navigator.pushNamed(context, route);
  }

  List<PopupMenuEntry<String>> _buildItems() {
    return [
      PopupMenuItem<String>(
        value: AppRoutes.bookList,
        child: Row(
          children: [
            const Icon(Icons.menu_book_rounded, size: 18, color: AppColors.emeraldDark),
            const SizedBox(width: 10),
            Text(isBangla ? 'বই' : 'Books'),
          ],
        ),
      ),
      PopupMenuItem<String>(
        value: AppRoutes.authors,
        child: Row(
          children: [
            const Icon(Icons.person_outline_rounded, size: 18, color: AppColors.emeraldDark),
            const SizedBox(width: 10),
            Text(isBangla ? 'লেখকগণ' : 'Authors'),
          ],
        ),
      ),
      PopupMenuItem<String>(
        value: AppRoutes.stockBooks,
        child: Row(
          children: [
            const Icon(Icons.inventory_2_outlined, size: 18, color: AppColors.emeraldDark),
            const SizedBox(width: 10),
            Text(isBangla ? 'মজুদ বই' : 'In-Stock Books'),
          ],
        ),
      ),
      PopupMenuItem<String>(
        value: AppRoutes.publishers,
        child: Row(
          children: [
            const Icon(Icons.business_outlined, size: 18, color: AppColors.emeraldDark),
            const SizedBox(width: 10),
            Text(isBangla ? 'প্রকাশকগণ' : 'Publishers'),
          ],
        ),
      ),
      PopupMenuItem<String>(
        value: AppRoutes.genres,
        child: Row(
          children: [
            const Icon(Icons.category_outlined, size: 18, color: AppColors.emeraldDark),
            const SizedBox(width: 10),
            Text(isBangla ? 'ধরন' : 'Genres'),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: isBangla ? 'ক্যাটালগ' : 'Catalog',
      offset: const Offset(0, 38),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      onSelected: (route) => _onSelected(context, route),
      itemBuilder: (_) => _buildItems(),
      child: compactAppBarStyle
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.menu_book_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    isBangla ? 'ক্যাটালগ' : 'Catalog',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Icon(
                    Icons.arrow_drop_down_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ],
              ),
            )
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.emerald),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.menu_book_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isBangla ? 'ক্যাটালগ' : 'Catalog',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                ],
              ),
            ),
    );
  }
}
