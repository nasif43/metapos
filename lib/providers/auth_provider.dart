import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/user_error_message.dart';
import '../data/local/database_helper.dart';
import '../data/remote/json_rpc_client.dart';
import '../data/remote/odoo_auth_service.dart';

export '../data/remote/odoo_auth_service.dart' show DatabaseDiscoveryResult;

/// Persisted connection, login, & web store context loaded from local storage.
class PersistedLoginSettings {
  final String? serverUrl;
  final String? dbName;
  final String? username;
  final String? password;
  final bool saveLoginInfo;
  final String? companyName;

  const PersistedLoginSettings({
    this.serverUrl,
    this.dbName,
    this.username,
    this.password,
    this.saveLoginInfo = true,
    this.companyName,
  });
}

/// State representation for authentication and current POS session context.
class AuthSessionState {
  final bool isAuthenticated;
  final String? sessionId;
  final int? userId;
  final String? userName;
  final String? companyName;
  final int? activeConfigId;
  final int? activeSessionId;
  final String? sessionState;
  final bool isOfflineMode;
  final String? errorMessage;
  final bool isLoading;

  const AuthSessionState({
    this.isAuthenticated = false,
    this.sessionId,
    this.userId,
    this.userName,
    this.companyName,
    this.activeConfigId,
    this.activeSessionId,
    this.sessionState,
    this.isOfflineMode = false,
    this.errorMessage,
    this.isLoading = false,
  });

