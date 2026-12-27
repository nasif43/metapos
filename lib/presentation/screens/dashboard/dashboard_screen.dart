import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_provider.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/dashboard_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/book_draft_provider.dart';
import '../../../providers/catalog_provider.dart';
import '../../../providers/dashboard_provider.dart';
import '../../../providers/session_provider.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/language_toggle_button.dart';
import '../../widgets/sales_report_sheet.dart';

/// Primary Home Screen: Mobile-first Book Fair Management & Sales Dashboard.
///
/// Mirrors Odoo 19 Desktop (`book_fair_pos.Dashboard`) 1:1:
/// 1. Quick POS Action Hero Banner
/// 2. Counter Selector (All / Single / Multi) & Date Preset Filter Bar
/// 3. 7 Desktop-Aligned KPI Metric Cards (Income, Orders, Sold Books,
///    Books per Order, Discount, Return, Catalog Books)
/// 4. 2 Statistics Histograms (Daily Income & Hourly Orders)
/// 5. Direct navigation to POS Register (`/catalog`) & Sales Report Sheet
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _refreshController;

  @override
  void initState() {
    super.initState();
    _refreshController = AnimationController(
      duration: const Duration(milliseconds: 900),
      vsync: this,
    );

    // Initial load of catalog and dashboard telemetry
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(dashboardProvider.notifier).fetchDashboard();
      ref.read(catalogProvider.notifier).loadCatalog();
    });
  }

  @override
  void dispose() {
    _refreshController.dispose();
    super.dispose();
  }

  Future<void> _handleRefresh() async {
    _refreshController.repeat();
    try {
      await Future.wait([
        ref.read(dashboardProvider.notifier).fetchDashboard(forceRefresh: true),
        ref.read(catalogProvider.notifier).loadCatalog(forceRefresh: true),
        ref.read(bookDraftProvider.notifier).syncPendingBookDrafts(),
      ]);
    } finally {
      _refreshController.stop();
      _refreshController.reset();
    }
  }

  String _buildCounterLabel(bool isBangla, DashboardState state) {
    final selected = state.selectedConfigIds;
    if (selected.isEmpty) {
      return isBangla ? 'সকল কাউন্টার' : 'All Counters';
    }
    if (selected.length == 1) {
      final targetId = selected.first;
      for (final c in state.availableCounters) {
        if (c.id == targetId) return c.name;
      }
      return isBangla ? 'কাউন্টার #$targetId' : 'Counter #$targetId';
    }
    return isBangla
        ? '${selected.length}টি কাউন্টার'
        : '${selected.length} Counters';
  }

  String _effectiveDateFrom(DashboardState state) {
    if (state.dateFrom.isNotEmpty) return state.dateFrom;
    return state.data.period?.from ?? '';
  }

  String _effectiveDateTo(DashboardState state) {
    if (state.dateTo.isNotEmpty) return state.dateTo;
    return state.data.period?.to ?? '';
  }

  void _openSalesReport(
    BuildContext context,
    bool isBangla,
    DashboardState dashboardState,
  ) {
    final dateFrom = _effectiveDateFrom(dashboardState);
    final dateTo = _effectiveDateTo(dashboardState);
    SalesReportSheet.show(
      context,
      isBangla: isBangla,
      data: dashboardState.data,
      dateFrom: dateFrom.isNotEmpty ? dateFrom : null,
      dateTo: dateTo.isNotEmpty ? dateTo : null,
      counterLabel: _buildCounterLabel(isBangla, dashboardState),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dashboardState = ref.watch(dashboardProvider);
    final isBangla = ref.watch(localeProvider).languageCode == 'bn';
    final data = dashboardState.data;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: AppColors.surfaceDark,
        elevation: 0,
        titleSpacing: 10,
        title: Row(
          children: [
            const BrandLogo(size: 22.0, showText: false),
            const SizedBox(width: 6),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  isBangla ? 'বইমেলা ড্যাশবোর্ড' : 'Book Fair Dashboard',
                  style: TextStyle(
                    fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.assessment_rounded, color: Colors.white, size: 22),
            tooltip: isBangla ? 'দৈনিক বিক্রয় রিপোর্ট' : 'Daily Sales Report',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: const EdgeInsets.all(6),
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              minimumSize: const Size(36, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.all(6),
            ),
            onPressed: () => _openSalesReport(context, isBangla, dashboardState),
          ),
          IconButton(
            icon: const Icon(Icons.history_rounded, color: Colors.white, size: 22),
            tooltip: isBangla ? 'অর্ডার ইতিহাস ও ফেরত' : 'Order History & Returns',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: const EdgeInsets.all(6),
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              minimumSize: const Size(36, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.all(6),
            ),
            onPressed: () {
              Navigator.pushNamed(context, '/history');
            },
          ),
          const LanguageToggleButton(),
          RotationTransition(
            turns: _refreshController,
            child: IconButton(
              icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 22),
              tooltip: isBangla ? 'রিফ্রেশ' : 'Refresh Data',
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: const EdgeInsets.all(6),
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                minimumSize: const Size(36, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.all(6),
              ),
              onPressed: dashboardState.isLoading ? null : _handleRefresh,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Colors.white70, size: 22),
            tooltip: isBangla ? 'লগআউট' : 'Log Out',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: const EdgeInsets.all(6),
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              minimumSize: const Size(36, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.all(6),
            ),
            onPressed: () {
              Navigator.pushNamedAndRemoveUntil(
                context,
                '/login',
                (route) => false,
              );
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.emerald,
        foregroundColor: Colors.white,
        elevation: 4,
        icon: const Icon(Icons.point_of_sale_rounded, size: 22),
        label: Text(
          isBangla ? 'পয়েন্ট অব সেল' : 'Point of Sale',
          style: TextStyle(
            fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        onPressed: () {
          Navigator.pushNamed(context, '/catalog');
        },
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: AppColors.emerald,
          onRefresh: _handleRefresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Hero CTA Banner
                _buildHeroPosBanner(context, isBangla, dashboardState),
                const SizedBox(height: AppSpacing.md),

                // 2. Counter & Date Range Filter Bar
                _buildFilterControls(context, isBangla, dashboardState),
                const SizedBox(height: AppSpacing.lg),

                // 3. Section Header: 7 Desktop-Aligned KPI Cards
                Row(
                  children: [
                    Container(
                      width: 4,
                      height: 18,
                      decoration: BoxDecoration(
                        color: AppColors.emerald,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        dashboardState.preset == DashboardPeriodPreset.today
                            ? (isBangla ? 'আজকের পরিসংখ্যান' : "Today's Overview")
                            : (isBangla ? 'বিক্রয় সারসংক্ষেপ' : 'Sales Overview'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.heading2.copyWith(
                          fontSize: 16,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (_effectiveDateFrom(dashboardState).isNotEmpty)
                      Flexible(
                        child: Text(
                          _formatPeriodBadge(
                            _effectiveDateFrom(dashboardState),
                            _effectiveDateTo(dashboardState),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                // 7 KPI Cards Grid (2 columns)
                _buildKpiGrid(isBangla, data),
                const SizedBox(height: AppSpacing.xl),

                // 4. Section Header: Sales Statistics Histograms
                Row(
                  children: [
                    Container(
                      width: 4,
                      height: 18,
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isBangla ? 'বিক্রয় পরিসংখ্যান' : 'Sales Statistics',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.heading2.copyWith(
                          fontSize: 16,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                // Histogram 1: Daily Income
                _buildDailyIncomeHistogram(isBangla, data.daily),
                const SizedBox(height: AppSpacing.lg),

                // Histogram 2: Hourly Orders
                _buildHourlyOrdersHistogram(isBangla, data.hourly),
                const SizedBox(height: 80), // Space for FAB
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Counter selector + Desktop date preset bar + custom date range picker.
  Widget _buildFilterControls(
    BuildContext context,
    bool isBangla,
    DashboardState state,
  ) {
    final counterLabel = _buildCounterLabel(isBangla, state);
    final hasCounterFilter = state.selectedConfigIds.isNotEmpty;
    final presets = <({DashboardPeriodPreset preset, String labelBn, String labelEn})>[
      (preset: DashboardPeriodPreset.today, labelBn: 'আজ', labelEn: 'Today'),
      (preset: DashboardPeriodPreset.yesterday, labelBn: 'গতকাল', labelEn: 'Yesterday'),
      (preset: DashboardPeriodPreset.sevenDays, labelBn: '৭ দিন', labelEn: '7 Days'),
      (preset: DashboardPeriodPreset.thirtyDays, labelBn: '৩০ দিন', labelEn: '30 Days'),
      (preset: DashboardPeriodPreset.thisMonth, labelBn: 'এই মাস', labelEn: 'This Month'),
      (preset: DashboardPeriodPreset.thisYear, labelBn: 'এই বছর', labelEn: 'This Year'),
    ];

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  onTap: () => _showCounterFilterSheet(context, isBangla),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: hasCounterFilter ? AppColors.mint : AppColors.canvas,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      border: Border.all(
                        color: hasCounterFilter
                            ? AppColors.emerald
                            : AppColors.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.storefront_rounded,
                          size: 16,
                          color: hasCounterFilter
                              ? AppColors.emeraldDark
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            counterLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily:
                                  isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: hasCounterFilter
                                  ? AppColors.emeraldDark
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: hasCounterFilter
                              ? AppColors.emeraldDark
                              : AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              InkWell(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                onTap: () => _pickCustomDateRange(context, isBangla, state),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: state.preset == DashboardPeriodPreset.custom
                        ? AppColors.mint
                        : AppColors.canvas,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                    border: Border.all(
                      color: state.preset == DashboardPeriodPreset.custom
                          ? AppColors.emerald
                          : AppColors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.date_range_rounded,
                        size: 16,
                        color: state.preset == DashboardPeriodPreset.custom
                            ? AppColors.emeraldDark
                            : AppColors.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isBangla ? 'তারিখ' : 'Custom',
                        style: TextStyle(
                          fontFamily:
                              isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: state.preset == DashboardPeriodPreset.custom
                              ? AppColors.emeraldDark
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in presets) ...[
                  ChoiceChip(
                    label: Text(
                      isBangla ? item.labelBn : item.labelEn,
                      style: TextStyle(
                        fontFamily:
                            isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: state.preset == item.preset
                            ? AppColors.emeraldDark
                            : AppColors.textSecondary,
                      ),
                    ),
                    selected: state.preset == item.preset,
                    selectedColor: AppColors.mint,
                    backgroundColor: AppColors.canvas,
                    side: BorderSide(
                      color: state.preset == item.preset
                          ? AppColors.emerald
                          : AppColors.border,
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) {
                      ref
                          .read(dashboardProvider.notifier)
                          .setPreset(item.preset);
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomDateRange(
    BuildContext context,
    bool isBangla,
    DashboardState state,
  ) async {
    final nowDhaka = DateTime.now().toUtc().add(const Duration(hours: 6));
    final today = DateTime(nowDhaka.year, nowDhaka.month, nowDhaka.day);
    final firstDate = DateTime(2020, 1, 1);
    final lastDate = DateTime(today.year + 2, 12, 31);

    DateTime start = DateTime.tryParse(_effectiveDateFrom(state)) ??
        today.subtract(const Duration(days: 6));
    DateTime end = DateTime.tryParse(_effectiveDateTo(state)) ?? today;
    if (start.isBefore(firstDate)) start = firstDate;
    if (end.isAfter(lastDate)) end = lastDate;
    if (end.isBefore(start)) end = start;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: firstDate,
      lastDate: lastDate,
      initialDateRange: DateTimeRange(start: start, end: end),
      helpText: isBangla ? 'সময়কাল নির্বাচন করুন' : 'Select Date Range',
      saveText: isBangla ? 'প্রয়োগ করুন' : 'Apply',
    );
    if (picked != null) {
      final fromStr = _formatIsoDate(picked.start);
      final toStr = _formatIsoDate(picked.end);
      await ref
          .read(dashboardProvider.notifier)
          .setCustomDateRange(fromStr, toStr);
    }
  }

  String _formatIsoDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  String _formatPeriodBadge(String from, String to) {
    if (from.isEmpty) return '';
    if (to.isEmpty || from == to) return from;
    return '$from → $to';
  }

  void _showCounterFilterSheet(BuildContext context, bool isBangla) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final sheetState = sheetRef.watch(dashboardProvider);
          final counters = sheetState.availableCounters;
          final selectedIds = sheetState.selectedConfigIds;
          final isAll = selectedIds.isEmpty;

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.mint,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.storefront_rounded,
                          color: AppColors.emeraldDark,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          isBangla
                              ? 'কাউন্টার নির্বাচন করুন'
                              : 'Select Counters',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: AppColors.emerald,
                    title: Text(
                      isBangla ? 'সকল কাউন্টার' : 'All Counters',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      isBangla
                          ? 'সবগুলো কাউন্টারের সম্মিলিত হিসাব'
                          : 'Combined totals across all counters',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    value: isAll,
                    onChanged: (_) {
                      sheetRef.read(dashboardProvider.notifier).clearConfigs();
                    },
                  ),
                  if (counters.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        isBangla
                            ? 'কোনো পৃথক কাউন্টার তালিকা পাওয়া যায়নি'
                            : 'No individual counters available',
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: counters.length,
                        itemBuilder: (_, idx) {
                          final counter = counters[idx];
                          final isSelected = selectedIds.contains(counter.id);
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            activeColor: AppColors.emerald,
                            title: Text(
                              counter.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            value: isSelected,
                            onChanged: (_) {
                              sheetRef
                                  .read(dashboardProvider.notifier)
                                  .toggleConfig(counter.id);
                            },
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 12),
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
            ),
          );
        },
      ),
    );
  }

  /// Top hero banner with live Odoo session telemetry and POS navigation.
  Widget _buildHeroPosBanner(
    BuildContext context,
    bool isBangla,
    DashboardState dashboardState,
  ) {
    final data = dashboardState.data;
    final authState = ref.watch(authSessionProvider);
    final sessionState = ref.watch(sessionProvider);
    final activeSession = data.sessions.isNotEmpty ? data.sessions.first : null;
    final storeTitle = (authState.companyName != null &&
            authState.companyName!.isNotEmpty)
        ? authState.companyName!
        : (sessionState.selectedConfig?.name.isNotEmpty == true
            ? sessionState.selectedConfig!.name
            : 'MetaPOS BD');
    final stallTitle = activeSession != null
        ? '${activeSession.config} (${activeSession.name})'
        : (sessionState.selectedConfig?.name ??
            (isBangla ? 'সক্রিয় কাউন্টার' : 'Active Counter'));
    final sessionStatus = activeSession != null
        ? '${activeSession.stateLabel} • ${activeSession.user}'
        : (isBangla ? 'লাইভ সেশন' : 'Live Session');

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.surfaceDark, Color(0xFF1E293B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.statusInStockBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: AppColors.statusInStock,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          stallTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.emeraldDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  sessionStatus,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            storeTitle,
            style: AppTypography.heading1.copyWith(
              color: Colors.white,
              fontSize: 20,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            activeSession != null
                ? (isBangla
                    ? 'মোট সেশন কালেকশন: ${CurrencyFormatter.formatBDT(activeSession.revenue)} (${activeSession.orders} টি অর্ডার)'
                    : 'Total Session: ${CurrencyFormatter.formatBDT(activeSession.revenue)} (${activeSession.orders} orders)')
                : (isBangla ? 'সক্রিয় পিওএস রেজিস্টার' : 'Active POS Register'),
            style: AppTypography.bodyRegularBengali.copyWith(
              color: Colors.white70,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white12,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.cloud_done_rounded,
                      size: 13,
                      color: AppColors.mint,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isBangla ? 'ক্লাউড সিঙ্কড' : 'Cloud Synced',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: AppColors.emerald),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: Text(
                      isBangla ? 'নতুন বই' : 'Add Book',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () {
                      Navigator.pushNamed(context, AppRoutes.addBook);
                    },
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.assessment_outlined, size: 15),
                    label: Text(
                      isBangla ? 'দৈনিক রিপোর্ট' : 'Sales Report',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () => _openSalesReport(context, isBangla, dashboardState),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 7 Desktop-Aligned Interactive KPI Cards arranged in a 2-column Grid.
  Widget _buildKpiGrid(bool isBangla, DashboardModel data) {
    final activeSession = data.sessions.isNotEmpty ? data.sessions.first : null;
    final kpiItems = [
      _KpiData(
        title: isBangla ? 'আয়' : 'Income',
        value: CurrencyFormatter.formatBDT(data.revenue),
        subtitle: isBangla ? 'করসহ' : 'Incl. tax',
        icon: Icons.monetization_on_rounded,
        accentColor: AppColors.emerald,
        bgColor: const Color(0xFFE8F9F1),
        onTap: () => _showRevenueDetails(context, isBangla, data),
      ),
      _KpiData(
        title: isBangla ? 'অর্ডার' : 'Orders',
        value: isBangla ? '${data.orders} টি' : '${data.orders}',
        subtitle: activeSession != null
            ? (isBangla
                ? 'সেশনে: ${activeSession.orders} টি ›'
                : 'Session: ${activeSession.orders} ›')
            : (isBangla ? 'অর্ডার তালিকা ›' : 'Order list ›'),
        icon: Icons.receipt_long_rounded,
        accentColor: const Color(0xFF2563EB),
        bgColor: const Color(0xFFEFF6FF),
        onTap: () => _showOrdersDetails(context, isBangla, data),
      ),
      _KpiData(
        title: isBangla ? 'বিক্রয়কৃত বই' : 'Sold Books',
        value: isBangla ? '${data.bookCopies} কপি' : '${data.bookCopies}',
        subtitle: data.topTitles.isNotEmpty
            ? (isBangla
                ? '${data.topTitles.length} টি শীর্ষ বই ›'
                : '${data.topTitles.length} top books ›')
            : (isBangla ? 'বিক্রিত বইসমূহ ›' : 'Sold books ›'),
        icon: Icons.menu_book_rounded,
        accentColor: const Color(0xFF7C3AED),
        bgColor: const Color(0xFFF5F3FF),
        onTap: () => _showTopTitlesDetails(context, isBangla, data),
      ),
      _KpiData(
        title: isBangla ? 'অর্ডার প্রতি বই' : 'Books per Order',
        value: CurrencyFormatter.formatDecimal(data.booksPerOrder),
        subtitle: isBangla ? 'গড় অর্ডার অনুপাত ›' : 'Avg per order ›',
        icon: Icons.library_books_rounded,
        accentColor: const Color(0xFF0891B2),
        bgColor: const Color(0xFFECFEFF),
        onTap: () => _showBooksPerOrderDetails(context, isBangla, data),
      ),
      _KpiData(
        title: isBangla ? 'ছাড়' : 'Discount',
        value: CurrencyFormatter.formatBDT(data.discounts),
        subtitle: isBangla ? 'মোট প্রদত্ত ছাড় ›' : 'Total discounts ›',
        icon: Icons.discount_rounded,
        accentColor: const Color(0xFFE11D48),
        bgColor: const Color(0xFFFFF1F2),
        onTap: () => _showDiscountsDetails(context, isBangla, data),
      ),
      _KpiData(
        title: isBangla ? 'ফেরত' : 'Return',
        value: CurrencyFormatter.formatBDT(data.refunds),
        subtitle: isBangla ? 'মোট ফেরত পরিমাণ ›' : 'Total returns ›',
        icon: Icons.assignment_return_rounded,
        accentColor: const Color(0xFFD97706),
        bgColor: const Color(0xFFFFFBEB),
        onTap: () => _showRefundsDetails(context, isBangla, data),
      ),
      _KpiData(
        title: isBangla ? 'ক্যাটালগ বই' : 'Catalog Books',
        value: isBangla
            ? '${data.totalCatalogBooks} টি বই'
            : '${data.totalCatalogBooks} books',
        subtitle: isBangla ? 'মজুদ বই তালিকা ›' : 'Catalog list ›',
        icon: Icons.auto_stories_rounded,
        accentColor: const Color(0xFF4F46E5),
        bgColor: const Color(0xFFEEF2FF),
        onTap: () => Navigator.pushNamed(context, '/catalog'),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: kpiItems.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: AppSpacing.sm,
        crossAxisSpacing: AppSpacing.sm,
        childAspectRatio: 1.22,
      ),
      itemBuilder: (context, index) {
        final item = kpiItems[index];
        return _buildKpiCard(item, isBangla);
      },
    );
  }

  Widget _buildKpiCard(_KpiData item, bool isBangla) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        splashColor: item.accentColor.withValues(alpha: 0.12),
        highlightColor: item.accentColor.withValues(alpha: 0.06),
        child: Ink(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(
                color: Color(0x06000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 2,
                      softWrap: true,
                      style: TextStyle(
                        fontFamily:
                            isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: item.bgColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(item.icon, size: 16, color: item.accentColor),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      item.value,
                      style: TextStyle(
                        fontFamily:
                            isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                        color: AppColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  if (item.subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      item.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily:
                            isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                        fontSize: 10,
                        color: item.accentColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- Odoo Interface Drill-Down Bottom Sheets ---

  void _showRevenueDetails(
    BuildContext context,
    bool isBangla,
    DashboardModel data,
  ) {
    _showDrillDownSheet(
      context: context,
      title: isBangla ? 'বিক্রয় ও পেমেন্ট বিবরণী' : 'Sales & Payment Breakdown',
      icon: Icons.monetization_on_rounded,
      accentColor: AppColors.emerald,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildMetricRow(
            isBangla ? 'মোট আয় (করসহ)' : 'Gross Income (Incl. tax)',
            CurrencyFormatter.formatBDT(data.revenue),
            isBold: true,
            color: AppColors.emeraldDark,
          ),
          _buildMetricRow(
            isBangla ? 'কর ব্যতীত বিক্রয়' : 'Untaxed Revenue',
            CurrencyFormatter.formatBDT(data.revenueUntaxed),
          ),
          _buildMetricRow(
            isBangla ? 'ভ্যাট অন্তর্ভুক্ত' : 'VAT Included',
            CurrencyFormatter.formatBDT(
              (data.revenue - data.revenueUntaxed).clamp(0.0, double.infinity),
            ),
          ),
          if (data.refunds > 0)
            _buildMetricRow(
              isBangla ? 'ফেরত' : 'Return',
              CurrencyFormatter.formatBDT(data.refunds),
              color: AppColors.statusOutOfStock,
            ),
          const Divider(height: 24),
          Text(
            isBangla ? 'পেমেন্ট মেথড বিভাজন' : 'Payment Methods Breakdown',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (data.payments.isEmpty)
            Text(
              isBangla ? 'কোনো পেমেন্ট রেকর্ড নেই' : 'No payments recorded',
              style: const TextStyle(color: AppColors.textMuted),
            )
          else
            ...data.payments.map((p) => _buildMetricRow(
                  '${p.name} (${p.orders} orders)',
                  CurrencyFormatter.formatBDT(p.amount),
                )),
          if (data.previousRevenue > 0) ...[
            const Divider(height: 24),
            _buildMetricRow(
              isBangla ? 'পূর্ববর্তী সময়কালের আয়' : 'Previous Period Income',
              CurrencyFormatter.formatBDT(data.previousRevenue),
              color: AppColors.textSecondary,
            ),
          ],
        ],
      ),
    );
  }

  void _showOrdersDetails(
    BuildContext context,
    bool isBangla,
    DashboardModel data,
  ) {
    _showDrillDownSheet(
      context: context,
      title: isBangla ? 'অর্ডার পরিসংখ্যান' : 'Orders Overview',
      icon: Icons.receipt_long_rounded,
      accentColor: const Color(0xFF2563EB),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildMetricRow(
            isBangla ? 'মোট সম্পন্ন অর্ডার' : 'Completed Orders',
            isBangla ? '${data.orders} টি' : '${data.orders}',
            isBold: true,
            color: const Color(0xFF2563EB),
          ),
          _buildMetricRow(
            isBangla ? 'পূর্ববর্তী সময়ের অর্ডার' : 'Previous Period Orders',
            isBangla ? '${data.previousOrders} টি' : '${data.previousOrders}',
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.history_rounded, size: 18),
            label: Text(
              isBangla ? 'অর্ডার হিস্টোরি ও রিসিট দেখুন' : 'View Order History',
            ),
            onPressed: () {
              Navigator.pop(context);
              Navigator.pushNamed(context, '/history');
            },
          ),
        ],
      ),
    );
  }

  void _showTopTitlesDetails(
    BuildContext context,
    bool isBangla,
    DashboardModel data,
  ) {
    _showDrillDownSheet(
      context: context,
      title: isBangla ? 'শীর্ষ বিক্রিত বইসমূহ' : 'Top Selling Titles',
      icon: Icons.menu_book_rounded,
      accentColor: const Color(0xFF7C3AED),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildMetricRow(
            isBangla ? 'বিক্রয়কৃত বই' : 'Sold Books',
            isBangla ? '${data.bookCopies} কপি' : '${data.bookCopies}',
            isBold: true,
          ),
          const Divider(height: 20),
          if (data.topTitles.isEmpty)
            Text(
              isBangla ? 'শীর্ষ বিক্রিত বই রেকর্ড নেই' : 'No top titles recorded',
              style: const TextStyle(color: AppColors.textMuted),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: data.topTitles.length,
                itemBuilder: (_, idx) {
                  final t = data.topTitles[idx];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              if (t.authors != null && t.authors!.isNotEmpty)
                                Text(
                                  t.authors!,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              isBangla ? '${t.qty.toInt()} কপি' : '${t.qty.toInt()}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF7C3AED),
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              CurrencyFormatter.formatBDT(t.revenue),
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  void _showDiscountsDetails(
    BuildContext context,
    bool isBangla,
    DashboardModel data,
  ) {
    _showDrillDownSheet(
      context: context,
      title: isBangla ? 'ছাড় বিশ্লেষণ' : 'Discount Details',
      icon: Icons.discount_rounded,
      accentColor: const Color(0xFFE11D48),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildMetricRow(
            isBangla ? 'মোট ছাড় প্রদান' : 'Total Discounts Granted',
            CurrencyFormatter.formatBDT(data.discounts),
            isBold: true,
            color: const Color(0xFFE11D48),
          ),
          _buildMetricRow(
            isBangla ? 'পূর্ববর্তী সময়কালের ছাড়' : 'Previous Period Discounts',
            CurrencyFormatter.formatBDT(data.previousDiscounts),
          ),
        ],
      ),
    );
  }

  void _showRefundsDetails(
    BuildContext context,
    bool isBangla,
    DashboardModel data,
  ) {
    _showDrillDownSheet(
      context: context,
      title: isBangla ? 'ফেরত বিশ্লেষণ' : 'Return Details',
      icon: Icons.assignment_return_rounded,
      accentColor: const Color(0xFFD97706),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildMetricRow(
            isBangla ? 'মোট ফেরত' : 'Total Return Amount',
            CurrencyFormatter.formatBDT(data.refunds),
            isBold: true,
            color: const Color(0xFFD97706),
          ),
          _buildMetricRow(
            isBangla ? 'মোট আয় (করসহ)' : 'Total Income (Incl. tax)',
            CurrencyFormatter.formatBDT(data.revenue),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.history_rounded, size: 18),
            label: Text(
              isBangla ? 'অর্ডার ইতিহাস ও ফেরত দেখুন' : 'View Order History & Returns',
            ),
            onPressed: () {
              Navigator.pop(context);
              Navigator.pushNamed(context, '/history');
            },
          ),
        ],
      ),
    );
  }

  void _showBooksPerOrderDetails(
    BuildContext context,
    bool isBangla,
    DashboardModel data,
  ) {
    _showDrillDownSheet(
      context: context,
      title: isBangla ? 'অর্ডার গভীরতা বিশ্লেষণ' : 'Order Depth Analysis',
      icon: Icons.library_books_rounded,
      accentColor: const Color(0xFF0891B2),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildMetricRow(
            isBangla ? 'অর্ডার প্রতি বই' : 'Books per Order',
            CurrencyFormatter.formatDecimal(data.booksPerOrder),
            isBold: true,
            color: const Color(0xFF0891B2),
          ),
          _buildMetricRow(
            isBangla ? 'বিক্রয়কৃত বই' : 'Sold Books',
            isBangla ? '${data.bookCopies} কপি' : '${data.bookCopies}',
          ),
          _buildMetricRow(
            isBangla ? 'মোট অর্ডার' : 'Total Orders',
            isBangla ? '${data.orders} টি' : '${data.orders}',
          ),
        ],
      ),
    );
  }

  void _showDrillDownSheet({
    required BuildContext context,
    required String title,
    required IconData icon,
    required Color accentColor,
    required Widget content,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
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
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: accentColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            const Divider(height: 20),
            content,
          ],
        ),
      ),
    );
  }

  Widget _buildMetricRow(
    String label,
    String value, {
    bool isBold = false,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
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
              color:
                  color ?? (isBold ? AppColors.textPrimary : AppColors.textSecondary),
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// Histogram 1: Daily Income in BDT from `data.daily`
  Widget _buildDailyIncomeHistogram(bool isBangla, List<DailyStat> daily) {
    final maxValue = daily.fold<double>(
      0.0,
      (max, e) => e.revenue > max ? e.revenue : max,
    );

    Widget buildBar(DailyStat d) {
      final double ratio = maxValue > 0 ? (d.revenue / maxValue) : 0.0;
      final double barHeight = (ratio * 80).clamp(6.0, 80.0);
      final dayLabel = _formatDailyLabel(d.day);
      final tooltipMsg = isBangla
          ? '${d.day}: ${CurrencyFormatter.formatBDT(d.revenue)} (${d.orders} টি অর্ডার)'
          : '${d.day}: ${CurrencyFormatter.formatBDT(d.revenue)} (${d.orders} orders)';

      return Tooltip(
        message: tooltipMsg,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _formatCompactBdt(d.revenue),
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.emeraldDark,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: daily.length > 7 ? 24 : null,
                height: barHeight,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.emerald, Color(0xFF059669)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  dayLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  isBangla ? 'দৈনিক আয়' : 'Daily Income',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (daily.isEmpty)
            Container(
              height: 120,
              alignment: Alignment.center,
              child: Text(
                isBangla
                    ? 'এই সময়কালে কোনো দৈনিক আয় রেকর্ড হয়নি'
                    : 'No daily income recorded for this period',
                style: AppTypography.bodyRegularBengali.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            )
          else if (daily.length > 7)
            SizedBox(
              height: 140,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: daily
                      .map((d) => SizedBox(width: 52, child: buildBar(d)))
                      .toList(),
                ),
              ),
            )
          else
            SizedBox(
              height: 140,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: daily.map((d) => Expanded(child: buildBar(d))).toList(),
              ),
            ),
        ],
      ),
    );
  }

  String _formatDailyLabel(String rawDay) {
    final dt = DateTime.tryParse(rawDay);
    if (dt != null) {
      final d = dt.day.toString().padLeft(2, '0');
      final m = dt.month.toString().padLeft(2, '0');
      return '$d/$m';
    }
    return rawDay;
  }

  /// Histogram 2: Hourly Orders Volume
  Widget _buildHourlyOrdersHistogram(bool isBangla, List<HourlyStat> hourly) {
    return _buildHistogram(
      title: isBangla ? 'ঘণ্টা প্রতি অর্ডার' : 'Hourly Orders',
      emptyMessage: isBangla
          ? 'এই সময়কালে কোনো অর্ডার সম্পন্ন হয়নি'
          : 'No orders recorded for this period',
      isBangla: isBangla,
      hourly: hourly,
      getValue: (h) => h.orders.toDouble(),
      formatValue: (h) => '${h.orders}',
      valueColor: const Color(0xFF1D4ED8),
      gradientColors: const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
    );
  }

  Widget _buildHistogram({
    required String title,
    required String emptyMessage,
    required bool isBangla,
    required List<HourlyStat> hourly,
    required double Function(HourlyStat) getValue,
    required String Function(HourlyStat) formatValue,
    required Color valueColor,
    required List<Color> gradientColors,
  }) {
    final maxValue = hourly.fold<double>(
      0.0,
      (max, e) => getValue(e) > max ? getValue(e) : max,
    );

    Widget buildBar(HourlyStat h) {
      final val = getValue(h);
      final double ratio = maxValue > 0 ? (val / maxValue) : 0.0;
      final double barHeight = (ratio * 80).clamp(6.0, 80.0);

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                formatValue(h),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: valueColor,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: hourly.length > 10 ? 22 : null,
              height: barHeight,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradientColors,
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                isBangla ? h.hourLabelBn : h.hourLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: isBangla ? 'HindSiliguri' : 'PlusJakartaSans',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (hourly.isEmpty)
            Container(
              height: 120,
              alignment: Alignment.center,
              child: Text(
                emptyMessage,
                style: AppTypography.bodyRegularBengali.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            )
          else if (hourly.length > 10)
            SizedBox(
              height: 140,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: hourly
                      .map((h) => SizedBox(width: 44, child: buildBar(h)))
                      .toList(),
                ),
              ),
            )
          else
            SizedBox(
              height: 140,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children:
                    hourly.map((h) => Expanded(child: buildBar(h))).toList(),
              ),
            ),
        ],
      ),
    );
  }

  String _formatCompactBdt(double amount) {
    return CurrencyFormatter.formatBDTCompact(amount);
  }
}

class _KpiData {
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color accentColor;
  final Color bgColor;
  final VoidCallback? onTap;

  const _KpiData({
    required this.title,
    required this.value,
    this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.bgColor,
    this.onTap,
  });
}
