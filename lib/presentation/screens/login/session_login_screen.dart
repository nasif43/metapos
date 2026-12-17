import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/user_error_message.dart';
import '../../../data/models/pos_config_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/catalog_provider.dart';
import '../../../providers/connectivity_provider.dart';
import '../../../providers/dashboard_provider.dart';
import '../../../providers/session_provider.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/language_toggle_button.dart';

/// Screen 1: SessionLoginScreen (`/login`)
///
/// Simplified login featuring:
/// - Username + Password
/// - Dynamic Book Store (`pos.config`) selection fetched from Odoo Web (zero hardcoded fallback names)
/// - Hidden Server URL & Database settings revealed only after tapping the header/logo 5 times
class SessionLoginScreen extends ConsumerStatefulWidget {
  const SessionLoginScreen({super.key});

  @override
  ConsumerState<SessionLoginScreen> createState() => _SessionLoginScreenState();
}

class _SessionLoginScreenState extends ConsumerState<SessionLoginScreen> {
  static const String _defaultServerUrl = 'https://demostore.metaposbd.com';
  static const String _defaultDbName = 'demostore';

  final _formKey = GlobalKey<FormState>();

  final _serverController = TextEditingController(text: _defaultServerUrl);
  final _dbController = TextEditingController(text: _defaultDbName);
  final _usernameController = TextEditingController(text: 'admin');
  final _passwordController = TextEditingController(text: 'admin');

  bool _obscurePassword = true;
  int? _selectedConfigId;
  bool _hasExplicitStorePick = false;
  String? _cachedStoreName;
  bool _isLoggingIn = false;
  bool _isLoadingStores = false;