  AuthSessionState copyWith({
    bool? isAuthenticated,
    String? sessionId,
    int? userId,
    String? userName,
    String? companyName,
    int? activeConfigId,
    int? activeSessionId,
    String? sessionState,
    bool? isOfflineMode,
    String? errorMessage,
    bool? isLoading,
  }) {
    return AuthSessionState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      sessionId: sessionId ?? this.sessionId,
      userId: userId ?? this.userId,
      userName: userName ?? this.userName,
      companyName: companyName ?? this.companyName,
      activeConfigId: activeConfigId ?? this.activeConfigId,
      activeSessionId: activeSessionId ?? this.activeSessionId,
      sessionState: sessionState ?? this.sessionState,
      isOfflineMode: isOfflineMode ?? this.isOfflineMode,
      errorMessage: errorMessage,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

/// Provider for shared Odoo JSON-RPC client initialized with the default server URI.
final jsonRpcClientProvider = Provider<OdooJsonRpcClient>((ref) {
  return OdooJsonRpcClient(baseUrl: 'https://zskm.metaposbd.com');
});

/// Provider for Odoo authentication remote service.
final authServiceProvider = Provider<OdooAuthService>((ref) {
  final client = ref.watch(jsonRpcClientProvider);
  return OdooAuthService(client: client);
});

/// State notifier managing user authentication and active register session.
class AuthSessionNotifier extends StateNotifier<AuthSessionState> {
  final OdooAuthService authService;
  final DatabaseHelper _dbHelper;

  AuthSessionNotifier({
    required this.authService,
    DatabaseHelper? dbHelper,
  })  : _dbHelper = dbHelper ?? DatabaseHelper(),
        super(const AuthSessionState());

  /// Loads saved server URL, database name, optional saved credentials, and web store name from SQLite.
  Future<PersistedLoginSettings> loadPersistedLoginSettings() async {
    final results = await Future.wait([
      _dbHelper.getSetting('login_server_url'),
      _dbHelper.getSetting('login_db_name'),
      _dbHelper.getSetting('login_username'),
      _dbHelper.getSetting('login_password'),
      _dbHelper.getSetting('login_save_info'),
      _dbHelper.getSetting('cached_store_name'),
    ]);

    final serverUrl = results[0];
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      authService.client.setBaseUrl(serverUrl.trim());
    }

    final saveLoginRaw = results[4];
    final saveLoginInfo = saveLoginRaw == null ? true : saveLoginRaw == 'true';

    return PersistedLoginSettings(
      serverUrl: serverUrl,
      dbName: results[1],
      username: saveLoginInfo ? results[2] : null,
      password: saveLoginInfo ? results[3] : null,
      saveLoginInfo: saveLoginInfo,
      companyName: results[5],
    );
  }

  /// Clears saved login credentials immediately (when user turns off Save Login Info).
  Future<void> clearSavedCredentials() async {
    await Future.wait([
      _dbHelper.setSetting('login_username', null),
      _dbHelper.setSetting('login_password', null),
      _dbHelper.setSetting('login_save_info', 'false'),
    ]);
  }

  /// Updates Odoo server URL and database name in SQLite and on the JSON-RPC client.
  Future<void> saveServerAndDbSettings({
    required String serverUrl,
    required String dbName,
  }) async {
    final cleanServer = serverUrl.trim();
    final cleanDb = dbName.trim();
    if (cleanServer.isNotEmpty) {
      authService.client.setBaseUrl(cleanServer);
      await _dbHelper.setSetting('login_server_url', cleanServer);
    }
    if (cleanDb.isNotEmpty) {
      await _dbHelper.setSetting('login_db_name', cleanDb);
    }
  }

  /// Persists last working server, DB, web company name, and credentials (only when [saveLoginInfo] is true).
  Future<void> saveLoginContext({
    required String serverUrl,
    required String dbName,
    String? username,
    String? password,
    bool saveLoginInfo = false,
    String? companyName,
  }) async {
    await Future.wait([
      _dbHelper.setSetting('login_server_url', serverUrl.trim()),
      _dbHelper.setSetting('login_db_name', dbName.trim()),
      _dbHelper.setSetting('login_save_info', saveLoginInfo ? 'true' : 'false'),
      _dbHelper.setSetting(
        'login_username',
        saveLoginInfo && username != null && username.trim().isNotEmpty
            ? username.trim()
            : null,
      ),
      _dbHelper.setSetting(
        'login_password',
        saveLoginInfo && password != null && password.isNotEmpty
            ? password
            : null,
      ),
      if (companyName != null && companyName.isNotEmpty)
        _dbHelper.setSetting('cached_store_name', companyName),
    ]);
  }

  /// Normalizes user-entered server URIs (adds `https://` when omitted).
  static String normalizeServerUrl(String rawUrl) =>
      OdooAuthService.normalizeServerUrl(rawUrl);

  /// Discovers available databases for [serverUrl].
  Future<DatabaseDiscoveryResult> fetchAvailableDatabases(
    String serverUrl, {
    String? candidateDb,
  }) async {
    return await authService.fetchDatabases(
      serverUrl,
      candidateDb: candidateDb,
    );
  }

  /// Authenticates user against Odoo backend.
  Future<bool> login({
    required String baseUrl,
    required String db,
    required String login,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final info = await authService.authenticate(
        baseUrl: baseUrl,
        db: db,
        login: login,
        password: password,
      );

      final uid = (info['uid'] as num?)?.toInt();
      final name = (info['name'] ?? info['username']) as String?;
      final companyName = _extractCompanyName(info);
      final sessionCookie = authService.client.sessionId;

      state = state.copyWith(
        isAuthenticated: true,
        sessionId: sessionCookie,
        userId: uid,
        userName: name,
        companyName: companyName,
        isLoading: false,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isAuthenticated: false,
        isLoading: false,
        errorMessage: UserErrorMessage.format(e),
      );
      return false;
    }
  }

  /// Logs out of session and clears credentials.
  Future<void> logout() async {
    state = state.copyWith(isLoading: true);
    try {
      await authService.destroySession();
    } catch (_) {}
    state = const AuthSessionState();
  }

  /// Sets the active POS register config ID.
  void setActiveConfig(int configId) {
    state = state.copyWith(activeConfigId: configId);
  }

  /// Sets active session ID and state ('opened', 'opening_control', etc.).
  void setActiveSession(int? sessionId, String? sessionState) {
    state = state.copyWith(
      activeSessionId: sessionId,
      sessionState: sessionState,
    );
  }

  /// Toggles offline selling mode.
  void toggleOfflineMode([bool? forceValue]) {
    final newValue = forceValue ?? !state.isOfflineMode;
    state = state.copyWith(isOfflineMode: newValue);
  }

  /// Validates session cookie via `/web/session/get_session_info`.
  Future<bool> checkSession() async {
    try {
      final info = await authService.getSessionInfo();
      final uid = (info['uid'] as num?)?.toInt();
      if (uid != null) {
        state = state.copyWith(
          isAuthenticated: true,
          userId: uid,
          userName: (info['name'] ?? info['username']) as String?,
          companyName: _extractCompanyName(info),
        );
        return true;
      }
      return false;
    } catch (_) {
      state = state.copyWith(isAuthenticated: false);
      return false;
    }
  }

  static String? _extractCompanyName(Map<String, dynamic> info) {
    final userCompanies = info['user_companies'];
    if (userCompanies is! Map) return null;
    final currentId = userCompanies['current_company']?.toString();
    final allowed = userCompanies['allowed_companies'];
    if (allowed is Map) {
      final entry = currentId != null ? allowed[currentId] : null;
      if (entry is Map && entry['name'] is String && (entry['name'] as String).isNotEmpty) {
        return entry['name'] as String;
      }
      for (final value in allowed.values) {
        if (value is Map && value['name'] is String && (value['name'] as String).isNotEmpty) {
          return value['name'] as String;
        }
      }
    }
    return null;
  }
}

/// Global provider for AuthSession state and actions.
final authSessionProvider =
    StateNotifierProvider<AuthSessionNotifier, AuthSessionState>((ref) {
  final authService = ref.watch(authServiceProvider);
  return AuthSessionNotifier(authService: authService);
});
