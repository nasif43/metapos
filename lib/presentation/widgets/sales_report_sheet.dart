import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/services/receipt_pdf_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/user_error_message.dart';
import '../../data/models/dashboard_model.dart';
import '../../providers/dashboard_provider.dart';

/// Modal bottom sheet for viewing, copying, sharing, downloading PDF, and
/// printing POS Sales Reports aligned with Odoo 19 Desktop.
class SalesReportSheet extends ConsumerStatefulWidget {
  final bool isBangla;
  final DashboardModel data;
  final String? dateFrom;
  final String? dateTo;
  final String? counterLabel;
  final List<SoldBookItem>? soldBooks;

  const SalesReportSheet({
    super.key,
    required this.isBangla,
    required this.data,
    this.dateFrom,
    this.dateTo,
    this.counterLabel,
    this.soldBooks,
  });

  static Future<void> show(
    BuildContext context, {
    required bool isBangla,
    required DashboardModel data,
    String? dateFrom,
    String? dateTo,
    String? counterLabel,
    List<SoldBookItem>? soldBooks,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SalesReportSheet(
        isBangla: isBangla,
        data: data,
        dateFrom: dateFrom,
        dateTo: dateTo,
        counterLabel: counterLabel,
        soldBooks: soldBooks,
      ),
    );
  }

  @override
  ConsumerState<SalesReportSheet> createState() => _SalesReportSheetState();
}

class _SalesReportSheetState extends ConsumerState<SalesReportSheet> {
  String? _busyAction;