  // 5-tap secret gesture state for Server URL & DB Connection dialog
  int _secretTapCount = 0;
  DateTime? _lastSecretTapAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restorePersistedLoginContext();
    });
  }

  @override
  void dispose() {
    _serverController.dispose();
    _dbController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _restorePersistedLoginContext() async {
    try {
      final saved = await ref
          .read(authSessionProvider.notifier)
          .loadPersistedLoginSettings();

      if (!mounted) return;

      final savedServer = saved.serverUrl;
      final savedDb = saved.dbName;
      final savedStoreName = saved.companyName;

      if (savedServer != null && savedServer.trim().isNotEmpty) {
        _serverController.text = savedServer.trim();
      }
      if (savedDb != null && savedDb.trim().isNotEmpty) {
        _dbController.text = savedDb.trim();
      }

      final hydratedConfigId =
          await ref.read(sessionProvider.notifier).hydrateCachedConfigs();
      if (!mounted) return;

      final sessionState = ref.read(sessionProvider);
      final initialConfigId =
          hydratedConfigId ?? sessionState.selectedConfig?.id;
      if (initialConfigId != null) {
        _hasExplicitStorePick = true;
      }

      setState(() {
        _selectedConfigId = initialConfigId;
        _cachedStoreName = (savedStoreName != null && savedStoreName.isNotEmpty)
            ? savedStoreName
            : ref.read(authSessionProvider).companyName;
      });

      // If already authenticated (e.g. returned to login while online), sync live stores from web
      if (ref.read(authSessionProvider).isAuthenticated &&
          ref.read(connectivityProvider)) {
        await ref.read(sessionProvider.notifier).loadConfigs();
        if (!mounted) return;
        _syncSelectedConfigFromProvider();
      }
    } catch (_) {
      // Fail safely in lightweight test environments without FFI SQLite.
    }
  }

  void _syncSelectedConfigFromProvider() {
    final configs = ref.read(sessionProvider).configs;
    if (configs.isEmpty) {
      setState(() => _selectedConfigId = null);
      return;
    }
    final stillValid = _selectedConfigId != null &&
        configs.any((c) => c.id == _selectedConfigId);
    if (!stillValid) {
      setState(() {
        _selectedConfigId =
            ref.read(sessionProvider).selectedConfig?.id ?? configs.first.id;
      });
    }
  }

  void _handleHeaderTap(bool isBangla) {
    final now = DateTime.now();
    if (_lastSecretTapAt == null ||
        now.difference(_lastSecretTapAt!) > const Duration(seconds: 2)) {
      _secretTapCount = 1;
    } else {
      _secretTapCount += 1;
    }
    _lastSecretTapAt = now;

    if (_secretTapCount >= 5) {
      _secretTapCount = 0;
      _lastSecretTapAt = null;
      _showServerConnectionDialog(isBangla);
    }
  }

  Future<void> _showServerConnectionDialog(bool isBangla) async {
    final tempServerController =
        TextEditingController(text: _serverController.text);
    final tempDbController = TextEditingController(text: _dbController.text);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.dns_rounded, color: AppColors.emerald, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isBangla ? 'সার্ভার ও ডেটাবেস সংযোগ' : 'Server & DB Connection',
                  style: AppTypography.heading2.copyWith(fontSize: 17),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('server_url_field'),
                controller: tempServerController,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: isBangla ? 'সার্ভার ঠিকানা' : 'Server URL',
                  prefixIcon: const Icon(Icons.dns_rounded),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const ValueKey('db_name_field'),
                controller: tempDbController,
                decoration: InputDecoration(
                  labelText: isBangla ? 'ডেটাবেসের নাম' : 'Database Name',
                  prefixIcon: const Icon(Icons.storage_rounded),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(isBangla ? 'বাতিল' : 'Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.emerald,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final newServer = tempServerController.text.trim();
                final newDb = tempDbController.text.trim();
                final changed = newServer != _serverController.text.trim() ||
                    newDb != _dbController.text.trim();

                if (newServer.isNotEmpty) {
                  _serverController.text = newServer;
                }
                if (newDb.isNotEmpty) {
                  _dbController.text = newDb;
                }
                await ref
                    .read(authSessionProvider.notifier)
                    .saveServerAndDbSettings(
                      serverUrl: _serverController.text,
                      dbName: _dbController.text,
                    );
                if (changed) {
                  await ref.read(sessionProvider.notifier).clearCachedConfigs();
                  if (mounted) {
                    setState(() {
                      _selectedConfigId = null;
                      _hasExplicitStorePick = false;
                      _cachedStoreName = null;
                    });
                  }
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(isBangla ? 'সংরক্ষণ' : 'Save'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      tempServerController.dispose();
      tempDbController.dispose();
    });
  }

  /// Fetches live book stores (`pos.config`) directly from Odoo Web using current credentials.
  Future<void> _fetchBookStoresFromWeb() async {
    if (_isLoadingStores || _isLoggingIn) return;
    final isBangla = ref.read(localeProvider).languageCode == 'bn';
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    if (username.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          content: Text(
            isBangla
                ? 'বুক স্টোর লোড করতে নাম ও পাসওয়ার্ড দিন।'
                : 'Enter username and password to load book stores.',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
      return;
    }

    setState(() => _isLoadingStores = true);
    try {
      final success = await ref.read(authSessionProvider.notifier).login(
            baseUrl: _serverController.text.trim(),
            db: _dbController.text.trim(),
            login: username,
            password: password,
          );
      if (!mounted) return;

      if (!success) {
        final error = ref.read(authSessionProvider).errorMessage;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surfaceDark,
            content: Text(
              error ??
                  (isBangla
                      ? 'ওয়েব থেকে বুক স্টোর আনা যায়নি।'
                      : 'Could not load book stores from web.'),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
        return;
      }

      await _persistCredentialsAndCompany();
      await ref.read(sessionProvider.notifier).loadConfigs();
      if (!mounted) return;
      _syncSelectedConfigFromProvider();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          content: Text(
            UserErrorMessage.format(e, isBangla: isBangla),
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoadingStores = false);
    }
  }

  Future<void> _persistCredentialsAndCompany() async {
    final server = _serverController.text.trim();
    final db = _dbController.text.trim();
    final company = ref.read(authSessionProvider).companyName;

    await ref.read(authSessionProvider.notifier).saveLoginContext(
          serverUrl: server,
          dbName: db,
          companyName: company,
        );

    if (mounted && company != null && company.isNotEmpty) {
      setState(() => _cachedStoreName = company);
    }
  }

  Future<int?> _pickWebBookStore(
    List<PosConfigModel> configs,
    bool isBangla,
  ) async {
    if (configs.isEmpty) return null;
    if (configs.length == 1) return configs.first.id;

    return showModalBottomSheet<int>(
      context: context,
      isDismissible: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isBangla ? 'বুক স্টোর নির্বাচন করুন' : 'Select Book Store',
                  style: AppTypography.heading2.copyWith(fontSize: 18),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  isBangla
                      ? 'ওয়েব থেকে প্রাপ্ত স্টোর তালিকা:'
                      : 'Book stores loaded from web:',
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: configs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, index) {
                      final config = configs[index];
                      final isOpened = config.currentSessionState == 'opened';
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          side: const BorderSide(color: AppColors.border),
                        ),
                        leading: const Icon(
                          Icons.storefront_rounded,
                          color: AppColors.emeraldDark,
                        ),
                        title: Text(
                          config.name,
                          style: AppTypography.bodyMediumBengali.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          isBangla
                              ? (isOpened ? 'সেশন চলছে' : 'সেশন বন্ধ')
                              : (isOpened ? 'Session Open' : 'Session Closed'),
                          style: AppTypography.caption,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.pop(ctx, config.id),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleLogin() async {
    if (_isLoggingIn) return;
    if (!(_formKey.currentState?.validate() ?? true)) return;

    final isBangla = ref.read(localeProvider).languageCode == 'bn';
    setState(() => _isLoggingIn = true);

    try {
      final isOnline = ref.read(connectivityProvider);
      if (!isOnline) {
        // Latent offline-first fallback when device has no internet connection
        ref.read(authSessionProvider.notifier).toggleOfflineMode(true);
        if (_selectedConfigId != null) {
          await ref
              .read(sessionProvider.notifier)
              .selectConfig(_selectedConfigId!);
        }
        await ref.read(catalogProvider.notifier).loadCatalog(isOffline: true);
        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/dashboard');
        return;
      }

      // Online authentication against backend
      final success = await ref.read(authSessionProvider.notifier).login(
            baseUrl: _serverController.text.trim(),
            db: _dbController.text.trim(),
            login: _usernameController.text.trim(),
            password: _passwordController.text,
          );

      if (!mounted) return;

      if (success) {
        ref.read(authSessionProvider.notifier).toggleOfflineMode(false);
        await _persistCredentialsAndCompany();

        // Always fetch live Book Stores (pos.config) & payment methods from web
        await ref.read(sessionProvider.notifier).loadConfigs();
        if (!mounted) return;

        final freshConfigs = ref.read(sessionProvider).configs;
        int? chosenConfigId;

        if (_hasExplicitStorePick &&
            _selectedConfigId != null &&
            freshConfigs.any((c) => c.id == _selectedConfigId)) {
          chosenConfigId = _selectedConfigId;
        } else if (freshConfigs.length == 1) {
          chosenConfigId = freshConfigs.first.id;
        } else if (freshConfigs.length > 1) {
          chosenConfigId = await _pickWebBookStore(freshConfigs, isBangla);
          if (!mounted) return;
          if (chosenConfigId == null) {
            _syncSelectedConfigFromProvider();
            return;
          }
        }

        if (chosenConfigId != null) {
          setState(() {
            _selectedConfigId = chosenConfigId;
            _hasExplicitStorePick = true;
          });
          await ref.read(sessionProvider.notifier).selectConfig(chosenConfigId);
          await ref
              .read(sessionProvider.notifier)
              .ensureActiveSession(chosenConfigId, openingFloat: 0.0);
        }

        // Pre-fetch live catalog and live dashboard telemetry
        await Future.wait([
          ref.read(catalogProvider.notifier).loadCatalog(forceRefresh: true),
          ref.read(dashboardProvider.notifier).fetchDashboard(forceRefresh: true),
        ]);

        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/dashboard');
      } else {
        final error = ref.read(authSessionProvider).errorMessage;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surfaceDark,
            content: Text(
              error ??
                  (isBangla
                      ? 'লগইন করা যায়নি। অনুগ্রহ করে তথ্য যাচাই করুন।'
                      : 'Sign in failed. Please check your credentials.'),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceDark,
          content: Text(
            UserErrorMessage.format(e, isBangla: isBangla),
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoggingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBangla = ref.watch(localeProvider).languageCode == 'bn';
    final sessionState = ref.watch(sessionProvider);

    final activeGroupId = (_selectedConfigId != null &&
            sessionState.configs.any((c) => c.id == _selectedConfigId))
        ? _selectedConfigId
        : (sessionState.selectedConfig?.id ??
            (sessionState.configs.isNotEmpty
                ? sessionState.configs.first.id
                : null));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: const [
          LanguageToggleButton(),
          SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Tap header/logo 5 times to reveal Server URL & DB Connection settings
                    GestureDetector(
                      key: const ValueKey('server_connection_tap_target'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _handleHeaderTap(isBangla),
                      child: Column(
                        children: [
                          const Center(
                            child: BrandLogo(size: 56.0, showText: true),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            isBangla ? 'পয়েন্ট অব সেল' : 'Point of Sale',
                            textAlign: TextAlign.center,
                            style: AppTypography.heading1,
                          ),
                          if (_cachedStoreName != null &&
                              _cachedStoreName!.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              _cachedStoreName!,
                              textAlign: TextAlign.center,
                              style: AppTypography.bodyRegular.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // Simplified Login Card: Name + Pass & Book Store only
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextFormField(
                              key: const ValueKey('login_username_field'),
                              controller: _usernameController,
                              textInputAction: TextInputAction.next,
                              validator: (val) =>
                                  (val == null || val.trim().isEmpty)
                                      ? (isBangla
                                          ? 'ব্যবহারকারীর নাম দিন'
                                          : 'Username is required')
                                      : null,
                              decoration: InputDecoration(
                                labelText: isBangla
                                    ? 'ব্যবহারকারীর নাম'
                                    : 'Username',
                                prefixIcon:
                                    const Icon(Icons.person_outline_rounded),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: const ValueKey('login_password_field'),
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _handleLogin(),
                              validator: (val) => (val == null || val.isEmpty)
                                  ? (isBangla
                                      ? 'পাসওয়ার্ড দিন'
                                      : 'Password is required')
                                  : null,
                              decoration: InputDecoration(
                                labelText: isBangla ? 'পাসওয়ার্ড' : 'Password',
                                prefixIcon:
                                    const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_rounded
                                        : Icons.visibility_rounded,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),

                            // Book Store selector (strictly from Odoo Web — zero hardcoded fallback stores)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.storefront_rounded,
                                        size: 18,
                                        color: AppColors.emeraldDark,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          isBangla ? 'বুক স্টোর' : 'Book Store',
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.heading2
                                              .copyWith(fontSize: 15),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: TextButton.icon(
                                    key: const ValueKey('load_book_stores_btn'),
                                    onPressed: _isLoadingStores
                                        ? null
                                        : _fetchBookStoresFromWeb,
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: _isLoadingStores
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: AppColors.emerald,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.refresh_rounded,
                                            size: 16,
                                            color: AppColors.emeraldDark,
                                          ),
                                    label: Text(
                                      isBangla
                                          ? 'ওয়েব থেকে লোড'
                                          : 'Load from Web',
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.caption.copyWith(
                                        color: AppColors.emeraldDark,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            if (sessionState.configs.isNotEmpty)
                              RadioGroup<int>(
                                groupValue: activeGroupId,
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() {
                                      _selectedConfigId = val;
                                      _hasExplicitStorePick = true;
                                    });
                                    ref
                                        .read(sessionProvider.notifier)
                                        .selectConfig(val);
                                  }
                                },
                                child: Column(
                                  children: sessionState.configs.map((config) {
                                    final isOpened =
                                        config.currentSessionState == 'opened';
                                    final statusText = isBangla
                                        ? (isOpened
                                            ? 'সেশন চলছে'
                                            : 'সেশন বন্ধ')
                                        : (isOpened
                                            ? 'Session Open'
                                            : 'Session Closed');
                                    return RadioListTile<int>(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      value: config.id,
                                      fillColor:
                                          WidgetStateProperty.resolveWith(
                                        (states) => states
                                                .contains(WidgetState.selected)
                                            ? AppColors.emerald
                                            : AppColors.textSecondary,
                                      ),
                                      title: Text(
                                        config.name,
                                        style: AppTypography.bodyMediumBengali
                                            .copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      subtitle: Text(
                                        statusText,
                                        style: AppTypography.caption,
                                      ),
                                    );
                                  }).toList(),
                                ),
                              )
                            else
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(AppSpacing.sm + 2),
                                decoration: BoxDecoration(
                                  color: AppColors.canvas,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusSm,
                                  ),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.cloud_download_outlined,
                                      size: 18,
                                      color: AppColors.textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isBangla
                                            ? 'সাইন ইন করলে ওয়েব থেকে বুক স্টোরের নাম লোড হবে।'
                                            : 'Book store names will load from the web on sign in.',
                                        style:
                                            AppTypography.captionBengali.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // Sign In Button
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.emerald,
                        minimumSize: const Size(double.infinity, 54),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                        ),
                      ),
                      onPressed: _isLoggingIn ? null : _handleLogin,
                      child: _isLoggingIn
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.5,
                              ),
                            )
                          : Text(
                              isBangla ? 'লগইন করুন' : 'Sign In',
                              style: TextStyle(
                                fontFamily: isBangla
                                    ? 'HindSiliguri'
                                    : 'PlusJakartaSans',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
