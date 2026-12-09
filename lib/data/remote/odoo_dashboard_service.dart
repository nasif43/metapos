import '../models/dashboard_model.dart';
import 'json_rpc_client.dart';

/// Remote service for retrieving real-time POS dashboard analytics from Odoo 19 `book.fair.dashboard`.
class OdooDashboardService {
  final OdooJsonRpcClient client;

  OdooDashboardService({required this.client});

  /// Fetches available POS counter filters and currency metadata from `book.fair.dashboard.get_filters`.
  /// Falls back to `pos.config.search_read` if `get_filters` is unavailable.
  Future<DashboardFilters> fetchDashboardFilters() async {
    try {
      final result = await client.executeCall(
        'book.fair.dashboard',
        'get_filters',
        [],
        {},
      );
      if (result is Map) {
        return DashboardFilters.fromJson(Map<String, dynamic>.from(result));
      }
    } catch (_) {
      // Fall back to pos.config.search_read below
    }

    try {
      final configsResult = await client.executeCall(
        'pos.config',
        'search_read',
        [[]],
        {
          'fields': ['id', 'name'],
        },
      );
      if (configsResult is List) {
        final configs = configsResult
            .whereType<Map>()
            .map((item) =>
                DashboardCounterOption.fromJson(Map<String, dynamic>.from(item)))
            .where((c) => c.id > 0 && c.name.isNotEmpty)
            .toList();
        return DashboardFilters(configs: configs);
      }
    } catch (_) {
      // Return empty filters gracefully
    }

    return const DashboardFilters();
  }

  /// Fetches live dashboard KPIs, daily/hourly histogram buckets, and sales metrics.
  Future<DashboardModel> fetchDashboardData({
    String? dateFrom,
    String? dateTo,
    List<int>? configIds,
  }) async {
    final Map<String, dynamic> kwargs = {};
    if (dateFrom != null) kwargs['date_from'] = dateFrom;
    if (dateTo != null) kwargs['date_to'] = dateTo;
    if (configIds != null) kwargs['config_ids'] = configIds;

    final result = await client.executeCall(
      'book.fair.dashboard',
      'get_dashboard_data',
      [],
      kwargs,
    );

    if (result is Map) {
      return DashboardModel.fromJson(Map<String, dynamic>.from(result));
    }
    return DashboardModel.empty();
  }

  /// Fetches full itemized sold book quantities & totals from Odoo 19 `book.sale.report`.
  ///
  /// Uses `Asia/Dhaka` (UTC+6) day boundaries matching desktop `book_fair_pos`,
  /// filters to `['is_book', '=', true]` and optional `['config_id', 'in', configIds]`,
  /// excludes `product_tmpl_id == false` and net `qty <= 0`, and sorts descending
  /// by `qty` then `revenue`.
  Future<List<SoldBookItem>> fetchSoldBooksReport({
    required String dateFrom,
    required String dateTo,
    List<int>? configIds,
  }) async {
    final fromDate = _parseDateOnly(dateFrom);
    final toDate = _parseDateOnly(dateTo);

    final utcFrom = DateTime.utc(fromDate.year, fromDate.month, fromDate.day)
        .subtract(const Duration(hours: 6));
    final utcTo = DateTime.utc(toDate.year, toDate.month, toDate.day + 1)
        .subtract(const Duration(hours: 6));

    final List<dynamic> domain = [
      ['date', '>=', _formatOdooUtc(utcFrom)],
      ['date', '<', _formatOdooUtc(utcTo)],
      ['is_book', '=', true],
    ];
    if (configIds != null && configIds.isNotEmpty) {
      domain.add(['config_id', 'in', configIds]);
    }

    final result = await client.executeCall(
      'book.sale.report',
      'formatted_read_group',
      [domain],
      {
        'groupby': ['product_tmpl_id'],
        'aggregates': ['qty:sum', 'price_total:sum'],
      },
    );

    if (result is! List) {
      return const [];
    }

    final List<SoldBookItem> items = [];
    for (final row in result) {
      if (row is! Map) continue;
      final rawTmpl = row['product_tmpl_id'];
      if (rawTmpl == false || rawTmpl == null) continue;

      final item =
          SoldBookItem.fromFormattedReadGroup(Map<String, dynamic>.from(row));
      if (item.productTmplId <= 0 || item.name.isEmpty || item.qty <= 0) {
        continue;
      }
      items.add(item);
    }

    items.sort((a, b) {
      final qtyCmp = b.qty.compareTo(a.qty);
      if (qtyCmp != 0) return qtyCmp;
      return b.revenue.compareTo(a.revenue);
    });

    return items;
  }

  /// Calls Odoo 19 native `report.point_of_sale.report_saledetails.get_sale_details`
  /// to fetch real-time session sales figures, payment methods, and product totals.
  Future<Map<String, dynamic>> fetchSessionSaleDetails(int sessionId) async {
    try {
      final result = await client.executeCall(
        'report.point_of_sale.report_saledetails',
        'get_sale_details',
        [],
        {'session_ids': [sessionId]},
      );
      if (result is Map<String, dynamic>) {
        return result;
      }
    } catch (_) {
      // Return empty map on network or RPC errors
    }
    return {};
  }

  static DateTime _parseDateOnly(String dateStr) {
    final parts = dateStr.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y != null && m != null && d != null) {
        return DateTime.utc(y, m, d);
      }
    }
    final parsed = DateTime.tryParse(dateStr);
    if (parsed != null) {
      return DateTime.utc(parsed.year, parsed.month, parsed.day);
    }
    final dhakaNow = DateTime.now().toUtc().add(const Duration(hours: 6));
    return DateTime.utc(dhakaNow.year, dhakaNow.month, dhakaNow.day);
  }

  static String _formatOdooUtc(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm:$ss';
  }
}
