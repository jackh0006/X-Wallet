import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:ui' show AppExitResponse;

import 'localized_text.dart';

import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_state.dart';
import 'price_service.dart';
import 'qr_scanner.dart';
import 'storage.dart';
import 'screens/vault_password_dialog.dart';
import 'screens/pattern_dialogs.dart';
import 'net/network_gate.dart';
import 'screens/screens.dart';
import 'screens/unified_swap_page.dart';
import 'security.dart';
import 'memory_protection.dart';
import 'session_lock.dart';
import 'tor_manager.dart';
import 'widgets/pattern_pad.dart';
import 'l10n/app_localizations.dart';

/// Global state shared by every screen is declared in app_state.dart.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await MemoryProtection.initialize();
  AppStorage.requireMetadataUnlock();
  NetworkGate.enterCold();
  runApp(
    MaterialApp(
      title: 'X Wallet',
      debugShowCheckedModeBanner: false,
      theme: _metadataTheme(),
      home: const _MetadataUnlock(),
    ),
  );
}

/// The first-run screen is shown before the saved theme preference is
/// available. Use the product's dark gold palette so it never looks like a
/// blank white window, and so the password dialog matches the app.
ThemeData _metadataTheme() {
  const gold = Color(0xFFF0B90B);
  const bg = Color(0xFF0B0B0D);
  const surface = Color(0xFF141416);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: gold,
        brightness: Brightness.dark,
      ).copyWith(
        primary: gold,
        onPrimary: const Color(0xFF1A1500),
        secondary: const Color(0xFFFFD666),
        surface: surface,
        surfaceContainerHighest: const Color(0xFF1F1F22),
        onSurface: const Color(0xFFF8F4E8),
        onSurfaceVariant: const Color(0xFFB9B2A2),
        outlineVariant: const Color(0xFF2E2C27),
      );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: gold,
        foregroundColor: const Color(0xFF1A1500),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: gold),
    ),
    textTheme: const TextTheme(
      bodyMedium: TextStyle(
        fontSize: 14.5,
        height: 1.38,
        color: Color(0xFFD6DCE2),
      ),
      bodySmall: TextStyle(
        fontSize: 13,
        height: 1.35,
        color: Color(0xFFC2C9D0),
      ),
    ),
  );
}

class _MetadataUnlock extends StatefulWidget {
  const _MetadataUnlock();
  @override
  State<_MetadataUnlock> createState() => _MetadataUnlockState();
}

class _MetadataUnlockState extends State<_MetadataUnlock> {
  bool busy = false;
  bool _hasMetadata = false;
  bool _patternMode = false;
  bool _patternNeedsSetup = false;
  bool _patternWasRejected = false;
  bool _patternChecking = true;
  String? _patternError;
  String? error;

  @override
  void initState() {
    super.initState();
    _refreshMetadataState();
    _detectPatternUnlock();
    unawaited(_tryAutoLockOffOpen());
  }

