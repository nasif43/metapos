import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/user_error_message.dart';
import '../data/models/dashboard_model.dart';
import '../data/remote/odoo_dashboard_service.dart';
import 'auth_provider.dart';

/// Computes `(dateFrom, dateTo)` in `'yyyy-MM-dd'` for [preset] using `Asia/Dhaka` (UTC+6)
/// calendar boundaries so day cutoffs do not drift on non-BD devices/CI.
(String, String) dhakaDateRangeForPreset(
  DashboardPeriodPreset preset, {
  DateTime? nowUtc,
}) {
  final dhakaNow = (nowUtc ?? DateTime.now().toUtc()).add(const Duration(hours: 6));
  final today = DateTime.utc(dhakaNow.year, dhakaNow.month, dhakaNow.day);

  late final DateTime from;
  late final DateTime to;

  switch (preset) {
    case DashboardPeriodPreset.today:
      from = today;
      to = today;
    case DashboardPeriodPreset.yesterday:
      final yesterday = DateTime.utc(today.year, today.month, today.day - 1);
      from = yesterday;
      to = yesterday;
    case DashboardPeriodPreset.sevenDays:
    case DashboardPeriodPreset.custom:
      from = DateTime.utc(today.year, today.month, today.day - 6);
      to = today;
    case DashboardPeriodPreset.thirtyDays:
      from = DateTime.utc(today.year, today.month, today.day - 29);
      to = today;
    case DashboardPeriodPreset.thisMonth:
      from = DateTime.utc(today.year, today.month, 1);
      to = today;
    case DashboardPeriodPreset.thisYear:
      from = DateTime.utc(today.year, 1, 1);
      to = today;
  }

  return (_formatDate(from), _formatDate(to));
}

