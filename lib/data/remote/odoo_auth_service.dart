import 'json_rpc_client.dart';

/// Result returned when querying available Odoo databases on a server URI.
class DatabaseDiscoveryResult {
  final String normalizedUrl;
  final List<String> databases;
  final bool listingRestricted;

  const DatabaseDiscoveryResult({
    required this.normalizedUrl,
    required this.databases,
    this.listingRestricted = false,
  });
}

/// Service managing Odoo user authentication, DB discovery, and session lifecycle.
class OdooAuthService {
  final OdooJsonRpcClient client;

  OdooAuthService({required this.client});

  /// Normalizes user-entered server URIs (adds `https://` when omitted).
  static String normalizeServerUrl(String rawUrl) {
    var trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Queries available databases for [serverUrl].
  ///
  /// Tries `/web/database/list`, falls back to `/jsonrpc` (`db.list`), and if
  /// the server restricts listing (`list_db = False`), probes subdomain/candidate DB names.
  Future<DatabaseDiscoveryResult> fetchDatabases(
    String serverUrl, {
    String? candidateDb,
  }) async {
    final normalized = normalizeServerUrl(serverUrl);
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const OdooUserException(message: 'Invalid server URL.');
    }

    client.setBaseUrl(normalized);

    Object? lastError;
    bool reachedServer = false;

    // 1. Standard Odoo database list endpoint (/web/database/list)
    try {
      final res = await client.call(
        '/web/database/list',
        const {},
        timeout: const Duration(seconds: 12),
      );
      reachedServer = true;
      if (res is List) {
        final dbs = res.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
        return DatabaseDiscoveryResult(
          normalizedUrl: normalized,
          databases: dbs,
          listingRestricted: false,
        );
      }
    } catch (e) {
      lastError = e;
      if (e is OdooServerException && e.httpStatusCode != null) {
        reachedServer = true;
      }
    }

    // 2. Legacy / JSON-RPC db.list endpoint (/jsonrpc)
    try {
      final res = await client.call(
        '/jsonrpc',
        const {
          'service': 'db',
          'method': 'list',
          'args': <dynamic>[],
        },
        timeout: const Duration(seconds: 12),
      );
      reachedServer = true;
      if (res is List) {
        final dbs = res.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
        return DatabaseDiscoveryResult(
          normalizedUrl: normalized,
          databases: dbs,
          listingRestricted: false,
        );
      }
    } catch (e) {
      lastError = e;
      if (e is OdooAccessDeniedException ||
          (e is OdooServerException && e.httpStatusCode != null)) {
        reachedServer = true;
      }
    }

    // 3. Server likely restricts list_db (SaaS / dbfilter). Probe subdomain/candidate DBs.
    final candidates = <String>[];
    if (candidateDb != null && candidateDb.trim().isNotEmpty) {
      candidates.add(candidateDb.trim());
    }
    final hostParts = uri.host.split('.');
    if (hostParts.length >= 2 &&
        hostParts.first.isNotEmpty &&
        hostParts.first != 'www' &&
        !candidates.contains(hostParts.first)) {
      candidates.add(hostParts.first);
    }

    if (!reachedServer && candidates.isEmpty && lastError != null) {
      throw lastError;
    }

    final discovered = <String>[];
    for (final db in candidates) {
      final exists = await _probeDatabaseExists(db);
      reachedServer = true;
      if (exists) {
        discovered.add(db);
      }
    }

    if (!reachedServer && lastError != null) {
      throw lastError;
    }

    return DatabaseDiscoveryResult(
      normalizedUrl: normalized,
      databases: discovered,
      listingRestricted: true,
    );
  }

  /// Probes whether [dbName] exists on the active server by distinguishing
  /// `AccessDenied` (DB exists, dummy creds rejected) from `Database not found`.
  Future<bool> _probeDatabaseExists(String dbName) async {
    try {
      await client.call(
        '/web/session/authenticate',
        {
          'db': dbName,
          'login': '__metapos_db_probe__',
          'password': '__metapos_db_probe__',
        },
        timeout: const Duration(seconds: 10),
      );
      return true;
    } on OdooAccessDeniedException {
      return true;
    } on OdooServerException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('access denied')) return true;
      if (msg.contains('database not found')) return false;
      rethrow;
    } catch (_) {
      return false;
    }
  }

  /// Authenticates user against Odoo via `/web/session/authenticate`.
  ///
  /// Automatically stores the returned `session_id` cookie in [client]
  /// and returns user profile, company, and currency metadata.
  Future<Map<String, dynamic>> authenticate({
    required String baseUrl,
    required String db,
    required String login,
    required String password,
  }) async {
    client.setBaseUrl(baseUrl);

    final params = {
      'db': db,
      'login': login,
      'password': password,
    };

    final result = await client.call('/web/session/authenticate', params);
    if (result is Map<String, dynamic>) {
      return result;
    }
    return {'result': result};
  }

  /// Verifies if the current session cookie is valid and returns user context.
  ///
  /// Throws [OdooSessionExpiredException] if session cookie is invalid or expired.
  Future<Map<String, dynamic>> getSessionInfo() async {
    final result = await client.call('/web/session/get_session_info', {});
    if (result is Map<String, dynamic>) {
      return result;
    }
    return {'result': result};
  }

  /// Invalidates the active session on Odoo and clears local session cookie.
  Future<void> destroySession() async {
    try {
      await client.call('/web/session/destroy', {});
    } finally {
      client.setSessionId(null);
    }
  }
}