  /// Auto-lock Off means the next cold start should not ask for a password or
  /// pattern. The device-key-wrapped secret is only used when the owner
  /// explicitly disabled locking.
  Future<void> _tryAutoLockOffOpen() async {
    // Widget tests have no path_provider/keyring implementation. The real app
    // always has both, so this guard only keeps the test harness deterministic.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      await AppStorage.init();
      if (AppStorage.autoLockEnabled) return;
      if (!await (await AppStorage.metadataFile()).exists()) return;
      final secrets = await AppSecurity.readNoLockSecrets();
      if (secrets == null || !mounted) return;
      setState(() => busy = true);
      await AppStorage.unlockMetadata(secrets.settingsPassword, create: false);
      await appState.init();
      final vaultPassword = secrets.vaultPassword ?? secrets.settingsPassword;
      try {
        await appState.unlockVaultAccounts(vaultPassword);
        await appState.restoreLastVaultAccount();
      } catch (_) {
        // The vault may use a different password; the app still opens and the
        // saved-wallet list asks for it when needed.
      }
      appState.tab = 0;
      runApp(const XWalletApp());
    } catch (_) {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _detectPatternUnlock() async {
    try {
      // Read both records concurrently. A slow platform keyring used to make
      // the sequential checks exceed three seconds, which silently hid the
      // pattern and forced the password on every cold start.
      final results = await Future.wait([
        AppSecurity.hasPatternWrapper().timeout(
          const Duration(seconds: 8),
          onTimeout: () => false,
        ),
        AppSecurity.hasPattern().timeout(
          const Duration(seconds: 8),
          onTimeout: () => false,
        ),
      ]);
      final hasWrapper = results[0];
      final hasPattern = results[1];
      if (!mounted) return;
      setState(() {
        _patternMode = hasWrapper && hasPattern;
        _patternNeedsSetup = hasPattern && !hasWrapper;
        _patternChecking = false;
      });
    } catch (_) {
      if (mounted) setState(() => _patternChecking = false);
    }
  }

  Future<void> _maybeRepairPattern() async {
    if (!(_patternNeedsSetup || _patternWasRejected) || !mounted) return;
    if (!await AppSecurity.hasPattern()) return;
    if (!mounted) return;
    final repair = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enable pattern cold start'),
        content: const Text(
          'Your pattern is set, but this device could not use it to open the '
          'local settings after a restart. Draw and confirm a pattern now; the '
          'next cold start will accept it. Your password remains valid.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Draw pattern'),
          ),
        ],
      ),
    );
    if (repair != true || !mounted) return;
    final pattern = await showPatternSetupDialog(
      context,
      title: 'Confirm your pattern',
    );
    if (pattern == null || !mounted) return;
    try {
      await appState.setPatternLock(pattern);
      _patternNeedsSetup = false;
      _patternWasRejected = false;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Pattern cold start enabled'),
          content: const Text(
            'The next app start can be unlocked with this pattern. The '
            'settings password remains the fallback.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Pattern not saved'),
          content: Text('$error'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _refreshMetadataState() async {
    try {
      final exists = await (await AppStorage.metadataFile()).exists();
      if (mounted && exists != _hasMetadata) {
        setState(() => _hasMetadata = exists);
      }
    } catch (_) {
      // The Open action reports storage failures with more context.
    }
  }

  Future<void> _resetLocalSettings() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset local settings?'),
        content: const Text(
          'This deletes local settings, activity and saved-wallet shortcuts. '
          'Wallet vault files and the device key are kept. You will still '
          'need each wallet vault password to reopen a wallet. This cannot '
          'be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reset settings'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    final ok = await AppStorage.resetMetadataForRecovery();
    if (ok) {
      // The settings vault is gone, so old pattern/PIN wrappers must not keep
      // a stale local lock on the fresh setup.
      try {
        await AppSecurity.clearPattern();
        await AppSecurity.clearPin();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      _hasMetadata = !ok;
      if (!ok) {
        error =
            'Could not fully remove local settings. Close the app and try '
            'again, or keep the current password.';
      }
    });
    if (ok && mounted) await open();
  }

  Future<void> _openWithPattern(String pattern) async {
    if (busy) return;
    Duration wait = Duration.zero;
    try {
      wait = await AppSecurity.backoffRemaining();
    } catch (_) {
      wait = Duration.zero;
    }
    if (wait > Duration.zero) {
      setState(
        () => _patternError =
            'Too many attempts. Try again in ${wait.inSeconds}s.',
      );
      return;
    }
    setState(() {
      busy = true;
      _patternError = null;
      error = null;
    });
    try {
      final ok = await AppSecurity.verifyPattern(pattern);
      if (!ok) {
        if (!mounted) return;
        setState(() => _patternError = 'Incorrect pattern. Try again.');
        return;
      }
      final secrets = await AppSecurity.unwrapPatternPassword(pattern);
      if (secrets == null) {
        if (!mounted) return;
        _patternWasRejected = true;
        setState(
          () => _patternError =
              'The pattern could not open the saved settings key. Use your '
              'password instead.',
        );
        return;
      }
      await AppStorage.unlockMetadata(secrets.settingsPassword, create: false);
      await appState.init();
      // The pattern just authenticated the same person who knows the settings
      // password. Open the vault session too when the pattern wrapper stored a
      // vault password, or when the vault shares the settings password.
      final vaultPassword = secrets.vaultPassword ?? secrets.settingsPassword;
      try {
        await appState.unlockVaultAccounts(vaultPassword);
        await appState.restoreLastVaultAccount();
      } catch (_) {
        // Different vault password, no vault, or a device-key mismatch.
      }
      if (!AppStorage.autoLockEnabled) {
        try {
          await AppSecurity.storeNoLockSecrets(
            settingsPassword: secrets.settingsPassword,
            vaultPassword: appState.vaultUnlocked
                ? (secrets.vaultPassword ?? secrets.settingsPassword)
                : null,
          );
        } catch (_) {}
      }
      await _maybeRepairPattern();
      appState.tab = 0;
      runApp(const XWalletApp());
    } catch (_) {
      _patternWasRejected = true;
      NetworkGate.enterCold();
      if (mounted) {
        setState(
          () => _patternError =
              'Could not open local settings with the pattern. Use the '
              'password instead.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final create = !await (await AppStorage.metadataFile()).exists();
      if (!mounted) return;
      final dataDir = await AppStorage.getDataDirectory();
      final hasLegacyVault = await File('${dataDir.path}/bnb-wallet-vault.bnb')
          .exists();
      if (!mounted) return;
      final password = await showVaultPasswordDialog(
        context,
        title: create ? 'Protect local settings' : 'Unlock X Wallet',
        description: create
            ? (hasLegacyVault
                  ? 'Enter your existing wallet password. It will protect local '
                        'settings too, so you only need one password. If it is '
                        'different, the wallet asks for the vault password when '
                        'you open a saved wallet.'
                  : 'Choose a password for local settings. Use the same password '
                        'you will use for your wallet vault so you only need one.')
            : 'Enter the password for local settings. If it matches your wallet '
                  'vault password, the saved-wallet list opens automatically.',
        label: create && !hasLegacyVault ? 'App password' : 'Wallet password',
        requireConfirm: create,
        showStrength: create,
        confirmLabel: create ? 'Create password' : 'Unlock',
      );
      if (password == null) return;
      await AppStorage.unlockMetadata(password, create: create);
      await appState.init();
      // The device settings and the wallet vault can share one password. If
      // they do, open the saved-wallet list now so the user is not asked for
      // the same secret twice. A different vault password is requested later,
      // only when the user actually opens that vault.
      try {
        await appState.unlockVaultAccounts(password);
        await appState.restoreLastVaultAccount();
      } catch (_) {
        // Different password, no vault yet, or a device-key mismatch. The
        // normal vault unlock path remains available and reports the reason.
      }
      if (!AppStorage.autoLockEnabled) {
        try {
          await AppSecurity.storeNoLockSecrets(
            settingsPassword: password,
            vaultPassword: appState.vaultUnlocked ? password : null,
          );
        } catch (_) {}
      }
      await _maybeRepairPattern();
      appState.tab = 0;
      runApp(const XWalletApp());
    } catch (_) {
      NetworkGate.enterCold();
      if (mounted) {
        setState(
          () => error =
              'Could not open local settings. Check the password, the device '
              'key and the storage permissions, then try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Image.asset(
                      'assets/icon/x-wallet-1024.png',
                      width: 88,
                      height: 88,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'X Wallet',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _patternMode
                        ? 'Draw your pattern to unlock X Wallet.'
                        : 'Unlock local settings and activity to start.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (error != null) ...[
                    Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: scheme.error,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (_patternChecking) ...[
                    const LinearProgressIndicator(minHeight: 3),
                    const SizedBox(height: 14),
                  ],
                  if (_patternNeedsSetup && !_patternMode) ...[
                    Text(
                      'The pattern is set, but this device could not prepare '
                      'pattern cold start. Enter the password once; the app '
                      'will offer to re-save the pattern.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_patternMode) ...[
                    Center(
                      child: PatternPad(
                        minDots: 4,
                        dimension: (MediaQuery.sizeOf(context).width - 80)
                            .clamp(210.0, 280.0),
                        enabled: !busy,
                        onComplete: _openWithPattern,
                      ),
                    ),
                    if (_patternError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _patternError!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: scheme.error,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                    if (busy) ...[
                      const SizedBox(height: 10),
                      const LinearProgressIndicator(minHeight: 3),
                    ],
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              _patternMode = false;
                              _patternError = null;
                              error = null;
                            }),
                      child: const Text('Use password instead'),
                    ),
                  ] else
                    FilledButton.icon(
                      onPressed: busy || _patternChecking ? null : open,
                      icon: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.lock_open),
                      label: Text(busy ? 'Opening…' : 'Open X Wallet'),
                    ),
                  if (_hasMetadata) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: busy ? null : _resetLocalSettings,
                      child: const Text(
                        'Forgot password? Reset local settings',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    _patternMode
                        ? 'Pattern unlocks local settings and, when the '
                              'passwords match, the wallet vault. The password '
                              'remains the fallback.'
                        : 'One password can protect both local settings and your '
                              'wallet vault. Nothing leaves this device.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class XWalletApp extends StatefulWidget {
  const XWalletApp({super.key});

  @override
  State<XWalletApp> createState() => _XWalletAppState();
}

class _XWalletAppState extends State<XWalletApp> with WidgetsBindingObserver {
  /// Monotonic idle-lock policy shared with unit tests.
  final SessionLockPolicy _sessionLock = SessionLockPolicy();

  Timer? _idleTimer;
  Timer? _priceTimer;
  AppLifecycleListener? _lifecycle;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  bool _wasUnlocked = false;
  bool _wasVaultUnlocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wasUnlocked = appState.unlocked;
    _wasVaultUnlocked = appState.vaultUnlocked;
    appState.addListener(_onAppStateChanged);
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        await TorManager.instance.stop();
        return AppExitResponse.exit;
      },
    );
    _idleTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _checkIdle(),
    );
    _priceTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      final onMoneyScreen =
          appState.tab == 0 ||
          appState.tab == 1 ||
          appState.tab == 2 ||
          appState.tab == 4;
      if (_lifecycleState == AppLifecycleState.resumed &&
          onMoneyScreen &&
          appState.unlocked &&
          !appState.appLocked &&
          appState.showUsd &&
          !appState.networkKillSwitch &&
          !appState.coldMode) {
        unawaited(PriceService.instance.refresh(force: true));
      }
    });
  }

  @override
  void dispose() {
    appState.removeListener(_onAppStateChanged);
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _lifecycle?.dispose();
    _idleTimer?.cancel();
    _priceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _activity() {
    _sessionLock.noteActivity();
  }

  /// Keyboard and pointer input both count as activity. Typing a long vault
  /// password used to leave the old pointer timestamp in place, which made a
  /// freshly unlocked wallet lock on the next one-second tick.
  bool _onKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) _activity();
    return false;
  }

  void _onAppStateChanged() {
    final unlocked = appState.unlocked;
    final vaultUnlocked = appState.vaultUnlocked;
    if ((unlocked && !_wasUnlocked) || (vaultUnlocked && !_wasVaultUnlocked)) {
      _sessionLock.noteUnlock();
    }
    _wasUnlocked = unlocked;
    _wasVaultUnlocked = vaultUnlocked;
  }

  /// Idle auto-lock: budget comes from settings (0 = background-only lock).
  void _checkIdle() {
    if (!appState.autoLockEnabled) return;
    // Background transitions already lock explicitly. Do not run a second
    // path over a paused/hidden app.
    if (_lifecycleState != AppLifecycleState.resumed) return;
    if (!_sessionLock.shouldLock(
      budgetSeconds: appState.autoLockSeconds,
      appLocked: appState.appLocked,
    )) {
      return;
    }
    // The vault is locked even when no PIN is configured. The PIN/PATTERN only
    // gates the unlock screen; it is not the lock itself. When an app lock is
    // active, keep the vault session so the pattern restores the same open
    // vault instead of asking for the vault password again.
    if (appState.usePin) appState.lockApp();
    if (appState.unlocked && !appState.watchOnly) {
      appState.lockSigningKeys(keepVaultSession: appState.usePin);
    }
    _sessionLock.stopGrace();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed) {
      // Returning to the foreground starts a fresh idle window. Prices are
      // deliberately not fetched here: a wallet should not open a socket just
      // because the window regained focus.
      _activity();
      return;
    }
    if (state == AppLifecycleState.detached) {
      // Best effort: the window is gone, so do not leave our private Tor
      // daemon running in the background. Only the captured child is killed.
      unawaited(TorManager.instance.stop());
    }
    // Only a real background transition may lock the vault. `inactive`
    // happens for dialogs, permission sheets and the notification shade on
    // Android; locking there interrupted transfers and made the vault feel
    // as if it locked itself.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // Auto-lock Off keeps both the app and the wallet open. The ZXing camera
      // is a separate Android activity; its pause is not the user leaving.
      if (!appState.autoLockEnabled || QrScanner.active) return;
      // Always clear signing keys when the app leaves the foreground. A
      // watch-only profile has no key to clear and stays readable. With an
      // app lock, the vault session survives so the pattern restores it.
      if (appState.usePin) appState.lockApp();
      if (appState.unlocked && !appState.watchOnly) {
        appState.lockSigningKeys(keepVaultSession: appState.usePin);
      }
      _sessionLock.stopGrace();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        if (AppStorage.metadataLocked) {
          return const MaterialApp(home: _MetadataUnlock());
        }
        return Listener(
          onPointerDown: (_) => _activity(),
          onPointerMove: (_) => _activity(),
          onPointerUp: (_) => _activity(),
          child: MaterialApp(
            title: 'X Wallet',
            debugShowCheckedModeBanner: false,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('en')],
            locale: appState.localeObj,
            themeMode: appState.themeMode,
            theme: _lightTheme(),
            darkTheme: appState.isAmoled ? _amoledTheme() : _darkTheme(),
            home: appState.appLocked && appState.autoLockEnabled
                ? const AppLockScreen()
                : const Shell(),
          ),
        );
      },
    );
  }

  ThemeData _lightTheme() {
    const gold = Color(0xFFB8860B);
    const bg = Color(0xFFF8F5EC);
    const surface = Color(0xFFFFFDF7);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: gold,
          brightness: Brightness.light,
        ).copyWith(
          primary: const Color(0xFF7A5A00),
          onPrimary: Colors.white,
          secondary: const Color(0xFF9A6B00),
          surface: surface,
          surfaceContainerHighest: const Color(0xFFF2ECDD),
          onSurface: const Color(0xFF17140C),
          onSurfaceVariant: const Color(0xFF5E5749),
          outlineVariant: const Color(0xFFE6DECB),
        );
    return _baseTheme(scheme, Brightness.light, bg, surface);
  }

  ThemeData _darkTheme() {
    const gold = Color(0xFFF0B90B);
    const bg = Color(0xFF0B0B0D);
    const surface = Color(0xFF141416);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: gold,
          brightness: Brightness.dark,
        ).copyWith(
          primary: gold,
          onPrimary: const Color(0xFF1A1500),
          secondary: const Color(0xFFFFD666),
          surface: surface,
          surfaceContainerHighest: const Color(0xFF1F1F22),
          onSurface: const Color(0xFFF8F4E8),
          onSurfaceVariant: const Color(0xFFB9B2A2),
          outlineVariant: const Color(0xFF2E2C27),
        );
    return _baseTheme(scheme, Brightness.dark, bg, surface);
  }

  ThemeData _amoledTheme() {
    const gold = Color(0xFFF5C842);
    const bg = Color(0xFF000000);
    const surface = Color(0xFF101012);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: gold,
          brightness: Brightness.dark,
        ).copyWith(
          primary: gold,
          onPrimary: const Color(0xFF171200),
          secondary: const Color(0xFFFFD666),
          surface: surface,
          surfaceContainerHighest: const Color(0xFF18181B),
          onSurface: const Color(0xFFF8F4E8),
          onSurfaceVariant: const Color(0xFFB9B2A2),
          outlineVariant: const Color(0xFF292927),
        );
    return _baseTheme(scheme, Brightness.dark, bg, surface);
  }

  ThemeData _baseTheme(
    ColorScheme scheme,
    Brightness brightness,
    Color bg,
    Color surface,
  ) {
    final isAmoled =
        brightness == Brightness.dark && bg == const Color(0xFF000000);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      scaffoldBackgroundColor: bg,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isAmoled ? const Color(0xFF000000) : surface,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: brightness == Brightness.light
            ? const Color(0xFF333333)
            : (isAmoled ? const Color(0xFF1A1A1A) : const Color(0xFF2B3139)),
        contentTextStyle: TextStyle(
          color: brightness == Brightness.light ? Colors.white : Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          minimumSize: const Size(0, 48),
          side: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          minimumSize: const Size(0, 44),
        ),
      ),
      dividerColor: scheme.outlineVariant,
      iconTheme: IconThemeData(color: scheme.onSurface),
      appBarTheme: AppBarTheme(
        backgroundColor: isAmoled ? Colors.transparent : bg,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
      ),
      textTheme: TextTheme(
        bodyLarge: TextStyle(
          fontSize: 16,
          height: 1.35,
          color: brightness == Brightness.light ? Colors.black87 : Colors.white,
        ),
        bodyMedium: TextStyle(
          fontSize: 15,
          height: 1.4,
          color: brightness == Brightness.light
              ? const Color(0xFF4F555C)
              : const Color(0xFFD6DCE2),
        ),
        bodySmall: TextStyle(
          fontSize: 13,
          height: 1.35,
          color: brightness == Brightness.light
              ? const Color(0xFF5B6168)
              : const Color(0xFFC2C9D0),
        ),
        labelLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: brightness == Brightness.light ? Colors.black87 : Colors.white,
        ),
        titleMedium: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: brightness == Brightness.light ? Colors.black87 : Colors.white,
        ),
        titleSmall: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: brightness == Brightness.light
              ? const Color(0xFF3C4248)
              : const Color(0xFFE3E8ED),
        ),
      ),
    );
  }
}