String _formatDate(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// State representation for live POS dashboard metrics, filters, and sold books.
class DashboardState {
  final DashboardModel data;
  final bool isLoading;
  final String? errorMessage;
  final DateTime? lastFetched;
  final String? lastQueryKey;
  final String? lastSoldBooksQueryKey;
  final DashboardPeriodPreset preset;
  final String dateFrom;
  final String dateTo;
  final List<int> selectedConfigIds;
  final List<DashboardCounterOption> availableCounters;
  final List<SoldBookItem> soldBooks;
  final bool isLoadingSoldBooks;

  DashboardState({
    required this.data,
    this.isLoading = false,
    this.errorMessage,
    this.lastFetched,
    this.lastQueryKey,
    this.lastSoldBooksQueryKey,
    this.preset = DashboardPeriodPreset.sevenDays,
    String? dateFrom,
    String? dateTo,
    this.selectedConfigIds = const [],
    this.availableCounters = const [],
    this.soldBooks = const [],
    this.isLoadingSoldBooks = false,
  })  : dateFrom = dateFrom ?? dhakaDateRangeForPreset(preset).$1,
        dateTo = dateTo ?? dhakaDateRangeForPreset(preset).$2;

  DashboardState copyWith({
    DashboardModel? data,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    DateTime? lastFetched,
    bool clearLastFetched = false,
    String? lastQueryKey,
    bool clearLastQueryKey = false,
    String? lastSoldBooksQueryKey,
    bool clearLastSoldBooksQueryKey = false,
    DashboardPeriodPreset? preset,
    String? dateFrom,
    String? dateTo,
    List<int>? selectedConfigIds,
    List<DashboardCounterOption>? availableCounters,
    List<SoldBookItem>? soldBooks,
    bool? isLoadingSoldBooks,
  }) {
    return DashboardState(
      data: data ?? this.data,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lastFetched: clearLastFetched ? null : (lastFetched ?? this.lastFetched),
      lastQueryKey: clearLastQueryKey ? null : (lastQueryKey ?? this.lastQueryKey),
      lastSoldBooksQueryKey: clearLastSoldBooksQueryKey
          ? null
          : (lastSoldBooksQueryKey ?? this.lastSoldBooksQueryKey),
      preset: preset ?? this.preset,
      dateFrom: dateFrom ?? this.dateFrom,
      dateTo: dateTo ?? this.dateTo,
      selectedConfigIds: selectedConfigIds ?? this.selectedConfigIds,
      availableCounters: availableCounters ?? this.availableCounters,
      soldBooks: soldBooks ?? this.soldBooks,
      isLoadingSoldBooks: isLoadingSoldBooks ?? this.isLoadingSoldBooks,
    );
  }
}

/// Provider for remote Odoo dashboard service.
final dashboardServiceProvider = Provider<OdooDashboardService>((ref) {
  final client = ref.watch(jsonRpcClientProvider);
  return OdooDashboardService(client: client);
});

/// State notifier managing live POS dashboard KPIs, filters, and sold books report.
class DashboardNotifier extends StateNotifier<DashboardState> {
  final OdooDashboardService dashboardService;

  int _dashboardRequestSeq = 0;
  int _soldBooksRequestSeq = 0;

  DashboardNotifier({required this.dashboardService})
      : super(DashboardState(data: DashboardModel.empty())) {
    fetchDashboard();
  }

  static String _buildQueryKey(
    String dateFrom,
    String dateTo,
    List<int> configIds,
  ) {
    final sorted = List<int>.from(configIds)..sort();
    return '$dateFrom|$dateTo|${sorted.join(",")}';
  }

  /// Fetches live dashboard data from Odoo 19 backend for the active filter state.
  Future<void> fetchDashboard({bool forceRefresh = false}) async {
    final queryKey = _buildQueryKey(
      state.dateFrom,
      state.dateTo,
      state.selectedConfigIds,
    );

    // Skip redundant remote fetch if data for the exact same filter key is fresh (< 2 mins)
    if (!forceRefresh &&
        state.lastFetched != null &&
        state.lastQueryKey == queryKey) {
      final elapsed = DateTime.now().difference(state.lastFetched!);
      if (elapsed < const Duration(minutes: 2)) {
        return;
      }
    }

    final int requestSeq = ++_dashboardRequestSeq;
    final reqDateFrom = state.dateFrom;
    final reqDateTo = state.dateTo;
    final reqConfigIds = List<int>.from(state.selectedConfigIds);
    final shouldFetchFilters = state.availableCounters.isEmpty || forceRefresh;

    state = state.copyWith(isLoading: true, clearError: true);

    final Future<DashboardFilters?> filtersFuture = shouldFetchFilters
        ? dashboardService
            .fetchDashboardFilters()
            .then<DashboardFilters?>((v) => v, onError: (_) => null)
        : Future<DashboardFilters?>.value(null);

    try {
      final dashboard = await dashboardService.fetchDashboardData(
        dateFrom: reqDateFrom,
        dateTo: reqDateTo,
        configIds: reqConfigIds,
      );
      final filters = await filtersFuture;

      if (requestSeq != _dashboardRequestSeq) return;

      final nextCounters = (filters != null && filters.configs.isNotEmpty)
          ? filters.configs
          : state.availableCounters;

      state = state.copyWith(
        data: dashboard,
        isLoading: false,
        clearError: true,
        lastFetched: DateTime.now(),
        lastQueryKey: queryKey,
        availableCounters: nextCounters,
      );
    } catch (e) {
      if (requestSeq != _dashboardRequestSeq) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: UserErrorMessage.format(e),
      );
    }
  }

  /// Applies a desktop period preset and fetches fresh dashboard metrics.
  Future<void> setPreset(DashboardPeriodPreset preset) async {
    _soldBooksRequestSeq++;
    if (preset == DashboardPeriodPreset.custom) {
      state = state.copyWith(
        preset: DashboardPeriodPreset.custom,
        soldBooks: const [],
        isLoadingSoldBooks: false,
        clearLastSoldBooksQueryKey: true,
      );
      return;
    }

    final (from, to) = dhakaDateRangeForPreset(preset);
    state = state.copyWith(
      preset: preset,
      dateFrom: from,
      dateTo: to,
      soldBooks: const [],
      isLoadingSoldBooks: false,
      clearLastSoldBooksQueryKey: true,
    );
    await fetchDashboard(forceRefresh: true);
  }

  /// Applies a custom `'yyyy-MM-dd'` date range and fetches fresh dashboard metrics.
  Future<void> setCustomDateRange(String dateFrom, String dateTo) async {
    _soldBooksRequestSeq++;
    final effectiveFrom = dateFrom.compareTo(dateTo) <= 0 ? dateFrom : dateTo;
    final effectiveTo = dateFrom.compareTo(dateTo) <= 0 ? dateTo : dateFrom;

    state = state.copyWith(
      preset: DashboardPeriodPreset.custom,
      dateFrom: effectiveFrom,
      dateTo: effectiveTo,
      soldBooks: const [],
      isLoadingSoldBooks: false,
      clearLastSoldBooksQueryKey: true,
    );
    await fetchDashboard(forceRefresh: true);
  }

  /// Toggles selection of a single POS counter [configId] and fetches fresh metrics.
  Future<void> toggleConfig(int configId) async {
    _soldBooksRequestSeq++;
    final next = Set<int>.from(state.selectedConfigIds);
    if (next.contains(configId)) {
      next.remove(configId);
    } else {
      next.add(configId);
    }
    final normalized = List<int>.unmodifiable(next.toList()..sort());
    state = state.copyWith(
      selectedConfigIds: normalized,
      soldBooks: const [],
      isLoadingSoldBooks: false,
      clearLastSoldBooksQueryKey: true,
    );
    await fetchDashboard(forceRefresh: true);
  }

  /// Clears counter selection (selects All Counters) and fetches fresh metrics.
  Future<void> clearConfigs() async {
    _soldBooksRequestSeq++;
    state = state.copyWith(
      selectedConfigIds: const [],
      soldBooks: const [],
      isLoadingSoldBooks: false,
      clearLastSoldBooksQueryKey: true,
    );
    await fetchDashboard(forceRefresh: true);
  }

  /// Replaces the selected POS counter IDs and fetches fresh metrics.
  Future<void> setSelectedConfigs(List<int> configIds) async {
    _soldBooksRequestSeq++;
    final normalized = List<int>.unmodifiable(configIds.toSet().toList()..sort());
    state = state.copyWith(
      selectedConfigIds: normalized,
      soldBooks: const [],
      isLoadingSoldBooks: false,
      clearLastSoldBooksQueryKey: true,
    );
    await fetchDashboard(forceRefresh: true);
  }

  /// Loads the full itemized sold book list for the active period and counter filter.
  Future<List<SoldBookItem>> loadSoldBooks({bool forceRefresh = false}) async {
    final queryKey = _buildQueryKey(
      state.dateFrom,
      state.dateTo,
      state.selectedConfigIds,
    );

    if (!forceRefresh &&
        state.lastSoldBooksQueryKey == queryKey &&
        state.soldBooks.isNotEmpty) {
      return state.soldBooks;
    }

    final int requestSeq = ++_soldBooksRequestSeq;
    final reqDateFrom = state.dateFrom;
    final reqDateTo = state.dateTo;
    final reqConfigIds = List<int>.from(state.selectedConfigIds);

    state = state.copyWith(isLoadingSoldBooks: true);

    try {
      var items = await dashboardService.fetchSoldBooksReport(
        dateFrom: reqDateFrom,
        dateTo: reqDateTo,
        configIds: reqConfigIds,
      );

      if (requestSeq != _soldBooksRequestSeq) return state.soldBooks;

      if (items.isEmpty && state.data.topTitles.isNotEmpty) {
        items = _fallbackFromTopTitles();
      }

      state = state.copyWith(
        soldBooks: items,
        isLoadingSoldBooks: false,
        lastSoldBooksQueryKey: queryKey,
      );
      return items;
    } catch (_) {
      if (requestSeq != _soldBooksRequestSeq) return state.soldBooks;
      final fallback = _fallbackFromTopTitles();
      state = state.copyWith(
        soldBooks: fallback,
        isLoadingSoldBooks: false,
        lastSoldBooksQueryKey: fallback.isNotEmpty ? queryKey : null,
      );
      return fallback;
    }
  }

  List<SoldBookItem> _fallbackFromTopTitles() {
    return state.data.topTitles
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

  /// Clears cached dashboard and sold books keys so the next fetch hits Odoo.
  void invalidateCache() {
    _soldBooksRequestSeq++;
    state = state.copyWith(
      clearLastFetched: true,
      clearLastQueryKey: true,
      clearLastSoldBooksQueryKey: true,
      soldBooks: const [],
      isLoadingSoldBooks: false,
    );
  }
}

/// Main dashboard provider.
final dashboardProvider =
    StateNotifierProvider<DashboardNotifier, DashboardState>((ref) {
  final service = ref.watch(dashboardServiceProvider);
  return DashboardNotifier(dashboardService: service);
});