  @override
  void initState() {
    super.initState();
    if (widget.soldBooks == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(dashboardProvider.notifier).loadSoldBooks();
        }
      });
    }
  }

  List<SoldBookItem> _resolveSoldBooks(DashboardState dashboardState) {
    if (widget.soldBooks != null) {
      return widget.soldBooks!;
    }
    final sortedConfigs = List<int>.from(dashboardState.selectedConfigIds)..sort();
    final activeQueryKey =
        '${dashboardState.dateFrom}|${dashboardState.dateTo}|${sortedConfigs.join(',')}';
    if (dashboardState.lastSoldBooksQueryKey == activeQueryKey) {
      return dashboardState.soldBooks;
    }
    if (dashboardState.soldBooks.isNotEmpty) {
      return dashboardState.soldBooks;
    }
    return widget.data.topTitles
        .where((t) => t.qty > 0 && !t.name.toUpperCase().contains('[DISC]'))
        .map(
          (t) => SoldBookItem(
            productTmplId: t.id,
            name: t.name,
            qty: t.qty,
            revenue: t.revenue,
          ),
        )
        .toList();
  }

  String _effectiveDateFrom(DashboardState dashboardState) {
    if (widget.dateFrom != null && widget.dateFrom!.isNotEmpty) {
      return widget.dateFrom!;
    }
    if (dashboardState.dateFrom.isNotEmpty) {
      return dashboardState.dateFrom;
    }
    return widget.data.period?.from ?? '';
  }

  String _effectiveDateTo(DashboardState dashboardState) {
    if (widget.dateTo != null && widget.dateTo!.isNotEmpty) {
      return widget.dateTo!;
    }
    if (dashboardState.dateTo.isNotEmpty) {
      return dashboardState.dateTo;
    }
    return widget.data.period?.to ?? '';
  }

  String _effectiveCounterLabel(DashboardState dashboardState) {
    if (widget.counterLabel != null && widget.counterLabel!.trim().isNotEmpty) {
      return widget.counterLabel!.trim();
    }
    final selected = dashboardState.selectedConfigIds;
    if (selected.isEmpty) {
      return widget.isBangla ? 'সকল কাউন্টার' : 'All Counters';
    }
    if (selected.length == 1) {
      final targetId = selected.first;
      for (final c in dashboardState.availableCounters) {
        if (c.id == targetId) return c.name;
      }
      return widget.isBangla ? 'কাউন্টার #$targetId' : 'Counter #$targetId';
    }
    return widget.isBangla
        ? '${selected.length}টি কাউন্টার'
        : '${selected.length} Counters';
  }

  String _formatQty(double qty) {
    return qty == qty.roundToDouble()
        ? '${qty.round()}'
        : qty.toStringAsFixed(1);
  }

  String _formatPeriodText(String dateFrom, String dateTo) {
    if (dateFrom.isEmpty && dateTo.isEmpty) return '';
    if (dateTo.isEmpty || dateFrom == dateTo) return dateFrom;
    if (dateFrom.isEmpty) return dateTo;
    return '$dateFrom → $dateTo';
  }

  String _generateReportText({
    required List<SoldBookItem> soldBooks,
    required String dateFrom,
    required String dateTo,
    required String counterLabel,
  }) {
    final isBangla = widget.isBangla;
    final data = widget.data;
    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final periodText = _formatPeriodText(dateFrom, dateTo);
    final taxAmount =
        (data.revenue - data.revenueUntaxed).clamp(0.0, double.infinity);

    final sep = '--------------------------------';
    final buf = StringBuffer();
    buf.writeln('================================');
    buf.writeln(
      isBangla
          ? '  মেটাপস বিক্রয় প্রতিবেদন'
          : '   METAPOS SALES REPORT',
    );
    buf.writeln('================================');
    buf.writeln('${isBangla ? "প্রস্তুতের সময়" : "Generated"}: $dateStr');
    if (periodText.isNotEmpty) {
      buf.writeln('${isBangla ? "সময়কাল" : "Period"}: $periodText');
    }
    buf.writeln('${isBangla ? "কাউন্টার" : "Counter"}: $counterLabel');
    buf.writeln(sep);
    buf.writeln(
      '${isBangla ? "আয় (করসহ)" : "Income (Incl. tax)"}: ${CurrencyFormatter.formatBDT(data.revenue)}',
    );
    buf.writeln(
      '${isBangla ? "কর ব্যতীত" : "Untaxed Amount"}: ${CurrencyFormatter.formatBDT(data.revenueUntaxed)}',
    );
    buf.writeln(
      '${isBangla ? "ভ্যাট" : "VAT / Tax"}: ${CurrencyFormatter.formatBDT(taxAmount)}',
    );
    buf.writeln(
      '${isBangla ? "ছাড়" : "Discount"}: ${CurrencyFormatter.formatBDT(data.discounts)}',
    );
    buf.writeln(
      '${isBangla ? "ফেরত" : "Return"}: ${CurrencyFormatter.formatBDT(data.refunds)}',
    );
    buf.writeln(sep);
    buf.writeln('${isBangla ? "অর্ডার" : "Orders"}: ${data.orders}');
    buf.writeln(
      '${isBangla ? "বিক্রয়কৃত বই" : "Sold Books"}: ${data.bookCopies}',
    );
    buf.writeln(
      '${isBangla ? "অর্ডার প্রতি বই" : "Books per Order"}: ${CurrencyFormatter.formatDecimal(data.booksPerOrder)}',
    );
    buf.writeln(sep);
    buf.writeln(isBangla ? 'পেমেন্ট মাধ্যম:' : 'Payment Breakdown:');
    if (data.payments.isEmpty) {
      buf.writeln(
        '  - Cash / Card: ${CurrencyFormatter.formatBDT(data.revenue)}',
      );
    } else {
      for (final pStat in data.payments) {
        buf.writeln(
          '  - ${pStat.name}: ${CurrencyFormatter.formatBDT(pStat.amount)} (${pStat.orders} orders)',
        );
      }
    }
    if (soldBooks.isNotEmpty) {
      buf.writeln(sep);
      buf.writeln(
        isBangla ? 'বই তালিকা ও পরিমাণ:' : 'Sold Books & Quantities:',
      );
      for (int i = 0; i < soldBooks.length; i++) {
        final book = soldBooks[i];
        buf.writeln(
          '  ${i + 1}. ${book.name} (x${_formatQty(book.qty)}) - ${CurrencyFormatter.formatBDT(book.revenue)}',
        );
      }
    }
    buf.writeln('================================');
    buf.writeln(
      isBangla
          ? 'রিপোর্ট সফলভাবে প্রস্তুতকৃত।'
          : 'Report generated successfully.',
    );
    buf.writeln('================================');
    return buf.toString();
  }

  Future<void> _runAction(String actionKey, Future<void> Function() task) async {
    if (_busyAction != null) return;
    setState(() => _busyAction = actionKey);
    try {
      await task();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: AppColors.statusOutOfStock,
            content: Text(
              UserErrorMessage.format(e, isBangla: widget.isBangla),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _busyAction = null);
      }
    }
  }

  Future<void> _onShare({
    required List<SoldBookItem> soldBooks,
    required String dateFrom,
    required String dateTo,
    required String counterLabel,
  }) =>
      _runAction('share', () async {
        await ReceiptPdfService.shareSalesReport(
          widget.data,
          isBangla: widget.isBangla,
          soldBooks: soldBooks,
          dateFrom: dateFrom.isNotEmpty ? dateFrom : null,
          dateTo: dateTo.isNotEmpty ? dateTo : null,
          counterLabel: counterLabel,
        );
      });

  Future<void> _onDownloadPdf({
    required List<SoldBookItem> soldBooks,
    required String dateFrom,
    required String dateTo,
    required String counterLabel,
  }) =>
      _runAction('pdf', () async {
        final messenger = ScaffoldMessenger.of(context);
        final savedPath = await ReceiptPdfService.downloadSalesReportPdf(
          widget.data,
          isBangla: widget.isBangla,
          soldBooks: soldBooks,
          dateFrom: dateFrom.isNotEmpty ? dateFrom : null,
          dateTo: dateTo.isNotEmpty ? dateTo : null,
          counterLabel: counterLabel,
        );
        if (!mounted) return;
        final fileName = p.basename(savedPath);
        final inDownloads = savedPath.contains('Download') ||
            savedPath.startsWith('content://');
        final locationLabel = inDownloads
            ? (widget.isBangla
                ? 'Downloads ফোল্ডারে সংরক্ষিত হয়েছে'
                : 'Saved to Downloads')
            : (widget.isBangla
                ? 'অ্যাপ ডকুমেন্টসে সংরক্ষিত হয়েছে'
                : 'Saved to App Documents');
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              backgroundColor: AppColors.emerald,
              duration: const Duration(seconds: 4),
              content: Text(
                '$locationLabel: $fileName',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          );
      });

  Future<void> _onPrint({
    required List<SoldBookItem> soldBooks,
    required String dateFrom,
    required String dateTo,
    required String counterLabel,
  }) =>
      _runAction('print', () async {
        final printed = await ReceiptPdfService.printSalesReport(
          widget.data,
          isBangla: widget.isBangla,
          soldBooks: soldBooks,
          dateFrom: dateFrom.isNotEmpty ? dateFrom : null,
          dateTo: dateTo.isNotEmpty ? dateTo : null,
          counterLabel: counterLabel,
        );
        if (!mounted) return;
        if (!printed) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                backgroundColor: AppColors.surfaceDark,
                content: Text(
                  widget.isBangla
                      ? 'প্রিন্ট বাতিল করা হয়েছে'
                      : 'Print cancelled',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            );
        }
      });

  @override
  Widget build(BuildContext context) {
    final isBangla = widget.isBangla;
    final data = widget.data;
    final dashboardState = ref.watch(dashboardProvider);
    final soldBooks = _resolveSoldBooks(dashboardState);
    final isLoadingBooks =
        widget.soldBooks == null && dashboardState.isLoadingSoldBooks;
    final dateFrom = _effectiveDateFrom(dashboardState);
    final dateTo = _effectiveDateTo(dashboardState);
    final periodText = _formatPeriodText(dateFrom, dateTo);
    final counterLabel = _effectiveCounterLabel(dashboardState);
    final taxAmount =
        (data.revenue - data.revenueUntaxed).clamp(0.0, double.infinity);

    final subtitleParts = <String>[
      if (periodText.isNotEmpty) periodText,
      counterLabel,
    ];

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.canvas,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              // Sheet Drag Handle & Header
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.emerald.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.assessment_rounded,
                            color: AppColors.emerald,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isBangla
                                    ? 'দৈনিক বিক্রয় প্রতিবেদন'
                                    : 'Daily POS Sales Report',
                                style: AppTypography.heading2.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                subtitleParts.join(' • '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.caption.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Report Body
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    // Financial Summary Card
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.monetization_on_rounded,
                                color: AppColors.emerald,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                isBangla ? 'আর্থিক বিবরণী' : 'Financial Summary',
                                style: AppTypography.bodyMediumBengali.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          _buildRow(
                            isBangla ? 'আয় (করসহ)' : 'Income (Incl. tax)',
                            CurrencyFormatter.formatBDT(data.revenue),
                            isBold: true,
                            color: AppColors.emeraldDark,
                          ),
                          _buildRow(
                            isBangla ? 'কর ব্যতীত' : 'Untaxed Amount',
                            CurrencyFormatter.formatBDT(data.revenueUntaxed),
                          ),
                          _buildRow(
                            isBangla ? 'ভ্যাট' : 'VAT / Tax',
                            CurrencyFormatter.formatBDT(taxAmount),
                          ),
                          _buildRow(
                            isBangla ? 'ছাড়' : 'Discount',
                            CurrencyFormatter.formatBDT(data.discounts),
                            color: AppColors.statusOutOfStock,
                          ),
                          _buildRow(
                            isBangla ? 'ফেরত' : 'Return',
                            CurrencyFormatter.formatBDT(data.refunds),
                            color: const Color(0xFFD97706),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Orders & Volume Metrics Card
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.receipt_long_rounded,
                                color: Color(0xFF2563EB),
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                isBangla
                                    ? 'অর্ডার ও বইয়ের পরিসংখ্যান'
                                    : 'Orders & Volume Metrics',
                                style: AppTypography.bodyMediumBengali.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          _buildRow(
                            isBangla ? 'মোট সম্পন্ন অর্ডার' : 'Orders',
                            isBangla ? '${data.orders} টি' : '${data.orders}',
                            isBold: true,
                          ),
                          _buildRow(
                            isBangla ? 'বিক্রয়কৃত বই' : 'Sold Books',
                            isBangla
                                ? '${data.bookCopies} কপি'
                                : '${data.bookCopies}',
                          ),
                          _buildRow(
                            isBangla ? 'অর্ডার প্রতি বই' : 'Books per Order',
                            CurrencyFormatter.formatDecimal(data.booksPerOrder),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Payment Breakdown Card
                    if (data.payments.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusLg),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.account_balance_wallet_rounded,
                                  color: Color(0xFF7C3AED),
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  isBangla
                                      ? 'পেমেন্ট মাধ্যম বিভাজন'
                                      : 'Payment Breakdown',
                                  style: AppTypography.bodyMediumBengali.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 20),
                            for (final pStat in data.payments)
                              _buildRow(
                                '${pStat.name} (${pStat.orders} orders)',
                                CurrencyFormatter.formatBDT(pStat.amount),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    // Full Itemized Sold Books & Quantities Card
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.menu_book_rounded,
                                color: Color(0xFFD97706),
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  isBangla
                                      ? 'বই তালিকা ও পরিমাণ'
                                      : 'Sold Books & Quantities',
                                  style: AppTypography.bodyMediumBengali.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (soldBooks.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.mint,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${soldBooks.length}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.emeraldDark,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const Divider(height: 20),
                          if (isLoadingBooks)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.emerald,
                                ),
                              ),
                            )
                          else if (soldBooks.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                isBangla
                                    ? 'এই সময়কালে কোনো বই বিক্রি হয়নি'
                                    : 'No sold books recorded',
                                style: const TextStyle(color: AppColors.textMuted),
                              ),
                            )
                          else
                            for (int i = 0; i < soldBooks.length; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 5.0),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    CircleAvatar(
                                      radius: 11,
                                      backgroundColor: AppColors.mint,
                                      child: Text(
                                        '${i + 1}',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.emeraldDark,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        soldBooks[i].name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          isBangla
                                              ? '${_formatQty(soldBooks[i].qty)} কপি'
                                              : '${_formatQty(soldBooks[i].qty)} copies',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.emeraldDark,
                                          ),
                                        ),
                                        Text(
                                          CurrencyFormatter.formatBDT(
                                            soldBooks[i].revenue,
                                          ),
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),

              // Bottom Action Bar: Copy Text, Share, Download PDF, Print Report
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 46),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                side: const BorderSide(color: AppColors.border),
                              ),
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isBangla ? 'কপি করুন' : 'Copy Text',
                                  style: AppTypography.bodyRegularBengali.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              onPressed: _busyAction != null
                                  ? null
                                  : () {
                                      final text = _generateReportText(
                                        soldBooks: soldBooks,
                                        dateFrom: dateFrom,
                                        dateTo: dateTo,
                                        counterLabel: counterLabel,
                                      );
                                      Clipboard.setData(
                                        ClipboardData(text: text),
                                      );
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          SnackBar(
                                            backgroundColor:
                                                AppColors.surfaceDark,
                                            content: Text(
                                              isBangla
                                                  ? 'রিপোর্ট ক্লিপবোর্ডে কপি করা হয়েছে'
                                                  : 'Report copied to clipboard',
                                              style: const TextStyle(
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        );
                                    },
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 46),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                side: const BorderSide(color: AppColors.border),
                              ),
                              icon: _busyAction == 'share'
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.share_rounded, size: 18),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isBangla ? 'শেয়ার' : 'Share',
                                  style: AppTypography.bodyRegularBengali.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              onPressed: _busyAction != null
                                  ? null
                                  : () => _onShare(
                                        soldBooks: soldBooks,
                                        dateFrom: dateFrom,
                                        dateTo: dateTo,
                                        counterLabel: counterLabel,
                                      ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 46),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                side: const BorderSide(color: AppColors.emerald),
                                foregroundColor: AppColors.emeraldDark,
                              ),
                              icon: _busyAction == 'pdf'
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.emerald,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.picture_as_pdf_rounded,
                                      size: 18,
                                    ),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _busyAction == 'pdf'
                                      ? (isBangla ? 'হচ্ছে...' : 'Saving...')
                                      : (isBangla
                                          ? 'পিডিএফ ডাউনলোড'
                                          : 'Download PDF'),
                                  style: AppTypography.bodyRegularBengali.copyWith(
                                    color: AppColors.emeraldDark,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              onPressed: _busyAction != null
                                  ? null
                                  : () => _onDownloadPdf(
                                        soldBooks: soldBooks,
                                        dateFrom: dateFrom,
                                        dateTo: dateTo,
                                        counterLabel: counterLabel,
                                      ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 46),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                backgroundColor: AppColors.emerald,
                                foregroundColor: Colors.white,
                              ),
                              icon: _busyAction == 'print'
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor: AlwaysStoppedAnimation(
                                          Colors.white,
                                        ),
                                      ),
                                    )
                                  : const Icon(Icons.print_rounded, size: 18),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isBangla ? 'রিপোর্ট প্রিন্ট' : 'Print Report',
                                  style: AppTypography.bodyRegularBengali.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              onPressed: _busyAction != null
                                  ? null
                                  : () => _onPrint(
                                        soldBooks: soldBooks,
                                        dateFrom: dateFrom,
                                        dateTo: dateTo,
                                        counterLabel: counterLabel,
                                      ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRow(
    String label,
    String value, {
    bool isBold = false,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: isBold ? AppColors.textPrimary : AppColors.textSecondary,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              color: color ??
                  (isBold ? AppColors.textPrimary : AppColors.textSecondary),
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