/// PIN/biometric gate shown when the optional app lock is enabled.
///
/// Rate-limited: after failed entries an exponential cooldown applies
/// (1 s, 2 s, 4 s … up to 15 min) and it is enforced by the stored window.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  final _pin = TextEditingController();
  String? _error;
  Duration _wait = Duration.zero;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _startTicker();
    _migrateLegacyPin();
    // Show a persisted cooldown immediately, not only after the next failed
    // guess. This also covers a pattern lock restored on a cold start.
    unawaited(_refreshWait());
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _refreshWait());
  }

  Future<void> _refreshWait() async {
    var wait = Duration.zero;
    if (_wait.inSeconds > 0 || !_dismissibleBackoffDone) {
      try {
        wait = await AppSecurity.backoffRemaining();
      } catch (_) {
        wait = Duration.zero;
      }
    }
    if (!mounted) return;
    if (wait != _wait) setState(() => _wait = wait);
    if (_wait != Duration.zero) {
      setState(
        () => _error = 'Too many attempts. Locked for ${_wait.inSeconds}s.',
      );
      _dismissibleBackoffDone = false;
    } else if (!_dismissibleBackoffDone) {
      setState(() => _error = null);
      _dismissibleBackoffDone = true;
    }
  }

  bool _dismissibleBackoffDone = true;
  bool _patternBusy = false;

  /// v1.0.2 stored a plain SHA-256 record, which is below the new bar. It is
  /// invalidated in place and the user creates a fresh Argon2id PIN in
  /// Settings afterwards. Unreadable secure storage must never crash the
  /// lock screen, so failures simply mean "not legacy".
  Future<void> _migrateLegacyPin() async {
    try {
      if (await AppSecurity.pinIsLegacy()) {
        await AppSecurity.clearPin();
        await appState.setUsePin(false);
        appState.unlockApp();
      }
    } catch (_) {
      // Platform channel unavailable (tests) or storage failure — treated as
      // not-legacy; nothing is erased merely because we could not read.
    }
  }

  Future<void> _unlock() async {
    if (await AppSecurity.backoffRemaining() > Duration.zero) {
      setState(() => _error = 'Locked. Please wait for the cooldown.');
      return;
    }
    if (await AppSecurity.authenticate('Unlock X Wallet')) {
      await appState.restoreLastVaultAccount();
      appState.unlockApp();
      return;
    }
    // A canceled biometric prompt leaves the PIN field empty. That is not a
    // failed authentication and must never count toward destructive wipe.
    if (_pin.text.isEmpty) return;
    final ok = await AppSecurity.verifyPin(_pin.text);
    if (ok) {
      await appState.restoreLastVaultAccount();
      appState.unlockApp();
      return;
    }
    final threshold = appState.wipeAfterFailures;
    final failures = await AppSecurity.failedAttempts();
    if (threshold > 0 && failures >= threshold) {
      // The user opted in to this. Crypto-erasure removes the device factor,
      // so the encrypted vault is permanently unreadable.
      await appState.eraseAll();
      appState.unlockApp();
      if (mounted) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Wallet erased'),
            content: const Text(
              'Too many wrong PINs. The local wallet was erased. Restore it '
              'with your paper recovery words.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
      return;
    }
    // State refresh shows the new cooldown immediately.
    await _refreshWait();
    if (mounted) {
      setState(() => _error ??= 'Incorrect PIN.');
    }
  }

  Future<void> _unlockWithPattern(String value) async {
    if (_patternBusy || _wait > Duration.zero) return;
    setState(() {
      _patternBusy = true;
      _error = null;
    });
    final ok = await AppSecurity.verifyPattern(value);
    if (!mounted) return;
    if (ok) {
      await appState.restoreLastVaultAccount();
      appState.unlockApp();
      setState(() => _patternBusy = false);
      return;
    }
    final threshold = appState.wipeAfterFailures;
    final failures = await AppSecurity.failedAttempts();
    if (threshold > 0 && failures >= threshold) {
      await appState.eraseAll();
      appState.unlockApp();
      if (mounted) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Wallet erased'),
            content: const Text(
              'Too many wrong patterns. The local wallet was erased. Restore '
              'it with your paper recovery words.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
      return;
    }
    await _refreshWait();
    if (mounted) {
      setState(() {
        _patternBusy = false;
        _error ??= 'Incorrect pattern.';
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lockedOut = _wait > Duration.zero;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.surface, scheme.primary.withValues(alpha: 0.10)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.outlineVariant),
                          boxShadow: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.16),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Image.asset(
                          'assets/icon/x-wallet-1024.png',
                          width: 72,
                          height: 72,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'X Wallet',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      lockedOut
                          ? 'Too many failed attempts. Try again in ${_wait.inSeconds} seconds.'
                          : appState.usePattern
                          ? 'Draw your pattern to continue'
                          : 'Enter your PIN to continue',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: lockedOut
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (appState.usePattern) ...[
                      Center(
                        child: PatternPad(
                          minDots: 4,
                          dimension: (MediaQuery.sizeOf(context).width - 80)
                              .clamp(210.0, 280.0),
                          enabled: !lockedOut && !_patternBusy,
                          onComplete: _unlockWithPattern,
                        ),
                      ),
                      if (_patternBusy)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: LinearProgressIndicator(minHeight: 3),
                        ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.error, fontSize: 13),
                          ),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        'Forgot the pattern? Close and reopen the app, then '
                        'choose “Use password instead”.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ] else ...[
                      TextField(
                        controller: _pin,
                        autofocus: true,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        enableIMEPersonalizedLearning: false,
                        enabled: !lockedOut,
                        decoration: InputDecoration(
                          labelText: 'PIN',
                          errorText: _error,
                          prefixIcon: const Icon(Icons.lock_outline),
                        ),
                        onSubmitted: (_) => _unlock(),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: lockedOut ? null : _unlock,
                        icon: const Icon(Icons.lock_open),
                        label: const Text('Unlock'),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      appState.usePattern
                          ? 'The open vault stays available after you unlock '
                                'with the pattern.'
                          : 'Keys are cleared when the app leaves the foreground.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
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

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  /// Pages are created only when first visited. An IndexedStack used to build
  /// Home, Wallet, Send, Activity and Settings at once, so every hidden page
  /// fetched balances or history before the user asked for it. Keeping the
  /// old states alive preserves scroll position and form input.
  final List<Widget?> _pages = List<Widget?>.filled(6, null);

  @override
  void initState() {
    super.initState();
    // The visible tab lives in appState (round 6) so that flows like import
    // or create can move the user onto the wallet that just became visible.
    appState.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Widget _pageAt(int index) {
    final existing = _pages[index];
    if (existing != null) return existing;
    final page = switch (index) {
      0 => const HomePage(),
      1 => const WalletPage(),
      2 => const SendPage(),
      3 => const ActivityPage(),
      4 => const UnifiedSwapPage(),
      _ => const SettingsPage(),
    };
    _pages[index] = page;
    return page;
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      body: IndexedStack(
        index: appState.tab,
        children: [
          for (var i = 0; i < 6; i++)
            if (i == appState.tab)
              _pageAt(i)
            else
              _pages[i] ?? const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        // Wallet (1) and Send (2) remain first-class destinations reachable
        // from Home, but the permanent bar stays to four familiar places. That
        // removes the six-tab clutter without breaking deep links or existing
        // tab indices.
        selectedIndex: switch (appState.tab) {
          4 => 1,
          3 => 2,
          5 => 3,
          _ => 0,
        },
        onDestinationSelected: (i) => appState.focusTab(const [0, 4, 3, 5][i]),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: strings.home,
          ),
          NavigationDestination(
            icon: Icon(Icons.swap_horiz_outlined),
            selectedIcon: Icon(Icons.swap_horiz),
            label: 'Swap',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: strings.settings,
          ),
        ],
      ),
    );
  }
}
