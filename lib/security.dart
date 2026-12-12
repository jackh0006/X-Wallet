import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:local_auth/local_auth.dart';

import 'storage.dart';
import 'workers.dart';

/// Biometric/PIN unlock helpers.
///
/// The optional app-lock PIN is verified with Argon2id (64 MiB, t=3, p=4 —
/// the same envelope as the vault): a leaked `salt:hash` string is no longer
/// cheap to brute-force. Only the salted hash lives in secure storage, never
/// the PIN. Failed attempts trigger exponential backoff in seconds,
/// `min(2^(n-1), 900)`, persisted with the flag so restarts cannot cheat it.
class AppSecurity {
  AppSecurity._();

  static final LocalAuthentication _auth = LocalAuthentication();

  static Future<bool> deviceSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> canUseBiometrics() async {
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      return supported && canCheck;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
        sensitiveTransaction: true,
      );
    } catch (_) {
      return false;
    }
  }

  /// A new app PIN must be 6+ digits and must not be trivial.
  ///
  /// Existing vaults keep their old PIN working; this rule applies when a PIN
  /// is created or replaced.
  static bool isWeakPin(String pin) {
    if (!RegExp(r'^[0-9]{6,12}$').hasMatch(pin)) return true;
    if (pin.split('').toSet().length == 1) return true;
    var ascending = true;
    var descending = true;
    for (var i = 1; i < pin.length; i++) {
      final previous = pin.codeUnitAt(i - 1);
      final current = pin.codeUnitAt(i);
      if (current != previous + 1) ascending = false;
      if (current != previous - 1) descending = false;
    }
    if (ascending || descending) return true;
    const common = {
      '121212',
      '112233',
      '123123',
      '159753',
      '147258',
      '258369',
      '123456',
      '654321',
      '111111',
      '000000',
      '666666',
      '999999',
    };
    return common.contains(pin);
  }

  /// Number of PIN failures recorded in the persisted backoff state.
  static Future<int> failedAttempts() async =>
      (await AppStorage.getBackoffState())?.$1 ?? 0;

  static String _salt() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64Encode(bytes);
  }

  static Future<void> setPin(String pin) async {
    final salt = _salt();
    final hash = await _hash(pin, salt);
    // Prefix selects parameters on read; entries written by v1.0.2 had none
    // and are treated as obsolete SHA-256 records (see [pinIsLegacy]).
    await AppStorage.setPinHash('a2:$salt:$hash');
    await AppStorage.clearBackoffState();
  }

  /// True when secure storage holds a pre-1.0.3 (SHA-256, obsolete) record.
  static Future<bool> pinIsLegacy() async {
    final stored = await AppStorage.getPinHash();
    return stored != null && !stored.startsWith('a2:');
  }

  /// Remaining wait time before a PIN entry attempt is allowed, if any.
  static Future<Duration> backoffRemaining() async {
    final state = await AppStorage.getBackoffState();
    if (state == null) return Duration.zero;
    final (_, untilMs) = state;
    final until = DateTime.fromMillisecondsSinceEpoch(untilMs);
    final remaining = until.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  static Future<void> registerFailedAttempt() async {
    final state = await AppStorage.getBackoffState();
    final count = (state?.$1 ?? 0) + 1;
    final seconds = backoffSecondsForCount(count);
    final until = DateTime.now().millisecondsSinceEpoch + seconds * 1000;
    await AppStorage.setBackoffState(count, until);
  }

  /// Pure backoff schedule: 1, 2, 4, …, capped at 15 minutes. Clamped so a
  /// long failure streak cannot overflow Dart's shift and expire the cooldown.
  @visibleForTesting
  static int backoffSecondsForCount(int count) {
    final exponent = (count - 1).clamp(0, 30);
    return min(1 << exponent, 900);
  }

  static Future<void> clearBackoff() => AppStorage.clearBackoffState();

  static Future<bool> verifyPin(String pin) async {
    // Defense in depth: the lock screen also checks this, but a future caller
    // must not be able to bypass the persisted cooldown.
    try {
      if (await backoffRemaining() > Duration.zero) return false;
    } catch (_) {
      // An unreadable keyring must never unlock the app.
      return false;
    }
    final String? stored;
    try {
      stored = await AppStorage.getPinHash();
    } catch (_) {
      // An unreadable keyring must never unlock the app.
      return false;
    }
    // Fail closed: a missing/corrupt PIN record must never unlock the app.
    if (stored == null) return false;
    if (!stored.startsWith('a2:')) {
      // Legacy SHA-256 record → obsolete by policy, never accepted.
      await registerFailedAttempt();
      return false;
    }
    final parts = stored.split(':');
    if (parts.length != 3) {
      await registerFailedAttempt();
      return false;
    }
    final computed = await _hash(pin, parts[1]);
    final ok = _constantEquals(utf8.encode(computed), utf8.encode(parts[2]));
    if (!ok) {
      await registerFailedAttempt();
    } else {
      await clearBackoff();
    }
    return ok;
  }

  static Future<bool> hasPin() async => (await AppStorage.getPinHash()) != null;

  static Future<void> clearPin() async {
    await AppStorage.clearPinHash();
    await AppStorage.clearBackoffState();
  }

  // ---- optional app lock pattern (same Argon2id envelope as the PIN) ----

  /// A pattern must contain at least four distinct dots. Unparseable values
  /// are weak by definition; the pad itself prevents duplicates during a drag.
  static bool isWeakPattern(String pattern) {
    final parts = pattern.split('-');
    if (parts.length < 4 || parts.length > 9) return true;
    final seen = <int>{};
    for (final part in parts) {
      final dot = int.tryParse(part);
      if (dot == null || dot < 0 || dot > 8) return true;
      if (!seen.add(dot)) return true;
    }
    // A straight line through all three dots in a row/column is the easiest
    // pattern to shoulder-surf. It is still allowed if the user extends it,
    // but a bare three-dot line never passes the length rule above.
    return false;
  }

  static Future<void> setPattern(
    String pattern, {
    String? vaultPassword,
  }) async {
    if (isWeakPattern(pattern)) {
      throw ArgumentError('Connect at least four different dots.');
    }
    // A pattern is only useful for a cold start if the settings password is in
    // memory to wrap. Refuse before writing the hash so a failed setup cannot
    // leave a pattern that always falls back to the password.
    final password = AppStorage.metadataSessionPassword;
    if (password == null || password.isEmpty) {
      throw StateError(
        'Unlock local settings with the password before setting a pattern.',
      );
    }
    final salt = _salt();
    final hash = await _hash(pattern, salt);
    await AppStorage.setPatternHash('p1:$salt:$hash');
    // Keep a device-bound copy of the settings password (and the vault session
    // password, when different) so the same pattern can unlock a cold start.
    // The clear secret is never stored.
    try {
      final device = await AppStorage.getOrGenerateDeviceSecret();
      final payload = jsonEncode({
        'settings': password,
        if (vaultPassword != null && vaultPassword.isNotEmpty)
          'vault': vaultPassword,
      });
      final blob = await compute(vaultEncryptJob, <String>[
        pattern,
        payload,
        device,
      ]);
      await AppStorage.setPatternUnlock(blob);
    } catch (_) {
      // A pattern without a working cold-start wrapper would silently fall
      // back to the password. Remove the stale wrapper and refuse the setup
      // so the UI can explain it instead of pretending the pattern is usable.
      await AppStorage.clearPatternUnlock();
      throw StateError(
        'The pattern could not be protected by this device. Unlock with the '
        'password and try again; the existing password remains valid.',
      );
    }
    await AppStorage.clearBackoffState();
  }

  static Future<bool> hasPatternWrapper() async =>
      (await AppStorage.getPatternUnlock()) != null;

  /// Returns the settings password (and the vault password, when it was open
  /// at setup) protected by [pattern], or null when the pattern is wrong, the
  /// device key is missing, or the wrapper is corrupt. Callers must verify the
  /// pattern first so the shared backoff applies.
  static Future<PatternUnlockSecrets?> unwrapPatternPassword(
    String pattern,
  ) async {
    final blob = await AppStorage.getPatternUnlock();
    if (blob == null) return null;
    try {
      final device = await AppStorage.getOrGenerateDeviceSecret();
      final clear = await compute(vaultDecryptJob, <String>[
        pattern,
        blob,
        device,
      ]);
      try {
        final decoded = jsonDecode(clear);
        if (decoded is Map && decoded['settings'] is String) {
          final settings = decoded['settings'] as String;
          final vault = decoded['vault'];
          return PatternUnlockSecrets(
            settingsPassword: settings,
            vaultPassword: vault is String && vault.isNotEmpty ? vault : null,
          );
        }
      } catch (_) {}
      // Backwards compatibility with the early 2.19.0 wrapper that stored the
      // settings password as a bare string.
      return PatternUnlockSecrets(settingsPassword: clear);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> hasPattern() async =>
      (await AppStorage.getPatternHash()) != null;

  // ---- auto-lock-off device secret (explicit no-lock mode) -----------------

  static const String _noLockEnvelopePassword = 'x-wallet-auto-lock-off-v1';

  /// Stores the settings (and, when available, vault) password encrypted by
  /// the device key. Only used when the owner explicitly turns Auto-lock off.
  /// This is what makes a cold start open without a password or pattern; it
  /// is intentionally less secure than the pattern wrapper because the
  /// pattern is not part of the key.
  static Future<void> storeNoLockSecrets({
    required String settingsPassword,
    String? vaultPassword,
  }) async {
    if (settingsPassword.isEmpty) return;
    final device = await AppStorage.getOrGenerateDeviceSecret();
    final payload = jsonEncode({
      'settings': settingsPassword,
      if (vaultPassword != null && vaultPassword.isNotEmpty)
        'vault': vaultPassword,
    });
    final blob = await compute(vaultEncryptJob, <String>[
      _noLockEnvelopePassword,
      payload,
      device,
    ]);
    await AppStorage.setNoLockSecret(blob);
  }

  static Future<PatternUnlockSecrets?> readNoLockSecrets() async {
    final blob = await AppStorage.getNoLockSecret();
    if (blob == null || blob.isEmpty) return null;
    try {
      final device = await AppStorage.getOrGenerateDeviceSecret();
      final clear = await compute(vaultDecryptJob, <String>[
        _noLockEnvelopePassword,
        blob,
        device,
      ]);
      final decoded = jsonDecode(clear);
      if (decoded is! Map || decoded['settings'] is! String) return null;
      final settings = decoded['settings'] as String;
      final vault = decoded['vault'];
      if (settings.isEmpty) return null;
      return PatternUnlockSecrets(
        settingsPassword: settings,
        vaultPassword: vault is String && vault.isNotEmpty ? vault : null,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearNoLockSecrets() => AppStorage.clearNoLockSecret();

  static Future<bool> verifyPattern(String pattern) async {
    try {
      if (await backoffRemaining() > Duration.zero) return false;
    } catch (_) {
      return false;
    }
    final String? stored;
    try {
      stored = await AppStorage.getPatternHash();
    } catch (_) {
      return false;
    }
    if (stored == null) return false;
    if (!stored.startsWith('p1:')) {
      await registerFailedAttempt();
      return false;
    }
    final parts = stored.split(':');
    if (parts.length != 3) {
      await registerFailedAttempt();
      return false;
    }
    final computed = await _hash(pattern, parts[1]);
    final ok = _constantEquals(utf8.encode(computed), utf8.encode(parts[2]));
    if (!ok) {
      await registerFailedAttempt();
    } else {
      await clearBackoff();
    }
    return ok;
  }

  static Future<void> clearPattern() async {
    await AppStorage.clearPatternHash();
    await AppStorage.clearPatternUnlock();
    await AppStorage.clearBackoffState();
  }

  static Future<bool> hasAnyLock() async =>
      (await hasPin()) || (await hasPattern());

  static Future<String> _hash(String pin, String salt) async {
    // Argon2 v = 0x13 accepts ≥8-byte salts; the base64 salt string (22 bytes)
    // is passed raw, so the same salt always yields the same record. The work
    // runs on a worker isolate so the UI keeps answering the desktop.
    return compute(pinHashJob, <String>[pin, salt]);
  }

  static bool _constantEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

/// Secrets recovered by a pattern cold-start unlock. The vault password is
/// present only when a vault was open when the pattern was set.
class PatternUnlockSecrets {
  const PatternUnlockSecrets({
    required this.settingsPassword,
    this.vaultPassword,
  });

  final String settingsPassword;
  final String? vaultPassword;
}
